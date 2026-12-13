// ============================================================
// internal/codegen/js/emitter.hpp の単体テスト
// JSEmitter::emitLines が行頭の半角スペースを相対インデントとしてインデント幅に換算し、空行を改行だけで出力することを検証する
// 既定のインデント幅4では、同じ行をemitLineで1行ずつ出力した結果とバイト単位で一致することも検証する
// ============================================================

#include "internal/codegen/js/emitter.hpp"

#include <cstddef>
#include <gtest/gtest.h>
#include <initializer_list>
#include <string>
#include <string_view>
#include <vector>

using cm::codegen::js::JSEmitter;

namespace {

// インデントをlevel段だけ深くする
void indentTo(JSEmitter& emitter, int level) {
    for (int i = 0; i < level; ++i) {
        emitter.increaseIndent();
    }
}

// 同じ行の並びを既定のインデント幅4のemitLineで1行ずつ出力した結果を返す（emitLinesの出力と比べる基準）
template <typename Lines>
std::string emitLineByLine(const Lines& lines, int level) {
    JSEmitter emitter;
    indentTo(emitter, level);
    for (const auto& line : lines) {
        emitter.emitLine(std::string(line));
    }
    return emitter.getCode();
}

// 行頭スペースが0〜13個の行に空行を挟んだ行の並びを作る（4つ単位の段数と端数の組み合わせを一通り含む）
std::vector<std::string> linesWithLeadingSpaces() {
    std::vector<std::string> lines;
    for (std::size_t spaces = 0; spaces <= 13; ++spaces) {
        lines.push_back(std::string(spaces, ' ') + "v" + std::to_string(spaces) + " = a  +  b;");
        if (spaces % 4 == 3) {
            lines.push_back("");
        }
    }
    return lines;
}

}  // namespace

// ------------------------------------------------------------
// 相対インデントの出力
// ------------------------------------------------------------
TEST(JSEmitterEmitLines, RelativeIndentAtTopLevel) {
    JSEmitter emitter;
    emitter.emitLines({
        "function f(v) {",
        "    if (v) {",
        "        return 1;",
        "    }",
        "    return 0;",
        "}",
    });
    EXPECT_EQ(emitter.getCode(),
              "function f(v) {\n"
              "    if (v) {\n"
              "        return 1;\n"
              "    }\n"
              "    return 0;\n"
              "}\n");
}

TEST(JSEmitterEmitLines, RelativeIndentAddsToCurrentLevel) {
    JSEmitter emitter;
    indentTo(emitter, 2);
    emitter.emitLines({
        "for (const x of xs) {",
        "    if (x) {",
        "        f(x);",
        "    }",
        "}",
    });
    EXPECT_EQ(emitter.getCode(),
              "        for (const x of xs) {\n"
              "            if (x) {\n"
              "                f(x);\n"
              "            }\n"
              "        }\n");
}

// ------------------------------------------------------------
// インデント幅4ではemitLineの1行ずつの出力とバイト単位で一致する
// ------------------------------------------------------------
TEST(JSEmitterEmitLines, InitializerListMatchesEmitLineWithDefaultWidth) {
    // 段数と端数の組み合わせに加え、行の途中と行末の空白やタブを含む行と、空行として扱わないタブだけの行も並べる
    const std::initializer_list<std::string_view> lines = {
        "v0;",
        " v1;",
        "  v2;",
        "   v3;",
        "",
        "    v4;",
        "     v5;",
        "      v6;",
        "       v7;",
        "",
        "        v8;",
        "         v9;",
        "          v10;",
        "           v11;",
        "",
        "            v12;",
        "             v13;",
        "    a  =  b;  ",
        "  \tc;",
        "\t",
        "",
    };
    for (int level = 0; level <= 3; ++level) {
        JSEmitter emitter;
        indentTo(emitter, level);
        emitter.emitLines(lines);
        EXPECT_EQ(emitter.getCode(), emitLineByLine(lines, level)) << "indent level: " << level;
    }
}

TEST(JSEmitterEmitLines, VectorMatchesEmitLineWithDefaultWidth) {
    const std::vector<std::string> lines = linesWithLeadingSpaces();
    for (int level = 0; level <= 3; ++level) {
        JSEmitter emitter;
        indentTo(emitter, level);
        emitter.emitLines(lines);
        EXPECT_EQ(emitter.getCode(), emitLineByLine(lines, level)) << "indent level: " << level;
    }
}

// ------------------------------------------------------------
// インデント幅への換算
// ------------------------------------------------------------
TEST(JSEmitterEmitLines, ConvertsRelativeIndentToEmitterWidth) {
    // 行頭スペース4つは幅2の1段（スペース2つ）に換算され、4つに満たない端数のスペースはそのまま残る
    JSEmitter top(2);
    top.emitLines({
        "a",
        "    b",
        "      c",
        "        d",
        "   e",
    });
    EXPECT_EQ(top.getCode(),
              "a\n"
              "  b\n"
              "    c\n"
              "    d\n"
              "   e\n");

    // 現在のインデントも幅2で数え、相対インデントの段数に加える
    JSEmitter nested(2);
    indentTo(nested, 1);
    nested.emitLines({
        "f",
        "    g",
        "     h",
    });
    EXPECT_EQ(nested.getCode(),
              "  f\n"
              "    g\n"
              "     h\n");
}

// ------------------------------------------------------------
// 空行の扱い
// ------------------------------------------------------------
TEST(JSEmitterEmitLines, BlankLinesEmitOnlyNewline) {
    // 空文字列の行と半角スペースだけの行は、インデント中でも行末に空白を残さず改行だけになる
    JSEmitter emitter;
    indentTo(emitter, 2);
    emitter.emitLines({"{", "", " ", "    ", "         ", "}"});
    EXPECT_EQ(emitter.getCode(),
              "        {\n"
              "\n"
              "\n"
              "\n"
              "\n"
              "        }\n");

    // 実行時に組み立てた行の並びでも同じ扱いになる
    JSEmitter from_vector(2);
    indentTo(from_vector, 1);
    from_vector.emitLines(std::vector<std::string>{"", "  ", "    x;", "      "});
    EXPECT_EQ(from_vector.getCode(),
              "\n"
              "\n"
              "    x;\n"
              "\n");
}

// ------------------------------------------------------------
// 2つのオーバーロードの一致
// ------------------------------------------------------------
TEST(JSEmitterEmitLines, VectorMatchesInitializerList) {
    const std::initializer_list<std::string_view> literal = {
        "function g() {", "    if (x) {", "      y();", "    }", "", "  ", "        z();", "}",
    };
    const std::vector<std::string> runtime(literal.begin(), literal.end());
    for (int width : {2, 4}) {
        for (int level = 0; level <= 2; ++level) {
            JSEmitter from_list(width);
            indentTo(from_list, level);
            from_list.emitLines(literal);

            JSEmitter from_vector(width);
            indentTo(from_vector, level);
            from_vector.emitLines(runtime);

            EXPECT_EQ(from_vector.getCode(), from_list.getCode())
                << "width: " << width << ", indent level: " << level;
        }
    }
}

// ------------------------------------------------------------
// 文字列連結で作った一時オブジェクト
// ------------------------------------------------------------
TEST(JSEmitterEmitLines, AcceptsConcatenatedTemporaries) {
    // 波括弧の並びはstring_viewのinitializer_list版が受け取り、各要素が指す一時オブジェクトは呼び出しの終わりまで生存する
    // 一時オブジェクトがヒープに確保されるよう、短い文字列の最適化に収まらない長さの名前を使う
    const std::string name = "veryLongHelperNameThatDoesNotFitInSmallStringBuffer";
    const std::string value = "computeDefaultValueForTheGeneratedHelperFunction()";
    JSEmitter emitter;
    indentTo(emitter, 1);
    emitter.emitLines({
        "function " + name + "() {",
        "    return " + value + ";",
        "}",
    });
    EXPECT_EQ(emitter.getCode(),
              "    function " + name + "() {\n" + "        return " + value + ";\n" + "    }\n");
}

// ------------------------------------------------------------
// インデントレベルを変えない
// ------------------------------------------------------------
TEST(JSEmitterEmitLines, KeepsIndentLevel) {
    JSEmitter emitter;
    indentTo(emitter, 1);
    emitter.emitLines({
        "if (x) {",
        "    y();",
        "}",
    });
    EXPECT_EQ(emitter.indentLevel(), 1);
    emitter.emitLines(std::vector<std::string>{"        deep();"});
    EXPECT_EQ(emitter.indentLevel(), 1);

    // 続くemitLineは元のインデントで出力される
    emitter.emitLine("z();");
    EXPECT_EQ(emitter.getCode(),
              "    if (x) {\n"
              "        y();\n"
              "    }\n"
              "            deep();\n"
              "    z();\n");
}

// ------------------------------------------------------------
// 行に含まれる改行と空の並び
// ------------------------------------------------------------
TEST(JSEmitterEmitLines, EmbeddedNewlineIsNotSplit) {
    // 行に含まれる改行はemitLineと同じく特別扱いせず、行頭スペースの換算は文字列の先頭にだけ効く
    JSEmitter by_lines;
    indentTo(by_lines, 1);
    by_lines.emitLines({"    a\n    b"});
    EXPECT_EQ(by_lines.getCode(), "        a\n    b\n");

    JSEmitter by_line;
    indentTo(by_line, 1);
    by_line.emitLine("    a\n    b");
    EXPECT_EQ(by_lines.getCode(), by_line.getCode());
}

TEST(JSEmitterEmitLines, EmptyInputEmitsNothing) {
    JSEmitter emitter;
    indentTo(emitter, 1);
    emitter.emitLines({});
    emitter.emitLines(std::vector<std::string>{});
    EXPECT_EQ(emitter.getCode(), "");
    EXPECT_EQ(emitter.indentLevel(), 1);
}
