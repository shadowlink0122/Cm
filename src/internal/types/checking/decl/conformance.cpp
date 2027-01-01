// ============================================================
// TypeChecker 実装 - implのインターフェース適合性検査
// impl T for I が、Iの宣言する全メソッド・演算子を、戻り値型と引数（個数・型）の一致するシグネチャで実装しているかを診断する。
// 実装漏れはvtableの未定義エントリ、シグネチャ不一致は動的ディスパッチ時のABI不一致（ゴミ値・call型不一致トラップ）になるため、型検査で拒否する
// ============================================================

#include "internal/base/i18n.hpp"
#include "internal/types/type_checker.hpp"

#include <algorithm>
#include <optional>
#include <string>
#include <unordered_map>
#include <vector>

namespace cm {

namespace {

// 適合性検査の型照合文脈（インターフェースの型パラメータとその束縛）
struct ConformanceContext {
    const std::unordered_map<std::string, ast::TypePtr>& typedefs;
    // インターフェースの型パラメータ名
    std::vector<std::string> params;
    // 束縛済みの型（impl側の型。明示の型引数、未指定なら実装側シグネチャの初出の型で束縛する）
    std::unordered_map<std::string, ast::TypePtr> bound;
};

bool conformance_is_named(const ast::TypePtr& t) {
    return t && (t->kind == ast::TypeKind::Struct || t->kind == ast::TypeKind::Interface ||
                 t->kind == ast::TypeKind::Generic);
}

// 型がインターフェースの型パラメータ（型引数なしの裸名）か
bool conformance_is_param(const ConformanceContext& ctx, const ast::TypePtr& t) {
    if (!conformance_is_named(t) || !t->type_args.empty()) {
        return false;
    }
    for (const auto& p : ctx.params) {
        if (p == t->name) {
            return true;
        }
    }
    return false;
}

// typedef別名を実体へ展開する（宣言の型ノードは書き換えない。循環定義に備えて展開回数を制限する）
ast::TypePtr conformance_strip_alias(
    const ast::TypePtr& t, const std::unordered_map<std::string, ast::TypePtr>& typedefs) {
    ast::TypePtr cur = t;
    for (int i = 0; i < 32 && conformance_is_named(cur) && cur->type_args.empty(); ++i) {
        auto it = typedefs.find(cur->name);
        if (it == typedefs.end() || !it->second || it->second == cur) {
            break;
        }
        cur = it->second;
    }
    return cur;
}

// 名前空間修飾の有無だけが異なる同名（ns::Point と Point）は同じ型名とみなす
bool conformance_same_name(const std::string& a, const std::string& b) {
    if (a == b) {
        return true;
    }
    auto qualified_tail = [](const std::string& full, const std::string& tail) {
        return full.size() > tail.size() + 2 &&
               full.compare(full.size() - tail.size(), tail.size(), tail) == 0 &&
               full.compare(full.size() - tail.size() - 2, 2, "::") == 0;
    };
    return qualified_tail(a, b) || qualified_tail(b, a);
}

bool conformance_is_void(const ast::TypePtr& t) {
    return !t || t->kind == ast::TypeKind::Void;
}

// インターフェース側の型（expected）と実装側の型（actual）がシグネチャとして同一か。
// substituteが真の間はexpected側のインターフェース型パラメータを束縛で置換し、未束縛ならactualで束縛する。
// 数値型の暗黙変換などの代入互換は認めない（動的ディスパッチの呼び出し規約がインターフェースの宣言型で固定されるため）
bool conformance_type_matches(const ast::TypePtr& expected, const ast::TypePtr& actual,
                              ConformanceContext& ctx, bool substitute, int depth) {
    // 異常に深い型は照合を打ち切る（正当なコードを誤って拒否しない側に倒す）
    if (depth > 64) {
        return true;
    }
    if (substitute && conformance_is_param(ctx, expected)) {
        auto it = ctx.bound.find(expected->name);
        if (it == ctx.bound.end() || !it->second) {
            ctx.bound[expected->name] = actual;
            return true;
        }
        // 束縛先はimpl側の型なので、以降はパラメータ置換せずに比較する
        return conformance_type_matches(it->second, actual, ctx, false, depth + 1);
    }

    const ast::TypePtr e = conformance_strip_alias(expected, ctx.typedefs);
    const ast::TypePtr a = conformance_strip_alias(actual, ctx.typedefs);
    if (conformance_is_void(e) || conformance_is_void(a)) {
        return conformance_is_void(e) && conformance_is_void(a);
    }
    if (e->kind == ast::TypeKind::Error || a->kind == ast::TypeKind::Error) {
        // 型エラーは別の診断で報告済みのため、ここでは重ねて報告しない
        return true;
    }

    if (conformance_is_named(e) && conformance_is_named(a)) {
        if (!conformance_same_name(e->name, a->name) ||
            e->type_args.size() != a->type_args.size()) {
            return false;
        }
        for (size_t i = 0; i < e->type_args.size(); ++i) {
            if (!conformance_type_matches(e->type_args[i], a->type_args[i], ctx, substitute,
                                          depth + 1)) {
                return false;
            }
        }
        return true;
    }
    if (e->kind != a->kind) {
        return false;
    }
    switch (e->kind) {
        case ast::TypeKind::Pointer:
        case ast::TypeKind::Reference:
            return conformance_type_matches(e->element_type, a->element_type, ctx, substitute,
                                            depth + 1);
        case ast::TypeKind::Array:
            if (e->array_size != a->array_size || e->size_param_name != a->size_param_name ||
                e->dimensions != a->dimensions) {
                return false;
            }
            return conformance_type_matches(e->element_type, a->element_type, ctx, substitute,
                                            depth + 1);
        case ast::TypeKind::Function:
            if (e->param_types.size() != a->param_types.size()) {
                return false;
            }
            for (size_t i = 0; i < e->param_types.size(); ++i) {
                if (!conformance_type_matches(e->param_types[i], a->param_types[i], ctx, substitute,
                                              depth + 1)) {
                    return false;
                }
            }
            return conformance_type_matches(e->return_type, a->return_type, ctx, substitute,
                                            depth + 1);
        default:
            break;
    }
    if (e->is_primitive()) {
        // プリミティブ型はkindの一致で同一
        return true;
    }
    // ユニオン等のその他の型は表示名で比較する
    return ast::type_to_string(*e) == ast::type_to_string(*a);
}

// 表示用に、インターフェース側の型の型パラメータを束縛済みの型へ置換した型を作る（元の型ノードは書き換えない）
ast::TypePtr conformance_substitute(const ast::TypePtr& t, const ConformanceContext& ctx,
                                    int depth) {
    if (!t || depth > 64) {
        return t;
    }
    if (conformance_is_param(ctx, t)) {
        auto it = ctx.bound.find(t->name);
        if (it != ctx.bound.end() && it->second) {
            return it->second;
        }
        // 未束縛の組み込み型パラメータ（<T>表記）はユーザーの書く裸名で表示する
        return ast::make_named(t->name);
    }
    if (!t->type_args.empty()) {
        auto copy = std::make_shared<ast::Type>(*t);
        for (auto& arg : copy->type_args) {
            arg = conformance_substitute(arg, ctx, depth + 1);
        }
        return copy;
    }
    if (t->element_type &&
        (t->kind == ast::TypeKind::Pointer || t->kind == ast::TypeKind::Reference ||
         t->kind == ast::TypeKind::Array)) {
        auto copy = std::make_shared<ast::Type>(*t);
        copy->element_type = conformance_substitute(t->element_type, ctx, depth + 1);
        return copy;
    }
    return t;
}

std::string conformance_type_text(const ast::TypePtr& t) {
    return t ? ast::type_to_string(*t) : "void";
}

// シグネチャの表示（メソッドは「int f(int, string)」、演算子は「operator bool ==(Point)」の形）
std::string conformance_signature_text(const std::string& name, bool is_operator,
                                       const ast::TypePtr& return_type,
                                       const std::vector<ast::TypePtr>& params) {
    std::string s = is_operator ? "operator " + conformance_type_text(return_type) + " " + name
                                : conformance_type_text(return_type) + " " + name;
    s += "(";
    for (size_t i = 0; i < params.size(); ++i) {
        if (i > 0) {
            s += ", ";
        }
        s += conformance_type_text(params[i]);
    }
    s += ")";
    return s;
}

std::string conformance_operator_symbol(ast::OperatorKind op) {
    switch (op) {
        case ast::OperatorKind::Eq:
            return "==";
        case ast::OperatorKind::Ne:
            return "!=";
        case ast::OperatorKind::Lt:
            return "<";
        case ast::OperatorKind::Gt:
            return ">";
        case ast::OperatorKind::Le:
            return "<=";
        case ast::OperatorKind::Ge:
            return ">=";
        case ast::OperatorKind::Add:
            return "+";
        case ast::OperatorKind::Sub:
            return "-";
        case ast::OperatorKind::Mul:
            return "*";
        case ast::OperatorKind::Div:
            return "/";
        case ast::OperatorKind::Mod:
            return "%";
        case ast::OperatorKind::BitAnd:
            return "&";
        case ast::OperatorKind::BitOr:
            return "|";
        case ast::OperatorKind::BitXor:
            return "^";
        case ast::OperatorKind::Shl:
            return "<<";
        case ast::OperatorKind::Shr:
            return ">>";
        case ast::OperatorKind::Neg:
            return "-";
        case ast::OperatorKind::Not:
            return "!";
        case ast::OperatorKind::BitNot:
            return "~";
    }
    return "?";
}

// 自動導出される比較演算子の基本演算子（!= は ==、> / <= / >= は < から導出されるため、基本演算子の実装で要求を満たす）
std::optional<ast::OperatorKind> conformance_derived_base(ast::OperatorKind op) {
    switch (op) {
        case ast::OperatorKind::Ne:
            return ast::OperatorKind::Eq;
        case ast::OperatorKind::Gt:
        case ast::OperatorKind::Le:
        case ast::OperatorKind::Ge:
            return ast::OperatorKind::Lt;
        default:
            return std::nullopt;
    }
}

const ast::FunctionDecl* conformance_find_method(const ast::ImplDecl& impl,
                                                 const std::string& name) {
    for (const auto& m : impl.methods) {
        if (m && m->name == name) {
            return m.get();
        }
    }
    return nullptr;
}

const ast::OperatorImpl* conformance_find_operator(const ast::ImplDecl& impl,
                                                   ast::OperatorKind op) {
    for (const auto& o : impl.operators) {
        if (o && o->op == op) {
            return o.get();
        }
    }
    return nullptr;
}

// 組み込みインターフェースの演算子キー（"==" 等）から演算子種別を引く（Eq/Ord/Add等の演算子インターフェース用）
std::optional<ast::OperatorKind> conformance_builtin_operator(const std::string& symbol) {
    static const ast::OperatorKind kCandidates[] = {
        ast::OperatorKind::Eq,     ast::OperatorKind::Lt,     ast::OperatorKind::Add,
        ast::OperatorKind::Sub,    ast::OperatorKind::Mul,    ast::OperatorKind::Div,
        ast::OperatorKind::Mod,    ast::OperatorKind::BitAnd, ast::OperatorKind::BitOr,
        ast::OperatorKind::BitXor, ast::OperatorKind::Shl,    ast::OperatorKind::Shr,
    };
    for (auto op : kCandidates) {
        if (conformance_operator_symbol(op) == symbol) {
            return op;
        }
    }
    return std::nullopt;
}

}  // namespace

void TypeChecker::check_impl_conformance(const ast::ImplDecl& impl, const std::string& type_name) {
    const std::string& iface_name = impl.interface_name;
    const Span impl_span = current_span_;

    ConformanceContext ctx{typedef_defs_, {}, {}};

    // 実装側メソッドのシグネチャを照合し、不一致なら期待（インターフェース側）と実際（impl側）を並べて診断する
    auto check_method_signature = [&](const std::string& name, const ast::TypePtr& expected_ret,
                                      const std::vector<ast::TypePtr>& expected_params,
                                      const ast::FunctionDecl& method) {
        std::vector<ast::TypePtr> actual_params;
        for (const auto& p : method.params) {
            actual_params.push_back(p.type);
        }
        bool ok = !method.is_static && expected_params.size() == actual_params.size();
        for (size_t i = 0; ok && i < expected_params.size(); ++i) {
            ok = conformance_type_matches(expected_params[i], actual_params[i], ctx, true, 0);
        }
        if (ok) {
            ok = conformance_type_matches(expected_ret, method.return_type, ctx, true, 0);
        }
        if (ok) {
            return;
        }
        std::vector<ast::TypePtr> shown_params;
        for (const auto& t : expected_params) {
            shown_params.push_back(conformance_substitute(t, ctx, 0));
        }
        std::string expected_text = conformance_signature_text(
            name, false, conformance_substitute(expected_ret, ctx, 0), shown_params);
        std::string actual_text =
            conformance_signature_text(name, false, method.return_type, actual_params);
        if (method.is_static) {
            actual_text = "static " + actual_text;
        }
        Span pos = method.name_span.is_empty() ? impl_span : method.name_span;
        error(pos, i18n::msgf(i18n::MsgId::TcImplMethodSignatureMismatch, type_name, name,
                              iface_name, expected_text, actual_text));
    };

    auto decl_it = interface_decls_.find(iface_name);
    if (decl_it != interface_decls_.end() && decl_it->second) {
        // ソース上で宣言されたインターフェース: 宣言の全メソッド・演算子が要求される
        const ast::InterfaceDecl& iface = *decl_it->second;
        ctx.params = iface.generic_params;
        // 明示の型引数（impl S for I<int> 等）で型パラメータを束縛する
        for (size_t i = 0; i < ctx.params.size() && i < impl.interface_type_args.size(); ++i) {
            if (impl.interface_type_args[i]) {
                ctx.bound[ctx.params[i]] = impl.interface_type_args[i];
            }
        }

        for (const auto& sig : iface.methods) {
            const ast::FunctionDecl* method = conformance_find_method(impl, sig.name);
            if (!method) {
                error(impl_span, i18n::msgf(i18n::MsgId::TcImplMissingInterfaceMethod, type_name,
                                            sig.name, iface_name));
                continue;
            }
            std::vector<ast::TypePtr> expected_params;
            for (const auto& p : sig.params) {
                expected_params.push_back(p.type);
            }
            check_method_signature(sig.name, sig.return_type, expected_params, *method);
        }

        for (const auto& op_sig : iface.operators) {
            const std::string symbol = conformance_operator_symbol(op_sig.op);
            const ast::OperatorImpl* op = conformance_find_operator(impl, op_sig.op);
            if (!op) {
                // 自動導出される演算子は基本演算子の実装で満たされる
                auto base = conformance_derived_base(op_sig.op);
                if (!base || !conformance_find_operator(impl, *base)) {
                    error(impl_span, i18n::msgf(i18n::MsgId::TcImplMissingInterfaceOperator,
                                                type_name, symbol, iface_name));
                }
                continue;
            }
            std::vector<ast::TypePtr> expected_params;
            for (const auto& p : op_sig.params) {
                expected_params.push_back(p.type);
            }
            std::vector<ast::TypePtr> actual_params;
            for (const auto& p : op->params) {
                actual_params.push_back(p.type);
            }
            // impl側の戻り値型省略は対象型を返す（register_implの演算子登録と同じ規則）
            const ast::TypePtr actual_ret = op->return_type ? op->return_type : impl.target_type;
            bool ok = expected_params.size() == actual_params.size();
            for (size_t i = 0; ok && i < expected_params.size(); ++i) {
                ok = conformance_type_matches(expected_params[i], actual_params[i], ctx, true, 0);
            }
            if (ok) {
                ok = conformance_type_matches(op_sig.return_type, actual_ret, ctx, true, 0);
            }
            if (ok) {
                continue;
            }
            std::vector<ast::TypePtr> shown_params;
            for (const auto& t : expected_params) {
                shown_params.push_back(conformance_substitute(t, ctx, 0));
            }
            error(impl_span,
                  i18n::msgf(i18n::MsgId::TcImplOperatorSignatureMismatch, type_name, symbol,
                             iface_name,
                             conformance_signature_text(
                                 symbol, true, conformance_substitute(op_sig.return_type, ctx, 0),
                                 shown_params),
                             conformance_signature_text(symbol, true, actual_ret, actual_params)));
        }
        return;
    }

    // 組み込みインターフェース（Eq/Ord/Add等の演算子インターフェースとClone/Hash/Debug/Display/Css）:
    // 組み込み登録のメンバ表が要求メンバである。型パラメータTは実装対象の型を表す
    auto builtin_it = interface_methods_.find(iface_name);
    if (builtin_it == interface_methods_.end()) {
        return;
    }
    auto gp_it = builtin_interface_generic_params_.find(iface_name);
    if (gp_it != builtin_interface_generic_params_.end()) {
        ctx.params = gp_it->second;
        for (const auto& p : ctx.params) {
            ctx.bound[p] = impl.target_type;
        }
    }
    // 診断順を安定させるためメンバ名順に検査する
    std::vector<std::string> members;
    for (const auto& entry : builtin_it->second) {
        members.push_back(entry.first);
    }
    std::sort(members.begin(), members.end());
    for (const auto& member : members) {
        const MethodInfo& info = builtin_it->second.at(member);
        if (auto op = conformance_builtin_operator(member)) {
            // 演算子インターフェースは右辺型・戻り値型が実装ごとに異なりうる（W * double 等）ため実装の有無だけを要求する
            if (!conformance_find_operator(impl, *op)) {
                error(impl_span, i18n::msgf(i18n::MsgId::TcImplMissingInterfaceOperator, type_name,
                                            member, iface_name));
            }
            continue;
        }
        const ast::FunctionDecl* method = conformance_find_method(impl, member);
        if (!method) {
            error(impl_span, i18n::msgf(i18n::MsgId::TcImplMissingInterfaceMethod, type_name,
                                        member, iface_name));
            continue;
        }
        check_method_signature(member, info.return_type, info.param_types, *method);
    }
}

}  // namespace cm
