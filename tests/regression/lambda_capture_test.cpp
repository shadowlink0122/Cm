#include "../../src/internal/syntax/ast/decl.hpp"
#include "../../src/internal/syntax/lexer/lexer.hpp"
#include "../../src/internal/syntax/parser/parser.hpp"
#include "../../src/internal/types/checking/checker.hpp"

#include <algorithm>
#include <fstream>
#include <gtest/gtest.h>
#include <sstream>
#include <string>
#include <vector>

using namespace cm;

// ============================================================
// ラムダのキャプチャ解析回帰テスト
// ============================================================
// 文字列補間・match・メソッド実引数・スライス境界の走査と、宣言位置を考慮したシャドーイングの回帰。
// Cmソースは tests/regression/cases/lambda_capture/ の .cm ファイルに分割
class LambdaCaptureTest : public ::testing::Test {
   protected:
    std::string load_case(const std::string& name) {
        std::string path = std::string(CM_LAMBDA_CAPTURE_CASE_DIR) + "/" + name + ".cm";
        std::ifstream ifs(path);
        EXPECT_TRUE(ifs.is_open()) << "ケースファイルを読み込めません: " << path;
        std::stringstream ss;
        ss << ifs.rdbuf();
        return ss.str();
    }

    // 型検査を実行し、main内で最初にラムダを初期化式に持つlet宣言のキャプチャ名（ソート済み）を返す
    std::vector<std::string> capture_names(const std::string& code) {
        Lexer lex(code);
        std::vector<Token> tokens = lex.tokenize();
        Parser p(tokens);
        auto program = p.parse();

        TypeChecker checker;
        checker.check(program);
        error_messages_.clear();
        for (const auto& d : checker.diagnostics()) {
            if (d.severity == Severity::Error) {
                error_messages_.push_back(d.message);
            }
        }

        std::vector<std::string> names;
        for (auto& decl : program.declarations) {
            auto* func = decl->as<ast::FunctionDecl>();
            if (!func || func->name != "main") {
                continue;
            }
            for (auto& stmt : func->body) {
                auto* let = stmt->as<ast::LetStmt>();
                if (!let || !let->init) {
                    continue;
                }
                if (auto* lam = let->init->as<ast::LambdaExpr>()) {
                    for (const auto& cap : lam->captures) {
                        names.push_back(cap.name);
                    }
                    std::sort(names.begin(), names.end());
                    return names;
                }
            }
        }
        return names;
    }

    // 直近のcapture_names実行で出たエラーに指定文字列を含むものがあるか
    bool has_error_containing(const std::string& needle) const {
        for (const auto& msg : error_messages_) {
            if (msg.find(needle) != std::string::npos) {
                return true;
            }
        }
        return false;
    }

    std::vector<std::string> error_messages_;
};

// 補間プレースホルダ内でだけ参照される外側変数はキャプチャされる
TEST_F(LambdaCaptureTest, InterpolationOnlyReferenceIsCaptured) {
    EXPECT_EQ(capture_names(load_case("interp")), (std::vector<std::string>{"x"}));
    EXPECT_TRUE(error_messages_.empty());
}

// hoistプリパスが走らない位置（三項演算子の分岐）の補間も走査時に脱糖されキャプチャされる
TEST_F(LambdaCaptureTest, TernaryBranchInterpolationIsCaptured) {
    EXPECT_EQ(capture_names(load_case("interp_ternary")), (std::vector<std::string>{"b", "x"}));
    EXPECT_TRUE(error_messages_.empty());
}

// matchのscrutinee・アーム本体内でだけ参照される外側変数はキャプチャされる
TEST_F(LambdaCaptureTest, MatchScrutineeAndArmReferencesAreCaptured) {
    EXPECT_EQ(capture_names(load_case("match_arm")), (std::vector<std::string>{"k", "op"}));
    EXPECT_TRUE(error_messages_.empty());
}

// matchアーム内でのキャプチャ変数への代入は診断で拒否される
TEST_F(LambdaCaptureTest, MutationInMatchArmIsRejected) {
    capture_names(load_case("match_mutate"));
    EXPECT_TRUE(has_error_containing("Cannot assign to captured variable 'x'"));
}

// matchパターンの束縛名はアーム内に閉じ、同名の外側変数をキャプチャしない
// 外側の変数と同名の束縛そのものは再宣言として拒否される
TEST_F(LambdaCaptureTest, PatternBindingDoesNotLeakCapture) {
    EXPECT_EQ(capture_names(load_case("pattern_binding")), (std::vector<std::string>{"n"}));
    EXPECT_TRUE(has_error_containing("Variable 'm' is already declared in an enclosing scope"));
}

// ネストブロックの後置シャドーイングは先行する外側変数使用のキャプチャを落とさない
// 外側の変数と同名の宣言そのものは再宣言として拒否される
TEST_F(LambdaCaptureTest, LateShadowKeepsEarlierCapture) {
    EXPECT_EQ(capture_names(load_case("shadow_late")), (std::vector<std::string>{"x"}));
    EXPECT_TRUE(has_error_containing("Variable 'x' is already declared in an enclosing scope"));
}

// 先行ブロック内のシャドーイングはブロック外の自由使用のキャプチャに影響しない
// 外側の変数と同名の宣言そのものは再宣言として拒否される
TEST_F(LambdaCaptureTest, SiblingBlockShadowDoesNotHideLaterUse) {
    EXPECT_EQ(capture_names(load_case("shadow_sibling")), (std::vector<std::string>{"y"}));
    EXPECT_TRUE(has_error_containing("Variable 'y' is already declared in an enclosing scope"));
}

// メソッド呼び出しの実引数・スライス境界内でだけ参照される外側変数はキャプチャされる
TEST_F(LambdaCaptureTest, MethodArgsAndSliceBoundsAreCaptured) {
    EXPECT_EQ(capture_names(load_case("method_slice")),
              (std::vector<std::string>{"hi", "k", "lo"}));
    EXPECT_TRUE(error_messages_.empty());
}

// ネストしたラムダだけが参照する外側関数の変数は外側ラムダもキャプチャする
TEST_F(LambdaCaptureTest, NestedLambdaFreeVarPropagatesToOuter) {
    EXPECT_EQ(capture_names(load_case("nested_free")), (std::vector<std::string>{"a"}));
}

// 最内のラムダだけが使うキャプチャ付きクロージャ変数の拒否は、推移的にキャプチャする外側ラムダで重ねて報告しない
TEST_F(LambdaCaptureTest, NestedOnlyClosureVarCaptureIsReportedOnce) {
    capture_names(load_case("nested_closure_var"));
    const auto reported =
        std::count_if(error_messages_.begin(), error_messages_.end(), [](const std::string& msg) {
            return msg.find("Cannot capture the capturing closure 'g'") != std::string::npos;
        });
    EXPECT_EQ(reported, 1);
}

// 外側ラムダ自身も直接使う場合は、外側と内側のそれぞれで拒否を報告する
TEST_F(LambdaCaptureTest, DirectClosureVarCaptureIsReportedPerLambda) {
    capture_names(load_case("nested_closure_var_direct"));
    const auto reported =
        std::count_if(error_messages_.begin(), error_messages_.end(), [](const std::string& msg) {
            return msg.find("Cannot capture the capturing closure 'g'") != std::string::npos;
        });
    EXPECT_EQ(reported, 2);
}

// ラムダ内ローカルだけを使う場合はキャプチャされない（許可側回帰）
TEST_F(LambdaCaptureTest, LocalOnlyLambdaHasNoCaptures) {
    EXPECT_EQ(capture_names(load_case("local_only")), (std::vector<std::string>{}));
    EXPECT_TRUE(error_messages_.empty());
}

// 登録済みのdeferが参照するキャプチャのクロージャ内moveは、キャプチャのmove禁止だけを報告し、defer参照のmove診断を重ねない
TEST_F(LambdaCaptureTest, CapturedMoveUsedByDeferIsReportedOnce) {
    capture_names(load_case("defer/captured-move"));
    const auto count = [&](const std::string& needle) {
        return std::count_if(
            error_messages_.begin(), error_messages_.end(),
            [&](const std::string& msg) { return msg.find(needle) != std::string::npos; });
    };
    // 外側のdeferが参照するaと、クロージャ本体のdeferが参照するcのmoveをそれぞれ1件ずつ報告する
    EXPECT_EQ(count("Cannot move captured variable 'a'"), 1);
    EXPECT_EQ(count("Cannot move captured variable 'c'"), 1);
    EXPECT_EQ(count("while a registered defer uses it"), 0);
    EXPECT_EQ(error_messages_.size(), 2u);
}

// クロージャ本体で宣言した変数は本体のdeferと照合し、本体のdefer登録後のmoveをdefer参照のmove診断で拒否する
TEST_F(LambdaCaptureTest, LocalMoveUsedByLambdaDeferIsRejected) {
    capture_names(load_case("defer/local-move"));
    EXPECT_EQ(error_messages_.size(), 1u);
    EXPECT_TRUE(has_error_containing("Cannot move variable 'b' while a registered defer uses it"));
}
