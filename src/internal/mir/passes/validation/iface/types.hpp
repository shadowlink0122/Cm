#pragma once

#include "internal/mir/nodes.hpp"

#include <cstdint>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

namespace cm::mir::opt::iface {

// 値の中の位置（フィールド番号・定数の添字の列）
using Path = std::vector<uint32_t>;

// 経路の深さ・展開する配列の要素数・ローカルごとのセル数の上限（超えた部分は1つのセルとして扱う）
constexpr int kMaxPathDepth = 8;
constexpr uint32_t kMaxExpandedArray = 32;
constexpr size_t kMaxCellsPerLocal = 256;

// ============================================================
// 型の判定
// ============================================================
// インターフェース値（ペイロードを指すfat pointer）を値として含むか・メモリを指すポインタを含みうるかを判定する。
// 列挙型（タグ付きユニオン）のペイロードと共用体の構成型も調べ、中身を辿れない型は含みうるものとして扱う（安全側）
class IfaceTypes {
   public:
    explicit IfaceTypes(const MirProgram& program);

    // typedefを解決する
    hir::TypePtr resolve(hir::TypePtr t) const;

    bool is_interface(const hir::TypePtr& type) const;

    // ポインタ・参照か
    bool is_pointer(const hir::TypePtr& type) const;

    // 長さの無い配列（スライス。データを指すポインタを持つ）か
    bool is_slice(const hir::TypePtr& type) const;

    // インターフェース値を値として含むか（ポインタ・スライスの先は含めない）
    bool carries(const hir::TypePtr& type) const;

    // 値がメモリを指すポインタを含みうるか（インターフェース値はペイロードを指すので含む）
    bool may_hold_pointer(const hir::TypePtr& type) const;

    // 型のうちインターフェース値を含む部分の経路を列挙する（列挙型・共用体・中身を辿れない型は1つの部分）
    std::vector<Path> leaves(const hir::TypePtr& type) const;

    // 投影の結果の型（result_typeの無い投影は型を辿って求める）
    hir::TypePtr project(const hir::TypePtr& base, const PlaceProjection& proj) const;

   private:
    const MirStruct* find_struct(const hir::TypePtr& t) const;
    const MirEnum* find_enum(const hir::TypePtr& t) const;

    // 列挙型のペイロードの型（ジェネリックの型引数を置き換えたもの）。置き換えられない型が残ればunresolvedを立てる
    std::vector<hir::TypePtr> enum_payload_types(const MirEnum& e, const hir::TypePtr& t,
                                                 bool& unresolved) const;

    bool carries_impl(const hir::TypePtr& type, int depth) const;
    bool may_hold_pointer_impl(const hir::TypePtr& type, int depth) const;
    void collect_leaves(const hir::TypePtr& type, Path& path, std::vector<Path>& out,
                        int depth) const;

    const MirProgram& program_;
    std::unordered_set<std::string> iface_names_;
    std::unordered_map<std::string, const MirStruct*> structs_;
    std::unordered_map<std::string, const MirEnum*> enums_;
    mutable std::unordered_map<std::string, bool> carries_memo_;
    mutable std::unordered_map<std::string, bool> pointer_memo_;
};

}  // namespace cm::mir::opt::iface
