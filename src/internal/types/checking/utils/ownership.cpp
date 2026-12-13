// dtor持ち構造体の暗黙コピー診断（二重解放ハザードの言語側対策）。
// Cmの構造体代入は浅いコピーで、デストラクタ持ち構造体を値としてコピーすると両方のインスタンスでdtorが走り二重解放になる
// （HashSetコンストラクタで実際に発生: docs/archive/v0.17.2/bugfix-hashset-double-free.md）。
// 受理サイト（let初期化・代入・return・構造体リテラルのフィールド初期化）で場所式のコピーを検出し、moveによる所有権移動を提案する。
// ラムダの値キャプチャも同じ暗黙コピーとして診断し、ポインタのキャプチャを提案する。
// Z5（数値縮小変換）と同じ段階導入方式: 通常は警告、--strict（check/lint）ではエラーへ昇格する

#include "internal/base/i18n.hpp"
#include "internal/types/type_checker.hpp"

#include <functional>
#include <string>
#include <unordered_set>

namespace cm {

namespace {

// 場所式（変数参照・フィールド参照・要素参照）か。
// 一時値（コンストラクタ呼び出し・メソッド戻り値等）は所有が一意でコピー元が残らないため診断対象にしない
bool is_place_expr(const ast::Expr& expr) {
    if (expr.as<ast::IdentExpr>()) {
        return true;
    }
    if (const auto* member = expr.as<ast::MemberExpr>()) {
        return !member->is_method_call;
    }
    if (expr.as<ast::IndexExpr>()) {
        return true;
    }
    return false;
}

}  // namespace

bool TypeChecker::type_has_destructor(const ast::TypePtr& type) {
    // 明示dtor持ちの構造体に加え、内包値の破棄が必要な集約（固定長配列・非総称構造体のフィールド・非総称enumのペイロード）も対象にする。
    // MIR loweringの破棄グルー（mir/lowering/drop）と同じ規則で、集約の暗黙コピーも二重破棄になるため診断する
    std::unordered_set<std::string> visiting;
    std::function<bool(const ast::TypePtr&)> needs_drop = [&](const ast::TypePtr& ty) -> bool {
        if (!ty) {
            return false;
        }
        auto t = resolve_typedef(ty);
        if (!t) {
            return false;
        }
        if (t->kind == ast::TypeKind::Array) {
            // スライスは要素を所有しないため対象外
            return t->array_size.has_value() && *t->array_size > 0 && needs_drop(t->element_type);
        }
        if (t->kind != ast::TypeKind::Struct) {
            return false;
        }
        if (types_with_destructor_.count(t->name)) {
            return true;
        }
        // 特殊化サフィックス（Name<...>・Name__k）と名前空間修飾を剥がして再照合する
        const std::string base = strip_spec_suffix(t->name);
        if (types_with_destructor_.count(base)) {
            return true;
        }
        const size_t pos = base.rfind("::");
        if (pos != std::string::npos && types_with_destructor_.count(base.substr(pos + 2))) {
            return true;
        }
        // 総称の構造体・enumは内包値へ連鎖しない（MIRの破棄グルーも非総称のみ）
        if (!t->type_args.empty() || !visiting.insert(t->name).second) {
            return false;
        }
        if (auto it = struct_defs_.find(t->name);
            it != struct_defs_.end() && it->second && it->second->generic_params.empty() &&
            it->second->generic_params_v2.empty() && !it->second->is_extern) {
            for (const auto& field : it->second->fields) {
                if (needs_drop(field.type)) {
                    return true;
                }
            }
        }
        if (auto it = enum_defs_.find(t->name);
            it != enum_defs_.end() && it->second && !it->second->is_generic()) {
            for (const auto& member : it->second->members) {
                if (!member.fields.empty() && needs_drop(member.fields[0].second)) {
                    return true;
                }
            }
        }
        return false;
    };
    return needs_drop(type);
}

void TypeChecker::check_dtor_copy_policy(const ast::TypePtr& source_type,
                                         const ast::Expr* value_expr, Span span) {
    if (!value_expr) {
        return;
    }
    // move式は所有権移動（移動元のdtor登録がMIRで解除される）なので対象外
    if (value_expr->as<ast::MoveExpr>()) {
        return;
    }
    if (!is_place_expr(*value_expr)) {
        return;
    }
    // enumのバリアント名（Slot::Empty 等）は値を新しく作る式で、コピー元になる変数が無いため対象外
    // ユニットバリアントの識別子はenum型の値として型付けされるため、式の形と型だけでは変数のコピーと区別できない
    if (const auto* ident = value_expr->as<ast::IdentExpr>();
        ident && enum_values_.count(ident->name) > 0) {
        return;
    }
    if (!type_has_destructor(source_type)) {
        return;
    }
    auto t = resolve_typedef(source_type);
    const std::string msg = i18n::msgf(i18n::MsgId::TcImplicitDtorCopy, ast::type_to_string(*t));
    if (enable_naming_check_) {
        error(span, msg);
    } else {
        warning(span, msg);
    }
}

void TypeChecker::check_dtor_capture_policy(const std::string& name, const ast::TypePtr& type,
                                            Span span) {
    // クロージャはキャプチャを呼び出しごとの浅いコピーとして受け取る借用で破棄しないが、元の資源を共有するコピーである点は他の暗黙コピーと同じ
    if (name == "self" || !type_has_destructor(type)) {
        return;
    }
    auto t = resolve_typedef(type);
    const std::string msg =
        i18n::msgf(i18n::MsgId::TcImplicitDtorCapture, name, ast::type_to_string(*t));
    if (enable_naming_check_) {
        error(span, msg);
    } else {
        warning(span, msg);
    }
}

}  // namespace cm
