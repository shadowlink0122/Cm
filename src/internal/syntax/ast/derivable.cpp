// 組み込みトレイトのderiveのフィールド型規則の実装（仕様は derivable.hpp を参照）

#include "derivable.hpp"

#include "decl.hpp"

#include <memory>
#include <variant>
#include <vector>

namespace cm::ast::derivable {

namespace {

// 名前空間内のenumを再帰的に収集する（型検査の登録と同じ非修飾名で、既に載っている同名は上書きしない）
void collect_nested(const std::vector<DeclPtr>& decls, EnumKinds& kinds) {
    for (const auto& decl : decls) {
        if (!decl) {
            continue;
        }
        if (const auto* en = std::get_if<std::unique_ptr<EnumDecl>>(&decl->kind)) {
            if (*en) {
                kinds.emplace((*en)->name, (*en)->is_tagged_union());
            }
        } else if (const auto* mod = std::get_if<std::unique_ptr<ModuleDecl>>(&decl->kind)) {
            if (*mod) {
                collect_nested((*mod)->declarations, kinds);
            }
        }
    }
}

// 要素型がEqの要素ごとの==で比較できるプリミティブ（void以外）か
bool is_comparable_element(const TypePtr& elem) {
    return elem && elem->is_primitive() && elem->kind != TypeKind::Void;
}

}  // namespace

EnumKinds collect_enum_kinds(const Program& program) {
    EnumKinds kinds;
    // 最上位のenumを先に載せ、名前空間内のenumは同名の最上位enumが無いときだけ補う
    for (const auto& decl : program.declarations) {
        if (!decl) {
            continue;
        }
        if (const auto* en = std::get_if<std::unique_ptr<EnumDecl>>(&decl->kind)) {
            if (*en) {
                kinds[(*en)->name] = (*en)->is_tagged_union();
            }
        }
    }
    // 型検査は最上位に同名のenumが無いときに限りOption/Resultをペイロード付きenumとして最上位へ注入するため、展開時点でも最上位の扱いで載せる
    kinds.emplace("Option", true);
    kinds.emplace("Result", true);
    for (const auto& decl : program.declarations) {
        if (!decl) {
            continue;
        }
        if (const auto* mod = std::get_if<std::unique_ptr<ModuleDecl>>(&decl->kind)) {
            if (*mod) {
                collect_nested((*mod)->declarations, kinds);
            }
        }
    }
    return kinds;
}

bool is_slice_field(const TypePtr& type) {
    return type && type->kind == TypeKind::Array && !type->array_size.has_value() &&
           !type->is_multidim_array();
}

std::string field_unsupported_reason(const std::string& iface, const TypePtr& t,
                                     const EnumKinds& enums) {
    // Clone/Copy は集約コピー、Css は専用生成のためフィールド型の制限なし
    if (iface == "Clone" || iface == "Copy" || iface == "Css") {
        return "";
    }
    if (!t) {
        return "";
    }

    if (t->kind == TypeKind::Union || t->kind == TypeKind::LiteralUnion) {
        // Eqはユニオン==（タグ一致+アクティブ変種のペイロード比較）が是正済みのため許容する
        if (iface == "Eq" && t->kind == TypeKind::Union) {
            return "";
        }
        return "union-typed fields are not supported";
    }
    if (t->kind == TypeKind::Array) {
        const bool fixed_1d =
            !t->is_multidim_array() && (t->array_size.has_value() || t->dimensions.size() == 1);
        const auto& elem = t->element_type;
        if (iface == "Eq") {
            // 動的スライス（1次元）は長さと要素ごとの==で内容を比較するため許容する
            if (is_slice_field(t) && is_comparable_element(elem)) {
                return "";
            }
            if (!fixed_1d) {
                return "only fixed-size one-dimensional arrays can be compared";
            }
            if (!is_comparable_element(elem)) {
                return "array elements must be primitive types";
            }
        } else if (iface == "Hash") {
            const bool elem_ok = elem && (elem->is_integer() || elem->kind == TypeKind::Bool ||
                                          elem->kind == TypeKind::Char);
            if (!fixed_1d) {
                return "only fixed-size one-dimensional arrays can be hashed";
            }
            if (!elem_ok) {
                return "array elements must be integer, bool, or char";
            }
        } else {
            // Ord / Debug / Display
            return "array fields are not supported";
        }
        return "";
    }
    // ペイロード付きenumフィールドはClone/Copy/Css以外の全トレイトで未対応として拒否する（値enumはint意味論で対応済み）。
    // 構造体より後ろで宣言したenumや組み込みのOption/Resultも同じ表で引くため、型検査と展開の判定がそろう
    if ((t->kind == TypeKind::Struct || t->kind == TypeKind::Generic) && !t->name.empty()) {
        auto it = enums.find(t->name);
        if (it != enums.end() && it->second) {
            return "tagged enum fields are not supported";
        }
    }
    if (iface == "Hash") {
        if (t->kind == TypeKind::String || t->kind == TypeKind::CString) {
            return "string fields are not supported";
        }
        if (t->is_floating()) {
            return "floating-point fields are not supported";
        }
        if (t->kind == TypeKind::Pointer) {
            return "pointer fields are not supported";
        }
    }
    return "";
}

}  // namespace cm::ast::derivable
