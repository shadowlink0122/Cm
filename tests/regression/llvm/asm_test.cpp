// ============================================================
// LLVMコード生成のインラインアセンブリの回帰テスト
// Cmソース（tests/regression/cases/llvm/）を型検査・HIR・MIRを経てLLVM IRまで変換し、次の点を検査する
// - x86のターゲットでは、オペランド付きの __asm__ にも、オペランドの無い __asm__ と同じく条件フラグなどのクロバー（~{dirflag}、~{fpsr}、~{flags}）が付くこと
// - jit -O3 と同じ最適化をして znver3、znver4、tremont 向けにコード生成しても、ループの終了判定の条件分岐が __asm__ の書き換えたフラグを読まないこと
//   - クロバーが無いと、LLVMはループの数え下げの dec を __asm__ の前へ移し、__asm__ の add が書いたフラグで jne が分岐してループが終わらなくなる
//   - AMDのZen系やIntelのAtom系などの命令スケジューリングで起き、CIのx86_64（AMD EPYC）のjit -O3 で tests/llvm/asm/generic/function.cm が時間切れになった
// - オペランドの無い __asm__、must {} の前後のコンパイラバリア、プロローグ無しの関数の __asm__ にも、同じクロバーが付くこと
// - 入力だけのオペランドに書いた仮引数を、スタックへ写さずに引数のレジスタのまま __asm__ へ渡すこと
// - プリミティブ型へのimplのメソッドの self を、アドレスでなく値として __asm__ へ渡すこと
// - 命令列の文字定数の中の '#' を注釈の始まりとみなさず、後ろのレジスタのクロバーと戻り命令を見落とさないこと
// ============================================================

#include "internal/codegen/llvm/core/context.hpp"
#include "internal/codegen/llvm/core/mir_to_llvm.hpp"
#include "internal/codegen/llvm/monitoring/compilation_guard.hpp"
#include "internal/hir/lowering/lowering.hpp"
#include "internal/mir/lowering/lowering.hpp"
#include "internal/syntax/lexer/lexer.hpp"
#include "internal/syntax/parser/parser.hpp"
#include "internal/types/checking/checker.hpp"

#include <fstream>
#include <functional>
#include <gtest/gtest.h>
#include <llvm/ADT/SmallString.h>
#include <llvm/IR/LegacyPassManager.h>
#include <llvm/IR/Module.h>
#include <llvm/IR/Verifier.h>
#include <llvm/MC/TargetRegistry.h>
#include <llvm/Passes/PassBuilder.h>
#include <llvm/Support/TargetSelect.h>
#include <llvm/Support/raw_ostream.h>
#include <llvm/Target/TargetMachine.h>
#include <llvm/Target/TargetOptions.h>
#include <memory>
#include <regex>
#include <sstream>
#include <string>
#include <vector>

using namespace cm;
using codegen::llvm_backend::BuildTarget;
using codegen::llvm_backend::TargetConfig;

namespace {

// jit と native が Linux の x86_64 で使うトリプル
constexpr const char* kX86LinuxTriple = "x86_64-unknown-linux-gnu";

// OSで動くターゲット（jit・native相当）の設定を、ホストに依らない固定のトリプルで作る
TargetConfig hostedTarget(const std::string& triple) {
    TargetConfig config;
    config.target = BuildTarget::Native;
    config.triple = triple;
    config.cpu = "generic";
    return config;
}

// x86のターゲット（OSで動く x86_64、--target=baremetal-x86、--target=uefi）
std::vector<TargetConfig> x86Targets() {
    return {
        hostedTarget(kX86LinuxTriple),
        TargetConfig::getBaremetalX86(),
        TargetConfig::getBaremetalUEFI(),
    };
}

// LLVM IRの1行のインラインアセンブリ（asm sideeffect "命令列", "制約"）
struct InlineAsmCall {
    std::string line;
    std::string code;
    std::string constraints;
};

// LLVM IRからインラインアセンブリの呼び出しを全て取り出す
std::vector<InlineAsmCall> inlineAsmCalls(const std::string& ir) {
    static const std::regex kAsm(R"re(asm sideeffect "((?:[^"\\]|\\.)*)", "((?:[^"\\]|\\.)*)")re");
    std::vector<InlineAsmCall> calls;
    std::istringstream in(ir);
    std::string line;
    while (std::getline(in, line)) {
        std::smatch match;
        if (std::regex_search(line, match, kAsm)) {
            calls.push_back({line, match[1].str(), match[2].str()});
        }
    }
    return calls;
}

// アセンブリ（AT&T構文）から関数1つ分の行を取り出す（「関数名:」の行から関数の終わりの .Lfunc_end のラベルまで）
std::vector<std::string> functionLines(const std::string& assembly, const std::string& name) {
    std::vector<std::string> lines;
    std::istringstream in(assembly);
    std::string line;
    bool inside = false;
    while (std::getline(in, line)) {
        if (!inside) {
            inside = line.rfind(name + ":", 0) == 0;
            continue;
        }
        if (line.rfind(".Lfunc_end", 0) == 0) {
            break;
        }
        lines.push_back(line);
    }
    return lines;
}

// 条件分岐が読むフラグを最後に書いたのが __asm__ になっている条件分岐の行を返す
// 直線の命令列（ラベルで区切る）の中で、条件分岐の前に最後に現れたのが __asm__ の終わり（#NO_APP）で、その後にフラグを書く命令が無い条件分岐を数える
// __asm__ がフラグを書き換えるとLLVMが知っていれば、条件分岐の前にフラグを計算し直すため、この形にはならない
std::vector<std::string> branchesReadingAsmFlags(const std::vector<std::string>& lines) {
    static const std::regex kLabel(R"(^[.A-Za-z_$][\w.$]*:)");
    static const std::regex kConditionalJump(R"(^\s+j(?!mp\b)[a-z]+\s)");
    static const std::regex kCall(R"(^\s+call)");
    // フラグを書く整数命令（ループの数え上げと数え下げ、比較に使われるもの）
    static const std::regex kFlagWriter(
        R"(^\s+(add|adc|sub|sbb|cmp|test|inc|dec|neg|and|or|xor|sh[lr]|sa[lr]|ro[lr]|bt[src]?|i?mul|lzcnt|tzcnt|popcnt)[bwlq]?\s)");

    enum class FlagSource { Unknown, Instruction, InlineAsm };
    FlagSource source = FlagSource::Unknown;
    bool inAsm = false;
    std::vector<std::string> found;
    for (const auto& line : lines) {
        const auto first = line.find_first_not_of(" \t");
        const std::string trimmed = first == std::string::npos ? "" : line.substr(first);
        if (inAsm) {
            if (trimmed.rfind("#NO_APP", 0) == 0) {
                inAsm = false;
                source = FlagSource::InlineAsm;
            }
            continue;
        }
        if (trimmed.rfind("#APP", 0) == 0) {
            inAsm = true;
            continue;
        }
        if (std::regex_search(line, kLabel)) {
            // 他の場所から飛んでくる位置では、フラグを書いた命令が分からない
            source = FlagSource::Unknown;
        } else if (std::regex_search(line, kConditionalJump)) {
            if (source == FlagSource::InlineAsm) {
                found.push_back(trimmed);
            }
        } else if (std::regex_search(line, kCall)) {
            source = FlagSource::Unknown;
        } else if (std::regex_search(line, kFlagWriter)) {
            source = FlagSource::Instruction;
        }
    }
    return found;
}

std::string joinLines(const std::vector<std::string>& lines) {
    std::string joined;
    for (const auto& line : lines) {
        joined += line + "\n";
    }
    return joined;
}

class LlvmAsmTest : public ::testing::Test {
   protected:
    static void SetUpTestSuite() {
        // コンパイラ（TargetManager）と同じく、ホストに依らずx86のコード生成を使えるようにする
        // __asm__ の命令列をアセンブリへ書き出すときに解析するため、アセンブラの構文解析も初期化する
        LLVMInitializeX86TargetInfo();
        LLVMInitializeX86Target();
        LLVMInitializeX86TargetMC();
        LLVMInitializeX86AsmParser();
        LLVMInitializeX86AsmPrinter();
    }

    std::string loadCase(const std::string& name) {
        std::string path = std::string(CM_LLVM_CASE_DIR) + "/" + name + ".cm";
        std::ifstream ifs(path);
        EXPECT_TRUE(ifs.is_open()) << "ケースファイルを読み込めません: " << path;
        std::stringstream ss;
        ss << ifs.rdbuf();
        return ss.str();
    }

    // Cmソース → 型検査 → HIR → MIR → LLVMモジュールへ変換し、モジュールを使う処理を呼ぶ
    // MIRはHIRの文や初期化式を参照するため、ASTとHIRを生かしたまま呼ぶ
    static void withModule(const std::string& code, const TargetConfig& target,
                           const std::function<void(llvm::Module&)>& useModule) {
        Lexer lex(code);
        std::vector<Token> tokens = lex.tokenize();
        Parser parser(tokens);
        auto ast = parser.parse();

        TypeChecker checker;
        EXPECT_TRUE(checker.check(ast));

        hir::HirLowering hirLowering;
        auto hir = hirLowering.lower(ast);
        mir::MirLowering mirLowering;
        auto mir = mirLowering.lower(hir);

        // 無限ループ検出の統計はスレッド内で共有されるため、変換のたびに初期化する（同じ関数を何度も変換するとループと誤検出する）
        codegen::get_compilation_guard().reset();
        codegen::llvm_backend::LLVMContext llvmCtx("llvm_asm_test", target);
        codegen::llvm_backend::MIRToLLVM converter(llvmCtx);
        converter.convert(mir);

        std::string verifyError;
        llvm::raw_string_ostream verifyStream(verifyError);
        EXPECT_FALSE(llvm::verifyModule(llvmCtx.getModule(), &verifyStream))
            << target.triple << ": LLVMモジュールの検証に失敗: " << verifyStream.str();
        useModule(llvmCtx.getModule());
    }

    // Cmソース → LLVM IR（指定ターゲット）の文字列
    static std::string compileToIr(const std::string& code, const TargetConfig& target) {
        std::string ir;
        withModule(code, target, [&](llvm::Module& module) {
            llvm::raw_string_ostream irStream(ir);
            module.print(irStream, nullptr);
            irStream.flush();
        });
        return ir;
    }

    // Linux の x86_64 で、指定したCPUのTargetMachineを作る（jitのLLJITと同じく、コード生成の最適化は既定の水準）
    static std::unique_ptr<llvm::TargetMachine> createX86Machine(const std::string& cpu) {
        std::string error;
        const llvm::Target* target = llvm::TargetRegistry::lookupTarget(kX86LinuxTriple, error);
        EXPECT_NE(target, nullptr) << error;
        if (!target) {
            return nullptr;
        }
        llvm::TargetOptions options;
        // __asm__ の始まりと終わりの印（#APP と #NO_APP）を注釈として出力させる
        options.MCOptions.AsmVerbose = true;
#if LLVM_VERSION_MAJOR >= 18
        const auto level = llvm::CodeGenOptLevel::Default;
#else
        const auto level = llvm::CodeGenOpt::Default;
#endif
        return std::unique_ptr<llvm::TargetMachine>(target->createTargetMachine(
            kX86LinuxTriple, cpu, "", options, llvm::Reloc::PIC_, llvm::CodeModel::Small, level));
    }

    // Cmソースを、jit -O3 と同じ手順（指定したCPU向けのO3の最適化パイプラインの後にコード生成）でアセンブリ（AT&T構文）にする
    static std::string compileToX86Assembly(const std::string& code, const std::string& cpu) {
        auto machine = createX86Machine(cpu);
        if (!machine) {
            return "";
        }
        // jitと同じく、機械語を生成するデータレイアウトをIR生成より前に設定する
        TargetConfig config = hostedTarget(kX86LinuxTriple);
        config.cpu = cpu;
        config.dataLayout = machine->createDataLayout().getStringRepresentation();

        std::string assembly;
        withModule(code, config, [&](llvm::Module& module) {
            llvm::LoopAnalysisManager lam;
            llvm::FunctionAnalysisManager fam;
            llvm::CGSCCAnalysisManager cgam;
            llvm::ModuleAnalysisManager mam;
            llvm::PassBuilder builder(machine.get());
            builder.registerModuleAnalyses(mam);
            builder.registerCGSCCAnalyses(cgam);
            builder.registerFunctionAnalyses(fam);
            builder.registerLoopAnalyses(lam);
            builder.crossRegisterProxies(lam, fam, cgam, mam);
            llvm::ModulePassManager passes =
                builder.buildPerModuleDefaultPipeline(llvm::OptimizationLevel::O3);
            passes.run(module, mam);

            llvm::SmallString<0> buffer;
            llvm::raw_svector_ostream out(buffer);
            llvm::legacy::PassManager codegenPasses;
#if LLVM_VERSION_MAJOR >= 18
            const auto fileType = llvm::CodeGenFileType::AssemblyFile;
#else
            const auto fileType = llvm::CGFT_AssemblyFile;
#endif
            EXPECT_FALSE(machine->addPassesToEmitFile(codegenPasses, out, nullptr, fileType));
            codegenPasses.run(module);
            assembly = std::string(buffer.str());
        });
        return assembly;
    }
};

// x86のターゲットでは、オペランドの形（+r、=r、r、+m、must {} の中）によらず、全ての __asm__ に条件フラグ、方向フラグ、x87の状態語のクロバーが付く
// オペランドの無い __asm__ には従来から付いており、オペランド付きの __asm__ だけ付いていなかった
TEST_F(LlvmAsmTest, OperandAsmClobbersFlagsOnX86) {
    const std::string code = loadCase("asmflags");
    for (const auto& target : x86Targets()) {
        SCOPED_TRACE(target.triple);
        const auto calls = inlineAsmCalls(compileToIr(code, target));
        // ケースの __asm__ は5つ（must {} の前後のコンパイラバリアは数えない）
        size_t withCode = 0;
        for (const auto& call : calls) {
            SCOPED_TRACE(call.line);
            if (!call.code.empty()) {
                ++withCode;
            }
            EXPECT_NE(call.constraints.find("~{flags}"), std::string::npos);
            EXPECT_NE(call.constraints.find("~{dirflag}"), std::string::npos);
            EXPECT_NE(call.constraints.find("~{fpsr}"), std::string::npos);
        }
        EXPECT_EQ(withCode, 5u);
    }
}

// jit -O3 と同じ最適化で、修正前にループが終わらなかったCPU向けにコード生成しても、ループの終了判定の条件分岐は __asm__ の後に計算したフラグを読む
// 対象は、AMDのZen系（CIのランナーの znver3 と znver4）と、IntelのAtom系（tremont）である
// 修正前は「decl %esi; #APP addq $2, %rax #NO_APP; jne」となり、jne が addq の書いたフラグで分岐してループが終わらなかった
TEST_F(LlvmAsmTest, LoopBranchDoesNotReadFlagsWrittenByAsm) {
    const std::string code = loadCase("asmflags");
    for (const std::string cpu : {"znver3", "znver4", "tremont"}) {
        SCOPED_TRACE(cpu);
        const std::string assembly = compileToX86Assembly(code, cpu);
        const auto lines = functionLines(assembly, "count_up");
        ASSERT_FALSE(lines.empty()) << "count_up が見つからない:\n" << assembly;

        // 検査の前提: ループの中に __asm__ と条件分岐がある
        const std::string body = joinLines(lines);
        EXPECT_NE(body.find("#NO_APP"), std::string::npos) << body;
        EXPECT_TRUE(std::regex_search(body, std::regex(R"(\n\s+j(?!mp\b)[a-z]+\s)"))) << body;

        EXPECT_TRUE(branchesReadingAsmFlags(lines).empty()) << body;
    }
}

// x86のターゲットでは、オペランドの無い __asm__、must {} の前後のコンパイラバリア、プロローグ無しの関数の __asm__ にも、条件フラグなどのクロバーが付く
// 言語仕様（10.20節）の「オペランドの有無に関係なく条件フラグを書き換えうるものとして扱う」を、オペランド付きの __asm__ 以外の経路でも確かめる
TEST_F(LlvmAsmTest, NoOperandAndNakedAsmClobberFlagsOnX86) {
    const std::string code = loadCase("asmbare");
    for (const auto& target : x86Targets()) {
        SCOPED_TRACE(target.triple);
        const auto calls = inlineAsmCalls(compileToIr(code, target));
        bool sawNoOperand = false;
        bool sawBarrier = false;
        bool sawNaked = false;
        for (const auto& call : calls) {
            SCOPED_TRACE(call.line);
            EXPECT_NE(call.constraints.find("~{flags}"), std::string::npos);
            EXPECT_NE(call.constraints.find("~{dirflag}"), std::string::npos);
            EXPECT_NE(call.constraints.find("~{fpsr}"), std::string::npos);
            if (call.code == "addq $$1, %rax") {
                sawNoOperand = true;
            }
            if (call.code.empty()) {
                sawBarrier = true;
            }
            // プロローグ無しの関数では、オペランドが仮引数の引数レジスタの名前へ置き換わり、$N が残らない
            if (call.code.find("ret") != std::string::npos &&
                call.code.find('$') == std::string::npos) {
                sawNaked = true;
            }
        }
        // 検査の前提: 3つの経路がそれぞれ現れている
        EXPECT_TRUE(sawNoOperand);
        EXPECT_TRUE(sawBarrier);
        EXPECT_TRUE(sawNaked);
    }
}

// 入力だけのオペランド（r）に書いた仮引数は、allocaへ写さずに引数のレジスタのまま __asm__ へ渡す
// 写すと、O3 の最適化の後も、入出力用の小さな関数がスタックへ書いてから読み直す（__asm__ のオペランドの読み書きは volatile なので最適化で消えない）
TEST_F(LlvmAsmTest, InputOnlyParamOperandIsNotSpilled) {
    const std::string assembly = compileToX86Assembly(loadCase("asminput"), "x86-64");
    const auto lines = functionLines(assembly, "probe");
    ASSERT_FALSE(lines.empty()) << "probe が見つからない:\n" << assembly;
    const std::string body = joinLines(lines);
    EXPECT_NE(body.find("#APP"), std::string::npos) << body;
    EXPECT_EQ(body.find("%rsp"), std::string::npos) << body;
    EXPECT_EQ(body.find("%rbp"), std::string::npos) << body;
}

// プリミティブ型へのimplのメソッドの self は、__asm__ のオペランドへアドレスでなく値（i64）を渡す
// self は言語の上では long の値だが、MIRでは値の在りかを指すポインタ（*long）として渡されるため、ポインタ型の仮引数と同じ扱いでアドレス（ptr）を渡していた
TEST_F(LlvmAsmTest, PrimitiveSelfOperandPassesValue) {
    const auto calls =
        inlineAsmCalls(compileToIr(loadCase("asmself"), hostedTarget(kX86LinuxTriple)));
    bool sawTwice = false;
    bool sawBump = false;
    for (const auto& call : calls) {
        SCOPED_TRACE(call.line);
        // 呼び出しの実引数の並び（制約の文字列の直後の括弧の中）
        const auto args = call.line.substr(call.line.find("\"(") + 1);
        if (call.code.rfind("leaq", 0) == 0) {
            sawTwice = true;
            EXPECT_NE(args.find("(i64 "), std::string::npos);
            EXPECT_EQ(args.find("ptr "), std::string::npos);
        }
        if (call.code.rfind("addq", 0) == 0) {
            sawBump = true;
            EXPECT_NE(args.find("(i64 "), std::string::npos);
            EXPECT_EQ(args.find("ptr "), std::string::npos);
        }
    }
    // 検査の前提: 2つの __asm__ がそれぞれ現れている
    EXPECT_TRUE(sawTwice);
    EXPECT_TRUE(sawBump);
}

// 命令列の文字定数の中の '#' は、x86 の注釈の始まりではない
// 注釈とみなすと、後ろに直書きした %cl のクロバーと、同じ行の ret（プロローグ無しの関数の判定）を見落とす
TEST_F(LlvmAsmTest, QuotedHashDoesNotHideRegistersOrReturn) {
    const std::string ir = compileToIr(loadCase("asmquote"), TargetConfig::getBaremetalX86());
    bool sawMix = false;
    for (const auto& call : inlineAsmCalls(ir)) {
        if (call.code.find("movb $$'#', %cl") != std::string::npos) {
            sawMix = true;
            EXPECT_NE(call.constraints.find("~{rcx}"), std::string::npos) << call.line;
        }
    }
    EXPECT_TRUE(sawMix) << ir;
    // put_hash はプロローグ無しの関数（naked 属性）として出力される
    std::smatch define;
    ASSERT_TRUE(
        std::regex_search(ir, define, std::regex(R"(define void @put_hash\([^)]*\)[^#]*#(\d+))")))
        << ir;
    const std::string attrs = "attributes #" + define[1].str() + " = {";
    const auto pos = ir.find(attrs);
    ASSERT_NE(pos, std::string::npos) << ir;
    EXPECT_NE(ir.substr(pos, ir.find('\n', pos) - pos).find("naked"), std::string::npos) << ir;
}

}  // namespace
