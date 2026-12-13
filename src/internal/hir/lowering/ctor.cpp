// ctor.cpp - 初期化子なし宣言で暗黙に呼ぶ既定コンストラクタの登録と照合
#include "fwd.hpp"

#include <algorithm>
#include <string>
#include <unordered_map>

namespace cm::hir {

// 引数なしコンストラクタを持つimplを登録する
void HirLowering::register_default_ctor(const ast::ImplDecl& impl) {
    if (!impl.is_ctor_impl || !impl.target_type) {
        return;
    }
    const bool has_default =
        std::any_of(impl.constructors.begin(), impl.constructors.end(),
                    [](const auto& ctor) { return ctor && ctor->params.empty(); });
    if (!has_default) {
        return;
    }
    if (impl.target_type->type_args.empty()) {
        types_with_default_ctor_.insert(type_to_string(*impl.target_type));
        return;
    }
    // 総称implの対象型（GBox<T>）は表示形が宣言型（GBox<int>）と一致しないため、基底名で引いて対象型パターンと照合する
    generic_default_ctor_impls_[impl.target_type->name].push_back(&impl);
}

// 宣言型が引数なしコンストラクタを持つか（初期化子なし宣言で暗黙に呼ぶかの判定）
bool HirLowering::has_default_ctor(const ast::Type& type) const {
    if (type.type_args.empty()) {
        return types_with_default_ctor_.count(type_to_string(type)) > 0;
    }
    auto it = generic_default_ctor_impls_.find(type.name);
    if (it == generic_default_ctor_impls_.end()) {
        return false;
    }
    for (const auto* impl : it->second) {
        std::unordered_map<std::string, std::string> bindings;
        if (match_impl_target(*impl, *impl->target_type, type, bindings)) {
            return true;
        }
    }
    return false;
}

// implの対象型パターンが宣言型に一致するか
// パターン中の型パラメータは任意の型に一致し、同じパラメータの再出現には同一の型を要求する（impl<T> Pair<T, T> 等）
bool HirLowering::match_impl_target(const ast::ImplDecl& impl, const ast::Type& pattern,
                                    const ast::Type& actual,
                                    std::unordered_map<std::string, std::string>& bindings) const {
    if (is_impl_type_param(impl, pattern)) {
        const std::string actual_key = type_to_string(actual);
        auto [it, inserted] = bindings.emplace(pattern.name, actual_key);
        return inserted || it->second == actual_key;
    }
    if (!pattern.type_args.empty()) {
        if (pattern.name != actual.name || pattern.type_args.size() != actual.type_args.size()) {
            return false;
        }
        for (size_t i = 0; i < pattern.type_args.size(); ++i) {
            if (!pattern.type_args[i] || !actual.type_args[i] ||
                !match_impl_target(impl, *pattern.type_args[i], *actual.type_args[i], bindings)) {
                return false;
            }
        }
        return true;
    }
    if (pattern.element_type) {
        // ポインタ・参照・配列は種別と長さが一致し、要素型が再帰的に一致する
        return pattern.kind == actual.kind && pattern.array_size == actual.array_size &&
               actual.element_type &&
               match_impl_target(impl, *pattern.element_type, *actual.element_type, bindings);
    }
    // 型パラメータを含まない型（特殊化impl GBox<int> の int 等）は表示形の完全一致で照合する
    return type_to_string(pattern) == type_to_string(actual);
}

// implの対象型に現れる裸名が型パラメータか
// impl<T> の明示パラメータを優先し、明示の無い形（impl Wrap<Elem>）は既知の型でない裸名をパラメータとみなす（型検査がimpl本文の型パラメータを決める規則に合わせる）
bool HirLowering::is_impl_type_param(const ast::ImplDecl& impl, const ast::Type& type) const {
    if (type.name.empty() || !type.type_args.empty() || type.is_primitive() ||
        type.name.find("::") != std::string::npos) {
        return false;
    }
    if (!impl.generic_params.empty()) {
        return std::find(impl.generic_params.begin(), impl.generic_params.end(), type.name) !=
               impl.generic_params.end();
    }
    return struct_defs_.count(type.name) == 0 && enum_defs_.count(type.name) == 0 &&
           typedef_defs_.count(type.name) == 0 && interface_names_.count(type.name) == 0;
}

}  // namespace cm::hir
