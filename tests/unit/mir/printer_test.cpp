// MIRプリンター（printer.cpp）のグローバル変数の初期値のシリアライズの単体テスト。
// モジュール分割コンパイルのキャッシュキーは、データ領域へ出力される初期値の違いをこの文字列で見分ける。
// 値が違えば文字列も違い、値が同じなら文字列も同じになることを確かめる

#include "internal/mir/printer.hpp"

#include <gtest/gtest.h>
#include <memory>
#include <string>
#include <utility>
#include <vector>

using namespace cm;
using namespace cm::mir;

namespace {

using ConstantValue = decltype(MirConstant::value);

MirStaticInit scalar(ConstantValue value) {
    MirStaticInit init;
    init.kind = MirStaticInit::Kind::Scalar;
    init.constant.value = std::move(value);
    return init;
}

MirStaticInit aggregate(std::vector<MirStaticInit> elements) {
    MirStaticInit init;
    init.kind = MirStaticInit::Kind::Aggregate;
    init.elements = std::move(elements);
    return init;
}

std::string serialize_static(MirStaticInit init) {
    MirGlobalVar gv;
    gv.name = "g";
    gv.static_init = std::make_unique<MirStaticInit>(std::move(init));
    return MirPrinter::global_init_to_string(gv);
}

std::string serialize_scalar(ConstantValue value) {
    MirGlobalVar gv;
    gv.name = "g";
    gv.init_value = std::make_unique<MirConstant>();
    gv.init_value->value = std::move(value);
    return MirPrinter::global_init_to_string(gv);
}

// スカラの初期値は値ごとに異なる文字列になる
TEST(MirPrinterGlobalInitTest, ScalarValuesAreDistinguished) {
    EXPECT_NE(serialize_scalar(int64_t{10}), serialize_scalar(int64_t{20}));
    EXPECT_EQ(serialize_scalar(int64_t{10}), serialize_scalar(int64_t{10}));
    // 種類が違えば同じ数値でも区別する
    EXPECT_NE(serialize_scalar(int64_t{1}), serialize_scalar(true));
    EXPECT_NE(serialize_scalar(int64_t{65}), serialize_scalar('A'));
    // 浮動小数は既定の表示桁数で丸めない
    EXPECT_NE(serialize_scalar(1.0000001), serialize_scalar(1.0000002));
    EXPECT_NE(serialize_scalar(std::string("a")), serialize_scalar(std::string("b")));
}

// 静的な初期値は要素の値・並び・アドレスの参照先まで区別する
TEST(MirPrinterGlobalInitTest, StaticInitsAreDistinguished) {
    const auto table = [](int64_t first) {
        return aggregate({scalar(first), scalar(int64_t{2}), scalar(int64_t{3})});
    };
    EXPECT_EQ(serialize_static(table(1)), serialize_static(table(1)));
    EXPECT_NE(serialize_static(table(1)), serialize_static(table(5)));

    // 入れ子の境界を区別する（[[1],2] と [[1,2]]）
    EXPECT_NE(serialize_static(aggregate({aggregate({scalar(int64_t{1})}), scalar(int64_t{2})})),
              serialize_static(aggregate({aggregate({scalar(int64_t{1}), scalar(int64_t{2})})})));

    MirStaticInit a;
    a.kind = MirStaticInit::Kind::Address;
    a.global_name = "counter";
    MirStaticInit b = a;
    b.global_name = "other";
    EXPECT_NE(serialize_static(a), serialize_static(b));

    MirStaticInit zero;
    zero.kind = MirStaticInit::Kind::Zero;
    EXPECT_NE(serialize_static(zero), serialize_static(scalar(int64_t{0})));
}

// 実行時に初期化する変数と、初期値の無い変数を区別する
TEST(MirPrinterGlobalInitTest, RuntimeInitIsMarked) {
    MirGlobalVar plain;
    plain.name = "g";
    EXPECT_EQ(MirPrinter::global_init_to_string(plain), "");

    // 静的な初期値へ評価できなかった初期化式だけを持つ変数（実行時の初期化）
    auto literal = std::make_unique<hir::HirLiteral>();
    literal->value = int64_t{1};
    const hir::HirExpr expr(std::move(literal), hir::make_int());
    MirGlobalVar runtime;
    runtime.name = "g";
    runtime.init_expr = &expr;
    EXPECT_TRUE(runtime.needs_runtime_init());
    EXPECT_NE(MirPrinter::global_init_to_string(runtime), MirPrinter::global_init_to_string(plain));
}

}  // namespace
