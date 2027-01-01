#pragma once

// ============================================================
// __asm__ の命令列に書く ${...} の解析
// ${制約:変数名} はオペランド、${定数名} は定数・マクロの値の埋め込みを表す。
// 型検査（名前の検証）、HIRへの変換（オペランド番号の割り当て）、MIRへの変換（定数の展開）が同じ規則で読むよう、解析をここに集約する
// ============================================================

#include <cctype>
#include <string>
#include <vector>

namespace cm::inlineasm {

// 命令列の中の ${...} 1個
struct Placeholder {
    size_t begin = 0;  // "${" の '$' の位置
    size_t end = 0;    // 閉じ '}' の次の位置
    bool has_constraint =
        false;  // ':' で制約と名前に分かれる形（${制約:名前}）か。分かれなければ ${定数名}
    std::string constraint;  // ':' より前（前後の空白を除く）
    std::string name;        // 変数名・定数名（前後の空白を除く）
    std::string text;        // 元の表記（診断用）
};

inline std::string trim_space(const std::string& s) {
    size_t b = 0;
    size_t e = s.size();
    while (b < e && std::isspace(static_cast<unsigned char>(s[b]))) {
        ++b;
    }
    while (e > b && std::isspace(static_cast<unsigned char>(s[e - 1]))) {
        --e;
    }
    return s.substr(b, e - b);
}

// 制約と名前を分ける ':' の位置を返す（名前空間の区切り "::" は名前の一部として読み飛ばす）。無ければ npos
inline size_t find_constraint_colon(const std::string& inner) {
    for (size_t i = 0; i < inner.size(); ++i) {
        if (inner[i] != ':') {
            continue;
        }
        if (i + 1 < inner.size() && inner[i + 1] == ':') {
            ++i;
            continue;
        }
        return i;
    }
    return std::string::npos;
}

// 命令列から ${...} を出現順に取り出す。
// "$$" はLLVMのインラインアセンブリで '$' 自体を表すエスケープなので読み飛ばし、閉じ '}' の無い "${" 以降は命令列の一部として扱う
inline std::vector<Placeholder> find_placeholders(const std::string& code) {
    std::vector<Placeholder> result;
    size_t pos = 0;
    while (pos < code.size()) {
        if (code[pos] != '$') {
            ++pos;
            continue;
        }
        if (pos + 1 < code.size() && code[pos + 1] == '$') {
            pos += 2;
            continue;
        }
        if (pos + 1 >= code.size() || code[pos + 1] != '{') {
            ++pos;
            continue;
        }
        size_t close = code.find('}', pos + 2);
        if (close == std::string::npos) {
            break;
        }
        Placeholder ph;
        ph.begin = pos;
        ph.end = close + 1;
        ph.text = code.substr(pos, close + 1 - pos);
        std::string inner = code.substr(pos + 2, close - pos - 2);
        size_t colon = find_constraint_colon(inner);
        if (colon != std::string::npos) {
            ph.has_constraint = true;
            ph.constraint = trim_space(inner.substr(0, colon));
            ph.name = trim_space(inner.substr(colon + 1));
        } else {
            ph.name = trim_space(inner);
        }
        result.push_back(std::move(ph));
        pos = close + 1;
    }
    return result;
}

// 制約が、オペランドの変数を置いたメモリ（置き場所）を必要とするか。
// 出力（=）と読み書き（+）は結果を変数へ書き戻し、メモリ（m）は変数を置いたメモリのアドレスを渡すため置き場所が要る。
// 入力だけのレジスタ・即値（r・g・i・n など）は値だけを渡すので要らない
inline bool constraint_needs_storage(const std::string& constraint) {
    return constraint.find_first_of("=+m") != std::string::npos;
}

// 制約が即値（i・n）を受け付けるか。即値にはコンパイル時に値の決まる定数を渡す
inline bool constraint_accepts_immediate(const std::string& constraint) {
    return constraint.find_first_of("in") != std::string::npos;
}

// 制約が変数へ書き込むか（出力 = と読み書き +）
inline bool constraint_writes(const std::string& constraint) {
    return constraint.find_first_of("=+") != std::string::npos;
}

// オペランドに書ける名前（識別子。名前空間の修飾 a::b を含む）か
inline bool is_operand_name(const std::string& name) {
    if (name.empty()) {
        return false;
    }
    size_t i = 0;
    while (true) {
        if (i >= name.size()) {
            return false;
        }
        char c = name[i];
        if (!(std::isalpha(static_cast<unsigned char>(c)) || c == '_')) {
            return false;
        }
        ++i;
        while (i < name.size() &&
               (std::isalnum(static_cast<unsigned char>(name[i])) || name[i] == '_')) {
            ++i;
        }
        if (i == name.size()) {
            return true;
        }
        if (name.compare(i, 2, "::") != 0) {
            return false;
        }
        i += 2;
    }
}

}  // namespace cm::inlineasm
