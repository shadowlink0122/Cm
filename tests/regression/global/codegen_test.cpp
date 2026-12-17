// グローバル変数の初期化子のLLVM IRの回帰テスト。
// UEFIの出力で、定数だけの初期化子がグローバル変数の初期値（データ領域）になり、入口のefi_mainが実行時の初期化関数を最初に呼ぶことを確かめる
#include "../../../src/internal/codegen/llvm/core/mir_to_llvm.hpp"
#include "../../../src/internal/hir/lowering/lowering.hpp"
#include "../../../src/internal/mir/lowering/lowering.hpp"
#include "../../../src/internal/mir/passes/cleanup/program_dce.hpp"
#include "../../../src/internal/syntax/lexer/lexer.hpp"
#include "../../../src/internal/syntax/parser/parser.hpp"
#include "../../../src/internal/types/checking/checker.hpp"

#include <fstream>
#include <gtest/gtest.h>
#include <llvm/IR/Constants.h>
#include <llvm/IR/DerivedTypes.h>
#include <llvm/IR/Function.h>
#include <llvm/IR/GlobalVariable.h>
#include <llvm/IR/Instructions.h>
#include <llvm/IR/Module.h>
#include <llvm/Support/raw_ostream.h>
#include <memory>
#include <sstream>
#include <string>
#include <vector>

using namespace cm;
using cm::codegen::llvm_backend::LLVMContext;
using cm::codegen::llvm_backend::MIRToLLVM;
using cm::codegen::llvm_backend::TargetConfig;

namespace {

class GlobalCodegenTest : public ::testing::Test {
   protected:
    std::string load_case(const std::string& name) {
        std::string path = std::string(CM_GLOBAL_INIT_CASE_DIR) + "/" + name + ".cm";
        std::ifstream ifs(path);
        EXPECT_TRUE(ifs.is_open()) << "ケースファイルを読み込めません: " << path;
        std::stringstream ss;
        ss << ifs.rdbuf();
        return ss.str();
    }

    // cm compile --target=uefi と同じ扱い（入口はefi_main・入口が必須）でMIRへloweringし、未使用の関数と構造体を除いてから、UEFIのLLVM IRへ変換する
    void compile_uefi(const std::string& code) {
        Lexer lex(code);
        std::vector<Token> tokens = lex.tokenize();
        Parser p(tokens);
        ast_ = std::make_unique<ast::Program>(p.parse());

        TypeChecker checker;
        ASSERT_TRUE(checker.check(*ast_));

        hir::HirLowering hir_lowering;
        hir_ = std::make_unique<hir::HirProgram>(hir_lowering.lower(*ast_));

        mir::GlobalInitPolicy policy;
        policy.entry_function = "efi_main";
        policy.require_entry = true;
        mir::MirLowering mir_lowering;
        mir_lowering.set_global_init_policy(policy);
        mir_ = std::make_unique<mir::MirProgram>(mir_lowering.lower(*hir_));
        ASSERT_TRUE(mir_lowering.mir_diagnostics().empty());
        mir::opt::ProgramDeadCodeElimination program_dce;
        program_dce.run(*mir_);

        context_ =
            std::make_unique<LLVMContext>("global_codegen", TargetConfig::getBaremetalUEFI());
        MIRToLLVM converter(*context_);
        converter.convert(*mir_);
    }

    llvm::Module& module() { return context_->getModule(); }

    std::string ir() {
        std::string text;
        llvm::raw_string_ostream os(text);
        module().print(os, nullptr);
        return os.str();
    }

    // 定数の整数値（整数でなければ失敗を記録して0）
    static uint64_t int_of(const llvm::Constant* c) {
        const auto* ci = llvm::dyn_cast_or_null<llvm::ConstantInt>(c);
        EXPECT_NE(ci, nullptr);
        return ci ? ci->getZExtValue() : 0;
    }

    std::unique_ptr<ast::Program> ast_;
    std::unique_ptr<hir::HirProgram> hir_;
    std::unique_ptr<mir::MirProgram> mir_;
    std::unique_ptr<LLVMContext> context_;
};

// 定数だけの初期化子は、構造体・配列のグローバル変数の初期値になる（UEFIでefi_mainから読んでも0にならない）
TEST_F(GlobalCodegenTest, UefiConstantInitializersBecomeGlobalInitializers) {
    compile_uefi(load_case("uefi-codegen"));
    ASSERT_NE(context_, nullptr);

    const auto* cfg = module().getGlobalVariable("g_cfg", true);
    ASSERT_NE(cfg, nullptr) << ir();
    ASSERT_TRUE(cfg->hasInitializer());
    const auto* cfg_init = llvm::dyn_cast<llvm::ConstantStruct>(cfg->getInitializer());
    ASSERT_NE(cfg_init, nullptr) << ir();
    EXPECT_EQ(int_of(cfg_init->getAggregateElement(0u)), 0xB8000u);
    EXPECT_EQ(int_of(cfg_init->getAggregateElement(1u)), 16u);
    // 整数からのポインタは0でないアドレスの定数になる
    const llvm::Constant* vga = cfg_init->getAggregateElement(2u);
    ASSERT_NE(vga, nullptr);
    EXPECT_FALSE(vga->isNullValue()) << ir();
    EXPECT_EQ(int_of(cfg_init->getAggregateElement(3u)), 16384u);

    const auto* table = module().getGlobalVariable("g_table", true);
    ASSERT_NE(table, nullptr);
    ASSERT_TRUE(table->hasInitializer());
    const llvm::Constant* table_init = table->getInitializer();
    EXPECT_FALSE(table_init->isNullValue()) << ir();
    EXPECT_EQ(int_of(table_init->getAggregateElement(0u)), 1u);
    EXPECT_EQ(int_of(table_init->getAggregateElement(2u)), 3u);
}

// 実行時の初期化子は初期化関数へまとまり、efi_mainの本体がそれを最初に呼ぶ
TEST_F(GlobalCodegenTest, UefiEntryCallsGlobalInitFirst) {
    compile_uefi(load_case("uefi-codegen"));
    ASSERT_NE(context_, nullptr);

    const auto* init_fn = module().getFunction(mir::kGlobalInitFunction);
    ASSERT_NE(init_fn, nullptr) << ir();
    EXPECT_FALSE(init_fn->isDeclaration());

    const auto* entry = module().getFunction("efi_main");
    ASSERT_NE(entry, nullptr) << ir();
    ASSERT_FALSE(entry->isDeclaration());
    // 入口ブロックは局所変数の確保だけを持つため、ブロックの並び順で最初の呼び出しを探す
    const llvm::CallInst* first_call = nullptr;
    for (const auto& block : *entry) {
        for (const auto& inst : block) {
            if (const auto* call = llvm::dyn_cast<llvm::CallInst>(&inst)) {
                first_call = call;
                break;
            }
        }
        if (first_call) {
            break;
        }
    }
    ASSERT_NE(first_call, nullptr) << ir();
    ASSERT_NE(first_call->getCalledFunction(), nullptr) << ir();
    EXPECT_EQ(first_call->getCalledFunction()->getName().str(), mir::kGlobalInitFunction) << ir();
}

// 関数の無いプログラムでも、構造体とジェネリック構造体の配列の静的な初期値は、それぞれの構造体のレイアウトのLLVMの型で出力される
// 未使用の構造体の除去がグローバル変数の型を見落とすと、型が既定の形に置き換わり、初期値と食い違って変換が失敗する
TEST_F(GlobalCodegenTest, NoFunctionProgramKeepsStructLayouts) {
    compile_uefi(load_case("no-function"));
    ASSERT_NE(context_, nullptr);

    auto* pair_type = llvm::StructType::getTypeByName(module().getContext(), "Pair$1$3$int");
    ASSERT_NE(pair_type, nullptr) << ir();
    ASSERT_EQ(pair_type->getNumElements(), 2u) << ir();
    EXPECT_TRUE(pair_type->getElementType(0)->isIntegerTy(32)) << ir();
    EXPECT_TRUE(pair_type->getElementType(1)->isIntegerTy(32)) << ir();

    const auto* pairs = module().getGlobalVariable("g_pairs", true);
    ASSERT_NE(pairs, nullptr) << ir();
    ASSERT_TRUE(pairs->hasInitializer());
    const llvm::Constant* second = pairs->getInitializer()->getAggregateElement(1u);
    ASSERT_NE(second, nullptr) << ir();
    EXPECT_EQ(int_of(second->getAggregateElement(0u)), 7u);
    EXPECT_EQ(int_of(second->getAggregateElement(1u)), 8u);

    auto* console_type = llvm::StructType::getTypeByName(module().getContext(), "Console");
    ASSERT_NE(console_type, nullptr) << ir();
    ASSERT_EQ(console_type->getNumElements(), 2u) << ir();
    EXPECT_TRUE(console_type->getElementType(0)->isPointerTy()) << ir();
    const auto* console = module().getGlobalVariable("g_console", true);
    ASSERT_NE(console, nullptr) << ir();
    ASSERT_TRUE(console->hasInitializer());
    EXPECT_EQ(int_of(console->getInitializer()->getAggregateElement(1u)), 2u);
}

// 関数名とラムダを初期化子に持つグローバル変数へ、初期化関数が関数のアドレスを格納する
// （関数参照の代入を関数の中の値の差し替えで済ませると、efi_mainから読む値がヌルのままになる）
TEST_F(GlobalCodegenTest, UefiFunctionReferenceInitializersAreStored) {
    compile_uefi(load_case("function-ref"));
    ASSERT_NE(context_, nullptr);

    const auto* init_fn = module().getFunction(mir::kGlobalInitFunction);
    ASSERT_NE(init_fn, nullptr) << ir();
    // 格納先のグローバル変数ごとに、格納する値が関数かを調べる
    auto stores_function_to = [&](const std::string& global_name) {
        const auto* gv = module().getGlobalVariable(global_name, true);
        EXPECT_NE(gv, nullptr) << ir();
        if (!gv) {
            return false;
        }
        for (const auto& block : *init_fn) {
            for (const auto& inst : block) {
                const auto* store = llvm::dyn_cast<llvm::StoreInst>(&inst);
                if (store && store->getPointerOperand() == gv &&
                    llvm::isa<llvm::Function>(store->getValueOperand())) {
                    return true;
                }
            }
        }
        return false;
    };
    EXPECT_TRUE(stores_function_to("g_op")) << ir();
    EXPECT_TRUE(stores_function_to("g_dbl")) << ir();
}

// 要素数の大きい配列の静的な初期値は、要素ごとの定数を並べずに出力する
// （全ての要素がゼロならゼロの配列の定数、整数の配列は詰めたデータの定数。省いた末尾の要素はゼロ）
TEST_F(GlobalCodegenTest, LargeArrayInitializersAreCompact) {
    compile_uefi(load_case("large-array"));
    ASSERT_NE(context_, nullptr);

    const auto* heap = module().getGlobalVariable("g_heap", true);
    ASSERT_NE(heap, nullptr) << ir();
    ASSERT_TRUE(heap->hasInitializer());
    EXPECT_TRUE(llvm::isa<llvm::ConstantAggregateZero>(heap->getInitializer()));

    const auto* table = module().getGlobalVariable("g_table", true);
    ASSERT_NE(table, nullptr);
    ASSERT_TRUE(table->hasInitializer());
    const auto* table_data = llvm::dyn_cast<llvm::ConstantDataArray>(table->getInitializer());
    ASSERT_NE(table_data, nullptr);
    ASSERT_EQ(table_data->getNumElements(), 65536u);
    EXPECT_EQ(table_data->getElementAsInteger(0), 1u);
    EXPECT_EQ(table_data->getElementAsInteger(2), 3u);
    EXPECT_EQ(table_data->getElementAsInteger(3), 0u);
    EXPECT_EQ(table_data->getElementAsInteger(65535), 0u);

    // 負の値も型の幅のビット列で詰める
    const auto* small = module().getGlobalVariable("g_small", true);
    ASSERT_NE(small, nullptr);
    ASSERT_TRUE(small->hasInitializer());
    const auto* small_data = llvm::dyn_cast<llvm::ConstantDataArray>(small->getInitializer());
    ASSERT_NE(small_data, nullptr);
    EXPECT_EQ(static_cast<int64_t>(small_data->getElementAsInteger(0)), -1);
    EXPECT_EQ(small_data->getElementAsInteger(2), 7u);
    EXPECT_EQ(small_data->getElementAsInteger(3), 0u);
}

}  // namespace
