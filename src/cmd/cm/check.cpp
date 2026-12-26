// check/lintコマンド: 複数ファイルを走査して構文・型・Lint診断を実行する。
// ファイル単位の失敗はそのファイルのエラーとして数え、全体の走査は継続する（例外境界はファイル単位）

#include "driver.hpp"
#include "frontend.hpp"
#include "internal/base/diag/emitter.hpp"
#include "internal/base/i18n.hpp"
#include "internal/base/source/location.hpp"
#include "internal/lint/config.hpp"
#include "internal/module/resolver.hpp"
#include "internal/preprocessor/conditional.hpp"
#include "internal/syntax/ast/target_filtering_visitor.hpp"
#include "internal/syntax/lexer/lexer.hpp"
#include "internal/syntax/parser/parser.hpp"
#include "internal/types/type_checker.hpp"

#include <fstream>
#include <iostream>
#include <regex>
#include <set>
#include <sstream>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

namespace cm::driver {

using cli::Command;

int run_check(const cli::Options& opts) {
    if (opts.input_files.empty()) {
        std::cerr << i18n::msg(i18n::MsgId::CliNoInputFileOrDirectory);
        return 1;
    }

    // 設定ファイルを読み込み（除外パターンを収集前に反映する）
    lint::ConfigLoader config;
    if (config.find_and_load(".")) {
        if (opts.verbose) {
            std::cout << i18n::msgf(i18n::MsgId::CliConfigFile, config.config_path());
        }
    }

    // ファイルを収集（設定のexcludeはディレクトリ走査にのみ適用）
    auto cm_files = collect_cm_files(opts.input_files, opts.recursive, opts.exclude_patterns,
                                     config.excludes());

    if (cm_files.empty()) {
        std::cerr << i18n::msg(i18n::MsgId::CliNoCmFilesFoundTo);
        return 1;
    }

    if (opts.verbose) {
        std::cout << i18n::msgf(i18n::MsgId::CliFilesToCheckFileS, cm_files.size());
        for (const auto& f : cm_files) {
            std::cout << "  - " << f << "\n";
        }
        std::cout << "\n";
    }

    // 各ファイルをチェック
    int total_errors = 0;
    int total_warnings = 0;
    int files_checked = 0;

    for (const auto& file : cm_files) {
        try {
            auto file_result = read_file(file);
            if (!file_result.success) {
                std::cerr << file_result.error_message << "\n";
                total_errors++;
                continue;
            }
            std::string code = std::move(file_result.content);

            // //! platform: ディレクティブ検出
            std::string platform_directive = parse_platform_directive(code);
            bool is_baremetal_file = is_baremetal_platform(platform_directive);

            // フロントエンド（import展開・条件コンパイル・字句・構文解析。共有パイプライン frontend.cpp）
            cli::FrontendParams fparams;
            fparams.input_file = file;
            fparams.defines = opts.defines;
            fparams.test_mode = opts.test_mode;
            fparams.debug = opts.debug;
            auto front = cli::run_frontend(fparams, std::move(code));

            if (!front.internal_error_stage.empty()) {
                std::cerr << i18n::msgf(i18n::MsgId::CliInternalError, front.internal_error_stage,
                                        front.internal_error);
                total_errors++;
                continue;
            }
            if (!front.preprocess_ok) {
                // R14: 位置情報付きの構文エラーはsyntax errorとして表示する（ファイル名は位置情報に含まれる）
                if (front.preprocess_error_has_location) {
                    std::cerr << i18n::msgf(i18n::MsgId::CliSyntaxError, front.preprocess_error);
                } else {
                    std::cerr << i18n::msgf(i18n::MsgId::CliPreprocessorError, file,
                                            front.preprocess_error);
                }
                total_errors++;
                continue;
            }
            code = front.code;
            auto& preprocess_result = front.preprocess;
            auto& program = front.program;

            // コンパイルと同様に、テストモード以外では #[test] 宣言を除去する（#[test] 関数だけが参照するシンボルの誤検出を防ぐ）
            {
                Target lint_target = front.is_sv ? Target::SV : Target::Native;
                ast::TargetFilteringVisitor target_filter(lint_target, opts.test_mode);
                target_filter.visit(program);
            }

            if (!front.parse_ok) {
                // 診断表示はDiagnosticEmitterへ一元化（source_map写像・参照ファイル読込を含む。X5）
                DiagnosticEmitter emitter(code, file, &preprocess_result.source_map);
                emitter.emit_all(front.parser_diagnostics);
                total_errors += front.parser_diagnostics.size();
                continue;
            }

            // 型チェック
            TypeChecker checker;
            // 重複定義の検査でモジュール展開による同一宣言の再出現を見分けるため、元ソース位置の写像を渡す
            checker.set_source_origin(code, &preprocess_result.source_map);
            checker.set_sv_platform(front.is_sv);  // SV入力ポート代入検査（R16）
            // 同名のグローバル変数の宣言が同じファイルにあるかを判定できるよう、ファイルごとの範囲を渡す
            checker.set_module_ranges(&preprocess_result.module_ranges);
            // check/lintではLint警告（W001等）を有効化する
            checker.set_enable_lint_warnings(true);
            // --strict指定時は宣言の命名規則チェック（L001）を有効化
            if (opts.force_check) {
                checker.set_enable_naming_check(true);
            }
            bool type_check_ok = checker.check(program);
            (void)type_check_ok;  // 警告抑制：将来のエラー処理で使用予定

            // 診断表示はDiagnosticEmitterへ一元化（従来はsource_map未適用で展開後の行番号を表示していた）
            DiagnosticEmitter emitter(code, file, &preprocess_result.source_map);
            const SourceLocationManager& loc_mgr = emitter.location_manager();

            // インラインコメントによる無効化を解析
            config.clear_line_disables();
            config.parse_disable_comments(code);

            for (const auto& diag : checker.diagnostics()) {
                // 注記（再宣言の以前の宣言の位置など、直前の診断の補足）はそのまま表示し、エラー・警告の件数には数えない
                if (diag.severity == DiagKind::Note) {
                    emitter.emit(diag, "note");
                    continue;
                }

                // ルールIDを抽出 (メッセージ末尾の [W001] や [L100] など)。
                // 誤爆防止のため「メッセージ末尾」かつ「英字1-3字+数字2-4桁」の形式に限定する（[0:0] や int[3] 等の型表記はルールIDではない）
                std::string rule_id;
                auto bracket_pos = diag.message.rfind('[');
                auto close_pos = diag.message.rfind(']');
                if (bracket_pos != std::string::npos && close_pos != std::string::npos &&
                    close_pos > bracket_pos && close_pos == diag.message.size() - 1) {
                    std::string candidate =
                        diag.message.substr(bracket_pos + 1, close_pos - bracket_pos - 1);
                    static const std::regex rule_pattern("^[A-Za-z]{1,3}[0-9]{2,4}$");
                    if (std::regex_match(candidate, rule_pattern)) {
                        rule_id = candidate;
                    }
                }

                // 設定で無効化されているルールはスキップ
                if (!rule_id.empty() && config.is_disabled(rule_id)) {
                    continue;
                }

                // インラインコメントで無効化されている行はスキップ
                if (!rule_id.empty()) {
                    auto line_col = loc_mgr.get_line_column(diag.span.start);
                    if (config.is_line_disabled(line_col.line, rule_id)) {
                        continue;
                    }
                }

                // 設定されたレベルに基づいて表示を決定
                std::string prefix;
                bool count_as_error = false;

                if (!rule_id.empty()) {
                    // 設定ファイルでレベルが指定されている場合
                    auto level = config.get_level(rule_id);
                    switch (level) {
                        case lint::RuleLevel::Error:
                            prefix = "error";
                            count_as_error = true;
                            break;
                        case lint::RuleLevel::Warning:
                            prefix = "warning";
                            break;
                        case lint::RuleLevel::Hint:
                            prefix = "hint";
                            break;
                        default:
                            prefix = "warning";
                            break;
                    }
                } else {
                    // ルールIDがない場合は元の診断レベルを使用
                    prefix = (diag.severity == DiagKind::Error) ? "error" : "warning";
                    count_as_error = (diag.severity == DiagKind::Error);
                }

                // 同じ位置・同じ本文の診断を既に表示していれば、件数にも数えない
                if (!emitter.emit(diag, prefix)) {
                    continue;
                }
                if (count_as_error) {
                    total_errors++;
                } else {
                    total_warnings++;
                }
            }

            // ベアメタルファイルの場合、ソースコード上で禁止関数呼び出しを検出
            if (is_baremetal_file && opts.command == Command::Lint) {
                static const std::vector<std::string> forbidden = {
                    "println", "print",  "printf",         "puts",         "putchar",
                    "malloc",  "free",   "calloc",         "realloc",      "exit",
                    "fopen",   "fclose", "fread",          "fwrite",       "socket",
                    "connect", "bind",   "pthread_create", "pthread_join",
                };
                // ソースコードの各行をスキャン
                std::istringstream scan(code);
                std::string scan_line;
                int line_num = 0;
                while (std::getline(scan, scan_line)) {
                    line_num++;
                    // コメント行はスキップ
                    auto trimmed = scan_line;
                    trimmed.erase(0, trimmed.find_first_not_of(" \t"));
                    if (trimmed.find("//") == 0)
                        continue;

                    for (const auto& func : forbidden) {
                        // "func_name(" パターンを検出
                        std::string pattern = func + "(";
                        auto fpos = scan_line.find(pattern);
                        if (fpos != std::string::npos) {
                            // 直前が英数字やアンダースコアならスキップ（部分一致防止）
                            if (fpos > 0) {
                                char prev = scan_line[fpos - 1];
                                if (std::isalnum(prev) || prev == '_')
                                    continue;
                            }
                            std::cerr << i18n::msgf(i18n::MsgId::CliWarningIsNotAvailableIn, file,
                                                    line_num, func);
                            total_warnings++;
                        }
                    }
                }
            }

            files_checked++;

        } catch (const std::exception& e) {
            std::cerr << i18n::msgf(i18n::MsgId::CliException, file, e.what());
            total_errors++;
        }
    }

    // サマリー表示
    std::cout << i18n::msg(i18n::MsgId::CliCheckComplete);
    std::cout << i18n::msgf(i18n::MsgId::CliFiles, files_checked, cm_files.size());
    std::cout << i18n::msgf(i18n::MsgId::CliSWarnings, total_errors, total_warnings);

    return (total_errors > 0) ? 1 : 0;
}

}  // namespace cm::driver
