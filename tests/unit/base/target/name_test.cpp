// コンパイルターゲットの名前の表（src/internal/base/target/name.hpp）の単体テスト。
// --target の別名の正規化と、条件（//! platform: と #[target(...)]）に書いた名前が一致するターゲットの集合を検証する

#include "internal/base/target/name.hpp"

#include <gtest/gtest.h>
#include <set>
#include <string>

namespace {

using cm::kAllTargets;
using cm::kBaremetalTargets;
using cm::kTargetNames;
using cm::parse_target_condition;
using cm::parse_target_name;
using cm::Target;
using cm::target_bit;
using cm::target_name;
using cm::TargetSet;

TEST(TargetNameTest, ParsesCanonicalNamesAndAliases) {
    EXPECT_EQ(parse_target_name("native"), Target::Native);
    EXPECT_EQ(parse_target_name("wasm"), Target::Wasm);
    EXPECT_EQ(parse_target_name("js"), Target::JS);
    EXPECT_EQ(parse_target_name("ts"), Target::TS);
    EXPECT_EQ(parse_target_name("web"), Target::Web);
    EXPECT_EQ(parse_target_name("sv"), Target::SV);
    EXPECT_EQ(parse_target_name("verilog"), Target::SV);
    EXPECT_EQ(parse_target_name("systemverilog"), Target::SV);
    EXPECT_EQ(parse_target_name("uefi"), Target::UEFI);
    EXPECT_EQ(parse_target_name("baremetal-arm"), Target::BaremetalArm);
    EXPECT_EQ(parse_target_name("bm"), Target::BaremetalArm);
    EXPECT_EQ(parse_target_name("baremetal-x86"), Target::BaremetalX86);
    // #828: bm-x86 は baremetal-x86 の別名（従来は絞り込みでnativeに縮退していた）
    EXPECT_EQ(parse_target_name("bm-x86"), Target::BaremetalX86);
}

TEST(TargetNameTest, ConditionOnlyAndUnknownNamesAreNotTargets) {
    // jit と baremetal は条件にだけ書ける名前で、--target には指定できない
    EXPECT_FALSE(parse_target_name("jit").has_value());
    EXPECT_FALSE(parse_target_name("baremetal").has_value());
    EXPECT_FALSE(parse_target_name("").has_value());
    EXPECT_FALSE(parse_target_name("svv").has_value());
    EXPECT_FALSE(parse_target_name("llvm").has_value());
    // 大文字小文字は区別する
    EXPECT_FALSE(parse_target_name("JS").has_value());
}

TEST(TargetNameTest, ConditionNamesMatchTheirTargets) {
    EXPECT_EQ(parse_target_condition("native"), target_bit(Target::Native));
    EXPECT_EQ(parse_target_condition("jit"), target_bit(Target::Native));
    EXPECT_EQ(parse_target_condition("wasm"), target_bit(Target::Wasm));
    EXPECT_EQ(parse_target_condition("web"), target_bit(Target::Web));
    EXPECT_EQ(parse_target_condition("uefi"), target_bit(Target::UEFI));
    // js と ts は同じ集合として扱う
    const TargetSet node_script = target_bit(Target::JS) | target_bit(Target::TS);
    EXPECT_EQ(parse_target_condition("js"), node_script);
    EXPECT_EQ(parse_target_condition("ts"), node_script);
    // SystemVerilogの3つの綴りは同じターゲット
    EXPECT_EQ(parse_target_condition("verilog"), target_bit(Target::SV));
    EXPECT_EQ(parse_target_condition("systemverilog"), target_bit(Target::SV));
}

TEST(TargetNameTest, BaremetalConditionNames) {
    // #807: baremetal と bm はベアメタルの全ターゲット、--target の綴りはそれぞれのターゲットに一致する
    EXPECT_EQ(parse_target_condition("baremetal"), kBaremetalTargets);
    EXPECT_EQ(parse_target_condition("bm"), kBaremetalTargets);
    EXPECT_EQ(parse_target_condition("baremetal-arm"), target_bit(Target::BaremetalArm));
    EXPECT_EQ(parse_target_condition("baremetal-x86"), target_bit(Target::BaremetalX86));
    EXPECT_EQ(parse_target_condition("bm-x86"), target_bit(Target::BaremetalX86));
    EXPECT_FALSE(parse_target_condition("x86").has_value());
}

TEST(TargetNameTest, EveryTargetNameAlsoMatchesItsTargetAsCondition) {
    // --target に書ける名前を条件に書くと、少なくともそのターゲットに一致する（表の不変条件）
    for (const auto& entry : kTargetNames) {
        ASSERT_NE(entry.condition, 0) << entry.name;
        EXPECT_EQ(entry.condition & ~kAllTargets, 0) << entry.name;
        if (entry.target) {
            EXPECT_NE(entry.condition & target_bit(*entry.target), 0) << entry.name;
        }
    }
}

TEST(TargetNameTest, CanonicalNamesRoundTrip) {
    // 正式な名前は --target に書けて、同じターゲットへ戻る（ヒントに並べる綴りが実在する）
    for (std::size_t i = 0; i < cm::kTargetCount; ++i) {
        const auto target = static_cast<Target>(i);
        const auto name = target_name(target);
        EXPECT_EQ(parse_target_name(name), target) << name;
    }
}

TEST(TargetNameTest, NamesAreUnique) {
    std::set<std::string> seen;
    for (const auto& entry : kTargetNames) {
        EXPECT_TRUE(seen.insert(std::string(entry.name)).second) << entry.name;
    }
}

TEST(TargetNameTest, JoinTargetNames) {
    EXPECT_EQ(cm::join_target_names(kBaremetalTargets, "--target="),
              "--target=baremetal-arm, --target=baremetal-x86");
    EXPECT_EQ(cm::join_target_names(target_bit(Target::JS) | target_bit(Target::TS)), "js, ts");
    EXPECT_EQ(cm::join_target_names(0), "");
}

TEST(TargetNameTest, ConditionNameListCoversAllNames) {
    const std::string list = cm::target_condition_name_list();
    for (const auto& entry : kTargetNames) {
        EXPECT_NE(list.find(std::string(entry.name)), std::string::npos) << entry.name;
    }
    EXPECT_EQ(list.rfind("native", 0), 0u);
}

}  // namespace
