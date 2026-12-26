// ============================================================
// TypeChecker 実装 - 関数本体の検査（check_function）・組み込みprintln/printの登録・関数の重複定義検査
// ============================================================

#include "internal/base/i18n.hpp"
#include "internal/types/type_checker.hpp"

#include <cstdint>
#include <string>
#include <utility>
#include <vector>

namespace cm {

// 文列の終端判定（実装はstmt.cpp。H6のreturn網羅解析で使用）
bool cm_stmts_terminate(const std::vector<ast::StmtPtr>& stmts, bool for_function);

std::string TypeChecker::declaration_origin(Span pos, const void* identity) const {
    if (pos.is_empty()) {
        // 位置を持たない合成宣言は再出現しないため、宣言ごとに別の位置として扱う
        return "#" + std::to_string(reinterpret_cast<std::uintptr_t>(identity));
    }
    if (source_origin_) {
        return source_origin_->key(pos.start);
    }
    return "@" + std::to_string(pos.start);
}

bool TypeChecker::record_function_definition(const std::string& name, const std::string& sig,
                                             Span pos, const void* identity) {
    auto& sites = function_decl_sites_[name];
    // 元ソース上の同じ位置の定義はモジュール展開による再出現であり、重複定義ではない
    if (!sites.definition_origins.insert(declaration_origin(pos, identity)).second) {
        return false;
    }
    if (sites.definition_origins.size() == 1) {
        sites.definition_sig = sig;
        if (sites.extern_origins.empty()) {
            return true;
        }
        error(pos, i18n::msgf(i18n::MsgId::TypeFunctionDefinedAndExtern, name));
        return false;
    }
    if (sig != sites.definition_sig) {
        error(pos, i18n::msgf(i18n::MsgId::TypeFunctionIsAlreadyDefinedWith, name));
    } else {
        error(pos, i18n::msgf(i18n::MsgId::TypeFunctionAlreadyDefined, name));
    }
    return false;
}

void TypeChecker::record_extern_function(const std::string& name, Span pos, const void* identity) {
    auto& sites = function_decl_sites_[name];
    // 同名のextern宣言どうし（再宣言・モジュール展開による再出現）は許容する
    if (!sites.extern_origins.insert(declaration_origin(pos, identity)).second) {
        return;
    }
    if (!sites.definition_origins.empty()) {
        error(pos, i18n::msgf(i18n::MsgId::TypeFunctionDefinedAndExtern, name));
    }
}

void TypeChecker::register_println() {
    // printlnは可変引数で、0個以上の引数を取る
    scopes_.global().define_function("println", {}, ast::make_void(), 0);
}

void TypeChecker::register_print() {
    // printは1個の引数を取る
    scopes_.global().define_function("print", {ast::make_void()}, ast::make_void(), 1);
}

void TypeChecker::check_function(ast::FunctionDecl& func) {
    // キャプチャ付きクロージャ変数の追跡は関数単位（V5〜V7の診断用）
    closure_vars_.clear();

    // #[test]テストベンチはDUTの外部として入力ポートを駆動できる（R16の入力ポート代入診断の除外）
    in_test_function_ = false;
    for (const auto& attr : func.attributes) {
        if (attr.name == "test") {
            in_test_function_ = true;
            break;
        }
    }

    // #[test] 関数は「引数なし・戻り値void」に限定する（SVテストベンチ/JITテストランナーの両方が前提とするシグネチャ）
    for (const auto& attr : func.attributes) {
        if (attr.name == "test") {
            if (!func.params.empty()) {
                error(func.name_span,
                      i18n::msgf(i18n::MsgId::TypeTestFunctionCannotTakeParameters, func.name));
            }
            if (!func.return_type || func.return_type->kind != ast::TypeKind::Void) {
                error(func.name_span,
                      i18n::msgf(i18n::MsgId::TypeTestFunctionMustReturnVoid, func.name));
            }
            break;
        }
    }

    // コンパイラが生成するスタートアップコード（_start）はmainを引数なしで呼ぶため、その出力先では仮引数を持つmainを拒否する（baremetal-arm）
    // 渡す値が無い仮引数へ0やnullを渡すと、スライスやポインタ、ポインタで渡す大きな構造体の仮引数はアドレス0を読むため、黙って誤った値になる
    // プログラムが_startを定義した場合は生成しない（利用者の_startがmainを呼ぶ）ため対象外
    if (main_called_without_arguments_ && func.name == "main" && !func.is_extern &&
        !func.params.empty()) {
        auto start_sites = function_decl_sites_.find("_start");
        const bool defines_start = start_sites != function_decl_sites_.end() &&
                                   !start_sites->second.definition_origins.empty();
        if (!defines_start) {
            error(func.name_span,
                  i18n::msg(i18n::MsgId::TypeMainCannotTakeParametersOnBaremetalArm));
        }
    }

    scopes_.push();

    generic_context_.clear();
    if (!func.generic_params.empty()) {
        for (const auto& param : func.generic_params) {
            // 境界インターフェイス（<T: Shape>等）はgeneric_params_v2側に保持されるため、名前で引いてコンテキストへ伝搬する
            std::vector<std::string> bounds;
            for (const auto& gp : func.generic_params_v2) {
                if (gp.name == param && gp.is_type()) {
                    bounds = gp.type_constraint.interfaces;
                    break;
                }
            }
            generic_context_.add_type_param(param, bounds);
            scopes_.current().define(param, ast::make_named(param));
            debug::tc::log(debug::tc::Id::Resolved, "Added generic type param: " + param,
                           debug::Level::Trace);
        }
    }

    current_return_type_ = resolve_typedef(func.return_type);
    if (!is_valid_type(func.return_type)) {
        error(func.name_span, i18n::msgf(i18n::MsgId::TcUndefinedReturnTypeFunction,
                                         ast::type_to_string(*func.return_type), func.name));
    }
    if (generic_context_.has_type_param(ast::type_to_string(*func.return_type))) {
        current_return_type_ = func.return_type;
    }

    // R8: デフォルト引数式のパラメータ参照を診断する（パラメータをスコープへ定義する前に検査する）
    check_default_param_refs(func.params, func.name_span);

    for (auto& param : func.params) {
        if (!is_valid_type(param.type)) {
            error(func.name_span,
                  i18n::msgf(i18n::MsgId::TcUndefinedParameterTypeParameterFunction,
                             ast::type_to_string(*param.type), param.name, func.name));
        }
        auto resolved_type = resolve_typedef(param.type);
        if (generic_context_.has_type_param(ast::type_to_string(*param.type))) {
            resolved_type = param.type;
        }
        define_parameter(param, resolved_type, func.name_span);
        // パラメータは初期化されているとみなす
        mark_variable_initialized(param.name);
        // デフォルト引数式へ型を注釈する（typed-hir-single-source 第2段。期待型=パラメータ型）
        if (param.default_value) {
            infer_type_expecting(*param.default_value, resolved_type);
        }
    }

    for (auto& stmt : func.body) {
        check_statement(*stmt);
    }

    // Lint警告が有効な場合のみチェック
    if (enable_lint_warnings_) {
        // 関数終了時にconst推奨警告をチェック
        check_const_recommendations();

        // 未使用変数チェック (W001)
        check_unused_variables();
    }

    // H6: return網羅解析。非void関数の一部経路が値を返さずに末尾へ到達する場合を警告する。
    // 到達した経路は戻り型のゼロ値を返すが、多くは書き漏れのためcheck/lintに限らずrun/compileでも常に診断する
    bool is_non_void = func.return_type && func.return_type->kind != ast::TypeKind::Void &&
                       func.return_type->kind != ast::TypeKind::Inferred;
    bool exempt = func.is_extern || func.is_always || func.is_async || func.body.empty() ||
                  func.name == "main";
    if (is_non_void && !exempt && !cm_stmts_terminate(func.body, true)) {
        // H6段階3: --strict（check/lint --strict）ではエラーへ昇格する。それ以外は警告のまま
        if (enable_naming_check_) {
            error(func.name_span, i18n::msgf(i18n::MsgId::TypeNotAllPathsReturn, func.name));
        } else {
            warning(func.name_span, i18n::msgf(i18n::MsgId::TypeNotAllPathsReturn, func.name));
        }
    }

    // 初期化追跡をクリア（次の関数用）
    initialized_variables_.clear();

    scopes_.pop();
    current_return_type_ = nullptr;
}

void TypeChecker::define_parameter(const ast::Param& param, ast::TypePtr type, Span fallback_span) {
    const Span decl_span = param.name_span.is_empty() ? fallback_span : param.name_span;
    // 引数どうしは同じスコープの宣言なので、同名の引数の重複はエラーにする（本体の直下も同じスコープのため、引数と同名の本体の直下の宣言はcheck_letが再宣言として診断する）
    // 名前の無い引数（extern宣言の型だけの引数）は変数の宣言ではないため対象外
    if (!param.name.empty()) {
        // SVのプロセスの感度リスト（posedge clk / negedge rst_n）は、同名のグローバル信号そのものを指す書き方で新しい変数の宣言ではないため、グローバル変数を隠す警告の対象にしない
        // SV以外のターゲットで検査するとposedge/negedgeはキーワードにならず、同名の名前付きの型として届くため、宣言に書かれた型名でも判定する
        const auto is_edge_type = [](const ast::TypePtr& t) {
            return t && (t->kind == ast::TypeKind::Posedge || t->kind == ast::TypeKind::Negedge ||
                         t->name == "posedge" || t->name == "negedge");
        };
        const bool names_signal = is_edge_type(type) || is_edge_type(param.type);
        diagnose_redeclaration(param.name, decl_span, i18n::MsgId::TcDuplicateParameter,
                               !names_signal);
    }
    // 引数は未使用変数の警告の対象外のため、警告用のspanは空のまま登録する
    scopes_.current().define_variable(param.name, std::move(type), decl_span,
                                      param.qualifiers.is_const);
}

}  // namespace cm
