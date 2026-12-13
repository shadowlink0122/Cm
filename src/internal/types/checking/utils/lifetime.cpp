// ライフタイム検査の補助: ローカル変数の記憶域を指すアドレスが変数の寿命の外へ持ち出されるかを判定する。
// return文（関数の外へ返す）とポインタ代入（外側スコープの変数へ格納する）が同じ根の判定を共有する

#include "internal/types/type_checker.hpp"

namespace cm {

const ast::IdentExpr* TypeChecker::storage_root_variable(const ast::Expr& place) {
    const ast::Expr* cur = &place;
    while (cur) {
        if (const auto* ident = cur->as<ast::IdentExpr>()) {
            return ident;
        }
        if (const auto* member = cur->as<ast::MemberExpr>()) {
            // メソッド呼び出しの戻り値は変数の記憶域ではない
            if (member->is_method_call || !member->object) {
                return nullptr;
            }
            // 値型の構造体のフィールドだけが変数自身の記憶域に含まれる（p->xは*p経由なのでここで止まる）
            auto obj_type = resolve_typedef(member->object->type);
            if (!obj_type || obj_type->kind != ast::TypeKind::Struct) {
                return nullptr;
            }
            // implメソッドのselfは呼び出し側の受け手を指すポインタ渡しなので、そのフィールドは呼び出し側の記憶域
            if (const auto* recv = member->object->as<ast::IdentExpr>()) {
                if (recv->name == "self" && !current_impl_target_type_.empty()) {
                    return nullptr;
                }
            }
            cur = member->object.get();
            continue;
        }
        if (const auto* index = cur->as<ast::IndexExpr>()) {
            if (!index->object) {
                return nullptr;
            }
            // 固定長配列だけが要素を変数自身の記憶域に持つ（スライス・ポインタ・文字列の要素は別の記憶域）
            auto obj_type = resolve_typedef(index->object->type);
            if (!obj_type || obj_type->kind != ast::TypeKind::Array ||
                !obj_type->array_size.has_value()) {
                return nullptr;
            }
            cur = index->object.get();
            continue;
        }
        return nullptr;
    }
    return nullptr;
}

std::optional<std::string> TypeChecker::local_address_escape_root(const ast::Expr& value,
                                                                  const ast::TypePtr& dest_type) {
    const ast::Expr* place = nullptr;
    if (const auto* unary = value.as<ast::UnaryExpr>()) {
        // 関数名への&は関数ポインタ値でありローカルの記憶域を指さない
        auto value_type = resolve_typedef(value.type);
        if (unary->op != ast::UnaryOp::AddrOf || !unary->operand || !value_type ||
            value_type->kind != ast::TypeKind::Pointer) {
            return std::nullopt;
        }
        place = unary->operand.get();
    } else if (const auto* cast = value.as<ast::CastExpr>()) {
        // ポインタへのキャストは元のアドレスを保つため、被キャスト式を同じ規則で辿る
        auto target = resolve_typedef(cast->target_type);
        if (cast->type_check || !cast->operand || !target ||
            target->kind != ast::TypeKind::Pointer) {
            return std::nullopt;
        }
        return local_address_escape_root(*cast->operand, target);
    } else if (const auto* ternary = value.as<ast::TernaryExpr>()) {
        // 三項演算子はどちらの腕の値も結果になり得る
        for (const ast::Expr* arm : {ternary->then_expr.get(), ternary->else_expr.get()}) {
            if (!arm) {
                continue;
            }
            if (auto root = local_address_escape_root(*arm, dest_type)) {
                return root;
            }
        }
        return std::nullopt;
    } else {
        // 固定長配列のポインタへの暗黙変換（int* f() { int[3] a; return a; }）は先頭要素のアドレスになる
        auto dest = resolve_typedef(dest_type);
        auto value_type = resolve_typedef(value.type);
        if (!dest || dest->kind != ast::TypeKind::Pointer || !value_type ||
            value_type->kind != ast::TypeKind::Array || !value_type->array_size.has_value()) {
            return std::nullopt;
        }
        place = &value;
    }

    const ast::IdentExpr* root = storage_root_variable(*place);
    if (!root) {
        return std::nullopt;
    }
    // スコープレベル1以上は関数のローカル変数・引数（0=グローバル）
    if (scopes_.current().get_scope_level(root->name) < 1) {
        return std::nullopt;
    }
    // static変数はプログラム全体の寿命を持つので除外する
    auto sym = scopes_.current().lookup(root->name);
    if (sym && sym->is_static) {
        return std::nullopt;
    }
    return root->name;
}

}  // namespace cm
