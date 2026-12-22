// MIR lowering - let文（定数畳み込みヘルパーと配列/スライス初期化を含む変数宣言の展開）

#include "internal/base/debug.hpp"
#include "internal/base/target.hpp"
#include "internal/hir/slice_dispatch.hpp"
#include "internal/mir/lowering/drop/glue.hpp"
#include "internal/mir/lowering/iface/ownership.hpp"
#include "internal/mir/lowering/layout.hpp"
#include "internal/mir/lowering/stmt.hpp"
#include "internal/mir/lowering/zero.hpp"
#include "internal/mir/passes/scalar/const_eval.hpp"
#include "internal/syntax/ast/typekey.hpp"

#include <cctype>
#include <cinttypes>
#include <functional>
#include <memory>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace cm::mir {

// 型の幅を数値化（二項演算の結果型決定用）
static int type_width(const hir::TypePtr& type) {
    if (!type)
        return 32;
    switch (type->kind) {
        case hir::TypeKind::ULong:
            return 65;  // ulongは最も広い
        case hir::TypeKind::Long:
            return 64;
        case hir::TypeKind::UInt:
            return 33;
        default:
            return 32;  // int
    }
}

// LHS/RHSの型のうち広い方を返す
static hir::TypePtr wider_type(const hir::TypePtr& lhs, const hir::TypePtr& rhs) {
    return type_width(lhs) >= type_width(rhs) ? lhs : rhs;
}

// コンパイル時定数評価（const folding）
// HIR式がコンパイル時に評価可能な場合、MirConstantを返す
static std::optional<MirConstant> try_const_eval(const hir::HirExpr& expr, LoweringContext& ctx) {
    // リテラルの場合
    if (auto* lit = std::get_if<std::unique_ptr<hir::HirLiteral>>(&expr.kind)) {
        if (*lit) {
            MirConstant c;
            c.type = expr.type ? expr.type : hir::make_int();
            c.value = (*lit)->value;
            return c;
        }
    }

    // 変数参照の場合（既登録のconst変数を伝搬）
    if (auto* var = std::get_if<std::unique_ptr<hir::HirVarRef>>(&expr.kind)) {
        if (*var) {
            auto cv = ctx.get_const_value((*var)->name);
            if (cv)
                return *cv;
        }
    }

    // 単項マイナスの場合
    if (auto* unary = std::get_if<std::unique_ptr<hir::HirUnary>>(&expr.kind)) {
        if (*unary && (*unary)->op == hir::HirUnaryOp::Neg && (*unary)->operand) {
            auto inner = try_const_eval(*(*unary)->operand, ctx);
            if (inner && std::holds_alternative<int64_t>(inner->value)) {
                MirConstant c;
                c.type = inner->type;
                // 被演算子の型幅で2の補数ラップする（folding.cppのeval_unary_opと同じ規則で、-INT_MINはINT_MINへ戻る）
                c.value = const_eval::normalize_int(
                    const_eval::wrapping_neg(std::get<int64_t>(inner->value)), c.type);
                return c;
            }
        }
    }

    // 二項演算の場合（ビット演算、算術演算）
    if (auto* bin = std::get_if<std::unique_ptr<hir::HirBinary>>(&expr.kind)) {
        if (*bin && (*bin)->lhs && (*bin)->rhs) {
            auto lhs = try_const_eval(*(*bin)->lhs, ctx);
            auto rhs = try_const_eval(*(*bin)->rhs, ctx);
            if (lhs && rhs && std::holds_alternative<int64_t>(lhs->value) &&
                std::holds_alternative<int64_t>(rhs->value)) {
                int64_t l = std::get<int64_t>(lhs->value);
                int64_t r = std::get<int64_t>(rhs->value);
                int64_t result = 0;
                bool ok = true;
                // 符号なし型は論理シフト・符号なし除算で畳み込む（folding.cppと同じ規則）
                const bool uns = const_eval::use_unsigned_op(lhs->type, rhs->type);
                switch ((*bin)->op) {
                    case hir::HirBinaryOp::Add:
                        result = l + r;
                        break;
                    case hir::HirBinaryOp::Sub:
                        result = l - r;
                        break;
                    case hir::HirBinaryOp::Mul:
                        result = l * r;
                        break;
                    case hir::HirBinaryOp::Div:
                        if (r != 0)
                            result = uns ? static_cast<int64_t>(static_cast<uint64_t>(l) /
                                                                static_cast<uint64_t>(r))
                                         : l / r;
                        else
                            ok = false;
                        break;
                    case hir::HirBinaryOp::Mod:
                        if (r != 0)
                            result = uns ? static_cast<int64_t>(static_cast<uint64_t>(l) %
                                                                static_cast<uint64_t>(r))
                                         : l % r;
                        else
                            ok = false;
                        break;
                    case hir::HirBinaryOp::BitAnd:
                        result = l & r;
                        break;
                    case hir::HirBinaryOp::BitOr:
                        result = l | r;
                        break;
                    case hir::HirBinaryOp::BitXor:
                        result = l ^ r;
                        break;
                    case hir::HirBinaryOp::Shl:
                        result = l << r;
                        break;
                    case hir::HirBinaryOp::Shr:
                        result = uns ? static_cast<int64_t>(static_cast<uint64_t>(l) >>
                                                            (static_cast<uint64_t>(r) & 63))
                                     : l >> (r & 63);
                        break;
                    default:
                        ok = false;
                        break;
                }
                if (ok) {
                    MirConstant c;
                    // LHS/RHSの型のうち広い方を結果型とする
                    c.type = wider_type(lhs->type, rhs->type);
                    // 型幅へ正規化する（int32のオーバーフローをラップ等。
                    // folding.cppと同じ規則。生のint64値を伝播すると
                    // 表示値と比較結果が実行時セマンティクスと食い違う）
                    c.value = const_eval::normalize_int(result, c.type);
                    return c;
                }
            }
        }
    }

    return std::nullopt;
}

// const の初期化式の値がジェネリック関数の型引数に依存するか（try_const_eval が畳み込む形をたどる）。
// __sizeof__(T) はマーカー型（sizeof_for_T）のリテラルになり、原本での値は単相化で特殊化ごとに置き換わる暫定値である
static bool depends_on_type_param(const hir::HirExpr& expr, const LoweringContext& ctx) {
    if (ctx.generic_param_names.empty()) {
        return false;
    }
    if (std::holds_alternative<std::unique_ptr<hir::HirLiteral>>(expr.kind)) {
        static const std::string kMarker = "sizeof_for_";
        if (!expr.type || expr.type->kind != hir::TypeKind::Generic ||
            expr.type->name.rfind(kMarker, 0) != 0) {
            return false;
        }
        // HIRは型名の形（大文字1文字、大文字と数字）だけでマーカーを付けるため、具体的な構造体（P、V2 等）も含まれる。
        // マーカーの型名（複合型なら型引数を含む）に、この関数の型引数の名前が現れるときだけ依存するとみなす
        const std::string& marked = expr.type->name;
        size_t pos = kMarker.size();
        while (pos < marked.size()) {
            if (!std::isalnum(static_cast<unsigned char>(marked[pos])) && marked[pos] != '_') {
                ++pos;
                continue;
            }
            size_t end = pos;
            while (end < marked.size() &&
                   (std::isalnum(static_cast<unsigned char>(marked[end])) || marked[end] == '_')) {
                ++end;
            }
            if (ctx.generic_param_names.count(marked.substr(pos, end - pos)) > 0) {
                return true;
            }
            pos = end;
        }
        return false;
    }
    if (auto* var = std::get_if<std::unique_ptr<hir::HirVarRef>>(&expr.kind)) {
        return *var && ctx.type_dependent_consts.count((*var)->name) > 0;
    }
    if (auto* unary = std::get_if<std::unique_ptr<hir::HirUnary>>(&expr.kind)) {
        return *unary && (*unary)->operand && depends_on_type_param(*(*unary)->operand, ctx);
    }
    if (auto* bin = std::get_if<std::unique_ptr<hir::HirBinary>>(&expr.kind)) {
        return *bin && (((*bin)->lhs && depends_on_type_param(*(*bin)->lhs, ctx)) ||
                        ((*bin)->rhs && depends_on_type_param(*(*bin)->rhs, ctx)));
    }
    return false;
}

// let文のlowering
void StmtLowering::lower_let(const hir::HirLet& let, LoweringContext& ctx) {
    // move初期化の場合、新しいローカルを作成せずエイリアスとして登録（真のゼロコストmove）
    // is_moveフラグはHIR loweringでMoveExprから初期化された場合に立てられる
    // エイリアスは下の通常経路と等価な場合（初期化元のローカルを宣言型のまま共有できる場合）に限る
    // 宣言型への暗黙変換（インターフェースupcast・ユニオン構築・数値変換・固定長配列→スライス）が要る場合は、通常経路のcoerce_to_expectedで変換して新しいローカルへ格納する
    // static変数は永続領域へ1回だけ初期化する必要があるため、エイリアスにせずstatic経路で下げる
    if (let.is_move && let.init && !let.ctor_call && !let.is_static) {
        if (auto* var_ref = std::get_if<std::unique_ptr<hir::HirVarRef>>(&let.init->kind)) {
            if (*var_ref && !(*var_ref)->is_function_ref && !(*var_ref)->is_closure) {
                auto src_local = ctx.resolve_variable((*var_ref)->name);
                if (src_local && *src_local < ctx.func->locals.size() &&
                    !ctx.needs_implicit_conversion(ctx.func->locals[*src_local].type, let.type)) {
                    // 元の変数を新しい名前で再登録（エイリアス）
                    ctx.register_variable(let.name, *src_local);
                    debug_msg("mir_move_alias", "[MIR] Move alias: '" + let.name + "' -> local " +
                                                    std::to_string(*src_local) + " (same as '" +
                                                    (*var_ref)->name + "')");
                    return;
                }
            }
        }
    }

    // 新しいローカル変数を作成
    // is_const = true なら変更不可、false なら変更可能
    // is_static = true なら関数呼び出し間で値が保持される

    // enum型の場合、Tagged Union構造体型に変換
    // enum型は型名がenum_defsに登録されている
    hir::TypePtr actual_type = let.type;

    if (let.type && !let.type->name.empty() && ctx.enum_defs &&
        ctx.enum_defs->count(let.type->name) &&
        (!ctx.tagged_union_names || ctx.tagged_union_names->count(let.type->name) > 0)) {
        // Q5: 他サイト（context.cpp/base.cpp）と同様にペイロード付きenumのみを__TaggedUnion_構造体へ変換する。値enum（checkerのint解決がenum名をnameへ保持するようになった）を無条件変換すると16バイト構造体ローカルになり値が壊れる
        auto tagged_union_type = std::make_shared<hir::Type>(hir::TypeKind::Struct);
        tagged_union_type->name = "__TaggedUnion_" + let.type->name;
        // 元の型引数を保持（補間ミニパイプラインでのペイロード型復元に使用）
        tagged_union_type->type_args = let.type->type_args;
        actual_type = tagged_union_type;
    }

    LocalId local = ctx.new_local(let.name, actual_type, !let.is_const, true, let.is_static);

    // const変数の場合、初期値をコンパイル時評価する
    // リテラル、const参照、二項演算（ビット演算含む）に対応
    std::optional<MirConstant> const_val;
    if (let.is_const && let.init) {
        const_val = try_const_eval(*let.init, ctx);
        if (const_val) {
            const_val->type = let.type ? let.type : const_val->type;
        }
    }

    // 初期化は宣言した名前を登録する前に下げる（型検査と同じく、初期化子の中の同名の参照は宣言より前に見えていた外側の変数を指す）
    // 先に登録すると、グローバル変数と同名の宣言の初期化子（int g = g + 1; や for (int items in items) の要素取得）が未初期化の自分自身を読んでしまう

    // 場所式のmatch対象（h.opt等）を束縛した一時・matchの変数パターンは照合対象の値の複製で所有しない。
    // 実体の場所を記録して破棄登録せず、実体の所有者だけが破棄する（複製も破棄すると二重破棄になる）
    bool owns_value = true;
    bool bound_as_view = false;
    if (drop::is_view_binding(ctx, let)) {
        owns_value = false;
        MirPlace source{0};
        hir::TypePtr source_type;
        if (expr_lowering->lower_place(let.init.get(), ctx, source, source_type)) {
            ctx.push_statement(
                MirStatement::assign(MirPlace{local}, MirRvalue::use(MirOperand::copy(source))));
            drop::record_borrowed(ctx, local, source);
            bound_as_view = true;
        }
    }
    if (!bound_as_view) {
        lower_let_init(let, local, actual_type, owns_value, ctx);
    }

    // 変数をスコープに登録
    ctx.register_variable(let.name, local);
    // 実体の場所から複製した束縛は、初期化も破棄登録も済んでいる
    if (bound_as_view) {
        return;
    }
    if (const_val) {
        ctx.register_const_value(let.name, *const_val);
        // 型引数に依存する値か（__asm__ の即値に使うと全ての特殊化で暫定値のままになるため、lower_asm が診断する）
        if (depends_on_type_param(*let.init, ctx)) {
            ctx.type_dependent_consts.insert(let.name);
        } else {
            ctx.type_dependent_consts.erase(let.name);
        }
    }

    // デバッグ: 登録した変数を確認
    if (let.type && let.type->kind == hir::TypeKind::Function) {
        debug_msg("mir_let_func_ptr",
                  "[MIR] Registered variable '" + let.name + "' as local " + std::to_string(local));
    }
}

// let文の初期化（static変数のガード付き初期化・ゼロ値の代入・初期化子・コンストラクタ呼び出し）を下げ、デストラクタを持つ型の変数を登録する
// 宣言した名前はまだスコープに登録されていないため、変数自身はlocalで直接参照する
// owns_valueがfalseの束縛（照合対象の値の複製）は破棄登録しない
void StmtLowering::lower_let_init(const hir::HirLet& let, LocalId local,
                                  const hir::TypePtr& actual_type, bool owns_value,
                                  LoweringContext& ctx) {
    // static変数: 格納はゼロ初期化のグローバル（バックエンド側でfunc名_変数名の永続領域）とし、
    // 初期化子は初回到達時に1回だけ実行するガード付き代入として発行する（X1。
    // 従来は初期化コード自体を生成せず、非ゼロ初期値が全スコープで無視されていた）
    if (let.is_static) {
        if (let.init) {
            // ガード用のstatic bool（ゼロ初期化=未初期化）
            LocalId guard =
                ctx.new_local(let.name + "__static_guard", hir::make_bool(), true, false, true);
            LocalId guard_val = ctx.new_temp(hir::make_bool());
            ctx.push_statement(MirStatement::assign(
                MirPlace{guard_val}, MirRvalue::use(MirOperand::copy(MirPlace{guard}))));

            BlockId init_block = ctx.new_block();
            BlockId after_block = ctx.new_block();
            ctx.set_terminator(MirTerminator::switch_int(MirOperand::copy(MirPlace{guard_val}),
                                                         {{0, init_block}}, after_block));

            ctx.switch_to_block(init_block);
            MirConstant true_const;
            true_const.value = true;
            true_const.type = hir::make_bool();
            ctx.push_statement(MirStatement::assign(
                MirPlace{guard}, MirRvalue::use(MirOperand::constant(true_const))));
            // 初期化子は1度だけ評価されるため、中の値からインターフェースへの変換はグローバル変数の初期化子と同じく静的領域へ複製する（ヒープの無い出力先）
            const bool saved_global_initializer = ctx.in_global_initializer;
            ctx.in_global_initializer = true;
            LocalId init_value = expr_lowering->lower_expression(*let.init, ctx);
            // 宣言型への暗黙変換（インターフェースupcast・ユニオン構築・数値変換・固定長配列→スライス）を通常のlet初期化と同じcoerce_to_expectedで挿入する
            init_value = ctx.coerce_to_expected(init_value, ctx.resolve_typedef(let.type));
            ctx.in_global_initializer = saved_global_initializer;
            ctx.push_statement(MirStatement::assign(
                MirPlace{local}, MirRvalue::use(MirOperand::copy(MirPlace{init_value}))));
            ctx.set_terminator(MirTerminator::goto_block(after_block));

            ctx.switch_to_block(after_block);
        }
        return;
    }

    // インターフェース型の変数は値upcastで作るboxの所有者候補にする（所有フラグを偽で初期化し、スコープ退出時の破棄を登録する）
    iface::declare_owner(ctx, local);

    // スライス型の変数で初期値がない場合、空のスライスを作成（容量0の確保。正準ヘルパへ委譲）
    if (!let.init && let.type && let.type->kind == hir::TypeKind::Array &&
        !let.type->array_size.has_value()) {
        expr_lowering->materialize_slice_literal({}, let.type, ctx, MirPlace{local});
        return;
    }

    // 初期化子なしのスカラ宣言（整数・浮動小数・bool・char・文字列・ポインタ・関数ポインタ）にはゼロ値代入をMIRで発行する。
    // 従来はMIR上の初期化が無く、LLVM（jit/native）の素のallocaがスタックゴミを返して、ゼロ初期化されるjs/wasmと挙動が分裂していた。
    // 構造体・ユニオン・固定長配列はLLVM側のzeroInitAggregate memset（H4）とjs側のjsDefaultValueが既にゼロ初期化を担うため対象外
    if (!let.init && !let.ctor_call) {
        // ゼロ値の正準表は関数末尾の暗黙returnと共有する
        hir::TypePtr zero_type = ctx.resolve_typedef(actual_type);
        if (auto zero = LoweringContext::zero_constant_for(zero_type)) {
            ctx.push_statement(MirStatement::assign(
                MirPlace{local}, MirRvalue::use(MirOperand::constant(std::move(*zero)))));
            return;
        }
        // 総称型パラメータ（T）のローカルは単相化まで具体型が決まらず、上の型別ゼロ値もallocaのゼロ初期化も効かないため、ゼロ値マーカー定数を代入して単相化で確定させる
        if (ctx.is_generic_param_type(zero_type)) {
            MirConstant marker;
            marker.type = make_type_param_zero_marker();
            marker.value = int64_t(0);
            ctx.push_statement(MirStatement::assign(
                MirPlace{local}, MirRvalue::use(MirOperand::constant(std::move(marker)))));
        }
    }

    // 初期化子の無い・コンストラクタで初期化する破棄対象の値は宣言の時点でゼロ値にする。
    // 集約のゼロ初期化は関数入口の1回だけのため、ループで宣言へ再び到達すると前の周で破棄済みの値が残り、代入前やスコープ退出の破棄が同じ資源を再び破棄してしまう
    if (!let.init || let.ctor_call) {
        drop::reset_to_zero(ctx, MirPlace{local}, actual_type);
    }

    // コンストラクタ呼び出しがある場合はlet.initをスキップ（コンストラクタが初期化を担当）
    if (let.init && !let.ctor_call) {
        // 配列→ポインタ暗黙変換のチェック
        // 左辺がポインタ型で右辺が配列型の場合、配列の先頭要素へのアドレスを取得
        bool is_array_to_pointer = false;
        if (let.type && let.init->type && let.type->kind == hir::TypeKind::Pointer &&
            let.init->type->kind == hir::TypeKind::Array) {
            is_array_to_pointer = true;
        }

        if (is_array_to_pointer) {
            // 配列変数への参照を取得
            if (auto* var_ref = std::get_if<std::unique_ptr<hir::HirVarRef>>(&let.init->kind)) {
                auto arr_local = ctx.resolve_variable((*var_ref)->name);
                if (arr_local) {
                    // 配列の先頭要素(&arr[0])へのRefを生成
                    // インデックス0のための一時変数
                    LocalId idx_zero = ctx.new_temp(hir::make_int());
                    MirConstant zero_const;
                    zero_const.value = int64_t(0);
                    zero_const.type = hir::make_int();
                    ctx.push_statement(MirStatement::assign(
                        MirPlace{idx_zero}, MirRvalue::use(MirOperand::constant(zero_const))));

                    // &arr[0] を生成
                    MirPlace arr_elem{*arr_local};
                    arr_elem.projections.push_back(PlaceProjection::index(idx_zero));

                    ctx.push_statement(
                        MirStatement::assign(MirPlace{local}, MirRvalue::ref(arr_elem, false)));
                } else {
                    // フォールバック: 通常のlowering
                    LocalId init_value = expr_lowering->lower_expression(*let.init, ctx);
                    ctx.push_statement(MirStatement::assign(
                        MirPlace{local}, MirRvalue::use(MirOperand::copy(MirPlace{init_value}))));
                }
            } else {
                // 変数参照でない場合は通常処理
                LocalId init_value = expr_lowering->lower_expression(*let.init, ctx);
                ctx.push_statement(MirStatement::assign(
                    MirPlace{local}, MirRvalue::use(MirOperand::copy(MirPlace{init_value}))));
            }
        } else {
            // スライスへの配列リテラル初期化をチェック
            bool is_slice_init_from_array = false;
            if (let.type && let.type->kind == hir::TypeKind::Array &&
                !let.type->array_size.has_value()) {
                // 左辺がスライス（動的配列）
                if (let.init->type && let.init->type->kind == hir::TypeKind::Array &&
                    let.init->type->array_size.has_value()) {
                    // 右辺が静的配列（配列リテラル）
                    is_slice_init_from_array = true;
                }
            }

            if (is_slice_init_from_array) {
                if (auto* arr_lit =
                        std::get_if<std::unique_ptr<hir::HirArrayLiteral>>(&let.init->kind)) {
                    // 配列リテラルからスライスへの初期化（cm_slice_new+要素push。正準ヘルパへ委譲）
                    expr_lowering->materialize_slice_literal((*arr_lit)->elements, let.type, ctx,
                                                             MirPlace{local});
                } else {
                    // 配列リテラルでない場合（変数参照など）はcm_array_to_sliceでヒープスライスへ変換して格納
                    LocalId init_value = expr_lowering->lower_expression(*let.init, ctx);
                    ctx.materialize_array_to_slice(MirPlace{init_value}, let.init->type, let.type,
                                                   MirPlace{local});
                }
            } else {
                // 通常の初期化
                LocalId init_value = expr_lowering->lower_expression(*let.init, ctx);

                // クロージャ情報を新しい変数にコピー
                if (init_value < ctx.func->locals.size()) {
                    auto& init_decl = ctx.func->locals[init_value];
                    if (init_decl.is_closure && !init_decl.captured_locals.empty()) {
                        auto& new_decl = ctx.func->locals[local];
                        new_decl.is_closure = true;
                        new_decl.closure_func_name = init_decl.closure_func_name;
                        new_decl.captured_locals = init_decl.captured_locals;
                        debug_msg("mir_closure_copy",
                                  "[MIR] Copied closure info to local " + std::to_string(local) +
                                      " from local " + std::to_string(init_value) +
                                      ", func=" + new_decl.closure_func_name + ", captures=" +
                                      std::to_string(new_decl.captured_locals.size()));
                    }
                }

                // デバッグ: 型を確認
                if (let.type) {
                    debug_msg("mir_let_type", "[MIR] Let variable '" + let.name +
                                                  "' has type kind: " +
                                                  std::to_string(static_cast<int>(let.type->kind)));
                }

                // デバッグ: 関数ポインタ型の初期化を確認
                if (let.type && let.type->kind == hir::TypeKind::Function) {
                    debug_msg("mir_let_func_ptr", "[MIR] Function pointer initialization: local " +
                                                      std::to_string(local) + " = copy(local " +
                                                      std::to_string(init_value) + ")");

                    // 実際にステートメントを生成
                    auto stmt = MirStatement::assign(
                        MirPlace{local}, MirRvalue::use(MirOperand::copy(MirPlace{init_value})));
                    debug_msg("mir_let_func_ptr",
                              "[MIR] Created assign statement for local " + std::to_string(local));
                    ctx.push_statement(std::move(stmt));
                    debug_msg("mir_let_func_ptr", "[MIR] Pushed statement to context");

                    // 現在のブロックを確認
                    auto* block = ctx.get_current_block();
                    if (block) {
                        debug_msg("mir_let_func_ptr", "[MIR] Current block has " +
                                                          std::to_string(block->statements.size()) +
                                                          " statements");
                    } else {
                        debug_msg("mir_let_func_ptr", "[MIR] ERROR: No current block!");
                    }
                } else {
                    // デバッグ: 通常の初期化
                    if (let.name == "result") {
                        auto* block = ctx.get_current_block();
                        if (block) {
                            debug_msg("mir_result_init",
                                      "[MIR] Before 'result' init, block has " +
                                          std::to_string(block->statements.size()) + " statements");
                        }
                    }
                    // 変換統一ドライバ第1段: numeric/ユニオン構築（タグ+ペイロード。直接storeするとタグ未設定でasパニック・is誤判定）/固定長配列→スライスをcoerce_to_expected 1系統で挿入する
                    hir::TypePtr resolved_let_type = ctx.resolve_typedef(let.type);
                    init_value = ctx.coerce_to_expected(init_value, resolved_let_type);
                    // インターフェース値の所有者候補は値upcastで作ったboxの所有を記録しながら書き込む
                    if (!iface::assign_owner(ctx, local, init_value, let.init.get(), false)) {
                        ctx.push_statement(MirStatement::assign(
                            MirPlace{local},
                            MirRvalue::use(MirOperand::copy(MirPlace{init_value}))));
                    }
                    if (let.name == "result") {
                        auto* block = ctx.get_current_block();
                        if (block) {
                            debug_msg("mir_result_init",
                                      "[MIR] After 'result' init, block has " +
                                          std::to_string(block->statements.size()) + " statements");
                        }
                    }
                }
            }
        }
    }

    // コンストラクタ呼び出しがある場合
    if (let.ctor_call) {
        // コンストラクタ呼び出しはHirCall形式
        if (auto* call = std::get_if<std::unique_ptr<hir::HirCall>>(&let.ctor_call->kind)) {
            const auto& hir_call = **call;

            // 引数をlowering
            std::vector<MirOperandPtr> args;

            // HIRのctor_call.argsには既にthis（変数への参照）が含まれている
            // 最初の引数は変数自身への参照なので、アドレスを渡す（selfはポインタ型）
            bool first_arg = true;
            for (const auto& arg : hir_call.args) {
                if (first_arg) {
                    // 最初の引数（this/self）はアドレスを渡す
                    hir::TypePtr local_type = let.type;
                    LocalId ref_temp = ctx.new_temp(hir::make_pointer(local_type));
                    ctx.push_statement(MirStatement::assign(
                        MirPlace{ref_temp}, MirRvalue::ref(MirPlace{local}, false)));
                    args.push_back(MirOperand::copy(MirPlace{ref_temp}));
                    first_arg = false;
                } else {
                    // 残りの引数を通常通りlowering
                    LocalId arg_local = expr_lowering->lower_expression(*arg, ctx);
                    args.push_back(MirOperand::copy(MirPlace{arg_local}));
                }
            }

            // コンストラクタ関数呼び出しを生成
            BlockId success_block = ctx.new_block();
            auto func_operand = MirOperand::function_ref(hir_call.func_name);

            auto call_term = std::make_unique<MirTerminator>();
            call_term->kind = MirTerminator::Call;
            call_term->data = MirTerminator::CallData{std::move(func_operand),
                                                      std::move(args),
                                                      std::nullopt,  // コンストラクタは戻り値なし
                                                      success_block,
                                                      std::nullopt,
                                                      "",
                                                      "",
                                                      false};  // 通常の関数呼び出し
            ctx.set_terminator(std::move(call_term));
            ctx.switch_to_block(success_block);
        }
    }

    // matchのペイロード束縛は所有者の破棄と重ならないかを判定する（所有しないビューは登録しない）
    owns_value = owns_value && drop::let_owns_value(ctx, let, local);
    if (!owns_value) {
        return;
    }

    // デストラクタを持つ型の変数を登録
    if (let.type && let.type->kind == hir::TypeKind::Struct) {
        std::string type_name = let.type->name;

        // ジェネリック型は関数名ドメインの正準接頭辞で登録する（Vector<Vector<int>> ->
        // Vector__Vector$1$3$int。移行計画①: 手組み再帰マングルの曖昧フラット名を廃止）
        if (!let.type->type_args.empty()) {
            type_name = ast::typekey::fn_prefix_from_tree(*let.type);
        }

        if (ctx.has_destructor(type_name)) {
            ctx.register_destructor_var(local, type_name);
        }
    }

    // 固定長配列・タグ付きenumは内包値の破棄が必要なら破棄名で登録する（構造体の登録は上で済んでいる）
    drop::register_aggregate_local(ctx, local, actual_type);
}

}  // namespace cm::mir
