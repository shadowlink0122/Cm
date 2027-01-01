// ヒープの無い出力先での、インターフェース値のペイロードの寿命検査の回帰テスト。
// Cmソース（tests/regression/cases/iface/）を型検査・HIR・MIRへ変換し、次を確かめる
// - 変換箇所ごとの複製先の寿命を超える使い方（return・グローバル変数やポインタの先への格納・ループで前の周回の値を保持したままの変換）が、元の文の位置を指すエラーになること
// - 引数の値を格納する関数は、呼び出し元で実引数の由来と格納先によって判定されること（インターフェースを通して呼ばれうる関数はその関数の中で拒否する）
// - 寿命の中での使い方（ローカル・引数・呼び出し元のローカルへの格納・グローバル変数の初期化子・周回の中だけの使用・見つけた周回で抜けるループ）はエラーにならないこと
// - グローバル変数とstatic変数の初期化子の中の変換だけが静的領域への複製（iface_static）になること
#include "../../../src/internal/mir/passes/validation/iface/lifetime.hpp"

#include "../../../src/internal/base/i18n.hpp"
#include "../../../src/internal/hir/lowering/lowering.hpp"
#include "../../../src/internal/mir/lowering/lowering.hpp"
#include "../../../src/internal/syntax/lexer/lexer.hpp"
#include "../../../src/internal/syntax/parser/parser.hpp"
#include "../../../src/internal/types/checking/checker.hpp"

#include <fstream>
#include <gtest/gtest.h>
#include <memory>
#include <sstream>
#include <string>
#include <vector>

using namespace cm;

namespace {

constexpr const char* kTarget = "baremetal-x86";
constexpr const char* kMarker = "// <- 検出位置";

class IfaceLifetimeTest : public ::testing::Test {
   protected:
    void SetUp() override { i18n::set_language(i18n::Lang::En); }

    void load(const std::string& name) {
        std::string path = std::string(CM_IFACE_CASE_DIR) + "/" + name + ".cm";
        std::ifstream ifs(path);
        ASSERT_TRUE(ifs.is_open()) << "ケースファイルを読み込めません: " << path;
        std::stringstream ss;
        ss << ifs.rdbuf();
        code_ = ss.str();

        Lexer lex(code_);
        std::vector<Token> tokens = lex.tokenize();
        Parser parser(tokens);
        ast_ = std::make_unique<ast::Program>(parser.parse());

        TypeChecker checker;
        ASSERT_TRUE(checker.check(*ast_)) << name;

        hir::HirLowering hir_lowering;
        hir_ = std::make_unique<hir::HirProgram>(hir_lowering.lower(*ast_));
        mir::MirLowering mir_lowering;
        mir_ = std::make_unique<mir::MirProgram>(mir_lowering.lower(*hir_));
        ASSERT_FALSE(mir_lowering.has_diagnostic_errors()) << name;

        diagnostics_ = mir::opt::check_iface_payload_lifetime(*mir_, kTarget);
    }

    // バイト位置の行番号（1始まり）
    int line_of(uint32_t offset) const {
        int line = 1;
        for (uint32_t i = 0; i < offset && i < code_.size(); ++i) {
            if (code_[i] == '\n') {
                ++line;
            }
        }
        return line;
    }

    // 印（検出位置のコメント）を付けた行の番号
    int marked_line() const {
        const auto pos = code_.find(kMarker);
        EXPECT_NE(pos, std::string::npos) << "ケースに検出位置の印がありません";
        return pos == std::string::npos ? 0 : line_of(static_cast<uint32_t>(pos));
    }

    std::vector<const Diagnostic*> errors() const {
        std::vector<const Diagnostic*> out;
        for (const auto& d : diagnostics_) {
            if (d.severity == Severity::Error) {
                out.push_back(&d);
            }
        }
        return out;
    }

    std::string dump() const {
        std::string out;
        for (const auto& d : diagnostics_) {
            out += "[" + std::to_string(line_of(d.span.start)) + "] " + d.message + "\n";
        }
        return out;
    }

    // エラーがちょうど1件で、本文が一致し、印を付けた行を指すことを確かめる
    void expect_single_error(const std::string& message) {
        auto errs = errors();
        ASSERT_EQ(errs.size(), 1u) << dump();
        EXPECT_EQ(errs[0]->message, message);
        EXPECT_FALSE(errs[0]->span.is_empty()) << "エラーが位置を持たない";
        EXPECT_EQ(line_of(errs[0]->span.start), marked_line()) << dump();
    }

    // 本文が一致する注記が、指定した文字列を含む行を指すことを確かめる
    void expect_note(const std::string& message, const std::string& line_text) {
        const auto pos = code_.find(line_text);
        ASSERT_NE(pos, std::string::npos) << "ケースに行がありません: " << line_text;
        const int expected_line = line_of(static_cast<uint32_t>(pos));
        bool found = false;
        for (const auto& d : diagnostics_) {
            found |= d.severity == Severity::Note && d.message == message &&
                     line_of(d.span.start) == expected_line;
        }
        EXPECT_TRUE(found) << "注記が見つかりません（" << expected_line << "行）: " << message
                           << "\n"
                           << dump();
    }

    // 関数の中のインターフェースへの値の変換（Cast）を集める
    static std::vector<std::pair<const mir::MirStatement*, const mir::MirRvalue::CastData*>>
    value_upcasts(const mir::MirFunction& fn) {
        std::vector<std::pair<const mir::MirStatement*, const mir::MirRvalue::CastData*>> out;
        for (const auto& block : fn.basic_blocks) {
            if (!block) {
                continue;
            }
            for (const auto& stmt : block->statements) {
                if (!stmt || stmt->kind != mir::MirStatement::Assign) {
                    continue;
                }
                const auto& assign = std::get<mir::MirStatement::AssignData>(stmt->data);
                if (!assign.rvalue || assign.rvalue->kind != mir::MirRvalue::Cast) {
                    continue;
                }
                const auto& cast = std::get<mir::MirRvalue::CastData>(assign.rvalue->data);
                if (!cast.iface_concrete.empty() && !cast.iface_from_pointer && cast.iface_boxed) {
                    out.emplace_back(stmt.get(), &cast);
                }
            }
        }
        return out;
    }

    const mir::MirFunction* function(const std::string& name) const {
        for (const auto& fn : mir_->functions) {
            if (fn && fn->name == name) {
                return fn.get();
            }
        }
        return nullptr;
    }

    std::string code_;
    std::unique_ptr<ast::Program> ast_;
    std::unique_ptr<hir::HirProgram> hir_;
    std::unique_ptr<mir::MirProgram> mir_;
    std::vector<Diagnostic> diagnostics_;
};

// ============================================================
// return
// ============================================================

TEST_F(IfaceLifetimeTest, ReturningConvertedValueIsRejected) {
    load("return/value");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadReturn, kTarget));
}

TEST_F(IfaceLifetimeTest, ReturningStructHoldingConvertedValueIsRejected) {
    load("return/aggregate");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadReturn, kTarget));
}

// 引数をそのまま返す関数を通しても、呼び出し元で変換した値が戻り値に含まれることを追跡する
TEST_F(IfaceLifetimeTest, ReturningConvertedValueThroughCallIsRejected) {
    load("return/call");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadReturn, kTarget));
}

// 列挙型のペイロード・ジェネリックな列挙型・共用体に入った値も、インターフェース値を含む値として扱う
TEST_F(IfaceLifetimeTest, ReturningEnumHoldingConvertedValueIsRejected) {
    load("return/enum");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadReturn, kTarget));
}

TEST_F(IfaceLifetimeTest, ReturningGenericEnumHoldingConvertedValueIsRejected) {
    load("return/generic");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadReturn, kTarget));
}

TEST_F(IfaceLifetimeTest, ReturningUnionHoldingConvertedValueIsRejected) {
    load("return/union");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadReturn, kTarget));
}

// ============================================================
// グローバル変数・ポインタの先への格納
// ============================================================

TEST_F(IfaceLifetimeTest, StoringConvertedValueIntoGlobalIsRejected) {
    load("store/global");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadGlobal, kTarget, "g_sh"));
}

TEST_F(IfaceLifetimeTest, StoringThroughParameterPointerIsRejected) {
    load("store/deref");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadDeref, kTarget));
}

TEST_F(IfaceLifetimeTest, StoringEnumHoldingConvertedValueIntoGlobalIsRejected) {
    load("store/enum");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadGlobal, kTarget, "g_slot"));
}

// グローバル変数から読んだポインタの指す先は関数の外のメモリ（インターフェース値を含む構造体のポインタのフィールドも）
TEST_F(IfaceLifetimeTest, StoringThroughPointerFieldOfGlobalIsRejected) {
    load("store/linked");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadDeref, kTarget));
}

TEST_F(IfaceLifetimeTest, StoringThroughPointerCopiedFromGlobalIsRejected) {
    load("store/alias");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadDeref, kTarget));
}

// ポインタへの添字は指す先の要素への参照外し（引数のポインタ・グローバル変数のアドレス）
TEST_F(IfaceLifetimeTest, StoringThroughIndexedParameterPointerIsRejected) {
    load("store/index");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadDeref, kTarget));
}

TEST_F(IfaceLifetimeTest, StoringThroughIndexedPointerToGlobalIsRejected) {
    load("store/element");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadDeref, kTarget));
}

// 呼び出す関数が関数の外のポインタを呼び出し元のメモリへ書き込むことを、関数の要約で追跡する
TEST_F(IfaceLifetimeTest, StoringThroughPointerWrittenByCalleeIsRejected) {
    load("store/getter");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadDeref, kTarget));
}

// 引数のポインタを返す関数の戻り値の先は実引数の指す先として扱い、ローカルに格納されたグローバル変数のポインタを返す場合だけエラーにする
TEST_F(IfaceLifetimeTest, StoringThroughReturnedPointerFollowsArgument) {
    load("store/returned");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadDeref, kTarget));
}

// アドレスを関数の外へ置いたローカルが変換した値を持つ間に、関数の外の値を関数の外へ写す関数を呼ぶ
TEST_F(IfaceLifetimeTest, CallingFunctionCopyingOutsideValueWhileLocalIsExposedIsRejected) {
    load("store/escape");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadEscape, kTarget, "local"));
    expect_note(i18n::msg(i18n::MsgId::MirIfacePayloadCallStore), "g_sh = p->sh;");
}

// ローカルのアドレスを関数の外へ置くのが呼び出す関数の中でも（整数・ポインタのどちらとして置いても）、関数の要約で追跡する
TEST_F(IfaceLifetimeTest,
       CallingFunctionCopyingOutsideValueAfterCalleeExposesLocalAsIntegerIsRejected) {
    load("store/expose");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadEscape, kTarget, "local"));
}

TEST_F(IfaceLifetimeTest,
       CallingFunctionCopyingOutsideValueAfterCalleeExposesLocalAsPointerIsRejected) {
    load("store/handoff");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadEscape, kTarget, "local"));
    expect_note(i18n::msg(i18n::MsgId::MirIfacePayloadCallStore), "g_sh = g_bp->sh;");
}

// 関数の中のstatic変数への格納は、グローバル変数と同じく拒否し、メッセージではstatic変数と呼ぶ
TEST_F(IfaceLifetimeTest, StoringConvertedValueIntoFunctionStaticIsRejected) {
    load("store/static-var");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadStaticVar, kTarget, "s_keep"));
}

// 関数の外のインターフェース値を引数の指す先へ写す関数に、関数の外を指すポインタを渡す呼び出しは、関数の外へ写す関数の呼び出しと同じく拒否する
TEST_F(IfaceLifetimeTest, CallingFunctionCopyingOutsideValueIntoGlobalArgumentIsRejected) {
    load("store/copy-param");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadEscape, kTarget, "local"));
    expect_note(i18n::msg(i18n::MsgId::MirIfacePayloadCallStore), "dst->sh = p->sh;");
}

// 中継する関数（グローバル変数のアドレスで写す関数を呼ぶ関数）の呼び出しも、要約で追跡して拒否する
TEST_F(IfaceLifetimeTest, CallingRelayOfOutsideCopyIntoGlobalIsRejected) {
    load("store/copy-relay");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadEscape, kTarget, "local"));
    expect_note(i18n::msg(i18n::MsgId::MirIfacePayloadCallStore), "copy_to(&g_box);");
}

// グローバル変数から読んだポインタを渡す呼び出し（構造体ごと写す関数）も拒否する
TEST_F(IfaceLifetimeTest, CallingOutsideCopyThroughGlobalPointerIsRejected) {
    load("store/copy-global-pointer");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadEscape, kTarget, "local"));
    expect_note(i18n::msg(i18n::MsgId::MirIfacePayloadCallStore), "*dst = *p;");
}

// グローバル変数を受け手にして、関数の外の値をselfへ写すメソッドを呼ぶ呼び出しも拒否する
TEST_F(IfaceLifetimeTest, CallingMethodCopyingOutsideValueIntoGlobalReceiverIsRejected) {
    load("store/copy-method");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadEscape, kTarget, "local"));
    expect_note(i18n::msg(i18n::MsgId::MirIfacePayloadCallStore), "self.sh = p->sh;");
}

// 関数の外のインターフェース値をローカルの指す先へ写す呼び出しは、関数の外へ持ち出さないのでエラーにしない
TEST_F(IfaceLifetimeTest, CallingOutsideCopyIntoLocalIsAccepted) {
    load("store/copy-local");
    EXPECT_TRUE(diagnostics_.empty()) << dump();
}

// 引数をグローバル変数へ格納する関数は、呼び出し元で実引数の由来を判定する（関数の中で変換した値を渡す呼び出しがエラーになる）
TEST_F(IfaceLifetimeTest, PassingConvertedValueToFunctionStoringIntoGlobalIsRejected) {
    load("store/param");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadCall, kTarget));
    expect_note(i18n::msg(i18n::MsgId::MirIfacePayloadCallStore), "g_sh = x;");
}

// selfのフィールドへの格納は、別のメソッドを通しても、呼び出し元でselfの指す先（ここではグローバル変数）と合わせて判定する
TEST_F(IfaceLifetimeTest, PassingConvertedValueToSetterOfGlobalObjectIsRejected) {
    load("store/method");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadCall, kTarget));
    expect_note(i18n::msg(i18n::MsgId::MirIfacePayloadCallStore), "self.set_dev(d);");
}

// selfの指す先そのものへの格納と、selfのポインタのフィールドの指す先への格納を区別し、後者は呼び出し元でフィールドの指す先と合わせて判定する
TEST_F(IfaceLifetimeTest, PassingConvertedValueToMethodStoringThroughFieldPointerIsRejected) {
    load("store/deep");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadCall, kTarget));
    expect_note(i18n::msg(i18n::MsgId::MirIfacePayloadCallStore), "self.target->sh = v;");
}

// 整数からポインタへの変換は関数の外のメモリを指すポインタとして扱い、固定アドレスのメモリへの格納を取りこぼさない
TEST_F(IfaceLifetimeTest, StoringThroughPointerMadeFromIntegerIsRejected) {
    load("store/address");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadDeref, kTarget));
}

// インターフェースを通して呼ばれうる関数は呼び出し元を列挙できないため、引数の格納をその関数の中で拒否する
TEST_F(IfaceLifetimeTest, StoringParameterInInterfaceMethodIsRejected) {
    load("store/interface");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadDeref, kTarget));
    expect_note(i18n::msg(i18n::MsgId::MirIfacePayloadIndirect), "self.inner = s;");
}

// exportした関数も、プログラムの中の呼び出しは呼び出し元で実引数ごとに判定する
TEST_F(IfaceLifetimeTest, ExportedFunctionStoringIntoCallerLocalIsAccepted) {
    load("export/local");
    EXPECT_TRUE(diagnostics_.empty()) << dump();
}

TEST_F(IfaceLifetimeTest, PassingConvertedValueToExportedFunctionStoringIntoGlobalIsRejected) {
    load("export/global");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadCall, kTarget));
    expect_note(i18n::msg(i18n::MsgId::MirIfacePayloadCallStore), "k->dev = d;");
}

// ============================================================
// ループの中の変換
// ============================================================

TEST_F(IfaceLifetimeTest, LoopConversionWhilePreviousValueIsHeldIsRejected) {
    load("loop/holder");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadLoop, kTarget, "Shape"));
    bool names_holder = false;
    for (const auto& d : diagnostics_) {
        names_holder |= d.severity == Severity::Note &&
                        d.message == i18n::msgf(i18n::MsgId::MirIfacePayloadLoopHolder, "prev");
    }
    EXPECT_TRUE(names_holder) << dump();
}

TEST_F(IfaceLifetimeTest, LoopConversionStoredIntoArrayElementIsRejected) {
    load("loop/array");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadLoop, kTarget, "Shape"));
}

// ローカル配列を指すポインタの添字を通した格納も、配列の要素が前の周回の値を持つものとして追跡する
TEST_F(IfaceLifetimeTest, LoopConversionStoredThroughIndexedLocalPointerIsRejected) {
    load("loop/pointer");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadLoop, kTarget, "Shape"));
}

// 見つけた周回で外側の変数へ入れてbreak・returnで抜けるループは、前の周回の値を持ったまま次の周回へ進まない
TEST_F(IfaceLifetimeTest, LoopExitedByBreakAfterKeepingValueIsAccepted) {
    load("loop/break");
    EXPECT_TRUE(diagnostics_.empty()) << dump();
}

TEST_F(IfaceLifetimeTest, LoopExitedByReturnAfterKeepingValueIsAccepted) {
    load("loop/exit");
    EXPECT_TRUE(diagnostics_.empty()) << dump();
}

// ============================================================
// 寿命の中での使い方
// ============================================================

TEST_F(IfaceLifetimeTest, UsesWithinLifetimeAreAccepted) {
    load("allowed");
    EXPECT_TRUE(diagnostics_.empty()) << dump();
}

// グローバル変数の初期化子の中の変換だけが静的領域への複製になり、関数の中の変換はスタックフレームへの複製のまま
TEST_F(IfaceLifetimeTest, GlobalInitializerConversionsUseStaticStorage) {
    load("static/global");
    EXPECT_TRUE(diagnostics_.empty()) << dump();

    size_t static_count = 0;
    for (const auto& fn : mir_->functions) {
        if (!fn) {
            continue;
        }
        for (const auto& [stmt, cast] : value_upcasts(*fn)) {
            (void)stmt;
            if (cast->iface_static) {
                ++static_count;
            }
        }
    }
    // g_a・g_hのフィールド・g_arrの2要素
    EXPECT_EQ(static_count, 4u);

    const auto* local = function("local_area");
    ASSERT_NE(local, nullptr);
    auto casts = value_upcasts(*local);
    ASSERT_EQ(casts.size(), 1u);
    EXPECT_FALSE(casts[0].second->iface_static);
    // MIRの文は元の文の位置を持つ（MIR段階の診断の位置になる）
    EXPECT_FALSE(casts[0].first->span.is_empty());
    EXPECT_EQ(line_of(casts[0].first->span.start), marked_line());
}

// 関数の中のstatic変数の初期化子は1度だけ評価されるため、中の変換は静的領域への複製になる
TEST_F(IfaceLifetimeTest, StaticLocalInitializerConversionUsesStaticStorage) {
    load("static/local");
    EXPECT_TRUE(diagnostics_.empty()) << dump();

    const auto* get = function("get");
    ASSERT_NE(get, nullptr);
    auto casts = value_upcasts(*get);
    ASSERT_EQ(casts.size(), 1u);
    EXPECT_TRUE(casts[0].second->iface_static);
    EXPECT_EQ(line_of(casts[0].first->span.start), marked_line());
}

// 静的領域へ複製する値が、関数の中で変換したインターフェース値を中に持つ
TEST_F(IfaceLifetimeTest, StaticInitializerHoldingConvertedValueIsRejected) {
    load("static/inner");
    expect_single_error(i18n::msgf(i18n::MsgId::MirIfacePayloadStatic, kTarget));
}

}  // namespace
