// ============================================================
// HIR lowering - match式（パターン条件の構築・ガード・複製）
// ============================================================

#include "internal/base/format/text.hpp"
#include "internal/hir/lowering/expr/internal.hpp"
#include "internal/hir/lowering/fwd.hpp"

#include <algorithm>
#include <cstddef>
#include <memory>
#include <string>
#include <utility>
#include <vector>

namespace cm::hir {

// match式のlowering
// v0.13.0: 両方の形式をサポート:
//   - 式形式: pattern => expr (三項演算子チェーンに変換)
//   - ブロック形式: 文として処理されるのでここでは呼ばれない
HirExprPtr HirLowering::lower_match(ast::MatchExpr& match, TypePtr type) {
    // 全てのarmが式形式かチェック
    bool all_expr_form = true;
    for (auto& arm : match.arms) {
        if (arm.is_block_form) {
            all_expr_form = false;
            break;
        }
    }

    // ブロック形式が混在している場合は警告してダミー値を返す
    if (!all_expr_form) {
        debug::hir::log(debug::hir::Id::Warning,
                        "match with block arms should be used as statement", debug::Level::Warn);
        auto lit = std::make_unique<HirLiteral>();
        lit->value = int64_t{0};
        return std::make_unique<HirExpr>(std::move(lit), ast::make_void());
    }

    // 式形式: 三項演算子のチェーンに変換
    auto scrutinee = lower_expr(*match.scrutinee);
    auto scrutinee_type = match.scrutinee->type;
    const std::string enum_name = match_enum_name(match);

    // アームは記述順に評価する（先勝ち）。無条件に一致するアームより後ろには到達しないため下ろさない
    size_t arm_count = match.arms.size();
    for (size_t i = 0; i < match.arms.size(); ++i) {
        if (is_match_catch_all(match.arms[i])) {
            arm_count = i + 1;
            break;
        }
    }

    // 末尾のアームから逆順に三項演算子を入れ子にする（どのアームにも一致しなければ型の既定値）
    HirExprPtr result = nullptr;
    for (size_t idx = arm_count; idx-- > 0;) {
        auto& arm = match.arms[idx];
        auto bindings = collect_match_bindings(match, arm, scrutinee, scrutinee_type, enum_name);

        // このアームの値（パターン束縛は束縛値で置換して参照する）
        HirExprPtr arm_value;
        if (arm.expr_body) {
            // ペイロードの束縛をそのまま値として返すアーム（r・move r）はペイロードの所有を式の結果へ移す
            const bool binds_payload =
                arm.pattern && arm.pattern->kind == ast::MatchPatternKind::EnumVariantWithBinding &&
                !arm.pattern->binding_name.empty() && arm.pattern->binding_name != "_";
            ast::Expr* value_body = arm.expr_body.get();
            if (binds_payload) {
                if (auto* move_body = value_body->as<ast::MoveExpr>()) {
                    if (auto* ident = move_body->operand->as<ast::IdentExpr>();
                        ident && ident->name == arm.pattern->binding_name) {
                        value_body = move_body->operand.get();
                    }
                }
            }
            arm_value = lower_expr_with_match_bindings(*value_body, bindings);
            if (auto* ident = value_body->as<ast::IdentExpr>();
                binds_payload && ident && ident->name == arm.pattern->binding_name && arm_value) {
                if (auto* moved = std::get_if<std::unique_ptr<HirEnumPayload>>(&arm_value->kind);
                    moved && *moved) {
                    (*moved)->is_moved_from = true;
                }
            }
        } else {
            arm_value = make_default_value(type);
        }

        auto cond = build_match_arm_condition(scrutinee, scrutinee_type, arm, bindings);
        if (!cond) {
            // 無条件に一致するアームは最後に評価されるアームなので、その値がチェーンの終端になる
            result = std::move(arm_value);
            continue;
        }
        if (!result) {
            result = make_default_value(type);
        }

        auto ternary = std::make_unique<HirTernary>();
        ternary->condition = std::move(cond);
        ternary->then_expr = std::move(arm_value);
        ternary->else_expr = std::move(result);
        result = std::make_unique<HirExpr>(std::move(ternary), type);
    }

    if (!result) {
        result = make_default_value(type);
    }
    return result;
}

// ガード無しの _ や変数束縛のように、どの値にも無条件で一致するアームか
bool HirLowering::is_match_catch_all(const ast::MatchArm& arm) {
    if (arm.guard) {
        return false;
    }
    return !arm.pattern || arm.pattern->kind == ast::MatchPatternKind::Wildcard ||
           arm.pattern->kind == ast::MatchPatternKind::Variable;
}

// ペイロード付きenumパターンのenum名（scrutineeの型名、無ければパターンの修飾名から求める）
std::string HirLowering::match_enum_name(const ast::MatchExpr& match) {
    if (match.scrutinee && match.scrutinee->type && !match.scrutinee->type->name.empty()) {
        return match.scrutinee->type->name;
    }
    for (const auto& arm : match.arms) {
        if (arm.pattern && (arm.pattern->kind == ast::MatchPatternKind::EnumVariant ||
                            arm.pattern->kind == ast::MatchPatternKind::EnumVariantWithBinding)) {
            const std::string& variant_name = arm.pattern->enum_variant;
            auto sep = variant_name.rfind("::");
            if (sep != std::string::npos) {
                return variant_name.substr(0, sep);
            }
        }
    }
    return "";
}

// EnumVariantWithBindingパターンのペイロード型（総称enumは型引数で具体化し、typedefエイリアスは実体型へ解決する）
TypePtr HirLowering::match_payload_type(const ast::MatchExpr& match,
                                        const ast::MatchPattern& pattern,
                                        const std::string& enum_name,
                                        const TypePtr& fallback) const {
    TypePtr payload_type = fallback;
    auto enum_it = enum_name.empty() ? enum_defs_.end() : enum_defs_.find(enum_name);
    if (enum_it != enum_defs_.end() && enum_it->second) {
        // バリアント名（Type::Variant形式の最終セグメント）の先頭フィールド型を取得する
        const std::string short_variant = cm::text::strip_namespace(pattern.enum_variant);
        for (const auto& member : enum_it->second->members) {
            if (member.name == short_variant && !member.fields.empty()) {
                payload_type = member.fields[0].second;
                break;
            }
        }
        // ジェネリック型パラメータを具体型に置換する（Result<T, E>のTをint等に置換）
        if (payload_type && match.scrutinee && match.scrutinee->type &&
            !match.scrutinee->type->type_args.empty() && !enum_it->second->generic_params.empty()) {
            const auto& generic_params = enum_it->second->generic_params;
            const auto& type_args = match.scrutinee->type->type_args;
            for (size_t gi = 0; gi < generic_params.size() && gi < type_args.size(); ++gi) {
                if (payload_type->name == generic_params[gi]) {
                    payload_type = type_args[gi];
                    break;
                }
            }
        }
    }
    // typedefエイリアスは実体型へ解決してから束縛する（未解決だとMIRの添字loweringがスライスと認識できない）
    return resolve_typedef_alias(payload_type);
}

// アームのパターンが導入する束縛を集める（"_" は束縛しない）
std::vector<HirLowering::MatchBinding> HirLowering::collect_match_bindings(
    const ast::MatchExpr& match, const ast::MatchArm& arm, const HirExprPtr& scrutinee,
    const TypePtr& scrutinee_type, const std::string& enum_name) {
    std::vector<MatchBinding> bindings;
    if (!arm.pattern) {
        return bindings;
    }
    const auto& pattern = *arm.pattern;
    switch (pattern.kind) {
        case ast::MatchPatternKind::Variable:
            // 変数束縛パターン: scrutineeそのものを束縛する
            if (!pattern.var_name.empty()) {
                bindings.push_back({pattern.var_name, scrutinee_type, clone_hir_expr(scrutinee)});
            }
            break;
        case ast::MatchPatternKind::EnumVariantWithBinding:
            // ペイロード付きenumパターン: 条件側のタグ比較で一致を確認済みのペイロードを束縛する
            if (!pattern.binding_name.empty() && pattern.binding_name != "_") {
                TypePtr payload_type =
                    match_payload_type(match, pattern, enum_name, scrutinee_type);
                auto payload = std::make_unique<HirEnumPayload>();
                payload->scrutinee = clone_hir_expr(scrutinee);
                payload->variant_name = pattern.enum_variant;
                payload->payload_type = payload_type;
                bindings.push_back({pattern.binding_name, payload_type,
                                    std::make_unique<HirExpr>(std::move(payload), payload_type)});
            }
            break;
        case ast::MatchPatternKind::Type:
            // ユニオンの型パターン: 条件側の is でタグ確認済みのため as で取り出して束縛する
            if (!pattern.binding_name.empty() && pattern.binding_name != "_") {
                auto as_cast = std::make_unique<HirCast>();
                as_cast->operand = clone_hir_expr(scrutinee);
                as_cast->target_type = pattern.type_pattern;
                bindings.push_back(
                    {pattern.binding_name, pattern.type_pattern,
                     std::make_unique<HirExpr>(std::move(as_cast), pattern.type_pattern)});
            }
            break;
        default:
            break;
    }
    return bindings;
}

// パターン束縛を参照できる状態で式を下ろす（ガードと式形式アーム本体用）
HirExprPtr HirLowering::lower_expr_with_match_bindings(ast::Expr& expr,
                                                       const std::vector<MatchBinding>& bindings) {
    const size_t depth = match_binding_scope_.size();
    for (const auto& binding : bindings) {
        match_binding_scope_.emplace_back(binding.name, &binding.value);
    }
    auto lowered = lower_expr(expr);
    match_binding_scope_.erase(match_binding_scope_.begin() + static_cast<std::ptrdiff_t>(depth),
                               match_binding_scope_.end());
    return lowered;
}

// アームの一致条件（パターン検査とガードの論理積）。無条件に一致するアームはnullptrを返す
HirExprPtr HirLowering::build_match_arm_condition(const HirExprPtr& scrutinee,
                                                  const TypePtr& scrutinee_type, ast::MatchArm& arm,
                                                  const std::vector<MatchBinding>& bindings) {
    // _ と変数束縛はパターン検査が不要（ガードだけが条件になる）
    const bool irrefutable = !arm.pattern || arm.pattern->kind == ast::MatchPatternKind::Wildcard ||
                             arm.pattern->kind == ast::MatchPatternKind::Variable;
    HirExprPtr cond = irrefutable ? nullptr : build_match_condition(scrutinee, scrutinee_type, arm);
    if (!arm.guard) {
        return cond;
    }

    // ガードはパターン検査が成立した後にだけ評価され（&&の短絡）、パターン束縛を参照できる
    auto guard = lower_expr_with_match_bindings(*arm.guard, bindings);
    if (!cond) {
        return guard;
    }
    auto and_cond = std::make_unique<HirBinary>();
    and_cond->op = HirBinaryOp::And;
    and_cond->lhs = std::move(cond);
    and_cond->rhs = std::move(guard);
    return std::make_unique<HirExpr>(std::move(and_cond), ast::make_bool());
}

// 型に応じたデフォルト値を生成
HirExprPtr HirLowering::make_default_value(TypePtr type) {
    auto lit = std::make_unique<HirLiteral>();

    if (type && type->kind == ast::TypeKind::String) {
        lit->value = std::string("");
    } else if (type && type->kind == ast::TypeKind::Bool) {
        lit->value = false;
    } else if (type &&
               (type->kind == ast::TypeKind::Float || type->kind == ast::TypeKind::Double)) {
        lit->value = 0.0;
    } else if (type && type->kind == ast::TypeKind::Char) {
        lit->value = '\0';
    } else {
        lit->value = int64_t{0};
    }

    return std::make_unique<HirExpr>(std::move(lit), type);
}

// matchパターンの条件式を構築（単一パターン用ヘルパー）
HirExprPtr HirLowering::build_single_pattern_condition(const HirExprPtr& scrutinee,
                                                       const ast::MatchPattern& pattern) {
    HirExprPtr scrutinee_copy = clone_hir_expr(scrutinee);

    switch (pattern.kind) {
        case ast::MatchPatternKind::Type: {
            // ユニオンの型パターン: expr is Type と同じ check_only cast を生成
            auto is_cast = std::make_unique<HirCast>();
            is_cast->operand = std::move(scrutinee_copy);
            is_cast->target_type = pattern.type_pattern;
            is_cast->check_only = true;
            return std::make_unique<HirExpr>(std::move(is_cast), ast::make_bool());
        }

        case ast::MatchPatternKind::Literal: {
            auto pattern_value = lower_expr(*pattern.value);
            // bit[N] スクルティニは比較型をuintへ正規化（ICmp型不一致防止）
            if (scrutinee_copy && scrutinee_copy->type &&
                scrutinee_copy->type->kind == ast::TypeKind::Array &&
                scrutinee_copy->type->element_type &&
                scrutinee_copy->type->element_type->kind == ast::TypeKind::Bit) {
                scrutinee_copy->type = ast::make_uint();
            }
            auto cond = std::make_unique<HirBinary>();
            cond->op = HirBinaryOp::Eq;
            cond->lhs = std::move(scrutinee_copy);
            cond->rhs = std::move(pattern_value);
            return std::make_unique<HirExpr>(std::move(cond),
                                             std::make_shared<ast::Type>(ast::TypeKind::Bool));
        }

        case ast::MatchPatternKind::EnumVariant: {
            // scrutineeがint型（単純enum）の場合は直接値比較
            // scrutineeがTagged Union型の場合は__tagアクセス
            HirExprPtr lhs_expr;

            // パターン値からenum名を抽出してassociated dataを持つかチェック
            bool is_tagged_union = false;
            std::string variant_full_name;
            if (pattern.value) {
                if (auto* member = pattern.value->as<ast::MemberExpr>()) {
                    // MemberExpr形式: Enum.Variant
                    if (auto* obj = member->object->as<ast::IdentExpr>()) {
                        std::string enum_name = obj->name;
                        variant_full_name = enum_name + "::" + member->member;
                        auto it = enum_defs_.find(enum_name);
                        if (it != enum_defs_.end() && it->second) {
                            is_tagged_union = it->second->is_tagged_union();
                        }
                    }
                } else if (auto* ident = pattern.value->as<ast::IdentExpr>()) {
                    // IdentExpr形式: EnumName::Variant（::を含む場合。variantは常に最終セグメントのため、ネストenumも最後の::で分割する）
                    variant_full_name = ident->name;
                    size_t pos = ident->name.rfind("::");
                    if (pos != std::string::npos) {
                        std::string enum_name = ident->name.substr(0, pos);
                        auto it = enum_defs_.find(enum_name);
                        if (it != enum_defs_.end() && it->second) {
                            is_tagged_union = it->second->is_tagged_union();
                        }
                    }
                }
            }

            // パターン値を生成
            HirExprPtr pattern_value;
            if (is_tagged_union && !variant_full_name.empty()) {
                // Tagged Union: タグ値を直接intリテラルとして生成
                // lower_exprを使うとHirEnumConstruct(構造体型)が返され、__tag(int)との比較で型不一致になる
                auto ev_it = enum_values_.find(variant_full_name);
                if (ev_it != enum_values_.end()) {
                    auto tag_lit = std::make_unique<HirLiteral>();
                    tag_lit->value = ev_it->second;
                    pattern_value = std::make_unique<HirExpr>(std::move(tag_lit), ast::make_int());
                } else {
                    pattern_value = lower_expr(*pattern.value);
                }
            } else {
                pattern_value = lower_expr(*pattern.value);
            }

            if (is_tagged_union) {
                // Tagged Union: scrutinee.tag (field[0]) を抽出して比較
                auto tag_access = std::make_unique<HirMember>();
                tag_access->object = std::move(scrutinee_copy);
                tag_access->member = "__tag";  // tagフィールド
                lhs_expr = std::make_unique<HirExpr>(std::move(tag_access), make_int());
            } else {
                // 単純なenum（int型）: 直接比較
                lhs_expr = std::move(scrutinee_copy);
            }

            auto cond = std::make_unique<HirBinary>();
            cond->op = HirBinaryOp::Eq;
            cond->lhs = std::move(lhs_expr);
            cond->rhs = std::move(pattern_value);
            return std::make_unique<HirExpr>(std::move(cond),
                                             std::make_shared<ast::Type>(ast::TypeKind::Bool));
        }

        case ast::MatchPatternKind::EnumVariantWithBinding: {
            // Tagged Union: scrutinee.tag (field[0]) を抽出して比較
            auto tag_access = std::make_unique<HirMember>();
            tag_access->object = std::move(scrutinee_copy);
            tag_access->member = "__tag";  // tagフィールド
            auto tag_expr = std::make_unique<HirExpr>(std::move(tag_access), make_int());

            // タグ値を直接intリテラルとして生成
            // lower_exprを使うとTagged Union型のHirEnumConstructが返されるため、__tag(int)との比較で型不一致になる
            HirExprPtr pattern_value;
            auto ev_it = enum_values_.find(pattern.enum_variant);
            if (ev_it != enum_values_.end()) {
                auto tag_lit = std::make_unique<HirLiteral>();
                tag_lit->value = ev_it->second;
                pattern_value = std::make_unique<HirExpr>(std::move(tag_lit), ast::make_int());
            } else {
                // フォールバック: lower_exprを使用
                auto enum_variant_ident = ast::make_ident(pattern.enum_variant, {});
                pattern_value = lower_expr(*enum_variant_ident);
            }

            auto cond = std::make_unique<HirBinary>();
            cond->op = HirBinaryOp::Eq;
            cond->lhs = std::move(tag_expr);
            cond->rhs = std::move(pattern_value);
            return std::make_unique<HirExpr>(std::move(cond),
                                             std::make_shared<ast::Type>(ast::TypeKind::Bool));
        }

        case ast::MatchPatternKind::Variable:
        case ast::MatchPatternKind::Wildcard: {
            auto lit = std::make_unique<HirLiteral>();
            lit->value = true;
            return std::make_unique<HirExpr>(std::move(lit),
                                             std::make_shared<ast::Type>(ast::TypeKind::Bool));
        }

        case ast::MatchPatternKind::Masked: {
            // (scrutinee & mask) == value。
            // bit[N] スクルティニ（ビットスライス結果等）は比較型をuintへ正規化する（bit[N]定数がLLVMでiNに、値側がi32になりICmp型不一致になるため）
            ast::TypePtr cmp_type = scrutinee->type;
            if (cmp_type && cmp_type->kind == ast::TypeKind::Array && cmp_type->element_type &&
                cmp_type->element_type->kind == ast::TypeKind::Bit) {
                cmp_type = ast::make_uint();
                if (scrutinee_copy) {
                    scrutinee_copy->type = cmp_type;
                }
            }
            auto band = std::make_unique<HirBinary>();
            band->op = HirBinaryOp::BitAnd;
            band->lhs = std::move(scrutinee_copy);
            band->rhs = make_int_lit(pattern.masked_mask, cmp_type);
            auto masked = std::make_unique<HirExpr>(std::move(band), cmp_type);
            auto cond = std::make_unique<HirBinary>();
            cond->op = HirBinaryOp::Eq;
            cond->lhs = std::move(masked);
            cond->rhs = make_int_lit(pattern.masked_value, cmp_type);
            return std::make_unique<HirExpr>(std::move(cond),
                                             std::make_shared<ast::Type>(ast::TypeKind::Bool));
        }

        case ast::MatchPatternKind::Range: {
            // 範囲パターン: start <= scrutinee && scrutinee <= end
            auto start_val = lower_expr(*pattern.range_start);
            auto end_val = lower_expr(*pattern.range_end);
            auto scrutinee_copy2 = clone_hir_expr(scrutinee);

            // scrutinee >= start
            auto ge_cond = std::make_unique<HirBinary>();
            ge_cond->op = HirBinaryOp::Ge;
            ge_cond->lhs = std::move(scrutinee_copy);
            ge_cond->rhs = std::move(start_val);
            auto ge_expr = std::make_unique<HirExpr>(
                std::move(ge_cond), std::make_shared<ast::Type>(ast::TypeKind::Bool));

            // scrutinee <= end
            auto le_cond = std::make_unique<HirBinary>();
            le_cond->op = HirBinaryOp::Le;
            le_cond->lhs = std::move(scrutinee_copy2);
            le_cond->rhs = std::move(end_val);
            auto le_expr = std::make_unique<HirExpr>(
                std::move(le_cond), std::make_shared<ast::Type>(ast::TypeKind::Bool));

            // ge && le
            auto and_cond = std::make_unique<HirBinary>();
            and_cond->op = HirBinaryOp::And;
            and_cond->lhs = std::move(ge_expr);
            and_cond->rhs = std::move(le_expr);
            return std::make_unique<HirExpr>(std::move(and_cond),
                                             std::make_shared<ast::Type>(ast::TypeKind::Bool));
        }

        case ast::MatchPatternKind::Or: {
            // 再帰的にORパターンを処理
            if (pattern.or_patterns.empty()) {
                auto lit = std::make_unique<HirLiteral>();
                lit->value = false;
                return std::make_unique<HirExpr>(std::move(lit),
                                                 std::make_shared<ast::Type>(ast::TypeKind::Bool));
            }

            // 最初のパターンの条件を構築
            HirExprPtr result = build_single_pattern_condition(scrutinee, *pattern.or_patterns[0]);

            // 残りのパターンをOR結合
            for (size_t i = 1; i < pattern.or_patterns.size(); ++i) {
                auto next_cond = build_single_pattern_condition(scrutinee, *pattern.or_patterns[i]);

                auto or_cond = std::make_unique<HirBinary>();
                or_cond->op = HirBinaryOp::Or;
                or_cond->lhs = std::move(result);
                or_cond->rhs = std::move(next_cond);
                result = std::make_unique<HirExpr>(
                    std::move(or_cond), std::make_shared<ast::Type>(ast::TypeKind::Bool));
            }

            return result;
        }
    }

    auto lit = std::make_unique<HirLiteral>();
    lit->value = false;
    return std::make_unique<HirExpr>(std::move(lit),
                                     std::make_shared<ast::Type>(ast::TypeKind::Bool));
}

// matchパターンの条件式を構築
HirExprPtr HirLowering::build_match_condition(const HirExprPtr& scrutinee,
                                              TypePtr /*scrutinee_type*/,
                                              const ast::MatchArm& arm) {
    return build_single_pattern_condition(scrutinee, *arm.pattern);
}

// HIR式の簡易クローン
HirExprPtr HirLowering::clone_hir_expr(const HirExprPtr& expr) {
    if (!expr)
        return nullptr;

    if (auto* var = std::get_if<std::unique_ptr<HirVarRef>>(&expr->kind)) {
        auto clone = std::make_unique<HirVarRef>();
        clone->name = (*var)->name;
        return std::make_unique<HirExpr>(std::move(clone), expr->type, expr->span);
    }

    if (auto* lit = std::get_if<std::unique_ptr<HirLiteral>>(&expr->kind)) {
        auto clone = std::make_unique<HirLiteral>();
        clone->value = (*lit)->value;
        clone->bit_info = (*lit)->bit_info;
        // 脱糖済み補間部分式も保持する（shared所有。落とすとテキスト解決へのフォールバックになる。第4段b）
        clone->interp_parts = (*lit)->interp_parts;
        return std::make_unique<HirExpr>(std::move(clone), expr->type, expr->span);
    }

    if (auto* member = std::get_if<std::unique_ptr<HirMember>>(&expr->kind)) {
        auto clone = std::make_unique<HirMember>();
        clone->object = clone_hir_expr((*member)->object);
        clone->member = (*member)->member;
        return std::make_unique<HirExpr>(std::move(clone), expr->type, expr->span);
    }

    if (auto* binary = std::get_if<std::unique_ptr<HirBinary>>(&expr->kind)) {
        auto clone = std::make_unique<HirBinary>();
        clone->op = (*binary)->op;
        clone->lhs = clone_hir_expr((*binary)->lhs);
        clone->rhs = clone_hir_expr((*binary)->rhs);
        return std::make_unique<HirExpr>(std::move(clone), expr->type, expr->span);
    }

    if (auto* unary = std::get_if<std::unique_ptr<HirUnary>>(&expr->kind)) {
        auto clone = std::make_unique<HirUnary>();
        clone->op = (*unary)->op;
        clone->operand = clone_hir_expr((*unary)->operand);
        return std::make_unique<HirExpr>(std::move(clone), expr->type, expr->span);
    }

    if (auto* index = std::get_if<std::unique_ptr<HirIndex>>(&expr->kind)) {
        auto clone = std::make_unique<HirIndex>();
        clone->object = clone_hir_expr((*index)->object);
        clone->index = clone_hir_expr((*index)->index);
        return std::make_unique<HirExpr>(std::move(clone), expr->type, expr->span);
    }

    // HirEnumPayloadのクローン
    if (auto* payload = std::get_if<std::unique_ptr<HirEnumPayload>>(&expr->kind)) {
        auto clone = std::make_unique<HirEnumPayload>();
        clone->scrutinee = clone_hir_expr((*payload)->scrutinee);
        clone->variant_name = (*payload)->variant_name;
        clone->payload_type = (*payload)->payload_type;
        return std::make_unique<HirExpr>(std::move(clone), expr->type, expr->span);
    }

    // HirCastのクローン（ユニオン型パターンの束縛値 scrutinee as T 等）
    if (auto* cast = std::get_if<std::unique_ptr<HirCast>>(&expr->kind)) {
        auto clone = std::make_unique<HirCast>();
        clone->operand = clone_hir_expr((*cast)->operand);
        clone->target_type = (*cast)->target_type;
        clone->check_only = (*cast)->check_only;
        return std::make_unique<HirExpr>(std::move(clone), expr->type, expr->span);
    }

    debug::hir::log(debug::hir::Id::Warning, "Complex expression cloning not fully supported",
                    debug::Level::Warn);

    auto clone = std::make_unique<HirLiteral>();
    clone->value = int64_t{0};
    return std::make_unique<HirExpr>(std::move(clone), expr->type, expr->span);
}

}  // namespace cm::hir
