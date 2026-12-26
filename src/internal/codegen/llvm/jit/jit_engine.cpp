/// @file jit_engine.cpp
/// @brief LLVM ORC JIT コンパイラエンジン実装

#include "jit_engine.hpp"

#include "internal/codegen/llvm/core/context.hpp"
#include "internal/codegen/llvm/core/mir_to_llvm.hpp"

#include <llvm/Config/llvm-config.h>
#include <llvm/ExecutionEngine/Orc/JITTargetMachineBuilder.h>
#include <llvm/ExecutionEngine/Orc/ObjectLinkingLayer.h>
#include <llvm/ExecutionEngine/Orc/RTDyldObjectLinkingLayer.h>
#include <llvm/ExecutionEngine/SectionMemoryManager.h>
#include <llvm/IR/Verifier.h>
#include <llvm/Passes/PassBuilder.h>
#include <llvm/Support/TargetSelect.h>
#include <llvm/Support/raw_ostream.h>
#include <llvm/Transforms/Instrumentation/BoundsChecking.h>
#include <llvm/Transforms/Utils/Cloning.h>
#include <memory>
#include <string>
#include <utility>

// LLVM 14-16: レガシーPassManager (PassManagerBuilderが存在)
// LLVM 17+: 新PassManager のみ (PassManagerBuilder削除)
#if LLVM_VERSION_MAJOR < 17
#include <llvm/IR/LegacyPassManager.h>
#include <llvm/Transforms/IPO.h>
#include <llvm/Transforms/IPO/PassManagerBuilder.h>
#include <llvm/Transforms/InstCombine/InstCombine.h>
#include <llvm/Transforms/Scalar.h>
#include <llvm/Transforms/Scalar/GVN.h>
#endif

namespace cm::codegen::jit {

JITEngine::JITEngine() {
    // LLVMターゲット初期化（一度だけ）
    static bool initialized = []() {
        llvm::InitializeNativeTarget();
        llvm::InitializeNativeTargetAsmPrinter();
        llvm::InitializeNativeTargetAsmParser();
        return true;
    }();
    (void)initialized;

    // Thread-safe context作成
    tsContext_ =
        std::make_unique<llvm::orc::ThreadSafeContext>(std::make_unique<llvm::LLVMContext>());
}

JITEngine::~JITEngine() = default;

llvm::Error JITEngine::initializeJIT() {
    // ホストCPUの機能を検出してSIMDベクトル化を有効にする
    // detectHost()はホストのCPU名と機能フラグを自動検出する
    auto jtmb = llvm::orc::JITTargetMachineBuilder::detectHost();
    if (!jtmb) {
        return jtmb.takeError();
    }

    // LLJITビルダーでJIT作成（ホストCPU機能付き）
    auto jitBuilder = llvm::orc::LLJITBuilder();
    jitBuilder.setJITTargetMachineBuilder(std::move(*jtmb));

    // JIT作成
    auto jitExpected = jitBuilder.create();
    if (!jitExpected) {
        return jitExpected.takeError();
    }
    jit_ = std::move(*jitExpected);

    // ランタイムシンボル登録
    registerRuntimeSymbols();

    return llvm::Error::success();
}

llvm::orc::SymbolStringPtr JITEngine::mangle(const std::string& name) {
    return jit_->mangleAndIntern(name);
}

void JITEngine::registerRuntimeSymbols() {
    auto& mainJD = jit_->getMainJITDylib();

    // ホストプロセスからシンボルを動的解決（libc, ランタイム等）
    // これにより printf, malloc, free 等が自動的に解決される
    auto generator = llvm::orc::DynamicLibrarySearchGenerator::GetForCurrentProcess(
        jit_->getDataLayout().getGlobalPrefix());
    if (generator) {
        mainJD.addGenerator(std::move(*generator));
    }

    // 明示的なシンボル登録は不要
    // DynamicLibrarySearchGeneratorがホストプロセスの全シンボルを解決
    // ランタイム関数はLLVM IR内で宣言され、リンク時に解決される
}

/// LLVM最適化パスを適用
/// LLVM 14-16: レガシーPassManagerBuilder
/// LLVM 17+: 新PassBuilder
void JITEngine::optimizeModule(llvm::Module& module, int optLevel) {
    if (optLevel <= 0)
        return;

#if LLVM_VERSION_MAJOR < 17
    // LLVM 14-16: レガシーPassManager を使用
    llvm::legacy::PassManager pm;
    llvm::legacy::FunctionPassManager fpm(&module);

    // PassManagerBuilderで標準最適化パスを構成
    llvm::PassManagerBuilder builder;
    builder.OptLevel = static_cast<unsigned>(optLevel);
    builder.SizeLevel = 0;

    if (optLevel >= 2) {
        builder.Inliner = llvm::createFunctionInliningPass(optLevel, 0, false);
    }

    // 関数パス追加
    builder.populateFunctionPassManager(fpm);
    // モジュールパス追加
    builder.populateModulePassManager(pm);

    // 関数パス実行
    fpm.doInitialization();
    for (auto& func : module) {
        if (!func.isDeclaration()) {
            fpm.run(func);
        }
    }
    fpm.doFinalization();

    // モジュールパス実行
    pm.run(module);
#else
    // LLVM 17+: 新PassBuilder を使用（TargetMachineでCPU固有のベクトル化を有効化）
    llvm::LoopAnalysisManager LAM;
    llvm::FunctionAnalysisManager FAM;
    llvm::CGSCCAnalysisManager CGAM;
    llvm::ModuleAnalysisManager MAM;

    // ホストCPU用のTargetMachineを作成してベクトル化を有効にする
    auto jtmb = llvm::orc::JITTargetMachineBuilder::detectHost();
    llvm::TargetMachine* TM = nullptr;
    if (jtmb) {
        auto tmOrErr = jtmb->createTargetMachine();
        if (tmOrErr) {
            TM = tmOrErr->release();
        }
    }

    llvm::PassBuilder PB(TM);

    // 分析マネージャーを登録
    PB.registerModuleAnalyses(MAM);
    PB.registerCGSCCAnalyses(CGAM);
    PB.registerFunctionAnalyses(FAM);
    PB.registerLoopAnalyses(LAM);
    PB.crossRegisterProxies(LAM, FAM, CGAM, MAM);

    // 最適化レベルに応じたパイプラインを構築
    llvm::OptimizationLevel level;
    switch (optLevel) {
        case 1:
            level = llvm::OptimizationLevel::O1;
            break;
        case 2:
            level = llvm::OptimizationLevel::O2;
            break;
        case 3:
        default:
            level = llvm::OptimizationLevel::O3;
            break;
    }

    llvm::ModulePassManager MPM = PB.buildPerModuleDefaultPipeline(level);
    MPM.run(module, MAM);
#endif
}

JITResult JITEngine::execute(const mir::MirProgram& program, const std::string& entryPoint,
                             int optLevel, bool sanitizeBounds,
                             const std::vector<std::string>& programArgs) {
    JITResult result;

    // JIT初期化
    if (auto err = initializeJIT()) {
        result.success = false;
        result.errorMessage = llvm::toString(std::move(err));
        return result;
    }

    // MIR → LLVM IR 変換
    // ネイティブ設定を使用
    auto targetConfig = llvm_backend::TargetConfig::getNative();
    // JITが実際に機械語を生成するデータレイアウトを、IR生成と最適化より前にモジュールへ設定する（nativeのconfigureModuleに相当する）
    // 未設定のままだとLLVM既定のレイアウト（i64のABIアライメントが4バイト）で構造体の値コピーのmemcpy長やゼロ初期化のmemset長、ポインタ演算の要素サイズが算出され、addIRModuleで適用されるホストのレイアウトのフィールド位置と食い違って値が壊れる
    targetConfig.dataLayout = jit_->getDataLayout().getStringRepresentation();
    llvm_backend::LLVMContext llvmCtx("jit_module", targetConfig);
    llvm_backend::MIRToLLVM converter(llvmCtx);
    try {
        converter.convert(program);
    } catch (const llvm_backend::CodegenSourceError& e) {
        // 利用者のコードが原因で生成を続けられない場合（プロローグ無しの関数のオペランドに仮引数でない変数を書いた等）は、内部エラーではなく実行の失敗として報告する
        result.success = false;
        result.errorMessage = e.what();
        return result;
    }

    // モジュール取得（所有権を移動するためにclone）
    auto& llvmModule = llvmCtx.getModule();

    // モジュール検証
    std::string verifyError;
    llvm::raw_string_ostream verifyStream(verifyError);
    // CM_DUMP_IR=1 でJIT実行直前のモジュールIRをstderrへダンプする（プラットフォーム差の調査用）
    if (std::getenv("CM_DUMP_IR")) {
        llvm::errs() << llvmModule;
    }
    if (llvm::verifyModule(llvmModule, &verifyStream)) {
        result.success = false;
        result.errorMessage = "LLVM module verification failed:\n" + verifyError;
        return result;
    }

    // モジュールをcloneしてThreadSafeModuleを作成
    auto clonedModule = llvm::CloneModule(llvmModule);

    // --sanitize=bounds: 静的にサイズが分かるメモリアクセスへ境界チェックを挿入する（違反時は llvm.trap → SIGILL相当で即時停止。ランタイム不要のためJITでも動作する）。
    // 計装は最適化より前に行う（O1以上ではUB前提の最適化が範囲外アクセスを先に畳み込み、検査対象が消えて素通りするため）
    if (sanitizeBounds) {
        llvm::LoopAnalysisManager sanLAM;
        llvm::FunctionAnalysisManager sanFAM;
        llvm::CGSCCAnalysisManager sanCGAM;
        llvm::ModuleAnalysisManager sanMAM;
        llvm::PassBuilder sanPB;
        sanPB.registerModuleAnalyses(sanMAM);
        sanPB.registerCGSCCAnalyses(sanCGAM);
        sanPB.registerFunctionAnalyses(sanFAM);
        sanPB.registerLoopAnalyses(sanLAM);
        sanPB.crossRegisterProxies(sanLAM, sanFAM, sanCGAM, sanMAM);
        llvm::ModulePassManager sanMPM;
        sanMPM.addPass(llvm::createModuleToFunctionPassAdaptor(llvm::BoundsCheckingPass()));
        sanMPM.run(*clonedModule, sanMAM);
    }

    // LLVM最適化パスを適用
    optimizeModule(*clonedModule, optLevel);

    auto tsm = llvm::orc::ThreadSafeModule(std::move(clonedModule), *tsContext_);
    if (auto err = jit_->addIRModule(std::move(tsm))) {
        result.success = false;
        result.errorMessage = "Failed to add module to JIT: " + llvm::toString(std::move(err));
        return result;
    }

    // エントリポイントをルックアップ
    auto mainSymbol = jit_->lookup(entryPoint);
    if (!mainSymbol) {
        result.success = false;
        result.errorMessage =
            "Entry point '" + entryPoint + "' not found: " + llvm::toString(mainSymbol.takeError());
        return result;
    }

    // 関数ポインタを取得して実行
    // LLVM 14: getAddress(), LLVM 15+: toPtr()
    // mainはホストABIでargc/argvを受け取る（#[test]等の他エントリは無引数のまま）
    using MainFnType = int (*)(int, char**);
    using PlainFnType = int (*)();
#if LLVM_VERSION_MAJOR >= 15
    auto mainFn = mainSymbol->toPtr<MainFnType>();
#else
    auto mainAddr = mainSymbol->getAddress();
    auto mainFn = reinterpret_cast<MainFnType>(static_cast<uintptr_t>(mainAddr));
#endif

    // main()を実行
    try {
        if (entryPoint == "main") {
            // 引数配列を構築する（呼び出し中は本関数のスコープで生存する）
            std::vector<char*> argvPtrs;
            argvPtrs.reserve(programArgs.size() + 1);
            for (const auto& a : programArgs) {
                argvPtrs.push_back(const_cast<char*>(a.c_str()));
            }
            argvPtrs.push_back(nullptr);
            result.exitCode = mainFn(static_cast<int>(programArgs.size()), argvPtrs.data());
        } else {
            result.exitCode = reinterpret_cast<PlainFnType>(reinterpret_cast<void*>(mainFn))();
        }
    } catch (const std::exception& e) {
        result.success = false;
        result.errorMessage = std::string("Runtime exception: ") + e.what();
    } catch (...) {
        result.success = false;
        result.errorMessage = "Unknown runtime exception";
    }

    return result;
}

}  // namespace cm::codegen::jit
