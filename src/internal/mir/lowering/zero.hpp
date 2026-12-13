#pragma once

// ============================================================
// 初期化子なしで宣言されたローカル変数の型別ゼロ値
// let文のloweringと、総称型パラメータのローカルを具体型へ置換する単相化が同じ規則を共有する
// ============================================================

#include "internal/hir/nodes.hpp"
#include "internal/mir/nodes.hpp"

#include <cstdint>
#include <memory>
#include <optional>
#include <string>

namespace cm::mir {

// スカラ型（整数・浮動小数・bool・char・文字列・ポインタ・関数ポインタ）のゼロ値定数を返す。
// 構造体・ユニオン・固定長配列はLLVM側のallocaゼロ初期化とjs側の既定値が担うため対象外としてnulloptを返す
inline std::optional<MirConstant> scalar_zero_constant(const hir::TypePtr& type) {
    if (!type) {
        return std::nullopt;
    }
    switch (type->kind) {
        case hir::TypeKind::Bool:
            return MirConstant{false, type, std::nullopt};
        case hir::TypeKind::Char:
            return MirConstant{static_cast<char>(0), type, std::nullopt};
        case hir::TypeKind::Tiny:
        case hir::TypeKind::Short:
        case hir::TypeKind::Int:
        case hir::TypeKind::Long:
        case hir::TypeKind::UTiny:
        case hir::TypeKind::UShort:
        case hir::TypeKind::UInt:
        case hir::TypeKind::ULong:
        case hir::TypeKind::ISize:
        case hir::TypeKind::USize:
            return MirConstant{int64_t(0), type, std::nullopt};
        case hir::TypeKind::Float:
        case hir::TypeKind::Double:
        case hir::TypeKind::UFloat:
        case hir::TypeKind::UDouble:
            return MirConstant{0.0, type, std::nullopt};
        case hir::TypeKind::String:
        case hir::TypeKind::CString:
            // 文字列はnullポインタでなく空文字列をゼロ値とする（js既定値""と一致、print時のnullデリファレンス回避）
            return MirConstant{std::string(), type, std::nullopt};
        case hir::TypeKind::Pointer:
        case hir::TypeKind::Function:
            // ポインタ・関数ポインタはnull（LLVM側でConstantPointerNullへ変換）
            return MirConstant{int64_t(0), type, std::nullopt};
        default:
            return std::nullopt;
    }
}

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
