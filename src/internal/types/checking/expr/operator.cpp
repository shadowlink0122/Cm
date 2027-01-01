// ============================================================
// TypeChecker 実装 - 二項・単項・三項演算子とインデックス・スライス式の型推論
// ============================================================

#include "internal/base/format/text.hpp"
#include "internal/base/i18n.hpp"
#include "internal/types/type_checker.hpp"

#include <deque>
#include <functional>
#include <memory>
#include <optional>
#include <set>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace cm {

namespace {

// 演算子インターフェース名から演算子記号を引く（オーバーロード受理判定のメソッド表キーoperator<記号>用）
std::string op_symbol_for(const std::string& iface_name) {
    if (iface_name == "Add")
        return "+";
    if (iface_name == "Sub")
        return "-";
    if (iface_name == "Mul")
        return "*";
    if (iface_name == "Div")
        return "/";
    if (iface_name == "Mod")
        return "%";
    if (iface_name == "BitAnd")
        return "&";
    if (iface_name == "BitOr")
        return "|";
    if (iface_name == "BitXor")
        return "^";
    if (iface_name == "Shl")
        return "<<";
    if (iface_name == "Shr")
        return ">>";
    if (iface_name == "Eq")
        return "==";
    if (iface_name == "Ord")
        return "<";
    return "";
}

// オペランドを昇格先型へ包む明示Castノードを挿入する（Y4）。
// 型検査を変換判断の唯一の点とし、HIR/MIR/コード生成は「二項演算のオペランドは同型」を前提にできる
void wrap_operand_cast(ast::ExprPtr& operand, const ast::TypePtr& target) {
    Span span = operand->span;
    auto cast = std::make_unique<ast::CastExpr>(std::move(operand), target);
    operand = std::make_unique<ast::Expr>(std::move(cast), span);
    operand->type = target;
}

// derive合成本体の比較式（self.<field> == other.<field>、配列フィールドは self.<field>[i]）から比較対象のフィールド名を取り出す（取り出せなければ空文字列）
std::string derived_compare_field_name(const ast::Expr* e) {
    while (e) {
        if (const auto* idx = e->as<ast::IndexExpr>()) {
            e = idx->object.get();
            continue;
        }
        if (const auto* mem = e->as<ast::MemberExpr>()) {
            const auto* obj = mem->object ? mem->object->as<ast::IdentExpr>() : nullptr;
            if (obj && obj->name == "self") {
                return mem->member;
            }
            e = mem->object.get();
            continue;
        }
        break;
    }
    return "";
}

// 比較の診断に出す型の表記。typedefで定義したユニオンはtype_to_stringでは "<union>" になるため、変種を " | " で連ねて表す
std::string comparison_type_text(const ast::TypePtr& t) {
    if (t && t->kind == ast::TypeKind::Union && t->name.empty() && t->type_args.empty()) {
        std::string text;
        for (const auto& variant : ast::union_variant_types(t)) {
            if (!text.empty()) {
                text += " | ";
            }
            text += variant ? ast::type_to_string(*variant) : "?";
        }
        if (!text.empty()) {
            return text;
        }
    }
    return t ? ast::type_to_string(*t) : "";
}

// typedef名を実体の型へ解く（resolve_typedefは名前空間修飾の書き換えを伴うため、ここでは表を直接引く）
ast::TypePtr unalias_typedef(const std::unordered_map<std::string, ast::TypePtr>& typedefs,
                             const ast::TypePtr& type) {
    ast::TypePtr t = type;
    for (int hop = 0; hop < 8 && t && t->kind == ast::TypeKind::Struct; ++hop) {
        auto td = typedefs.find(t->name);
        if (td == typedefs.end() || !td->second || td->second == t) {
            break;
        }
        t = td->second;
    }
    return t;
}

}  // namespace

bool TypeChecker::is_interface_value_type(const ast::TypePtr& type) const {
    const ast::TypePtr t = unalias_typedef(typedef_defs_, type);
    if (!t) {
        return false;
    }
    if (t->kind == ast::TypeKind::Interface) {
        return true;
    }
    if (t->kind != ast::TypeKind::Struct || t->name.empty()) {
        return false;
    }
    // 組み込みインターフェース名と同名のユーザー構造体・enum・型パラメータを取り違えないよう、それらとして登録済みの名前は除く
    const std::string base = strip_spec_suffix(t->name);
    if (struct_defs_.count(t->name) > 0 || struct_defs_.count(base) > 0 ||
        enum_names_.count(base) > 0 || generic_context_.has_type_param(t->name)) {
        return false;
    }
    return interface_names_.count(t->name) > 0 || interface_names_.count(base) > 0;
}

std::string TypeChecker::interface_reached_by_builtin_eq(const ast::TypePtr& type,
                                                         bool eq_impl_applies) {
    // 浅い順（幅優先）に辿るため、構造体・enumは最初に現れた最も浅い位置で一度だけ展開すれば足り、自身のスライスを多数持つ再帰型でも探索が膨らまない
    struct Pending {
        ast::TypePtr type;
        // 型がEq実装を持つ構造体ならそのoperator==が比較を担う位置か
        bool eq_applies;
        int depth;
    };
    // 深さの上限は自身の配列へ解決されるtypedefのような構造体を経由しない循環を止めるための安全弁
    constexpr int kMaxDepth = 32;
    // 多相再帰（P<T>がP<P<T>>のスライスを持つ等）は展開のたびに別の型が現れ一度きりの展開では止まらないため、展開する型の数にも上限を設ける（超えたら到達しないものとして扱う）
    constexpr int kMaxExpandedTypes = 512;
    std::deque<Pending> queue;
    std::unordered_set<std::string> expanded;
    queue.push_back({type, eq_impl_applies, 0});
    while (!queue.empty()) {
        Pending cur = std::move(queue.front());
        queue.pop_front();
        if (!cur.type || cur.depth > kMaxDepth) {
            continue;
        }
        const ast::TypePtr t = unalias_typedef(typedef_defs_, cur.type);
        if (!t) {
            continue;
        }
        if (is_interface_value_type(t)) {
            return ast::type_to_string(*t);
        }
        const int next = cur.depth + 1;
        if (t->kind == ast::TypeKind::Array) {
            // 固定長配列・スライスの==は要素ごとの構造比較になり、要素の構造体のoperator==は呼ばれない
            queue.push_back({t->element_type, false, next});
            continue;
        }
        if (t->kind == ast::TypeKind::Union) {
            // ユニオン同士の==はタグ一致時にアクティブな変種どうしをその変種の型の==で比較する（変種の構造体がEqを実装していればそのoperator==が使われる）
            for (const auto& variant : ast::union_variant_types(t)) {
                queue.push_back({variant, cur.eq_applies, next});
            }
            continue;
        }
        if (t->kind != ast::TypeKind::Struct) {
            // ポインタはアドレス比較、プリミティブは値比較でありインターフェース値へ到達しない
            continue;
        }
        if (!expanded.insert(ast::type_to_string(*t) + (cur.eq_applies ? "/eq" : "/raw")).second) {
            continue;
        }
        if (expanded.size() > static_cast<size_t>(kMaxExpandedTypes)) {
            return "";
        }
        const std::string base = strip_spec_suffix(t->name);
        // ペイロード付きenumの==はタグ一致時にペイロードを比較する（値enumはペイロードを持たない）
        auto en_it = enum_defs_.find(base);
        if (en_it != enum_defs_.end()) {
            if (!en_it->second) {
                continue;
            }
            const auto& en = *en_it->second;
            const bool substitute =
                !en.generic_params.empty() && t->type_args.size() == en.generic_params.size();
            for (const auto& member : en.members) {
                for (const auto& field : member.fields) {
                    queue.push_back({substitute ? substitute_generic_type(
                                                      field.second, en.generic_params, t->type_args)
                                                : field.second,
                                     false, next});
                }
            }
            continue;
        }
        // 比較の起点（オペランドそのもの・derive合成本体のフィールド・ユニオンの変種）がEq実装（with Eq・impl ... for Eq）を持つ構造体なら、そのoperator==が比較を担い組み込みの構造比較は行われない。
        // 配列要素・enumペイロード・構造体フィールドとして入れ子になった構造体は、組み込みの構造比較がoperator==を呼ばずにフィールドまで辿るため、Eq実装の有無に関わらず辿る
        if (cur.eq_applies) {
            if (type_implements_operator(t, "==", "Eq")) {
                continue;
            }
            auto base_it = impl_interfaces_.find(base);
            if (base_it != impl_interfaces_.end() && base_it->second.count("Eq") > 0) {
                continue;
            }
        }
        auto st_it = struct_defs_.find(t->name);
        if (st_it == struct_defs_.end()) {
            st_it = struct_defs_.find(base);
        }
        if (st_it == struct_defs_.end() || !st_it->second) {
            continue;
        }
        // 組み込みの構造比較はフィールドごとの比較になる（derive合成本体のEq未実装ネスト構造体フィールド等）
        const auto& st = *st_it->second;
        const bool substitute =
            !st.generic_params.empty() && t->type_args.size() == st.generic_params.size();
        for (const auto& field : st.fields) {
            queue.push_back(
                {substitute ? substitute_generic_type(field.type, st.generic_params, t->type_args)
                            : field.type,
                 false, next});
        }
    }
    return "";
}

bool TypeChecker::reject_interface_comparison(const ast::BinaryExpr& binary,
                                              const ast::TypePtr& ltype,
                                              const ast::TypePtr& rtype) {
    const std::string op = ast::binary_op_str(binary.op);
    const bool is_eq_ne = binary.op == ast::BinaryOp::Eq || binary.op == ast::BinaryOp::Ne;
    std::string type_text;
    std::string iface;
    bool direct = false;
    for (const auto& t : {ltype, rtype}) {
        if (is_interface_value_type(t)) {
            type_text = ast::type_to_string(*t);
            iface = type_text;
            direct = true;
            break;
        }
    }
    // 順序比較に組み込みの構造比較は無いため、ネストした到達の検査は等値比較だけに行う。
    // バリアント名との比較（opt == Opt::None 等）はタグのみの比較でペイロードへ到達しないため対象外とする
    auto is_variant_name = [this](const ast::ExprPtr& e) {
        const auto* id = e ? e->as<ast::IdentExpr>() : nullptr;
        return id && enum_values_.count(id->name) > 0;
    };
    if (!direct && is_eq_ne && !is_variant_name(binary.left) && !is_variant_name(binary.right)) {
        // 片側だけがユニオンの比較（u == 5 等）は相手の型に一致する変種だけを相手と比較するため、ユニオン側の変種は辿らず相手側の検査に任せる
        const bool l_union = ltype->kind == ast::TypeKind::Union;
        const bool r_union = rtype->kind == ast::TypeKind::Union;
        for (const auto& t : {ltype, rtype}) {
            if (l_union != r_union && t->kind == ast::TypeKind::Union) {
                continue;
            }
            iface = interface_reached_by_builtin_eq(t);
            if (!iface.empty()) {
                type_text = comparison_type_text(t);
                break;
            }
        }
    }
    if (iface.empty()) {
        return false;
    }
    // derive合成本体（with Eq等の合成implはユーザーのソース位置を持たない）では、構造体名の位置へderiveの診断として報告する
    if (in_derived_impl_body_) {
        auto st_it = struct_defs_.find(current_impl_target_type_);
        if (st_it == struct_defs_.end()) {
            st_it = struct_defs_.find(strip_spec_suffix(current_impl_target_type_));
        }
        if (st_it != struct_defs_.end() && st_it->second) {
            std::string field = derived_compare_field_name(binary.left.get());
            if (field.empty()) {
                field = derived_compare_field_name(binary.right.get());
            }
            report_derive_interface_field(*st_it->second, is_eq_ne ? "Eq" : "Ord", field);
            return true;
        }
    }
    if (direct) {
        error(current_span_, i18n::msgf(i18n::MsgId::TcInterfaceValueComparison, type_text, op));
    } else {
        error(current_span_,
              i18n::msgf(i18n::MsgId::TcComparisonReachesInterfaceValue, type_text, op, iface));
    }
    return true;
}

ast::TypePtr TypeChecker::infer_binary(ast::BinaryExpr& binary) {
    // 代入演算子の場合、左辺がmove済み変数ならエラー
    // move後の変数は完全に無効化され、再代入も禁止
    bool is_assignment =
        (binary.op == ast::BinaryOp::Assign || binary.op == ast::BinaryOp::AddAssign ||
         binary.op == ast::BinaryOp::SubAssign || binary.op == ast::BinaryOp::MulAssign ||
         binary.op == ast::BinaryOp::DivAssign || binary.op == ast::BinaryOp::ModAssign ||
         binary.op == ast::BinaryOp::BitAndAssign || binary.op == ast::BinaryOp::BitOrAssign ||
         binary.op == ast::BinaryOp::BitXorAssign || binary.op == ast::BinaryOp::ShlAssign ||
         binary.op == ast::BinaryOp::ShrAssign);
    if (is_assignment) {
        if (auto* ident = binary.left->as<ast::IdentExpr>()) {
            // move済み変数への代入は禁止
            if (scopes_.current().is_moved(ident->name)) {
                error(binary.left->span,
                      i18n::msgf(i18n::MsgId::TcCannotAssignMovedVariableVariable, ident->name));
                return ast::make_error();
            }
        }
        // 代入先は書き込み位置なので、左辺の基底変数を初期化済みとして先にマークする（x = 1 / arr[i] = v / p.field = v を「使用前の未初期化」と誤検出しない）
        ast::Expr* base = binary.left.get();
        while (base) {
            if (auto* idx = base->as<ast::IndexExpr>()) {
                base = idx->object.get();
            } else if (auto* mem = base->as<ast::MemberExpr>()) {
                base = mem->object.get();
            } else if (auto* slc = base->as<ast::SliceExpr>()) {
                // ビットスライス代入 word[11:4] = v も基底変数の変更として扱う
                base = slc->object.get();
            } else {
                break;
            }
        }
        if (base) {
            if (auto* base_ident = base->as<ast::IdentExpr>()) {
                // 要素・フィールドへの書き込みも基底変数の初期化・変更として扱う（名前空間内の非修飾参照は先に修飾名へ解決してからマークする）
                lookup_var_ident(*base_ident);
                // M3: const集約のフィールド・要素への代入は現行仕様では浅いconstとして素通りする。
                // 既存コードが依存しているため破壊的変更を避け、check/lint時の警告として段階導入する（将来エラー化）
                if (base != binary.left.get() && enable_lint_warnings_) {
                    auto base_sym = scopes_.current().lookup(base_ident->name);
                    if (base_sym && base_sym->is_const) {
                        // MemberExpr/IndexExprのspanは未設定のことがあるため基底式のspanを使う
                        warning(base->span, i18n::msgf(i18n::MsgId::TypeAssignToConstAggregate,
                                                       base_ident->name));
                    }
                }
                mark_variable_initialized(base_ident->name);
                mark_variable_modified(base_ident->name);
            }
        }
    }

    // ==/!=の直接のオペランドに書いたペイロード付きバリアントの裸名は、enum値とのタグ比較として受理する（s == Opt::Some）
    // 推論中のオペランドが識別子そのものである間だけ裸名の診断を外し、相手側が同じenumの値でなければ下で拒否する
    const bool is_equality = binary.op == ast::BinaryOp::Eq || binary.op == ast::BinaryOp::Ne;
    auto infer_operand = [&](ast::Expr& operand) {
        const ast::IdentExpr* saved = tag_comparison_operand_;
        tag_comparison_operand_ = is_equality ? operand.as<ast::IdentExpr>() : nullptr;
        auto type = infer_type(operand);
        tag_comparison_operand_ = saved;
        return type;
    };
    auto ltype = infer_operand(*binary.left);
    // 単純代入は左辺型を期待型として右辺へ渡す（無名リテラル代入の型決定を一元化）
    auto rtype = (binary.op == ast::BinaryOp::Assign) ? infer_type_expecting(*binary.right, ltype)
                                                      : infer_operand(*binary.right);
    if (is_equality) {
        // 裸名のバリアントと比べる相手が、そのバリアントのenum（ジェネリックenumの特殊化を含む）の値かどうか
        auto compares_own_enum = [&](const ast::Expr& variant, const ast::TypePtr& other) {
            const auto* ident = variant.as<ast::IdentExpr>();
            if (!ident || enum_values_.count(ident->name) == 0) {
                return true;
            }
            const auto sym = scopes_.current().lookup(ident->name);
            if (!sym || !sym->is_function) {
                return true;
            }
            const auto sep = ident->name.rfind("::");
            const std::string enum_name =
                sep == std::string::npos ? ident->name : ident->name.substr(0, sep);
            const auto resolved = other ? resolve_typedef(other) : nullptr;
            if (resolved &&
                (resolved->name == enum_name || get_enum_base_name(resolved->name) == enum_name)) {
                return true;
            }
            error(variant.span.start != 0 ? variant.span : current_span_,
                  i18n::msgf(i18n::MsgId::TcEnumVariantRequiresPayload, ident->name));
            return false;
        };
        if (!compares_own_enum(*binary.left, rtype) || !compares_own_enum(*binary.right, ltype)) {
            // 比較の結果型はboolに決まっているため、ifの条件などへ診断を連鎖させない
            return std::make_shared<ast::Type>(ast::TypeKind::Bool);
        }
    }

    // キャプチャ付きクロージャは宣言時のLocalDeclメタデータで静的束縛されるため、再代入してもMIRが最初のクロージャを呼び続けるサイレント誤動作になる。
    // クロージャを保持する変数への再代入と、宣言後の変数へのキャプチャ付きクロージャ代入をどちらも型検査段で拒否し、束縛は宣言初期化のみ許可する
    if (binary.op == ast::BinaryOp::Assign) {
        if (const auto* lhs_ident = binary.left->as<ast::IdentExpr>()) {
            if (closure_vars_.count(lhs_ident->name) > 0) {
                error(current_span_,
                      i18n::msgf(i18n::MsgId::TcCannotReassignClosureVar, lhs_ident->name));
            } else if (is_capturing_closure_expr(*binary.right)) {
                error(current_span_,
                      i18n::msgf(i18n::MsgId::TcCannotAssignCapturingClosure, lhs_ident->name));
            }
        } else if (is_capturing_closure_expr(*binary.right)) {
            // 構造体フィールド・配列要素・ポインタの指す先への代入も、構造体リテラルへの格納やpushと同じく値として格納されキャプチャ環境を失うため拒否する
            const Span rhs_span =
                binary.right->span.is_empty() ? current_span_ : binary.right->span;
            if (const auto* lhs_member = binary.left->as<ast::MemberExpr>()) {
                // implメソッド内の self.f のようにフィールドの持ち主が構造体へのポインタの場合は、指す先の構造体型名で報告する
                auto owner =
                    lhs_member->object ? resolve_typedef(lhs_member->object->type) : nullptr;
                if (owner && owner->kind == ast::TypeKind::Pointer && owner->element_type) {
                    owner = resolve_typedef(owner->element_type);
                }
                error(rhs_span, i18n::msgf(i18n::MsgId::TcCannotStoreCapturingClosureStruct,
                                           lhs_member->member,
                                           owner ? ast::type_to_string(*owner)
                                                 : i18n::msg(i18n::MsgId::TypeLabelUnknown)));
            } else {
                error(rhs_span, i18n::msg(i18n::MsgId::TcCannotStoreCapturingClosureElement));
            }
        }
    }

    if (!ltype || !rtype)
        return ast::make_error();

    // typedef型を基底型に解決（算術演算のis_numeric()チェック用）
    ltype = resolve_typedef(ltype);
    rtype = resolve_typedef(rtype);

    // 代入系演算の縮小/符号変化診断用に、Y4の昇格Cast挿入前の右辺型と式を退避する（Z5）
    const auto rtype_before_promotion = rtype;
    const ast::Expr* rhs_expr_before_promotion = binary.right.get();

    // floatオペランド×浮動小数リテラルは、doubleへの共通昇格でなくリテラル側をfloat文脈へ適合させる（Z5）。
    // 「return v / 2.0;」（vはfloat）が双方doubleへ昇格されると戻り値でdouble→floatの縮小警告になる誤検出を防ぎ、
    // 演算自体もユーザーの意図どおりfloat幅で行う
    {
        auto is_float32 = [](const ast::TypePtr& t) {
            return t->kind == ast::TypeKind::Float || t->kind == ast::TypeKind::UFloat;
        };
        auto is_plain_float_literal = [](const ast::ExprPtr& e) {
            const ast::Expr* p = e.get();
            if (const auto* unary = p->as<ast::UnaryExpr>()) {
                if (unary->op == ast::UnaryOp::Neg && unary->operand) {
                    p = unary->operand.get();
                }
            }
            const auto* lit = p->as<ast::LiteralExpr>();
            return lit && lit->is_float();
        };
        if (is_float32(ltype) && rtype->kind == ast::TypeKind::Double &&
            is_plain_float_literal(binary.right)) {
            wrap_operand_cast(binary.right, ltype);
            rtype = ltype;
        } else if (is_float32(rtype) && ltype->kind == ast::TypeKind::Double &&
                   is_plain_float_literal(binary.left)) {
            wrap_operand_cast(binary.left, rtype);
            ltype = rtype;
        }
    }

    // 混合数値オペランドの暗黙昇格（Y4）。
    // 従来は型検査が混合を受理したままオペランド昇格を挿入せず、fadd i32, double等の不正IRや無出力SIGBUSになっていた。
    // 浮動小数が絡む混合のみ共通型へ揃える（整数同士の幅混在は既存のコード生成幅合わせが機能しているため挙動を変えない）
    {
        const bool is_arith_or_cmp =
            binary.op == ast::BinaryOp::Add || binary.op == ast::BinaryOp::Sub ||
            binary.op == ast::BinaryOp::Mul || binary.op == ast::BinaryOp::Div ||
            binary.op == ast::BinaryOp::Mod || binary.op == ast::BinaryOp::Eq ||
            binary.op == ast::BinaryOp::Ne || binary.op == ast::BinaryOp::Lt ||
            binary.op == ast::BinaryOp::Gt || binary.op == ast::BinaryOp::Le ||
            binary.op == ast::BinaryOp::Ge;
        const bool is_arith_compound =
            binary.op == ast::BinaryOp::AddAssign || binary.op == ast::BinaryOp::SubAssign ||
            binary.op == ast::BinaryOp::MulAssign || binary.op == ast::BinaryOp::DivAssign ||
            binary.op == ast::BinaryOp::ModAssign;
        const bool mixed_with_float = ltype->is_numeric() && rtype->is_numeric() &&
                                      ltype->kind != rtype->kind &&
                                      (ltype->is_floating() || rtype->is_floating());
        if (mixed_with_float && is_arith_or_cmp) {
            auto target = common_type(ltype, rtype);
            if (target) {
                if (ltype->kind != target->kind) {
                    wrap_operand_cast(binary.left, target);
                    ltype = target;
                }
                if (rtype->kind != target->kind) {
                    wrap_operand_cast(binary.right, target);
                    rtype = target;
                }
            }
        } else if (mixed_with_float && is_arith_compound) {
            // 複合代入は宛先型（左辺）へ右辺を揃える。double += int はsitofp、int += double はfptosi（切り詰め）
            wrap_operand_cast(binary.right, ltype);
            rtype = ltype;
        }
    }

    // 代入・複合代入の縮小/符号変化の暗黙変換を診断（Z5。適合リテラルは対象外、--strictではエラー昇格）
    if (is_assignment) {
        check_numeric_conversion_policy(
            ltype, rtype_before_promotion, rhs_expr_before_promotion,
            binary.right->span.start != 0 ? binary.right->span : current_span_);
    }
    // dtor持ち構造体の暗黙コピーを診断（単純代入のみ。moveなしの場所式コピーは二重解放になる）
    if (binary.op == ast::BinaryOp::Assign) {
        check_dtor_copy_policy(rtype_before_promotion, rhs_expr_before_promotion,
                               binary.right->span.start != 0 ? binary.right->span : current_span_);
    }

    // bool×数値の混在比較を拒否する共通判定（仕様10.3でint↔boolはas必須）。
    // LLVM系はboolをi1→ゼロ拡張して数値比較する一方、jsは素の===でtrue==1がfalseになり、バックエンド間で結果が分裂していた。
    // a<b<cのような連鎖比較も(a<b)のbool×数値としてここで拒否される
    auto is_bool_numeric_mix = [](const ast::TypePtr& a, const ast::TypePtr& b) {
        return a && b &&
               ((a->kind == ast::TypeKind::Bool && b->is_numeric()) ||
                (b->kind == ast::TypeKind::Bool && a->is_numeric()));
    };
    // SVのbitベクタ型（bit[N] = Bit要素の配列）か。
    // bit[N]は非SVターゲットでは未定義型として拒否されるため、この受理はSVプラットフォーム専用に閉じる
    auto is_bit_vector = [](const ast::TypePtr& t) {
        return t && t->kind == ast::TypeKind::Array && t->element_type &&
               t->element_type->kind == ast::TypeKind::Bit;
    };
    // bitベクタ演算の受理判定: bit[N]同士またはbit[N]と整数の混在
    auto is_bit_vector_op = [&](const ast::TypePtr& a, const ast::TypePtr& b) {
        return (is_bit_vector(a) && (is_bit_vector(b) || b->is_integer())) ||
               (a->is_integer() && is_bit_vector(b));
    };
    // bitベクタ演算の結果型: bit[N] op bit[M]は広い側、bit[N] op 整数はbit[N]。
    // MIR loweringが一時変数の型（SVの評価幅）を同じ規則で決めるため、定義はast::bit_vector_binary_resultに一元化している
    auto bit_vector_result = [](const ast::TypePtr& a, const ast::TypePtr& b) {
        return ast::bit_vector_binary_result(a, b);
    };

    switch (binary.op) {
        case ast::BinaryOp::Eq:
        case ast::BinaryOp::Ne:
            if (is_bool_numeric_mix(ltype, rtype)) {
                error(current_span_,
                      i18n::msgf(i18n::MsgId::TcComparisonBoolNumericRequiresCast,
                                 ast::type_to_string(*ltype), ast::type_to_string(*rtype)));
                return ast::make_error();
            }
            // インターフェース値の==/!=は意味論が未定義のため拒否する。
            // 受理するとLLVM系はfat pointerの生バイトをcm_strcmpでC文字列比較し、jsは{data, vtable}をペイロードの構造比較にして、同値ペイロードの別インスタンス比較の結果がバックエンド間で逆転していた。
            // 配列・スライスの要素、ペイロード付きenumのペイロード、ユニオンの変種、Eq未実装構造体のフィールドとして含まれる場合も、組み込みの構造比較がインターフェース値へ到達するため同様に拒否する。
            // 結果型はboolのまま返し、derive合成本体の&&連鎖などで二次的な型エラーを連鎖させない（診断は報告済み）
            if (reject_interface_comparison(binary, ltype, rtype)) {
                return std::make_shared<ast::Type>(ast::TypeKind::Bool);
            }
            // struct同士の==/!=はEq実装（with Eq等）が必須。未実装のまま受理するとコード生成が構造体の生バイトをcm_strcmp（NUL終端のC文字列比較）へ落とし、P{256,1}==P{512,2}がtrueのような無意味な結果を黙って返していた。
            // enum（タグ付きユニオン）はタグ+ペイロードの等値比較が言語組込みのため対象外。インターフェース値は直前の検査で拒否済み。
            // 型パラメータ（総称derive合成のフィールド比較本体でStruct kindのまま届く）は境界未解決のため対象外とし、従来挙動を維持する。
            // derive合成impl本体（#[__derived]）のネスト構造体フィールド==も対象外（コード生成が全バイト内容比較で処理する）
            if (ltype->kind == ast::TypeKind::Struct && rtype->kind == ast::TypeKind::Struct &&
                !in_derived_impl_body_ && enum_names_.count(strip_spec_suffix(ltype->name)) == 0 &&
                interface_names_.count(ltype->name) == 0 &&
                !generic_context_.has_type_param(ltype->name) &&
                !type_implements_operator(ltype, "==", "Eq")) {
                // with Eq付きジェネリック構造体の実体化名（Pair<int>等）は基底名でのimpl登録も受理する
                auto base_it = impl_interfaces_.find(strip_spec_suffix(ltype->name));
                if (base_it == impl_interfaces_.end() || base_it->second.count("Eq") == 0) {
                    error(current_span_,
                          i18n::msgf(i18n::MsgId::TcStructComparisonRequiresEq, ltype->name));
                    return ast::make_error();
                }
            }
            return std::make_shared<ast::Type>(ast::TypeKind::Bool);

        case ast::BinaryOp::Lt:
        case ast::BinaryOp::Gt:
        case ast::BinaryOp::Le:
        case ast::BinaryOp::Ge:
            if (is_bool_numeric_mix(ltype, rtype)) {
                error(current_span_,
                      i18n::msgf(i18n::MsgId::TcComparisonBoolNumericRequiresCast,
                                 ast::type_to_string(*ltype), ast::type_to_string(*rtype)));
                return ast::make_error();
            }
            // インターフェース値の順序比較も意味論が無く、LLVM系はfat pointerの生バイト順、jsはオブジェクトの素の比較になって結果が分裂するため拒否する（結果型はboolのまま返す）
            if (reject_interface_comparison(binary, ltype, rtype)) {
                return std::make_shared<ast::Type>(ast::TypeKind::Bool);
            }
            return std::make_shared<ast::Type>(ast::TypeKind::Bool);

        case ast::BinaryOp::And:
        case ast::BinaryOp::Or:
            if (ltype->kind != ast::TypeKind::Bool || rtype->kind != ast::TypeKind::Bool) {
                error(current_span_, i18n::msg(i18n::MsgId::TcLogicalOperatorsRequireBoolOperands));
            }
            return std::make_shared<ast::Type>(ast::TypeKind::Bool);

        case ast::BinaryOp::Assign:
        case ast::BinaryOp::AddAssign:
        case ast::BinaryOp::SubAssign:
        case ast::BinaryOp::MulAssign:
        case ast::BinaryOp::DivAssign:
        case ast::BinaryOp::ModAssign:
        case ast::BinaryOp::BitAndAssign:
        case ast::BinaryOp::BitOrAssign:
        case ast::BinaryOp::BitXorAssign:
        case ast::BinaryOp::ShlAssign:
        case ast::BinaryOp::ShrAssign: {
            if (auto* ident = binary.left->as<ast::IdentExpr>()) {
                auto sym = scopes_.current().lookup(ident->name);
                if (sym && sym->is_const) {
                    error(binary.left->span,
                          i18n::msgf(i18n::MsgId::TcCannotAssignConstVariable, ident->name));
                    return ast::make_error();
                }
                // SVの#[input]ポートへの代入は不正SV（input wireへの手続き代入）を生成する前に診断する（R16。
                // #[test]テストベンチはDUTの外部として入力を駆動するため対象外）
                if (sv_platform_ && !in_test_function_ && sv_input_ports_.count(ident->name) > 0) {
                    error(binary.left->span,
                          i18n::msgf(i18n::MsgId::TcSvCannotAssignInputPort, ident->name));
                    return ast::make_error();
                }
                // 借用チェック: 借用中の変数への代入を禁止（DRY原則）
                if (scopes_.current().is_borrowed(ident->name)) {
                    error(binary.left->span,
                          i18n::msgf(i18n::MsgId::TcCannotAssignWhileItBorrowed, ident->name));
                    return ast::make_error();
                }
                // 変数が変更されたことをマーク（const推奨警告用）
                mark_variable_modified(ident->name);
                // 代入は初期化とみなす（宣言のみ→代入のパターンを未初期化と誤検出しない）
                mark_variable_initialized(ident->name);

                // M3段階3: 非constポインタへのconst基点&式の代入を警告（const int*は対象外）
                if (binary.op == ast::BinaryOp::Assign) {
                    warn_addr_of_const_into_mutable_ptr(ltype, binary.right.get());
                }

                // ライフタイムチェック: ポインタ代入時のスコープ比較
                // p = &x の場合、pのスコープレベル < xのスコープレベルなら危険
                // &x.f・&arr[i] も値型フィールド・固定長配列要素の根の変数xで判定する（ポインタ経由・スライス要素は対象外）
                if (binary.op == ast::BinaryOp::Assign && ltype &&
                    ltype->kind == ast::TypeKind::Pointer) {
                    if (auto* unary = binary.right->as<ast::UnaryExpr>()) {
                        if (unary->op == ast::UnaryOp::AddrOf && unary->operand) {
                            if (const auto* rhs_ident = storage_root_variable(*unary->operand)) {
                                int lhs_level = scopes_.current().get_scope_level(ident->name);
                                int rhs_level = scopes_.current().get_scope_level(rhs_ident->name);
                                // 左辺が外側スコープ（寿命長い）で右辺が内側スコープ（寿命短い）→危険
                                if (lhs_level < rhs_level) {
                                    error(binary.left->span,
                                          i18n::msgf(i18n::MsgId::TcCannotStoreReferenceMayDropped,
                                                     rhs_ident->name, ident->name, rhs_ident->name,
                                                     ident->name));
                                    return ast::make_error();
                                }
                            }
                        }
                    }
                }
            }
            // デリファレンス経由の代入チェック（借用システム Phase 2）
            // *p = value の場合、pがconstポインタなら代入禁止
            else if (auto* unary = binary.left->as<ast::UnaryExpr>()) {
                if (unary->op == ast::UnaryOp::Deref) {
                    // デリファレンスされるポインタの型を取得
                    auto ptr_type = infer_type(*unary->operand);
                    if (ptr_type && ptr_type->kind == ast::TypeKind::Pointer) {
                        // ポインタ自体がconstの場合（const int* p）
                        if (ptr_type->qualifiers.is_const) {
                            error(binary.left->span,
                                  i18n::msg(i18n::MsgId::TcCannotAssignThroughConstPointer));
                            return ast::make_error();
                        }
                        // 要素型がconstの場合も禁止（const修飾された要素への代入）
                        if (ptr_type->element_type && ptr_type->element_type->qualifiers.is_const) {
                            error(binary.left->span,
                                  i18n::msg(i18n::MsgId::TcCannotAssignThroughPointerConst));
                            return ast::make_error();
                        }
                    }
                }
            }
            // 複合代入演算子の場合、構造体のオペレーターオーバーロードをチェック
            if (binary.op != ast::BinaryOp::Assign && ltype->kind == ast::TypeKind::Struct) {
                std::string type_name = ltype->name;
                std::string iface_name;
                switch (binary.op) {
                    case ast::BinaryOp::AddAssign:
                        iface_name = "Add";
                        break;
                    case ast::BinaryOp::SubAssign:
                        iface_name = "Sub";
                        break;
                    case ast::BinaryOp::MulAssign:
                        iface_name = "Mul";
                        break;
                    case ast::BinaryOp::DivAssign:
                        iface_name = "Div";
                        break;
                    case ast::BinaryOp::ModAssign:
                        iface_name = "Mod";
                        break;
                    case ast::BinaryOp::BitAndAssign:
                        iface_name = "BitAnd";
                        break;
                    case ast::BinaryOp::BitOrAssign:
                        iface_name = "BitOr";
                        break;
                    case ast::BinaryOp::BitXorAssign:
                        iface_name = "BitXor";
                        break;
                    case ast::BinaryOp::ShlAssign:
                        iface_name = "Shl";
                        break;
                    case ast::BinaryOp::ShrAssign:
                        iface_name = "Shr";
                        break;
                    default:
                        break;
                }
                if (!iface_name.empty()) {
                    // 演算子オーバーロードの受理判定は統一機構（type_implements_operator）で行う
                    if (type_implements_operator(ltype, op_symbol_for(iface_name), iface_name)) {
                        return ltype;  // オペレーターオーバーロード対応
                    }
                    error(binary.left->span, i18n::msgf(i18n::MsgId::TcTypeDoesNotImplementOperator,
                                                        type_name, iface_name));
                    return ast::make_error();
                }
            }
            if (!types_compatible(ltype, rtype)) {
                // enum variant識別子の再代入（m = Msg::Quit等）は、let/returnの型推論と同様に左辺のenum型へ強制する
                bool is_enum_variant_coercion = false;
                if (binary.op == ast::BinaryOp::Assign && ltype) {
                    if (auto* rhs_ident = binary.right->as<ast::IdentExpr>()) {
                        // variantは常に最終セグメントのため、ネストenumも最後の::で分割する
                        auto sep = rhs_ident->name.rfind("::");
                        if (sep != std::string::npos) {
                            std::string enum_name = rhs_ident->name.substr(0, sep);
                            if ((ltype->name == enum_name ||
                                 get_enum_base_name(ltype->name) == enum_name) &&
                                enum_values_.count(rhs_ident->name) > 0) {
                                is_enum_variant_coercion = true;
                                binary.right->type = ltype;
                            }
                        }
                    }
                }
                if (!is_enum_variant_coercion) {
                    error(binary.left->span, i18n::msg(i18n::MsgId::TcAssignmentTypeMismatch));
                }
            }
            return ltype;
        }

        case ast::BinaryOp::Add:
            if (ltype->kind == ast::TypeKind::String || rtype->kind == ast::TypeKind::String) {
                return ast::make_string();
            }
            if (ltype->is_numeric() && rtype->is_numeric()) {
                return common_type(ltype, rtype);
            }
            // ポインタ演算: pointer + int または int + pointer
            if (ltype->kind == ast::TypeKind::Pointer && rtype->is_integer()) {
                return ltype;  // pointer + int = pointer
            }
            if (ltype->is_integer() && rtype->kind == ast::TypeKind::Pointer) {
                return rtype;  // int + pointer = pointer
            }
            // 演算子オーバーロード: impl for Add（受理判定は統一機構）
            if (ltype->kind == ast::TypeKind::Struct &&
                type_implements_operator(ltype, "+", "Add")) {
                return ltype;
            }
            // SVのbitベクタ算術（counter + 1等）を受理する
            if (is_bit_vector_op(ltype, rtype)) {
                return bit_vector_result(ltype, rtype);
            }
            error(current_span_, i18n::msg(i18n::MsgId::TcAddOperatorRequiresNumericOperands));
            return ast::make_error();

        case ast::BinaryOp::Sub:
            if (ltype->is_numeric() && rtype->is_numeric()) {
                return common_type(ltype, rtype);
            }
            // ポインタ演算: pointer - int
            if (ltype->kind == ast::TypeKind::Pointer && rtype->is_integer()) {
                return ltype;  // pointer - int = pointer
            }
            // ポインタ差分: pointer - pointer = int (要素数の差)
            if (ltype->kind == ast::TypeKind::Pointer && rtype->kind == ast::TypeKind::Pointer) {
                return ast::make_long();  // ポインタ差分はlong
            }
            // 演算子オーバーロード: impl for Sub（受理判定は統一機構）
            if (ltype->kind == ast::TypeKind::Struct &&
                type_implements_operator(ltype, "-", "Sub")) {
                return ltype;
            }
            // SVのbitベクタ算術（counter - 1等）を受理する
            if (is_bit_vector_op(ltype, rtype)) {
                return bit_vector_result(ltype, rtype);
            }
            error(current_span_, i18n::msg(i18n::MsgId::TcSubOperatorRequiresNumericOperands));
            return ast::make_error();

        default:
            if (!ltype->is_numeric() || !rtype->is_numeric()) {
                // 演算子オーバーロード: impl for Mul/Div/Mod
                if (ltype->kind == ast::TypeKind::Struct) {
                    std::string type_name = ltype->name;
                    std::string iface_name;
                    if (binary.op == ast::BinaryOp::Mul)
                        iface_name = "Mul";
                    else if (binary.op == ast::BinaryOp::Div)
                        iface_name = "Div";
                    else if (binary.op == ast::BinaryOp::Mod)
                        iface_name = "Mod";
                    else if (binary.op == ast::BinaryOp::BitAnd)
                        iface_name = "BitAnd";
                    else if (binary.op == ast::BinaryOp::BitOr)
                        iface_name = "BitOr";
                    else if (binary.op == ast::BinaryOp::BitXor)
                        iface_name = "BitXor";
                    else if (binary.op == ast::BinaryOp::Shl)
                        iface_name = "Shl";
                    else if (binary.op == ast::BinaryOp::Shr)
                        iface_name = "Shr";
                    if (!iface_name.empty() &&
                        type_implements_operator(ltype, op_symbol_for(iface_name), iface_name)) {
                        return ltype;
                    }
                }
                // SVのbitベクタのビット演算・シフト・乗除剰余を受理する
                if (is_bit_vector_op(ltype, rtype)) {
                    return bit_vector_result(ltype, rtype);
                }
                error(current_span_,
                      i18n::msg(i18n::MsgId::TcArithmeticOperatorsRequireNumericOperands));
                return ast::make_error();
            }
            return common_type(ltype, rtype);
    }
}

ast::TypePtr TypeChecker::infer_unary(ast::UnaryExpr& unary) {
    auto otype = infer_type(*unary.operand);
    if (!otype)
        return ast::make_error();

    // typedef型を基底型に解決（単項演算のis_numeric()チェック用）
    otype = resolve_typedef(otype);

    // 型パラメータは二項演算（<T: Add>等）と同じく、演算子を提供する組み込み境界（<T: Neg>・<T: BitNot>）の宣言で受理する。
    // 実引数の型が境界を満たすかは呼び出し側の境界充足検査が担い、単相化後の本体は具体型の単項演算になる
    auto bound_provides = [&](const char* bound) {
        return is_builtin_unary_bound(bound) && type_param_has_bound(otype, bound);
    };
    // 被演算子の型エラー診断。型パラメータには演算子を提供する境界の宣言を促し（宣言済みの境界があれば、それに足した形を示す）、それ以外の型には演算子固有の診断を出す
    auto report_operand_error = [&](const char* op, const char* bound, i18n::MsgId fallback) {
        const std::string tname = ast::type_to_string(*otype);
        const auto* tp = generic_context_.get_type_param(tname);
        if (!tp || !is_builtin_unary_bound(bound)) {
            error(current_span_, i18n::msg(fallback));
            return;
        }
        std::string suggested;
        for (const auto& b : tp->bounds) {
            suggested += b + " + ";
        }
        suggested += bound;
        error(current_span_,
              i18n::msgf(i18n::MsgId::TcTypeParamOperatorRequiresBound, tname, op, suggested));
    };

    switch (unary.op) {
        case ast::UnaryOp::Try: {
            // ?演算子: Result<T,E>/Option<T> のエラー伝播。
            // OkならT、Err/Noneなら現在の関数からそのまま早期returnする
            std::string base = otype->name;
            auto lt = base.find('<');
            if (lt != std::string::npos) {
                base = base.substr(0, lt);
            }
            bool is_result_like =
                (otype->kind == ast::TypeKind::Struct && (base == "Result" || base == "Option"));
            if (!is_result_like) {
                error(current_span_,
                      i18n::msgf(i18n::MsgId::TypeCanOnlyBeUsedOn, ast::type_to_string(*otype)));
                return ast::make_error();
            }
            // 現在の関数の戻り値型も同じ種別（Result?はResult返却関数、Option?はOption返却関数）
            std::string ret_base;
            if (current_return_type_) {
                ret_base = current_return_type_->name;
                auto rlt = ret_base.find('<');
                if (rlt != std::string::npos) {
                    ret_base = ret_base.substr(0, rlt);
                }
            }
            if (ret_base != base) {
                error(current_span_,
                      i18n::msgf(i18n::MsgId::TypeCanOnlyBeUsedInside, base,
                                 (current_return_type_ ? ast::type_to_string(*current_return_type_)
                                                       : i18n::msg(i18n::MsgId::TypeLabelNone))));
            }
            // Ok/Someのペイロード型を返す
            if (!otype->type_args.empty() && otype->type_args[0]) {
                return otype->type_args[0];
            }
            return ast::make_int();
        }
        case ast::UnaryOp::Neg:
            if (!otype->is_numeric() && !bound_provides("Neg")) {
                report_operand_error("-", "Neg", i18n::MsgId::TcNegationRequiresNumericOperand);
            }
            return otype;
        case ast::UnaryOp::Not:
            if (otype->kind != ast::TypeKind::Bool) {
                error(current_span_, i18n::msg(i18n::MsgId::TcLogicalNotRequiresBoolOperand));
            }
            return std::make_shared<ast::Type>(ast::TypeKind::Bool);
        case ast::UnaryOp::BitNot:
            // SVのbitベクタ（bit[N]）のビット反転も受理する。型パラメータは境界（<T: BitNot>）の宣言で受理する
            if (!otype->is_integer() &&
                !(otype->kind == ast::TypeKind::Array && otype->element_type &&
                  otype->element_type->kind == ast::TypeKind::Bit) &&
                !bound_provides("BitNot")) {
                report_operand_error("~", "BitNot",
                                     i18n::MsgId::TcBitwiseNotRequiresIntegerOperand);
            }
            return otype;
        case ast::UnaryOp::Deref:
            if (otype->kind != ast::TypeKind::Pointer) {
                error(current_span_, i18n::msg(i18n::MsgId::TcCannotDereferenceNonPointer));
                return ast::make_error();
            }
            return otype->element_type;
        case ast::UnaryOp::AddrOf:
            if (otype->kind == ast::TypeKind::Function) {
                return otype;
            }
            // 借用追跡: オペランドが識別子の場合、借用を登録
            if (auto* ident = unary.operand->as<ast::IdentExpr>()) {
                scopes_.current().add_borrow(ident->name);
                debug::tc::log(debug::tc::Id::CheckExpr, "Added borrow for '" + ident->name + "'",
                               debug::Level::Debug);
            }
            // &x / &arr[i] / &s.field はポインタ経由の書き込みがあり得るため、基底変数を保守的に変更あり・初期化済みとして扱う（const推奨・未初期化警告の誤検出防止）
            {
                ast::Expr* addr_base = unary.operand.get();
                while (addr_base) {
                    if (auto* idx = addr_base->as<ast::IndexExpr>()) {
                        addr_base = idx->object.get();
                    } else if (auto* mem = addr_base->as<ast::MemberExpr>()) {
                        addr_base = mem->object.get();
                    } else {
                        break;
                    }
                }
                if (addr_base) {
                    if (auto* base_ident = addr_base->as<ast::IdentExpr>()) {
                        mark_variable_modified(base_ident->name);
                        mark_variable_initialized(base_ident->name);
                    }
                }
            }
            return ast::make_pointer(otype);
        case ast::UnaryOp::PreInc:
        case ast::UnaryOp::PreDec:
        case ast::UnaryOp::PostInc:
        case ast::UnaryOp::PostDec: {
            // const check: 代入と同様に、const変数の変更を禁止（DRY原則）
            if (auto* ident = unary.operand->as<ast::IdentExpr>()) {
                auto sym = scopes_.current().lookup(ident->name);
                if (sym && sym->is_const) {
                    error(unary.operand->span,
                          i18n::msgf(i18n::MsgId::TcCannotModifyConstVariable, ident->name));
                    return ast::make_error();
                }
                // 借用チェック: 借用中の変数への変更を禁止（DRY原則）
                if (scopes_.current().is_borrowed(ident->name)) {
                    error(unary.operand->span,
                          i18n::msgf(i18n::MsgId::TcCannotModifyWhileItBorrowed, ident->name));
                    return ast::make_error();
                }
                // 変数が変更されたことをマーク（const推奨警告用）
                mark_variable_modified(ident->name);
            }
            if (!otype->is_numeric()) {
                error(current_span_,
                      i18n::msg(i18n::MsgId::TcIncrementDecrementRequiresNumericOperand));
            }
            return otype;
        }
    }
    return ast::make_error();
}

ast::TypePtr TypeChecker::infer_ternary(ast::TernaryExpr& ternary) {
    auto cond_type = infer_type(*ternary.condition);
    if (!cond_type ||
        (cond_type->kind != ast::TypeKind::Bool && cond_type->kind != ast::TypeKind::Int)) {
        error(current_span_, i18n::msg(i18n::MsgId::TcTernaryConditionMustBoolInt));
    }

    auto then_type = infer_type(*ternary.then_expr);
    auto else_type = infer_type(*ternary.else_expr);

    if (!types_compatible(then_type, else_type)) {
        error(current_span_, i18n::msg(i18n::MsgId::TcTernaryBranchesHaveIncompatibleTypes));
    }

    // キャプチャ付きクロージャの束縛は宣言時に静的に固定されるため、条件で選ぶ値にはできない（選んだ結果は環境を持たない関数ポインタ値になり、キャプチャ引数が供給されない）
    for (const auto* arm : {ternary.then_expr.get(), ternary.else_expr.get()}) {
        if (arm && is_capturing_closure_expr(*arm)) {
            error(arm->span.is_empty() ? current_span_ : arm->span,
                  i18n::msg(i18n::MsgId::TcCannotUseCapturingClosureInExpr));
            break;
        }
    }

    // 数値同士の腕は昇格型（幅の広い方、同幅は符号なし優先）を返す。
    // then側固定だと `false ? 0 : uint値` がint扱いになり、4000000000が-294967296と表示される
    if (then_type && else_type && then_type->is_integer() && else_type->is_integer() &&
        then_type->kind != else_type->kind) {
        auto int_width = [](ast::TypeKind k) -> int {
            switch (k) {
                case ast::TypeKind::Tiny:
                case ast::TypeKind::UTiny:
                    return 8;
                case ast::TypeKind::Short:
                case ast::TypeKind::UShort:
                    return 16;
                case ast::TypeKind::Int:
                case ast::TypeKind::UInt:
                    return 32;
                default:
                    return 64;
            }
        };
        auto is_uns = [](ast::TypeKind k) {
            return k == ast::TypeKind::UTiny || k == ast::TypeKind::UShort ||
                   k == ast::TypeKind::UInt || k == ast::TypeKind::ULong ||
                   k == ast::TypeKind::USize;
        };
        const int tw = int_width(then_type->kind);
        const int ew = int_width(else_type->kind);
        if (tw != ew) {
            return tw > ew ? then_type : else_type;
        }
        return is_uns(then_type->kind) ? then_type : else_type;
    }
    // float/doubleの混在はdouble優先（thenがfloat固定だと精度が落ちる）
    if (then_type && else_type && then_type->is_floating() && else_type->is_floating() &&
        then_type->kind != else_type->kind) {
        const bool then_double =
            then_type->kind == ast::TypeKind::Double || then_type->kind == ast::TypeKind::UDouble;
        return then_double ? then_type : else_type;
    }

    return then_type;
}

ast::TypePtr TypeChecker::infer_index(ast::IndexExpr& idx) {
    auto obj_type = infer_type(*idx.object);
    auto index_type = infer_type(*idx.index);
    if (!index_type || !index_type->is_integer()) {
        error(current_span_, i18n::msg(i18n::MsgId::TcArrayIndexMustIntegerType));
    }

    if (!obj_type) {
        return ast::make_error();
    }

    // typedefを解決
    obj_type = resolve_typedef(obj_type);

    if (obj_type->kind == ast::TypeKind::Array) {
        // 固定長配列への定数添字は範囲をコンパイル時に検査する（従来は--strictでも素通りし実行時にゴミ読み・スタック破壊になっていた）。
        // bit[N]はSVのビット選択で別の幅規則を持つため対象外、サイズ未確定（スライス）は実行時の領分なので対象外。
        // 多次元配列（int[2][3]等）は型の入れ子順とアクセスの添字順が逆のため、1次元配列かつ添字チェーンの先頭のみを対象にする（多次元の検査は--sanitize=boundsの領分）
        if (obj_type->array_size.has_value() && obj_type->element_type &&
            obj_type->element_type->kind != ast::TypeKind::Bit &&
            obj_type->element_type->kind != ast::TypeKind::Array && idx.object &&
            !idx.object->as<ast::IndexExpr>()) {
            auto const_index = [](const ast::Expr& e) -> std::optional<int64_t> {
                if (const auto* lit = e.as<ast::LiteralExpr>()) {
                    if (const auto* iv = std::get_if<int64_t>(&lit->value)) {
                        return *iv;
                    }
                }
                if (const auto* un = e.as<ast::UnaryExpr>()) {
                    if (un->op == ast::UnaryOp::Neg && un->operand) {
                        if (const auto* lit = un->operand->as<ast::LiteralExpr>()) {
                            if (const auto* iv = std::get_if<int64_t>(&lit->value)) {
                                return -*iv;
                            }
                        }
                    }
                }
                return std::nullopt;
            };
            if (auto v = const_index(*idx.index)) {
                const auto size = static_cast<int64_t>(*obj_type->array_size);
                if (*v < 0 || *v >= size) {
                    error(current_span_, i18n::msgf(i18n::MsgId::TcArrayIndexOutOfBounds,
                                                    std::to_string(*v), std::to_string(size)));
                    return ast::make_error();
                }
            }
        }
        // 要素型もtypedefを解決
        return resolve_typedef(obj_type->element_type);
    }

    if (obj_type->kind == ast::TypeKind::Pointer) {
        // 要素型もtypedefを解決
        return resolve_typedef(obj_type->element_type);
    }

    if (obj_type->kind == ast::TypeKind::String) {
        return ast::make_char();
    }

    error(current_span_, i18n::msg(i18n::MsgId::TcIndexAccessNonArrayType));
    return ast::make_error();
}

ast::TypePtr TypeChecker::infer_slice(ast::SliceExpr& slice) {
    auto obj_type = infer_type(*slice.object);

    // ビットスライス（v0.16.0）: オブジェクトが bit[N] または整数型のとき、x[hi:lo]（定数範囲・SVと同じ降順・両端含む）と x[base +: width] をビット選択として解釈する。結果型は bit[w]
    {
        bool obj_is_bits =
            obj_type && ((obj_type->kind == ast::TypeKind::Array && obj_type->element_type &&
                          obj_type->element_type->kind == ast::TypeKind::Bit) ||
                         obj_type->is_integer() || obj_type->kind == ast::TypeKind::Bit);
        auto lit_value = [](const ast::ExprPtr& e) -> std::optional<int64_t> {
            if (!e) {
                return std::nullopt;
            }
            if (auto* lit = e->as<ast::LiteralExpr>()) {
                if (auto* iv = std::get_if<int64_t>(&lit->value)) {
                    return *iv;
                }
            }
            return std::nullopt;
        };
        if (obj_is_bits && slice.is_part_select) {
            // base は任意の整数式（bit/bit[N]も整数として許容。SV-N1）、width は正の整数リテラル
            auto base_type = infer_type(*slice.start);
            bool base_is_bits =
                base_type && (base_type->is_integer() || base_type->kind == ast::TypeKind::Bit ||
                              (base_type->kind == ast::TypeKind::Array && base_type->element_type &&
                               base_type->element_type->kind == ast::TypeKind::Bit));
            if (!base_is_bits) {
                error(current_span_, i18n::msg(i18n::MsgId::TypeTheBaseOfAPart));
            }
            auto w = lit_value(slice.end);
            if (!w || *w <= 0 || *w > 64) {
                error(current_span_, i18n::msg(i18n::MsgId::TypePartSelectWidthMustBe));
                return ast::make_error();
            }
            // スカラーbit（幅1）に幅2以上のパートセレクトは不可
            if (obj_type->kind == ast::TypeKind::Bit && *w != 1) {
                error(current_span_, i18n::msg(i18n::MsgId::TypePartSelectWidthOnA));
                return ast::make_error();
            }
            return ast::make_array(ast::make_bit(), static_cast<uint32_t>(*w));
        }
        if (obj_is_bits && slice.start && slice.end && !slice.step) {
            auto hi = lit_value(slice.start);
            auto lo = lit_value(slice.end);
            if (!hi || !lo) {
                error(current_span_, i18n::msg(i18n::MsgId::TypeBitSliceRangesMustBe));
                return ast::make_error();
            }
            if (*lo < 0 || *hi < *lo || *hi - *lo + 1 > 64) {
                error(current_span_, i18n::msg(i18n::MsgId::TypeInvalidBitSliceRangeHi));
                return ast::make_error();
            }
            if (obj_type->kind == ast::TypeKind::Array && obj_type->array_size &&
                *hi >= static_cast<int64_t>(*obj_type->array_size)) {
                error(current_span_, i18n::msg(i18n::MsgId::TypeTheUpperBitOfThe));
                return ast::make_error();
            }
            // スカラーbitは幅1として扱い、[0:0] 以外の範囲はエラー
            if (obj_type->kind == ast::TypeKind::Bit && (*hi != 0 || *lo != 0)) {
                error(current_span_, i18n::msg(i18n::MsgId::TypeBitSlicesOnAScalar));
                return ast::make_error();
            }
            return ast::make_array(ast::make_bit(), static_cast<uint32_t>(*hi - *lo + 1));
        }
    }

    if (slice.start) {
        auto start_type = infer_type(*slice.start);
        if (!start_type || !start_type->is_integer()) {
            error(current_span_, i18n::msg(i18n::MsgId::TcSliceStartIndexMustInteger));
        }
    }
    if (slice.end) {
        auto end_type = infer_type(*slice.end);
        if (!end_type || !end_type->is_integer()) {
            error(current_span_, i18n::msg(i18n::MsgId::TcSliceEndIndexMustInteger));
        }
    }
    if (slice.step) {
        auto step_type = infer_type(*slice.step);
        if (!step_type || !step_type->is_integer()) {
            error(current_span_, i18n::msg(i18n::MsgId::TcSliceStepMustIntegerType));
        }
    }

    if (!obj_type) {
        return ast::make_error();
    }

    if (obj_type->kind == ast::TypeKind::Array) {
        return ast::make_array(obj_type->element_type, std::nullopt);
    }

    if (obj_type->kind == ast::TypeKind::String) {
        return ast::make_string();
    }

    error(current_span_, i18n::msg(i18n::MsgId::TcSliceAccessNonArrayString));
    return ast::make_error();
}

}  // namespace cm
