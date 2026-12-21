#pragma once

// ============================================================
// __asm__ の命令列の字句的な解析（文への分割・戻り命令の検出・直書きレジスタの検出）
// 注釈と文の区切りはターゲットごとに異なるため（x86_64 は '#'、Apple系の AArch64 は ';' が注釈）、Target に従って読む。
// コード生成の「本体が __asm__ だけで戻り命令を含む関数をプロローグ無しで出す判定」と「自動クロバー検出」が同じ規則を共有する
// ============================================================

#include "internal/base/inlineasm/operand.hpp"
#include "internal/base/inlineasm/target.hpp"

#include <algorithm>
#include <cctype>
#include <iterator>
#include <string>
#include <utility>
#include <vector>

namespace cm::inlineasm {

namespace detail {

inline std::string to_lower(const std::string& s) {
    std::string out;
    out.reserve(s.size());
    for (char c : s) {
        out += static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    }
    return out;
}

// pos の引用符から始まる文字定数か文字列の長さを返す（行末を越えない）。
// 文字定数は 'c' と、閉じる引用符の無い 'c（GNU as の形）の両方を受け付け、'\n' のようなエスケープも1文字とする。
// 中の '#' や ';' は注釈や文の区切りではない（movb $$'#', %cl の %cl を見落とさないため）
inline size_t quoted_length(const std::string& code, size_t pos) {
    auto at_line_end = [&](size_t k) {
        return k >= code.size() || code[k] == '\n' || code[k] == '\r';
    };
    size_t i = pos + 1;
    if (code[pos] == '\'') {
        if (at_line_end(i)) {
            return 1;
        }
        i += (code[i] == '\\' && !at_line_end(i + 1)) ? 2 : 1;
        if (!at_line_end(i) && code[i] == '\'') {
            ++i;
        }
        return i - pos;
    }
    while (!at_line_end(i)) {
        if (code[i] == '\\' && !at_line_end(i + 1)) {
            i += 2;
            continue;
        }
        if (code[i] == '"') {
            return i + 1 - pos;
        }
        ++i;
    }
    return i - pos;
}

// pos から始まる行注釈の開始記号の長さを返す（注釈でなければ0）
inline size_t line_comment_length(const std::string& code, size_t pos, const Target& target) {
    const char c = code[pos];
    // "//" はLLVMの統合アセンブラが全ターゲットで注釈として受け付ける
    if (c == '/' && pos + 1 < code.size() && code[pos + 1] == '/') {
        return 2;
    }
    switch (target.arch) {
        case Arch::X86_64:
            return c == '#' ? 1 : 0;
        case Arch::AArch64:
            return (target.apple && c == ';') ? 1 : 0;
        case Arch::Arm32:
            return c == '@' ? 1 : 0;
        case Arch::Other:
            return 0;
    }
    return 0;
}

// pos から始まる文の区切り記号の長さを返す（区切りでなければ0）
inline size_t separator_length(const std::string& code, size_t pos, const Target& target) {
    if (target.arch == Arch::AArch64 && target.apple) {
        // Apple系の AArch64 では ';' が注釈のため、文の区切りは "%%" になる
        return code.compare(pos, 2, "%%") == 0 ? 2 : 0;
    }
    return code[pos] == ';' ? 1 : 0;
}

inline bool is_label_char(char c) {
    return std::isalnum(static_cast<unsigned char>(c)) || c == '_' || c == '.' || c == '$';
}

inline bool is_x86_prefix(const std::string& token) {
    static const char* const kPrefixes[] = {
        "rep",    "repe",   "repz",   "repne", "repnz", "lock",     "bnd",      "notrack",
        "data16", "data32", "addr32", "rex",   "rex64", "xacquire", "xrelease",
    };
    for (const char* p : kPrefixes) {
        if (token == p) {
            return true;
        }
    }
    return false;
}

}  // namespace detail

// 命令列を文（1命令ぶん）に分け、注釈と前後の空白を除いて出現順に返す（空の文は含めない）。
// 文の区切りは改行と ';'（Apple系の AArch64 では "%%"）、注釈は "/* */" と "//"、および x86_64 の '#'、Apple系の AArch64 の ';'、ARM の '@' から行末まで
inline std::vector<std::string> split_statements(const std::string& code, const Target& target) {
    std::vector<std::string> statements;
    std::string current;
    auto flush = [&]() {
        std::string s = trim_space(current);
        if (!s.empty()) {
            statements.push_back(std::move(s));
        }
        current.clear();
    };
    size_t i = 0;
    while (i < code.size()) {
        const char c = code[i];
        // ブロック注釈は空白1個と同じ扱い（中の改行も文を区切らない）
        if (c == '/' && i + 1 < code.size() && code[i + 1] == '*') {
            size_t close = code.find("*/", i + 2);
            current += ' ';
            i = (close == std::string::npos) ? code.size() : close + 2;
            continue;
        }
        // 文字定数と文字列はそのまま文に含める（中の注釈記号と区切り記号を数えない）
        if (c == '\'' || c == '"') {
            const size_t len = detail::quoted_length(code, i);
            current.append(code, i, len);
            i += len;
            continue;
        }
        if (detail::line_comment_length(code, i, target) > 0) {
            while (i < code.size() && code[i] != '\n' && code[i] != '\r') {
                ++i;
            }
            continue;
        }
        if (c == '\n' || c == '\r') {
            flush();
            ++i;
            continue;
        }
        if (size_t sep = detail::separator_length(code, i, target)) {
            flush();
            i += sep;
            continue;
        }
        current += c;
        ++i;
    }
    flush();
    return statements;
}

// 文の先頭のラベル（"名前:"）を取り除き、命令のニーモニック（小文字）を返す。
// x86_64 の命令接頭辞（rep・lock 等）は読み飛ばす。命令の無い文（ラベルだけ等）は空文字列
inline std::string statement_mnemonic(const std::string& statement, const Target& target) {
    const std::string& s = statement;
    size_t i = 0;
    auto skip_space = [&]() {
        while (i < s.size() && std::isspace(static_cast<unsigned char>(s[i]))) {
            ++i;
        }
    };
    skip_space();
    while (i < s.size()) {
        size_t start = i;
        while (i < s.size() && detail::is_label_char(s[i])) {
            ++i;
        }
        if (i == start) {
            return "";
        }
        size_t token_end = i;
        skip_space();
        // "名前:" はラベル（"::" は名前空間の区切りでラベルではない）
        if (i < s.size() && s[i] == ':' && !(i + 1 < s.size() && s[i + 1] == ':')) {
            ++i;
            skip_space();
            continue;
        }
        std::string token = detail::to_lower(s.substr(start, token_end - start));
        if (target.arch == Arch::X86_64 && detail::is_x86_prefix(token)) {
            continue;
        }
        return token;
    }
    return "";
}

// 呼び出し元へ戻る命令のニーモニックか（x86_64: ret・iret 系、AArch64: ret・eret 系）。
// lret・sysret のように特権レベルやセグメントを切り替えて別の場所へ移る命令は含めない
inline bool is_return_mnemonic(const std::string& mnemonic, const Target& target) {
    static const char* const kX86[] = {"ret",   "retq",  "retl",  "retw", "iret",
                                       "iretq", "iretl", "iretd", "iretw"};
    static const char* const kAArch64[] = {"ret", "retaa", "retab", "eret", "eretaa", "eretab"};
    auto in = [&](const char* const* begin, const char* const* end) {
        return std::any_of(begin, end, [&](const char* m) { return mnemonic == m; });
    };
    switch (target.arch) {
        case Arch::X86_64:
            return in(std::begin(kX86), std::end(kX86));
        case Arch::AArch64:
            return in(std::begin(kAArch64), std::end(kAArch64));
        case Arch::Arm32:
        case Arch::Other:
            return false;
    }
    return false;
}

// 命令の位置に戻る命令があるか（ラベル名・シンボル名・注釈の中の ret という語は数えない）
inline bool has_return_instruction(const std::string& code, const Target& target) {
    for (const auto& stmt : split_statements(code, target)) {
        if (is_return_mnemonic(statement_mnemonic(stmt, target), target)) {
            return true;
        }
    }
    return false;
}

namespace detail {

// x86_64 の汎用レジスタの別名 → LLVMのクロバー名（64bitの名前）。%rsp・%rip とその別名は対象外
inline const std::vector<std::pair<std::string, std::string>>& x86_register_aliases() {
    static const std::vector<std::pair<std::string, std::string>> table = [] {
        std::vector<std::pair<std::string, std::string>> t;
        // 64bit / 32bit / 16bit / 8bit（下位）/ 8bit（上位）
        struct Legacy {
            const char* r64;
            const char* r32;
            const char* r16;
            const char* r8;
            const char* r8h;
        };
        static const Legacy kLegacy[] = {
            {"rax", "eax", "ax", "al", "ah"},     {"rbx", "ebx", "bx", "bl", "bh"},
            {"rcx", "ecx", "cx", "cl", "ch"},     {"rdx", "edx", "dx", "dl", "dh"},
            {"rsi", "esi", "si", "sil", nullptr}, {"rdi", "edi", "di", "dil", nullptr},
            {"rbp", "ebp", "bp", "bpl", nullptr},
        };
        for (const auto& r : kLegacy) {
            t.emplace_back(r.r64, r.r64);
            t.emplace_back(r.r32, r.r64);
            t.emplace_back(r.r16, r.r64);
            t.emplace_back(r.r8, r.r64);
            if (r.r8h) {
                t.emplace_back(r.r8h, r.r64);
            }
        }
        for (int n = 8; n <= 15; ++n) {
            const std::string base = "r" + std::to_string(n);
            for (const char* suffix : {"", "d", "w", "b", "l"}) {
                t.emplace_back(base + suffix, base);
            }
        }
        return t;
    }();
    return table;
}

inline bool is_identifier_char(char c) {
    return std::isalnum(static_cast<unsigned char>(c)) || c == '_';
}

inline void add_unique(std::vector<std::string>& out, const std::string& reg) {
    if (std::find(out.begin(), out.end(), reg) == out.end()) {
        out.push_back(reg);
    }
}

// AArch64 のトークン（x0・w0・lr 等）→ LLVMのクロバー名（x0〜x30）。対象外なら空文字列
inline std::string aarch64_register_of(const std::string& token, const Target& target) {
    if (token == "lr") {
        return "x30";
    }
    if (token == "ip0") {
        return "x16";
    }
    if (token == "ip1") {
        return "x17";
    }
    if (token.size() < 2 || token.size() > 3 || (token[0] != 'x' && token[0] != 'w')) {
        return "";
    }
    int n = 0;
    for (size_t i = 1; i < token.size(); ++i) {
        if (!std::isdigit(static_cast<unsigned char>(token[i]))) {
            return "";
        }
        n = n * 10 + (token[i] - '0');
    }
    // 先頭の0（x01等）はレジスタ名ではない
    if (token.size() == 3 && token[1] == '0') {
        return "";
    }
    if (n > 30) {
        return "";
    }
    // x29 はフレームポインタ、x18 はApple系とWindowsでプラットフォーム予約のため、LLVMが予約レジスタとして警告する
    if (n == 29 || (n == 18 && (target.apple || target.windows))) {
        return "";
    }
    return "x" + std::to_string(n);
}

}  // namespace detail

// 命令列に直接書かれた汎用レジスタを検出し、LLVMのクロバー名で出現順に返す（重複なし）。
// x86_64 は %rax・%eax・%ax・%al・%ah・%sil・%r8d 等の全ての別名を64bitの名前（rax・r8 等）へ対応づける（%rsp・%rip 系は対象外）。
// AArch64 は x0〜x30・w0〜w30 と lr・ip0・ip1 を x0〜x30 へ対応づける（x29 と sp・xzr、Apple系とWindowsの x18 は対象外）。
// 注釈の中の名前は数えない。ARM（32bit）と浮動小数点・ベクタレジスタは検出しない
inline std::vector<std::string> clobbered_registers(const std::string& code, const Target& target) {
    std::vector<std::string> regs;
    if (target.arch != Arch::X86_64 && target.arch != Arch::AArch64) {
        return regs;
    }
    for (const auto& stmt : split_statements(code, target)) {
        size_t i = 0;
        while (i < stmt.size()) {
            if (target.arch == Arch::X86_64) {
                if (stmt[i] != '%') {
                    ++i;
                    continue;
                }
                size_t start = i + 1;
                size_t end = start;
                while (end < stmt.size() && detail::is_identifier_char(stmt[end])) {
                    ++end;
                }
                std::string name = detail::to_lower(stmt.substr(start, end - start));
                for (const auto& [alias, reg] : detail::x86_register_aliases()) {
                    if (name == alias) {
                        detail::add_unique(regs, reg);
                        break;
                    }
                }
                i = (end > start) ? end : start;
                continue;
            }
            // AArch64: 前後が識別子の文字でないトークンだけをレジスタ名として調べる（0x10 の x10 や ret_x1 の x1 は数えない）
            if (!detail::is_identifier_char(stmt[i]) ||
                (i > 0 && (detail::is_identifier_char(stmt[i - 1]) || stmt[i - 1] == '.' ||
                           stmt[i - 1] == '$'))) {
                ++i;
                continue;
            }
            size_t end = i;
            while (end < stmt.size() && detail::is_identifier_char(stmt[end])) {
                ++end;
            }
            std::string reg =
                detail::aarch64_register_of(detail::to_lower(stmt.substr(i, end - i)), target);
            if (!reg.empty()) {
                detail::add_unique(regs, reg);
            }
            i = end;
        }
    }
    return regs;
}

// 命令列に直書きされた汎用レジスタを、LLVMのクロバー（~{rax} 等）として制約文字列へ足す（既にあるものは足さない）
inline void append_clobber_constraints(std::string& constraints, const std::string& code,
                                       const Target& target) {
    for (const auto& reg : clobbered_registers(code, target)) {
        const std::string clobber = "~{" + reg + "}";
        if (constraints.find(clobber) != std::string::npos) {
            continue;
        }
        if (!constraints.empty()) {
            constraints += ",";
        }
        constraints += clobber;
    }
}

}  // namespace cm::inlineasm
