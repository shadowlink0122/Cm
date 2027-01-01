// ============================================================
// レイアウト問い合わせAPI（layout-query-unification）の単体テスト
// スライス格納ストライドと固定長配列の実ストライドの2つの意味論が型kindごとに期待値どおりであること、
// およびwasm32ターゲットでポインタ系だけが分岐することを検証する
// タグ付きユニオン（ペイロード付きenum）のサイズ規則がcodegenの {i32 tag, [N x i8] payload} 表現と同じ値を返すことも検証する
// ============================================================

#include "internal/mir/lowering/layout.hpp"

#include "internal/base/taggedunion.hpp"
#include "internal/base/target.hpp"

#include <gtest/gtest.h>

namespace cm::mir::layout {
namespace {

// 集約サイズ計算のスタブ（Struct/Unionで呼ばれたことを固定値で確認する）
constexpr int64_t kAggregateSize = 24;

int64_t stub_aggregate(const hir::TypePtr&) {
    return kAggregateSize;
}

hir::TypePtr t(hir::TypeKind k) {
    return std::make_shared<hir::Type>(k);
}

// 名前だけ持つMirEnumを作る（find_tagged_enum_defは名前照合のみでフィールドを見ない）
MirEnumPtr make_enum(const std::string& name) {
    auto e = std::make_unique<MirEnum>();
    e->name = name;
    return e;
}

// ネイティブ（64bit）ターゲットへ戻すRAIIガード（他テストへの汚染防止）
struct NativeTargetGuard {
    ~NativeTargetGuard() { cm::set_target_pointer_size("native"); }
};

TEST(LayoutTest, FindTaggedEnumPrefersExactNameOverSpecBase) {
    // 完全一致するenum定義が基底名一致の別enumより後に並んでいても、完全一致を優先して返す。
    // 1パスのOR照合だと先頭のEが基底名で誤ヒットし、E__Wideを別enumのレイアウトで測ってしまう（ Copilotレビュー指摘）
    std::vector<MirEnumPtr> enums;
    enums.push_back(make_enum("E"));
    enums.push_back(make_enum("E__Wide"));
    const MirEnum* hit = find_tagged_enum_def(&enums, "__TaggedUnion_E__Wide");
    ASSERT_NE(hit, nullptr);
    EXPECT_EQ(hit->name, "E__Wide");
}

TEST(LayoutTest, FindTaggedEnumFallsBackToSpecBaseName) {
    // 完全一致が無い特殊化名は、特殊化サフィックスを剥がした基底名の定義へフォールバックする
    std::vector<MirEnumPtr> enums;
    enums.push_back(make_enum("E"));
    const MirEnum* hit = find_tagged_enum_def(&enums, "__TaggedUnion_E__int");
    ASSERT_NE(hit, nullptr);
    EXPECT_EQ(hit->name, "E");
}

TEST(LayoutTest, FindTaggedEnumStripsPrefixAndGenericArgs) {
    // __TaggedUnion_接頭辞とジェネリック引数<...>を剥がして照合し、未登録名・リスト未設定はnullptr
    std::vector<MirEnumPtr> enums;
    enums.push_back(make_enum("Opt"));
    ASSERT_NE(find_tagged_enum_def(&enums, "Opt<int>"), nullptr);
    EXPECT_EQ(find_tagged_enum_def(&enums, "Opt<int>")->name, "Opt");
    ASSERT_NE(find_tagged_enum_def(&enums, "__TaggedUnion_Opt"), nullptr);
    EXPECT_EQ(find_tagged_enum_def(&enums, "__TaggedUnion_Opt")->name, "Opt");
    EXPECT_EQ(find_tagged_enum_def(&enums, "Missing"), nullptr);
    EXPECT_EQ(find_tagged_enum_def(nullptr, "Opt"), nullptr);
}

TEST(LayoutTest, SliceHeaderSizeIsFourPointerSlots) {
    // CmSliceヘッダ（data/len/cap/elem_size）はホストポインタ幅×4
    EXPECT_EQ(slice_header_size(), static_cast<int64_t>(sizeof(void*) * 4));
}

TEST(LayoutTest, SliceElemStrideScalars) {
    // スカラはslice_dispatchの幅と一致する（アクセス関数のサフィックスと整合）
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::Bool), stub_aggregate), 1);
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::Char), stub_aggregate), 1);
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::Tiny), stub_aggregate), 1);
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::UTiny), stub_aggregate), 1);
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::Short), stub_aggregate), 2);
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::UShort), stub_aggregate), 2);
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::Int), stub_aggregate), 4);
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::UInt), stub_aggregate), 4);
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::Float), stub_aggregate), 4);
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::Long), stub_aggregate), 8);
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::ULong), stub_aggregate), 8);
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::ISize), stub_aggregate), 8);
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::USize), stub_aggregate), 8);
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::Double), stub_aggregate), 8);
}

TEST(LayoutTest, SliceElemStridePointerAndStringAreFixedEightEvenOnWasm32) {
    // スライス格納のポインタ・文字列スロットはランタイム規約の8バイト固定
    // （get/set/pushが同じelem_sizeでオフセット計算するためターゲット幅に依存しない）
    NativeTargetGuard guard;
    cm::set_target_pointer_size("wasm");
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::Pointer), stub_aggregate), 8);
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::String), stub_aggregate), 8);
}

TEST(LayoutTest, SliceElemStrideAggregatesAndInnerSlices) {
    // 構造体・ユニオンはblob実サイズ（集約サイズ計算へ委譲）、内側スライスはヘッダのインライン格納
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::Struct), stub_aggregate), kAggregateSize);
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::Union), stub_aggregate), kAggregateSize);
    EXPECT_EQ(slice_elem_stride_of(t(hir::TypeKind::Array), stub_aggregate), slice_header_size());
    EXPECT_EQ(slice_elem_stride_of(nullptr, stub_aggregate), 4);
}

TEST(LayoutTest, ArrayElemStrideScalarsMatchSliceStride) {
    // 固定長配列の実ストライドはスカラではスライス格納と同一
    EXPECT_EQ(array_elem_stride_of(t(hir::TypeKind::Bool), stub_aggregate), 1);
    EXPECT_EQ(array_elem_stride_of(t(hir::TypeKind::Short), stub_aggregate), 2);
    EXPECT_EQ(array_elem_stride_of(t(hir::TypeKind::Int), stub_aggregate), 4);
    EXPECT_EQ(array_elem_stride_of(t(hir::TypeKind::Float), stub_aggregate), 4);
    EXPECT_EQ(array_elem_stride_of(t(hir::TypeKind::Long), stub_aggregate), 8);
    EXPECT_EQ(array_elem_stride_of(t(hir::TypeKind::Double), stub_aggregate), 8);
    EXPECT_EQ(array_elem_stride_of(t(hir::TypeKind::Struct), stub_aggregate), kAggregateSize);
    EXPECT_EQ(array_elem_stride_of(t(hir::TypeKind::Array), stub_aggregate), slice_header_size());
    EXPECT_EQ(array_elem_stride_of(nullptr, stub_aggregate), 4);
}

TEST(LayoutTest, ArrayElemStridePointerFollowsTargetWidth) {
    // 配列の実ストライドはmemcpy基準なのでポインタ・文字列はターゲットのポインタ幅に追従する
    // （8固定だとwasm32で2要素目以降が範囲外読みになる既知バグの再導入防止）
    NativeTargetGuard guard;
    cm::set_target_pointer_size("native");
    EXPECT_EQ(array_elem_stride_of(t(hir::TypeKind::Pointer), stub_aggregate), 8);
    EXPECT_EQ(array_elem_stride_of(t(hir::TypeKind::String), stub_aggregate), 8);
    cm::set_target_pointer_size("wasm");
    EXPECT_EQ(array_elem_stride_of(t(hir::TypeKind::Pointer), stub_aggregate), 4);
    EXPECT_EQ(array_elem_stride_of(t(hir::TypeKind::String), stub_aggregate), 4);
}

// タグ付きユニオンのフィールド計算用スタブ（char=1、int=4、long=8、それ以外は16バイトの構造体として測る）
int64_t stub_field_size(const hir::TypePtr& ty) {
    switch (ty->kind) {
        case hir::TypeKind::Char:
            return 1;
        case hir::TypeKind::Int:
            return 4;
        case hir::TypeKind::Long:
            return 8;
        default:
            return 16;
    }
}

int64_t stub_field_align(const hir::TypePtr& ty) {
    switch (ty->kind) {
        case hir::TypeKind::Char:
            return 1;
        case hir::TypeKind::Int:
            return 4;
        default:
            return 8;
    }
}

// ペイロード無しのバリアントと、指定したフィールド型の列を持つバリアントの2つからなるenumを作る
MirEnumPtr make_payload_enum(const std::string& name, const std::vector<hir::TypeKind>& kinds) {
    auto e = make_enum(name);
    MirEnumMember empty;
    empty.name = "Empty";
    empty.tag_value = 0;
    e->members.push_back(empty);
    MirEnumMember data;
    data.name = "Data";
    data.tag_value = 1;
    for (const auto kind : kinds) {
        data.fields.emplace_back("_", t(kind));
    }
    e->members.push_back(std::move(data));
    return e;
}

TEST(LayoutTest, TaggedUnionPayloadAndAllocSize) {
    // ペイロード領域は最大バリアントを最低8バイトへ切り上げ、実使用から集計した下限とのmaxをとる
    EXPECT_EQ(cm::tagged_union::payload_size(0, 0), 8);
    EXPECT_EQ(cm::tagged_union::payload_size(4, 0), 8);
    EXPECT_EQ(cm::tagged_union::payload_size(16, 0), 16);
    EXPECT_EQ(cm::tagged_union::payload_size(4, 24), 24);
    // allocサイズはタグの4バイトを足して全体のアライメント4へ切り上げる
    EXPECT_EQ(cm::tagged_union::alloc_size(8), 12);
    EXPECT_EQ(cm::tagged_union::alloc_size(9), 16);
    EXPECT_EQ(cm::tagged_union::alloc_size(16), 20);
}

TEST(LayoutTest, TaggedUnionSizeOfEnumMatchesCodegenLayout) {
    // intだけのペイロードもペイロード領域は8バイトで、{i32, [8 x i8]} の12になる
    auto int_payload = make_payload_enum("IntPayload", {hir::TypeKind::Int});
    EXPECT_EQ(tagged_union_size_of(*int_payload, stub_field_size, stub_field_align), 12);
    // 8バイトを超えるペイロード（16バイトの構造体）は {i32, [16 x i8]} の20になる
    auto big = make_payload_enum("Big", {hir::TypeKind::Struct});
    EXPECT_EQ(tagged_union_size_of(*big, stub_field_size, stub_field_align), 20);
    // 複数フィールドのバリアントは自然アライメントで並べて測る（char 1バイト + 詰め物7バイト + long 8バイト = 16）
    auto two_fields = make_payload_enum("TwoFields", {hir::TypeKind::Char, hir::TypeKind::Long});
    EXPECT_EQ(tagged_union_size_of(*two_fields, stub_field_size, stub_field_align), 20);
    // 実使用から集計したペイロード下限が定義由来の計算を上回るときは下限に合わせる
    auto demanded = make_payload_enum("Demanded", {hir::TypeKind::Int});
    demanded->payload_demand = 24;
    EXPECT_EQ(tagged_union_size_of(*demanded, stub_field_size, stub_field_align), 28);
}

}  // namespace
}  // namespace cm::mir::layout
