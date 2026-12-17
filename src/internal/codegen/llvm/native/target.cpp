// ターゲットマネージャ実装
#include "target.hpp"

#include "internal/base/i18n.hpp"

#include <cstdlib>
#include <fstream>
#include <iostream>
#include <string>
#include <system_error>
#include <vector>

namespace cm::codegen::llvm_backend {

// コンストラクタ（BuildTarget指定）
TargetManager::TargetManager(BuildTarget target) {
    switch (target) {
        case BuildTarget::Baremetal:
            config = TargetConfig::getBaremetalARM();
            break;
        case BuildTarget::BaremetalX86:
            config = TargetConfig::getBaremetalX86();
            break;
        case BuildTarget::Native:
            config = TargetConfig::getNative();
            break;
        case BuildTarget::Wasm:
            config = TargetConfig::getWasm();
            break;
        case BuildTarget::BaremetalUEFI:
            config = TargetConfig::getBaremetalUEFI();
            break;
    }
}

// 初期化
void TargetManager::initialize() {
    if (initialized)
        return;

    // LLVM Fatal Error Handlerを設定
    static bool errorHandlerInstalled = false;
    if (!errorHandlerInstalled) {
        llvm::install_fatal_error_handler(llvmFatalErrorHandler, nullptr);
        errorHandlerInstalled = true;
    }

    // ネイティブターゲットの初期化
    llvm::InitializeNativeTarget();
    llvm::InitializeNativeTargetAsmPrinter();
    llvm::InitializeNativeTargetAsmParser();

#ifndef CM_NO_CROSS_TARGETS
    // WebAssemblyターゲットの初期化
    LLVMInitializeWebAssemblyTargetInfo();
    LLVMInitializeWebAssemblyTarget();
    LLVMInitializeWebAssemblyTargetMC();
    LLVMInitializeWebAssemblyAsmParser();
    LLVMInitializeWebAssemblyAsmPrinter();
#endif

    // X86ターゲットの初期化
    LLVMInitializeX86TargetInfo();
    LLVMInitializeX86Target();
    LLVMInitializeX86TargetMC();
    LLVMInitializeX86AsmParser();
    LLVMInitializeX86AsmPrinter();

#ifndef CM_NO_CROSS_TARGETS
    // ARMターゲットの初期化
    LLVMInitializeARMTargetInfo();
    LLVMInitializeARMTarget();
    LLVMInitializeARMTargetMC();
    LLVMInitializeARMAsmParser();
    LLVMInitializeARMAsmPrinter();
#endif

    // ターゲットマシン作成
    std::string error;
    auto target = llvm::TargetRegistry::lookupTarget(config.triple, error);
    if (!target) {
        throw std::runtime_error("Target not found: " + error);
    }

    llvm::TargetOptions options;
    options.MCOptions.AsmVerbose = true;

    if (config.noStd) {
        options.DisableIntegratedAS = false;
        options.MCOptions.ShowMCEncoding = false;
#if LLVM_VERSION_MAJOR >= 17
        options.MCOptions.MCUseDwarfDirectory = llvm::MCTargetOptions::DisableDwarfDirectory;
#else
        options.MCOptions.MCUseDwarfDirectory = false;
#endif
    }

    // 最適化レベル設定
#if LLVM_VERSION_MAJOR >= 18
    llvm::CodeGenOptLevel optLevel;
#else
    llvm::CodeGenOpt::Level optLevel;
#endif
    switch (config.optLevel) {
        case 0:
#if LLVM_VERSION_MAJOR >= 18
            optLevel = llvm::CodeGenOptLevel::None;
#else
            optLevel = llvm::CodeGenOpt::None;
#endif
            break;
        case 1:
#if LLVM_VERSION_MAJOR >= 18
            optLevel = llvm::CodeGenOptLevel::Less;
#else
            optLevel = llvm::CodeGenOpt::Less;
#endif
            break;
        case 2:
#if LLVM_VERSION_MAJOR >= 18
            optLevel = llvm::CodeGenOptLevel::Default;
#else
            optLevel = llvm::CodeGenOpt::Default;
#endif
            break;
        case 3:
#if LLVM_VERSION_MAJOR >= 18
            optLevel = llvm::CodeGenOptLevel::Aggressive;
#else
            optLevel = llvm::CodeGenOpt::Aggressive;
#endif
            break;
        case -1:
#if LLVM_VERSION_MAJOR >= 18
            optLevel = llvm::CodeGenOptLevel::Default;
#else
            optLevel = llvm::CodeGenOpt::Default;
#endif
            break;
        default:
#if LLVM_VERSION_MAJOR >= 18
            optLevel = llvm::CodeGenOptLevel::Default;
#else
            optLevel = llvm::CodeGenOpt::Default;
#endif
    }

    targetMachine =
        target->createTargetMachine(config.triple, config.cpu, config.features, options,
                                    llvm::Reloc::PIC_, llvm::CodeModel::Small, optLevel);

    if (!targetMachine) {
        throw std::runtime_error("Failed to create target machine");
    }

    initialized = true;
}

// モジュール設定
void TargetManager::configureModule(llvm::Module& module) {
    module.setTargetTriple(config.triple);
    module.setDataLayout(targetMachine->createDataLayout());
}

// オブジェクトファイル生成
void TargetManager::emitObjectFile(llvm::Module& module, const std::string& filename) {
    if (!SafeCodeGenerator::checkComplexity(module)) {
        std::cerr << "[CODEGEN] Warning: Module complexity is high, proceeding with caution\n";
    }

    try {
        SafeCodeGenerator::emitObjectFileSafe(module, targetMachine, filename,
                                              std::chrono::seconds(30));
    } catch (const std::exception& e) {
        std::string error_msg = "Failed to generate object file: ";
        error_msg += e.what();
        if (error_msg.find("timeout") != std::string::npos) {
            error_msg += "\nHint: Try reducing optimization level (use -O1 or -O0)";
        }
        throw std::runtime_error(error_msg);
    }
}

// オブジェクトファイル生成（直接版）
// モジュール並列コンパイル用: fork分離・タイムアウト監視・事前検証なしで現在のスレッドでemitする
void TargetManager::emitObjectFileDirect(llvm::Module& module, const std::string& filename) {
#if LLVM_VERSION_MAJOR >= 18
    auto fileType = llvm::CodeGenFileType::ObjectFile;
#else
    auto fileType = llvm::CGFT_ObjectFile;
#endif

    std::error_code ec;
    llvm::raw_fd_ostream dest(filename, ec, llvm::sys::fs::OF_None);
    if (ec) {
        throw std::runtime_error("Failed to open object file: " + filename + ": " + ec.message());
    }

    llvm::legacy::PassManager pass;
    if (targetMachine->addPassesToEmitFile(pass, dest, nullptr, fileType)) {
        throw std::runtime_error("TargetMachine cannot emit object file");
    }
    pass.run(module);
    dest.flush();
}

// アセンブリ出力
void TargetManager::emitAssembly(llvm::Module& module, const std::string& filename) {
    if (!SafeCodeGenerator::checkComplexity(module)) {
        std::cerr << "[CODEGEN] Warning: Module complexity is high, proceeding with caution\n";
    }

    try {
        SafeCodeGenerator::emitAssemblySafe(module, targetMachine, filename,
                                            std::chrono::seconds(30));
    } catch (const std::exception& e) {
        std::string error_msg = "Failed to generate assembly: ";
        error_msg += e.what();
        if (error_msg.find("timeout") != std::string::npos) {
            error_msg += "\nHint: Try reducing optimization level (use -O1 or -O0)";
        }
        throw std::runtime_error(error_msg);
    }
}

// リンカスクリプトの雛形（ベアメタルARM用）
// 同じコンパイラが合成する_startが参照するシンボル（_estack・_sdata・_edata・_sidata・_sbss・_ebss）を全て定義する
// 位置独立コードとして出力するため、シンボルのアドレスを持つ.gotはリンク後に書き換わらない読み取り専用の領域としてフラッシュへ置く
static constexpr const char* kBaremetalArmLinkerScript =
    R"(/* 自動生成: cm compile --target=baremetal-arm --emit-linker-script */
/* リンカスクリプトの雛形。MEMORY の ORIGIN と LENGTH を、使うボードのフラッシュとRAMに合わせて書き換えてから使う */
/* ベクタテーブル（初期スタックポインタとリセットベクタ）は利用者が .vectors セクションに置き、リセットベクタには _start を指定する */
/* _start は .data と .bss を初期化して main を呼ぶ。memcpy と memset は利用者が用意する */
MEMORY
{
    FLASH (rx) : ORIGIN = 0x08000000, LENGTH = 256K
    RAM (rwx)  : ORIGIN = 0x20000000, LENGTH = 64K
}

ENTRY(_start)

SECTIONS
{
    .text :
    {
        KEEP(*(.vectors))
        *(.text)
        *(.text.*)
        *(.rodata)
        *(.rodata.*)
    } > FLASH

    /* 例外処理表（関数の巻き戻し情報） */
    .ARM.exidx :
    {
        *(.ARM.exidx*)
    } > FLASH

    /* 位置独立コードがシンボルのアドレスを読む表。リンク後は書き換わらないためフラッシュに置く */
    .got :
    {
        *(.got)
        *(.got.*)
    } > FLASH

    /* 初期値を持つ変数。初期値はフラッシュ（_sidata）に置き、_start がRAM（_sdata から _edata）へ写す */
    .data :
    {
        _sdata = .;
        *(.data)
        *(.data.*)
        _edata = .;
    } > RAM AT> FLASH

    _sidata = LOADADDR(.data);

    /* 初期値を持たない変数。_start が _sbss から _ebss までをゼロで埋める */
    .bss :
    {
        _sbss = .;
        *(.bss)
        *(.bss.*)
        *(COMMON)
        _ebss = .;
    } > RAM

    /* スタックはRAMの末尾から下へ伸びる */
    _estack = ORIGIN(RAM) + LENGTH(RAM);
}
)";

// リンカスクリプトの雛形の書き出し（ベアメタルARM用）
// 利用者のリンカスクリプトを失わないよう、新しいファイルとしてだけ作る（O_CREAT|O_EXCL）
// パスにファイルがある場合は、シンボリックリンク（リンク先が無いものを含む）でも開かずに既存のものを残す
LinkerScriptResult TargetManager::generateLinkerScript(const std::string& filename,
                                                       std::string& error) {
    if (config.target != BuildTarget::Baremetal) {
        return LinkerScriptResult::NotRequested;
    }

    std::error_code ec;
    llvm::raw_fd_ostream out(filename, ec, llvm::sys::fs::CD_CreateNew);
    if (ec == std::errc::file_exists) {
        return LinkerScriptResult::AlreadyExists;
    }
    if (ec) {
        error = ec.message();
        return LinkerScriptResult::WriteFailed;
    }
    out << kBaremetalArmLinkerScript;
    out.close();
    if (out.has_error()) {
        error = out.error().message();
        out.clear_error();
        // 途中までしか書けなかったファイルは雛形として使えないため、このとき作ったファイルを消す
        llvm::sys::fs::remove(filename);
        return LinkerScriptResult::WriteFailed;
    }
    return LinkerScriptResult::Written;
}

// MIRから変換し終えたモジュールの仕上げ
// スタートアップコードを先に合成し、それも含めた全ての関数へターゲットの関数属性を付ける
void TargetManager::finalizeModule(llvm::Module& module) {
    generateStartupCode(module);
    applyFunctionAttributes(module);
}

// ターゲットが全ての関数に求める属性の付与
void TargetManager::applyFunctionAttributes(llvm::Module& module) {
    if (!config.noRedZone) {
        return;
    }
    // 変換を終えたモジュールの全ての定義へまとめて付ける（関数の定義を作る箇所ごとに付けないため、変換の中で関数を合成する処理を足しても漏れない）
    // 最適化パスが後から作る関数（MergeFunctionsのサンクなど）は、元の関数の属性を引き継ぐ
    for (auto& func : module) {
        if (!func.isDeclaration()) {
            func.addFnAttr(llvm::Attribute::NoRedZone);
        }
    }
}

namespace {

// スタートアップコードから実行時関数（memcpy・memset）を呼ぶ
// 同じ名前の関数（利用者がCmで定義したものなど）が既にあれば、その型に合わせて整数の引数の幅を揃える
// 揃えないと、32bitのARMでは64bitの引数をレジスタ2つで受ける定義を32bitの引数で呼んだときに、上位の32bitが不定になる
// 仮引数の数が違う定義と、ポインタや整数を受ける位置に別の種類の型を受ける定義は、正しく呼べないためエラーにする（signatureはエラーで示す期待の形）
// 実引数より狭い整数の仮引数へは、値が変わらない定数（memsetの埋める値の0）だけを渡し、それ以外（長さ）はエラーにする
// 長さを狭い型へ切り詰めて渡すと、.dataの写しや.bssのゼロ埋めが途中で黙って終わる（8bitの長さなら、256で割った余りのバイト数だけになる）
void callRuntimeFunction(llvm::Module& module, llvm::IRBuilder<>& builder, const std::string& name,
                         const std::string& signature, llvm::FunctionType* defaultType,
                         llvm::ArrayRef<llvm::Value*> args) {
    llvm::FunctionCallee callee;
    if (llvm::Function* existing = module.getFunction(name)) {
        callee = llvm::FunctionCallee(existing->getFunctionType(), existing);
    } else {
        callee = module.getOrInsertFunction(name, defaultType);
    }
    const auto mismatch = [&]() {
        return std::runtime_error(
            i18n::msgf(i18n::MsgId::CodegenStartupRuntimeFunctionMismatch, name, signature));
    };
    llvm::FunctionType* type = callee.getFunctionType();
    if (type->getNumParams() != args.size() || type->isVarArg()) {
        throw mismatch();
    }
    std::vector<llvm::Value*> adjusted;
    adjusted.reserve(args.size());
    for (unsigned i = 0; i < args.size(); ++i) {
        llvm::Value* arg = args[i];
        llvm::Type* paramType = type->getParamType(i);
        if (arg->getType() != paramType) {
            if (!arg->getType()->isIntegerTy() || !paramType->isIntegerTy()) {
                throw mismatch();
            }
            const unsigned paramBits = paramType->getIntegerBitWidth();
            if (paramBits < arg->getType()->getIntegerBitWidth()) {
                const auto* constant = llvm::dyn_cast<llvm::ConstantInt>(arg);
                if (!constant || !constant->getValue().isIntN(paramBits)) {
                    throw mismatch();
                }
            }
            arg = builder.CreateIntCast(arg, paramType, false);
        }
        adjusted.push_back(arg);
    }
    builder.CreateCall(callee, adjusted);
}

}  // namespace

// スタートアップコード生成（ベアメタルARM用）
// リセットベクタから入り、スタックポインタを設定して.dataと.bssを初期化し、mainを呼ぶ_startを合成する
// MIRからの変換の後に呼ぶ（mainの有無と、利用者が_startを定義したかどうかで合成するかを決めるため）
void TargetManager::generateStartupCode(llvm::Module& module) {
    if (config.target != BuildTarget::Baremetal) {
        return;
    }

    // mainを定義しないモジュール（他のオブジェクトとリンクする部品など）には合成しない
    // エントリポイントはmainを定義するオブジェクトにだけ置き、複数のオブジェクトをリンクしたときの_startの重複を避ける
    llvm::Function* mainFunc = module.getFunction("main");
    if (!mainFunc || mainFunc->isDeclaration()) {
        return;
    }

    // 利用者が同じモジュールで_startを定義した場合は、それをエントリポイントとして使い、合成しない
    // スタックポインタの設定と.data・.bssの初期化も利用者の_startが行う（Cの -nostartfiles と同じ扱い）
    // 別のオブジェクトで定義した場合に備え、合成する_startは弱いシンボルにする（下記）
    llvm::GlobalValue* existing = module.getNamedValue("_start");
    if (existing && !existing->isDeclaration()) {
        return;
    }

    // 合成した_startはmainへ渡す値を持たないため、仮引数を持つmainは呼べない
    // 型検査（TypeChecker::set_main_called_without_arguments）が位置つきで拒否するため、ここへ来るのは検査を通さずにコード生成を呼んだ場合だけで、不正な呼び出しを作らずに止める
    if (mainFunc->arg_size() != 0) {
        throw std::runtime_error(
            i18n::msg(i18n::MsgId::TypeMainCannotTakeParametersOnBaremetalArm));
    }

    auto& ctx = module.getContext();
    // IRBuilderはこの関数内でのみ使用するためスタック上に確保する
    llvm::IRBuilder<> builder(ctx);

    auto startType = llvm::FunctionType::get(llvm::Type::getVoidTy(ctx), false);
    auto startFunc =
        llvm::Function::Create(startType, llvm::Function::ExternalLinkage, "", &module);
    // 宣言だけの_start（ベクタテーブルから参照するための宣言など）は、合成した定義へ置き換える
    if (existing) {
        existing->replaceAllUsesWith(startFunc);
        existing->eraseFromParent();
    }
    startFunc->setName("_start");
    // 弱いシンボルにする（利用者がアセンブリやCの別のオブジェクトで_startを定義した場合は、リンク時にそちらが使われる）
    startFunc->setLinkage(llvm::GlobalValue::WeakAnyLinkage);
    // mainから戻った後は停止ループに入り、呼び出し元へは戻らない
    startFunc->addFnAttr(llvm::Attribute::NoReturn);

    auto bb = llvm::BasicBlock::Create(ctx, "entry", startFunc);
    builder.SetInsertPoint(bb);

    // 1. スタックポインタ（MSP）をリンカスクリプトの _estack に合わせる（リセットではベクタテーブルの先頭の値がMSPに入るが、ブートローダから分岐して入る場合に備えて設定し直す）
    auto spType = llvm::PointerType::get(ctx, 0);
    auto sp = module.getOrInsertGlobal("_estack", spType);
    auto asmType = llvm::FunctionType::get(llvm::Type::getVoidTy(ctx), {spType}, false);
    auto setMSP = llvm::InlineAsm::get(asmType, "msr msp, $0", "r", true);
    builder.CreateCall(setMSP, {sp});

    // 2. .data の初期値をフラッシュ（_sidata）からRAM（_sdata〜_edata）へ写す
    generateDataInit(module, builder);
    // 3. .bss（_sbss〜_ebss）をゼロで埋める
    generateBssInit(module, builder);

    // 4. mainを引数なしで呼ぶ（戻り値を返す先が無いため捨てる）
    builder.CreateCall(mainFunc->getFunctionType(), mainFunc);

    // 5. mainから戻った後は停止する（リセットハンドラには戻る先が無い）
    auto loopBB = llvm::BasicBlock::Create(ctx, "hang", startFunc);
    builder.CreateBr(loopBB);
    builder.SetInsertPoint(loopBB);
    builder.CreateBr(loopBB);
}

// データセクション初期化
void TargetManager::generateDataInit(llvm::Module& module, llvm::IRBuilder<>& builder) {
    auto& ctx = module.getContext();
    auto i8Ty = llvm::Type::getInt8Ty(ctx);
    // リンカシンボルはアドレス自体が境界を表すため、値をloadせずシンボルのアドレスを直接使う
    auto sdata = module.getOrInsertGlobal("_sdata", i8Ty);
    auto edata = module.getOrInsertGlobal("_edata", i8Ty);
    auto sidata = module.getOrInsertGlobal("_sidata", i8Ty);

    auto ptrTy = llvm::PointerType::get(ctx, 0);
    // size引数の型はターゲットのポインタ幅に合わせる（arm=i32。CreatePtrDiffの結果もこの型へ揃えないとLLVM検証で型不一致になる）
    auto sizeTy = module.getDataLayout().getIntPtrType(ctx);
    auto memcpyType = llvm::FunctionType::get(ptrTy, {ptrTy, ptrTy, sizeTy}, false);

    // i8要素のptrdiffでバイト数を得る（ポインタ型要素だと要素数=バイト数/ポインタ幅になってしまう）
    auto size = builder.CreatePtrDiff(i8Ty, edata, sdata, "data_size");
    auto sizeArg = builder.CreateIntCast(size, sizeTy, false);
    callRuntimeFunction(module, builder, "memcpy", "void* memcpy(void* dst, void* src, uint n)",
                        memcpyType, {sdata, sidata, sizeArg});
}

// BSSセクション初期化
void TargetManager::generateBssInit(llvm::Module& module, llvm::IRBuilder<>& builder) {
    auto& ctx = module.getContext();
    auto i8Ty = llvm::Type::getInt8Ty(ctx);
    // リンカシンボルはアドレス自体が境界を表すため、値をloadせずシンボルのアドレスを直接使う
    auto sbss = module.getOrInsertGlobal("_sbss", i8Ty);
    auto ebss = module.getOrInsertGlobal("_ebss", i8Ty);

    auto ptrTy = llvm::PointerType::get(ctx, 0);
    auto sizeTy = module.getDataLayout().getIntPtrType(ctx);
    auto i32Ty = llvm::Type::getInt32Ty(ctx);
    auto memsetType = llvm::FunctionType::get(ptrTy, {ptrTy, i32Ty, sizeTy}, false);

    auto size = builder.CreatePtrDiff(i8Ty, ebss, sbss, "bss_size");
    auto sizeArg = builder.CreateIntCast(size, sizeTy, false);
    auto zero = llvm::ConstantInt::get(i32Ty, 0);
    callRuntimeFunction(module, builder, "memset", "void* memset(void* dst, int c, uint n)",
                        memsetType, {sbss, zero, sizeArg});
}

// TargetConfig::getNative() 実装
TargetConfig TargetConfig::getNative() {
    auto hostTriple = llvm::sys::getDefaultTargetTriple();
    auto hostCpu = llvm::sys::getHostCPUName().str();

#ifdef CM_DEFAULT_TARGET_ARCH
    std::string targetArch = CM_DEFAULT_TARGET_ARCH;

    bool isArm64 = (targetArch == "arm64" || targetArch == "aarch64");
    bool isX86 = (targetArch == "x86_64");

    std::string triple = hostTriple;
    std::string cpu = hostCpu;

    if (isArm64 && hostTriple.find("x86_64") != std::string::npos) {
        auto pos = triple.find("x86_64");
        if (pos != std::string::npos) {
            triple.replace(pos, 6, "aarch64");
        }
        cpu = "generic";
    } else if (isX86 && (hostTriple.find("arm64") != std::string::npos ||
                         hostTriple.find("aarch64") != std::string::npos)) {
        auto pos = triple.find("arm64");
        if (pos != std::string::npos) {
            triple.replace(pos, 5, "x86_64");
        } else {
            pos = triple.find("aarch64");
            if (pos != std::string::npos) {
                triple.replace(pos, 7, "x86_64");
            }
        }
        cpu = "generic";
    }
#else
    std::string triple = hostTriple;
    std::string cpu = hostCpu;
#endif

    llvm::StringMap<bool> features;
    llvm::sys::getHostCPUFeatures(features);
    std::string featureStr;
    if (cpu != "generic") {
        // 有効な機能の加算に加えて、無効な機能を明示的に否定する（-feature）。
        // CPU名（znver4等）はそのCPUの既定機能（AVX-512等）を含意するため、
        // 加算のみだとハイパーバイザが機能をマスクしたVM（例: Azure EPYC 9V74の一部で
        // AVX-512が無効）でも既定機能の命令が生成され、実行時SIGILLになる。
        // clangの-march=nativeと同様に+/-両方を渡して実ホストの機能へ正確に一致させる
        for (const auto& feature : features) {
            if (!featureStr.empty())
                featureStr += ",";
            featureStr += (feature.second ? "+" : "-") + feature.first().str();
        }
    }

    // 環境変数によるターゲット上書き（CIのflaky SIGILL調査・特定CPU向けの回避用）。
    // CM_TARGET_CPU: LLVMのCPU名（例: znver4, x86-64-v3, generic）
    // CM_TARGET_FEATURES: 機能文字列そのもの（例: "+avx2,-avx512f"。空文字で機能指定なし）
    if (const char* cpu_env = std::getenv("CM_TARGET_CPU")) {
        if (*cpu_env) {
            cpu = cpu_env;
        }
    }
    if (const char* feat_env = std::getenv("CM_TARGET_FEATURES")) {
        featureStr = feat_env;
    }
    // CM_DUMP_TARGET=1 でコード生成に使う実際のCPU名・機能文字列をstderrへ出力する
    if (std::getenv("CM_DUMP_TARGET")) {
        std::cerr << "[CM_TARGET] triple=" << triple << " cpu=" << cpu << " features=" << featureStr
                  << "\n";
    }

    TargetConfig config;
    config.target = BuildTarget::Native;
    config.triple = triple;
    config.cpu = cpu;
    config.features = featureStr;
    config.noStd = false;
    config.noMain = false;
    config.optLevel = 2;

    return config;
}

}  // namespace cm::codegen::llvm_backend