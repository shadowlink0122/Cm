// ============================================================
// TypeChecker 実装 - ラムダ式の型推論とキャプチャ解析
// ============================================================

#include "internal/base/format/text.hpp"
#include "internal/base/i18n.hpp"
#include "internal/base/inlineasm/operand.hpp"
#include "internal/types/checking/match_hoist.hpp"
#include "internal/types/type_checker.hpp"

#include <functional>
#include <memory>
#include <optional>
#include <set>
#include <string>
#include <unordered_set>
#include <utility>
#include <vector>

namespace cm {

ast::TypePtr TypeChecker::infer_lambda(ast::LambdaExpr& lambda) {
    // 本体の型検査でcurrent_span_が本体内の式へ移るため、ラムダ式自身の位置を保存しておく（キャプチャ由来の診断位置）
    const Span lambda_span = current_span_;

    // ラムダ式の型チェック
    // パラメータの型が明示されていない場合はエラー
    std::vector<ast::TypePtr> param_types;
    std::unordered_set<std::string> param_names;

    for (const auto& param : lambda.params) {
        if (!param.type || param.type->kind == ast::TypeKind::Error) {
            error(current_span_,
                  i18n::msgf(i18n::MsgId::TcLambdaParameterMustHaveExplicit, param.name));
            return ast::make_error();
        }
        param_types.push_back(param.type);
        param_names.insert(param.name);
    }

    // 新しいスコープを作成してパラメータを登録
    scopes_.push();
    // 本体の型検査中にキャプチャ（本体の外で宣言された変数）を見分けられるよう、本体のスコープレベルを積む
    lambda_body_scope_levels_.push_back(scopes_.current().level());
    for (const auto& param : lambda.params) {
        define_parameter(param, param.type, lambda_span);
        // ラムダパラメータは呼び出し時に必ず値が渡されるため初期化済み
        mark_variable_initialized(param.name);
    }

    // ラムダ本体の型チェック
    // 現在の戻り値型を保存し、一時的にnullに
    auto saved_return_type = current_return_type_;
    current_return_type_ = nullptr;

    ast::TypePtr return_type = ast::make_void();

    // キャプチャ検出用：使用時点で束縛されていない自由識別子を収集
    std::unordered_set<std::string> used_identifiers;
    // うちネストしたラムダの外（このラムダ自身の本体）で直接使われた名前（ネスト経由だけの推移的なキャプチャと区別する）
    std::unordered_set<std::string> direct_identifiers;

    // 束縛名のスコープスタック（最外殻はパラメータ）。
    // LetStmt等の束縛は走査が宣言に到達した時点から有効になり、ブロックを抜けると消える
    // （従来は本体全体の平坦な集合で、ネストブロックの後置シャドーイングが先行する外側変数使用のキャプチャまで落としていた）
    std::vector<std::unordered_set<std::string>> bound_scopes;
    bound_scopes.push_back(param_names);

    // 指定名が現在の走査位置でパラメータまたはローカルに束縛されているか
    auto is_bound = [&](const std::string& name) {
        for (auto it = bound_scopes.rbegin(); it != bound_scopes.rend(); ++it) {
            if (it->count(name) > 0) {
                return true;
            }
        }
        return false;
    };
    // 現在の最内スコープへ束縛名を追加する
    auto bind_name = [&](const std::string& name) { bound_scopes.back().insert(name); };

    // 書き込み検出用：代入・複合代入・インクリメント/デクリメントの対象となる自由変数名（出現順）
    std::vector<std::string> mutated_names;
    std::unordered_set<std::string> mutated_seen;

    // ネストしたラムダ本体の走査中は書き込み記録を抑制する（最内のラムダ自身の推論が診断するため二重報告しない）
    bool in_nested_lambda = false;

    // 左辺値式の基底となる識別子名を求める（メンバ・添字チェーンは剥がし、デリファレンス経由はポインタの指す先への書き込みで伝播するため対象外）
    std::function<const ast::IdentExpr*(const ast::Expr&)> mutation_base =
        [&](const ast::Expr& expr) -> const ast::IdentExpr* {
        if (const auto* ident = expr.as<ast::IdentExpr>()) {
            return ident;
        }
        if (const auto* member = expr.as<ast::MemberExpr>()) {
            return mutation_base(*member->object);
        }
        if (const auto* index = expr.as<ast::IndexExpr>()) {
            return mutation_base(*index->object);
        }
        return nullptr;
    };

    auto record_mutation = [&](const ast::Expr& target) {
        if (const auto* base = mutation_base(target)) {
            // 使用時点で束縛されているローカルへの書き込みはキャプチャと無関係
            if (!in_nested_lambda && !is_bound(base->name) &&
                mutated_seen.insert(base->name).second) {
                mutated_names.push_back(base->name);
            }
        }
    };

    // move検出用：move式のオペランドの基底となる自由変数名（出現順）。
    // キャプチャは外側の変数の借用のため、本体でのmoveは呼び出しごとに外側が所有する値の所有権を奪う
    std::vector<std::string> moved_names;
    std::unordered_set<std::string> moved_seen;
    auto record_move = [&](const ast::Expr& operand) {
        if (const auto* base = mutation_base(operand)) {
            if (!in_nested_lambda && !is_bound(base->name) &&
                moved_seen.insert(base->name).second) {
                moved_names.push_back(base->name);
            }
        }
    };

    // __asm__ の命令列のオペランド（${r:x} 等）が名指す外側の関数の変数を、識別子と同じくキャプチャ候補として集める。
    // 従来は命令列の中の名前を走査せず、ラムダへ渡されないままMIRへの変換で解決できなくなっていた。
    // 書き込む制約（=・+）は代入と同じく書き込みとして記録し、値キャプチャへの書き込みとして拒否する（グローバル変数を含む）。
    // 即値（i・n）と ${名前} の埋め込みはコンパイル時の値が要りキャプチャでは渡せないため集めない（外側の関数の定数は型検査が診断する）
    auto collect_asm_operands = [&](const ast::CallExpr& call) {
        const auto* callee = call.callee ? call.callee->as<ast::IdentExpr>() : nullptr;
        if (!callee || (callee->name != "__asm__" && callee->name != "__llvm__") ||
            call.args.size() != 1 || !call.args[0]) {
            return;
        }
        const auto* lit = call.args[0]->as<ast::LiteralExpr>();
        if (!lit || !std::holds_alternative<std::string>(lit->value)) {
            return;
        }
        for (const auto& ph : inlineasm::find_placeholders(std::get<std::string>(lit->value))) {
            if (!ph.has_constraint || ph.constraint.empty() ||
                inlineasm::constraint_accepts_immediate(ph.constraint) ||
                !inlineasm::is_operand_name(ph.name) || ph.name.find("::") != std::string::npos ||
                is_bound(ph.name)) {
                continue;
            }
            auto sym = scopes_.current().lookup(ph.name);
            if (!sym || sym->is_function) {
                continue;
            }
            // 書き込む制約（=・+）は、グローバル変数も含めて書き込みとして記録する（エラーはキャプチャになった名前にだけ出す）。
            // 本体の式でも読むグローバル変数は識別子の走査で値キャプチャになり（#399）、命令列のオペランドもその複製を指すため、代入と同じく拒否する（従来は複製へ黙って書き込んでいた）
            if (!in_nested_lambda && inlineasm::constraint_writes(ph.constraint) &&
                mutated_seen.insert(ph.name).second) {
                mutated_names.push_back(ph.name);
            }
            // 命令列だけで使うグローバル変数はキャプチャせず、名前で直接読み書きする
            if (sym->scope_level == 0) {
                continue;
            }
            used_identifiers.insert(ph.name);
            if (!in_nested_lambda) {
                direct_identifiers.insert(ph.name);
            }
        }
    };

    // 式からすべての自由識別子を収集するヘルパーラムダ。
    // match・ネストラムダは式の中に文を含むため、文走査（collect_from_stmt）と相互再帰する
    std::function<void(ast::Stmt&)> collect_from_stmt;
    std::function<void(ast::Expr&)> collect_identifiers = [&](ast::Expr& expr) {
        if (auto* ident = expr.as<ast::IdentExpr>()) {
            // 使用時点で束縛されていない名前だけがキャプチャ候補の自由変数。
            // "::" を含む修飾パス（enum値や静的パス）はコンパイル時に解決される実体でありキャプチャ対象外
            if (!is_bound(ident->name) && ident->name.find("::") == std::string::npos) {
                used_identifiers.insert(ident->name);
                if (!in_nested_lambda) {
                    direct_identifiers.insert(ident->name);
                }
            }
        } else if (auto* lit = expr.as<ast::LiteralExpr>()) {
            // 文字列補間プレースホルダの部分式（従来は未走査で、補間内でだけ参照される外側変数がキャプチャ漏れでゼロ値になっていた）。
            // 本走査は本体の型検査より先に走るため、ここで脱糖する（interp_scannedフラグで冪等）
            desugar_string_interpolation(*lit, expr.span);
            for (auto& [content, part] : lit->interp_parts) {
                if (part) {
                    collect_identifiers(*part);
                }
            }
        } else if (auto* binary = expr.as<ast::BinaryExpr>()) {
            if (ast::is_assign_op(binary->op)) {
                record_mutation(*binary->left);
            }
            collect_identifiers(*binary->left);
            collect_identifiers(*binary->right);
        } else if (auto* unary = expr.as<ast::UnaryExpr>()) {
            if (unary->op == ast::UnaryOp::PreInc || unary->op == ast::UnaryOp::PreDec ||
                unary->op == ast::UnaryOp::PostInc || unary->op == ast::UnaryOp::PostDec) {
                record_mutation(*unary->operand);
            }
            collect_identifiers(*unary->operand);
        } else if (auto* call = expr.as<ast::CallExpr>()) {
            collect_identifiers(*call->callee);
            for (auto& arg : call->args) {
                collect_identifiers(*arg);
            }
            collect_asm_operands(*call);
        } else if (auto* member = expr.as<ast::MemberExpr>()) {
            collect_identifiers(*member->object);
            // メソッド呼び出しの実引数（従来は未走査で、引数内でだけ参照される外側変数がキャプチャ漏れになっていた）
            for (auto& arg : member->args) {
                if (arg) {
                    collect_identifiers(*arg);
                }
            }
        } else if (auto* index = expr.as<ast::IndexExpr>()) {
            collect_identifiers(*index->object);
            collect_identifiers(*index->index);
        } else if (auto* slice = expr.as<ast::SliceExpr>()) {
            // スライスの対象・境界・ステップ（従来は未走査）
            if (slice->object) {
                collect_identifiers(*slice->object);
            }
            if (slice->start) {
                collect_identifiers(*slice->start);
            }
            if (slice->end) {
                collect_identifiers(*slice->end);
            }
            if (slice->step) {
                collect_identifiers(*slice->step);
            }
        } else if (auto* ternary = expr.as<ast::TernaryExpr>()) {
            collect_identifiers(*ternary->condition);
            collect_identifiers(*ternary->then_expr);
            collect_identifiers(*ternary->else_expr);
        } else if (auto* cast = expr.as<ast::CastExpr>()) {
            // as/isキャストの被演算子（従来は走査されず、キャスト内でだけ参照される外側変数がキャプチャ漏れでゼロ値になっていた）
            collect_identifiers(*cast->operand);
        } else if (auto* move_expr = expr.as<ast::MoveExpr>()) {
            if (move_expr->operand) {
                record_move(*move_expr->operand);
                collect_identifiers(*move_expr->operand);
            }
        } else if (auto* await_expr = expr.as<ast::AwaitExpr>()) {
            if (await_expr->operand) {
                collect_identifiers(*await_expr->operand);
            }
        } else if (auto* new_expr = expr.as<ast::NewExpr>()) {
            for (auto& arg : new_expr->args) {
                if (arg) {
                    collect_identifiers(*arg);
                }
            }
        } else if (auto* slit = expr.as<ast::StructLiteralExpr>()) {
            for (auto& field : slit->fields) {
                if (field.value) {
                    collect_identifiers(*field.value);
                }
            }
        } else if (auto* alit = expr.as<ast::ArrayLiteralExpr>()) {
            for (auto& el : alit->elements) {
                if (el) {
                    collect_identifiers(*el);
                }
            }
        } else if (auto* match_expr = expr.as<ast::MatchExpr>()) {
            // match（従来は未走査で、scrutinee・アーム内でだけ参照される外側変数がキャプチャ漏れ・書き込み診断漏れになっていた）
            if (match_expr->scrutinee) {
                collect_identifiers(*match_expr->scrutinee);
            }
            // パターンの束縛名はアームのスコープへ束縛し、部分式（リテラル値・範囲境界）は走査する
            std::function<void(ast::MatchPattern&)> collect_pattern = [&](ast::MatchPattern& pat) {
                switch (pat.kind) {
                    case ast::MatchPatternKind::Variable:
                        if (!pat.var_name.empty()) {
                            bind_name(pat.var_name);
                        }
                        break;
                    case ast::MatchPatternKind::EnumVariantWithBinding:
                        if (!pat.binding_name.empty()) {
                            bind_name(pat.binding_name);
                        }
                        break;
                    case ast::MatchPatternKind::Type:
                        // チェッカーと同じく "_" は束縛しない
                        if (!pat.binding_name.empty() && pat.binding_name != "_") {
                            bind_name(pat.binding_name);
                        }
                        break;
                    case ast::MatchPatternKind::Literal:
                    case ast::MatchPatternKind::EnumVariant:
                        if (pat.value) {
                            collect_identifiers(*pat.value);
                        }
                        break;
                    case ast::MatchPatternKind::Range:
                        if (pat.range_start) {
                            collect_identifiers(*pat.range_start);
                        }
                        if (pat.range_end) {
                            collect_identifiers(*pat.range_end);
                        }
                        break;
                    case ast::MatchPatternKind::Or:
                        for (auto& sub : pat.or_patterns) {
                            if (sub) {
                                collect_pattern(*sub);
                            }
                        }
                        break;
                    default:
                        // Wildcard・Maskedは束縛も部分式も持たない
                        break;
                }
            };
            for (auto& arm : match_expr->arms) {
                bound_scopes.emplace_back();
                if (arm.pattern) {
                    collect_pattern(*arm.pattern);
                }
                if (arm.guard) {
                    collect_identifiers(*arm.guard);
                }
                if (arm.expr_body) {
                    collect_identifiers(*arm.expr_body);
                }
                for (auto& s : arm.block_body) {
                    if (s) {
                        collect_from_stmt(*s);
                    }
                }
                bound_scopes.pop_back();
            }
        } else if (auto* nested = expr.as<ast::LambdaExpr>()) {
            // ネストしたラムダ本体の自由変数は外側ラムダにとっても自由変数
            // （外側がキャプチャしないと内側クロージャの生成時に値を供給できない）。
            // 内側のパラメータ・ローカルはスコープで束縛し、書き込み診断は内側自身の推論に委ねる
            bound_scopes.emplace_back();
            for (const auto& p : nested->params) {
                bind_name(p.name);
            }
            const bool saved_nested = in_nested_lambda;
            in_nested_lambda = true;
            if (nested->is_expr_body()) {
                auto& nested_body = std::get<ast::ExprPtr>(nested->body);
                if (nested_body) {
                    collect_identifiers(*nested_body);
                }
            } else {
                for (auto& s : std::get<std::vector<ast::StmtPtr>>(nested->body)) {
                    if (s) {
                        collect_from_stmt(*s);
                    }
                }
            }
            in_nested_lambda = saved_nested;
            bound_scopes.pop_back();
        }
        // sizeof/typeof/alignof/__typename__はコンパイル時に定数へ畳み込まれ実行時に評価されないため走査しない
    };

    // 文から自由識別子を収集するヘルパーラムダ（ブロック境界で束縛スコープを出し入れする）
    collect_from_stmt = [&](ast::Stmt& stmt) {
        if (auto* let = stmt.as<ast::LetStmt>()) {
            // 初期化式・コンストラクタ引数は宣言名の束縛前に走査する（宣言より前の位置では同名の外側変数が見える）
            if (let->init) {
                collect_identifiers(*let->init);
            }
            for (auto& arg : let->ctor_args) {
                if (arg) {
                    collect_identifiers(*arg);
                }
            }
            bind_name(let->name);
        } else if (auto* ret = stmt.as<ast::ReturnStmt>()) {
            if (ret->value) {
                collect_identifiers(*ret->value);
            }
        } else if (auto* expr_stmt = stmt.as<ast::ExprStmt>()) {
            collect_identifiers(*expr_stmt->expr);
        } else if (auto* if_stmt = stmt.as<ast::IfStmt>()) {
            collect_identifiers(*if_stmt->condition);
            bound_scopes.emplace_back();
            for (auto& s : if_stmt->then_block) {
                collect_from_stmt(*s);
            }
            bound_scopes.pop_back();
            bound_scopes.emplace_back();
            for (auto& s : if_stmt->else_block) {
                collect_from_stmt(*s);
            }
            bound_scopes.pop_back();
        } else if (auto* while_stmt = stmt.as<ast::WhileStmt>()) {
            collect_identifiers(*while_stmt->condition);
            bound_scopes.emplace_back();
            for (auto& s : while_stmt->body) {
                collect_from_stmt(*s);
            }
            bound_scopes.pop_back();
        } else if (auto* for_stmt = stmt.as<ast::ForStmt>()) {
            // for初期化で宣言した変数の束縛はfor全体（条件・更新・本体）に及ぶ
            bound_scopes.emplace_back();
            if (for_stmt->init)
                collect_from_stmt(*for_stmt->init);
            if (for_stmt->condition)
                collect_identifiers(*for_stmt->condition);
            if (for_stmt->update)
                collect_identifiers(*for_stmt->update);
            for (auto& s : for_stmt->body) {
                collect_from_stmt(*s);
            }
            bound_scopes.pop_back();
        } else if (auto* forin_stmt = stmt.as<ast::ForInStmt>()) {
            // イテレート対象はループ変数の束縛前に走査する
            collect_identifiers(*forin_stmt->iterable);
            bound_scopes.emplace_back();
            bind_name(forin_stmt->var_name);
            for (auto& s : forin_stmt->body) {
                collect_from_stmt(*s);
            }
            bound_scopes.pop_back();
        } else if (auto* block_stmt = stmt.as<ast::BlockStmt>()) {
            bound_scopes.emplace_back();
            for (auto& s : block_stmt->stmts) {
                collect_from_stmt(*s);
            }
            bound_scopes.pop_back();
        } else if (auto* switch_stmt = stmt.as<ast::SwitchStmt>()) {
            collect_identifiers(*switch_stmt->expr);
            // caseパターンの部分式（単一値・範囲境界・ORの各要素）も走査する
            std::function<void(ast::Pattern&)> collect_case_pattern = [&](ast::Pattern& pat) {
                if (pat.value) {
                    collect_identifiers(*pat.value);
                }
                if (pat.range_start) {
                    collect_identifiers(*pat.range_start);
                }
                if (pat.range_end) {
                    collect_identifiers(*pat.range_end);
                }
                for (auto& sub : pat.or_patterns) {
                    if (sub) {
                        collect_case_pattern(*sub);
                    }
                }
            };
            for (auto& sw_case : switch_stmt->cases) {
                if (sw_case.pattern) {
                    collect_case_pattern(*sw_case.pattern);
                }
                bound_scopes.emplace_back();
                for (auto& s : sw_case.stmts) {
                    collect_from_stmt(*s);
                }
                bound_scopes.pop_back();
            }
        } else if (auto* defer_stmt = stmt.as<ast::DeferStmt>()) {
            if (defer_stmt->body)
                collect_from_stmt(*defer_stmt->body);
        } else if (auto* must_stmt = stmt.as<ast::MustBlockStmt>()) {
            bound_scopes.emplace_back();
            for (auto& s : must_stmt->body) {
                collect_from_stmt(*s);
            }
            bound_scopes.pop_back();
        }
    };

    if (lambda.is_expr_body()) {
        // 式ボディ: (int x) => x * 2
        auto& expr = std::get<ast::ExprPtr>(lambda.body);
        collect_identifiers(*expr);
        return_type = infer_type(*expr);
        // 式形式ボディの値は暗黙のreturnであり、キャプチャ付きクロージャを返すと環境を失うためreturn文と同じく拒否する
        if (is_capturing_closure_expr(*expr)) {
            error(expr->span, i18n::msg(i18n::MsgId::TcCannotReturnCapturingClosure));
        }
    } else {
        // 文ボディ: (int x) => { return x * 2; }
        auto& stmts = std::get<std::vector<ast::StmtPtr>>(lambda.body);

        // 識別子を収集
        for (auto& stmt : stmts) {
            collect_from_stmt(*stmt);
        }

        // 戻り値型は本体文チェック中に実行順で最初の値付きreturnから確定する（check_returnの推論モード）。
        // 従来はトップレベルreturnを本体文チェックより前にinfer_typeしており、returnが参照する本体ローカル宣言がスコープ未定義のままUndefined variableになっていた
        const bool saved_inference = lambda_return_inference_;
        lambda_return_inference_ = true;
        for (auto& stmt : stmts) {
            check_statement(*stmt);
        }
        lambda_return_inference_ = saved_inference;
        if (current_return_type_) {
            return_type = current_return_type_;
        }
    }

    // 戻り値型を復元
    current_return_type_ = saved_return_type;

    lambda_body_scope_levels_.pop_back();
    scopes_.pop();

    // キャプチャされる変数を特定
    // used_identifiersは使用時点の束縛（パラメータ・ローカル）を除いた自由識別子のみを含む
    lambda.captures.clear();
    for (const auto& name : used_identifiers) {
        // 外側のスコープで定義されているか確認
        auto sym = scopes_.current().lookup(name);
        if (sym && sym->type) {
            ast::LambdaExpr::Capture cap;
            cap.name = name;
            cap.type = sym->type;
            cap.by_ref = false;  // デフォルトは値キャプチャ
            lambda.captures.push_back(cap);

            debug::tc::log(debug::tc::Id::Resolved, "Lambda captures: " + name,
                           debug::Level::Debug);
        }
        // 見つからない場合は、グローバル変数や関数かもしれないので無視
    }

    // キャプチャ付きクロージャ変数を別のラムダがキャプチャすると、ラムダリフティング後は環境メタデータを持たない裸の関数ポインタに退化しキャプチャ引数へ呼び出し引数が差し替わるため拒否する
    // ネストしたラムダ経由でだけ使う推移的なキャプチャは、それを直接使うネスト側のラムダが同じ診断を出すため二重に報告しない
    for (const auto& cap : lambda.captures) {
        if (closure_vars_.count(cap.name) > 0 && direct_identifiers.count(cap.name) > 0) {
            error(current_span_,
                  i18n::msgf(i18n::MsgId::TcCannotCaptureCapturingClosure, cap.name));
        }
    }

    // 値キャプチャした変数への書き込みは元の変数に反映されないため診断で拒否する（キャプチャは読み取り専用。R4）
    {
        std::unordered_set<std::string> captured_names;
        for (const auto& cap : lambda.captures) {
            captured_names.insert(cap.name);
        }
        for (const auto& name : mutated_names) {
            if (captured_names.count(name) > 0) {
                error(current_span_, i18n::msgf(i18n::MsgId::TcCannotAssignCapturedVar, name));
            }
        }
        // キャプチャは外側の変数の借用（ラムダ関数側では破棄しない）でクロージャは複数回呼び出され得るため、本体からのmoveは外側が所有する値を呼び出しごとに奪う（dtor持ちなら二重解放）。
        // ループ内moveの制限と同じ理由で拒否する
        for (const auto& name : moved_names) {
            if (captured_names.count(name) > 0) {
                error(lambda_span, i18n::msgf(i18n::MsgId::TcCannotMoveCapturedVar, name));
            }
        }
    }

    // dtor持ち構造体の値キャプチャは元の資源を共有する暗黙コピーのため、let・代入・return・引数の暗黙コピーと同じく診断する
    for (const auto& cap : lambda.captures) {
        check_dtor_capture_policy(cap.name, cap.type, lambda_span);
    }

    // 関数ポインタ型を構築: ReturnType*(ParamTypes...)
    auto func_type = std::make_shared<ast::Type>(ast::TypeKind::Function);
    func_type->return_type = return_type;
    func_type->param_types = std::move(param_types);

    return func_type;
}

// 式がキャプチャ付きクロージャ（ラムダ直書きまたはclosure_vars_の変数参照）か（V5〜V7）
bool TypeChecker::is_capturing_closure_expr(const ast::Expr& expr) const {
    if (const auto* lam = expr.as<ast::LambdaExpr>()) {
        return !lam->captures.empty();
    }
    if (const auto* ident = expr.as<ast::IdentExpr>()) {
        return closure_vars_.count(ident->name) > 0;
    }
    // move式はクロージャ変数をそのまま移すだけなので、移した先の値もキャプチャ付きクロージャとして扱う
    if (const auto* mv = expr.as<ast::MoveExpr>()) {
        return mv->operand && is_capturing_closure_expr(*mv->operand);
    }
    // 関数型の値への&は関数ポインタ値そのものになるため、&を付けてもキャプチャ付きクロージャとして扱う（apply(&f, x) や return &f の持ち出しを、&の無い形と同じ規則で拒否する）
    if (const auto* unary = expr.as<ast::UnaryExpr>()) {
        return unary->op == ast::UnaryOp::AddrOf && unary->operand &&
               is_capturing_closure_expr(*unary->operand);
    }
    return false;
}

void TypeChecker::reject_capturing_closure_arg(const ast::Expr& arg, size_t index,
                                               const std::string& callee) {
    if (is_capturing_closure_expr(arg)) {
        error(arg.span.is_empty() ? current_span_ : arg.span,
              i18n::msgf(i18n::MsgId::TcCannotPassCapturingClosureFunction,
                         std::to_string(index + 1), callee));
    }
}

}  // namespace cm
