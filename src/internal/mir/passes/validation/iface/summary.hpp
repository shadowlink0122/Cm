#pragma once

#include "internal/base/source/span.hpp"

#include <cstddef>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <tuple>
#include <unordered_map>
#include <utility>

namespace cm::mir::opt::iface {

// 格納先が関数の外（グローバル変数・関数の外のメモリ）であることを表す番号
constexpr size_t kOutside = static_cast<size_t>(-1);

// 引数から辿れる値を、関数の外か引数の指す先へ格納する辺
struct Edge {
    // 格納する値が由来する引数の番号
    size_t from;
    // kOutsideか、格納先を指す引数の番号
    size_t to;
    // 偽: 引数の指す先そのもの、真: 引数の指す先に格納されたポインタから辿れるメモリ
    bool deep;
    // インターフェース値を含む型の格納か（偽はポインタなどの格納で、呼び出し元の指し先の解析にだけ使う）
    bool carrying;
    // 呼び出し元で実引数の値を判定するか（呼び出し元を列挙できない関数の中の格納は、その関数の中で判定済み）
    bool judged;

    bool operator<(const Edge& other) const {
        return std::tie(from, to, deep, carrying, judged) <
               std::tie(other.from, other.to, other.deep, other.carrying, other.judged);
    }
};

// 関数の要約（呼び出し元で、戻り値の由来・呼び出しによる格納・関数の外のメモリとのやりとりを判定するために使う）
struct Summary {
    // 戻り値が由来しうる引数
    std::set<size_t> ret_params;
    // 戻り値が指しうる引数の指す先（引数の値そのものが指すメモリ）
    std::set<size_t> ret_direct;
    // 戻り値が指しうる、引数の指す先に格納されたポインタから辿れるメモリ
    std::set<size_t> ret_deep;
    // 戻り値が関数の外のメモリから来た値やそこを指すポインタを含みうる
    bool ret_ext = false;
    // 格納の辺と、注記に使う格納の位置
    std::map<Edge, Span> edges;
    // 関数の外のメモリから来た値を、引数から辿れるメモリへ格納しうる
    bool writes_ext = false;
    // 関数の外のメモリから読んだインターフェース値を、関数の外へ格納しうる（位置は注記に使う）
    std::optional<Span> ext_escape;
    // 関数の外のメモリから読んだインターフェース値を格納しうる引数の指す先と、注記に使う格納の位置。
    // キーは引数の番号と、falseなら引数の値そのものが指すメモリ、trueならそこに格納されたポインタから辿れるメモリ。
    // 呼び出し元でその先が関数の外のメモリだと、ext_escapeと同じく関数の外へ写すことになる
    std::map<std::pair<size_t, bool>, Span> ext_copies;

    // otherを合わせる。増えたときだけtrueを返す（位置は最初のものを残す）
    bool merge(const Summary& other) {
        bool changed = false;
        for (size_t k : other.ret_params) {
            changed |= ret_params.insert(k).second;
        }
        for (size_t k : other.ret_direct) {
            changed |= ret_direct.insert(k).second;
        }
        for (size_t k : other.ret_deep) {
            changed |= ret_deep.insert(k).second;
        }
        if (other.ret_ext && !ret_ext) {
            ret_ext = true;
            changed = true;
        }
        for (const auto& [edge, span] : other.edges) {
            changed |= edges.emplace(edge, span).second;
        }
        if (other.writes_ext && !writes_ext) {
            writes_ext = true;
            changed = true;
        }
        if (other.ext_escape && !ext_escape) {
            ext_escape = other.ext_escape;
            changed = true;
        }
        for (const auto& [to, span] : other.ext_copies) {
            changed |= ext_copies.emplace(to, span).second;
        }
        return changed;
    }
};

using Summaries = std::unordered_map<std::string, Summary>;

}  // namespace cm::mir::opt::iface
