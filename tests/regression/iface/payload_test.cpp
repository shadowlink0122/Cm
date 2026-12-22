// ヒープの無い出力先での、値からインターフェースへの変換のペイロードの複製の回帰テスト（LLVM IR）。
// Cmソース（tests/regression/cases/iface/payload/）を型検査・HIR・MIR・LLVMCodeGenへ通し、次を確かめる
// - 関数の中の変換は、変換箇所ごとに関数の入口のスタック領域（iface_payload）を用意し、その場で展開する複製（llvm.memcpy.inline）でペイロードを写す
// - グローバル変数とstatic変数の初期化子の中の変換は、内部リンケージの静的領域（iface_payload_static）へ複製する
// - 大きなペイロードも、その場で展開する複製で写す（最適化の後もmemcpyの呼び出しにならない）
#include "../../../src/internal/base/i18n.hpp"
#include "../../../src/internal/codegen/llvm/monitoring/compilation_guard.hpp"
#include "../../../src/internal/codegen/llvm/native/codegen.hpp"
#include "../../../src/internal/hir/lowering/lowering.hpp"
#include "../../../src/internal/mir/lowering/lowering.hpp"
#include "../../../src/internal/syntax/lexer/lexer.hpp"
#include "../../../src/internal/syntax/parser/parser.hpp"
#include "../../../src/internal/types/checking/checker.hpp"

#include <filesystem>
#include <fstream>
#include <gtest/gtest.h>
#include <llvm/IR/Constants.h>
#include <llvm/IR/Function.h>
#include <llvm/IR/GlobalVariable.h>
#include <llvm/IR/InstIterator.h>
#include <llvm/IR/Instructions.h>
#include <llvm/IR/IntrinsicInst.h>
#include <llvm/IR/LLVMContext.h>
#include <llvm/IR/Module.h>
#include <llvm/IRReader/IRReader.h>
#include <llvm/Support/MemoryBuffer.h>
#include <llvm/Support/SourceMgr.h>
#include <memory>
#include <random>
#include <set>
#include <sstream>
#include <string>
#include <vector>

using namespace cm;
namespace backend = cm::codegen::llvm_backend;
namespace fs = std::filesystem;

namespace {

// ヒープの無い出力先（ペイロードを変換箇所ごとの専用領域へ複製する）
const std::vector<backend::BuildTarget> kNoHeapTargets = {backend::BuildTarget::BaremetalX86,
                                                          backend::BuildTarget::BaremetalUEFI};

std::string target_name(backend::BuildTarget target) {
    return target == backend::BuildTarget::BaremetalUEFI ? "uefi" : "baremetal-x86";
}

// その場で展開する複製（llvm.memcpy.inline）の書き込み先
std::set<const llvm::Value*> inline_copy_destinations(const llvm::Module& module) {
    std::set<const llvm::Value*> out;
    for (const auto& func : module) {
        for (const auto& inst : llvm::instructions(func)) {
            if (const auto* copy = llvm::dyn_cast<llvm::MemCpyInlineInst>(&inst)) {
                out.insert(copy->getRawDest()->stripPointerCasts());
            }
        }
    }
    return out;
}

// 呼び出す関数の名前（組み込み関数を除く）
std::set<std::string> called_functions(const llvm::Module& module) {
    std::set<std::string> out;
    for (const auto& func : module) {
        for (const auto& inst : llvm::instructions(func)) {
            const auto* call = llvm::dyn_cast<llvm::CallBase>(&inst);
            const llvm::Function* callee = call ? call->getCalledFunction() : nullptr;
            if (callee && !callee->isIntrinsic()) {
                out.insert(callee->getName().str());
            }
        }
    }
    return out;
}

class IfacePayloadTest : public ::testing::Test {
   protected:
    void SetUp() override {
        i18n::set_language(i18n::Lang::En);
        // テストごとに空の作業ディレクトリを用意する（並列に実行しても衝突しないよう乱数を名前に含める）
        const auto* info = ::testing::UnitTest::GetInstance()->current_test_info();
        work_dir_ =
            fs::path(::testing::TempDir()) / ("cm_iface_payload_" + std::string(info->name()) +
                                              "_" + std::to_string(std::random_device{}()));
        fs::remove_all(work_dir_);
        fs::create_directories(work_dir_);
    }

    void TearDown() override {
        std::error_code ec;
        fs::remove_all(work_dir_, ec);
    }

    // レクサー → パーサー → 型検査 → HIR → MIR（実コンパイルと同じ順序）
    static std::unique_ptr<mir::MirProgram> lower_case(const std::string& name) {
        const std::string path = std::string(CM_IFACE_CASE_DIR) + "/" + name + ".cm";
        std::ifstream in(path);
        EXPECT_TRUE(in.is_open()) << "ケースファイルを読み込めません: " << path;
        std::stringstream buf;
        buf << in.rdbuf();
        // Lexerはソースをstring_viewで参照するため、ソースの文字列は字句解析を終えるまで生かしておく
        const std::string code = buf.str();
        Lexer lex(code);
        std::vector<Token> tokens = lex.tokenize();
        Parser parser(tokens);
        auto ast = parser.parse();

        TypeChecker checker;
        EXPECT_TRUE(checker.check(ast)) << name;

        hir::HirLowering hir_lowering;
        auto hir = hir_lowering.lower(ast);
        mir::MirLowering mir_lowering;
        return std::make_unique<mir::MirProgram>(mir_lowering.lower(hir));
    }

    // 最適化を終えたLLVM IRを読み直したモジュール
    std::unique_ptr<llvm::Module> compile_ir(const std::string& name, backend::BuildTarget target,
                                             int opt_level) {
        auto program = lower_case(name);
        backend::LLVMCodeGen::Options options;
        options.target = target;
        options.format = backend::LLVMCodeGen::OutputFormat::LLVMIR;
        options.optimizationLevel = opt_level;
        options.outputFile = (work_dir_ / (fs::path(name).filename().string() + ".ll")).string();
        backend::LLVMCodeGen codegen(options);
        // 無限ループ検出の統計はスレッド内で共有されるため、コード生成ごとに初期化する
        codegen::get_compilation_guard().reset();
        codegen.compile(*program);

        llvm::SMDiagnostic error;
        auto buffer = llvm::MemoryBuffer::getMemBufferCopy(codegen.getIRString(), name);
        auto module = llvm::parseIR(buffer->getMemBufferRef(), error, llvm_context_);
        EXPECT_TRUE(module) << name << ": " << error.getMessage().str();
        return module;
    }

    llvm::LLVMContext llvm_context_;
    fs::path work_dir_;
};

// 関数の中の変換は、変換箇所ごとに入口のスタック領域を用意し、その場で展開する複製でペイロードを写す
TEST_F(IfacePayloadTest, LocalConversionCopiesPayloadIntoEntrySlotPerSite) {
    for (auto target : kNoHeapTargets) {
        SCOPED_TRACE(target_name(target));
        auto module = compile_ir("payload/local", target, 0);
        ASSERT_TRUE(module);
        const llvm::Function* func = module->getFunction("twice");
        ASSERT_NE(func, nullptr);

        const auto destinations = inline_copy_destinations(*module);
        size_t slots = 0;
        for (const auto& inst : func->getEntryBlock()) {
            const auto* alloca = llvm::dyn_cast<llvm::AllocaInst>(&inst);
            if (!alloca || !alloca->getName().startswith("iface_payload")) {
                continue;
            }
            ++slots;
            EXPECT_EQ(destinations.count(alloca), 1u)
                << "専用領域へのその場で展開する複製がありません: " << alloca->getName().str();
        }
        // 2つの変換箇所（a・b）に1つずつ
        EXPECT_EQ(slots, 2u);
        // ヒープを使わない
        EXPECT_EQ(called_functions(*module).count("malloc"), 0u);
    }
}

// グローバル変数とstatic変数の初期化子の中の変換は、内部リンケージの静的領域へ複製する
TEST_F(IfacePayloadTest, InitializerConversionCopiesPayloadIntoInternalGlobal) {
    for (auto target : kNoHeapTargets) {
        SCOPED_TRACE(target_name(target));
        auto module = compile_ir("payload/static", target, 0);
        ASSERT_TRUE(module);

        const auto destinations = inline_copy_destinations(*module);
        size_t statics = 0;
        for (const auto& global : module->globals()) {
            if (!global.getName().startswith("iface_payload_static")) {
                continue;
            }
            ++statics;
            EXPECT_TRUE(global.hasInternalLinkage()) << global.getName().str();
            EXPECT_EQ(destinations.count(&global), 1u)
                << "静的領域へのその場で展開する複製がありません: " << global.getName().str();
        }
        // g_shの初期化子とs_shの初期化子に1つずつ
        EXPECT_EQ(statics, 2u);
        // 初期化子の中の変換は、関数の入口のスタック領域を使わない
        for (const auto& func : *module) {
            for (const auto& inst : llvm::instructions(func)) {
                const auto* alloca = llvm::dyn_cast<llvm::AllocaInst>(&inst);
                EXPECT_FALSE(alloca && alloca->getName().startswith("iface_payload"))
                    << func.getName().str();
            }
        }
    }
}

// 大きなペイロード（320バイト）も、専用領域へその場で展開する複製で写す
// llvm.memcpy.inlineは最適化の後も外部の関数を呼ばずに展開されるため、ヒープの無い出力先が持たないmemcpyを必要としない
TEST_F(IfacePayloadTest, LargePayloadIsCopiedInline) {
    for (auto target : kNoHeapTargets) {
        SCOPED_TRACE(target_name(target));
        auto module = compile_ir("payload/large", target, 0);
        ASSERT_TRUE(module);
        const llvm::Function* func = module->getFunction("run");
        ASSERT_NE(func, nullptr);
        bool found = false;
        for (const auto& inst : llvm::instructions(*func)) {
            const auto* copy = llvm::dyn_cast<llvm::MemCpyInlineInst>(&inst);
            if (!copy) {
                continue;
            }
            const auto* length = llvm::dyn_cast<llvm::ConstantInt>(copy->getLength());
            const auto* slot =
                llvm::dyn_cast<llvm::AllocaInst>(copy->getRawDest()->stripPointerCasts());
            found |= length && length->getZExtValue() == 320 && slot &&
                     slot->getName().startswith("iface_payload");
        }
        EXPECT_TRUE(found) << "320バイトのペイロードのその場で展開する複製がありません";
    }
}

}  // namespace
