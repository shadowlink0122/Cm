#pragma once

// //! platform: ディレクティブと #[target(...)] の条件の判定。
// 名前の意味は target/name.hpp の表で決まり、2つの書き方の判定の違いはこのファイルにだけ置く。
// //! platform: は、現在のターゲットが名前の集合に含まれるかで判定する（ARMとx86のベアメタルを区別し、js と ts は web に一致しない）。
// #[target(...)] は、従来の仕様どおり js と ts が web にも一致し、ベアメタルの名前はARMとx86を区別しない

#include "internal/base/target/name.hpp"

#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace cm {

// ===== //! platform: =====

// ディレクティブの値を解析した結果（"js|web" はいずれか、"!native|jit" はいずれでもない）
struct PlatformDirective {
    bool negated = false;
    std::vector<std::string_view> names;  // "|" で区切った名前（空の名前は除く）
};

inline PlatformDirective parse_platform_directive_names(std::string_view directive) {
    PlatformDirective result;
    if (!directive.empty() && directive.front() == '!') {
        result.negated = true;
        directive.remove_prefix(1);
    }
    std::size_t start = 0;
    while (start <= directive.size()) {
        std::size_t end = directive.find('|', start);
        if (end == std::string_view::npos) {
            end = directive.size();
        }
        const std::string_view name = directive.substr(start, end - start);
        if (!name.empty()) {
            result.names.push_back(name);
        }
        start = end + 1;
    }
    return result;
}

// 未知の名前（タイポなど）があれば最初の1つを返す
inline std::optional<std::string> find_unknown_platform_name(std::string_view directive) {
    for (const std::string_view name : parse_platform_directive_names(directive).names) {
        if (!parse_target_condition(name)) {
            return std::string(name);
        }
    }
    return std::nullopt;
}

// ディレクティブが列挙した名前に一致するターゲットの集合（先頭の "!" による否定はここでは反映しない）
inline TargetSet platform_directive_listed_targets(const PlatformDirective& parsed) {
    TargetSet listed = 0;
    for (const std::string_view name : parsed.names) {
        listed |= parse_target_condition(name).value_or(0);
    }
    return listed;
}

// ディレクティブを書いたファイルをコンパイルできるターゲットの集合（不一致のヒントに使う）
inline TargetSet platform_directive_targets(std::string_view directive) {
    if (directive.empty()) {
        return kAllTargets;
    }
    const PlatformDirective parsed = parse_platform_directive_names(directive);
    const TargetSet listed = platform_directive_listed_targets(parsed);
    return parsed.negated ? static_cast<TargetSet>(kAllTargets & ~listed) : listed;
}

// ディレクティブが現在のターゲットで有効か（名前の表に無い --target は、呼び出し側が判定より先に未知のターゲットとして診断する）
inline bool platform_directive_matches(std::string_view directive, Target current) {
    return (platform_directive_targets(directive) & target_bit(current)) != 0;
}

// 否定形でないディレクティブが、そのターゲットに一致する名前を列挙しているか（cm test のバックエンドの振り分けに使う）。
// "sv|js" は sv を列挙しているが、"!js|sv" は js・ts・sv 以外を表すので列挙していない。ディレクティブが無いときも列挙していない
inline bool platform_directive_lists(std::string_view directive, Target target) {
    const PlatformDirective parsed = parse_platform_directive_names(directive);
    return !parsed.negated && (platform_directive_listed_targets(parsed) & target_bit(target)) != 0;
}

// ===== #[target(...)] =====

// 1つの条件名（先頭の "!" を除いた名前）が現在のターゲットに一致するか。
// 未知の名前は従来どおり native とみなす（型検査が未知の名前として警告する）
inline bool target_attribute_matches(std::string_view name, Target current) {
    TargetSet targets = parse_target_condition(name).value_or(target_bit(Target::Native));
    // js と ts は、JavaScriptを出力する全てのターゲット（web を含む）に一致する
    if ((targets & kNodeScriptTargets) != 0) {
        targets |= target_bit(Target::Web);
    }
    // ベアメタルの名前は、ARMとx86を区別せずにベアメタルの全ターゲットに一致する
    if ((targets & kBaremetalTargets) != 0) {
        targets |= kBaremetalTargets;
    }
    return (targets & target_bit(current)) != 0;
}

}  // namespace cm
