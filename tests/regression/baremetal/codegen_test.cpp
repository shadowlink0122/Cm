// ============================================================
// ベアメタル向けLLVMコード生成の回帰テスト
// ============================================================
// Cmソース → 型検査 → MIR → LLVMCodeGen（ベアメタルのターゲット）を通し、ターゲットごとの仕上げを検証する
// - baremetal-x86: 全ての関数定義にnoredzoneを付け、スタックポインタより下の領域（レッドゾーン）を使わない
// - baremetal-arm: mainを呼ぶ_startの合成と、利用者が_startを定義した場合の扱い
// - baremetal-arm: 合成する_startはmainへ渡す値を持たないため、_startを定義しないプログラムの仮引数を持つmainは型検査で位置つきのエラーにする
// - baremetal-arm: 合成した_startが呼ぶmemcpy・memsetを呼べない形（長さを32bitより狭い整数型で受ける形を含む）で定義した場合は、期待する形を示すエラーにする
// - baremetal-arm: リンカスクリプトの雛形は求められたときだけ新しいファイルとして書き出し、書き出せない場合は結果で返す
// Cmソースは tests/regression/cases/baremetal/ の .cm ファイルに分割している（レッドゾーンは redzone/、スタートアップコードは start/）

#include "internal/codegen/llvm/native/codegen.hpp"

#include "internal/base/i18n.hpp"
#include "internal/codegen/llvm/monitoring/compilation_guard.hpp"
#include "internal/hir/lowering/lowering.hpp"
#include "internal/mir/lowering/lowering.hpp"
#include "internal/syntax/lexer/lexer.hpp"
#include "internal/syntax/parser/parser.hpp"
#include "internal/types/checking/checker.hpp"

#include <filesystem>
#include <fstream>
#include <gtest/gtest.h>
#include <llvm/ADT/SmallString.h>
#include <llvm/IR/CFG.h>
#include <llvm/IR/Constants.h>
#include <llvm/IR/Function.h>
#include <llvm/IR/InstIterator.h>
#include <llvm/IR/Instructions.h>
#include <llvm/IR/LLVMContext.h>
#include <llvm/IR/LegacyPassManager.h>
#include <llvm/IR/Module.h>
#include <llvm/IRReader/IRReader.h>
#include <llvm/Support/MemoryBuffer.h>
#include <llvm/Support/SourceMgr.h>
#include <llvm/Support/raw_ostream.h>
#include <llvm/Target/TargetMachine.h>
#include <memory>
#include <random>
#include <regex>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <system_error>
#include <vector>

using namespace cm;
namespace backend = cm::codegen::llvm_backend;
namespace fs = std::filesystem;

namespace {

// 利用者が用意したリンカスクリプト（上書きされていないことを内容で確かめる）
constexpr const char* kUserLinkerScript = "/* 利用者のボード用リンカスクリプト */\n";

std::string read_file(const fs::path& path) {
    std::ifstream in(path, std::ios::binary);
    std::stringstream buf;
    buf << in.rdbuf();
    return buf.str();
}

void write_file(const fs::path& path, const std::string& content) {
    std::ofstream out(path, std::ios::binary);
    out << content;
}

std::set<std::string> list_directory(const fs::path& dir) {
    std::set<std::string> names;
    for (const auto& entry : fs::directory_iterator(dir)) {
        names.insert(entry.path().filename().string());
    }
    return names;
}

// 呼び出し先の名前（LLVMの組み込み関数のmemcpy・memsetは、ライブラリ関数の名前に読み替える）
// 最適化すると、memcpy・memsetの呼び出しは組み込み関数（llvm.memcpy.* など）に置き換わることがある
// インラインアセンブリとその他の組み込み関数は空文字列を返す
std::string callee_name(const llvm::CallBase& call) {
    const llvm::Function* callee = call.getCalledFunction();
    if (!callee) {
        return "";
    }
    switch (callee->getIntrinsicID()) {
        case llvm::Intrinsic::memcpy:
            return "memcpy";
        case llvm::Intrinsic::memset:
            return "memset";
        case llvm::Intrinsic::not_intrinsic:
            return callee->getName().str();
        default:
            return "";
    }
}

// 関数が直接呼ぶ関数の名前（命令の順）
std::vector<std::string> called_functions(const llvm::Function& func) {
    std::vector<std::string> names;
    for (const auto& inst : llvm::instructions(func)) {
        const auto* call = llvm::dyn_cast<llvm::CallBase>(&inst);
        if (!call) {
            continue;
        }
        std::string name = callee_name(*call);
        if (!name.empty()) {
            names.push_back(name);
        }
    }
    return names;
}

// カレントディレクトリを一時的に移す（既定でカレントディレクトリへファイルを書き出さないことを確かめるため）
class ScopedCurrentPath {
   public:
    explicit ScopedCurrentPath(const fs::path& path) : saved_(fs::current_path()) {
        fs::current_path(path);
    }
    ~ScopedCurrentPath() {
        std::error_code ec;
        fs::current_path(saved_, ec);
    }
    ScopedCurrentPath(const ScopedCurrentPath&) = delete;
    ScopedCurrentPath& operator=(const ScopedCurrentPath&) = delete;

   private:
    fs::path saved_;
};

// ディレクトリの権限を一時的に変える（書き込めないディレクトリを作り、テストの後で作業ディレクトリを消せるよう元に戻す）
class ScopedPermissions {
   public:
    ScopedPermissions(const fs::path& path, fs::perms perms)
        : path_(path), saved_(fs::status(path).permissions()) {
        fs::permissions(path, perms, fs::perm_options::replace);
    }
    ~ScopedPermissions() {
        std::error_code ec;
        fs::permissions(path_, saved_, fs::perm_options::replace, ec);
    }
    ScopedPermissions(const ScopedPermissions&) = delete;
    ScopedPermissions& operator=(const ScopedPermissions&) = delete;

   private:
    fs::path path_;
    fs::perms saved_;
};

// 型検査のエラー（位置はソースの中のバイト範囲）
struct CheckError {
    uint32_t start;
    uint32_t end;
    std::string message;
};

// 型検査の結果（エラーの位置をソースの文字列で確かめるため、ソースも持つ）
struct CheckResult {
    std::string code;
    bool ok = false;
    std::vector<CheckError> errors;
};

}  // namespace

class BaremetalCodegenTest : public ::testing::Test {
   protected:
    void SetUp() override {
        // テストごとに空の作業ディレクトリを用意する（並列に実行しても衝突しないよう乱数を名前に含める）
        const auto* info = ::testing::UnitTest::GetInstance()->current_test_info();
        work_dir_ =
            fs::path(::testing::TempDir()) / ("cm_baremetal_codegen_" + std::string(info->name()) +
                                              "_" + std::to_string(std::random_device{}()));
        fs::remove_all(work_dir_);
        fs::create_directories(work_dir_);
    }

    void TearDown() override {
        std::error_code ec;
        fs::remove_all(work_dir_, ec);
    }

    // ケース名はケースのディレクトリからの相対パス（拡張子なし。例: start/main）
    static std::string load_case(const std::string& name) {
        std::string path = std::string(CM_BAREMETAL_CASE_DIR) + "/" + name + ".cm";
        std::ifstream in(path);
        EXPECT_TRUE(in.is_open()) << "テストケースを開けません: " << path;
        std::stringstream buf;
        buf << in.rdbuf();
        return buf.str();
    }

    // レクサー → パーサー → 型検査（mainを引数なしで呼ぶ出力先の検査を有効にするかを選ぶ）
    static CheckResult check_case(const std::string& name, bool main_called_without_arguments) {
        CheckResult result;
        result.code = load_case(name);
        Lexer lex(result.code);
        std::vector<Token> tokens = lex.tokenize();
        Parser parser(tokens);
        auto ast = parser.parse();

        TypeChecker checker;
        checker.set_main_called_without_arguments(main_called_without_arguments);
        result.ok = checker.check(ast);
        for (const auto& diagnostic : checker.diagnostics()) {
            if (diagnostic.severity == Severity::Error) {
                result.errors.push_back(
                    {diagnostic.span.start, diagnostic.span.end, diagnostic.message});
            }
        }
        return result;
    }

    // レクサー → パーサー → 型検査 → HIR → MIR（実コンパイルと同じ順序）
    static std::unique_ptr<mir::MirProgram> lower_case(const std::string& name) {
        // Lexerはソースをstring_viewで参照するため、ソースの文字列は字句解析を終えるまで生かしておく
        const std::string code = load_case(name);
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

    // 1回のコード生成を、cmコマンドの1回のコンパイルと同じ状態から始める
    // 無限ループ検出の統計はスレッド内で共有されるため、初期化しないと、同じ関数を何度もコード生成したときにループと誤検出する
    static void begin_compilation() { codegen::get_compilation_guard().reset(); }

    // 作業ディレクトリに置く出力ファイルのパス（ケース名のディレクトリ部分は除く）
    fs::path output_path(const std::string& name, const std::string& extension) const {
        return work_dir_ / (fs::path(name).filename().string() + extension);
    }

    // 最適化を終えたLLVM IRを読み直したモジュール
    std::unique_ptr<llvm::Module> compile_ir(const std::string& name, backend::BuildTarget target,
                                             int opt_level) {
        auto program = lower_case(name);
        backend::LLVMCodeGen::Options options;
        options.target = target;
        options.format = backend::LLVMCodeGen::OutputFormat::LLVMIR;
        options.optimizationLevel = opt_level;
        options.outputFile = output_path(name, ".ll").string();
        backend::LLVMCodeGen codegen(options);
        begin_compilation();
        codegen.compile(*program);

        llvm::SMDiagnostic error;
        auto buffer = llvm::MemoryBuffer::getMemBufferCopy(codegen.getIRString(), name);
        auto module = llvm::parseIR(buffer->getMemBufferRef(), error, llvm_context_);
        EXPECT_TRUE(module) << name << ": " << error.getMessage().str();
        return module;
    }

    // ベアメタルARMのコード生成が例外で止まったときのメッセージ（止まらなければ空文字列）
    std::string arm_codegen_error(const std::string& name, int opt_level) {
        auto program = lower_case(name);
        backend::LLVMCodeGen::Options options;
        options.target = backend::BuildTarget::Baremetal;
        options.format = backend::LLVMCodeGen::OutputFormat::LLVMIR;
        options.optimizationLevel = opt_level;
        options.outputFile = output_path(name, ".ll").string();
        backend::LLVMCodeGen codegen(options);
        begin_compilation();
        try {
            codegen.compile(*program);
        } catch (const std::exception& e) {
            return e.what();
        }
        return "";
    }

    // 最適化を終えたモジュールから、コンパイラと同じ設定（最適化レベルを含む）のTargetMachineでアセンブリ（AT&T構文）を作る
    // オブジェクトを出力するときと同じ機械語の生成を、逆アセンブラを使わずに文字列で確かめるために使う
    static std::string emit_assembly(llvm::Module& module, backend::BuildTarget target,
                                     int opt_level) {
        // コード生成（LLVMCodeGen）と同じく、ターゲットの既定の設定に最適化レベルを指定して命令選択とレジスタ割り当てを揃える
        backend::TargetConfig config = backend::TargetConfig::getDefault(target);
        config.optLevel = opt_level;
        backend::TargetManager manager(config);
        manager.initialize();
        llvm::TargetMachine* machine = manager.getTargetMachine();
        EXPECT_NE(machine, nullptr);
        if (!machine) {
            return "";
        }
        llvm::SmallString<0> buffer;
        llvm::raw_svector_ostream out(buffer);
        llvm::legacy::PassManager passes;
#if LLVM_VERSION_MAJOR >= 18
        const auto file_type = llvm::CodeGenFileType::AssemblyFile;
#else
        const auto file_type = llvm::CGFT_AssemblyFile;
#endif
        EXPECT_FALSE(machine->addPassesToEmitFile(passes, out, nullptr, file_type));
        passes.run(module);
        return std::string(buffer.str());
    }

    // ベアメタルARMのオブジェクトを出力し、リンカスクリプトの雛形の書き出し結果を返す（errorを渡すと、書き出せなかった理由を入れる）
    backend::LinkerScriptResult compile_arm_object(const std::string& name, const fs::path& output,
                                                   const std::string& linker_script,
                                                   std::string* error = nullptr) {
        auto program = lower_case(name);
        backend::LLVMCodeGen::Options options;
        options.target = backend::BuildTarget::Baremetal;
        options.format = backend::LLVMCodeGen::OutputFormat::ObjectFile;
        options.optimizationLevel = 2;
        options.outputFile = output.string();
        options.linkerScript = linker_script;
        backend::LLVMCodeGen codegen(options);
        begin_compilation();
        codegen.compile(*program);
        if (error) {
            *error = codegen.getLinkerScriptError();
        }
        return codegen.getLinkerScriptResult();
    }

    fs::path work_dir_;
    llvm::LLVMContext llvm_context_;
};

// ============================================================
// baremetal-x86: レッドゾーンを使わない（#784）
// ============================================================

// 全ての関数定義にnoredzoneを付ける（最適化レベルによらない）
TEST_F(BaremetalCodegenTest, X86AllFunctionDefinitionsHaveNoRedZone) {
    for (int level : {0, 2, 3}) {
        auto module = compile_ir("redzone/leaf", backend::BuildTarget::BaremetalX86, level);
        ASSERT_TRUE(module);
        size_t definitions = 0;
        for (const auto& func : *module) {
            if (func.isDeclaration()) {
                continue;
            }
            ++definitions;
            EXPECT_TRUE(func.hasFnAttribute(llvm::Attribute::NoRedZone))
                << "-O" << level << ": " << func.getName().str();
        }
        EXPECT_GE(definitions, 1u) << "-O" << level;
    }
}

// 葉関数もスタックフレームを確保し、スタックポインタより下（-N(%rsp)）を読み書きしない
// レッドゾーンに置いた局所変数は、割り込みでCPUが積む戻り先の情報や __asm__ のpushで上書きされる
// 機械語の生成もコンパイラと同じ最適化レベルで行う（-O0の命令選択とレジスタ割り当ては、局所変数をメモリに置く範囲が最も広い）
TEST_F(BaremetalCodegenTest, X86LeafFunctionsDoNotUseStackBelowStackPointer) {
    const std::regex below_stack_pointer(R"(-(0x)?[0-9a-fA-F]+\(%rsp\))");
    for (int level : {0, 2, 3}) {
        auto module = compile_ir("redzone/leaf", backend::BuildTarget::BaremetalX86, level);
        ASSERT_TRUE(module);
        std::string assembly = emit_assembly(*module, backend::BuildTarget::BaremetalX86, level);
        // 局所変数をメモリに置く葉関数が、最適化の後も残っている
        ASSERT_NE(assembly.find("add_through_pointers:"), std::string::npos) << "-O" << level;
        ASSERT_NE(assembly.find("pick:"), std::string::npos) << "-O" << level;
        std::smatch match;
        EXPECT_FALSE(std::regex_search(assembly, match, below_stack_pointer))
            << "-O" << level << ": " << match.str();
    }
}

// noredzoneはbaremetal-x86だけに付ける（他のターゲットの関数属性は変えない）
TEST_F(BaremetalCodegenTest, OtherTargetsKeepFunctionAttributes) {
    std::vector<backend::BuildTarget> targets = {backend::BuildTarget::Native,
                                                 backend::BuildTarget::BaremetalUEFI};
#ifndef CM_NO_CROSS_TARGETS
    targets.push_back(backend::BuildTarget::Baremetal);
#endif
    for (auto target : targets) {
        auto module = compile_ir("redzone/leaf", target, 2);
        ASSERT_TRUE(module);
        for (const auto& func : *module) {
            EXPECT_FALSE(func.hasFnAttribute(llvm::Attribute::NoRedZone))
                << module->getTargetTriple() << ": " << func.getName().str();
        }
    }
}

// ============================================================
// baremetal-arm: 仮引数を持つmainの型検査（コンパイラが合成する_startはmainへ渡す値を持たない）
// ============================================================

// _startを定義しないプログラムでは、仮引数を持つmainをmainの名前の位置でエラーにする（整数の仮引数とスライスの仮引数の両方）
TEST_F(BaremetalCodegenTest, ArmMainWithParametersIsRejectedAtItsName) {
    const std::string expected = i18n::msg(i18n::MsgId::TypeMainCannotTakeParametersOnBaremetalArm);
    for (const char* name : {"start/main-params", "start/main-slice"}) {
        CheckResult result = check_case(name, true);
        EXPECT_FALSE(result.ok) << name;
        ASSERT_EQ(result.errors.size(), 1u) << name;
        const CheckError& error = result.errors.front();
        EXPECT_EQ(error.message, expected) << name;
        ASSERT_LE(error.end, result.code.size()) << name;
        ASSERT_LE(error.start, error.end) << name;
        EXPECT_EQ(result.code.substr(error.start, error.end - error.start), "main") << name;
    }
}

// 他の出力先（検査を有効にしない場合）では、仮引数を持つmainをこの検査で拒否しない
TEST_F(BaremetalCodegenTest, MainWithParametersIsAcceptedForOtherTargets) {
    for (const char* name : {"start/main-params", "start/main-slice"}) {
        CheckResult result = check_case(name, false);
        EXPECT_TRUE(result.ok) << name;
        EXPECT_TRUE(result.errors.empty()) << name;
    }
}

// プログラムが_startを定義した場合はコンパイラが_startを合成しないため、仮引数を持つmainを書ける
TEST_F(BaremetalCodegenTest, ArmMainWithParametersIsAcceptedWhenStartIsDefined) {
    CheckResult result = check_case("start/user-params", true);
    EXPECT_TRUE(result.ok);
    EXPECT_TRUE(result.errors.empty());
    // _startを定義しないプログラムに検査を有効にした場合は、引数の無いmainを拒否しない
    CheckResult without_parameters = check_case("start/main", true);
    EXPECT_TRUE(without_parameters.ok);
    EXPECT_TRUE(without_parameters.errors.empty());
}

#ifndef CM_NO_CROSS_TARGETS

// ============================================================
// baremetal-arm: スタートアップコード（#802）
// ============================================================

// mainを定義したモジュールには、.dataと.bssを初期化してからmainを呼び、戻らない_startを合成する
TEST_F(BaremetalCodegenTest, ArmStartupInitializesMemoryThenCallsMain) {
    auto module = compile_ir("start/main", backend::BuildTarget::Baremetal, 0);
    ASSERT_TRUE(module);
    llvm::Function* start = module->getFunction("_start");
    ASSERT_NE(start, nullptr);
    EXPECT_FALSE(start->isDeclaration());
    EXPECT_TRUE(start->doesNotReturn());
    // 別のオブジェクトにある利用者の_startがリンク時に優先されるよう、弱いシンボルにする
    EXPECT_TRUE(start->hasWeakAnyLinkage());
    EXPECT_EQ(called_functions(*start), (std::vector<std::string>{"memcpy", "memset", "main"}));
}

// 最適化してもmainの処理が_startから実行される（mainはインライン展開されることがあるため、mainの書き込みか呼び出しで確かめる）
TEST_F(BaremetalCodegenTest, ArmStartupReachesMainAfterOptimization) {
    auto module = compile_ir("start/main", backend::BuildTarget::Baremetal, 2);
    ASSERT_TRUE(module);
    llvm::Function* start = module->getFunction("_start");
    ASSERT_NE(start, nullptr);
    EXPECT_TRUE(start->doesNotReturn());
    bool after_data_init = false;
    bool after_bss_init = false;
    bool reaches_main = false;
    for (const auto& inst : llvm::instructions(*start)) {
        if (const auto* call = llvm::dyn_cast<llvm::CallBase>(&inst)) {
            const std::string name = callee_name(*call);
            if (name == "memcpy") {
                after_data_init = true;
            } else if (name == "memset" && after_data_init) {
                after_bss_init = true;
            } else if (name == "main" && after_bss_init) {
                reaches_main = true;
            }
        } else if (const auto* store = llvm::dyn_cast<llvm::StoreInst>(&inst)) {
            // start/main.cm のmainは g_bss へ書き込む
            if (after_bss_init && store->getPointerOperand()->getName() == "g_bss") {
                reaches_main = true;
            }
        }
    }
    EXPECT_TRUE(after_bss_init);
    EXPECT_TRUE(reaches_main);
}

// 利用者が定義した_startはそのまま使い、合成した初期化を前に足さない（利用者の本体が到達できないブロックにならない）
TEST_F(BaremetalCodegenTest, ArmUserDefinedStartIsKeptAsIs) {
    auto module = compile_ir("start/user", backend::BuildTarget::Baremetal, 0);
    ASSERT_TRUE(module);
    llvm::Function* start = module->getFunction("_start");
    ASSERT_NE(start, nullptr);
    EXPECT_EQ(called_functions(*start), (std::vector<std::string>{"main"}));
    for (const auto& block : *start) {
        if (&block == &start->getEntryBlock()) {
            continue;
        }
        EXPECT_FALSE(llvm::pred_empty(&block)) << block.getName().str();
    }
    EXPECT_EQ(module->getFunction("memcpy"), nullptr);
    EXPECT_EQ(module->getFunction("memset"), nullptr);
}

// 利用者の_startが仮引数を持つmainへ引数を渡すプログラムは、そのまま正しいIRになる（合成した_startの引数なしの呼び出しを作らない）
TEST_F(BaremetalCodegenTest, ArmUserDefinedStartPassesArgumentsToMain) {
    for (int level : {0, 2}) {
        auto module = compile_ir("start/user-params", backend::BuildTarget::Baremetal, level);
        ASSERT_TRUE(module) << "-O" << level;
        llvm::Function* start = module->getFunction("_start");
        ASSERT_NE(start, nullptr) << "-O" << level;
        EXPECT_FALSE(start->isDeclaration()) << "-O" << level;
        EXPECT_FALSE(start->hasWeakAnyLinkage()) << "-O" << level;
        EXPECT_EQ(module->getFunction("memcpy"), nullptr) << "-O" << level;
        EXPECT_EQ(module->getFunction("memset"), nullptr) << "-O" << level;
    }
    auto module = compile_ir("start/user-params", backend::BuildTarget::Baremetal, 0);
    ASSERT_TRUE(module);
    size_t calls_to_main = 0;
    for (const auto& inst : llvm::instructions(*module->getFunction("_start"))) {
        const auto* call = llvm::dyn_cast<llvm::CallBase>(&inst);
        if (call && callee_name(*call) == "main") {
            ++calls_to_main;
            EXPECT_EQ(call->arg_size(), 2u);
        }
    }
    EXPECT_EQ(calls_to_main, 1u);
}

// 型検査を通さずにコード生成を呼んでも、仮引数を持つmainへ引数なしの呼び出しを作らずに止める（LLVMの検証エラーにしない）
TEST_F(BaremetalCodegenTest, ArmStartupRefusesMainWithParameters) {
    const std::string expected = i18n::msg(i18n::MsgId::TypeMainCannotTakeParametersOnBaremetalArm);
    for (const char* name : {"start/main-params", "start/main-slice"}) {
        for (int level : {0, 2}) {
            EXPECT_EQ(arm_codegen_error(name, level), expected) << name << " -O" << level;
        }
    }
}

// mainを定義しないモジュール（他のオブジェクトとリンクする部品）には_startを合成しない
TEST_F(BaremetalCodegenTest, ArmModuleWithoutMainHasNoStart) {
    for (int level : {0, 2}) {
        auto module = compile_ir("start/library", backend::BuildTarget::Baremetal, level);
        ASSERT_TRUE(module);
        EXPECT_EQ(module->getNamedValue("_start"), nullptr) << "-O" << level;
        EXPECT_NE(module->getFunction("helper"), nullptr) << "-O" << level;
    }
}

// 宣言だけの_startは合成した定義に置き換え、宣言への参照は定義を指す
TEST_F(BaremetalCodegenTest, ArmDeclaredStartIsReplacedByDefinition) {
    auto module = compile_ir("start/declared", backend::BuildTarget::Baremetal, 0);
    ASSERT_TRUE(module);
    llvm::Function* start = module->getFunction("_start");
    ASSERT_NE(start, nullptr);
    EXPECT_FALSE(start->isDeclaration());
    EXPECT_FALSE(start->use_empty());
    for (const auto& func : *module) {
        // 名前が衝突して別名（_start.1 など）の関数ができていない
        EXPECT_TRUE(func.getName() == "_start" || !func.getName().starts_with("_start"))
            << func.getName().str();
    }
}

// 利用者がmemcpy・memsetを定義した場合は、その引数の型（長さがulong）に合わせて呼ぶ
TEST_F(BaremetalCodegenTest, ArmStartupAdaptsToUserDefinedMemoryFunctions) {
    auto module = compile_ir("start/user-memcpy", backend::BuildTarget::Baremetal, 0);
    ASSERT_TRUE(module);
    llvm::Function* start = module->getFunction("_start");
    ASSERT_NE(start, nullptr);
    size_t checked = 0;
    for (const auto& inst : llvm::instructions(*start)) {
        const auto* call = llvm::dyn_cast<llvm::CallBase>(&inst);
        const llvm::Function* callee = call ? call->getCalledFunction() : nullptr;
        if (!callee || (callee->getName() != "memcpy" && callee->getName() != "memset")) {
            continue;
        }
        ++checked;
        EXPECT_FALSE(callee->isDeclaration()) << callee->getName().str();
        EXPECT_EQ(call->getFunctionType(), callee->getFunctionType()) << callee->getName().str();
        EXPECT_TRUE(call->getArgOperand(2)->getType()->isIntegerTy(64)) << callee->getName().str();
    }
    EXPECT_EQ(checked, 2u);
}

// memsetの埋める値（定数の0）は、狭い整数型（utiny）で受ける定義にもそのまま渡す（値が変わらないため）
TEST_F(BaremetalCodegenTest, ArmStartupPassesFillValueToNarrowParameter) {
    auto module = compile_ir("start/memset-byte-value", backend::BuildTarget::Baremetal, 0);
    ASSERT_TRUE(module);
    llvm::Function* start = module->getFunction("_start");
    ASSERT_NE(start, nullptr);
    const llvm::CallBase* memset_call = nullptr;
    for (const auto& inst : llvm::instructions(*start)) {
        const auto* call = llvm::dyn_cast<llvm::CallBase>(&inst);
        if (call && call->getCalledFunction() && call->getCalledFunction()->getName() == "memset") {
            memset_call = call;
        }
    }
    ASSERT_NE(memset_call, nullptr);
    EXPECT_FALSE(memset_call->getCalledFunction()->isDeclaration());
    const auto* fill = llvm::dyn_cast<llvm::ConstantInt>(memset_call->getArgOperand(1));
    ASSERT_NE(fill, nullptr);
    EXPECT_TRUE(fill->getType()->isIntegerTy(8));
    EXPECT_TRUE(fill->isZero());
    // 長さは32bitのまま渡す
    EXPECT_TRUE(memset_call->getArgOperand(2)->getType()->isIntegerTy(32));
}

// 呼べない形で定義したmemcpy・memsetは、期待する形を示すエラーにする（最適化レベルによらない）
// - 仮引数の数が違う定義と、ポインタの位置に整数を受ける定義
// - 長さを32bitより狭い整数型で受ける定義（切り詰めて渡すと、.dataの写しや.bssのゼロ埋めが途中で黙って終わる）
TEST_F(BaremetalCodegenTest, ArmStartupReportsUnusableMemoryFunctions) {
    const std::string memcpy_error =
        i18n::msgf(i18n::MsgId::CodegenStartupRuntimeFunctionMismatch, "memcpy",
                   "void* memcpy(void* dst, void* src, uint n)");
    const std::string memset_error = i18n::msgf(i18n::MsgId::CodegenStartupRuntimeFunctionMismatch,
                                                "memset", "void* memset(void* dst, int c, uint n)");
    for (int level : {0, 3}) {
        EXPECT_EQ(arm_codegen_error("start/memset-arity", level), memset_error) << "-O" << level;
        EXPECT_EQ(arm_codegen_error("start/memcpy-pointer", level), memcpy_error) << "-O" << level;
        EXPECT_EQ(arm_codegen_error("start/memcpy-narrow-length", level), memcpy_error)
            << "-O" << level;
        EXPECT_EQ(arm_codegen_error("start/memset-narrow-length", level), memset_error)
            << "-O" << level;
    }
}

// ============================================================
// baremetal-arm: リンカスクリプトの雛形（#800）
// ============================================================

// 既定ではリンカスクリプトを書き出さない（カレントディレクトリの link.ld を含め、出力ファイル以外を作らない）
TEST_F(BaremetalCodegenTest, ArmObjectOutputWritesNoLinkerScriptByDefault) {
    write_file(work_dir_ / "link.ld", kUserLinkerScript);
    ScopedCurrentPath cwd(work_dir_);
    auto result = compile_arm_object("start/main", work_dir_ / "app.o", "");
    EXPECT_EQ(result, backend::LinkerScriptResult::NotRequested);
    EXPECT_EQ(read_file(work_dir_ / "link.ld"), kUserLinkerScript);
    EXPECT_EQ(list_directory(work_dir_), (std::set<std::string>{"app.o", "link.ld"}));
}

// 書き出し先を指定すると、合成した_startが参照するシンボルを全て定義した雛形を新しいファイルとして書き出す
TEST_F(BaremetalCodegenTest, ArmLinkerScriptTemplateIsWrittenWhenRequested) {
    const fs::path script_path = work_dir_ / "app.ld";
    auto result = compile_arm_object("start/main", work_dir_ / "app.o", script_path.string());
    EXPECT_EQ(result, backend::LinkerScriptResult::Written);
    std::string script = read_file(script_path);
    EXPECT_NE(script.find("ENTRY(_start)"), std::string::npos);
    for (const char* symbol : {"_estack", "_sdata", "_edata", "_sidata", "_sbss", "_ebss"}) {
        EXPECT_NE(script.find(std::string(symbol) + " ="), std::string::npos) << symbol;
    }
    // 位置独立コードがシンボルのアドレスを読む表をフラッシュへ置く
    EXPECT_NE(script.find("*(.got)"), std::string::npos);
}

// 既にあるファイルは上書きしない
TEST_F(BaremetalCodegenTest, ArmLinkerScriptTemplateKeepsExistingFile) {
    const fs::path script_path = work_dir_ / "app.ld";
    write_file(script_path, kUserLinkerScript);
    auto result = compile_arm_object("start/main", work_dir_ / "app.o", script_path.string());
    EXPECT_EQ(result, backend::LinkerScriptResult::AlreadyExists);
    EXPECT_EQ(read_file(script_path), kUserLinkerScript);
}

// シンボリックリンクは、リンク先があってもなくても、たどって書き込まない
TEST_F(BaremetalCodegenTest, ArmLinkerScriptTemplateDoesNotFollowSymlinks) {
    write_file(work_dir_ / "board.ld", kUserLinkerScript);
    std::error_code ec;
    fs::create_symlink("board.ld", work_dir_ / "app.ld", ec);
    if (ec) {
        GTEST_SKIP() << "シンボリックリンクを作れない環境: " << ec.message();
    }
    auto result =
        compile_arm_object("start/main", work_dir_ / "app.o", (work_dir_ / "app.ld").string());
    EXPECT_EQ(result, backend::LinkerScriptResult::AlreadyExists);
    EXPECT_TRUE(fs::is_symlink(work_dir_ / "app.ld"));
    EXPECT_EQ(read_file(work_dir_ / "board.ld"), kUserLinkerScript);

    // リンク先が無いシンボリックリンク
    fs::create_symlink("missing.ld", work_dir_ / "dangling.ld", ec);
    ASSERT_FALSE(ec) << ec.message();
    result = compile_arm_object("start/main", work_dir_ / "app2.o",
                                (work_dir_ / "dangling.ld").string());
    EXPECT_EQ(result, backend::LinkerScriptResult::AlreadyExists);
    EXPECT_FALSE(fs::exists(work_dir_ / "missing.ld"));
}

// 書き出し先のディレクトリに書き込めない場合は、例外にせずWriteFailedと理由を返し、雛形のファイルを作らない
// オブジェクトファイルは書き出し済みで、失敗の表示とオブジェクトファイルの後始末は呼び出し元（CLI）が行う
TEST_F(BaremetalCodegenTest, ArmLinkerScriptTemplateReportsWriteFailure) {
    const fs::path read_only = work_dir_ / "read-only";
    fs::create_directories(read_only);
    ScopedPermissions permissions(read_only, fs::perms::owner_read | fs::perms::owner_exec);
    // 権限を無視できる実行環境（rootなど）では、書き込めないディレクトリを作れない
    if (std::ofstream(read_only / "probe").is_open()) {
        GTEST_SKIP() << "書き込めないディレクトリを作れない環境";
    }
    const fs::path script_path = read_only / "app.ld";
    std::string error;
    auto result =
        compile_arm_object("start/main", work_dir_ / "app.o", script_path.string(), &error);
    EXPECT_EQ(result, backend::LinkerScriptResult::WriteFailed);
    EXPECT_FALSE(error.empty());
    EXPECT_FALSE(fs::exists(script_path));
    EXPECT_TRUE(fs::exists(work_dir_ / "app.o"));
}

#endif  // CM_NO_CROSS_TARGETS
