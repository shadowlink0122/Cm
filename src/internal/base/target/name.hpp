#pragma once

// コンパイルターゲットの名前の表（--target・//! platform:・#[target(...)] に書く名前の唯一の定義）。
// 別名（bm、bm-x86、verilog など）は、この表で正式なターゲットへ正規化する。
// 新しい利用側はターゲット名の文字列を直接比べずにこの表を使う（既存のJavaScript系とSV系の出力先の振り分けには、全ての綴りを並べた文字列の比較が残っている）。
// 2つの条件の書き方（//! platform: と #[target(...)]）の判定の違いは target/condition.hpp にまとめる

#include <cstddef>
#include <cstdint>
#include <optional>
#include <string>
#include <string_view>

namespace cm {

// --target で選ぶコンパイルターゲット（別名は同じ値に正規化される）
enum class Target : std::uint8_t {
    Native,  // ホスト向けの実行ファイル（cm run と cm test のJIT実行を含む）
    Wasm,    // WebAssembly
    JS,      // JavaScript（Node.js向け）
    TS,      // TypeScript（JSと同じコードに型注釈を付けた出力）
    Web,     // JavaScript + HTML（ブラウザ向け）
    SV,      // SystemVerilog
    UEFI,    // UEFIアプリケーション
    BaremetalArm,  // ベアメタル ARM Cortex-M
    BaremetalX86,  // ベアメタル x86_64
};

// 列挙の値の数（列挙の最後に値を足したときは、ここで参照する最後の値も書き換える）
inline constexpr std::size_t kTargetCount = static_cast<std::size_t>(Target::BaremetalX86) + 1;

// ターゲットの集合（Target の値をビット位置とするビット集合）
using TargetSet = std::uint16_t;
static_assert(kTargetCount <= 16, "TargetSet のビット幅を超えるターゲットは表せない");

constexpr TargetSet target_bit(Target target) {
    return static_cast<TargetSet>(1u << static_cast<unsigned>(target));
}

inline constexpr TargetSet kAllTargets = static_cast<TargetSet>((1u << kTargetCount) - 1);
inline constexpr TargetSet kBaremetalTargets =
    target_bit(Target::BaremetalArm) | target_bit(Target::BaremetalX86);
// js と ts は同じコード生成とNode.jsの実行系を使うので、条件では同じ集合として扱う
inline constexpr TargetSet kNodeScriptTargets = target_bit(Target::JS) | target_bit(Target::TS);

// 名前の表の1行
struct TargetNameEntry {
    std::string_view name;
    // --target にこの名前を書いたときに選ぶターゲット（条件にだけ書ける名前は空）
    std::optional<Target> target;
    // //! platform: と #[target(...)] にこの名前を書いたときに一致するターゲット
    TargetSet condition;
};

// --target に書ける名前は、条件に書いたときも自分のターゲットに一致する（単体テストで検証する）。
// 行の順は診断に並べる順を兼ねる
inline constexpr TargetNameEntry kTargetNames[] = {
    {"native", Target::Native, target_bit(Target::Native)},
    // cm run と cm test のJIT実行（ホストのnativeと同じターゲット）。条件にだけ書ける
    {"jit", std::nullopt, target_bit(Target::Native)},
    {"wasm", Target::Wasm, target_bit(Target::Wasm)},
    {"js", Target::JS, kNodeScriptTargets},
    {"ts", Target::TS, kNodeScriptTargets},
    {"web", Target::Web, target_bit(Target::Web)},
    {"sv", Target::SV, target_bit(Target::SV)},
    {"verilog", Target::SV, target_bit(Target::SV)},
    {"systemverilog", Target::SV, target_bit(Target::SV)},
    {"uefi", Target::UEFI, target_bit(Target::UEFI)},
    // ベアメタルの全ターゲット（ARMとx86）。条件にだけ書ける
    {"baremetal", std::nullopt, kBaremetalTargets},
    {"baremetal-arm", Target::BaremetalArm, target_bit(Target::BaremetalArm)},
    // --target=bm はARMを選ぶ短縮形。条件に書いた bm は baremetal と同じくベアメタルの全ターゲットに一致する
    {"bm", Target::BaremetalArm, kBaremetalTargets},
    {"baremetal-x86", Target::BaremetalX86, target_bit(Target::BaremetalX86)},
    {"bm-x86", Target::BaremetalX86, target_bit(Target::BaremetalX86)},
};

inline const TargetNameEntry* find_target_name(std::string_view name) {
    for (const auto& entry : kTargetNames) {
        if (entry.name == name) {
            return &entry;
        }
    }
    return nullptr;
}

// --target の値（正式な名前か別名）を正規化する。--target に書けない名前は空を返す
inline std::optional<Target> parse_target_name(std::string_view name) {
    const TargetNameEntry* entry = find_target_name(name);
    if (entry == nullptr) {
        return std::nullopt;
    }
    return entry->target;
}

// 条件（//! platform: と #[target(...)]）に書いた名前が一致するターゲットの集合。未知の名前は空を返す
inline std::optional<TargetSet> parse_target_condition(std::string_view name) {
    const TargetNameEntry* entry = find_target_name(name);
    if (entry == nullptr) {
        return std::nullopt;
    }
    return entry->condition;
}

// ターゲットの正式な名前（診断とヒントにはこの綴りを出す）
inline std::string_view target_name(Target target) {
    switch (target) {
        case Target::Native:
            return "native";
        case Target::Wasm:
            return "wasm";
        case Target::JS:
            return "js";
        case Target::TS:
            return "ts";
        case Target::Web:
            return "web";
        case Target::SV:
            return "sv";
        case Target::UEFI:
            return "uefi";
        case Target::BaremetalArm:
            return "baremetal-arm";
        case Target::BaremetalX86:
            return "baremetal-x86";
    }
    return "native";
}

// 集合に含まれるターゲットの正式な名前を、列挙の順に prefix を付けて ", " でつなぐ（例: "--target=baremetal-arm, --target=baremetal-x86"）
inline std::string join_target_names(TargetSet targets, std::string_view prefix = "") {
    std::string text;
    for (std::size_t i = 0; i < kTargetCount; ++i) {
        const auto target = static_cast<Target>(i);
        if ((targets & target_bit(target)) == 0) {
            continue;
        }
        if (!text.empty()) {
            text += ", ";
        }
        text += prefix;
        text += target_name(target);
    }
    return text;
}

// 条件に書ける全ての名前を表の順に ", " でつなぐ（未知の名前の診断に並べる）
inline std::string target_condition_name_list() {
    std::string text;
    for (const auto& entry : kTargetNames) {
        if (!text.empty()) {
            text += ", ";
        }
        text += entry.name;
    }
    return text;
}

}  // namespace cm
