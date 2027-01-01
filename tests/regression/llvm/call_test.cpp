// ============================================================
// LLVMコード生成の関数呼び出しの回帰テスト
// Cmソース（tests/regression/cases/llvm/）を型検査・HIR・MIRを経てLLVM IRまで変換し、次の点を検査する
// - 直接呼び出しとvtableの呼び出し先が、名前の前方一致で選んだ別の関数ではなく、名前が一致する関数になること（#785）
// - 同じ名前で仮引数か戻り値の型が異なる関数（#422のコンストラクタの多重定義）を、後の関数を読み飛ばさずに関数名を示すエラーで止めること
// - extern "C"の境界でint未満の整数を受け渡すときに、渡す側の引数と戻り値へsignext/zeroextが付くこと（#805）
// ============================================================

#include "internal/codegen/llvm/core/context.hpp"
#include "internal/codegen/llvm/core/mir_to_llvm.hpp"
#include "internal/codegen/llvm/monitoring/compilation_guard.hpp"
#include "internal/hir/lowering/lowering.hpp"
#include "internal/mir/lowering/lowering.hpp"
#include "internal/mir/splitter.hpp"
#include "internal/syntax/lexer/lexer.hpp"
#include "internal/syntax/parser/parser.hpp"
#include "internal/types/checking/checker.hpp"

#include <algorithm>
#include <fstream>
#include <functional>
#include <gtest/gtest.h>
#include <llvm/IR/Verifier.h>
#include <llvm/Support/raw_ostream.h>
#include <regex>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

using namespace cm;
using codegen::llvm_backend::BuildTarget;
using codegen::llvm_backend::TargetConfig;

namespace {

// OSで動くターゲット（jit・native相当）の設定を、ホストに依らない固定のトリプルで作る
TargetConfig hostedTarget(const std::string& triple) {
    TargetConfig config;
    config.target = BuildTarget::Native;
    config.triple = triple;
    config.cpu = "generic";
    return config;
}

// 拡張属性を検査するターゲット（呼び出し規約の異なる代表的なABIを並べる）
std::vector<TargetConfig> abiTargets() {
    return {
        hostedTarget("x86_64-unknown-linux-gnu"),   // x86_64 System V
        hostedTarget("arm64-apple-darwin"),         // arm64のmacOS
        hostedTarget("aarch64-unknown-linux-gnu"),  // AArch64の汎用AAPCS64
        TargetConfig::getBaremetalARM(),   // 32bitのARM（AAPCS、--target=baremetal-arm）
        TargetConfig::getBaremetalX86(),   // --target=baremetal-x86
        TargetConfig::getBaremetalUEFI(),  // Windows x64（--target=uefi）
        TargetConfig::getWasm(),           // wasm32
    };
}

class LlvmCallTest : public ::testing::Test {
   protected:
    std::string loadCase(const std::string& name) {
        std::string path = std::string(CM_LLVM_CASE_DIR) + "/" + name + ".cm";
        std::ifstream ifs(path);
        EXPECT_TRUE(ifs.is_open()) << "ケースファイルを読み込めません: " << path;
        std::stringstream ss;
        ss << ifs.rdbuf();
        return ss.str();
    }

    // Cmソース → 型検査 → HIR → MIR へ変換し、MIRを使う処理を呼ぶ
    // MIRはHIRの文や初期化式を参照するため、ASTとHIRを生かしたまま呼ぶ
    static void withMir(const std::string& code,
                        const std::function<void(mir::MirProgram&)>& useMir) {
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
        useMir(mir);
    }

    // LLVMモジュールの検証に失敗した場合はテストを失敗させる
    static void expectVerified(llvm::Module& module, const TargetConfig& target) {
        std::string verifyError;
        llvm::raw_string_ostream verifyStream(verifyError);
        EXPECT_FALSE(llvm::verifyModule(module, &verifyStream))
            << target.triple << ": LLVMモジュールの検証に失敗: " << verifyStream.str();
    }

    // Cmソース → 型検査 → HIR → MIR → LLVM IR（指定ターゲット）の文字列
    // モジュールの検証に失敗した場合はテストを失敗させる
    // editMirを渡すと、LLVM IRへ変換する前のMIRを書き換える（型検査を通ったプログラムでは作れない不整合を再現する）
    std::string compileToIr(const std::string& code, const TargetConfig& target,
                            const std::function<void(mir::MirProgram&)>& editMir = {}) {
        std::string ir;
        withMir(code, [&](mir::MirProgram& mir) {
            if (editMir) {
                editMir(mir);
            }

            // 無限ループ検出の統計はスレッド内で共有されるため、変換のたびに初期化する（同じ関数を何度も変換するとループと誤検出する）
            codegen::get_compilation_guard().reset();
            codegen::llvm_backend::LLVMContext llvmCtx("llvm_call_test", target);
            codegen::llvm_backend::MIRToLLVM converter(llvmCtx);
            converter.convert(mir);
            expectVerified(llvmCtx.getModule(), target);

            llvm::raw_string_ostream irStream(ir);
            llvmCtx.getModule().print(irStream, nullptr);
            irStream.flush();
        });
        return ir;
    }

    // CM_MODULE_CODEGEN=1 の経路と同じく、MIRをモジュールごとに分けてLLVM IRへ変換する
    // editModuleを渡すと、変換する前の各モジュールの関数の一覧を書き換える
    void compileModules(const std::string& code, const TargetConfig& target,
                        const std::function<void(mir::ModuleProgram&)>& editModule = {}) {
        withMir(code, [&](mir::MirProgram& mir) {
            auto modules = mir::MirSplitter::split_by_module(mir);
            ASSERT_FALSE(modules.empty());
            for (auto& [name, module] : modules) {
                SCOPED_TRACE(name);
                if (editModule) {
                    editModule(module);
                }
                codegen::get_compilation_guard().reset();
                codegen::llvm_backend::LLVMContext llvmCtx("llvm_call_test_" + name, target);
                codegen::llvm_backend::MIRToLLVM converter(llvmCtx);
                converter.convert(module);
                expectVerified(llvmCtx.getModule(), target);
            }
        });
    }

    // IRの中で正規表現に一致する箇所の数
    static size_t countMatches(const std::string& ir, const std::string& pattern) {
        std::regex re(pattern);
        return static_cast<size_t>(
            std::distance(std::sregex_iterator(ir.begin(), ir.end(), re), std::sregex_iterator()));
    }

    // 指定した名前の関数を定義または宣言する行（define/declare）
    static std::string signatureLine(const std::string& ir, const std::string& name) {
        std::regex re("(^|\\n)((define|declare)[^\\n]*@" + name + "\\([^\\n]*)");
        std::smatch m;
        if (std::regex_search(ir, m, re)) {
            return m[2].str();
        }
        return "";
    }
};

// ============================================================
// 呼び出し先の解決（#785）
// ============================================================

// 実引数の型が仮引数の型と違う呼び出しが、名前が「関数名_」で始まる別の関数ではなく名前の一致する関数を呼ぶ
TEST_F(LlvmCallTest, DirectCallResolvesExactNameDespiteArgumentWidth) {
    const std::string ir =
        compileToIr(loadCase("callee"), hostedTarget("x86_64-unknown-linux-gnu"));

    // item(5): intの実引数はulongの仮引数の型（i64）へ拡張して item を呼ぶ（item_arrayは明示的に呼んだ1回だけ）
    EXPECT_EQ(countMatches(ir, "call void @item\\(i64 %sext"), 1u) << ir;
    EXPECT_EQ(countMatches(ir, "call void @item_array\\("), 1u) << ir;
    // d.put(7): メソッドも同じ（put_hexは明示的に呼んだ1回だけ）
    EXPECT_EQ(countMatches(ir, "call i64 @Dev__put\\(ptr [^,]+, i64 %sext"), 1u) << ir;
    EXPECT_EQ(countMatches(ir, "call i64 @Dev__put_hex\\("), 1u) << ir;
    // pick(1, 7): ジェネリック関数の特殊化も同じ（pick_allは明示的に呼んだ1回だけ）
    EXPECT_EQ(countMatches(ir, "call i64 @pick__int\\(i32 [^,]+, i64 %sext"), 1u) << ir;
    EXPECT_EQ(countMatches(ir, "call i64 @pick_all__int\\("), 1u) << ir;
}

// インターフェースのvtableへ、実装するメソッドの関数（size）を入れる（size_allと取り違えない）
// このテストは正しい出力を確かめるだけで、取り違えの再発は検出できない
// 修正前の前方一致の探索も、ハッシュ表の順序でたまたま size を選ぶと同じ出力になる（このケースでは修正前のコードでも成功していた）
// 取り違えの再発は、修正前に必ず失敗する MissingVtableImplementationIsNotReplaced で検出する
TEST_F(LlvmCallTest, VtableEntryUsesExactImplementation) {
    const std::string ir =
        compileToIr(loadCase("callee"), hostedTarget("x86_64-unknown-linux-gnu"));

    std::smatch m;
    ASSERT_TRUE(std::regex_search(ir, m, std::regex("@Box_Sized_vtable = [^\\n]*"))) << ir;
    const std::string vtable = m.str();
    EXPECT_NE(vtable.find("ptr @Box__size,"), std::string::npos) << vtable;
    EXPECT_EQ(vtable.find("@Box__size_all"), std::string::npos) << vtable;
}

// 名前が一致する関数があるのに実引数の数が合わない呼び出しは、別の関数（item_array）を呼ばずに内部エラーで止める
// 型検査を通ったプログラムでは起きないため、MIRの item(5) の実引数を取り除いて再現する
TEST_F(LlvmCallTest, ArityMismatchStopsInsteadOfCallingAnotherFunction) {
    auto dropItemArgument = [](mir::MirProgram& program) {
        for (auto& func : program.functions) {
            if (!func || func->name != "main") {
                continue;
            }
            for (auto& block : func->basic_blocks) {
                if (!block || !block->terminator ||
                    block->terminator->kind != mir::MirTerminator::Call) {
                    continue;
                }
                auto& call = std::get<mir::MirTerminator::CallData>(block->terminator->data);
                if (call.func && call.func->kind == mir::MirOperand::FunctionRef &&
                    std::get<std::string>(call.func->data) == "item" && !call.args.empty()) {
                    call.args.clear();
                }
            }
        }
    };

    try {
        compileToIr(loadCase("callee"), hostedTarget("x86_64-unknown-linux-gnu"), dropItemArgument);
        FAIL() << "実引数の数が合わない呼び出しで変換が止まらなかった";
    } catch (const std::logic_error& e) {
        const std::string message = e.what();
        EXPECT_NE(message.find("call to 'item' passes 0 argument(s), but the function takes 1 "
                               "parameter(s); the callee cannot be determined (in function "
                               "'main')"),
                  std::string::npos)
            << message;
    }
}

// vtableの実装関数（Box__size）が無い枠は、名前が前方一致する別のメソッド（Box__size_all）で埋めずにnullにする
// （ジェネリック型の特殊化前のvtableのように、実装関数を持たないvtableは実際にある）。MIRから Box__size を取り除いて再現する
TEST_F(LlvmCallTest, MissingVtableImplementationIsNotReplaced) {
    auto removeImplementation = [](mir::MirProgram& program) {
        auto& funcs = program.functions;
        funcs.erase(std::remove_if(funcs.begin(), funcs.end(),
                                   [](const mir::MirFunctionPtr& func) {
                                       return func && func->name == "Box__size";
                                   }),
                    funcs.end());
    };
    const std::string ir = compileToIr(loadCase("callee"), hostedTarget("x86_64-unknown-linux-gnu"),
                                       removeImplementation);

    std::smatch m;
    ASSERT_TRUE(std::regex_search(ir, m, std::regex("@Box_Sized_vtable = [^\\n]*"))) << ir;
    const std::string vtable = m.str();
    // 全ての枠がnullの定数配列はzeroinitializerとして出力される（Boxはdtorを持たないため末尾の破棄スロットもnull）
    EXPECT_TRUE(std::regex_search(vtable, std::regex("zeroinitializer|\\[ptr null, ptr null\\]")))
        << vtable;
    EXPECT_EQ(vtable.find("@Box__size_all"), std::string::npos) << vtable;
}

// ============================================================
// 同じ名前で型の異なる関数（#422のコンストラクタの多重定義）
// ============================================================

// R(long) と R(string) は、MIRで2つとも R__ctor_1 になる
// 後の関数を読み飛ばすと R("x") が long 版の本体を呼び、文字列のポインタを整数として渡すため、関数名を示すエラーで止める
const char* const kDuplicateCtorMessage =
    "functions named 'R__ctor_1' have different parameter or return types: (*R, long) -> void and "
    "(*R, string) -> void; the callee cannot be determined (constructors of 'R' with the same "
    "number of parameters cannot yet be overloaded by parameter type)";

// プログラム全体を変換する経路（jit・native・wasm・baremetal・uefiの既定）
TEST_F(LlvmCallTest, DuplicateNameWithDifferentSignatureStops) {
    try {
        compileToIr(loadCase("overload"), hostedTarget("x86_64-unknown-linux-gnu"));
        FAIL() << "型の異なる同じ名前の関数で変換が止まらなかった";
    } catch (const std::logic_error& e) {
        EXPECT_NE(std::string(e.what()).find(kDuplicateCtorMessage), std::string::npos) << e.what();
    }
}

// モジュールごとに変換する経路（CM_MODULE_CODEGEN=1）
TEST_F(LlvmCallTest, ModuleDuplicateNameWithDifferentSignatureStops) {
    // 自モジュールの関数の宣言で止まる
    try {
        compileModules(loadCase("overload"), hostedTarget("x86_64-unknown-linux-gnu"));
        FAIL() << "自モジュールの関数の宣言で止まらなかった";
    } catch (const std::logic_error& e) {
        EXPECT_NE(std::string(e.what()).find(kDuplicateCtorMessage), std::string::npos) << e.what();
    }

    // コンストラクタを別のモジュールで定義した場合と同じく、他モジュールの関数の宣言（module.origin の関数）で止まる
    auto moveCtorsOut = [](mir::ModuleProgram& module) {
        auto& funcs = module.functions;
        funcs.erase(std::remove_if(funcs.begin(), funcs.end(),
                                   [](const mir::MirFunction* func) {
                                       return func && func->name == "R__ctor_1";
                                   }),
                    funcs.end());
    };
    try {
        compileModules(loadCase("overload"), hostedTarget("x86_64-unknown-linux-gnu"),
                       moveCtorsOut);
        FAIL() << "他モジュールの関数の宣言で止まらなかった";
    } catch (const std::logic_error& e) {
        EXPECT_NE(std::string(e.what()).find(kDuplicateCtorMessage), std::string::npos) << e.what();
    }
}

// 同じ外部関数を複数のモジュールが別の型で宣言した場合は止めずに、先の宣言を使う（従来どおり）
// MIRへ c_wide の2つ目のextern宣言（仮引数の型が違う）を足して再現する
TEST_F(LlvmCallTest, DuplicateExternDeclarationUsesFirst) {
    auto addExternRedeclaration = [](mir::MirProgram& program) {
        auto redecl = std::make_unique<mir::MirFunction>();
        redecl->name = "c_wide";
        redecl->is_extern = true;
        redecl->return_local = redecl->add_local("_0", hir::make_long());
        redecl->arg_locals.push_back(redecl->add_local("a", hir::make_long()));
        program.functions.push_back(std::move(redecl));
    };
    const std::string ir = compileToIr(loadCase("narrow"), hostedTarget("x86_64-unknown-linux-gnu"),
                                       addExternRedeclaration);

    EXPECT_NE(signatureLine(ir, "c_wide").find("declare i64 @c_wide(i32, i64, i64)"),
              std::string::npos)
        << ir;
}

// ============================================================
// C ABIの境界でのint未満の整数の拡張（#805）
// ============================================================

// extern宣言の仮引数: 呼び出す側のCmが拡張する（tiny・shortはsignext、utiny・ushort・char・boolはzeroext）
TEST_F(LlvmCallTest, ExternDeclarationParametersAreExtended) {
    for (const auto& target : abiTargets()) {
        SCOPED_TRACE(target.triple);
        const std::string ir = compileToIr(loadCase("narrow"), target);

        EXPECT_NE(signatureLine(ir, "c_tiny").find("(i8 signext)"), std::string::npos) << ir;
        EXPECT_NE(signatureLine(ir, "c_short").find("(i16 signext)"), std::string::npos) << ir;
        EXPECT_NE(
            signatureLine(ir, "c_sum").find("(i8 signext, i16 signext, i8 zeroext, i16 zeroext)"),
            std::string::npos)
            << ir;
        EXPECT_NE(signatureLine(ir, "c_flag").find("(i8 zeroext, i8 zeroext)"), std::string::npos)
            << ir;
        // int以上の整数には付けない
        EXPECT_NE(signatureLine(ir, "c_wide").find("(i32, i64, i64)"), std::string::npos) << ir;
        // Cの関数の戻り値は拡張済みとみなさない（属性を付けずに呼び出し側で拡張し直す）
        const std::string retTiny = signatureLine(ir, "c_ret_tiny");
        EXPECT_NE(retTiny.find("declare i8 @c_ret_tiny"), std::string::npos) << retTiny;
    }
}

// extern宣言の呼び出し: 呼び出し命令の実引数にも同じ拡張属性が付く
TEST_F(LlvmCallTest, ExternCallArgumentsAreExtended) {
    for (const auto& target : abiTargets()) {
        SCOPED_TRACE(target.triple);
        const std::string ir = compileToIr(loadCase("narrow"), target);

        EXPECT_GE(countMatches(ir, "call [^\\n]*i32 @c_tiny\\(i8 signext "), 1u) << ir;
        EXPECT_GE(countMatches(ir, "call [^\\n]*i32 @c_short\\(i16 signext "), 1u) << ir;
        EXPECT_GE(countMatches(ir,
                               "call [^\\n]*i32 @c_sum\\(i8 signext [^,]+, i16 signext [^,]+, "
                               "i8 zeroext [^,]+, i16 zeroext "),
                  1u)
            << ir;
    }
}

// Cmの関数の定義: 戻り値は返す側のCmが拡張する（Cから呼ばれる場合のため）。仮引数には付けない
TEST_F(LlvmCallTest, CmFunctionReturnValuesAreExtended) {
    for (const auto& target : abiTargets()) {
        SCOPED_TRACE(target.triple);
        const std::string ir = compileToIr(loadCase("narrow"), target);

        EXPECT_NE(signatureLine(ir, "ret_tiny").find("signext i8 @ret_tiny(i32 "),
                  std::string::npos)
            << ir;
        EXPECT_NE(signatureLine(ir, "ret_short").find("signext i16 @ret_short(i32 "),
                  std::string::npos)
            << ir;
        EXPECT_NE(signatureLine(ir, "ret_utiny").find("zeroext i8 @ret_utiny(i32 "),
                  std::string::npos)
            << ir;
        EXPECT_NE(signatureLine(ir, "ret_ushort").find("zeroext i16 @ret_ushort(i32 "),
                  std::string::npos)
            << ir;
        EXPECT_NE(signatureLine(ir, "ret_bool").find("zeroext i8 @ret_bool(i32 "),
                  std::string::npos)
            << ir;
        EXPECT_NE(signatureLine(ir, "ret_char").find("zeroext i8 @ret_char(i32 "),
                  std::string::npos)
            << ir;
        // 受け取る側は拡張済みを仮定しない（仮引数へ属性を付けない）
        const std::string take = signatureLine(ir, "take_narrow");
        EXPECT_NE(take.find("(i8 %arg0, i8 %arg1)"), std::string::npos) << take;
        // Cmの関数の呼び出しには呼び出し先と同じ戻り値の属性が付く
        EXPECT_GE(countMatches(ir, "call [^\\n]*signext i8 @ret_tiny\\("), 1u) << ir;
    }
}

// 関数ポインタ経由の呼び出し: 実引数は呼び出す側で拡張し、戻り値は拡張済みとみなさない
TEST_F(LlvmCallTest, IndirectCallArgumentsAreExtended) {
    for (const auto& target : abiTargets()) {
        SCOPED_TRACE(target.triple);
        const std::string ir = compileToIr(loadCase("narrow"), target);

        EXPECT_GE(countMatches(ir, "call i8 %[^\\n(]*\\(i16 signext "), 1u) << ir;
        EXPECT_EQ(countMatches(ir, "call (signext|zeroext) i8 %"), 0u) << ir;
    }
}

// アセンブリのret命令で直接戻る関数の戻り値には付けない（拡張を保証できないため）
TEST_F(LlvmCallTest, AsmReturnIsNotExtended) {
    const std::string ir = compileToIr(loadCase("asmret"), TargetConfig::getBaremetalX86());

    const std::string asmTiny = signatureLine(ir, "asm_tiny");
    EXPECT_NE(asmTiny.find("define i8 @asm_tiny("), std::string::npos) << asmTiny;
    const std::string plainTiny = signatureLine(ir, "plain_tiny");
    EXPECT_NE(plainTiny.find("define signext i8 @plain_tiny("), std::string::npos) << plainTiny;
}

}  // namespace
