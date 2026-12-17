// グローバル変数の実行時の初期化。
// 定数だけで決まらない初期化子（関数呼び出し・スライス・インターフェース値等）を宣言順に評価する初期化関数（kGlobalInitFunction）を合成し、入口の関数の先頭から呼ぶ。
// 静的な初期値を出力しない出力先（JS）では、定数だけの初期化子もこの関数が実行時の初期化子より先に評価する。
// 初期化関数は実行済みの印（kGlobalInitDoneVar）を見て2回目以降の呼び出しを素通りするため、入口の関数をプログラムから再び呼んでもグローバル変数の現在の値を上書きしない

#include "internal/base/i18n.hpp"
#include "internal/mir/lowering/iface/ownership.hpp"
#include "internal/mir/lowering/lowering.hpp"

#include <filesystem>
#include <memory>
#include <optional>
#include <set>
#include <string>
#include <utility>
#include <vector>

namespace cm::mir {

namespace {

// 関数が#[test]関数か（テストモードは各テスト関数を独立した入口として実行する）
bool is_test_function(const hir::HirFunction& func) {
    for (const auto& attr : func.attributes) {
        if (attr == "test") {
            return true;
        }
    }
    return false;
}

// 引数なし・戻り値なしの関数呼び出しを終端に置き、続きのブロックへ移る
void emit_void_call(LoweringContext& ctx, const std::string& callee) {
    const BlockId next = ctx.new_block();
    auto call_term = std::make_unique<MirTerminator>();
    call_term->kind = MirTerminator::Call;
    call_term->data = MirTerminator::CallData{MirOperand::function_ref(callee),
                                              {},
                                              std::nullopt,  // void戻り値
                                              next,
                                              std::nullopt,
                                              "",
                                              "",
                                              false};
    ctx.set_terminator(std::move(call_term));
    ctx.switch_to_block(next);
}

// 幅と符号の違いを格納の前に変換する整数型か
bool is_integer_kind(hir::TypeKind kind) {
    switch (kind) {
        case hir::TypeKind::Tiny:
        case hir::TypeKind::UTiny:
        case hir::TypeKind::Short:
        case hir::TypeKind::UShort:
        case hir::TypeKind::Int:
        case hir::TypeKind::UInt:
        case hir::TypeKind::Long:
        case hir::TypeKind::ULong:
        case hir::TypeKind::ISize:
        case hir::TypeKind::USize:
            return true;
        default:
            return false;
    }
}

// 初期化子の整数の値を、宣言型の幅と符号へ変換する（10.3節の2の補数の折り返しと同じ値）。
// ローカル変数への格納と違い、グローバル変数への格納はコード生成が幅を合わせないため、
// 宣言型より広い値（`tiny g = x | (0 as usize);` など）をそのまま格納すると、後ろに置かれた変数まで上書きする
LocalId convert_integer_to_declared(LoweringContext& ctx, LocalId value,
                                    const hir::TypePtr& declared) {
    if (!declared || value >= ctx.func->locals.size()) {
        return value;
    }
    const hir::TypePtr dest = ctx.resolve_typedef(declared);
    const hir::TypePtr src = ctx.resolve_typedef(ctx.func->locals[value].type);
    if (!dest || !src || dest->kind == src->kind || !is_integer_kind(dest->kind) ||
        !is_integer_kind(src->kind)) {
        return value;
    }
    const LocalId converted = ctx.new_temp(dest);
    ctx.push_statement(MirStatement::assign(
        MirPlace{converted}, MirRvalue::cast(MirOperand::copy(MirPlace{value}), dest)));
    return converted;
}

MirConstant guard_flag_constant(bool value) {
    MirConstant c;
    c.value = value;
    c.type = hir::make_bool();
    return c;
}

}  // namespace

void MirLowering::emit_global_init_call(const hir::HirFunction& func, LoweringContext& ctx,
                                        bool is_top_level) {
    if (!is_top_level || func.is_extern) {
        return;
    }
    const bool is_entry = func.name == global_init_policy_.entry_function;
    if (!is_entry && !is_test_function(func)) {
        return;
    }
    if (is_entry) {
        global_init_entry_found_ = true;
    }
    if (!global_init_function_needed_) {
        return;
    }
    emit_void_call(ctx, kGlobalInitFunction);
}

void MirLowering::emit_global_initializer(LoweringContext& ctx, const MirGlobalVar& gv) {
    if (!gv.type || !gv.init_expr) {
        return;
    }
    // 初期化関数は1回だけ実行されるため、初期化子の中の値からインターフェースへの変換は、ヒープの無い出力先で静的領域へ複製する
    const bool saved_global_initializer = ctx.in_global_initializer;
    ctx.in_global_initializer = true;
    emit_global_initializer_body(ctx, gv);
    ctx.in_global_initializer = saved_global_initializer;
}

void MirLowering::emit_global_initializer_body(LoweringContext& ctx, const MirGlobalVar& gv) {
    auto gtype = resolve_typedef(gv.type);
    auto gid_opt = ctx.resolve_variable(gv.name);
    if (!gid_opt) {
        return;
    }
    const LocalId gid = *gid_opt;
    // 型名なしの構造体リテラル（JsonArena arena = { count: 0 }; 等）は
    // 無名構造体一時の型解決ができずコード生成が壊れるため、フィールド単位の代入へ分解する
    if (gtype && gtype->kind == hir::TypeKind::Struct) {
        if (auto* lit_ptr =
                std::get_if<std::unique_ptr<hir::HirStructLiteral>>(&gv.init_expr->kind)) {
            if (*lit_ptr && (*lit_ptr)->type_name.empty()) {
                for (const auto& field : (*lit_ptr)->fields) {
                    if (!field.value) {
                        continue;
                    }
                    auto fidx = ctx.get_field_index(gtype->name, field.name);
                    if (!fidx) {
                        continue;
                    }
                    LocalId fval = expr_lowering.lower_expression(*field.value, ctx);
                    MirPlace fplace{gid};
                    fplace.projections.push_back(PlaceProjection::field(*fidx));
                    ctx.push_statement(MirStatement::assign(
                        fplace, MirRvalue::use(MirOperand::copy(MirPlace{fval}))));
                }
                return;
            }
        }
    }
    LocalId init_val = expr_lowering.lower_expression(*gv.init_expr, ctx);
    hir::TypePtr vt =
        (init_val < ctx.func->locals.size()) ? ctx.func->locals[init_val].type : nullptr;
    if (vt) {
        vt = ctx.resolve_typedef(vt);
    }
    const bool gtype_is_slice =
        gtype && gtype->kind == hir::TypeKind::Array && !gtype->array_size.has_value();
    if (gtype_is_slice && vt && vt->kind == hir::TypeKind::Array && vt->array_size.has_value()) {
        // スライス型グローバルへ固定長配列で実体化された初期化子は
        // cm_array_to_sliceでヒープスライスへ変換して格納（正準ヘルパへ委譲）
        ctx.materialize_array_to_slice(MirPlace{init_val}, vt, gtype, MirPlace{gid});
    } else {
        // 宣言型への暗黙変換（インターフェースupcastのfat pointer構築・ユニオン構築・数値変換）をlet初期化と同じcoerce_to_expectedで挿入する
        // 変換せずに格納すると、インターフェース値のvtableが未設定のままディスパッチでクラッシュし、ユニオンはタグ未設定・浮動小数は整数ビットの再解釈になる
        init_val = ctx.coerce_to_expected(init_val, gtype);
        init_val = convert_integer_to_declared(ctx, init_val, gtype);
        ctx.push_statement(MirStatement::assign(
            MirPlace{gid}, MirRvalue::use(MirOperand::copy(MirPlace{init_val}))));
    }
}

void MirLowering::synthesize_global_init_function() {
    build_global_init_function();
    // 静的な初期値を出力しない出力先（JS）は、静的な評価を初期化関数の評価順を決めるためだけに使ったため、合成の後に捨てる（コード生成は全ての初期化子を初期化関数で評価する）
    if (!global_init_policy_.static_data) {
        for (auto& gv : mir_program.global_vars) {
            if (gv) {
                gv->static_init.reset();
            }
        }
    }
}

void MirLowering::build_global_init_function() {
    if (!global_init_function_needed_) {
        return;
    }

    // OSの無い出力先で入口の関数が無いときは、初期化子を黙って実行しないままにせず、初期化子の位置でエラーにする
    if (global_init_policy_.require_entry && !global_init_entry_found_) {
        // importしたモジュールの変数は、修飾なしの名前（g）とモジュールの名前空間の修飾名（drv::g）の2つで、モジュールのソースの別々の複製から登録される。
        // 同じソースファイルの同じ変数は1回だけ報告する。修飾名からはモジュールの名前空間（ファイル名の語幹）の部分だけを除いて比べ、
        // 別の名前空間にある同名の変数（inner::level と level など）のエラーは除かない
        std::set<std::pair<std::string, std::string>> reported;
        for (const auto& gv : mir_program.global_vars) {
            if (!gv || !gv->needs_runtime_init()) {
                continue;
            }
            const std::string file = resolve_source_file(gv->init_expr->span.start);
            std::string name = gv->name;
            const std::string module_ns = std::filesystem::path(file).stem().string() + "::";
            if (!file.empty() && name.rfind(module_ns, 0) == 0) {
                name = name.substr(module_ns.size());
            }
            if (!reported.emplace(file, name).second) {
                continue;
            }
            report_error(gv->init_expr->span,
                         i18n::msgf(i18n::MsgId::MirGlobalInitNeedsEntry, gv->name,
                                    global_init_policy_.entry_function));
        }
        return;
    }

    // 実行済みの印（初期値false）。ユーザーの関数のloweringの後に追加し、各関数のローカルへの登録を増やさない
    auto done_var = std::make_unique<MirGlobalVar>();
    done_var->name = kGlobalInitDoneVar;
    done_var->type = hir::make_bool();
    done_var->init_value = std::make_unique<MirConstant>(guard_flag_constant(false));
    global_var_names.insert(done_var->name);
    mir_program.global_vars.push_back(std::move(done_var));

    auto func = std::make_unique<MirFunction>();
    func->name = kGlobalInitFunction;
    // 入口の関数と同じモジュールへ置く（モジュール分割時にグローバル変数の定義を持つモジュールと揃える）
    for (const auto& f : mir_program.functions) {
        if (f && !f->is_extern && f->name == global_init_policy_.entry_function) {
            func->source_file = f->source_file;
            func->module_path = f->module_path;
            break;
        }
    }
    func->return_local = func->add_local("@return", hir::make_void(), true, false);
    func->entry_block = func->add_block();

    LoweringContext ctx(func.get());
    setup_drop_context(ctx);
    ctx.switch_to_block(func->entry_block);

    // グローバル変数をスコープに登録する（通常の関数のloweringと同じくis_globalのローカルとして）
    for (const auto& gv : mir_program.global_vars) {
        if (!gv || ctx.resolve_variable(gv->name)) {
            continue;
        }
        LocalId gv_id = ctx.new_local(gv->name, gv->type, !gv->is_const, true, false, true);
        ctx.register_variable(gv->name, gv_id);
    }
    const auto done_id = ctx.resolve_variable(kGlobalInitDoneVar);
    if (!done_id) {
        return;
    }

    // 実行済みなら何もせずに戻る
    const LocalId done_flag = ctx.new_temp(hir::make_bool());
    ctx.push_statement(MirStatement::assign(MirPlace{done_flag},
                                            MirRvalue::use(MirOperand::copy(MirPlace{*done_id}))));
    const BlockId init_block = ctx.new_block();
    const BlockId exit_block = ctx.new_block();
    ctx.set_terminator(MirTerminator::switch_int(MirOperand::copy(MirPlace{done_flag}),
                                                 {{1, exit_block}}, init_block));
    ctx.switch_to_block(exit_block);
    ctx.set_terminator(MirTerminator::return_value());

    // 初期化子の評価中に入口の関数が再び呼ばれても初期化をやり直さないよう、評価の前に印を立てる
    ctx.switch_to_block(init_block);
    ctx.push_statement(MirStatement::assign(
        MirPlace{*done_id}, MirRvalue::use(MirOperand::constant(guard_flag_constant(true)))));

    // 宣言順に評価する（後の初期化子が先のグローバル変数の値を読めるようにする）。
    // 初期化子の一時値は格納先のグローバル変数が引き継ぐため、文単位の一時値の破棄も関数末尾の破棄も行わない
    // 静的な初期値を出力しない出力先（JS）では、定数だけの初期化子を先に評価し、実行時の初期化子から見える値を静的な初期値を持つ出力先と揃える
    if (!global_init_policy_.static_data) {
        for (const auto& gv : mir_program.global_vars) {
            if (gv && gv->init_expr && gv->static_init) {
                emit_global_initializer(ctx, *gv);
            }
        }
    }
    for (const auto& gv : mir_program.global_vars) {
        if (gv && gv->needs_runtime_init()) {
            emit_global_initializer(ctx, *gv);
        }
    }
    auto* current = ctx.get_current_block();
    if (current && !current->terminator) {
        ctx.set_terminator(MirTerminator::return_value());
    }

    // インターフェース値が所有するboxの所有を確定する（関数の本体と同じ後処理）
    iface::finalize(ctx);

    mir_program.functions.push_back(std::move(func));
}

}  // namespace cm::mir
