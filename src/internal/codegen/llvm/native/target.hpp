#pragma once

#include <iostream>
#include <llvm/Config/llvm-config.h>  // LLVM_VERSION_MAJOR を定義（最初にインクルード）
#include <string>

// LLVM_VERSION_MAJORが定義されていることを確認
#ifndef LLVM_VERSION_MAJOR
#error "LLVM_VERSION_MAJOR is not defined. llvm-config.h may not be included correctly."
#endif

#include "internal/codegen/llvm/core/context.hpp"
#include "safe_codegen.hpp"

#include <cstdlib>  // exit()
#include <fstream>
#include <llvm/IR/InlineAsm.h>
#include <llvm/IR/LegacyPassManager.h>
#include <llvm/MC/TargetRegistry.h>
#include <llvm/Support/ErrorHandling.h>  // install_fatal_error_handler
#include <llvm/Support/FileSystem.h>
#if LLVM_VERSION_MAJOR >= 16
#include <llvm/TargetParser/Host.h>
#else
#include <llvm/Support/Host.h>
#endif
#include <llvm/Support/TargetSelect.h>
#include <llvm/Support/raw_ostream.h>
#include <llvm/Target/TargetMachine.h>
#include <llvm/Target/TargetOptions.h>

// WebAssemblyターゲット初期化関数のextern C宣言
extern "C" {
void LLVMInitializeWebAssemblyTargetInfo();
void LLVMInitializeWebAssemblyTarget();
void LLVMInitializeWebAssemblyTargetMC();
void LLVMInitializeWebAssemblyAsmParser();
void LLVMInitializeWebAssemblyAsmPrinter();
}

namespace cm::codegen::llvm_backend {

// LLVMのFatal Errorで即時終了（ハング防止）
inline void llvmFatalErrorHandler(void* /*user_data*/, const char* message, bool gen_crash_diag) {
    std::cerr << "\n[LLVM Fatal Error] " << message << std::endl;
    if (gen_crash_diag) {
        std::cerr << "[LLVM] Please report this bug.\n";
    }
    std::exit(1);
}

/// リンカスクリプトの雛形の書き出し結果
enum class LinkerScriptResult {
    NotRequested,   // 書き出しを求められていない（既定）
    Written,        // 新しいファイルとして書き出した
    AlreadyExists,  // 同じパスにファイル（シンボリックリンクを含む）があるため書き出さず、既存のファイルを残した
    WriteFailed,  // 書き出せなかった（書き込めないディレクトリなど。途中まで書いたファイルは残さない）
};

/// ターゲットマネージャ
class TargetManager {
   private:
    TargetConfig config;
    llvm::TargetMachine* targetMachine = nullptr;
    bool initialized = false;

   public:
    /// コンストラクタ
    explicit TargetManager(BuildTarget target);

    /// カスタム設定
    explicit TargetManager(const TargetConfig& cfg) : config(cfg) {}

    /// 初期化
    void initialize();

    /// TargetMachine取得（PassBuilder用）
    llvm::TargetMachine* getTargetMachine() const { return targetMachine; }

    /// モジュール設定
    void configureModule(llvm::Module& module);

    /// オブジェクトファイル生成（安全版）
    void emitObjectFile(llvm::Module& module, const std::string& filename);

    /// オブジェクトファイル生成（直接版）
    /// fork分離・タイムアウト監視・事前検証を行わず現在のスレッドでそのままemitする。
    /// モジュール並列コンパイル用（ワーカスレッドからのforkはmallocロック競合でデッドロックしうるため。空モジュールも正常な.oとして出力する）
    void emitObjectFileDirect(llvm::Module& module, const std::string& filename);

    /// アセンブリ出力（安全版）
    void emitAssembly(llvm::Module& module, const std::string& filename);

    /// リンカスクリプトの雛形を書き出す（ベアメタルARM用）
    /// 既存のファイルとシンボリックリンクは上書きもリンク先の書き換えもせず、AlreadyExistsを返す
    /// 書き出せない場合はWriteFailedを返し、理由（OSのエラーの説明）をerrorに入れる（失敗の表示と出力ファイルの扱いは呼び出し元が決める）
    LinkerScriptResult generateLinkerScript(const std::string& filename, std::string& error);

    /// MIRから変換し終えたモジュールへ、ターゲットが必要とする仕上げ（ベアメタルARMのスタートアップコードの合成と、全ての関数へのターゲットの関数属性の付与）を行う
    void finalizeModule(llvm::Module& module);

    /// スタートアップコード（_start）の合成（ベアメタルARM用）
    /// mainを定義し_startを定義していないモジュールにだけ合成する（利用者が定義した_startはそのまま使う）
    /// 合成した_startは弱いシンボルで、別のオブジェクトにある利用者の_startがリンク時に優先される
    void generateStartupCode(llvm::Module& module);

    /// ターゲットが全ての関数に求める属性を付ける（baremetal-x86のnoredzone）
    void applyFunctionAttributes(llvm::Module& module);

   private:
    /// データセクション初期化
    void generateDataInit(llvm::Module& module, llvm::IRBuilder<>& builder);

    /// BSSセクション初期化
    void generateBssInit(llvm::Module& module, llvm::IRBuilder<>& builder);
};

}  // namespace cm::codegen::llvm_backend