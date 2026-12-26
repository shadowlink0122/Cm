#include "../../src/internal/syntax/lexer/lexer.hpp"
#include "../../src/internal/syntax/parser/parser.hpp"
#include "../../src/internal/types/checking/checker.hpp"

#include <fstream>
#include <gtest/gtest.h>
#include <sstream>
#include <string>

using namespace cm;

// ============================================================
// dtor持ち構造体の暗黙コピー診断のテスト（二重解放ハザードの言語側対策）
// ============================================================
// moveなしの場所式コピーがlet初期化・代入・return・構造体リテラルフィールドで警告され、
// move使用・一時値・dtor無し構造体では警告されないことの回帰。
// クロージャの値キャプチャも同じ暗黙コピーとして警告され、ポインタ・selfのキャプチャは警告されないことの回帰。
// Cmソースは tests/regression/cases/dtor_copy_diag/ の .cm ファイルに分割
class DtorCopyDiagTest : public ::testing::Test {
   protected:
    std::string load_case(const std::string& name) {
        std::string path = std::string(CM_DTOR_COPY_DIAG_CASE_DIR) + "/" + name + ".cm";
        std::ifstream ifs(path);
        EXPECT_TRUE(ifs.is_open()) << "ケースファイルを読み込めません: " << path;
        std::stringstream ss;
        ss << ifs.rdbuf();
        return ss.str();
    }

    // 型検査を実行し、dtor持ち構造体の暗黙コピー警告の件数を返す
    int dtor_copy_warning_count(const std::string& code) {
        return dtor_copy_diag_count(code, false, Severity::Warning);
    }

    // --strict（check/lint --strict）相当で型検査を実行し、dtor持ち構造体の暗黙コピーエラーの件数を返す
    int dtor_copy_strict_error_count(const std::string& code) {
        return dtor_copy_diag_count(code, true, Severity::Error);
    }

   private:
    int dtor_copy_diag_count(const std::string& code, bool strict, Severity severity) {
        Lexer lex(code);
        std::vector<Token> tokens = lex.tokenize();
        Parser p(tokens);
        auto ast = p.parse();

        TypeChecker checker;
        checker.set_enable_naming_check(strict);
        checker.check(ast);
        int count = 0;
        for (const auto& d : checker.diagnostics()) {
            if (d.severity == severity && d.message.find("destructor") != std::string::npos) {
                ++count;
            }
        }
        return count;
    }
};

// let初期化のコピー（moveなし）は警告される
TEST_F(DtorCopyDiagTest, LetInitCopyWarns) {
    EXPECT_EQ(dtor_copy_warning_count(load_case("let_copy")), 1);
}

// フィールドへの代入コピー（moveなし）は警告される（HashSet二重解放と同型のパターン）
TEST_F(DtorCopyDiagTest, FieldAssignCopyWarns) {
    EXPECT_EQ(dtor_copy_warning_count(load_case("assign_copy")), 1);
}

// ローカルの値返し（moveなし）は警告される（return moveを促す）
TEST_F(DtorCopyDiagTest, ReturnCopyWarns) {
    EXPECT_EQ(dtor_copy_warning_count(load_case("return_copy")), 1);
}

// 構造体リテラルのフィールド初期化コピーは警告される
TEST_F(DtorCopyDiagTest, StructLiteralFieldCopyWarns) {
    EXPECT_EQ(dtor_copy_warning_count(load_case("field_init_copy")), 1);
}

// move付きの所有権移動（let初期化・代入・return move）は警告されない
TEST_F(DtorCopyDiagTest, MoveDoesNotWarn) {
    EXPECT_EQ(dtor_copy_warning_count(load_case("move_ok")), 0);
}

// dtorを持たない構造体のコピーは警告されない
TEST_F(DtorCopyDiagTest, NoDtorStructDoesNotWarn) {
    EXPECT_EQ(dtor_copy_warning_count(load_case("no_dtor_ok")), 0);
}

// クロージャによる値キャプチャは暗黙コピーとして警告され、--strictではエラーへ昇格する
TEST_F(DtorCopyDiagTest, ClosureCaptureCopyWarns) {
    EXPECT_EQ(dtor_copy_warning_count(load_case("capture_copy")), 1);
    EXPECT_EQ(dtor_copy_strict_error_count(load_case("capture_copy")), 1);
}

// ポインタのキャプチャとselfのキャプチャはコピーではないため--strictでも診断されない
TEST_F(DtorCopyDiagTest, ClosureCaptureBorrowDoesNotWarn) {
    EXPECT_EQ(dtor_copy_warning_count(load_case("capture_borrow_ok")), 0);
    EXPECT_EQ(dtor_copy_strict_error_count(load_case("capture_borrow_ok")), 0);
}

// dtor持ち値を内包する集約（構造体フィールド・enumペイロード・固定長配列）のコピーは警告される
TEST_F(DtorCopyDiagTest, AggregateWithDtorMemberCopyWarns) {
    EXPECT_EQ(dtor_copy_warning_count(load_case("aggregate_copy")), 3);
}

// dtor持ち値を内包しない集約・総称構造体のコピーは警告されない
TEST_F(DtorCopyDiagTest, AggregateWithoutDtorMemberDoesNotWarn) {
    EXPECT_EQ(dtor_copy_warning_count(load_case("aggregate_no_dtor_ok")), 0);
}

// dtor持ち値をペイロードに持つenumのユニットバリアントでの初期化・代入・引数渡し・returnは、値を新しく作る式であってコピーではないため警告されず、--strictでもエラーにならない
// ユニットバリアントの識別子はenum型の値として型付けされるため、変数のコピーと取り違えると誤って警告される
TEST_F(DtorCopyDiagTest, UnitVariantIsNotCopy) {
    EXPECT_EQ(dtor_copy_warning_count(load_case("unit_variant_ok")), 0);
    EXPECT_EQ(dtor_copy_strict_error_count(load_case("unit_variant_ok")), 0);
}

// dtor持ち値を内包する集約（構造体フィールド・enumペイロード・固定長配列）の値キャプチャも暗黙コピーとして警告され、--strictではエラーへ昇格する
TEST_F(DtorCopyDiagTest, ClosureCaptureAggregateCopyWarns) {
    EXPECT_EQ(dtor_copy_warning_count(load_case("capture_aggregate_copy")), 3);
    EXPECT_EQ(dtor_copy_strict_error_count(load_case("capture_aggregate_copy")), 3);
}
