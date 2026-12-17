// //! platform: と #[target(...)] の条件判定（src/internal/base/target/condition.hpp）の単体テスト。
// #807（ベアメタルの //! platform: の値が --target と噛み合わない）と #828（#[target] が別名でnativeに縮退する）の判定表を固定する

#include "internal/base/target/condition.hpp"

#include <gtest/gtest.h>
#include <optional>
#include <string>
#include <vector>

namespace {

using cm::find_unknown_platform_name;
using cm::join_target_names;
using cm::parse_target_name;
using cm::platform_directive_lists;
using cm::platform_directive_matches;
using cm::platform_directive_targets;
using cm::Target;
using cm::target_attribute_matches;

// --target の綴りで現在のターゲットを決めて判定する（名前の表に無い --target は、ドライバが判定より先に未知のターゲットとして診断する）
bool directive_ok(const std::string& directive, const std::string& target_option) {
    const std::optional<Target> current = parse_target_name(target_option);
    EXPECT_TRUE(current.has_value()) << target_option;
    return current && platform_directive_matches(directive, *current);
}

TEST(PlatformDirectiveTest, EmptyDirectiveAlwaysMatches) {
    for (std::size_t i = 0; i < cm::kTargetCount; ++i) {
        EXPECT_TRUE(platform_directive_matches("", static_cast<Target>(i))) << i;
    }
}

TEST(PlatformDirectiveTest, BaremetalMatrix) {
    // #807: ベアメタルの各ターゲットに一致する値があり、--target の綴りがそのまま書ける
    const std::vector<std::string> arm = {"bm", "baremetal-arm"};
    const std::vector<std::string> x86 = {"bm-x86", "baremetal-x86"};
    for (const auto& t : arm) {
        EXPECT_TRUE(directive_ok("baremetal", t)) << t;
        EXPECT_TRUE(directive_ok("bm", t)) << t;
        EXPECT_TRUE(directive_ok("baremetal-arm", t)) << t;
        EXPECT_FALSE(directive_ok("baremetal-x86", t)) << t;
        EXPECT_FALSE(directive_ok("bm-x86", t)) << t;
        EXPECT_FALSE(directive_ok("uefi", t)) << t;
    }
    for (const auto& t : x86) {
        EXPECT_TRUE(directive_ok("baremetal", t)) << t;
        EXPECT_TRUE(directive_ok("bm", t)) << t;
        EXPECT_TRUE(directive_ok("baremetal-x86", t)) << t;
        EXPECT_TRUE(directive_ok("bm-x86", t)) << t;
        EXPECT_FALSE(directive_ok("baremetal-arm", t)) << t;
        EXPECT_FALSE(directive_ok("uefi", t)) << t;
    }
    // uefi はベアメタルの名前に一致しない（条件付きコンパイルの __BAREMETAL__ とは別の区分）
    for (const std::string directive : {"baremetal", "bm", "baremetal-arm", "baremetal-x86"}) {
        EXPECT_FALSE(directive_ok(directive, "uefi")) << directive;
        EXPECT_FALSE(directive_ok(directive, "native")) << directive;
    }
    EXPECT_TRUE(directive_ok("uefi", "uefi"));
    // 否定形も同じ集合で判定するので、!baremetal と !bm はベアメタルの全ターゲットを除く
    for (const std::string directive : {"!baremetal", "!bm"}) {
        for (const std::string t : {"bm", "baremetal-arm", "bm-x86", "baremetal-x86"}) {
            EXPECT_FALSE(directive_ok(directive, t)) << directive << " " << t;
        }
        EXPECT_TRUE(directive_ok(directive, "uefi")) << directive;
        EXPECT_TRUE(directive_ok(directive, "native")) << directive;
    }
}

TEST(PlatformDirectiveTest, JitIsNative) {
    // cm run と cm test はnativeとして判定するので、jit と native は同じ意味
    EXPECT_TRUE(platform_directive_matches("jit", Target::Native));
    EXPECT_TRUE(platform_directive_matches("native", Target::Native));
    EXPECT_FALSE(platform_directive_matches("!jit", Target::Native));
    EXPECT_FALSE(platform_directive_matches("jit", Target::JS));
}

TEST(PlatformDirectiveTest, ScriptTargets) {
    // js と ts は互いに一致し、web には一致しない（従来の //! platform: の判定と同じ）
    EXPECT_TRUE(directive_ok("js", "ts"));
    EXPECT_TRUE(directive_ok("ts", "js"));
    EXPECT_FALSE(directive_ok("js", "web"));
    EXPECT_FALSE(directive_ok("web", "js"));
    EXPECT_TRUE(directive_ok("js|web", "web"));
    // 否定形も同じ集合で判定する（!js は ts も、!ts は js も除く）
    EXPECT_FALSE(directive_ok("!js", "ts"));
    EXPECT_FALSE(directive_ok("!ts", "js"));
    EXPECT_FALSE(directive_ok("!wasm|js|sv", "ts"));
    EXPECT_TRUE(directive_ok("!wasm|js|sv", "native"));
    EXPECT_TRUE(directive_ok("!js", "web"));
}

TEST(PlatformDirectiveTest, SystemVerilogSpellings) {
    EXPECT_TRUE(directive_ok("sv", "verilog"));
    EXPECT_TRUE(directive_ok("systemverilog", "sv"));
    EXPECT_FALSE(directive_ok("!sv", "systemverilog"));
    EXPECT_FALSE(directive_ok("!sv", "verilog"));
}

TEST(PlatformDirectiveTest, ListsTargetOnlyInPositiveForm) {
    // cm test のSVフローは、SVの名前を列挙した否定形でないディレクティブだけで選ぶ
    EXPECT_TRUE(platform_directive_lists("sv", Target::SV));
    EXPECT_TRUE(platform_directive_lists("verilog", Target::SV));
    EXPECT_TRUE(platform_directive_lists("js|systemverilog", Target::SV));
    // 否定形の !js|sv は js・ts・sv 以外を表すので、sv を書いていても列挙していない
    EXPECT_FALSE(platform_directive_lists("!js|sv", Target::SV));
    EXPECT_FALSE(platform_directive_lists("!sv", Target::SV));
    // SVを許す否定形（!js）や、ディレクティブが無いときもSVを列挙していない
    EXPECT_FALSE(platform_directive_lists("!js", Target::SV));
    EXPECT_FALSE(platform_directive_lists("", Target::SV));
    EXPECT_FALSE(platform_directive_lists("native|js", Target::SV));
}

TEST(PlatformDirectiveTest, FindsUnknownNames) {
    EXPECT_EQ(find_unknown_platform_name("svv"), "svv");
    EXPECT_EQ(find_unknown_platform_name("!js|llvm"), "llvm");
    EXPECT_EQ(find_unknown_platform_name("native|bm-x86|baremetal"), std::nullopt);
    EXPECT_EQ(find_unknown_platform_name("!wasm|js|sv"), std::nullopt);
    // 前後の空白は区切りとして扱わない（"js " は未知の名前）
    EXPECT_EQ(find_unknown_platform_name("js |web"), "js ");
}

TEST(PlatformDirectiveTest, HintListsRealTargets) {
    // #807: 不一致のヒントは実在する --target の値を並べる（--target=baremetal のような存在しない値を出さない）
    EXPECT_EQ(join_target_names(platform_directive_targets("baremetal"), "--target="),
              "--target=baremetal-arm, --target=baremetal-x86");
    EXPECT_EQ(join_target_names(platform_directive_targets("bm-x86"), "--target="),
              "--target=baremetal-x86");
    EXPECT_EQ(join_target_names(platform_directive_targets("jit"), "--target="), "--target=native");
    EXPECT_EQ(join_target_names(platform_directive_targets("ts"), "--target="),
              "--target=js, --target=ts");
    EXPECT_EQ(join_target_names(platform_directive_targets("!native|wasm|js|web|sv|uefi|bm")), "");
}

TEST(TargetAttributeTest, AliasesSelectTheSameDeclarations) {
    // #828: --target=bm-x86 は --target=baremetal-x86 と同じ宣言を選ぶ
    for (const std::string option : {"baremetal-x86", "bm-x86", "baremetal-arm", "bm"}) {
        const Target current = *parse_target_name(option);
        EXPECT_TRUE(target_attribute_matches("bm", current)) << option;
        EXPECT_TRUE(target_attribute_matches("baremetal", current)) << option;
        EXPECT_FALSE(target_attribute_matches("native", current)) << option;
        EXPECT_FALSE(target_attribute_matches("uefi", current)) << option;
    }
    EXPECT_TRUE(target_attribute_matches("bm-x86", Target::BaremetalX86));
    EXPECT_TRUE(target_attribute_matches("baremetal-x86", Target::BaremetalX86));
}

TEST(TargetAttributeTest, BaremetalNamesDoNotDistinguishArchitectures) {
    // 従来の #[target] の仕様どおり、ベアメタルの名前はARMとx86を区別しない（区別するかどうかは #874 で扱う）
    EXPECT_TRUE(target_attribute_matches("baremetal-arm", Target::BaremetalX86));
    EXPECT_TRUE(target_attribute_matches("baremetal-x86", Target::BaremetalArm));
}

TEST(TargetAttributeTest, ScriptTargets) {
    // #828: ts は js と同じ宣言を選び、js と ts の宣言は web でも選ばれる
    for (const Target current : {Target::JS, Target::TS, Target::Web}) {
        EXPECT_TRUE(target_attribute_matches("js", current));
        EXPECT_TRUE(target_attribute_matches("ts", current));
        EXPECT_FALSE(target_attribute_matches("native", current));
    }
    EXPECT_TRUE(target_attribute_matches("web", Target::Web));
    EXPECT_FALSE(target_attribute_matches("web", Target::JS));
    EXPECT_FALSE(target_attribute_matches("web", Target::TS));
    EXPECT_FALSE(target_attribute_matches("js", Target::Native));
}

TEST(TargetAttributeTest, UnknownNamesFallBackToNative) {
    // 未知の名前は従来どおりnativeとみなす（型検査が未知の名前として警告する）
    EXPECT_TRUE(target_attribute_matches("foo", Target::Native));
    EXPECT_FALSE(target_attribute_matches("foo", Target::JS));
    EXPECT_TRUE(target_attribute_matches("jit", Target::Native));
    EXPECT_TRUE(target_attribute_matches("verilog", Target::SV));
}

}  // namespace
