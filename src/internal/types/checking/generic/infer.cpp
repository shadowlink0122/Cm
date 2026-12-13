// ============================================================
// TypeChecker 実装 - ジェネリクス処理
// ============================================================

#include "internal/base/i18n.hpp"
#include "internal/types/type_checker.hpp"

#include <functional>
#include <memory>
#include <set>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

namespace cm {

ast::TypePtr TypeChecker::infer_generic_call(ast::CallExpr& call, const std::string& func_name,
                                             const std::vector<std::string>& type_params) {
    // シンボルテーブルから関数情報を取得
    auto sym = scopes_.current().lookup(func_name);
    if (!sym || !sym->is_function) {
        error(current_span_, i18n::msgf(i18n::MsgId::TcNotFunction, func_name));
        return ast::make_error();
    }

    // 明示型引数（id<Point>({...})等）が確定している場合は、仮引数型の型変数を実型引数へ置換した期待型で実引数を推論する（局所処理調査C2。静的メソッド経路のsubstituted_paramと同型）。
    // 従来は未置換の仮引数型Tのまま期待型なしで推論され、無名構造体リテラルが型名不明のゼロblobへ落ちていた
    std::vector<ast::TypePtr> explicit_args;
    if (!call.inferred_type_args.empty()) {
        for (const auto& param_name : type_params) {
            auto it = call.inferred_type_args.find(param_name);
            if (it == call.inferred_type_args.end() || !it->second) {
                explicit_args.clear();
                break;
            }
            explicit_args.push_back(it->second);
        }
    }

    // 型が型パラメータを含むか（要素型・戻り値型・型引数・引数型を再帰的に辿る）
    std::function<bool(const ast::TypePtr&, const std::string&)> mentions_param =
        [&](const ast::TypePtr& t, const std::string& name) -> bool {
        if (!t)
            return false;
        if (t->name == name || ast::type_to_string(*t) == name)
            return true;
        if (mentions_param(t->element_type, name) || mentions_param(t->return_type, name))
            return true;
        for (const auto& a : t->type_args)
            if (mentions_param(a, name))
                return true;
        for (const auto& p : t->param_types)
            if (mentions_param(p, name))
                return true;
        return false;
    };
    auto mentions_any_param = [&](const ast::TypePtr& t) {
        for (const auto& name : type_params) {
            if (mentions_param(t, name)) {
                return true;
            }
        }
        return false;
    };

    // 引数の型を推論
    // 型パラメータを含む仮引数へ渡す無名の構造体リテラルは、他の実引数で型パラメータが束縛された後に期待型つきで推論し直すため、型を推論できない旨の診断をこの呼び出しの検査が終わるまで保留する
    DeferredUntypedLiterals deferred_literals(*this);
    std::vector<ast::TypePtr> arg_types;
    for (size_t i = 0; i < call.args.size(); ++i) {
        ast::TypePtr expected;
        if (i < sym->param_types.size()) {
            if (!explicit_args.empty()) {
                expected = substitute_generic_type(sym->param_types[i], type_params, explicit_args);
            } else if (!mentions_any_param(sym->param_types[i])) {
                // 型パラメータを含まない仮引数は非総称の呼び出しと同じく仮引数型を期待型にする（無名構造体リテラル・nullの型決定）
                expected = sym->param_types[i];
            }
        }
        if (!expected && call.args[i]) {
            deferred_literals.add(*call.args[i]);
        }
        arg_types.push_back(expected ? infer_type_expecting(*call.args[i], expected)
                                     : infer_type(*call.args[i]));
    }

    // キャプチャ付きクロージャは総称関数へ値として渡すとキャプチャ環境を失うため、非総称の関数引数渡しと同じく拒否する（型パラメータで受ける仮引数も対象）
    for (size_t i = 0; i < call.args.size(); ++i) {
        reject_capturing_closure_arg(*call.args[i], i, func_name);
    }

    // 引数の数チェック（デフォルト引数を考慮）
    size_t arg_count = call.args.size();
    size_t param_count = sym->param_types.size();
    size_t required_count = sym->required_params;

    if (arg_count < required_count || arg_count > param_count) {
        if (required_count == param_count) {
            error(current_span_,
                  i18n::msgf(i18n::MsgId::TcGenericFunctionExpectsArguments, func_name,
                             std::to_string(param_count), std::to_string(arg_count)));
        } else {
            error(current_span_,
                  i18n::msgf(i18n::MsgId::TcGenericFunctionExpectsArguments2, func_name,
                             std::to_string(required_count), std::to_string(param_count),
                             std::to_string(arg_count)));
        }
        return ast::make_error();
    }

    // 型パラメータの推論（宣言型と実引数型を構造再帰でマッチし、宣言側の型変数へ実引数の対応部分型を束縛する。generic/binding.cpp）
    // R3: 従来は「T」「Box<T>」「Node<T>*」の3ケースを個別に扱い、裸の型変数へのポインタ「T*」・配列「T[]」・多段「T**」が漏れて型未解決のままcodegenに落ちSIGSEGVしていた
    // 明示型引数（mapv<int, double>等）を先に束縛する（束縛は先勝ちなので明示指定が推論結果より優先され、従来の推論結果上書きによる明示指定の喪失も防ぐ）
    GenericBinding binding;
    for (size_t i = 0; i < explicit_args.size() && i < type_params.size(); ++i) {
        binding.types[type_params[i]] = explicit_args[i];
        binding.sources[type_params[i]] = -1;
    }
    std::vector<bool> diagnosed;
    const bool binding_conflict =
        infer_generic_bindings(func_name, /*is_method=*/false, type_params, sym->param_types,
                               call.args, arg_types, binding, diagnosed);
    auto& inferred_types = binding.types;

    // 引数位置に現れる型パラメータが束縛できなかった場合は診断で停止する（従来は無診断のままmonoが既定intで偽特殊化し、double/longはゴミ値・stringはSIGSEGVになっていた）
    // 戻り値型にのみ現れる型パラメータは代入先からの単相化時推論に委ねる従来挙動を維持する
    for (const auto& param_name : type_params) {
        if (inferred_types.count(param_name) > 0)
            continue;
        for (size_t i = 0; i < arg_types.size() && i < sym->param_types.size(); ++i) {
            if (mentions_param(sym->param_types[i], param_name)) {
                error(current_span_,
                      i18n::msgf(i18n::MsgId::TcCannotInferTypeParameter, param_name, func_name));
                return ast::make_error();
            }
        }
    }

    // 推論済みの束縛で置換した仮引数型と実引数型の整合を検査する（従来は先勝ちの束縛と食い違う後続の実引数を黙って無視し、second(1, "two")のintへ文字列ポインタが渡りゴミ値になっていた）。
    // 型パラメータへ直接渡る実引数の暗黙変換は変換Castとして挿入され、実引数型から推論し直す単相化も同じ束縛を得る
    const bool arg_mismatch =
        check_generic_call_args(func_name, /*is_method=*/false, type_params, sym->param_types,
                                call.args, arg_types, binding, diagnosed);
    if (binding_conflict || arg_mismatch) {
        // 矛盾した束縛から戻り値型を決めると代入先等で二次的な型エラーが連鎖するため、呼び出し式はエラー型にする
        return ast::make_error();
    }

    // 推論された型情報を保存（後でモノモーフィゼーションで使用）
    if (!inferred_types.empty()) {
        call.inferred_type_args = inferred_types;

        // 順序付き型引数を設定（明示型引数で事前設定済みの場合があるため再構築する）
        call.ordered_type_args.clear();
        for (const auto& param_name : type_params) {
            auto it = inferred_types.find(param_name);
            if (it != inferred_types.end()) {
                call.ordered_type_args.push_back(it->second);
            }
        }
    }

    // 型制約チェック
    auto constraint_it = generic_function_constraints_.find(func_name);
    if (constraint_it != generic_function_constraints_.end()) {
        for (const auto& generic_param : constraint_it->second) {
            if (!generic_param.constraints.empty()) {
                auto inferred_it = inferred_types.find(generic_param.name);
                if (inferred_it != inferred_types.end()) {
                    std::string actual_type = ast::type_to_string(*inferred_it->second);
                    if (!check_type_constraints(actual_type, generic_param.constraints)) {
                        std::string constraints_str;
                        for (size_t i = 0; i < generic_param.constraints.size(); ++i) {
                            if (i > 0)
                                constraints_str += " + ";
                            constraints_str += generic_param.constraints[i];
                        }
                        error(current_span_,
                              i18n::msgf(i18n::MsgId::TcTypeDoesNotSatisfyConstraint, actual_type,
                                         constraints_str, generic_param.name, func_name));
                    }
                }
            }
        }
    }

    // 境界なしの型パラメータの値を本体で比較している関数へ、インターフェース値へ到達する型を束縛する呼び出しを拒否する。
    // 単相化後の比較がインターフェース値の比較になり、バックエンドごとの素の表現比較で結果が分裂するため（境界付きはEq等の制約検査で拒否される）
    auto compare_it = generic_unbounded_compare_ops_.find(func_name);
    if (compare_it != generic_unbounded_compare_ops_.end()) {
        for (const auto& [param_name, op] : compare_it->second) {
            auto inferred_it = inferred_types.find(param_name);
            if (inferred_it == inferred_types.end() || !inferred_it->second) {
                continue;
            }
            const std::string iface = interface_reached_by_builtin_eq(inferred_it->second);
            if (!iface.empty()) {
                error(current_span_,
                      i18n::msgf(i18n::MsgId::TcGenericComparisonOnInterfaceValue, func_name,
                                 ast::type_to_string(*inferred_it->second), param_name, op, iface));
            }
        }
    }

    // 戻り値の型を置換
    std::string return_type_str = ast::type_to_string(*sym->return_type);
    auto it = inferred_types.find(return_type_str);
    if (it != inferred_types.end()) {
        debug::tc::log(debug::tc::Id::Resolved,
                       "Generic call " + func_name + " returns " + ast::type_to_string(*it->second),
                       debug::Level::Debug);
        return it->second;
    }

    // 戻り値型がジェネリック構造体の場合
    if (sym->return_type && sym->return_type->kind == ast::TypeKind::Struct &&
        !sym->return_type->type_args.empty()) {
        bool needs_substitution = false;
        std::vector<ast::TypePtr> new_type_args;

        for (const auto& type_arg : sym->return_type->type_args) {
            if (type_arg) {
                std::string arg_str = ast::type_to_string(*type_arg);
                auto subst_it = inferred_types.find(arg_str);
                if (subst_it != inferred_types.end()) {
                    new_type_args.push_back(subst_it->second);
                    needs_substitution = true;
                } else {
                    new_type_args.push_back(type_arg);
                }
            }
        }

        if (needs_substitution) {
            auto new_return_type = std::make_shared<ast::Type>(ast::TypeKind::Struct);
            new_return_type->name = sym->return_type->name;
            new_return_type->type_args = std::move(new_type_args);

            debug::tc::log(
                debug::tc::Id::Resolved,
                "Generic call " + func_name + " returns " + ast::type_to_string(*new_return_type),
                debug::Level::Debug);

            return new_return_type;
        }
    }

    // 複合戻り値型（U[]・U*等）の型パラメータを推論結果で置換する（従来は未置換のU[]のまま返り、呼び出し式の型が崩れて単相化の代入先推論も効かなかった）
    if (sym->return_type && !inferred_types.empty()) {
        std::vector<ast::TypePtr> ordered;
        bool all_inferred = true;
        for (const auto& param_name : type_params) {
            auto ord_it = inferred_types.find(param_name);
            if (ord_it == inferred_types.end()) {
                all_inferred = false;
                break;
            }
            ordered.push_back(ord_it->second);
        }
        if (all_inferred) {
            return substitute_generic_type(sym->return_type, type_params, ordered);
        }
    }

    return sym->return_type;
}

ast::TypePtr TypeChecker::substitute_generic_type(ast::TypePtr type,
                                                  const std::vector<std::string>& generic_params,
                                                  const std::vector<ast::TypePtr>& type_args) {
    if (!type)
        return type;

    // 型パラメータ名に一致するか確認
    // （Generic kindの型はtype_to_stringが "<T>" 形式になるため名前でも比較する）
    std::string type_name = ast::type_to_string(*type);
    for (size_t i = 0; i < generic_params.size() && i < type_args.size(); ++i) {
        if (type_name == generic_params[i] || type->name == generic_params[i]) {
            return type_args[i];
        }
    }

    // 複合型の場合は再帰的に処理
    if (type->kind == ast::TypeKind::Pointer || type->kind == ast::TypeKind::Reference) {
        auto new_type = std::make_shared<ast::Type>(type->kind);
        new_type->element_type =
            substitute_generic_type(type->element_type, generic_params, type_args);
        return new_type;
    }

    if (type->kind == ast::TypeKind::Array) {
        auto new_type = std::make_shared<ast::Type>(ast::TypeKind::Array);
        new_type->element_type =
            substitute_generic_type(type->element_type, generic_params, type_args);
        new_type->array_size = type->array_size;
        return new_type;
    }

    // 関数ポインタの場合は戻り値型・引数型を再帰的に置換（U*(T)等のfnptrシグネチャ内の型パラメータ）
    if (type->kind == ast::TypeKind::Function) {
        auto new_type = std::make_shared<ast::Type>(ast::TypeKind::Function);
        new_type->name = type->name;
        new_type->return_type =
            substitute_generic_type(type->return_type, generic_params, type_args);
        for (const auto& p : type->param_types) {
            new_type->param_types.push_back(substitute_generic_type(p, generic_params, type_args));
        }
        return new_type;
    }

    // ジェネリック構造体の場合
    if (type->kind == ast::TypeKind::Struct && !type->type_args.empty()) {
        auto new_type = std::make_shared<ast::Type>(ast::TypeKind::Struct);
        new_type->name = type->name;
        for (const auto& arg : type->type_args) {
            new_type->type_args.push_back(substitute_generic_type(arg, generic_params, type_args));
        }
        return new_type;
    }

    return type;
}

bool TypeChecker::check_constraint(const std::string& /* type_param */,
                                   const ast::TypePtr& arg_type,
                                   const ast::GenericParam& constraint) {
    if (constraint.constraints.empty()) {
        return true;
    }

    std::string actual_type = ast::type_to_string(*arg_type);
    return check_type_constraints(actual_type, constraint.constraints);
}

// type_implements_interface と check_type_constraints は private メンバ関数として
// utils.cpp に実装

}  // namespace cm
