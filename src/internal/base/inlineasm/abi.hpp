#pragma once

// ============================================================
// プロローグ無しで出力する関数（本体が __asm__ だけで戻り命令を含む関数）の仮引数の受け渡し場所
// その関数は引数をスタックへ写さないため、命令列のオペランドを、呼び出し規約で決まる引数レジスタの名前へ直接置き換える。
// 仮引数の並び（LLVMの関数型の順。戻り値用の隠し引数を含む）を x86_64 System V・Windows x64・AArch64 の規則で割り当てる
// ============================================================

#include "internal/base/inlineasm/target.hpp"

#include <string>
#include <vector>

namespace cm::inlineasm {

// 仮引数の値の種類
enum class ParamClass {
    Integer,    // 整数・ポインタ（汎用レジスタで渡す）
    Float,      // 浮動小数点（浮動小数点レジスタで渡す）
    Aggregate,  // 構造体・配列等（LLVMの分割規則に依存するため、これ以降の位置は決めない）
};

struct ParamInfo {
    ParamClass cls = ParamClass::Integer;
    unsigned bits = 64;  // Integer のときの幅
    bool indirect_result = false;  // 構造体の戻り値を書き込む先を受け取る隠し引数（sret）
};

// 仮引数の受け渡し場所
enum class ArgPlace {
    Register,       // 汎用レジスタ
    FloatRegister,  // 浮動小数点レジスタ
    Stack,          // スタック
    Unknown,  // 決められない（構造体の値渡しより後ろ、未対応のアーキテクチャ等）
};

struct ArgLocation {
    ArgPlace place = ArgPlace::Unknown;
    // Register のときの、仮引数の型の幅に合わせたレジスタ名（x86_64 は %rdi・%edi・%di・%dil 等、AArch64 は x0・w0 等）
    std::string reg;
};

// x86_64 の引数レジスタ（64bit / 32bit / 16bit / 8bit の名前）
struct X86ArgRegister {
    const char* r64;
    const char* r32;
    const char* r16;
    const char* r8;
};

inline std::string x86_register_name(const X86ArgRegister& r, unsigned bits) {
    const char* name = r.r64;
    if (bits <= 8) {
        name = r.r8;
    } else if (bits <= 16) {
        name = r.r16;
    } else if (bits <= 32) {
        name = r.r32;
    }
    return std::string("%") + name;
}

inline std::string aarch64_register_name(size_t index, unsigned bits) {
    return (bits <= 32 ? "w" : "x") + std::to_string(index);
}

// 仮引数の並びを呼び出し規約に従って割り当てる
inline std::vector<ArgLocation> assign_arguments(const std::vector<ParamInfo>& params,
                                                 const Target& target) {
    static const X86ArgRegister kSysV[] = {
        {"rdi", "edi", "di", "dil"}, {"rsi", "esi", "si", "sil"}, {"rdx", "edx", "dx", "dl"},
        {"rcx", "ecx", "cx", "cl"},  {"r8", "r8d", "r8w", "r8b"}, {"r9", "r9d", "r9w", "r9b"},
    };
    static const X86ArgRegister kWin64[] = {
        {"rcx", "ecx", "cx", "cl"},
        {"rdx", "edx", "dx", "dl"},
        {"r8", "r8d", "r8w", "r8b"},
        {"r9", "r9d", "r9w", "r9b"},
    };

    std::vector<ArgLocation> result(params.size());
    if (target.arch != Arch::X86_64 && target.arch != Arch::AArch64) {
        return result;
    }
    size_t next_gpr = 0;  // 次に使う汎用レジスタ（System V・AArch64）
    size_t next_fpr = 0;  // 次に使う浮動小数点レジスタ（System V・AArch64）
    for (size_t i = 0; i < params.size(); ++i) {
        const auto& p = params[i];
        auto& loc = result[i];
        if (p.cls == ParamClass::Aggregate) {
            // 構造体の値渡しはLLVMが複数のレジスタへ分けることがあり、以降の位置を確定できない
            break;
        }
        if (target.arch == Arch::X86_64 && target.windows) {
            // Windows x64: 先頭4個の位置が rcx・rdx・r8・r9（浮動小数点は xmm0〜xmm3）に対応し、整数と浮動小数点で位置を共有する
            if (i >= 4) {
                loc.place = ArgPlace::Stack;
            } else if (p.cls == ParamClass::Float) {
                loc.place = ArgPlace::FloatRegister;
            } else {
                loc.place = ArgPlace::Register;
                loc.reg = x86_register_name(kWin64[i], p.bits);
            }
            continue;
        }
        if (target.arch == Arch::AArch64 && p.indirect_result) {
            // AArch64 の戻り値の書き込み先は x8 で渡され、x0〜x7 を消費しない
            loc.place = ArgPlace::Register;
            loc.reg = aarch64_register_name(8, 64);
            continue;
        }
        if (p.cls == ParamClass::Float) {
            // System V は xmm0〜xmm7、AArch64 は v0〜v7 を汎用レジスタとは別に数える
            loc.place = (next_fpr < 8) ? ArgPlace::FloatRegister : ArgPlace::Stack;
            ++next_fpr;
            continue;
        }
        const size_t gpr_count = (target.arch == Arch::X86_64) ? 6 : 8;
        if (next_gpr < gpr_count) {
            loc.place = ArgPlace::Register;
            loc.reg = (target.arch == Arch::X86_64) ? x86_register_name(kSysV[next_gpr], p.bits)
                                                    : aarch64_register_name(next_gpr, p.bits);
        } else {
            loc.place = ArgPlace::Stack;
        }
        ++next_gpr;
    }
    return result;
}

}  // namespace cm::inlineasm
