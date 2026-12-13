// ============================================================
// TypeChecker 実装 - 総称呼び出しの型パラメータ束縛（推論・束縛矛盾の検出・実引数の暗黙変換）
// ============================================================
// 型パラメータは最初に束縛を決めた実引数（明示型引数・レシーバ型があればそれ）で確定し、残りの実引数は置換後の仮引数型に対して非総称の呼び出しと同じ規則で検査する。
// 数値リテラル・nullは型が文脈で決まるため、他の実引数で束縛が決まらない型パラメータにだけ束縛元として使う（maxv(1, big)はlongで束縛する）。
// 無名構造体リテラルとリテラルだけの配列リテラルも型が期待型で決まるため、他の実引数で決まった束縛を期待型として推論し直す（pick(longs, [1, 2])の要素はlongになる）。
// 仮引数がTそのものの位置だけは実引数の値を変換できるため暗黙変換（数値・ユニオン構築・固定長配列→スライス・interfaceへのupcast等）を受理し、ネスト位置（T*・T[]・Box<T>・関数ポインタのシグネチャ）は変換が起きないため同一型を要求する。
// 受理した変換は型検査がCastとして挿入するため、実引数型から先勝ちで推論し直す単相化も同じ束縛を得る。

#include "internal/base/i18n.hpp"
#include "internal/syntax/ast/convkind.hpp"
#include "internal/types/type_checker.hpp"

#include <algorithm>
#include <functional>
#include <memory>
#include <optional>
#include <set>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

namespace cm {

namespace {

// 束縛矛盾の記録（型パラメータ・既存の束縛型と束縛元・衝突した実引数側の型）
struct GenericConflict {
    std::string param;
    ast::TypePtr bound;
    int source = -1;
    ast::TypePtr actual;
};

// nullリテラルか
bool is_null_literal(const ast::Expr& expr) {
    const auto* lit = expr.as<ast::LiteralExpr>();
    return lit && lit->is_null();
}

// 型が文脈で決まる無型リテラル（数値リテラル・null。単項マイナスは1段剥がす）か
bool is_untyped_literal(const ast::Expr& expr) {
    const ast::Expr* e = &expr;
    if (const auto* unary = e->as<ast::UnaryExpr>()) {
        if (unary->op == ast::UnaryOp::Neg && unary->operand) {
            e = unary->operand.get();
        }
    }
    const auto* lit = e->as<ast::LiteralExpr>();
    if (!lit || lit->bit_info) {
        return false;
    }
    return lit->is_int() || lit->is_float() || lit->is_null();
}

// 型が期待型で決まる複合リテラル（無名構造体リテラル・要素が全て無型リテラルか同種の複合リテラルの配列リテラル）か
bool is_context_typed_composite(const ast::Expr& expr) {
    if (const auto* slit = expr.as<ast::StructLiteralExpr>()) {
        return slit->type_name.empty();
    }
    const auto* alit = expr.as<ast::ArrayLiteralExpr>();
    if (!alit || alit->elements.empty()) {
        return false;
    }
    for (const auto& el : alit->elements) {
        if (!el || !(is_untyped_literal(*el) || is_context_typed_composite(*el))) {
            return false;
        }
    }
    return true;
}

// 仮引数型が型パラメータそのもの（T）なら、その名前を返す（それ以外は空）
std::string bare_type_param_name(const ast::TypePtr& t, const std::set<std::string>& params) {
    if (!t || !t->type_args.empty()) {
        return "";
    }
    if (!t->name.empty() && params.count(t->name) > 0 &&
        (t->kind == ast::TypeKind::Struct || t->kind == ast::TypeKind::Generic ||
         t->kind == ast::TypeKind::Interface)) {
        return t->name;
    }
    std::string s = ast::type_to_string(*t);
    return params.count(s) > 0 ? s : "";
}

// 型が指定の型パラメータを含むか（要素型・戻り値型・型引数・引数型を再帰的に辿る）
bool mentions_type_param(const ast::TypePtr& t, const std::string& name) {
    if (!t) {
        return false;
    }
    if (t->name == name || ast::type_to_string(*t) == name) {
        return true;
    }
    if (mentions_type_param(t->element_type, name) || mentions_type_param(t->return_type, name)) {
        return true;
    }
    for (const auto& a : t->type_args) {
        if (mentions_type_param(a, name)) {
            return true;
        }
    }
    for (const auto& p : t->param_types) {
        if (mentions_type_param(p, name)) {
            return true;
        }
    }
    return false;
}

// 数値リテラル・nullだけで束縛を決める際の優先順位（浮動小数 > ulong > long > その他の整数 > null）
int untyped_literal_rank(const ast::TypePtr& t) {
    if (!t) {
        return -1;
    }
    if (t->is_floating()) {
        return 4;
    }
    switch (t->kind) {
        case ast::TypeKind::ULong:
            return 3;
        case ast::TypeKind::Long:
            return 2;
        case ast::TypeKind::Void:
            return 0;
        default:
            return 1;
    }
}

// 要素数0の配列型（空配列リテラル）か。要素型が文脈で決まるため束縛の照合に使わない
bool is_empty_array_literal_type(const ast::TypePtr& t) {
    return t && t->kind == ast::TypeKind::Array && t->array_size.has_value() && *t->array_size == 0;
}

// 型パラメータの束縛矛盾の診断文を作る（sourceが負なら明示型引数との矛盾、実引数同士の矛盾は引数の並び順で2つの推論型を示す）
std::string conflict_message(const std::string& param, const std::string& callee, int source,
                             const ast::TypePtr& bound, size_t index, const ast::TypePtr& actual) {
    const std::string bound_str = ast::type_to_string(*bound);
    const std::string actual_str = ast::type_to_string(*actual);
    const int idx = static_cast<int>(index);
    if (source < 0) {
        return i18n::msgf(i18n::MsgId::TcGenericTypeParamConflictExplicit, param, callee, bound_str,
                          std::to_string(idx + 1), actual_str);
    }
    if (source <= idx) {
        return i18n::msgf(i18n::MsgId::TcGenericTypeParamConflict, param, callee,
                          std::to_string(source + 1), bound_str, std::to_string(idx + 1),
                          actual_str);
    }
    return i18n::msgf(i18n::MsgId::TcGenericTypeParamConflict, param, callee,
                      std::to_string(idx + 1), actual_str, std::to_string(source + 1), bound_str);
}

// 実引数を変換先型へのCastで包む（変換判断は型検査だけが行い、HIR/MIR・単相化・コード生成は変換済みの型を見る）
void wrap_implicit_cast(ast::ExprPtr& arg, const ast::TypePtr& target) {
    Span span = arg->span;
    auto cast = std::make_unique<ast::CastExpr>(std::move(arg), target);
    arg = std::make_unique<ast::Expr>(std::move(cast), span);
    arg->type = target;
}

}  // namespace

bool TypeChecker::mentions_context_type_param(const ast::TypePtr& type) const {
    if (!type) {
        return false;
    }
    if (!type->name.empty() && generic_context_.has_type_param(type->name)) {
        return true;
    }
    if (mentions_context_type_param(type->element_type) ||
        mentions_context_type_param(type->return_type)) {
        return true;
    }
    for (const auto& a : type->type_args) {
        if (mentions_context_type_param(a)) {
            return true;
        }
    }
    for (const auto& p : type->param_types) {
        if (mentions_context_type_param(p)) {
            return true;
        }
    }
    return false;
}

bool TypeChecker::same_binding_type(const ast::TypePtr& a0, const ast::TypePtr& b0) {
    if (!a0 || !b0) {
        return true;
    }
    ast::TypePtr a = resolve_typedef(a0);
    ast::TypePtr b = resolve_typedef(b0);
    if (!a) {
        a = a0;
    }
    if (!b) {
        b = b0;
    }
    if (a->kind == ast::TypeKind::Error || b->kind == ast::TypeKind::Error ||
        a->kind == ast::TypeKind::Inferred || b->kind == ast::TypeKind::Inferred) {
        return true;
    }
    if (ast::type_to_string(*a) == ast::type_to_string(*b)) {
        return true;
    }
    auto is_named = [](const ast::TypePtr& t) {
        return t->kind == ast::TypeKind::Struct || t->kind == ast::TypeKind::Interface ||
               t->kind == ast::TypeKind::Generic;
    };
    if (is_named(a) && is_named(b)) {
        if (a->name != b->name) {
            return false;
        }
        // 型引数が未推論のジェネリックenum（Result::Ok(1)等）は同名なら同一とみなす（types_compatibleと同じ扱い）
        if ((a->type_args.empty() || b->type_args.empty()) && generic_enums_.count(a->name) > 0) {
            return true;
        }
        if (a->type_args.size() != b->type_args.size()) {
            return false;
        }
        for (size_t i = 0; i < a->type_args.size(); ++i) {
            if (!same_binding_type(a->type_args[i], b->type_args[i])) {
                return false;
            }
        }
        return true;
    }
    if (a->kind != b->kind) {
        return false;
    }
    switch (a->kind) {
        case ast::TypeKind::Pointer:
        case ast::TypeKind::Reference:
            return same_binding_type(a->element_type, b->element_type);
        case ast::TypeKind::Array:
            // 固定長とスライスは表現が異なる（固定長同士は要素数も一致が必要）
            if (a->array_size.has_value() != b->array_size.has_value()) {
                return false;
            }
            if (a->array_size.has_value() && *a->array_size != *b->array_size) {
                return false;
            }
            return same_binding_type(a->element_type, b->element_type);
        case ast::TypeKind::Function:
            if (!same_binding_type(a->return_type, b->return_type) ||
                a->param_types.size() != b->param_types.size()) {
                return false;
            }
            for (size_t i = 0; i < a->param_types.size(); ++i) {
                if (!same_binding_type(a->param_types[i], b->param_types[i])) {
                    return false;
                }
            }
            return true;
        case ast::TypeKind::Union:
        case ast::TypeKind::LiteralUnion:
            // 文字列表現が一致しないユニオンは別の型として扱う
            return false;
        default:
            // プリミティブはkind一致で同一（値enumのint解決等で名前だけ異なる場合を含む）
            return true;
    }
}

bool TypeChecker::infer_generic_bindings(const std::string& callee, bool is_method,
                                         const std::vector<std::string>& type_params,
                                         const std::vector<ast::TypePtr>& param_types,
                                         const std::vector<ast::ExprPtr>& args,
                                         std::vector<ast::TypePtr>& arg_types,
                                         GenericBinding& binding, std::vector<bool>& diagnosed) {
    const std::set<std::string> param_set(type_params.begin(), type_params.end());
    const size_t n = std::min({args.size(), arg_types.size(), param_types.size()});
    diagnosed.assign(arg_types.size(), false);
    bool reported = false;

    // 宣言型と実引数型を構造再帰で照合し、宣言側の型変数へ実引数の対応部分型を束縛する（先勝ち）。
    // 束縛済みの型変数がネスト位置に現れた場合は、暗黙変換が起きないため同一型でなければ矛盾として記録する。
    // 仮引数がTそのものの位置での束縛済み照合は、暗黙変換を考慮するcheck_generic_call_argsが行う
    std::optional<GenericConflict> conflict;
    std::function<void(const ast::TypePtr&, const ast::TypePtr&, int, bool)> unify =
        [&](const ast::TypePtr& param_type, const ast::TypePtr& arg_type, int index, bool top) {
            if (!param_type || !arg_type || conflict) {
                return;
            }
            const std::string name = bare_type_param_name(param_type, param_set);
            if (!name.empty()) {
                auto it = binding.types.find(name);
                if (it == binding.types.end() || !it->second) {
                    binding.types[name] = arg_type;
                    binding.sources[name] = index;
                    debug::tc::log(debug::tc::Id::Resolved,
                                   "Inferred " + name + " = " + ast::type_to_string(*arg_type),
                                   debug::Level::Debug);
                } else if (!top && !same_binding_type(it->second, arg_type) &&
                           !mentions_context_type_param(it->second) &&
                           !mentions_context_type_param(arg_type)) {
                    conflict = GenericConflict{name, it->second, binding.sources[name], arg_type};
                }
                return;
            }
            // ポインタ・参照・配列: 要素型を剥がして再帰（T* ↔ int*、T[] ↔ int[]、T** ↔ int**）
            if ((param_type->kind == ast::TypeKind::Pointer ||
                 param_type->kind == ast::TypeKind::Reference ||
                 param_type->kind == ast::TypeKind::Array) &&
                param_type->kind == arg_type->kind) {
                if (is_empty_array_literal_type(arg_type)) {
                    return;
                }
                unify(param_type->element_type, arg_type->element_type, index, false);
                return;
            }
            // 関数ポインタ: 戻り値型と引数型を対で再帰（U*(T) ↔ double*(int)。fnptr戻り値位置にのみ現れる型パラメータもここで束縛する）
            if (param_type->kind == ast::TypeKind::Function &&
                arg_type->kind == ast::TypeKind::Function) {
                unify(param_type->return_type, arg_type->return_type, index, false);
                for (size_t j = 0;
                     j < param_type->param_types.size() && j < arg_type->param_types.size(); ++j) {
                    unify(param_type->param_types[j], arg_type->param_types[j], index, false);
                }
                return;
            }
            // ジェネリック構造体: 同名なら型引数を1対1で再帰（Box<T> ↔ Box<int>）
            if (param_type->kind == ast::TypeKind::Struct && !param_type->type_args.empty() &&
                arg_type->kind == ast::TypeKind::Struct && param_type->name == arg_type->name) {
                for (size_t j = 0;
                     j < param_type->type_args.size() && j < arg_type->type_args.size(); ++j) {
                    unify(param_type->type_args[j], arg_type->type_args[j], index, false);
                }
            }
        };

    // 束縛済みの型パラメータで仮引数型を置換する（メソッド呼び出しの診断表示用）
    auto substituted = [&](const ast::TypePtr& t) {
        std::vector<std::string> names;
        std::vector<ast::TypePtr> types;
        for (const auto& name : type_params) {
            auto it = binding.types.find(name);
            if (it != binding.types.end() && it->second) {
                names.push_back(name);
                types.push_back(it->second);
            }
        }
        return substitute_generic_type(t, names, types);
    };

    // 仮引数型がいずれかの型パラメータを含むか
    auto mentions_any_param = [&](const ast::TypePtr& t) {
        for (const auto& name : type_params) {
            if (mentions_type_param(t, name)) {
                return true;
            }
        }
        return false;
    };

    // 実引数を単一化し、束縛矛盾を診断する
    auto unify_arg = [&](size_t i) {
        conflict.reset();
        unify(param_types[i], arg_types[i], static_cast<int>(i), true);
        if (!conflict) {
            return;
        }
        diagnosed[i] = true;
        reported = true;
        const Span span = (args[i] && args[i]->span.start != 0) ? args[i]->span : current_span_;
        if (is_method) {
            error(span, i18n::msgf(i18n::MsgId::TcArgumentTypeMismatchMethodCall, callee,
                                   ast::type_to_string(*substituted(param_types[i])),
                                   ast::type_to_string(*arg_types[i])));
        } else {
            error(span, conflict_message(conflict->param, callee, conflict->source, conflict->bound,
                                         i, conflict->actual));
        }
    };

    // 1. 型が自身の式で決まる実引数を引数順に単一化する（数値リテラル・nullが仮引数Tへ直接渡る場合と、期待型で決まる複合リテラルは後回しにする）
    std::vector<bool> deferred(n, false);
    std::vector<bool> deferred_composite(n, false);
    for (size_t i = 0; i < n; ++i) {
        if (args[i] && !bare_type_param_name(param_types[i], param_set).empty() &&
            is_untyped_literal(*args[i])) {
            deferred[i] = true;
            continue;
        }
        if (args[i] && is_context_typed_composite(*args[i]) && mentions_any_param(param_types[i])) {
            deferred_composite[i] = true;
            continue;
        }
        unify_arg(i);
    }

    // 2. 数値リテラル・nullだけが渡る型パラメータは、リテラル型の優先順位で束縛する（second(1, 2.5)はdouble、second(1, 3000000000)はlong）
    for (const auto& name : type_params) {
        auto bound = binding.types.find(name);
        if (bound != binding.types.end() && bound->second) {
            continue;
        }
        ast::TypePtr best;
        int best_source = -1;
        for (size_t i = 0; i < n; ++i) {
            if (!deferred[i] || !arg_types[i] ||
                bare_type_param_name(param_types[i], param_set) != name) {
                continue;
            }
            if (!best || untyped_literal_rank(arg_types[i]) > untyped_literal_rank(best)) {
                best = arg_types[i];
                best_source = static_cast<int>(i);
            }
        }
        if (best) {
            binding.types[name] = best;
            binding.sources[name] = best_source;
            debug::tc::log(debug::tc::Id::Resolved,
                           "Inferred " + name + " = " + ast::type_to_string(*best) +
                               " (from literal arguments)",
                           debug::Level::Debug);
        }
    }

    // 期待型で推論し直した配列リテラルの要素を、配列リテラル初期化と同じ規則で検査する（非互換な要素は型エラー、縮小・符号変化は警告）
    std::function<bool(ast::ArrayLiteralExpr&, const ast::TypePtr&)> check_elements =
        [&](ast::ArrayLiteralExpr& lit, const ast::TypePtr& expected_array) {
            const auto resolved = resolve_typedef(expected_array);
            if (!resolved || resolved->kind != ast::TypeKind::Array || !resolved->element_type) {
                return true;
            }
            const auto elem_expected = resolve_typedef(resolved->element_type);
            bool ok = true;
            for (auto& el : lit.elements) {
                if (!el || !elem_expected) {
                    continue;
                }
                if (auto* inner = el->as<ast::ArrayLiteralExpr>()) {
                    ok = check_elements(*inner, elem_expected) && ok;
                    continue;
                }
                const auto elem_type = el->type;
                if (!elem_type ||
                    (is_null_literal(*el) && elem_expected->kind == ast::TypeKind::Pointer)) {
                    continue;
                }
                if (!types_compatible(elem_expected, elem_type)) {
                    ok = false;
                    error(el->span.start != 0 ? el->span : current_span_,
                          i18n::msgf(is_method ? i18n::MsgId::TcArgumentTypeMismatchMethodCall
                                               : i18n::MsgId::TcArgumentTypeMismatchCallExpected,
                                     callee, ast::type_to_string(*elem_expected),
                                     ast::type_to_string(*elem_type)));
                    continue;
                }
                check_numeric_conversion_policy(elem_expected, elem_type, el.get(), el->span);
            }
            return ok;
        };

    // 3. 期待型で決まる複合リテラルは、仮引数型の型パラメータが全て束縛済みなら置換した仮引数型を期待型として推論し直す（非総称の呼び出しと同じ型付けにし、要素の型を束縛型へ揃える）。
    //    束縛が決まっていなければ自身の型で束縛する（型の決まらない無名構造体リテラルからは束縛しない）
    for (size_t i = 0; i < n; ++i) {
        if (!deferred_composite[i]) {
            continue;
        }
        bool all_bound = true;
        for (const auto& name : type_params) {
            if (!mentions_type_param(param_types[i], name)) {
                continue;
            }
            auto it = binding.types.find(name);
            if (it == binding.types.end() || !it->second) {
                all_bound = false;
                break;
            }
        }
        if (!all_bound) {
            if (arg_types[i] && arg_types[i]->kind != ast::TypeKind::Error) {
                unify_arg(i);
            }
            continue;
        }
        const ast::TypePtr expected = substituted(param_types[i]);
        // 外側の総称文脈の型パラメータが絡む期待型は単相化まで確定しないため推論し直さない
        if (mentions_context_type_param(expected)) {
            continue;
        }
        auto* alit = args[i]->as<ast::ArrayLiteralExpr>();
        // 固定長の期待型と要素数が食い違う配列リテラルは推論し直さず、自身の型のまま照合して食い違いを診断する
        if (const auto re = resolve_typedef(expected);
            alit && re && re->kind == ast::TypeKind::Array && re->array_size.has_value() &&
            static_cast<size_t>(*re->array_size) != alit->elements.size()) {
            unify_arg(i);
            continue;
        }
        arg_types[i] = infer_type_expecting(*args[i], expected);
        if (alit) {
            if (!check_elements(*alit, expected)) {
                diagnosed[i] = true;
                reported = true;
            }
        }
    }
    return reported;
}

bool TypeChecker::check_generic_call_args(const std::string& callee, bool is_method,
                                          const std::vector<std::string>& type_params,
                                          const std::vector<ast::TypePtr>& param_types,
                                          std::vector<ast::ExprPtr>& args,
                                          const std::vector<ast::TypePtr>& arg_types,
                                          const GenericBinding& binding,
                                          const std::vector<bool>& diagnosed) {
    const std::set<std::string> param_set(type_params.begin(), type_params.end());
    bool reported = false;
    // 置換に使う束縛済み型パラメータの並び
    std::vector<std::string> bound_names;
    std::vector<ast::TypePtr> bound_types;
    for (const auto& name : type_params) {
        auto it = binding.types.find(name);
        if (it != binding.types.end() && it->second) {
            bound_names.push_back(name);
            bound_types.push_back(it->second);
        }
    }
    ast::convkind::Env conv_env;
    conv_env.resolve = [this](const ast::TypePtr& t) { return resolve_typedef(t); };
    conv_env.is_interface = [this](const std::string& n) { return interface_names_.count(n) > 0; };

    const size_t n = std::min({args.size(), arg_types.size(), param_types.size()});
    for (size_t i = 0; i < n; ++i) {
        if ((i < diagnosed.size() && diagnosed[i]) || !args[i]) {
            continue;
        }
        const auto& param = param_types[i];
        const auto& actual = arg_types[i];
        if (!param || !actual || actual->kind == ast::TypeKind::Error) {
            continue;
        }
        // 束縛できなかった型パラメータを含む仮引数は検査しない（推論不能は呼び出し側で診断済み）
        bool generic_param = false;
        bool unbound = false;
        for (const auto& name : type_params) {
            if (mentions_type_param(param, name)) {
                generic_param = true;
                if (std::find(bound_names.begin(), bound_names.end(), name) == bound_names.end()) {
                    unbound = true;
                }
            }
        }
        if (unbound) {
            continue;
        }
        const ast::TypePtr expected =
            generic_param ? substitute_generic_type(param, bound_names, bound_types) : param;
        // 外側の総称文脈の型パラメータが絡む照合は単相化まで確定しないため検査しない（従来どおり単相化の推論に委ねる）
        if (mentions_context_type_param(expected) || mentions_context_type_param(actual)) {
            continue;
        }
        // nullリテラルはポインタ型の仮引数へ変換Castで合わせる（期待型なしの推論ではvoid型になり、単相化がvoidをTへ束縛し直すのも防ぐ）
        if (is_null_literal(*args[i])) {
            auto re = resolve_typedef(expected);
            if (re && re->kind == ast::TypeKind::Pointer) {
                wrap_implicit_cast(args[i], expected);
                continue;
            }
        }
        const Span span = args[i]->span.start != 0 ? args[i]->span : current_span_;
        auto report_mismatch = [&]() {
            reported = true;
            error(span,
                  i18n::msgf(is_method ? i18n::MsgId::TcArgumentTypeMismatchMethodCall
                                       : i18n::MsgId::TcArgumentTypeMismatchCallExpected,
                             callee, ast::type_to_string(*expected), ast::type_to_string(*actual)));
        };

        const std::string name = bare_type_param_name(param, param_set);
        if (name.empty()) {
            if (!types_compatible(expected, actual)) {
                report_mismatch();
            } else if (!generic_param) {
                // 型パラメータを含まない仮引数は非総称の呼び出しと同じ規則で縮小・符号変化を診断する（変換はMIR loweringが仮引数型へ挿入する）
                check_numeric_conversion_policy(param, actual, args[i].get(), span);
            }
            continue;
        }

        // 仮引数がTそのもの: 束縛型への暗黙変換を判定する
        const ast::TypePtr& bound = binding.types.at(name);
        if (same_binding_type(bound, actual)) {
            continue;
        }
        bool accept = false;
        bool needs_cast = false;
        switch (ast::convkind::classify(bound, actual, conv_env)) {
            case ast::convkind::Kind::NumericImplicit:
                accept = true;
                needs_cast = true;
                check_numeric_conversion_policy(bound, actual, args[i].get(), span);
                break;
            case ast::convkind::Kind::UnionWrap:
                // ユニオン構築はMIR loweringのCast（変種のタグ+ペイロード構築）が担う
                accept = types_compatible(bound, actual);
                needs_cast = accept;
                break;
            case ast::convkind::Kind::ArrayToSlice: {
                // 固定長配列→スライスはMIR loweringのCastがヒープスライスへ実体化する（要素型は同一であること）
                auto rb = resolve_typedef(bound);
                auto ra = resolve_typedef(actual);
                accept = rb && ra && same_binding_type(rb->element_type, ra->element_type);
                needs_cast = accept;
                break;
            }
            case ast::convkind::Kind::IfaceValueUpcast: {
                // fat pointer構築は単相化の呼び出し書き換えが担う。関数呼び出しの単相化は実引数型から先勝ちで推論し直すため、interface型の束縛が先行する実引数由来の場合に限る
                auto src = binding.sources.find(name);
                const bool earlier = src != binding.sources.end() && src->second >= 0 &&
                                     src->second < static_cast<int>(i);
                accept = types_compatible(bound, actual) && (is_method || earlier);
                break;
            }
            case ast::convkind::Kind::None: {
                // 値の表現が変わらない変換だけを受理する（void*との相互変換・固定長配列のポインタへのdecay・リテラルユニオンと基底型）
                auto rb = resolve_typedef(bound);
                auto ra = resolve_typedef(actual);
                if (rb && ra && rb->kind == ast::TypeKind::Pointer) {
                    if (ra->kind == ast::TypeKind::Pointer &&
                        ((rb->element_type && rb->element_type->kind == ast::TypeKind::Void) ||
                         (ra->element_type && ra->element_type->kind == ast::TypeKind::Void))) {
                        accept = true;
                    } else if (ra->kind == ast::TypeKind::Array && ra->array_size.has_value() &&
                               same_binding_type(rb->element_type, ra->element_type)) {
                        accept = true;
                    }
                } else if (rb && rb->kind == ast::TypeKind::LiteralUnion) {
                    accept = types_compatible(bound, actual);
                }
                break;
            }
            default:
                // interfaceポインタへのupcastは単相化の呼び出し書き換えがfat pointerを構築しないため受理しない
                break;
        }
        if (!accept) {
            const auto src = binding.sources.find(name);
            const int source = src != binding.sources.end() ? src->second : -1;
            if (is_method) {
                report_mismatch();
            } else {
                reported = true;
                error(span, conflict_message(name, callee, source, bound, i, actual));
            }
            continue;
        }
        if (needs_cast) {
            wrap_implicit_cast(args[i], bound);
            debug::tc::log(debug::tc::Id::Resolved,
                           "Implicit cast for argument " + std::to_string(i + 1) + " of " + callee +
                               ": " + ast::type_to_string(*actual) + " -> " +
                               ast::type_to_string(*bound),
                           debug::Level::Debug);
        }
    }
    return reported;
}

}  // namespace cm
