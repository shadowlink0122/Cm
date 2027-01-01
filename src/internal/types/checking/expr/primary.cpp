// ============================================================
// TypeChecker 実装 - 式型推論のディスパッチとリテラル・構造体リテラル・識別子の推論、move状態の追跡
// ============================================================

#include "internal/base/format/text.hpp"
#include "internal/base/i18n.hpp"
#include "internal/types/type_checker.hpp"

#include <algorithm>
#include <functional>
#include <memory>
#include <optional>
#include <set>
#include <string>
#include <unordered_set>
#include <utility>
#include <vector>

namespace cm {

ast::TypePtr TypeChecker::infer_type(ast::Expr& expr) {
    debug::tc::log(debug::tc::Id::CheckExpr, "", debug::Level::Trace);

    // エラー表示用に現在の式のSpanを保存
    current_span_ = expr.span;

    ast::TypePtr inferred_type;

    if (auto* lit = expr.as<ast::LiteralExpr>()) {
        inferred_type = infer_literal(*lit);
    } else if (auto* ident = expr.as<ast::IdentExpr>()) {
        inferred_type = infer_ident(*ident);
    } else if (auto* binary = expr.as<ast::BinaryExpr>()) {
        inferred_type = infer_binary(*binary);
    } else if (auto* unary = expr.as<ast::UnaryExpr>()) {
        inferred_type = infer_unary(*unary);
    } else if (auto* call = expr.as<ast::CallExpr>()) {
        inferred_type = infer_call(*call);
    } else if (auto* member = expr.as<ast::MemberExpr>()) {
        inferred_type = infer_member(*member);
    } else if (auto* ternary = expr.as<ast::TernaryExpr>()) {
        inferred_type = infer_ternary(*ternary);
    } else if (auto* idx = expr.as<ast::IndexExpr>()) {
        inferred_type = infer_index(*idx);
    } else if (auto* slice = expr.as<ast::SliceExpr>()) {
        inferred_type = infer_slice(*slice);
    } else if (auto* match_expr = expr.as<ast::MatchExpr>()) {
        inferred_type = infer_match(*match_expr);
    } else if (auto* array_lit = expr.as<ast::ArrayLiteralExpr>()) {
        inferred_type = infer_array_literal(*array_lit);
    } else if (auto* struct_lit = expr.as<ast::StructLiteralExpr>()) {
        // 型名が無く、期待型も伝わっていない無名リテラル（auto p = {x: 1}; 等）は構造体の型を決められないため拒否する
        // 見逃すとエラー型のまま後段へ進み、参照しなければ無診断で通り、関数へ渡すとコード生成の検証エラーになる
        // ジェネリック関数の実引数として後から期待型が決まり得るリテラルは、束縛が済むまで診断を保留する（DeferredUntypedLiterals）
        if (struct_lit->type_name.empty() && !expr.type &&
            deferred_untyped_literals_.count(&expr) == 0) {
            error(expr.span, i18n::msg(i18n::MsgId::TcCannotInferAnonymousStructLiteral));
        }
        inferred_type = infer_struct_literal(*struct_lit);
    } else if (auto* lambda_expr = expr.as<ast::LambdaExpr>()) {
        inferred_type = infer_lambda(*lambda_expr);
    } else if (auto* sizeof_expr = expr.as<ast::SizeofExpr>()) {
        // sizeof(型)の場合、型が有効かチェック
        // 無効な場合は変数として解釈を試みる
        if (sizeof_expr->target_type) {
            // sizeof(typeof(x)): typeof 型を被演算式の具体型へ解決してからサイズを求める（局所処理調査B系）
            sizeof_expr->target_type = resolve_typeof(sizeof_expr->target_type);
            auto& target_type = sizeof_expr->target_type;
            // 構造体型として解析されたが、実際には変数かもしれない
            if (target_type->kind == ast::TypeKind::Struct) {
                std::string name = target_type->name;
                // typedefや構造体として定義されているかチェック
                bool is_valid_type = false;
                if (typedef_defs_.count(name) > 0) {
                    is_valid_type = true;
                } else if (struct_defs_.count(name) > 0) {
                    is_valid_type = true;
                }

                if (!is_valid_type) {
                    // 変数として解決を試みる
                    auto sym = scopes_.current().lookup(name);
                    if (sym && sym->type && sym->type->kind != ast::TypeKind::Error) {
                        // 変数として有効 - target_exprを設定
                        sizeof_expr->target_expr = ast::make_ident(name, {});
                        sizeof_expr->target_expr->type = sym->type;
                        sizeof_expr->target_type = nullptr;
                    }
                }
            } else if (target_type->kind == ast::TypeKind::Array) {
                // A2: Ident[N] が「型の配列」ではなく「変数の添字」の場合の救済。
                // sizeof(a[0]) は配列型 Array(Struct("a"),0) と解析されるが a が変数（配列/スライス）なら
                // a[0] は要素であり要素型のサイズを返すべき（従来は要素数0の配列サイズ計算で無診断の0を返していた）。
                // 最内の被要素名を辿り、その名が型でなく変数を指すなら添字段数だけ要素型を剥がす
                int idx_depth = 0;
                ast::Type* inner = target_type.get();
                while (inner && inner->kind == ast::TypeKind::Array) {
                    ++idx_depth;
                    inner = inner->element_type.get();
                }
                if (inner && inner->kind == ast::TypeKind::Struct) {
                    const std::string base = inner->name;
                    const bool is_valid_type =
                        typedef_defs_.count(base) > 0 || struct_defs_.count(base) > 0;
                    if (!is_valid_type) {
                        auto sym = scopes_.current().lookup(base);
                        if (sym && sym->type) {
                            ast::TypePtr elem = sym->type;
                            bool ok = true;
                            for (int d = 0; d < idx_depth && ok; ++d) {
                                auto r = resolve_typedef(elem);
                                if (r && r->kind == ast::TypeKind::Array && r->element_type) {
                                    elem = r->element_type;
                                } else {
                                    ok = false;
                                }
                            }
                            if (ok && elem && elem->kind != ast::TypeKind::Error) {
                                mark_variable_initialized(base);
                                sizeof_expr->target_type = elem;
                            }
                        }
                    }
                }
            }
        }
        // sizeof(式) の場合は式の型チェックを行う（コンパイル時のメタ情報取得であり値は読まないため、未初期化チェックの対象外）
        if (sizeof_expr->target_expr) {
            if (auto* target_ident = sizeof_expr->target_expr->as<ast::IdentExpr>()) {
                mark_variable_initialized(target_ident->name);
            }
            infer_type(*sizeof_expr->target_expr);
        }
        // sizeof は常に uint (符号なし整数) を返す
        inferred_type = ast::make_uint();
    } else if (auto* alignof_expr = expr.as<ast::AlignofExpr>()) {
        // __alignof__(x) の変数救済（局所処理調査A6）: sizeofと同様、型として解析された名前が型でなければ変数として解決し、その静的型へ置き換える（アラインは型のみで決まるため式の保持は不要）。従来は未解決名の既定アライン8を無診断で返していた
        if (alignof_expr->target_type && alignof_expr->target_type->kind == ast::TypeKind::Struct) {
            const std::string name = alignof_expr->target_type->name;
            const bool is_valid_type =
                typedef_defs_.count(name) > 0 || struct_defs_.count(name) > 0;
            if (!is_valid_type) {
                // enum名・ジェネリックパラメータ名等の非変数はsizeofと同様そのまま残す（HIRが型として評価する）
                auto sym = scopes_.current().lookup(name);
                if (sym && sym->type && sym->type->kind != ast::TypeKind::Error) {
                    mark_variable_initialized(name);
                    alignof_expr->target_type = sym->type;
                }
            }
        }
        // alignof は常に uint を返す
        inferred_type = ast::make_uint();
    } else if (auto* typeof_expr = expr.as<ast::TypeofExpr>()) {
        // typeof(式) - 式の型を推論（メタ情報取得のため未初期化チェックの対象外）
        if (typeof_expr->target_expr) {
            if (auto* target_ident = typeof_expr->target_expr->as<ast::IdentExpr>()) {
                mark_variable_initialized(target_ident->name);
            }
            infer_type(*typeof_expr->target_expr);
            // typeof自体は型を返すが、ここでは式としてerrorを返す
            // (typeofは通常、型コンテキストで使用される)
        }
        inferred_type = ast::make_error();
    } else if (auto* typename_expr = expr.as<ast::TypenameOfExpr>()) {
        // __typename__(型) または __typename__(式) - 文字列を返す（メタ情報取得のため未初期化チェックの対象外）
        if (typename_expr->target_expr) {
            if (auto* target_ident = typename_expr->target_expr->as<ast::IdentExpr>()) {
                mark_variable_initialized(target_ident->name);
            }
            infer_type(*typename_expr->target_expr);
        }
        inferred_type = ast::make_string();
    } else if (auto* cast_expr = expr.as<ast::CastExpr>()) {
        // キャスト式: expr as Type / 型判別式: expr is Type
        // オペランドの型を推論
        ast::TypePtr operand_type;
        if (cast_expr->operand) {
            operand_type = infer_type(*cast_expr->operand);
        }
        if (cast_expr->type_check) {
            // is はユニオン型の値にのみ使用できる。対象型は変種のいずれかであること
            auto resolved = resolve_typedef(operand_type);
            auto variants = ast::union_variant_types(resolved);
            if (!resolved || resolved->kind != ast::TypeKind::Union || variants.empty()) {
                error(expr.span,
                      i18n::msgf(i18n::MsgId::TypeIsCanOnlyBeUsed,
                                 (operand_type ? ast::type_to_string(*operand_type)
                                               : i18n::msg(i18n::MsgId::TypeLabelUnknown))));
            } else if (cast_expr->target_type) {
                // typedef別名（IntSlice = int[] 等）の対象型・変種は実体解決してから照合する（従来は未解決名の文字列比較で誤拒否）
                auto tgt_resolved = resolve_typedef(cast_expr->target_type);
                const std::string target_key =
                    ast::type_to_string(*(tgt_resolved ? tgt_resolved : cast_expr->target_type));
                std::string target_name = ast::type_to_string(*cast_expr->target_type);
                bool found = false;
                for (const auto& v : variants) {
                    if (!v) {
                        continue;
                    }
                    auto vr = resolve_typedef(v);
                    if (ast::type_to_string(*(vr ? vr : v)) == target_key) {
                        found = true;
                        break;
                    }
                }
                if (!found) {
                    error(expr.span, i18n::msgf(i18n::MsgId::TypeTheTargetTypeIsNot, target_name));
                }
            }
            inferred_type = ast::make_bool();
        } else {
            // as typeof(x): 対象型が typeof スタブなら被演算式の具体型へ解決する（局所処理調査B系。原型ノードを差し替えて後段のloweringも具体型を見る）
            if (cast_expr->target_type) {
                cast_expr->target_type = resolve_typeof(cast_expr->target_type);
            }
            // ターゲット型を返す
            inferred_type = cast_expr->target_type;
            // キャプチャ付きクロージャのキャストは、対象型によらずキャプチャ環境を持たない関数ポインタ値を生むため拒否する。
            // spawn(f as void*) ではキャプチャ引数の位置にスレッド引数が入り、f as int*(int) を束縛した変数の呼び出しではキャプチャ引数が欠けて、どちらも無診断で誤った値を読んでいた。
            // moveと関数型への&は値をそのまま渡すだけなので剥がして判定し（&f as void* の形）、キャプチャしないラムダと名前付き関数のキャストは従来どおり受理する。
            // クロージャ変数の追跡は名前単位のため、被演算子が関数型の値である場合に限る（同名のvoid*パラメータ等を誤って拒否しない）
            const auto cast_operand_type = resolve_typedef(operand_type);
            // キャプチャ付きクロージャとして拒否したキャストは、後続のインターフェースのキャスト検査で重ねて診断しない
            bool closure_cast_rejected = false;
            if (cast_expr->operand && cast_expr->target_type && cast_operand_type &&
                cast_operand_type->kind == ast::TypeKind::Function) {
                const ast::Expr* cast_source = cast_expr->operand.get();
                while (cast_source) {
                    if (const auto* moved = cast_source->as<ast::MoveExpr>()) {
                        cast_source = moved->operand.get();
                        continue;
                    }
                    const auto* addr = cast_source->as<ast::UnaryExpr>();
                    if (addr && addr->op == ast::UnaryOp::AddrOf) {
                        cast_source = addr->operand.get();
                        continue;
                    }
                    break;
                }
                if (cast_source && is_capturing_closure_expr(*cast_source)) {
                    error(expr.span.is_empty() ? current_span_ : expr.span,
                          i18n::msgf(i18n::MsgId::TcCannotCastCapturingClosure,
                                     ast::type_to_string(*cast_expr->target_type)));
                    closure_cast_rejected = true;
                }
            }
            // インターフェース値・ポインタからのダウンキャストと、未実装型からインターフェースへのupcastを拒否する（fat pointerのビット再解釈でゴミ値になるため）
            if (!closure_cast_rejected &&
                check_interface_cast(operand_type, cast_expr->target_type, expr.span)) {
                inferred_type = ast::make_error();
            }
            // 配列型へのasキャストは未対応として診断する（局所処理調査A3の追補）。
            // as int[N]が型として正しくパースされるようになった一方、キャスト実体（スカラ→配列・固定長→スライスのas形）はloweringに存在せず無診断のゴミ値になるため、暗黙変換（代入・呼び出しの固定長→スライス）へ誘導する。ユニオンからの変種取り出し（IS v; v as int[]等）は下のZ4検査が扱う
            {
                auto tgt_resolved0 = resolve_typedef(cast_expr->target_type);
                auto op_resolved0 = resolve_typedef(operand_type);
                if (tgt_resolved0 && tgt_resolved0->kind == ast::TypeKind::Array && op_resolved0 &&
                    op_resolved0->kind != ast::TypeKind::Union &&
                    op_resolved0->kind != ast::TypeKind::Error &&
                    ast::type_to_string(*tgt_resolved0) != ast::type_to_string(*op_resolved0)) {
                    error(expr.span, i18n::msgf(i18n::MsgId::TcCastToArrayUnsupported,
                                                ast::type_to_string(*tgt_resolved0),
                                                ast::type_to_string(*op_resolved0)));
                }
            }
            // ユニオン値のasダウンキャストは変種のいずれかであること（Z4穴2）。
            // isには同検査があるがasに無く、非変種型への`v as double`がペイロードのビット再解釈ゴミ値になっていた
            {
                auto op_resolved = resolve_typedef(operand_type);
                if (op_resolved && op_resolved->kind == ast::TypeKind::Union &&
                    cast_expr->target_type) {
                    auto tgt_resolved = resolve_typedef(cast_expr->target_type);
                    // 同一ユニオンへの恒等キャスト（typedef別名経由を含む）は許可する
                    const bool same_union =
                        tgt_resolved && tgt_resolved->kind == ast::TypeKind::Union &&
                        ast::type_to_string(*tgt_resolved) == ast::type_to_string(*op_resolved);
                    if (!same_union) {
                        std::string target_name = ast::type_to_string(*cast_expr->target_type);
                        // typedef別名の対象型・変種は実体解決してから照合する（従来は未解決名の文字列比較で誤拒否）
                        const std::string target_key = ast::type_to_string(
                            *(tgt_resolved ? tgt_resolved : cast_expr->target_type));
                        bool found = false;
                        for (const auto& v : ast::union_variant_types(op_resolved)) {
                            if (!v) {
                                continue;
                            }
                            auto vr = resolve_typedef(v);
                            if (ast::type_to_string(*(vr ? vr : v)) == target_key) {
                                found = true;
                                break;
                            }
                        }
                        if (!found) {
                            error(expr.span,
                                  i18n::msgf(i18n::MsgId::TypeTheTargetTypeIsNot, target_name));
                            inferred_type = ast::make_error();
                        }
                    }
                }
            }
            // 不正な as キャストを拒否する（C10）。
            // 数値スカラ → string はビット再解釈になりクラッシュ・空文字化の原因のため型検査で弾く。
            // ユニオン downcast（union as variant）やポインタ/cstring → string は正当なので対象外。
            auto rop = resolve_typedef(operand_type);
            auto rtgt = resolve_typedef(cast_expr->target_type);
            if (rop && rtgt &&
                (rtgt->kind == ast::TypeKind::String || rtgt->kind == ast::TypeKind::CString)) {
                bool operand_is_numeric = false;
                switch (rop->kind) {
                    case ast::TypeKind::Bool:
                    case ast::TypeKind::Tiny:
                    case ast::TypeKind::Short:
                    case ast::TypeKind::Int:
                    case ast::TypeKind::Long:
                    case ast::TypeKind::UTiny:
                    case ast::TypeKind::UShort:
                    case ast::TypeKind::UInt:
                    case ast::TypeKind::ULong:
                    case ast::TypeKind::ISize:
                    case ast::TypeKind::USize:
                    case ast::TypeKind::Float:
                    case ast::TypeKind::Double:
                    case ast::TypeKind::UFloat:
                    case ast::TypeKind::UDouble:
                    case ast::TypeKind::Char:
                        operand_is_numeric = true;
                        break;
                    default:
                        break;
                }
                if (operand_is_numeric) {
                    error(expr.span, i18n::msgf(i18n::MsgId::TypeCannotCastNumericToString,
                                                ast::type_to_string(*rop)));
                }
            }
            // 整数リテラルの縮小キャストで値が収まらない場合は警告する（M4）。
            // 例: 300 as tiny は 44 に切り捨てられるが以前は無警告だった。
            if (rtgt && cast_expr->operand) {
                if (auto* lit = cast_expr->operand->as<ast::LiteralExpr>()) {
                    if (std::holds_alternative<int64_t>(lit->value)) {
                        int64_t v = std::get<int64_t>(lit->value);
                        bool has_range = true;
                        bool fits = true;
                        switch (rtgt->kind) {
                            case ast::TypeKind::Tiny:
                                fits = (v >= -128 && v <= 127);
                                break;
                            case ast::TypeKind::UTiny:
                            case ast::TypeKind::Char:
                                fits = (v >= 0 && v <= 255);
                                break;
                            case ast::TypeKind::Short:
                                fits = (v >= -32768 && v <= 32767);
                                break;
                            case ast::TypeKind::UShort:
                                fits = (v >= 0 && v <= 65535);
                                break;
                            case ast::TypeKind::Int:
                                fits = (v >= -2147483648LL && v <= 2147483647LL);
                                break;
                            case ast::TypeKind::UInt:
                                fits = (v >= 0 && v <= 4294967295LL);
                                break;
                            default:
                                has_range = false;
                                break;
                        }
                        if (has_range && !fits) {
                            warning(expr.span,
                                    i18n::msgf(i18n::MsgId::TypeIntegerLiteralNarrowingTruncates,
                                               std::to_string(v), ast::type_to_string(*rtgt)));
                        }
                    }
                }
            }
        }
    } else if (auto* move_expr = expr.as<ast::MoveExpr>()) {
        // move式: オペランドの型を推論し、変数をmoved状態にマーク
        if (move_expr->operand) {
            inferred_type = infer_type(*move_expr->operand);
            // オペランドが識別子の場合、その変数を移動済みとしてマーク
            if (auto* ident = move_expr->operand->as<ast::IdentExpr>()) {
                // 借用中の変数はmove禁止（借用安全性）
                if (scopes_.current().is_borrowed(ident->name)) {
                    error(current_span_,
                          i18n::msgf(i18n::MsgId::TcCannotMoveWhileItBorrowed, ident->name));
                    return ast::make_error();
                }
                mark_variable_moved(ident->name);
                debug::tc::log(debug::tc::Id::CheckExpr,
                               "Marked variable '" + ident->name + "' as moved",
                               debug::Level::Debug);
            }
            // フィールド経由のmove（move obj.field）は基底変数を移動済み扱いにする
            // （H12: 従来はASTパターン不一致でマークされず、move後使用がすり抜けていた）
            else if (auto* member = move_expr->operand->as<ast::MemberExpr>()) {
                const ast::Expr* base = member->object.get();
                while (base) {
                    if (const auto* inner = base->as<ast::MemberExpr>()) {
                        base = inner->object.get();
                    } else {
                        break;
                    }
                }
                if (base) {
                    if (const auto* base_ident = base->as<ast::IdentExpr>()) {
                        if (scopes_.current().is_borrowed(base_ident->name)) {
                            error(current_span_,
                                  i18n::msgf(i18n::MsgId::TcCannotMoveWhileItBorrowed,
                                             base_ident->name));
                            return ast::make_error();
                        }
                        mark_variable_moved(base_ident->name);
                        debug::tc::log(
                            debug::tc::Id::CheckExpr,
                            "Marked variable '" + base_ident->name + "' as moved (field move)",
                            debug::Level::Debug);
                    }
                }
            }
        } else {
            inferred_type = ast::make_error();
        }
    } else if (auto* await_expr = expr.as<ast::AwaitExpr>()) {
        // await式: Future<T>を待機してTを返す
        // 現時点では単にオペランドの型を返す（同期的実行）
        if (await_expr->operand) {
            inferred_type = infer_type(*await_expr->operand);
            debug::tc::log(debug::tc::Id::CheckExpr, "Inferred await expression type",
                           debug::Level::Debug);
        } else {
            inferred_type = ast::make_error();
        }
    } else {
        inferred_type = ast::make_error();
    }

    if (inferred_type && !expr.type) {
        expr.type = inferred_type;
    } else if (inferred_type && expr.type) {
        // 推論された型がexpr.typeより情報豊富な場合は上書き
        // 例: パーサーがname=空のStruct型を設定していても、スコープから取得した型がname="Result"でtype_argsを持つ場合
        bool inferred_has_more_info = false;
        if (expr.type->name.empty() && !inferred_type->name.empty()) {
            inferred_has_more_info = true;
        }
        if (expr.type->type_args.empty() && !inferred_type->type_args.empty()) {
            inferred_has_more_info = true;
        }
        if (inferred_has_more_info) {
            expr.type = inferred_type;
        }
    } else if (!expr.type) {
        expr.type = ast::make_error();
    }

    return expr.type;
}

ast::TypePtr TypeChecker::infer_literal(ast::LiteralExpr& lit) {
    if (lit.is_null())
        return ast::make_void();
    if (lit.is_bool())
        return std::make_shared<ast::Type>(ast::TypeKind::Bool);
    if (lit.is_int()) {
        int64_t val = std::get<int64_t>(lit.value);

        // unsignedリテラル（hex/binary/octalで32bit超の値）の場合
        // lexerが uint64_t → int64_t にbit_castしているため、int64_t値だけでは元の大きさを判別できない
        if (lit.is_unsigned_literal) {
            uint64_t uval = static_cast<uint64_t>(val);
            // int64_t正範囲 (INT32_MAX+1 ～ INT64_MAX) なら long
            // UIntではなくLongを使う: LLVM codegenでi32→i64の符号拡張を避ける
            if (uval <= static_cast<uint64_t>(INT64_MAX)) {
                return std::make_shared<ast::Type>(ast::TypeKind::Long);
            }
            // それ以上 (0x8000000000000000 ～ 0xFFFFFFFFFFFFFFFF) なら ulong
            return std::make_shared<ast::Type>(ast::TypeKind::ULong);
        }

        // 通常の10進数リテラルの型推論
        // i32範囲: -2147483648 ～ 2147483647
        if (val >= INT32_MIN && val <= INT32_MAX) {
            return ast::make_int();
        }
        // i32範囲外: long型
        return std::make_shared<ast::Type>(ast::TypeKind::Long);
    }
    if (lit.is_float())
        return ast::make_double();
    if (lit.is_char())
        return ast::make_char();
    if (lit.is_string()) {
        // 補間プレースホルダを一度だけ実ASTへ脱糖し、現在のスコープで通常の式として推論する（第4段b）。
        // スコープ・move・未定義変数・型の検査が本物の検査器で行われ、HIR/MIRは脱糖済み式を消費する。
        // 脱糖はscrutinee退避プリパス（match_hoist）が先に行う場合があるため、推論は別フラグで必ず実行する
        desugar_interpolation_parts(lit);
        if (!lit.interp_inferred) {
            lit.interp_inferred = true;
            Span lit_span = current_span_;
            for (auto& [content, pexpr] : lit.interp_parts) {
                if (pexpr) {
                    auto ptype = infer_type(*pexpr);
                    // 集約型（配列/スライス・構造体・ユニオン）のプレースホルダは診断で停止する（局所処理調査G3）。
                    // 従来はバックエンドごとに即興整形され、interp/nativeが空・ゴミバイト、JSが1,2,3/[object Object]と分裂していた
                    check_print_aggregate(ptype, pexpr->span.start != 0 ? pexpr->span : lit_span);
                }
            }
            current_span_ = lit_span;
        }
        return ast::make_string();
    }
    return ast::make_error();
}

ast::TypePtr TypeChecker::infer_array_literal(ast::ArrayLiteralExpr& lit) {
    if (lit.elements.empty()) {
        return ast::make_array(ast::make_int(), 0);
    }

    auto first_type = infer_type(*lit.elements[0]);

    for (size_t i = 1; i < lit.elements.size(); ++i) {
        auto elem_type = infer_type(*lit.elements[i]);
    }

    // キャプチャ付きクロージャの配列要素格納は環境喪失でゴミ値になるため拒否する（構造体リテラルへの格納・pushの拒否と同じ規則。診断はリテラルごとに1件）
    for (const auto& elem : lit.elements) {
        if (elem && is_capturing_closure_expr(*elem)) {
            error(elem->span.is_empty() ? current_span_ : elem->span,
                  i18n::msg(i18n::MsgId::TcCannotStoreCapturingClosureElement));
            break;
        }
    }

    return ast::make_array(first_type, lit.elements.size());
}

// 期待型つき式推論の正式API（type-resolution-simplification 領域3）。
// 無名リテラルへの期待型伝播を消費サイトごとの個別パッチ（W1/X3/X4の3連発の原因）にせず、消費サイトはこのAPIへ期待型を渡すだけにする
ast::TypePtr TypeChecker::infer_type_expecting(ast::Expr& expr, const ast::TypePtr& expected) {
    if (expected) {
        propagate_literal_expected_type(expr, expected);
    }
    return infer_type(expr);
}

void TypeChecker::DeferredUntypedLiterals::add(ast::Expr& expr) {
    if (auto* slit = expr.as<ast::StructLiteralExpr>()) {
        if (slit->type_name.empty() && !expr.type) {
            checker_.deferred_untyped_literals_.insert(&expr);
            exprs_.push_back(&expr);
        }
        return;
    }
    if (auto* alit = expr.as<ast::ArrayLiteralExpr>()) {
        for (auto& element : alit->elements) {
            if (element) {
                add(*element);
            }
        }
    }
}

TypeChecker::DeferredUntypedLiterals::~DeferredUntypedLiterals() {
    for (ast::Expr* expr : exprs_) {
        checker_.deferred_untyped_literals_.erase(expr);
        const auto* slit = expr->as<ast::StructLiteralExpr>();
        // 期待型つきの推論し直しで型名が補われたリテラルは型が決まっている
        const bool typed = !slit || !slit->type_name.empty() ||
                           (expr->type && expr->type->kind != ast::TypeKind::Error);
        if (!typed) {
            checker_.error(expr->span, i18n::msg(i18n::MsgId::TcCannotInferAnonymousStructLiteral));
        }
    }
}

// リテラル式へ期待型を再帰的に伝播する（W1/X3/X4）。
// 「構造体リテラル > 配列リテラル > 無名構造体リテラル」等のネストで要素側の期待型が
// 伝わらず、型不明のままゼロ/未初期化blobとしてlowerされてフィールド喪失・ゴミ値になっていた
void TypeChecker::propagate_literal_expected_type(ast::Expr& expr, const ast::TypePtr& expected) {
    if (!expected) {
        return;
    }
    auto resolved = resolve_typedef(expected);
    if (!resolved) {
        return;
    }
    // ユニットバリアント（Opt::None等）はペイロード無しのenum値リテラルとして期待型で型付けする（配列要素・構造体フィールド・三項の枝・matchアームへの再帰伝播もここで受ける）
    if (expr.as<ast::IdentExpr>()) {
        type_unit_variant_as_expected(expr, resolved);
        return;
    }
    if (auto* slit = expr.as<ast::StructLiteralExpr>()) {
        if (resolved->kind != ast::TypeKind::Struct) {
            return;
        }
        // Q2: 構造体表にない名前（フィールド宣言型のジェネリックパラメータ名A等）は、外側リテラルからの伝播で設定済みのより具体的な注釈（Box<string>等）を上書きしない
        const ast::StructDecl* sd = get_struct(resolved->name);
        if (!sd) {
            if (!expr.type) {
                expr.type = resolved;
            }
            return;
        }
        if (slit->type_name.empty()) {
            slit->type_name = resolved->name;
        }
        expr.type = resolved;
        // フィールド値へ再帰伝播（フィールド型は構造体定義から引く）
        {
            for (auto& fv : slit->fields) {
                for (const auto& sf : sd->fields) {
                    if (sf.name == fv.name && fv.value) {
                        // Q2: 期待型が特殊化型（type_args付き）のときはフィールド型中のジェネリックパラメータを実引数へ置換してから伝播する。Pair<Box<int>, Box<string>>の内側リテラルがBox<string>と型付けされ、モノモーフ化の特殊化・型書き換え対象になる（従来は裸のBoxのままレイアウトが壊れ、stringフィールド読みが無言死していた）
                        ast::TypePtr field_expected = sf.type;
                        if (!sd->generic_params.empty() &&
                            resolved->type_args.size() == sd->generic_params.size()) {
                            field_expected = substitute_generic_type(sf.type, sd->generic_params,
                                                                     resolved->type_args);
                        }
                        debug::tc::log(debug::tc::Id::TypeInfer,
                                       "propagate field " + fv.name + " expected " +
                                           (field_expected ? ast::type_to_string(*field_expected)
                                                           : std::string("null")),
                                       debug::Level::Debug);
                        propagate_literal_expected_type(*fv.value, field_expected);
                        break;
                    }
                }
            }
        }
        return;
    }
    if (auto* alit = expr.as<ast::ArrayLiteralExpr>()) {
        if (resolved->kind != ast::TypeKind::Array) {
            return;
        }
        expr.type = resolved;
        if (resolved->element_type) {
            for (auto& el : alit->elements) {
                if (el) {
                    propagate_literal_expected_type(*el, resolved->element_type);
                }
            }
        }
        return;
    }
    // 期待型に対して透過な合成ノードへ降りる（局所処理調査C系）。
    // 三項の両枝とmatchの式形式アームは、その結果値がそのまま期待型の位置へ流れるため、無名リテラルの型名解決に期待型を引き継ぐ（従来はここで伝播が途切れ、無名リテラルが型不明のままゼロblob化していた）。
    // 配列期待型は伝播しない: 枝の配列リテラルへ動的スライス型を強制すると三項loweringの固定長前提と食い違い無診断で壊れるため、従来どおり枝ごとの固定長型で検査する
    if (resolved->kind == ast::TypeKind::Struct) {
        if (auto* tern = expr.as<ast::TernaryExpr>()) {
            if (tern->then_expr) {
                propagate_literal_expected_type(*tern->then_expr, expected);
            }
            if (tern->else_expr) {
                propagate_literal_expected_type(*tern->else_expr, expected);
            }
            return;
        }
        if (auto* match = expr.as<ast::MatchExpr>()) {
            for (auto& arm : match->arms) {
                if (!arm.is_block_form && arm.expr_body) {
                    propagate_literal_expected_type(*arm.expr_body, expected);
                }
            }
            return;
        }
    }
}

// ペイロード付きenum（タグ付きユニオン）のユニットバリアント識別子を期待型のenumとして型付けする。
// register_enumはバリアント名をint定数として登録するため、文脈の期待型を見ないとenum型の引数・要素・フィールドの位置で「expected Opt, got int」と誤って拒否される。
// HIRはenum値表からタグ付きユニオン構築（タグ+空ペイロード）を生成するため、期待型を採用すればlet・returnで束縛してから渡した場合と同じ値になる
bool TypeChecker::type_unit_variant_as_expected(ast::Expr& expr, const ast::TypePtr& expected) {
    auto* ident = expr.as<ast::IdentExpr>();
    if (!ident || !expected) {
        return false;
    }
    // variantは常に最終セグメントのため、ネストenumも最後の::で分割する
    const auto sep = ident->name.rfind("::");
    if (sep == std::string::npos || enum_values_.count(ident->name) == 0) {
        return false;
    }
    const std::string enum_name = ident->name.substr(0, sep);
    const std::string variant_name = ident->name.substr(sep + 2);
    auto def_it = enum_defs_.find(enum_name);
    if (def_it == enum_defs_.end() || !def_it->second || !def_it->second->is_tagged_union()) {
        // 値enum（ペイロード無しのみ）はint同士で既に互換なので対象外
        return false;
    }
    // ペイロード付きバリアントの裸名（Opt::Some）はペイロードを持たない不完全な値なので対象外にする
    const auto& members = def_it->second->members;
    auto member_it = std::find_if(members.begin(), members.end(),
                                  [&](const ast::EnumMember& m) { return m.name == variant_name; });
    if (member_it == members.end() || member_it->has_data()) {
        return false;
    }
    auto resolved = resolve_typedef(expected);
    if (!resolved || resolved->kind != ast::TypeKind::Struct) {
        return false;
    }
    // ジェネリックenumの特殊化型名は基底名で照合する
    if (strip_spec_suffix(resolved->name) != enum_name) {
        return false;
    }
    expr.type = resolved;
    return true;
}

// 期待型の位置へそのまま流れるユニットバリアントを期待型のenumとして型付けする（propagate_literal_expected_typeの透過ノード伝播のうちユニットバリアント分だけを行う）。
// 配列リテラル自体へ期待型を付けないので、要素数の不一致は従来どおり推論した固定長型との互換検査で拒否される
void TypeChecker::type_unit_variants_expecting(ast::Expr& expr, const ast::TypePtr& expected) {
    if (!expected || type_unit_variant_as_expected(expr, expected)) {
        return;
    }
    auto resolved = resolve_typedef(expected);
    if (!resolved) {
        return;
    }
    if (auto* tern = expr.as<ast::TernaryExpr>()) {
        if (tern->then_expr) {
            type_unit_variants_expecting(*tern->then_expr, resolved);
        }
        if (tern->else_expr) {
            type_unit_variants_expecting(*tern->else_expr, resolved);
        }
    } else if (auto* match = expr.as<ast::MatchExpr>()) {
        for (auto& arm : match->arms) {
            if (!arm.is_block_form && arm.expr_body) {
                type_unit_variants_expecting(*arm.expr_body, resolved);
            }
        }
    } else if (auto* alit = expr.as<ast::ArrayLiteralExpr>()) {
        if (resolved->kind == ast::TypeKind::Array && resolved->element_type) {
            for (auto& el : alit->elements) {
                if (el) {
                    type_unit_variants_expecting(*el, resolved->element_type);
                }
            }
        }
    }
}

ast::TypePtr TypeChecker::infer_struct_literal(ast::StructLiteralExpr& lit) {
    if (lit.type_name.empty()) {
        return ast::make_error();
    }

    auto struct_it = struct_defs_.find(lit.type_name);
    if (struct_it == struct_defs_.end()) {
        // 名前空間内の非修飾名は「現在の名前空間::名前」として解決し、リテラルの型名を修飾名へ書き換える（HIR/コード生成へ伝播）
        if (auto qualified = resolve_in_namespace(lit.type_name)) {
            lit.type_name = *qualified;
            struct_it = struct_defs_.find(lit.type_name);
        }
    }
    // typedef別名（typedef P = Point; / typedef IntPair = Pair<int,int>;）は再帰的に基底名へ解決してから構造体表を引く（B8）
    ast::TypePtr alias_target;
    if (struct_it == struct_defs_.end()) {
        std::set<std::string> visited;
        std::string base_name = lit.type_name;
        while (struct_defs_.find(base_name) == struct_defs_.end() &&
               visited.insert(base_name).second) {
            auto td_it = typedef_defs_.find(base_name);
            if (td_it == typedef_defs_.end() || !td_it->second)
                break;
            const auto& target = td_it->second;
            // 別名の基底が名前付き構造体型でなければ構造体リテラルの対象外
            if (target->kind != ast::TypeKind::Struct || target->name.empty())
                break;
            alias_target = target;
            base_name = target->name;
        }
        auto base_it = struct_defs_.find(base_name);
        if (base_it != struct_defs_.end()) {
            // 基底名へ書き換えてHIR/コード生成へ伝播する（名前空間解決と同じ方式）
            debug::tc::log(debug::tc::Id::TypeInfer,
                           "Resolved struct literal alias: " + lit.type_name + " -> " + base_name,
                           debug::Level::Debug);
            lit.type_name = base_name;
            struct_it = base_it;
        } else {
            debug::tc::log(
                debug::tc::Id::TypeInfer,
                "Struct literal alias unresolved: " + lit.type_name + " (base " + base_name + ")",
                debug::Level::Debug);
        }
    }
    // 明示型引数付きジェネリック構造体リテラル（Box<int>{...}）: 基底名で構造体を引く（局所処理調査「その他」）。
    // 実際の型引数はフィールド値からの推論で決まる（Box{...} と同じ経路。従来は Box<int> が構造体表に無く「Unknown struct type」だった）
    if (struct_it == struct_defs_.end()) {
        auto angle = lit.type_name.find('<');
        if (angle != std::string::npos) {
            std::string base = lit.type_name.substr(0, angle);
            auto base_it = struct_defs_.find(base);
            if (base_it != struct_defs_.end()) {
                lit.type_name =
                    base;  // 基底名へ書き換えてHIR/コード生成へ伝播する（推論経路と一致させる）
                struct_it = base_it;
            }
        }
    }
    if (struct_it == struct_defs_.end()) {
        error(current_span_, i18n::msgf(i18n::MsgId::TcUnknownStructType2, lit.type_name));
        return ast::make_error();
    }

    // リテラルの中で既に指定されたフィールド名（同じフィールドの重複指定の検出用）
    std::unordered_set<std::string> specified_fields;
    for (auto& field : lit.fields) {
        // フィールド型を期待型として値へ渡す（W1。無名リテラルの型決定はinfer_type_expectingへ一元化）
        {
            ast::TypePtr field_expected = nullptr;
            const ast::StructDecl* sd0 = struct_it->second;
            bool field_declared = false;
            for (const auto& sf : sd0->fields) {
                if (sf.name == field.name) {
                    field_declared = true;
                    if (field.value) {
                        field_expected = sf.type;
                    }
                    break;
                }
            }
            // 診断はリテラル全体ではなくフィールド名の位置を指す（位置を持たない合成リテラルでは値の位置で代える）
            Span field_span = field.name_span;
            if (field_span.is_empty() && field.value) {
                field_span = field.value->span;
            }
            // 定義に無いフィールド名はメンバアクセスと同じ診断で拒否する（見逃すと後段で格納先を名前から引けず、別のフィールドを黙って上書きする）
            if (!field_declared) {
                error(field_span,
                      i18n::msgf(i18n::MsgId::TcUnknownFieldStruct, field.name, lit.type_name));
            } else if (!specified_fields.insert(field.name).second) {
                // 同じフィールドを2回以上指定すると、後の指定が前の値を黙って上書きして先に書いた値が失われるため拒否する
                error(field_span, i18n::msgf(i18n::MsgId::TcDuplicateFieldStructLiteral, field.name,
                                             lit.type_name));
            }
            auto field_value_type = infer_type_expecting(*field.value, field_expected);
            // フィールド初期化の縮小・符号変化もlet/代入/returnと同じ規則で診断する（局所処理調査F系: 従来はこの文脈だけ無診断で値が切り詰まっていた）
            if (field_expected && field_value_type) {
                check_numeric_conversion_policy(field_expected, field_value_type, field.value.get(),
                                                field.value->span);
                // dtor持ち構造体の暗黙コピーもlet/代入/returnと同じ規則で診断する
                check_dtor_copy_policy(field_value_type, field.value.get(), field.value->span);
            }
        }
        // キャプチャ付きクロージャの構造体フィールド格納は環境喪失でゴミ値になるため拒否（V6）
        if (field.value && is_capturing_closure_expr(*field.value)) {
            const ast::StructDecl* sd = struct_it->second;
            for (const auto& sf : sd->fields) {
                if (sf.name == field.name && sf.type && sf.type->kind == ast::TypeKind::Function) {
                    error(current_span_,
                          i18n::msgf(i18n::MsgId::TcCannotStoreCapturingClosureStruct, field.name,
                                     lit.type_name));
                    break;
                }
            }
        }
    }

    // ジェネリック特殊化別名（typedef IntPair = Pair<int,int>;）は型引数付きの基底型をそのまま返す
    if (alias_target && !alias_target->type_args.empty()) {
        return alias_target;
    }

    auto type = std::make_shared<ast::Type>(ast::TypeKind::Struct);
    type->name = lit.type_name;
    return type;
}

std::optional<Symbol> TypeChecker::lookup_var_ident(ast::IdentExpr& ident) {
    auto sym = scopes_.current().lookup(ident.name);
    // ローカル変数・パラメータ（レベル1以上）は名前空間より優先する
    if (sym && sym->scope_level > 0) {
        return sym;
    }
    if (!current_namespace_.empty() && ident.name.find("::") == std::string::npos) {
        // 名前空間内の非修飾参照は「現在の名前空間::名前」を優先して解決する（内側から外側へ探索し、同名のトップレベルグローバルより名前空間内を優先。
        // 関数はcall側で解決されるため変数のみ対象）
        std::string ns = current_namespace_;
        while (!ns.empty()) {
            std::string qualified = ns + "::" + ident.name;
            if (auto ns_sym = scopes_.current().lookup(qualified)) {
                if (!ns_sym->is_function) {
                    ident.name = qualified;
                    return ns_sym;
                }
            }
            auto pos = ns.rfind("::");
            if (pos == std::string::npos) {
                break;
            }
            ns = ns.substr(0, pos);
        }
    }
    // 最終フォールバック: いずれかの名前空間のグローバルに一意に一致すれば解決する
    // （importモジュールの名前空間外へ複製された関数のモジュール内グローバル参照用）
    if (!sym && ident.name.find("::") == std::string::npos) {
        if (auto suffix_sym = scopes_.global().lookup_suffix_unique(ident.name)) {
            if (!suffix_sym->is_function) {
                ident.name = suffix_sym->name;
                return suffix_sym;
            }
        }
    }
    return sym;
}

ast::TypePtr TypeChecker::infer_ident(ast::IdentExpr& ident) {
    auto sym = lookup_var_ident(ident);
    if (!sym) {
        // 暗黙的selfは許可しない - 明示的にself.fieldを使用する必要がある
        error(current_span_, i18n::msgf(i18n::MsgId::TcUndefinedVariable, ident.name));
        return ast::make_error();
    }

    // ペイロード付きバリアントの裸名（Opt::Some）は、ペイロードが無いためenumの値にならず、関数値としても扱えない（HIRはペイロードの無い構築を生成する）
    // 変数宣言・return・代入が期待型へ黙って合わせてペイロードがゼロの値になったり、autoで受けて呼び出すと壊れたりするため、引数付きの構築（呼び出しの形）以外は拒否する
    // ==/!=の直接のオペランドだけはタグ比較（s == Opt::Some）として使えるため対象外にし、相手側が同じenumの値かどうかはinfer_binaryが検査する
    if (sym->is_function && enum_values_.count(ident.name) > 0 &&
        tag_comparison_operand_ != &ident) {
        error(current_span_, i18n::msgf(i18n::MsgId::TcEnumVariantRequiresPayload, ident.name));
        return ast::make_error();
    }

    // 変数使用をマーク（未使用変数検出用 W001）
    scopes_.current().mark_used(ident.name);

    // 初期化前使用のチェック
    check_uninitialized_use(ident.name, current_span_);

    // 移動後使用のチェック（Move Semantics）
    check_use_after_move(ident.name, current_span_);

    // defer本体の検査中なら、スコープ退出時に実行される使用として記録する
    record_deferred_use(ident.name, *sym);

    debug::tc::log(debug::tc::Id::Resolved, ident.name + " : " + ast::type_to_string(*sym->type),
                   debug::Level::Trace);
    return sym->type;
}

// ============================================================
// Move Semantics ヘルパー関数
// ============================================================

void TypeChecker::mark_variable_moved(const std::string& name) {
    const int var_level = scopes_.current().get_scope_level(name);
    // ループ区間（本体・for条件/更新）より外で宣言された変数のmoveは、次の反復でmove済み変数の使用になるため拒否する。
    // moveより後の再代入でmove状態を解除する経路は言語仕様上存在しない（moved変数への再代入はエラー）ため、この保守的規則に偽陽性の再代入パターンは無い
    if (!loop_body_scope_levels_.empty()) {
        if (var_level < loop_body_scope_levels_.back()) {
            error(current_span_, i18n::msgf(i18n::MsgId::TypeMoveOfOuterVariableInLoop, name));
        }
    }
    // 登録済みで実行待ちのdeferが参照する変数のmoveは、スコープ退出時に走るdeferがmove済み変数を使用するため拒否する。
    // 同名でも宣言スコープの異なる変数（内側ブロックでのシャドーイング）や、既に退出したブロックのdeferは対象外
    // ラムダ本体でのキャプチャ（本体の外で宣言された変数）のmoveは、infer_lambdaがキャプチャのmove禁止として報告するため重ねて診断しない
    const bool moves_capture =
        !lambda_body_scope_levels_.empty() && var_level < lambda_body_scope_levels_.back();
    if (!moves_capture && scopes_.current().has_deferred_use(name, var_level)) {
        error(current_span_, i18n::msgf(i18n::MsgId::TypeMoveOfVariableUsedByDefer, name));
    }
    // Scopeベースの移動状態管理
    scopes_.current().mark_moved(name);
}

void TypeChecker::check_use_after_move(const std::string& name, Span span) {
    // Symbolのis_movedフラグをチェック
    auto sym = scopes_.current().lookup(name);
    if (sym && sym->is_moved) {
        error(span, i18n::msgf(i18n::MsgId::TypeUseAfterMove, name));
    }
}

void TypeChecker::record_deferred_use(const std::string& name, const Symbol& sym) {
    if (deferred_use_frames_.empty() || sym.is_function) {
        return;
    }
    // deferの登録先スコープかその外側で宣言された変数だけを記録する（defer本体の中で宣言された変数は本体の実行で完結する）
    for (auto& frame : deferred_use_frames_) {
        if (sym.scope_level <= frame.scope_level) {
            frame.uses.emplace(name, sym.scope_level);
        }
    }
}

}  // namespace cm
