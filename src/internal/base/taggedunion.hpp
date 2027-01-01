#pragma once

#include <algorithm>
#include <cstdint>

// ============================================================
// タグ付きユニオン（ペイロード付きenum）の実レイアウト基準
// ============================================================
// codegenの表現 {i32 tag, [N x i8] payload} のサイズ・アライメントを決める規則を1箇所に集約する。
// HIR（__sizeof__/__alignof__の定数畳み込み）・MIR lowering・モノモーフ化・codegenの全系統がこの規則を共有し、どの段で計算しても同じ値になるようにする。
// 系統ごとの手書き計算はポインタ幅への誤フォールバックやペイロード下限の食い違いを生んでいた

namespace cm::tagged_union {

// タグ（i32）のサイズとアライメント。構造体 {i32, [N x i8]} 全体のアライメントもこの値になる
inline constexpr int64_t kTagSize = 4;
inline constexpr int64_t kAlign = 4;
// ペイロード領域の最低バイト数（小さなペイロードでも8バイト確保する）
inline constexpr int64_t kMinPayload = 8;

// 全バリアントのペイロードの最大値を計算する。
// 各バリアントのフィールドを自然アライメントで並べた構造体のallocサイズを測り、その最大をとる。
// Membersは.fields（名前と型の組の列）を持つ要素の列で、ASTのenumメンバとMIRのenumメンバのどちらでも使える。
// フィールドのサイズ・アライメントは呼び出し側の計算系へ委譲する
template <typename Members, typename SizeFn, typename AlignFn>
int64_t max_variant_payload(const Members& members, SizeFn&& size_of, AlignFn&& align_of) {
    auto align_to = [](int64_t offset, int64_t align) {
        return align > 0 ? (offset + align - 1) / align * align : offset;
    };
    int64_t max_payload = 0;
    for (const auto& member : members) {
        int64_t offset = 0;
        int64_t member_align = 1;
        for (const auto& field : member.fields) {
            if (!field.second) {
                continue;
            }
            const int64_t fa = align_of(field.second);
            member_align = std::max(member_align, fa);
            offset = align_to(offset, fa) + size_of(field.second);
        }
        max_payload = std::max(max_payload, align_to(offset, member_align));
    }
    return max_payload;
}

// ペイロード領域のバイト数（最大バリアントを最低バイト数へ切り上げ、実使用から集計した下限とのmaxをとる）
inline int64_t payload_size(int64_t max_variant, int64_t demand) {
    return std::max({max_variant, kMinPayload, demand});
}

// {i32 tag, [payload x i8]} のallocサイズ（全体のアライメント4の倍数へ切り上げる）
inline int64_t alloc_size(int64_t payload) {
    return (kTagSize + payload + kAlign - 1) / kAlign * kAlign;
}

}  // namespace cm::tagged_union
