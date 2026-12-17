// LLVMコード生成バックエンド: native/wasm/baremetal/uefi向け出力・no_std検査・
// モジュール別差分コンパイル（CM_MODULE_CODEGEN=1で有効。内容ハッシュキャッシュ+並列コード生成）・--run実行。
// 例外境界はコード生成呼び出しのtryに限定する

#include "cmd/cm/driver.hpp"
#include "internal/base/i18n.hpp"
#include "internal/mir/nodes.hpp"
#include "internal/mir/passes/validation/no_std_checker.hpp"

#ifdef CM_LLVM_ENABLED
#include "internal/codegen/llvm/monitoring/compilation_guard.hpp"
#include "internal/codegen/llvm/native/codegen.hpp"
#endif

#include <chrono>
#include <cstdlib>
#include <filesystem>
#include <iostream>
#include <optional>

#if !defined(_WIN32)
#include <sys/wait.h>
#endif

namespace cm::driver {

namespace {

// ベアメタル（ARM・x86）で -o を省略したときの出力ファイル
constexpr const char* kBaremetalDefaultOutput = "firmware.o";

// 2つのパスが同じファイルを指すか（まだ無いファイルも比べられるよう、存在する親ディレクトリまでを実体のパスへ解決して比べる）
bool same_file_path(const std::string& a, const std::string& b) {
    std::error_code ec;
    const auto absolute_a = std::filesystem::absolute(a, ec);
    if (ec) {
        return a == b;
    }
    const auto absolute_b = std::filesystem::absolute(b, ec);
    if (ec) {
        return a == b;
    }
    std::error_code ec_a;
    std::error_code ec_b;
    const auto canonical_a = std::filesystem::weakly_canonical(absolute_a, ec_a);
    const auto canonical_b = std::filesystem::weakly_canonical(absolute_b, ec_b);
    if (ec_a || ec_b) {
        return absolute_a.lexically_normal() == absolute_b.lexically_normal();
    }
    return canonical_a == canonical_b;
}

#ifdef CM_LLVM_ENABLED
// 失敗したコマンドの出力ファイルを消す
// 消すのはパスそのものが通常のファイルのときだけで、/dev/null などの特殊なファイルとシンボリックリンクは消さない（root で実行してもデバイスファイルを消さないため）
void remove_failed_output(const std::string& output) {
    std::error_code ec;
    if (std::filesystem::is_regular_file(std::filesystem::symlink_status(output, ec))) {
        std::filesystem::remove(output, ec);
    }
}

// --emit-linker-script の書き出しの結果からコマンドを失敗にするかを決め、失敗ならエラーを表示して出力ファイルを消す
// 対象は、書き出せなかった場合と、コンパイルの前に見分けられない同じファイル（大文字小文字を区別しないファイルシステムで、大文字小文字だけが違うパスなど）の場合
// オブジェクトファイルは書き出した後なので、失敗したコマンドの出力ファイルを残さない（make などが、失敗したコンパイルの出力を最新のものとして扱わないため）
bool reject_linker_script_result(cm::codegen::llvm_backend::LinkerScriptResult result,
                                 const std::string& linker_script, const std::string& output,
                                 const std::string& write_error) {
    if (result == cm::codegen::llvm_backend::LinkerScriptResult::WriteFailed) {
        remove_failed_output(output);
        std::cerr << i18n::msgf(i18n::MsgId::CliEmitLinkerScriptWriteFailed, linker_script,
                                write_error);
        return true;
    }
    // 既にあったファイルが、いま書いた出力ファイルそのものだった（コンパイルの前はどちらも無く、同じパスと判定できなかった）
    std::error_code ec;
    if (result == cm::codegen::llvm_backend::LinkerScriptResult::AlreadyExists &&
        std::filesystem::equivalent(linker_script, output, ec)) {
        remove_failed_output(output);
        std::cerr << i18n::msgf(i18n::MsgId::CliEmitLinkerScriptSameAsOutput, linker_script);
        return true;
    }
    return false;
}
#endif

}  // namespace

int resolve_linker_script_template(cli::Options& opts) {
    if (!opts.emit_linker_script) {
        return kExitSuccess;
    }
    // 雛形はオブジェクトファイルと組で使うため、オブジェクトを出力する cm compile でだけ受け付ける（cm run と cm test では黙って無視されていた）
    if (opts.command != cli::Command::Compile) {
        std::cerr << i18n::msg(i18n::MsgId::CliEmitLinkerScriptOnlyWithCompile);
        return kExitFailure;
    }
    // baremetal-arm専用（他のターゲットには書き出すリンカスクリプトの雛形が無い）
    if (opts.target != "baremetal-arm" && opts.target != "bm") {
        std::cerr << i18n::msgf(i18n::MsgId::CliEmitLinkerScriptNotSupportedOnTarget,
                                opts.target.empty() ? "native" : opts.target);
        return kExitFailure;
    }
    // 書き出し先は、PATHの指定があればそのパス、無ければ出力ファイルの隣の拡張子 .ld のパス
    const std::string output =
        opts.output_file.empty() ? std::string(kBaremetalDefaultOutput) : opts.output_file;
    if (opts.linker_script_path.empty()) {
        opts.linker_script_path = std::filesystem::path(output).replace_extension(".ld").string();
    }
    // 出力ファイルと同じパスへは書き出さない（-o fw.ld では、オブジェクトを書いた後に雛形が既にあるファイルとして扱われ、紛らわしい警告になっていた）
    if (same_file_path(opts.linker_script_path, output)) {
        std::cerr << i18n::msgf(i18n::MsgId::CliEmitLinkerScriptSameAsOutput,
                                opts.linker_script_path);
        return kExitFailure;
    }
    // 書き出し先のディレクトリが無い場合は、オブジェクトを書き出す前にエラーにする
    std::filesystem::path directory = std::filesystem::path(opts.linker_script_path).parent_path();
    if (directory.empty()) {
        directory = ".";
    }
    std::error_code ec;
    if (!std::filesystem::is_directory(directory, ec)) {
        std::cerr << i18n::msgf(i18n::MsgId::CliEmitLinkerScriptDirectoryNotFound,
                                opts.linker_script_path, directory.string());
        return kExitFailure;
    }
    // 書き出し先が既存のディレクトリの場合もエラーにする（既にあるファイルとして扱うと、雛形を書かずに「既存のファイルを残した」と警告するだけになる）
    if (std::filesystem::is_directory(opts.linker_script_path, ec)) {
        std::cerr << i18n::msgf(i18n::MsgId::CliEmitLinkerScriptIsDirectory,
                                opts.linker_script_path);
        return kExitFailure;
    }
    return kExitSuccess;
}

int emit_llvm(BuildContext& ctx, mir::MirProgram& mir) {
    cli::Options& opts = ctx.opts;
    (void)opts;
    const auto compile_start = ctx.compile_start;
    const auto phase_preprocess_ms = ctx.phase_preprocess_ms;
    const auto phase_parse_ms = ctx.phase_parse_ms;
    const auto phase_typecheck_ms = ctx.phase_typecheck_ms;
    const auto phase_hir_ms = ctx.phase_hir_ms;
    const auto phase_mir_ms = ctx.phase_mir_ms;
    const auto phase_opt_ms = ctx.phase_opt_ms;
    (void)mir;

#ifdef CM_LLVM_ENABLED
    if (opts.verbose) {
        std::cout << "=== LLVM Code Generation ===\n";
    }

    // LLVM バックエンドオプション設定
    cm::codegen::llvm_backend::LLVMCodeGen::Options llvm_opts;

    // ターゲット設定（別名は名前の表で正規化する。js・ts・web・sv は build.cpp で別のバックエンドへ振り分け済み）
    const std::optional<Target> target = opts.target.empty() ? std::optional<Target>(Target::Native)
                                                             : parse_target_name(opts.target);
    if (target == Target::Wasm) {
        llvm_opts.target = cm::codegen::llvm_backend::BuildTarget::Wasm;
        llvm_opts.format = cm::codegen::llvm_backend::LLVMCodeGen::OutputFormat::Executable;
    } else if (target == Target::UEFI) {
        llvm_opts.target = cm::codegen::llvm_backend::BuildTarget::BaremetalUEFI;
        llvm_opts.format = cm::codegen::llvm_backend::LLVMCodeGen::OutputFormat::ObjectFile;
    } else if (target == Target::BaremetalArm) {
        llvm_opts.target = cm::codegen::llvm_backend::BuildTarget::Baremetal;
        llvm_opts.format = cm::codegen::llvm_backend::LLVMCodeGen::OutputFormat::ObjectFile;
    } else if (target == Target::BaremetalX86) {
        llvm_opts.target = cm::codegen::llvm_backend::BuildTarget::BaremetalX86;
        llvm_opts.format = cm::codegen::llvm_backend::LLVMCodeGen::OutputFormat::ObjectFile;
    } else if (target != Target::Native) {
        std::cerr << i18n::msgf(i18n::MsgId::CliUnknownTarget, opts.target);
        std::cerr << i18n::msg(i18n::MsgId::CliValidTargetsNativeWasmJs);
        return 1;
    } else {
        llvm_opts.target = cm::codegen::llvm_backend::BuildTarget::Native;
        llvm_opts.format = cm::codegen::llvm_backend::LLVMCodeGen::OutputFormat::Executable;
    }

    // 出力ファイル設定
    if (opts.output_file.empty()) {
        if (llvm_opts.target == cm::codegen::llvm_backend::BuildTarget::Wasm) {
            llvm_opts.outputFile = "a.wasm";
        } else if (llvm_opts.target == cm::codegen::llvm_backend::BuildTarget::BaremetalUEFI) {
            llvm_opts.outputFile = "bootx64.efi";
        } else if (llvm_opts.target == cm::codegen::llvm_backend::BuildTarget::Baremetal ||
                   llvm_opts.target == cm::codegen::llvm_backend::BuildTarget::BaremetalX86) {
            llvm_opts.outputFile = kBaremetalDefaultOutput;
        } else {
            llvm_opts.outputFile = "a.out";
        }
    } else {
        llvm_opts.outputFile = opts.output_file;
    }

    // --emit-linker-script[=PATH]: リンカスクリプトの雛形を書き出す（書き出し先はコンパイルの前に resolve_linker_script_template で確定済み）
    // 指定が無ければ書き出さない（以前はカレントディレクトリの link.ld を無条件に上書きしていた）
    if (opts.emit_linker_script &&
        llvm_opts.target == cm::codegen::llvm_backend::BuildTarget::Baremetal) {
        llvm_opts.linkerScript = opts.linker_script_path;
    }

    // 最適化レベル
    llvm_opts.optimizationLevel = opts.optimization_level;
    llvm_opts.debugInfo = opts.debug;
    llvm_opts.verbose = opts.verbose || opts.debug;
    llvm_opts.verifyIR = true;

    // サニタイザ設定（値の妥当性はCLIパースで検証済み。ここではターゲット・OSとの組み合わせを検証する）
    for (const auto& sanitizer : opts.sanitizers) {
        const bool is_native = llvm_opts.target == cm::codegen::llvm_backend::BuildTarget::Native;
        const bool is_wasm = llvm_opts.target == cm::codegen::llvm_backend::BuildTarget::Wasm;
        const std::string target_name = opts.target.empty() ? "native" : opts.target;
        if (sanitizer == "address" || sanitizer == "thread" || sanitizer == "memory") {
            // ASan/TSan/MSanランタイムはネイティブ環境専用（wasm32-wasi向けが存在しない）
            if (!is_native) {
                std::cerr << i18n::msgf(i18n::MsgId::CliSanitizeNotSupportedOnTarget, sanitizer,
                                        target_name);
                std::cerr << i18n::msg(i18n::MsgId::CliSanitizeValidValues);
                return 1;
            }
#ifdef __APPLE__
            // MSanランタイムはLinux系のみ提供されている（compiler-rtにdarwin向けmsanが存在しない）
            if (sanitizer == "memory") {
                std::cerr << i18n::msg(i18n::MsgId::CliSanitizeMemoryLinuxOnly);
                return 1;
            }
#endif
            if (sanitizer == "address") {
                llvm_opts.sanitizeAddress = true;
            } else if (sanitizer == "thread") {
                llvm_opts.sanitizeThread = true;
            } else {
                llvm_opts.sanitizeMemory = true;
            }
        } else if (sanitizer == "bounds") {
            // trap方式でランタイム不要のためnative/wasm両対応（baremetal/uefiは対象外）
            if (!is_native && !is_wasm) {
                std::cerr << i18n::msgf(i18n::MsgId::CliSanitizeNotSupportedOnTarget, sanitizer,
                                        target_name);
                std::cerr << i18n::msg(i18n::MsgId::CliSanitizeValidValues);
                return 1;
            }
            llvm_opts.sanitizeBounds = true;
        } else if (sanitizer == "undefined") {
            // MIRレベル計装（build.cppで適用済み）。native/wasmのみ許可の検証だけ行う
            if (!is_native && !is_wasm) {
                std::cerr << i18n::msgf(i18n::MsgId::CliSanitizeNotSupportedOnTarget, sanitizer,
                                        target_name);
                std::cerr << i18n::msg(i18n::MsgId::CliSanitizeValidValues);
                return 1;
            }
        }
    }

    // LLVM コード生成
    try {
        // CompilationGuardの設定
        {
            auto& guard = cm::codegen::get_compilation_guard();
            guard.configure(opts.max_output_size);  // 最大出力サイズの設定
            if (opts.debug) {
                guard.set_debug_mode(true);
                guard.set_collect_statistics(true);
            }
        }

        cm::codegen::llvm_backend::LLVMCodeGen codegen(llvm_opts);

        // no_std環境でのOS依存機能チェック
        if (llvm_opts.target == cm::codegen::llvm_backend::BuildTarget::Baremetal ||
            llvm_opts.target == cm::codegen::llvm_backend::BuildTarget::BaremetalX86 ||
            llvm_opts.target == cm::codegen::llvm_backend::BuildTarget::BaremetalUEFI) {
            cm::mir::opt::NoStdChecker checker;
            // baremetal-x86はSSE無効のため浮動小数点を専用診断で拒否する（R18。UEFIはSSE有効で使用可能）
            const bool forbid_float =
                llvm_opts.target == cm::codegen::llvm_backend::BuildTarget::BaremetalX86;
            auto check_result = checker.check(mir, forbid_float);
            if (check_result.has_errors) {
                for (const auto& err : check_result.errors) {
                    std::cerr << err << "\n";
                }
                return 1;
            }
        }

        if (cm::debug::debug_mode())
            std::cerr << "[LLVM] Starting codegen.compile()" << std::endl;
        auto phase_llvm_start = std::chrono::steady_clock::now();

        // モジュール情報付きの全体コンパイル
        // CM_MODULE_CODEGEN=1でモジュール分割コンパイル経路（compileModules+linkObjects）を使う（H14の実験ゲート）。
        // サニタイザ有効時は分割経路が未対応のため全体コンパイルへフォールバックする（vtableはoriginを介した宣言解決で対応済み）
        cm::codegen::llvm_backend::LLVMCodeGen::ModuleCompileInfo module_info;
        const char* mod_env = std::getenv("CM_MODULE_CODEGEN");
        bool use_module_codegen =
            mod_env && mod_env[0] == '1' &&
            llvm_opts.target == cm::codegen::llvm_backend::BuildTarget::Native &&
            llvm_opts.format == cm::codegen::llvm_backend::LLVMCodeGen::OutputFormat::Executable &&
            !opts.show_lir_opt && !llvm_opts.sanitizeAddress && !llvm_opts.sanitizeThread &&
            !llvm_opts.sanitizeMemory && !llvm_opts.sanitizeBounds;
        if (use_module_codegen) {
            // .oは内容アドレス名（<モジュール>-<ハッシュ>.o）のため、並列コンパイル間で共有しても衝突しない
            std::filesystem::path cache_dir = ".tmp/module-cache";
            auto module_objects = codegen.compileModules(mir, {}, {}, cache_dir);
            std::vector<std::filesystem::path> object_paths;
            for (const auto& mo : module_objects) {
                object_paths.push_back(mo.object_path);
                module_info.module_names.push_back(mo.module_name);
            }
            codegen.linkObjects(object_paths, llvm_opts.outputFile, &mir);
        } else {
            module_info = codegen.compileWithModuleInfo(mir, {});
        }

        auto phase_llvm_ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                                 std::chrono::steady_clock::now() - phase_llvm_start)
                                 .count();
        if (cm::debug::debug_mode())
            std::cerr << "[LLVM] codegen.compile() complete" << std::endl;

        // リンカスクリプトの雛形を書き出せなかった場合と、書き出し先が出力ファイルそのものだった場合は、出力ファイルを残さずに失敗にする
        const auto linker_script_result = codegen.getLinkerScriptResult();
        if (reject_linker_script_result(linker_script_result, llvm_opts.linkerScript,
                                        llvm_opts.outputFile, codegen.getLinkerScriptError())) {
            return 1;
        }
        // 既存のファイルがあってリンカスクリプトの雛形を書き出さなかった場合は、出力の種類によらず警告する
        if (linker_script_result == cm::codegen::llvm_backend::LinkerScriptResult::AlreadyExists) {
            std::cerr << i18n::msgf(i18n::MsgId::CliLinkerScriptKept, llvm_opts.linkerScript);
        }

        // --lir-opt: 最適化後のLLVM IRを表示
        if (opts.show_lir_opt) {
            std::cout << i18n::msg(i18n::MsgId::CliLlvmIrAfterOptimization);
            std::cout << codegen.getIRString();
            std::cout << "========================\n";
            // IRの表示で終わる経路でも、雛形を書き出したことは表示する
            if (!opts.quiet &&
                linker_script_result == cm::codegen::llvm_backend::LinkerScriptResult::Written) {
                std::cout << i18n::msgf(i18n::MsgId::CliLinkerScriptWritten,
                                        llvm_opts.linkerScript);
            }
            return 0;
        }

        if (!opts.quiet) {
            auto compile_end = std::chrono::steady_clock::now();
            auto compile_ms =
                std::chrono::duration_cast<std::chrono::milliseconds>(compile_end - compile_start)
                    .count();
            std::cout << i18n::msgf(i18n::MsgId::CliCompilationCompleteMs, llvm_opts.outputFile,
                                    compile_ms);
            if (linker_script_result == cm::codegen::llvm_backend::LinkerScriptResult::Written) {
                std::cout << i18n::msgf(i18n::MsgId::CliLinkerScriptWritten,
                                        llvm_opts.linkerScript);
            }
            if (opts.verbose) {
                auto frontend_ms = phase_preprocess_ms + phase_parse_ms + phase_typecheck_ms +
                                   phase_hir_ms + phase_mir_ms + phase_opt_ms;
                std::cout << i18n::msgf(i18n::MsgId::CliPreprocessMs, phase_preprocess_ms);
                std::cout << i18n::msgf(i18n::MsgId::CliParseTypeCheckMs,
                                        phase_parse_ms + phase_typecheck_ms);
                std::cout << i18n::msgf(i18n::MsgId::CliHirMirLoweringMs,
                                        phase_hir_ms + phase_mir_ms);
                std::cout << i18n::msgf(i18n::MsgId::CliMirOptimizationMs, phase_opt_ms);
                std::cout << "  LLVM codegen: " << phase_llvm_ms << "ms\n";
                std::cout << i18n::msgf(i18n::MsgId::CliFrontendTotalMs, frontend_ms,
                                        (compile_ms > 0 ? frontend_ms * 100 / compile_ms : 0));

                // モジュール分割情報を表示
                if (!module_info.module_names.empty()) {
                    std::cout << i18n::msgf(i18n::MsgId::CliModulesDetected,
                                            module_info.module_names.size());
                    std::cout << "\n";
                    for (const auto& [name, count] : module_info.module_func_count) {
                        std::cout << i18n::msgf(i18n::MsgId::CliFunctionS, name, count);
                    }
                }
            }
        }

        // --runオプションがある場合は実行
        if (opts.run_after_emit &&
            llvm_opts.target == cm::codegen::llvm_backend::BuildTarget::Native) {
            if (opts.verbose) {
                std::cout << i18n::msgf(i18n::MsgId::CliRunning2, llvm_opts.outputFile);
            }
            int exec_result = std::system(llvm_opts.outputFile.c_str());
            return WEXITSTATUS(exec_result);
        }
    } catch (const std::exception& e) {
        std::cerr << i18n::msgf(i18n::MsgId::CliLlvmCodeGenerationError, e.what());
        return 1;
    }
#else
    std::cerr << i18n::msg(i18n::MsgId::CliTheLlvmBackendIsNot);
    std::cerr << i18n::msg(i18n::MsgId::CliRebuildWithDcmUseLlvm);
    return 1;
#endif

    return kExitSuccess;
}

}  // namespace cm::driver
