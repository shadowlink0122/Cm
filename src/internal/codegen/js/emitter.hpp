#pragma once

#include <initializer_list>
#include <sstream>
#include <string>
#include <string_view>
#include <vector>

namespace cm::codegen::js {

// JavaScript出力用のエミッター
class JSEmitter {
   public:
    explicit JSEmitter(int indentSpaces = 4) : indent_spaces_(indentSpaces) {}

    // 出力ストリームを取得
    std::stringstream& stream() { return output_; }

    // 生成されたコードを取得
    std::string getCode() const { return output_.str(); }

    // 出力をクリア
    void clear() {
        output_.str("");
        output_.clear();
        indent_level_ = 0;
    }

    // コードを出力
    void emit(const std::string& code) { output_ << code; }

    // 行を出力（インデント付き）
    void emitLine(const std::string& code = "") {
        if (!code.empty()) {
            emitIndent();
            output_ << code;
        }
        output_ << "\n";
    }

    // コードに直接書いた行の並びをまとめて出力（各行は現在のインデントに続けて出力し、行末に改行を付ける）
    // 行頭の半角スペースは4つを1段の相対インデントとしてインデント幅に換算し、4つに満たない端数のスペースはそのまま出力する
    // 空文字列の行と半角スペースだけの行は、行末に空白を残さないよう改行だけを出力する
    // 行に含まれる改行はemitLineと同じく特別扱いせず、そのまま出力する
    // インデント幅が既定の4のときは、半角スペースだけの行を除き、同じ行をemitLineで1行ずつ出力した結果と一致する
    // インデントレベルは変更しない
    // 文字列連結などで作った一時文字列を要素に含む並びは、変数に保存せず呼び出しの引数に直接書く
    // 変数に保存すると、要素のstring_viewが指す一時文字列は宣言の終わりで破棄される
    void emitLines(std::initializer_list<std::string_view> lines) {
        for (std::string_view line : lines) {
            emitLineWithRelativeIndent(line);
        }
    }

    // 実行時に組み立てた行の並びをまとめて出力（規則は上のemitLinesと同じ）
    void emitLines(const std::vector<std::string>& lines) {
        for (const std::string& line : lines) {
            emitLineWithRelativeIndent(line);
        }
    }

    // インデントを出力
    void emitIndent() {
        for (int i = 0; i < indent_level_ * indent_spaces_; ++i) {
            output_ << " ";
        }
    }

    // インデントを増減
    void increaseIndent() { indent_level_++; }
    void decreaseIndent() {
        if (indent_level_ > 0)
            indent_level_--;
    }

    // インデントレベル取得
    int indentLevel() const { return indent_level_; }

   private:
    // emitLinesで行頭の半角スペースを1段の相対インデントとみなす個数
    static constexpr int kRelativeIndentSpaces = 4;

    // emitLinesの1行分を出力（行頭の半角スペースを段数と端数に分け、(インデントレベル + 段数) * インデント幅 + 端数の空白に続けて残りの文字列を出力する）
    // 空文字列の行と半角スペースだけの行は改行だけを出力する
    void emitLineWithRelativeIndent(std::string_view line) {
        const auto first = line.find_first_not_of(' ');
        if (first == std::string_view::npos) {
            output_ << "\n";
            return;
        }
        const int leading = static_cast<int>(first);
        const int spaces = (indent_level_ + leading / kRelativeIndentSpaces) * indent_spaces_ +
                           leading % kRelativeIndentSpaces;
        for (int i = 0; i < spaces; ++i) {
            output_ << " ";
        }
        output_ << line.substr(first) << "\n";
    }

    std::stringstream output_;
    int indent_level_ = 0;
    int indent_spaces_ = 4;
};

}  // namespace cm::codegen::js
