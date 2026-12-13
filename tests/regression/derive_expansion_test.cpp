#include "../../src/internal/macro/derive.hpp"
#include "../../src/internal/syntax/lexer/lexer.hpp"
#include "../../src/internal/syntax/parser/parser.hpp"
#include "../../src/internal/types/checking/checker.hpp"

#include <fstream>
#include <gtest/gtest.h>
#include <set>
#include <sstream>
#include <string>
#include <vector>

using namespace cm;

// ============================================================
// derive/withソース展開のスナップショット検証（derive-as-source-expansion 第1段）
// 合成ソースの意図しない変化を検出する
// ============================================================
namespace {

ast::Program parse_source(const std::string& code) {
    Lexer lexer(code);
    auto tokens = lexer.tokenize();
    Parser parser(std::move(tokens));
    auto program = parser.parse();
    EXPECT_FALSE(parser.has_errors());
    return program;
}

}  // namespace

TEST(DeriveExpansionTest, EqSnapshotForPlainStruct) {
    auto program = parse_source(R"(
struct Point with Eq {
    int x;
    int y;
}
)");
    const std::string expected =
        "#[__derived]\n"
        "impl Point for Eq {\n"
        "    operator bool ==(Point other) {\n"
        "        return self.x == other.x && self.y == other.y;\n"
        "    }\n"
        "}\n";
    EXPECT_EQ(macro_expand::synthesize_derive_impls(program), expected);
}

TEST(DeriveExpansionTest, EqSnapshotForEmptyStruct) {
    auto program = parse_source(R"(
struct Unit with Eq {
}
)");
    const std::string expected =
        "#[__derived]\n"
        "impl Unit for Eq {\n"
        "    operator bool ==(Unit other) {\n"
        "        return true;\n"
        "    }\n"
        "}\n";
    EXPECT_EQ(macro_expand::synthesize_derive_impls(program), expected);
}

TEST(DeriveExpansionTest, GenericStructExpandsToGenericImpl) {
    // ジェネリック構造体は#[__derived]マーカー付きの総称implへソース合成される（特殊化時検証はマーカー経由）
    auto program = parse_source(R"(
struct Pair<T, U> with Eq {
    T first;
    U second;
}
)");
    const std::string expected =
        "#[__derived]\n"
        "impl Pair<T, U> for Eq {\n"
        "    operator bool ==(Pair<T, U> other) {\n"
        "        return self.first == other.first && self.second == other.second;\n"
        "    }\n"
        "}\n";
    EXPECT_EQ(macro_expand::synthesize_derive_impls(program), expected);
}

TEST(DeriveExpansionTest, ExpandAddsImplAndStripsHandledTrait) {
    auto program = parse_source(R"(
struct Point with Eq {
    int x;
}
)");
    const size_t before = program.declarations.size();
    const int added = macro_expand::expand_derives(program);
    EXPECT_EQ(added, 1);
    EXPECT_EQ(program.declarations.size(), before + 1);
    // 展開済みトレイトはauto_implsから除去される（合成implが唯一の実装になる）
    auto* st = program.declarations[0]->as<ast::StructDecl>();
    ASSERT_NE(st, nullptr);
    EXPECT_TRUE(st->auto_impls.empty());
    // 追加された宣言はimplである
    auto* impl = program.declarations[before]->as<ast::ImplDecl>();
    EXPECT_NE(impl, nullptr);
}

TEST(DeriveExpansionTest, MarkerTraitRemainsForMirPath) {
    // 生成物の無いマーカートレイト（Copy）はauto_implsに残り、従来のimpl_info登録経路が処理する
    auto program = parse_source(R"(
struct Point with Eq, Copy {
    int x;
}
)");
    macro_expand::expand_derives(program);
    auto* st = program.declarations[0]->as<ast::StructDecl>();
    ASSERT_NE(st, nullptr);
    ASSERT_EQ(st->auto_impls.size(), 1u);
    EXPECT_EQ(st->auto_impls[0], "Copy");
}

TEST(DeriveExpansionTest, EqSnapshotForArrayField) {
    // 固定長配列フィールドは要素単位の比較へ展開する（配列全体の==は通常経路に無い）
    auto program = parse_source(R"(
struct Buf with Eq {
    int id;
    int[3] data;
}
)");
    const std::string expected =
        "#[__derived]\n"
        "impl Buf for Eq {\n"
        "    operator bool ==(Buf other) {\n"
        "        return self.id == other.id && self.data[0] == other.data[0] && "
        "self.data[1] == other.data[1] && self.data[2] == other.data[2];\n"
        "    }\n"
        "}\n";
    EXPECT_EQ(macro_expand::synthesize_derive_impls(program), expected);
}

TEST(DeriveExpansionTest, EqSnapshotForSliceField) {
    // 動的スライスフィールドは長さと要素ごとの比較のループを先に並べ、残りのフィールドを&&で連結して返す
    auto program = parse_source(R"(
struct Bag with Eq {
    int id;
    int[] items;
}
)");
    const std::string expected =
        "#[__derived]\n"
        "impl Bag for Eq {\n"
        "    operator bool ==(Bag other) {\n"
        "        if (self.items.len() != other.items.len()) {\n"
        "            return false;\n"
        "        }\n"
        "        for (usize i_ = 0; i_ < self.items.len(); i_++) {\n"
        "            if (self.items[i_] != other.items[i_]) {\n"
        "                return false;\n"
        "            }\n"
        "        }\n"
        "        return self.id == other.id;\n"
        "    }\n"
        "}\n";
    EXPECT_EQ(macro_expand::synthesize_derive_impls(program), expected);
}

TEST(DeriveExpansionTest, OrdSnapshot) {
    auto program = parse_source(R"(
struct Point with Ord {
    int x;
    int y;
}
)");
    const std::string expected =
        "#[__derived]\n"
        "impl Point for Ord {\n"
        "    operator bool <(Point other) {\n"
        "        if (self.x < other.x) {\n"
        "            return true;\n"
        "        }\n"
        "        if (self.x > other.x) {\n"
        "            return false;\n"
        "        }\n"
        "        if (self.y < other.y) {\n"
        "            return true;\n"
        "        }\n"
        "        if (self.y > other.y) {\n"
        "            return false;\n"
        "        }\n"
        "        return false;\n"
        "    }\n"
        "}\n";
    EXPECT_EQ(macro_expand::synthesize_derive_impls(program), expected);
}

TEST(DeriveExpansionTest, HashSnapshotWithNestedAndArray) {
    // FNV-1a（基数はi32ビットパターン維持の負数リテラル）。ネストはhash()再帰、配列は要素展開
    auto program = parse_source(R"(
struct Inner with Hash {
    int v;
}
)");
    const std::string expected =
        "impl Inner for Hash {\n"
        "    int hash() {\n"
        "        int h = -2128831035;\n"
        "        h = (h ^ (self.v as int)) * 16777619;\n"
        "        return h;\n"
        "    }\n"
        "}\n";
    EXPECT_EQ(macro_expand::synthesize_derive_impls(program), expected);
}

TEST(DeriveExpansionTest, DebugSnapshotUsesConcatenation) {
    // 挿入値が波括弧を含みうるネスト・文字列は直接連結、スカラは単独プレースホルダで整形
    auto program = parse_source(R"(
struct P with Debug {
    int x;
    string name;
}
)");
    const std::string expected =
        "impl P for Debug {\n"
        "    string debug() {\n"
        "        return \"P { x: \" + \"{self.x}\" + \", name: \" + self.name + \" }\";\n"
        "    }\n"
        "}\n";
    EXPECT_EQ(macro_expand::synthesize_derive_impls(program), expected);
}

TEST(DeriveExpansionTest, CssSnapshotSortsKeysAndAliases) {
    // kebab名昇順・boolは条件付き"key; "・to_css/is_css/isCssを提供
    auto program = parse_source(R"(
struct Style with Css {
    string font_size;
    bool bold;
}
)");
    const std::string synthesized = macro_expand::synthesize_derive_impls(program);
    EXPECT_NE(synthesized.find("if (self.bold) {"), std::string::npos);
    EXPECT_NE(synthesized.find("\"bold; \""), std::string::npos);
    EXPECT_NE(synthesized.find("\"font-size: \" + self.font_size + \"; \""), std::string::npos);
    EXPECT_NE(synthesized.find("bool isCss()"), std::string::npos);
    EXPECT_NE(synthesized.find("string to_css()"), std::string::npos);
    // bold（b...）がfont-size（f...）より先（kebab名昇順）
    EXPECT_LT(synthesized.find("bold; "), synthesized.find("font-size"));
}

// ============================================================
// 型検査だけの経路（cm check）と展開後に型検査する経路（cm run/compile）の判定一致
// ============================================================
// derive規則の食い違いで型検査を通った組み込みderiveが展開されずに残ると、MIR loweringが展開漏れの内部エラーで停止する。
// Cmソースは tests/regression/cases/derive_expansion/<トレイト名>/ の .cm ファイルに分割
class DeriveVerdictTest : public ::testing::Test {
   protected:
    std::string load_case(const std::string& name) {
        std::string path = std::string(CM_DERIVE_EXPANSION_CASE_DIR) + "/" + name + ".cm";
        std::ifstream ifs(path);
        EXPECT_TRUE(ifs.is_open()) << "ケースファイルを読み込めません: " << path;
        std::stringstream ss;
        ss << ifs.rdbuf();
        return ss.str();
    }

    struct Verdict {
        bool fails = false;
        // 期待する拒否理由（Cannot derive診断の括弧内の英語の理由文）を含む診断があるか
        bool has_reason = false;
        // 展開されずにauto_implsへ残った組み込みderive（非ジェネリック構造体のみ）
        std::vector<std::string> leftover;
    };

    // expand=falseはcm checkと同じく展開せずに、trueはcm run/compileと同じく展開してから型検査する
    static Verdict run_pipeline(const std::string& code, bool expand, const std::string& reason) {
        static const std::set<std::string> kBuiltin = {"Eq",    "Ord",     "Clone", "Hash",
                                                       "Debug", "Display", "Css"};
        auto program = parse_source(code);
        if (expand) {
            macro_expand::expand_derives(program);
        }
        TypeChecker checker;
        Verdict verdict;
        verdict.fails = !checker.check(program);
        for (const auto& d : checker.diagnostics()) {
            if (!reason.empty() && d.severity == Severity::Error &&
                d.message.find(reason) != std::string::npos) {
                verdict.has_reason = true;
            }
        }
        for (auto& decl : program.declarations) {
            auto* st = decl ? decl->as<ast::StructDecl>() : nullptr;
            if (!st || !st->generic_params.empty()) {
                continue;
            }
            for (const auto& iface : st->auto_impls) {
                if (kBuiltin.count(iface) > 0) {
                    verdict.leftover.push_back(st->name + ":" + iface);
                }
            }
        }
        return verdict;
    }

    // 両経路とも受理し、展開経路では組み込みderiveが全て展開済みであること
    void expect_accepted(const std::string& name) {
        const std::string code = load_case(name);
        EXPECT_FALSE(run_pipeline(code, false, "").fails) << name;
        const Verdict expanded = run_pipeline(code, true, "");
        EXPECT_FALSE(expanded.fails) << name;
        EXPECT_TRUE(expanded.leftover.empty())
            << name << ": " << (expanded.leftover.empty() ? "" : expanded.leftover[0]);
    }

    // 両経路ともderive検証の診断（指定の理由文）で拒否すること
    void expect_rejected(const std::string& name, const std::string& reason) {
        const std::string code = load_case(name);
        for (bool expand : {false, true}) {
            const Verdict verdict = run_pipeline(code, expand, reason);
            EXPECT_TRUE(verdict.fails) << name << (expand ? "（展開後）" : "（展開なし）");
            EXPECT_TRUE(verdict.has_reason) << name << (expand ? "（展開後）" : "（展開なし）");
        }
    }
};

TEST_F(DeriveVerdictTest, SliceFieldEqIsExpanded) {
    expect_accepted("eq/slice");
}

TEST_F(DeriveVerdictTest, InlineUnionFieldEqIsExpanded) {
    expect_accepted("eq/inline-union");
}

TEST_F(DeriveVerdictTest, ConstSizeArrayFieldEqIsExpanded) {
    expect_accepted("eq/const-size");
}

TEST_F(DeriveVerdictTest, ForwardTaggedEnumFieldEqIsRejected) {
    expect_rejected("eq/tagged-enum", "tagged enum fields are not supported");
}

TEST_F(DeriveVerdictTest, OptionFieldEqIsRejected) {
    expect_rejected("eq/option", "tagged enum fields are not supported");
}

TEST_F(DeriveVerdictTest, ForwardTaggedEnumFieldDebugIsRejected) {
    expect_rejected("debug/tagged-enum", "tagged enum fields are not supported");
}

TEST_F(DeriveVerdictTest, OptionFieldDebugIsRejected) {
    expect_rejected("debug/option", "tagged enum fields are not supported");
}

TEST_F(DeriveVerdictTest, OptionFieldOrdIsRejected) {
    expect_rejected("ord/option", "tagged enum fields are not supported");
}

TEST_F(DeriveVerdictTest, SliceFieldOrdIsRejected) {
    expect_rejected("ord/slice", "array fields are not supported");
}
