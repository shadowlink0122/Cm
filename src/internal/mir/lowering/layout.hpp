#pragma once

// ============================================================
// レイアウト問い合わせの一元化（layout-query-unification）
// スライス格納ストライド・固定長配列の実ストライド・スライスヘッダサイズの
// 決定をここへ集約し、各loweringサイトの手書きswitch（13箇所）を廃止する。
// サイズ選択ロジックの新規手書きは禁止し、必ず本APIを経由すること
// ============================================================

#include "context.hpp"
#include "internal/base/target.hpp"
#include "internal/hir/slice_dispatch.hpp"
#include "internal/syntax/ast/typekey.hpp"

#include <algorithm>
#include <cstdint>
#include <string>
#include <vector>

namespace cm::mir::layout {

// タグ付きユニオン型名に対応するMIR enum定義を引く（__TaggedUnion_接頭辞・ジェネリック引数・特殊化サフィックスを剥がして照合）。
// LoweringContext::find_tagged_enumとmono側のサイズ再計算が同じ照合規則を共有する
inline const MirEnum* find_tagged_enum_def(const std::vector<MirEnumPtr>* enums,
                                           const std::string& raw_name) {
    if (!enums) {
        return nullptr;
    }
    std::string name = raw_name;
    if (name.rfind("__TaggedUnion_", 0) == 0) {
        name = name.substr(14);
    }
    auto lt = name.find('<');
    if (lt != std::string::npos) {
        name = name.substr(0, lt);
    }
    // 完全一致を全件走査で先に探す（基底名との1パスOR照合だと、基底名側のenumが先に並んでいるとき完全一致より先に誤ヒットし、別enumのレイアウトで測ってしまう）
    for (const auto& e : *enums) {
        if (e && e->name == name) {
            return e.get();
        }
    }
    // 完全一致が無い場合のみ、特殊化サフィックス・エンコードキーを剥がした基底名でフォールバック
    const std::string base = cm::ast::typekey::spec_base_name(name);
    if (base == name) {
        return nullptr;
    }
    for (const auto& e : *enums) {
        if (e && e->name == base) {
            return e.get();
        }
    }
    return nullptr;
}

// タグ付きユニオン {i32 tag, [N x i8] payload} のallocサイズをenum定義から計算する。
// フィールドのサイズ・アライメントは呼び出し側の計算系（LoweringContext::layout_* / monoのcalculate_specialized_type_*）へ委譲し、
// 初期lowering・モノモーフ化のどちらで計算してもcodegenの実レイアウトと一致させる
template <typename SizeFn, typename AlignFn>
int64_t tagged_union_size_of(const MirEnum& e, SizeFn&& size_of, AlignFn&& align_of) {
    auto align_to = [](int64_t offset, int64_t align) {
        return (offset + align - 1) / align * align;
    };
    int64_t payload = 8;
    int64_t max_payload = 0;
    for (const auto& member : e.members) {
        int64_t offset = 0;
        int64_t member_align = 1;
        for (const auto& [field_name, field_type] : member.fields) {
            if (!field_type) {
                continue;
            }
            const int64_t fa = align_of(field_type);
            member_align = std::max(member_align, fa);
            offset = align_to(offset, fa) + size_of(field_type);
        }
        max_payload = std::max(max_payload, align_to(offset, member_align));
    }
    if (max_payload > 0) {
        // codegenの {i32, [N x i8]} はペイロード最低8バイトなので下限8へクランプして一致させる
        payload = std::max<int64_t>(max_payload, 8);
    }
    // 実使用から集計したペイロード下限（総称enumの実体化後の大型ペイロード）を反映しcodegenと一致させる
    payload = std::max<int64_t>(payload, static_cast<int64_t>(e.payload_demand));
    return align_to(4 + payload, 4);
}

// CmSliceヘッダサイズ（data/len/cap/elem_sizeの4フィールド。ランタイムのCmSlice構造体と一致）。
// 多次元スライスの内側ヘッダは外側dataバッファへこのサイズでインライン格納される
inline int64_t slice_header_size() {
    return static_cast<int64_t>(sizeof(void*) * 4);
}

template <typename AggregateSizeFn>
int64_t array_elem_stride_of(const hir::TypePtr& resolved_elem, AggregateSizeFn&& aggregate_size);

// スライス格納内の要素ストライド（cm_slice_newへ渡すelem_size）のコア選択。
// ポインタ・文字列はランタイムのスロット規約（8バイト固定。wasm32でもget/set/pushが
// 同じelem_sizeでオフセット計算するため一貫する）、集約はblobの実サイズ、
// 内側スライスはヘッダのインライン格納サイズ
template <typename AggregateSizeFn>
int64_t slice_elem_stride_of(const hir::TypePtr& resolved_elem, AggregateSizeFn&& aggregate_size) {
    if (!resolved_elem) {
        return 4;
    }
    if (auto info = hir::slice_scalar_info(resolved_elem->kind)) {
        return info->elem_size;
    }
    switch (resolved_elem->kind) {
        case hir::TypeKind::Pointer:
        case hir::TypeKind::String:
            return 8;
        case hir::TypeKind::Struct:
        case hir::TypeKind::Union:
            return aggregate_size(resolved_elem);
        case hir::TypeKind::Array:
            // 固定長配列要素はN×要素「実ストライド」のインラインblob（Y6）。
            // スロット規約（ポインタ8固定）ではなく配列レイアウト（array_elem_stride_of: wasm32ポインタ=4）を使う。
            // blobのmemcpy・codegenのGEPと同じ実レイアウトでヘッダelem_sizeを揃えるため
            if (resolved_elem->array_size.has_value()) {
                return static_cast<int64_t>(resolved_elem->array_size.value()) *
                       array_elem_stride_of(resolved_elem->element_type, aggregate_size);
            }
            return slice_header_size();
        default:
            return 4;
    }
}

// 固定長配列の実ストライド（cm_array_to_sliceのmemcpy基準）のコア選択。
// ポインタ・文字列はターゲットのポインタ幅（wasm32=4。8固定だと2要素目以降が範囲外読みになる）
template <typename AggregateSizeFn>
int64_t array_elem_stride_of(const hir::TypePtr& resolved_elem, AggregateSizeFn&& aggregate_size) {
    if (!resolved_elem) {
        return 4;
    }
    if (auto info = hir::slice_scalar_info(resolved_elem->kind)) {
        return info->elem_size;
    }
    switch (resolved_elem->kind) {
        case hir::TypeKind::Pointer:
        case hir::TypeKind::String:
            return static_cast<int64_t>(cm::target_pointer_size());
        case hir::TypeKind::Struct:
        case hir::TypeKind::Union:
            return aggregate_size(resolved_elem);
        case hir::TypeKind::Array:
            // 固定長配列要素はN×要素ストライドのインラインblob、スライス要素はヘッダのインライン格納（Y6）
            if (resolved_elem->array_size.has_value()) {
                return static_cast<int64_t>(resolved_elem->array_size.value()) *
                       array_elem_stride_of(resolved_elem->element_type, aggregate_size);
            }
            return slice_header_size();
        default:
            return 4;
    }
}

// LoweringContext版（typedefエイリアス解決と集約サイズ計算をctxへ委譲する便宜ラッパ）
inline int64_t slice_elem_stride(LoweringContext& ctx, const hir::TypePtr& elem_type_raw) {
    auto elem = ctx.resolve_typedef(elem_type_raw ? elem_type_raw : hir::make_int());
    return slice_elem_stride_of(elem ? elem : elem_type_raw,
                                [&](const hir::TypePtr& t) { return ctx.layout_size(t); });
}

// 要素ポインタ取得（cm_slice_elem_ptr_for_load / cm_slice_elem_ptr_for_store）の第3引数となる静的な要素サイズ定数。
// ランタイムは範囲外・NULLスライス時の代替領域をこのサイズ以上で用意する
inline MirOperandPtr slice_elem_size_operand(LoweringContext& ctx, const hir::TypePtr& elem_type) {
    MirConstant size_const;
    size_const.value = slice_elem_stride(ctx, elem_type);
    size_const.type = hir::make_long();
    return MirOperand::constant(size_const);
}

inline int64_t array_elem_stride(LoweringContext& ctx, const hir::TypePtr& elem_type_raw) {
    auto elem = ctx.resolve_typedef(elem_type_raw ? elem_type_raw : hir::make_int());
    return array_elem_stride_of(elem ? elem : elem_type_raw,
                                [&](const hir::TypePtr& t) { return ctx.layout_size(t); });
}

}  // namespace cm::mir::layout
