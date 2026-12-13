#pragma once

// ============================================================
// 初期化子なしで宣言した総称型パラメータ（T）のローカルのゼロ値マーカー
// 型別ゼロ値の正準表と、単相化で確定した型からゼロ値を選ぶ規則はLoweringContext（zero_constant_for・zero_constant_for_specialized）にあり、暗黙returnのT戻りの補完と共有する
// ============================================================

#include "internal/hir/nodes.hpp"

#include <memory>
#include <string>

namespace cm::mir {

// 総称型パラメータ（T）のローカルを初期化子なしで宣言したときに代入する、ゼロ値マーカー定数の型名。
// lowering時点ではTの具体型が決まらないため、この型の定数を代入しておき、単相化で置換後の型のゼロ値へ書き換える
inline constexpr const char* kTypeParamZeroMarker = "zero_for_type_param";

inline hir::TypePtr make_type_param_zero_marker() {
    auto marker = std::make_shared<hir::Type>(hir::TypeKind::Generic);
    marker->name = kTypeParamZeroMarker;
    return marker;
}

inline bool is_type_param_zero_marker(const hir::TypePtr& type) {
    return type && type->kind == hir::TypeKind::Generic && type->name == kTypeParamZeroMarker;
}

}  // namespace cm::mir
