// MIRのノード（nodes.hpp）の既定の初期化の単体テスト。
// 文と終端命令の位置（span）は、lowering中の文の位置で後から補うかどうかを is_empty で判定する。
// 初期化子が無いと位置が不定値になり、ヒープの再利用の仕方によって判定が変わる（macOSでは空、Linuxでは前の割り当ての値が残る）。
// 0以外のバイトで埋めた領域にノードを構築し、位置が空になることを確かめる

#include "internal/mir/nodes.hpp"

#include "internal/base/source/span.hpp"

#include <cstddef>
#include <gtest/gtest.h>
#include <new>

using namespace cm;
using namespace cm::mir;

namespace {

// 0以外の、位置ごとに違うバイトで埋めた領域に T を既定の初期化で構築して検査する（開始と終了が偶然同じ値にならないようにする）
template <typename T, typename Check>
void construct_over_garbage(Check check) {
    alignas(T) unsigned char buffer[sizeof(T)];
    for (size_t i = 0; i < sizeof(T); ++i) {
        buffer[i] = static_cast<unsigned char>(i * 37 + 1);
    }
    T* object = new (buffer) T;
    check(*object);
    object->~T();
}

}  // namespace

TEST(MirNodesTest, DefaultSpanIsEmpty) {
    construct_over_garbage<Span>([](const Span& span) {
        EXPECT_EQ(span.start, 0u);
        EXPECT_EQ(span.end, 0u);
    });
}

TEST(MirNodesTest, DefaultStatementHasEmptySpan) {
    construct_over_garbage<MirStatement>([](const MirStatement& stmt) {
        EXPECT_TRUE(stmt.span.is_empty());
        EXPECT_EQ(stmt.span.start, 0u);
    });
}

TEST(MirNodesTest, DefaultTerminatorHasEmptySpan) {
    construct_over_garbage<MirTerminator>([](const MirTerminator& term) {
        EXPECT_TRUE(term.span.is_empty());
        EXPECT_EQ(term.span.start, 0u);
    });
}
