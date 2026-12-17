#pragma once

#include "decl.hpp"
#include "internal/base/target/condition.hpp"
#include "module.hpp"
#include "nodes.hpp"
#include "typedef.hpp"

#include <algorithm>
#include <cstdio>
#include <memory>
#include <string>
#include <vector>

namespace cm::ast {

class TargetFilteringVisitor {
    Target target_;
    // テストモード（cm test / --test）でのみ #[test] 宣言を残す
    bool include_tests_;

   public:
    explicit TargetFilteringVisitor(Target t, bool include_tests = false)
        : target_(t), include_tests_(include_tests) {}

    void visit(Program& prog) { filter_decls(prog.declarations); }

   private:
    void filter_decls(std::vector<DeclPtr>& decls) {
        decls.erase(std::remove_if(decls.begin(), decls.end(),
                                   [this](const DeclPtr& d) { return !should_keep(*d); }),
                    decls.end());

        for (auto& d : decls) {
            process_recursion(*d);
        }
    }

    bool should_keep(const Decl& d) {
        const std::vector<AttributeNode>* attrs = nullptr;

        std::visit(
            [&](auto&& arg) {
                using T = std::decay_t<decltype(arg)>;
                if constexpr (std::is_same_v<T, std::unique_ptr<FunctionDecl>>) {
                    attrs = &arg->attributes;
                } else if constexpr (std::is_same_v<T, std::unique_ptr<StructDecl>>) {
                    attrs = &arg->attributes;
                } else if constexpr (std::is_same_v<T, std::unique_ptr<InterfaceDecl>>) {
                    attrs = &arg->attributes;
                } else if constexpr (std::is_same_v<T, std::unique_ptr<ImplDecl>>) {
                    attrs = &arg->attributes;
                } else if constexpr (std::is_same_v<T, std::unique_ptr<EnumDecl>>) {
                    attrs = &arg->attributes;
                } else if constexpr (std::is_same_v<T, std::unique_ptr<TypedefDecl>>) {
                    attrs = &arg->attributes;
                } else if constexpr (std::is_same_v<T, std::unique_ptr<GlobalVarDecl>>) {
                    attrs = &arg->attributes;
                } else if constexpr (std::is_same_v<T, std::unique_ptr<UseDecl>>) {
                    attrs = &arg->attributes;
                } else if constexpr (std::is_same_v<T, std::unique_ptr<ImportDecl>>) {
                    attrs = &arg->attributes;
                } else if constexpr (std::is_same_v<T, std::unique_ptr<ExternBlockDecl>>) {
                    attrs = &arg->attributes;
                }
                // その他の宣言は属性やターゲットフィルタリングをまだサポートしていない可能性があります
            },
            d.kind);

        if (!attrs) {
            return true;
        }

        return check_target_attributes(*attrs);
    }

    bool check_target_attributes(const std::vector<AttributeNode>& attrs) {
        for (const auto& attr : attrs) {
            // #[test] 宣言はテストモード以外で除去する（テストビルド限定コンパイル。Rustの #[cfg(test)] + #[test] に相当）
            if (attr.name == "test" && !include_tests_) {
                return false;
            }
            if (attr.name == "target") {
                if (!check_target_condition(attr.args)) {
                    return false;  // falseと評価されるtarget属性が見つかりました
                }
            } else {
            }
        }
        return true;  // target属性が見つからないか、すべてtrueと評価されました
                      // （複数のtarget属性がある場合はANDとして扱われます）
        // 設計上、「引数はOR」です。"target(a, b)" は "a OR b" です。
        // もし2つのtarget属性がある場合は？ "#[target(a)] #[target(b)]"？
        // 通常はANDとして扱われます。両方が満たされる必要があります。
        // ここのロジックは1つでも失敗すれば即座にfalseを返します。したがってANDです。正しいです。
    }

    bool check_target_condition(const std::vector<std::string>& args) {
        // 引数はOR条件です。少なくとも1つがtrueである必要があります。
        // 引数は "js" または "!js" です。

        for (const auto& arg : args) {
            if (evaluate_condition(arg)) {
                return true;
            }
        }
        return false;  // 一致なし
    }

    bool evaluate_condition(const std::string& arg) {
        bool negated = false;
        std::string name = arg;
        if (name.size() > 1 && name[0] == '!') {
            negated = true;
            name = name.substr(1);
        }

        if (name == "active") {
            return !negated;
        }

        // 名前の解釈（別名の正規化と、js が web にも一致する規則）は base/target/condition.hpp にまとめてある
        const bool match = target_attribute_matches(name, target_);
        return negated ? !match : match;
    }

    void process_recursion(Decl& d) {
        std::visit(
            [&](auto&& arg) {
                using T = std::decay_t<decltype(arg)>;
                if constexpr (std::is_same_v<T, std::unique_ptr<ImplDecl>>) {
                    // ImplDecl内のメソッドをフィルタリング
                    filter_methods(arg->methods);
                } else if constexpr (std::is_same_v<T, std::unique_ptr<ExternBlockDecl>>) {
                    // ExternBlockは...を持ちます
                    filter_c_decls(arg->declarations);
                } else if constexpr (std::is_same_v<T, std::unique_ptr<ModuleDecl>>) {
                    filter_decls(arg->declarations);
                }
            },
            d.kind);
    }

    void filter_methods(std::vector<std::unique_ptr<FunctionDecl>>& methods) {
        methods.erase(
            std::remove_if(methods.begin(), methods.end(),
                           [this](const std::unique_ptr<FunctionDecl>& f) {
                               // Create a temporary Decl wrapper to use should_keep?
                               // Or redundant. accessing f->attributes directly is easier.
                               return !check_target_attributes(f->attributes);
                           }),
            methods.end());
    }

    void filter_c_decls(std::vector<std::unique_ptr<FunctionDecl>>& decls) {
        decls.erase(std::remove_if(decls.begin(), decls.end(),
                                   [this](const std::unique_ptr<FunctionDecl>& f) {
                                       return !check_target_attributes(f->attributes);
                                   }),
                    decls.end());
    }
};

}  // namespace cm::ast
