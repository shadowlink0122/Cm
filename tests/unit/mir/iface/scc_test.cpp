// インターフェース値の寿命検査が使う強連結成分の分解（scc.cpp）の単体テスト
// 手組みの有向グラフを与え、成分の分け方と並び順（辺の行き先の成分が先）を確かめる

#include "internal/mir/passes/validation/iface/scc.hpp"

#include <algorithm>
#include <cstdint>
#include <gtest/gtest.h>
#include <vector>

using cm::mir::opt::iface::strongly_connected;

namespace {

using Graph = std::vector<std::vector<uint32_t>>;

// 各ノードが何番目の成分に入ったか
std::vector<size_t> component_of(const std::vector<std::vector<uint32_t>>& comps, size_t n) {
    std::vector<size_t> of(n, SIZE_MAX);
    for (size_t i = 0; i < comps.size(); ++i) {
        for (uint32_t v : comps[i]) {
            EXPECT_EQ(of[v], SIZE_MAX) << "ノード " << v << " が2つの成分に入っている";
            of[v] = i;
        }
    }
    return of;
}

// 異なる成分の間の辺は、行き先の成分が先に並ぶ
void expect_successors_first(const Graph& g, const std::vector<size_t>& of) {
    for (uint32_t u = 0; u < g.size(); ++u) {
        for (uint32_t v : g[u]) {
            if (v < g.size() && of[u] != of[v]) {
                EXPECT_LT(of[v], of[u]) << u << " -> " << v;
            }
        }
    }
}

std::vector<uint32_t> sorted(std::vector<uint32_t> v) {
    std::sort(v.begin(), v.end());
    return v;
}

TEST(IfaceSccTest, NodesWithoutEdgesAreSeparateComponents) {
    const Graph g(4);
    const auto comps = strongly_connected(g);
    ASSERT_EQ(comps.size(), 4u);
    const auto of = component_of(comps, g.size());
    for (size_t v = 0; v < g.size(); ++v) {
        EXPECT_NE(of[v], SIZE_MAX);
    }
}

TEST(IfaceSccTest, CycleBecomesOneComponentAfterItsSuccessors) {
    // 0 → 1 → 2 → 0 の循環と、そこから出る 2 → 3 → 4
    const Graph g = {{1}, {2}, {0, 3}, {4}, {}};
    const auto comps = strongly_connected(g);
    ASSERT_EQ(comps.size(), 3u);
    const auto of = component_of(comps, g.size());
    EXPECT_EQ(sorted(comps[of[0]]), (std::vector<uint32_t>{0, 1, 2}));
    EXPECT_EQ(comps[of[3]].size(), 1u);
    EXPECT_EQ(comps[of[4]].size(), 1u);
    expect_successors_first(g, of);
    EXPECT_EQ(of[4], 0u);
}

TEST(IfaceSccTest, SelfLoopAndNestedCyclesAreSplitCorrectly) {
    // 0 は自己ループ、{1, 2} と {3, 4, 5} は循環で、1 → 3 で繋がる
    const Graph g = {{0, 1}, {2, 3}, {1}, {4}, {5}, {3}};
    const auto comps = strongly_connected(g);
    const auto of = component_of(comps, g.size());
    ASSERT_EQ(comps.size(), 3u);
    EXPECT_EQ(comps[of[0]], (std::vector<uint32_t>{0}));
    EXPECT_EQ(sorted(comps[of[1]]), (std::vector<uint32_t>{1, 2}));
    EXPECT_EQ(sorted(comps[of[3]]), (std::vector<uint32_t>{3, 4, 5}));
    expect_successors_first(g, of);
}

TEST(IfaceSccTest, OutOfRangeSuccessorsAreIgnored) {
    const Graph g = {{1, 7}, {0, 99}};
    const auto comps = strongly_connected(g);
    ASSERT_EQ(comps.size(), 1u);
    EXPECT_EQ(sorted(comps[0]), (std::vector<uint32_t>{0, 1}));
}

TEST(IfaceSccTest, LongChainDoesNotUseRecursion) {
    // 再帰で辿るとスタックが溢れる長さの鎖と、それを閉じる循環
    constexpr uint32_t kLength = 200000;
    Graph chain(kLength);
    for (uint32_t v = 0; v + 1 < kLength; ++v) {
        chain[v].push_back(v + 1);
    }
    const auto comps = strongly_connected(chain);
    ASSERT_EQ(comps.size(), kLength);
    EXPECT_EQ(comps.front(), (std::vector<uint32_t>{kLength - 1}));
    EXPECT_EQ(comps.back(), (std::vector<uint32_t>{0}));

    chain[kLength - 1].push_back(0);
    const auto loop = strongly_connected(chain);
    ASSERT_EQ(loop.size(), 1u);
    EXPECT_EQ(loop[0].size(), kLength);
}

}  // namespace
