// インターフェース値の寿命検査が使う指し先の解析（solver.cpp）の単体テスト
// 手組みの制約を与え、不動点で各ノードが持つトークンの集合とノードの併合を確かめる

#include "internal/mir/passes/validation/iface/solver.hpp"

#include <cstdint>
#include <gtest/gtest.h>

using cm::mir::opt::iface::Solver;
using cm::mir::opt::iface::TokenSet;

namespace {

// メモリでない値の印（メモリの数より大きいトークン）
constexpr uint32_t kMark = 100;

TEST(IfaceSolverTest, TokensFlowAlongEdgesIncludingOnesAddedLater) {
    Solver s(2);
    const uint32_t a = s.add_node();
    const uint32_t b = s.add_node();
    const uint32_t c = s.add_node();
    s.add_token(a, 0);
    s.add_edge(a, b);
    s.solve();
    EXPECT_TRUE(s.has_token(b, 0));
    // 解いた後に足したトークンと辺も、差分として伝わる
    s.add_token(a, kMark);
    s.add_edge(b, c);
    s.solve();
    EXPECT_TRUE(s.has_token(b, kMark));
    EXPECT_TRUE(s.has_token(c, 0));
    EXPECT_TRUE(s.has_token(c, kMark));
    EXPECT_FALSE(s.has_token(a, 1));
}

TEST(IfaceSolverTest, LoadReadsContentsOfEveryPointedMemory) {
    // メモリ0と1の内容のノードは、それぞれノード0と1
    Solver s(3);
    const uint32_t p = s.add_node();
    const uint32_t d = s.add_node();
    s.add_token(0, 2);      // メモリ0はメモリ2を指す値を持つ
    s.add_token(1, kMark);  // メモリ1は印を持つ
    // 読み出しの制約を先に置き、指し先は後から増える
    s.add_load(p, d);
    s.add_token(p, 0);
    s.solve();
    EXPECT_TRUE(s.has_token(d, 2));
    EXPECT_FALSE(s.has_token(d, kMark));
    s.add_token(p, 1);
    s.solve();
    EXPECT_TRUE(s.has_token(d, kMark));
}

TEST(IfaceSolverTest, StoreWritesIntoEveryPointedMemory) {
    Solver s(2);
    const uint32_t p = s.add_node();
    const uint32_t v = s.add_node();
    s.add_token(v, kMark);
    s.add_store(p, v);
    s.add_token(p, 0);
    s.add_token(p, 1);
    s.solve();
    EXPECT_TRUE(s.has_token(0, kMark));
    EXPECT_TRUE(s.has_token(1, kMark));
    EXPECT_FALSE(s.has_token(p, kMark));
}

TEST(IfaceSolverTest, RedirectedStoreGoesToTargetNodeInsteadOfContents) {
    Solver s(2);
    const uint32_t outside = s.add_node();
    s.redirect_store(0, outside);
    const uint32_t p = s.add_node();
    const uint32_t v = s.add_node();
    s.add_token(v, kMark);
    s.add_token(p, 0);
    s.add_token(p, 1);
    s.add_store(p, v);
    s.solve();
    EXPECT_TRUE(s.has_token(outside, kMark));
    EXPECT_FALSE(s.has_token(0, kMark));
    // 付け替えていないメモリは、内容のノードへ格納する
    EXPECT_TRUE(s.has_token(1, kMark));
}

TEST(IfaceSolverTest, ClosureCollectsEveryMemoryReachableThroughPointers) {
    Solver s(4);
    const uint32_t n = s.add_node();
    s.add_closure(n);
    s.add_token(0, 1);  // メモリ0 → メモリ1
    s.add_token(1, 2);  // メモリ1 → メモリ2
    s.add_token(3, kMark);
    s.add_token(n, 0);
    s.solve();
    EXPECT_TRUE(s.has_token(n, 0));
    EXPECT_TRUE(s.has_token(n, 1));
    EXPECT_TRUE(s.has_token(n, 2));
    // 辿れないメモリは含まない
    EXPECT_FALSE(s.has_token(n, 3));
    EXPECT_FALSE(s.has_token(n, kMark));
}

TEST(IfaceSolverTest, UnifyMergesContentsOfPointedMemoriesWithTheNode) {
    Solver s(3);
    const uint32_t n = s.add_node();
    s.add_token(n, 0);
    s.add_token(n, 1);
    s.add_unify(n);
    s.add_token(0, kMark);
    s.solve();
    EXPECT_EQ(s.find(n), s.find(0));
    EXPECT_EQ(s.find(n), s.find(1));
    EXPECT_NE(s.find(n), s.find(2));
    // 併合したノードは、どれから引いても同じ集合を持つ
    EXPECT_TRUE(s.has_token(1, kMark));
    EXPECT_TRUE(s.has_token(n, kMark));
}

TEST(IfaceSolverTest, UnifyOnlyReadsContentsOfRedirectedMemory) {
    Solver s(2);
    const uint32_t outside = s.add_node();
    s.redirect_store(0, outside);
    const uint32_t n = s.add_node();
    s.add_token(n, 0);
    s.add_unify(n);
    s.add_token(0, kMark);
    s.solve();
    EXPECT_NE(s.find(n), s.find(0));
    EXPECT_TRUE(s.has_token(n, kMark));
    // 関数の中の値は、関数の外のメモリの内容へ逆流しない
    s.add_token(n, 1);
    s.solve();
    EXPECT_FALSE(s.has_token(0, 1));
}

TEST(IfaceSolverTest, MergedNodeKeepsConstraintsOfAbsorbedNode) {
    Solver s(3);
    const uint32_t n = s.add_node();
    const uint32_t d = s.add_node();
    // メモリ0の内容のノードに読み出しの制約を置いてから、nと併合する
    s.add_load(0, d);
    s.add_token(n, 0);
    s.add_unify(n);
    s.solve();
    ASSERT_EQ(s.find(n), s.find(0));
    // 併合した後で指し先が増えても、吸収された側の制約が働く
    s.add_token(2, kMark);
    s.add_token(n, 2);
    s.solve();
    EXPECT_TRUE(s.has_token(d, kMark));
}

TEST(IfaceSolverTest, CyclesReachFixedPoint) {
    Solver s(1);
    const uint32_t a = s.add_node();
    const uint32_t b = s.add_node();
    const uint32_t c = s.add_node();
    s.add_edge(a, b);
    s.add_edge(b, c);
    s.add_edge(c, a);
    s.add_token(b, 0);
    s.add_token(c, kMark);
    s.solve();
    for (uint32_t node : {a, b, c}) {
        EXPECT_TRUE(s.has_token(node, 0));
        EXPECT_TRUE(s.has_token(node, kMark));
        EXPECT_EQ(s.tokens(node).size(), 2u);
    }
}

TEST(IfaceTokenSetTest, KeepsInsertionOrderAndMembershipAcrossIndexThreshold) {
    TokenSet set;
    EXPECT_TRUE(set.empty());
    for (uint32_t i = 0; i < 40; ++i) {
        EXPECT_TRUE(set.insert(39 - i));
    }
    for (uint32_t i = 0; i < 40; ++i) {
        EXPECT_FALSE(set.insert(i));
        EXPECT_TRUE(set.contains(i));
        EXPECT_EQ(set.items()[i], 39 - i);
    }
    EXPECT_FALSE(set.contains(40));
    EXPECT_EQ(set.size(), 40u);
}

}  // namespace
