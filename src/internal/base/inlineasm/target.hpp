#pragma once

// ============================================================
// インラインアセンブリの解析で使うターゲット情報
// 命令列の注釈・文の区切りの流儀と、引数を受け渡す呼び出し規約はアーキテクチャとOSで異なるため、LLVMのターゲットトリプルから1か所で決める
// ============================================================

#include <cctype>
#include <string>

namespace cm::inlineasm {

// 命令列を解析するアーキテクチャ
enum class Arch {
    X86_64,  // x86_64（AT&T記法。'#' から行末までが注釈、';' が文の区切り）
    AArch64,  // AArch64（ELFは ';' が文の区切り、Apple系は ';' から行末までが注釈）
    Arm32,  // ARM・Thumb（Cortex-M等。戻り命令とレジスタ名の解析は対象外）
    Other,  // wasm等（インラインアセンブリの解析対象外）
};

struct Target {
    Arch arch = Arch::Other;
    bool apple = false;  // Apple系のOS（AArch64では ';' が注釈になり、x18 が予約される）
    bool windows = false;  // Windows x64の呼び出し規約（UEFIを含む）
};

// LLVMのターゲットトリプル（例: x86_64-unknown-windows-gnu、arm64-apple-macosx14.0.0）からターゲット情報を求める
inline Target target_from_triple(const std::string& triple) {
    std::string t;
    t.reserve(triple.size());
    for (char c : triple) {
        t += static_cast<char>(std::tolower(static_cast<unsigned char>(c)));
    }
    auto starts_with = [&](const char* prefix) { return t.rfind(prefix, 0) == 0; };
    auto contains = [&](const char* part) { return t.find(part) != std::string::npos; };

    Target target;
    // arm64 は arm で始まるため、AArch64 を先に判定する
    if (starts_with("x86_64") || starts_with("amd64")) {
        target.arch = Arch::X86_64;
    } else if (starts_with("aarch64") || starts_with("arm64")) {
        target.arch = Arch::AArch64;
    } else if (starts_with("arm") || starts_with("thumb")) {
        target.arch = Arch::Arm32;
    }
    target.apple = contains("apple") || contains("darwin") || contains("macos");
    target.windows = contains("windows") || contains("win32") || contains("mingw");
    return target;
}

}  // namespace cm::inlineasm
