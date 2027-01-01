#include "../../src/internal/hir/lowering/lowering.hpp"
#include "../../src/internal/mir/lowering/lowering.hpp"
#include "../../src/internal/syntax/lexer/lexer.hpp"
#include "../../src/internal/syntax/parser/parser.hpp"
#include "../../src/internal/types/checking/checker.hpp"

#include <fstream>
#include <gtest/gtest.h>
#include <map>
#include <memory>
#include <sstream>
#include <string>
#include <utility>
#include <vector>

using namespace cm;

// ============================================================
// MIR lowering 統合テスト
// ============================================================
// Cmソースは tests/regression/cases/mir_lowering/ の .cm ファイルに分割
class MirLoweringTest : public ::testing::Test {
   protected:
    std::string load_case(const std::string& name) {
        std::string path = std::string(CM_MIR_LOWERING_CASE_DIR) + "/" + name + ".cm";
        std::ifstream ifs(path);
        EXPECT_TRUE(ifs.is_open()) << "ケースファイルを読み込めません: " << path;
        std::stringstream ss;
        ss << ifs.rdbuf();
        return ss.str();
    }

    std::unique_ptr<mir::MirProgram> parse_and_lower(const std::string& code) {
        // レクサー → パーサー → HIR → MIR
        Lexer lex(code);
        std::vector<Token> tokens = lex.tokenize();
        Parser p(tokens);
        auto ast = p.parse();

        hir::HirLowering hir_lowering;
        auto hir = hir_lowering.lower(ast);

        mir::MirLowering mir_lowering;
        auto mir = mir_lowering.lower(hir);

        return std::make_unique<mir::MirProgram>(std::move(mir));
    }

    // 型検査を通してからloweringする（式の型情報に依存するケース用。実コンパイルと同じ順序）
    std::unique_ptr<mir::MirProgram> check_and_lower(const std::string& code) {
        Lexer lex(code);
        std::vector<Token> tokens = lex.tokenize();
        Parser p(tokens);
        auto ast = p.parse();

        TypeChecker checker;
        EXPECT_TRUE(checker.check(ast));

        hir::HirLowering hir_lowering;
        auto hir = hir_lowering.lower(ast);

        mir::MirLowering mir_lowering;
        auto mir = mir_lowering.lower(hir);

        return std::make_unique<mir::MirProgram>(std::move(mir));
    }

    std::unique_ptr<mir::MirProgram> lower_case(const std::string& name) {
        return parse_and_lower(load_case(name));
    }

    std::unique_ptr<mir::MirProgram> check_and_lower_case(const std::string& name) {
        return check_and_lower(load_case(name));
    }

    // 基本ブロックの数をカウント
    size_t count_blocks(const mir::MirFunction& func) { return func.basic_blocks.size(); }

    // 特定のブロックの文の数をカウント
    size_t count_statements(const mir::MirFunction& func, mir::BlockId block_id) {
        if (auto* block = func.basic_blocks[block_id].get()) {
            return block->statements.size();
        }
        return 0;
    }
};

// ============================================================
// 基本的な関数のテスト
// ============================================================
TEST_F(MirLoweringTest, SimpleFunctionWithReturn) {
    auto mir = lower_case("simple_function_with_return");
    ASSERT_EQ(mir->functions.size(), 1u);

    const auto& func = *mir->functions[0];
    EXPECT_EQ(func.name, "main");

    // エントリーブロック (bb0) が存在
    EXPECT_GE(func.basic_blocks.size(), 1u);

    // return文があるはず
    auto* entry_block = func.basic_blocks[0].get();
    ASSERT_NE(entry_block, nullptr);
    ASSERT_NE(entry_block->terminator, nullptr);
    EXPECT_EQ(entry_block->terminator->kind, mir::MirTerminator::Return);
}

// ============================================================
// 変数宣言のテスト
// ============================================================
TEST_F(MirLoweringTest, VariableDeclaration) {
    auto mir = lower_case("variable_declaration");
    const auto& func = *mir->functions[0];

    // ローカル変数が作成されているか
    EXPECT_GE(func.locals.size(), 3u);  // _0(戻り値), x, y + 一時変数

    // 代入文があるはず（変数への初期化）
    auto* entry_block = func.basic_blocks[0].get();
    bool has_assign = false;
    for (const auto& stmt : entry_block->statements) {
        if (stmt->kind == mir::MirStatement::Assign) {
            has_assign = true;
            break;
        }
    }
    EXPECT_TRUE(has_assign);
}

// ============================================================
// if文のテスト（CFG構築）
// ============================================================
TEST_F(MirLoweringTest, IfStatementCFG) {
    auto mir = lower_case("if_statement_cfg");
    const auto& func = *mir->functions[0];

    // if文により複数のブロックが生成される
    // bb0: entry, bb1: then, bb2: else, bb3: merge
    EXPECT_GE(func.basic_blocks.size(), 4u);

    // エントリーブロックはSwitchInt終端を持つはず
    auto* entry_block = func.basic_blocks[0].get();
    if (entry_block->terminator) {
        EXPECT_EQ(entry_block->terminator->kind, mir::MirTerminator::SwitchInt);
    }
}

// ============================================================
// 二項演算の分解テスト
// ============================================================
TEST_F(MirLoweringTest, ComplexExpressionDecomposition) {
    auto mir = lower_case("complex_expression_decomposition");
    const auto& func = *mir->functions[0];

    // 複雑な式は一時変数を使って分解される
    auto* entry_block = func.basic_blocks[0].get();

    // 複数の代入文があるはず（2*3の結果、1+の結果）
    int assign_count = 0;
    for (const auto& stmt : entry_block->statements) {
        if (stmt->kind == mir::MirStatement::Assign) {
            assign_count++;
        }
    }
    EXPECT_GE(assign_count, 2);  // 少なくとも2つの計算
}

// ============================================================
// ループのテスト
// ============================================================
TEST_F(MirLoweringTest, LoopStructure) {
    auto mir = lower_case("loop_structure");
    const auto& func = *mir->functions[0];

    // ループは複数のブロックを生成
    // bb0: entry, bb1: loop_header, bb2: loop_exit
    EXPECT_GE(func.basic_blocks.size(), 3u);

    // ループヘッダはgotoで自己参照するはず
    bool has_back_edge = false;
    for (const auto& block : func.basic_blocks) {
        if (block->terminator && block->terminator->kind == mir::MirTerminator::Goto) {
            auto& goto_data = std::get<mir::MirTerminator::GotoData>(block->terminator->data);
            if (goto_data.target <= block->id) {  // 後方へのジャンプ
                has_back_edge = true;
                break;
            }
        }
    }
    EXPECT_TRUE(has_back_edge);
}

// ============================================================
// 三項演算子のテスト
// ============================================================
TEST_F(MirLoweringTest, TernaryOperator) {
    auto mir = lower_case("ternary_operator");
    const auto& func = *mir->functions[0];

    // 三項演算子は分岐構造を生成
    EXPECT_GE(func.basic_blocks.size(), 4u);  // entry, then, else, merge
}

// ============================================================
// CFGの接続テスト
// ============================================================
TEST_F(MirLoweringTest, CFGConnectivity) {
    auto mir = lower_case("cfg_connectivity");
    auto& func = *mir->functions[0];

    // CFGを構築
    func.build_cfg();

    // 各ブロックのsuccessor/predecessorが正しく設定されているか
    for (const auto& block : func.basic_blocks) {
        // successorがある場合、そのブロックのpredecessorに自分が含まれているはず
        for (mir::BlockId succ_id : block->successors) {
            if (succ_id < func.basic_blocks.size()) {
                const auto& succ_block = func.basic_blocks[succ_id];
                auto it = std::find(succ_block->predecessors.begin(),
                                    succ_block->predecessors.end(), block->id);
                EXPECT_NE(it, succ_block->predecessors.end());
            }
        }
    }
}

// ============================================================
// 空の関数のテスト
// ============================================================
TEST_F(MirLoweringTest, EmptyFunction) {
    auto mir = lower_case("empty_function");
    const auto& func = *mir->functions[0];

    // 少なくとも1つのブロック（エントリー）
    EXPECT_GE(func.basic_blocks.size(), 1u);

    // Return終端を持つ
    auto* entry = func.basic_blocks[0].get();
    ASSERT_NE(entry->terminator, nullptr);
    EXPECT_EQ(entry->terminator->kind, mir::MirTerminator::Return);
}

// ============================================================
// ローカル変数のスコープテスト
// ============================================================
TEST_F(MirLoweringTest, LocalVariableScope) {
    auto mir = lower_case("local_variable_scope");
    const auto& func = *mir->functions[0];

    // ブロックスコープ内の変数も正しく処理される
    EXPECT_GE(func.locals.size(), 3u);  // _0, x, y
}

// ============================================================
// 文単位一時文字列のdropパス（C12）
// ============================================================
namespace {
// 関数のMIR全体から指定関数の呼び出し回数を数える
int count_calls(const mir::MirFunction& func, const std::string& callee) {
    int count = 0;
    for (const auto& block : func.basic_blocks) {
        if (!block->terminator || block->terminator->kind != mir::MirTerminator::Call) {
            continue;
        }
        const auto& call = std::get<mir::MirTerminator::CallData>(block->terminator->data);
        if (call.func && call.func->kind == mir::MirOperand::FunctionRef &&
            std::get<std::string>(call.func->data) == callee) {
            count++;
        }
    }
    return count;
}
}  // namespace

TEST_F(MirLoweringTest, TempStringDropExprStmt) {
    // println(a + " " + b) の式文: 連結チェーンはcm_string_concat3へ平坦化され（H9第5段）、
    // 単一の結果一時がprintln後に解放される
    auto mir = check_and_lower_case("temp_string_drop_expr_stmt");
    const auto& func = *mir->functions[0];
    EXPECT_EQ(count_calls(func, "cm_string_concat"), 0);
    EXPECT_EQ(count_calls(func, "cm_string_concat3"), 1);
    EXPECT_EQ(count_calls(func, "cm_string_free"), 1);
}

TEST_F(MirLoweringTest, TempStringDropLetEscape) {
    // let束縛へエスケープした一時は解放されない（println(s)のsは名前付き変数）
    auto mir = check_and_lower_case("temp_string_drop_let_escape");
    const auto& func = *mir->functions[0];
    EXPECT_EQ(count_calls(func, "cm_string_concat"), 1);
    EXPECT_EQ(count_calls(func, "cm_string_free"), 0);
}

TEST_F(MirLoweringTest, TempSliceDropExprStmt) {
    // map結果の無名スライスは読み出し後に解放され、let束縛へエスケープしたものは解放されない
    auto mir = check_and_lower_case("temp_slice_drop_expr_stmt");
    const auto& func = *mir->functions[1];  // [0]=add1, [1]=main
    EXPECT_EQ(func.name, "main");
    // 式文のmap結果1個だけが解放される（let束縛のkeptは解放されない）
    EXPECT_EQ(count_calls(func, "cm_slice_free"), 1);
}

TEST_F(MirLoweringTest, TempStringDropTernaryArm) {
    // 三項演算子の腕で確保された一時は条件付き実行のため解放対象にしない
    // （文末で未初期化ポインタをfreeする危険を避ける）
    auto mir = check_and_lower_case("temp_string_drop_ternary_arm");
    const auto& func = *mir->functions[0];
    EXPECT_EQ(count_calls(func, "cm_string_concat"), 2);
    EXPECT_EQ(count_calls(func, "cm_string_free"), 0);
}

// ============================================================
// 複数の関数のテスト
// ============================================================
TEST_F(MirLoweringTest, MultipleFunctions) {
    auto mir = lower_case("multiple_functions");
    EXPECT_EQ(mir->functions.size(), 2u);

    // 各関数が正しく変換されているか
    for (const auto& func : mir->functions) {
        EXPECT_FALSE(func->name.empty());
        EXPECT_GE(func->basic_blocks.size(), 1u);
    }
}

// ============================================================
// エラー型成果物の不在検査（diagnostics-engine-unification 第3段）
// ============================================================

namespace {

// MIR全体から__error__プレフィックスのシンボル（関数名・呼び出し先）を収集する
std::vector<std::string> collect_error_symbols(const mir::MirProgram& program) {
    std::vector<std::string> found;
    for (const auto& func : program.functions) {
        if (!func) {
            continue;
        }
        if (func->name.rfind("__error__", 0) == 0) {
            found.push_back(func->name);
        }
        for (const auto& block : func->basic_blocks) {
            if (!block || !block->terminator ||
                block->terminator->kind != mir::MirTerminator::Call) {
                continue;
            }
            const auto& call = std::get<mir::MirTerminator::CallData>(block->terminator->data);
            if (!call.func || call.func->kind != mir::MirOperand::FunctionRef) {
                continue;
            }
            if (const auto* name = std::get_if<std::string>(&call.func->data)) {
                if (name->rfind("__error__", 0) == 0) {
                    found.push_back(*name);
                }
            }
        }
    }
    return found;
}

}  // namespace

TEST_F(MirLoweringTest, NoErrorArtifactSymbolsInRepresentativeProgram) {
    // ジェネリックメソッドチェーン・補間内呼び出し・スライス組み込みを含む代表プログラムで、
    // 未解決型のマングリング成果物（__error__*）がMIRに存在しないこと、MIR診断が空であることを固定する
    auto code = load_case("error_artifact_free");
    Lexer lex(code);
    std::vector<Token> tokens = lex.tokenize();
    Parser p(tokens);
    auto ast = p.parse();
    ASSERT_FALSE(p.has_errors());

    TypeChecker checker;
    ASSERT_TRUE(checker.check(ast));

    hir::HirLowering hir_lowering;
    auto hir = hir_lowering.lower(ast);

    mir::MirLowering mir_lowering;
    auto mir = mir_lowering.lower(hir);

    const auto errors = collect_error_symbols(mir);
    EXPECT_TRUE(errors.empty()) << "__error__シンボルがMIRに残っています: " << errors.front();
    EXPECT_TRUE(mir_lowering.mir_diagnostics().empty())
        << "MIR診断が発生: " << mir_lowering.mir_diagnostics().front().message;
}

// ============================================================
// for-in脱糖のテスト（iterable式の単回評価）
// ============================================================
// for-inのiterable式（関数呼び出し）はループ外の一時変数へ1回だけ評価して束縛される。
// 従来はループ条件とループ本体の双方へ埋め込まれ、MIR上に静的2箇所・実行時2n+1回の呼び出しが生成されていた
TEST_F(MirLoweringTest, ForInIterableEvaluatedOnce) {
    auto mir = check_and_lower_case("forin_iterable_once");

    const mir::MirFunction* main_func = nullptr;
    for (const auto& f : mir->functions) {
        if (f->name == "main") {
            main_func = f.get();
        }
    }
    ASSERT_NE(main_func, nullptr);

    // make()へのCall終端がmain内に静的に1箇所だけ存在すること
    int make_call_count = 0;
    for (const auto& block : main_func->basic_blocks) {
        if (!block->terminator || block->terminator->kind != mir::MirTerminator::Call) {
            continue;
        }
        const auto& call = std::get<mir::MirTerminator::CallData>(block->terminator->data);
        if (call.func && call.func->kind == mir::MirOperand::FunctionRef &&
            std::get<std::string>(call.func->data) == "make") {
            make_call_count++;
        }
    }
    EXPECT_EQ(make_call_count, 1);
}

// ============================================================
// スライスfirst/lastのloweringテスト（ポインタ・文字列要素）
// ============================================================
TEST_F(MirLoweringTest, SliceStringFirstLastCallsPtrvalRuntime) {
    // string要素スライスのfirst()/last()は値返却のcm_slice_*_ptrval変種を呼ぶ
    // （アドレス返却のcm_slice_first_ptr/cm_slice_last_ptrに割り当てると要素スロットの番地が文字列ハンドルに化ける）
    auto mir = check_and_lower_case("slice_str_first_last");
    const auto& func = *mir->functions[0];
    EXPECT_EQ(func.name, "main");
    EXPECT_EQ(count_calls(func, "cm_slice_first_ptrval"), 1);
    EXPECT_EQ(count_calls(func, "cm_slice_last_ptrval"), 1);
    EXPECT_EQ(count_calls(func, "cm_slice_first_ptr"), 0);
    EXPECT_EQ(count_calls(func, "cm_slice_last_ptr"), 0);
}

// ============================================================
// 総称構造体dtor特殊化の要素dtorループ挿入ゲート
// ============================================================
namespace {
// 名前が一致するMIR関数を検索する
const mir::MirFunction* find_function(const mir::MirProgram& program, const std::string& name) {
    for (const auto& func : program.functions) {
        if (func && func->name == name) {
            return func.get();
        }
    }
    return nullptr;
}
}  // namespace

TEST_F(MirLoweringTest, GenericDtorNoVectorLoopForNonVectorLayout) {
    // Vectorレイアウトを持たない総称構造体のdtor特殊化には要素dtorループを挿入しない
    // （挿入すると1フィールド構造体は存在しないフィールドへの不正GEP、
    //   2フィールド構造体はフィールド値をサイズ/データポインタと誤読してSIGSEGVになる）
    auto mir = check_and_lower_case("generic_dtor_no_vector_loop");
    const auto* box_dtor = find_function(*mir, "GBox__Tracer__dtor");
    ASSERT_NE(box_dtor, nullptr);
    EXPECT_EQ(count_calls(*box_dtor, "Tracer__dtor"), 0);
    const auto* pair_dtor = find_function(*mir, "GPair__Tracer__dtor");
    ASSERT_NE(pair_dtor, nullptr);
    EXPECT_EQ(count_calls(*pair_dtor, "Tracer__dtor"), 0);
}

TEST_F(MirLoweringTest, GenericDtorVectorLayoutKeepsElementLoop) {
    // data(T*)/size(int)のVector実レイアウトを持つ総称構造体のdtor特殊化には
    // 要素dtorループが挿入され、要素型のdtorが呼ばれる
    auto mir = check_and_lower_case("generic_dtor_vector_layout_loop");
    const auto* vec_dtor = find_function(*mir, "MyVec__Tracer__dtor");
    ASSERT_NE(vec_dtor, nullptr);
    EXPECT_EQ(count_calls(*vec_dtor, "Tracer__dtor"), 1);
}

// ============================================================
// 派生型（ポインタ・スライス・固定長配列）を型引数にしたジェネリック構造体の特殊化
// ============================================================
TEST_F(MirLoweringTest, DerivedTypeArgsKeepStructureInSpecialization) {
    // 特殊化の型引数に名前のみの型（ptr_int・$A$int・$A2$string）が残ると、codegenがフォールバック形状の名前付き型を当てて実体とサイズが食い違う
    auto mir = check_and_lower_case("derived_type_args");

    // ジェネリック関数の本体のMBox<T*>から生成した構造体のフィールドはポインタ型になる
    const mir::MirStruct* ptr_box = nullptr;
    for (const auto& st : mir->structs) {
        if (st && st->name == "MBox$1$7$ptr_int") {
            ptr_box = st.get();
        }
    }
    ASSERT_NE(ptr_box, nullptr) << "MBox<int*>の特殊化構造体が見つかりません";
    ASSERT_EQ(ptr_box->fields.size(), 1u);
    ASSERT_NE(ptr_box->fields[0].type, nullptr);
    EXPECT_EQ(ptr_box->fields[0].type->kind, hir::TypeKind::Pointer);

    // 特殊化したメソッドの戻り値の型（戻り値ローカルの型）を引く
    auto return_type_of = [&](const std::string& name) -> hir::TypePtr {
        const auto* fn = find_function(*mir, name);
        if (!fn || fn->return_local >= fn->locals.size()) {
            return nullptr;
        }
        return fn->locals[fn->return_local].type;
    };

    // スライスを型引数にしたメソッドの戻り値はスライス型になる
    auto slice_ret = return_type_of("MBox__$A$int__get");
    ASSERT_NE(slice_ret, nullptr) << "MBox<int[]>のgetの特殊化が見つかりません";
    EXPECT_EQ(slice_ret->kind, hir::TypeKind::Array);
    EXPECT_FALSE(slice_ret->array_size.has_value());

    // 固定長配列を型引数にしたメソッドの戻り値は要素型とサイズを持つ配列型になる
    auto array_ret = return_type_of("MBox__$A2$string__get");
    ASSERT_NE(array_ret, nullptr) << "MBox<string[2]>のgetの特殊化が見つかりません";
    EXPECT_EQ(array_ret->kind, hir::TypeKind::Array);
    ASSERT_TRUE(array_ret->array_size.has_value());
    EXPECT_EQ(*array_ret->array_size, 2u);
    ASSERT_NE(array_ret->element_type, nullptr);
    EXPECT_EQ(array_ret->element_type->kind, hir::TypeKind::String);
}

// ============================================================
// 総称enumの型パラメータ名伝搬
// ============================================================
// 総称enumの型パラメータ名がMIRのenum定義へ伝搬される（==の深い比較でのペイロード型具象化に必要）
TEST_F(MirLoweringTest, EnumGenericParamsPropagate) {
    auto mir = lower_case("enum_generic_params");
    const mir::MirEnum* target = nullptr;
    for (const auto& e : mir->enums) {
        if (e && e->name == "MyRes") {
            target = e.get();
        }
    }
    ASSERT_NE(target, nullptr);
    ASSERT_EQ(target->generic_params.size(), 2u);
    EXPECT_EQ(target->generic_params[0], "T");
    EXPECT_EQ(target->generic_params[1], "E");
}

// ============================================================
// インターフェイス値サイズ（fat pointer）のテスト
// ============================================================
namespace {

// 関数内の全Assign文からint64定数値を収集する（sizeof畳み込み値の検証用）
std::vector<int64_t> collect_assigned_int_consts(const mir::MirFunction& func) {
    std::vector<int64_t> values;
    for (const auto& block : func.basic_blocks) {
        if (!block) {
            continue;
        }
        for (const auto& stmt : block->statements) {
            if (!stmt || stmt->kind != mir::MirStatement::Assign) {
                continue;
            }
            const auto* ad = std::get_if<mir::MirStatement::AssignData>(&stmt->data);
            if (!ad || !ad->rvalue || ad->rvalue->kind != mir::MirRvalue::Use) {
                continue;
            }
            const auto& ud = std::get<mir::MirRvalue::UseData>(ad->rvalue->data);
            if (!ud.operand || ud.operand->kind != mir::MirOperand::Constant) {
                continue;
            }
            const auto* c = std::get_if<mir::MirConstant>(&ud.operand->data);
            if (c) {
                if (const auto* v = std::get_if<int64_t>(&c->value)) {
                    values.push_back(*v);
                }
            }
        }
    }
    return values;
}

bool contains_value(const std::vector<int64_t>& values, int64_t v) {
    for (int64_t x : values) {
        if (x == v) {
            return true;
        }
    }
    return false;
}

}  // namespace

TEST_F(MirLoweringTest, InterfaceSizeofIsFatPointer) {
    // インターフェイス値のsizeofがfat pointer（2×ポインタ=16）になることを、
    // HIR直接畳み込み経路（main内の__sizeof__(Shape)）と
    // モノモーフ化再計算経路（特殊化ctor内の__sizeof__(Holder<K, V>)）の両方で固定する
    auto mir = check_and_lower_case("interface_sizeof_fatptr");

    const mir::MirFunction* main_fn = nullptr;
    const mir::MirFunction* spec_ctor = nullptr;
    for (const auto& func : mir->functions) {
        if (!func) {
            continue;
        }
        if (func->name == "main") {
            main_fn = func.get();
        }
        // 特殊化されたMeterのctor（名前にMeterとShapeの両方を含む）
        if (func->name.find("Meter") != std::string::npos &&
            func->name.find("Shape") != std::string::npos) {
            spec_ctor = func.get();
        }
    }
    ASSERT_NE(main_fn, nullptr);
    ASSERT_NE(spec_ctor, nullptr) << "Meter<int, Shape>の特殊化ctorが見つかりません";

    // main: __sizeof__(Shape) = 16（従来はフォールバックの8）
    const auto main_consts = collect_assigned_int_consts(*main_fn);
    EXPECT_TRUE(contains_value(main_consts, 16)) << "__sizeof__(Shape)が16に畳まれていません";
    EXPECT_FALSE(contains_value(main_consts, 8))
        << "__sizeof__(Shape)がフォールバックの8のままです";

    // 特殊化ctor: __sizeof__(Holder<int, Shape>) = 24（Shape 16 + int 4 + bool 1 → 8整列で24。従来は16）
    const auto ctor_consts = collect_assigned_int_consts(*spec_ctor);
    EXPECT_TRUE(contains_value(ctor_consts, 24))
        << "__sizeof__(Holder<int, Shape>)が24に再計算されていません";
    EXPECT_FALSE(contains_value(ctor_consts, 16))
        << "__sizeof__(Holder<int, Shape>)がShape=8の過小レイアウト（16）のままです";
}

// ============================================================
// インラインアセンブリのオペランド
// ============================================================
namespace {

// 関数内の最初の __asm__ 文を返す
const mir::MirStatement* find_asm_statement(const mir::MirFunction& func) {
    for (const auto& block : func.basic_blocks) {
        if (!block) {
            continue;
        }
        for (const auto& stmt : block->statements) {
            if (stmt && stmt->kind == mir::MirStatement::Asm) {
                return stmt.get();
            }
        }
    }
    return nullptr;
}

// 型検査・HIR・MIRへの変換を順に通した結果（型検査とMIRへの変換のそれぞれの診断を含む）
struct AsmPipelineResult {
    bool checked = false;
    std::vector<Diagnostic> check_diagnostics;
    std::unique_ptr<mir::MirProgram> program;
    std::vector<Diagnostic> mir_diagnostics;
};

// 型検査が失敗した場合はloweringせず、型検査の診断だけを返す
AsmPipelineResult run_asm_pipeline(const std::string& code) {
    AsmPipelineResult result;
    Lexer lex(code);
    std::vector<Token> tokens = lex.tokenize();
    Parser p(tokens);
    auto ast = p.parse();

    TypeChecker checker;
    result.checked = checker.check(ast);
    result.check_diagnostics = checker.diagnostics();
    if (!result.checked) {
        return result;
    }

    hir::HirLowering hir_lowering;
    auto hir = hir_lowering.lower(ast);

    mir::MirLowering mir_lowering;
    result.program = std::make_unique<mir::MirProgram>(mir_lowering.lower(hir));
    result.mir_diagnostics = mir_lowering.mir_diagnostics();
    return result;
}

// 診断のうちエラーの文言を順に集め、どれも __asm__ の呼び出しの位置を指すことを確かめる
std::vector<std::string> asm_error_messages(const std::string& code,
                                            const std::vector<Diagnostic>& diagnostics) {
    std::vector<std::string> messages;
    for (const auto& d : diagnostics) {
        if (d.severity == Severity::Error) {
            messages.push_back(d.message);
            EXPECT_EQ(code.substr(d.span.start, 7), "__asm__") << d.message;
        }
    }
    return messages;
}

}  // namespace

// オペランドは初めて現れた順に $0, $1, ... へ置き換わり、同じ変数・同じ制約の2回目以降は同じ番号を使う。
// ${NAME} の定数は即値へ展開し、"$$" はそのまま残す。__asm__ 文の位置はMIRの文まで引き継がれる
TEST_F(MirLoweringTest, AsmOperandsAreNumberedByFirstAppearance) {
    auto code = load_case("asm/operands");
    auto mir = check_and_lower(code);
    const auto* func = find_function(*mir, "add");
    ASSERT_NE(func, nullptr);
    const auto* stmt = find_asm_statement(*func);
    ASSERT_NE(stmt, nullptr);
    const auto& data = std::get<mir::MirStatement::AsmData>(stmt->data);

    EXPECT_EQ(data.code, "addq $0, $1; movq $1, $2; shlq $$0x2a, $2; movq $$1, %rax");
    ASSERT_EQ(data.operands.size(), 3u);
    const std::vector<std::pair<std::string, std::string>> expected = {
        {"r", "value"}, {"+r", "acc"}, {"=r", "out"}};
    for (size_t i = 0; i < expected.size(); ++i) {
        EXPECT_EQ(data.operands[i].constraint, expected[i].first) << "operand " << i;
        EXPECT_FALSE(data.operands[i].is_constant) << "operand " << i;
        ASSERT_LT(data.operands[i].local_id, func->locals.size());
        EXPECT_EQ(func->locals[data.operands[i].local_id].name, expected[i].second)
            << "operand " << i;
    }

    // 文の位置は __asm__ の呼び出しを指す（MIR段階の診断が位置を示すため）
    ASSERT_FALSE(stmt->span.is_empty());
    EXPECT_EQ(code.substr(stmt->span.start, 7), "__asm__");
}

// 型検査を経ずにloweringしても、解決できないオペランドを黙って捨てずに位置つきのエラーにする。
// 従来は捨てたオペランドより後ろの番号がずれ、+r の入力側の番号へ黙って結び付いていた
TEST_F(MirLoweringTest, AsmUnresolvedOperandIsReportedNotDropped) {
    auto code = load_case("asm/unresolved-operand");
    Lexer lex(code);
    std::vector<Token> tokens = lex.tokenize();
    Parser p(tokens);
    auto ast = p.parse();
    ASSERT_FALSE(p.has_errors());

    hir::HirLowering hir_lowering;
    auto hir = hir_lowering.lower(ast);

    mir::MirLowering mir_lowering;
    auto program = mir_lowering.lower(hir);

    int unresolved_errors = 0;
    for (const auto& d : mir_lowering.mir_diagnostics()) {
        if (d.severity == Severity::Error && d.message.find("${r:valeu}") != std::string::npos) {
            ++unresolved_errors;
            EXPECT_EQ(code.substr(d.span.start, 7), "__asm__");
        }
    }
    EXPECT_EQ(unresolved_errors, 1);
}

// 型検査は、オペランドの誤り6種類をそれぞれの文言で __asm__ の位置に報告する。
// 統合テストの .error は終了コードだけで合否を決めるため、文言はここで照合する
TEST_F(MirLoweringTest, AsmOperandErrorsHaveTheirOwnMessages) {
    auto code = load_case("asm/operand-errors");
    auto result = run_asm_pipeline(code);
    EXPECT_FALSE(result.checked);
    const std::vector<std::string> expected = {
        "Inline asm operand '${:x}' has an empty constraint (write a constraint such as 'r' "
        "before ':')",
        "Inline asm operand '${r:regs.a}' must name a variable: fields, elements and expressions "
        "cannot be written in an operand (assign the value to a local variable first)",
        "'helper' in inline asm operand '${r:helper}' is not a variable",
        "'count' in '${count}' is not a constant: '${NAME}' embeds the value of a constant or "
        "macro (write '${r:count}' to pass a variable)",
        "Undefined variable 'MISSING_CONST'",
        "Undefined variable 'valeu'",
    };
    EXPECT_EQ(asm_error_messages(code, result.check_diagnostics), expected);
}

// 名前空間の中の非修飾名（K・g）は、型検査が解決した修飾名（hw::K・hw::g）で命令列へ渡り、MIRへの変換も同じ名前で解決する。
// 従来は型検査が受理したのに、MIRへの変換が書かれたままの名前で探して解決できずにエラーになっていた
TEST_F(MirLoweringTest, AsmNamespaceOperandUsesResolvedName) {
    auto code = load_case("asm/namespace-operand");
    auto result = run_asm_pipeline(code);
    ASSERT_TRUE(result.checked);
    ASSERT_NE(result.program, nullptr);
    EXPECT_TRUE(asm_error_messages(code, result.mir_diagnostics).empty());

    const auto* func = find_function(*result.program, "hw::read");
    ASSERT_NE(func, nullptr);
    const auto* stmt = find_asm_statement(*func);
    ASSERT_NE(stmt, nullptr);
    const auto& data = std::get<mir::MirStatement::AsmData>(stmt->data);
    EXPECT_EQ(data.code, "nop $0 $1 $2 $$0x5");
    ASSERT_EQ(data.operands.size(), 3u);
    EXPECT_FALSE(data.operands[0].is_constant);
    EXPECT_TRUE(data.operands[1].is_constant);
    EXPECT_EQ(data.operands[1].const_value, 5);
    EXPECT_FALSE(data.operands[2].is_constant);
    ASSERT_LT(data.operands[2].local_id, func->locals.size());
    EXPECT_EQ(func->locals[data.operands[2].local_id].name, "hw::g");
}

// ラムダの中の __asm__ のレジスタのオペランドに書いた外側の関数の変数（outer）は、識別子と同じくキャプチャとしてラムダへ渡る。
// 従来はキャプチャの解析が命令列の名前を見ず、型検査を通ったあとMIRへの変換で解決できなくなっていた
TEST_F(MirLoweringTest, AsmOperandInLambdaCapturesOuterVariable) {
    auto code = load_case("asm/lambda-capture");
    auto result = run_asm_pipeline(code);
    ASSERT_TRUE(result.checked);
    ASSERT_NE(result.program, nullptr);
    EXPECT_TRUE(asm_error_messages(code, result.mir_diagnostics).empty());

    // ラムダを持ち上げた関数の __asm__ 文
    const mir::MirFunction* lambda_fn = nullptr;
    const mir::MirStatement* stmt = nullptr;
    for (const auto& func : result.program->functions) {
        if (func && func->name != "main") {
            if (const auto* found = find_asm_statement(*func)) {
                lambda_fn = func.get();
                stmt = found;
            }
        }
    }
    ASSERT_NE(lambda_fn, nullptr);
    const auto& data = std::get<mir::MirStatement::AsmData>(stmt->data);
    EXPECT_EQ(data.code, "nop $0 $1 $2 $3 $4 $5");
    ASSERT_EQ(data.operands.size(), 6u);
    const std::vector<std::string> names = {"r", "outer", "a", "local", "g_base"};
    for (size_t i = 0; i < names.size(); ++i) {
        EXPECT_FALSE(data.operands[i].is_constant) << "operand " << i;
        ASSERT_LT(data.operands[i].local_id, lambda_fn->locals.size());
        EXPECT_EQ(lambda_fn->locals[data.operands[i].local_id].name, names[i]) << "operand " << i;
    }
    EXPECT_TRUE(data.operands[5].is_constant);
    EXPECT_EQ(data.operands[5].const_value, 3);

    // outer はラムダの引数（キャプチャ）として渡る
    bool outer_is_arg = false;
    for (auto id : lambda_fn->arg_locals) {
        outer_is_arg = outer_is_arg || id == data.operands[1].local_id;
    }
    EXPECT_TRUE(outer_is_arg);
}

// ラムダの中の __asm__ は、外側の関数の定数を即値・埋め込みに使えない（キャプチャはコンパイル時の値を持たない）。
// 外側の関数の変数への書き込み（=・+）は、代入と同じく値キャプチャへの書き込みとして拒否する。
// 本体の式でも読むグローバル変数（g_read）は値キャプチャになるため、同じく拒否する（従来は複製へ黙って書き込んでいた）。
// 命令列だけで使うグローバル変数（g_asm_only）はキャプチャされず、直接書き込めるのでエラーにしない
TEST_F(MirLoweringTest, AsmOperandInLambdaRejectsOuterImmediateAndWrite) {
    auto code = load_case("asm/lambda-outer-constant");
    auto result = run_asm_pipeline(code);
    EXPECT_FALSE(result.checked);
    std::vector<std::string> messages;
    for (const auto& d : result.check_diagnostics) {
        if (d.severity == Severity::Error) {
            messages.push_back(d.message);
        }
    }
    ASSERT_EQ(messages.size(), 5u);
    EXPECT_EQ(messages[0].rfind("'OUTER_K' in '${i:OUTER_K}' is declared outside the lambda", 0),
              0u)
        << messages[0];
    EXPECT_EQ(messages[1].rfind("'OUTER_K' in '${OUTER_K}' is declared outside the lambda", 0), 0u)
        << messages[1];
    EXPECT_EQ(messages[2].rfind("Cannot assign to captured variable 'outer'", 0), 0u)
        << messages[2];
    EXPECT_EQ(messages[3].rfind("Cannot assign to captured variable 'g_read'", 0), 0u)
        << messages[3];
    EXPECT_EQ(messages[4].rfind("Cannot assign to captured variable 'g_read'", 0), 0u)
        << messages[4];
}

// ジェネリック関数の中で型引数に依存する定数（__sizeof__(T) から求めた値）を即値に使うと、MIRへの変換が位置つきのエラーにする。
// 従来はジェネリック関数の原本での暫定値（8）が全ての特殊化へ複製され、黙って誤った即値になっていた。
// レジスタのオペランドと、型引数に依存しない定数は受理する
TEST_F(MirLoweringTest, AsmTypeDependentConstantIsNotImmediate) {
    auto code = load_case("asm/generic-sizeof");
    auto result = run_asm_pipeline(code);
    ASSERT_TRUE(result.checked);
    const auto messages = asm_error_messages(code, result.mir_diagnostics);
    // 具体的な構造体（P、V2）の大きさの定数はエラーにならず、型引数を含む複合型（Box<T>）の大きさの定数はエラーになる
    ASSERT_EQ(messages.size(), 3u);
    EXPECT_EQ(messages[0].rfind("'${i:SZ}' in inline asm cannot embed 'SZ' as an immediate", 0), 0u)
        << messages[0];
    EXPECT_EQ(messages[1].rfind(
                  "'${DOUBLE_SZ}' in inline asm cannot embed 'DOUBLE_SZ' as an immediate", 0),
              0u)
        << messages[1];
    EXPECT_EQ(
        messages[2].rfind("'${i:BOX_SZ}' in inline asm cannot embed 'BOX_SZ' as an immediate", 0),
        0u)
        << messages[2];
}

// ============================================================
// クロージャのキャプチャ由来パラメータの所有権
// ============================================================
TEST_F(MirLoweringTest, ClosureCaptureParamIsBorrowedNotDestroyed) {
    // キャプチャは外側の変数の借用で所有者は外側のスコープのため、ラムダ関数はキャプチャ由来のパラメータを破棄しない（callee所有として登録すると、クロージャ呼び出しごとに生存中の資源のdtorが走る）
    auto mir = check_and_lower_case("closure_capture_dtor");

    const mir::MirFunction* lambda_fn = nullptr;
    for (const auto& func : mir->functions) {
        if (func && func->name.rfind("__lambda_", 0) == 0) {
            lambda_fn = func.get();
        }
    }
    ASSERT_NE(lambda_fn, nullptr) << "キャプチャ付きラムダの関数が見つかりません";
    EXPECT_EQ(count_calls(*lambda_fn, "Res__dtor"), 0);
    EXPECT_EQ(count_calls(*lambda_fn, "GBox__int__dtor"), 0);

    // 破棄は所有者である外側のスコープに残る（return後の到達不能ブロックにも破棄列が並ぶため静的な呼び出し数は下限だけを確認する）
    const auto* main_fn = find_function(*mir, "main");
    ASSERT_NE(main_fn, nullptr);
    EXPECT_GE(count_calls(*main_fn, "Res__dtor"), 1);
    EXPECT_GE(count_calls(*main_fn, "GBox__int__dtor"), 1);
}

TEST_F(MirLoweringTest, ClosureCaptureAggregateIsBorrowedNotDestroyed) {
    // 破棄グルーを持つ集約（dtor持ちのフィールドを持つ構造体・タグ付きenum・固定長配列）のキャプチャも借用で、ラムダ関数は破棄グルーも要素のdtorも呼ばない（キャプチャしたenumのmatchの束縛もキャプチャを参照するだけで破棄しない）
    auto mir = check_and_lower_case("closure_capture_aggregate");

    int lambda_count = 0;
    for (const auto& func : mir->functions) {
        if (!func || func->name.rfind("__lambda_", 0) != 0) {
            continue;
        }
        ++lambda_count;
        EXPECT_EQ(count_calls(*func, "Pair__dtor"), 0) << func->name;
        EXPECT_EQ(count_calls(*func, "__TaggedUnion_Slot__dtor"), 0) << func->name;
        EXPECT_EQ(count_calls(*func, "Res__dtor"), 0) << func->name;
    }
    EXPECT_EQ(lambda_count, 2) << "キャプチャ付きラムダの関数が2つ見つかりません";

    // 破棄は所有者である外側のスコープに残る（固定長配列は要素の破棄ループからRes__dtorを呼ぶ）
    const auto* main_fn = find_function(*mir, "main");
    ASSERT_NE(main_fn, nullptr);
    EXPECT_GE(count_calls(*main_fn, "Pair__dtor"), 1);
    EXPECT_GE(count_calls(*main_fn, "__TaggedUnion_Slot__dtor"), 1);
    EXPECT_GE(count_calls(*main_fn, "Res__dtor"), 1);
}

// ============================================================
// ポインタ演算の結果型
// ============================================================
// MIRの二項演算の結果型は型検査（infer_binary）と同じ規則で決める。
// 従来は整数の昇格規則で決め直しており、long・ulongを足した結果と整数を左に書いた結果が整数型、ポインタどうしの差がポインタ型になって、コード生成が要素の大きさを掛けず、差も要素数へ割らなかった
namespace {
// 関数内の最初の二項演算（指定した演算子）の結果型を返す
hir::TypePtr first_binary_result_type(const mir::MirFunction& func, mir::MirBinaryOp op) {
    for (const auto& block : func.basic_blocks) {
        if (!block) {
            continue;
        }
        for (const auto& stmt : block->statements) {
            if (!stmt || stmt->kind != mir::MirStatement::Assign) {
                continue;
            }
            const auto* ad = std::get_if<mir::MirStatement::AssignData>(&stmt->data);
            if (!ad || !ad->rvalue || ad->rvalue->kind != mir::MirRvalue::BinaryOp) {
                continue;
            }
            const auto& bin = std::get<mir::MirRvalue::BinaryOpData>(ad->rvalue->data);
            if (bin.op == op) {
                return bin.result_type;
            }
        }
    }
    return nullptr;
}
}  // namespace

TEST_F(MirLoweringTest, PointerArithmeticResultTypeMatchesTypeChecker) {
    auto mir = check_and_lower_case("pointer-arith/result-type");

    // ポインタ ± 整数と整数 + ポインタは、整数の型に関係なく long* になる
    const std::vector<std::pair<std::string, mir::MirBinaryOp>> pointer_results = {
        {"add_int", mir::MirBinaryOp::Add},      {"add_long", mir::MirBinaryOp::Add},
        {"add_ulong", mir::MirBinaryOp::Add},    {"sub_long", mir::MirBinaryOp::Sub},
        {"add_left_int", mir::MirBinaryOp::Add}, {"add_left_ulong", mir::MirBinaryOp::Add},
    };
    for (const auto& [name, op] : pointer_results) {
        const auto* func = find_function(*mir, name);
        ASSERT_NE(func, nullptr) << name;
        auto result_type = first_binary_result_type(*func, op);
        ASSERT_NE(result_type, nullptr) << name;
        EXPECT_EQ(result_type->kind, hir::TypeKind::Pointer)
            << name << " の結果型がポインタではありません";
        ASSERT_NE(result_type->element_type, nullptr) << name;
        EXPECT_EQ(result_type->element_type->kind, hir::TypeKind::Long) << name;
    }

    // ポインタどうしの差は要素数の差（long）になる
    const auto* distance = find_function(*mir, "distance");
    ASSERT_NE(distance, nullptr);
    auto diff_type = first_binary_result_type(*distance, mir::MirBinaryOp::Sub);
    ASSERT_NE(diff_type, nullptr);
    EXPECT_EQ(diff_type->kind, hir::TypeKind::Long);
}

// ============================================================
// 構造体リテラルの未知フィールドの防御
// ============================================================
// 定義に無いフィールド名は格納先を名前から引けないため、仮の位置（先頭フィールド）へ書かずにエラー診断として報告する。
// 型検査が先に拒否するため、型検査を経ずにloweringしてMIR単独の防御を確かめる（従来は未知フィールドの値が先頭フィールドxを上書きしていた）
TEST_F(MirLoweringTest, StructLiteralUnknownFieldDoesNotOverwriteFirstField) {
    auto code = load_case("struct-literal/unknown-field");
    Lexer lex(code);
    std::vector<Token> tokens = lex.tokenize();
    Parser p(tokens);
    auto ast = p.parse();
    ASSERT_FALSE(p.has_errors());

    hir::HirLowering hir_lowering;
    auto hir = hir_lowering.lower(ast);

    mir::MirLowering mir_lowering;
    auto program = mir_lowering.lower(hir);

    // 未知フィールドはMIR段階のエラー診断になる（codegen前に停止する）
    int unknown_field_errors = 0;
    for (const auto& d : mir_lowering.mir_diagnostics()) {
        if (d.severity == Severity::Error && d.message.find("'nope'") != std::string::npos) {
            ++unknown_field_errors;
        }
    }
    EXPECT_EQ(unknown_field_errors, 1);

    // リテラルのフィールド格納はxとyの1回ずつで、未知フィールドの値はどのフィールドへも書かれない
    const auto* main_fn = find_function(program, "main");
    ASSERT_NE(main_fn, nullptr);
    std::map<mir::FieldId, int> stores_by_field;
    for (const auto& block : main_fn->basic_blocks) {
        if (!block) {
            continue;
        }
        for (const auto& stmt : block->statements) {
            if (!stmt || stmt->kind != mir::MirStatement::Assign) {
                continue;
            }
            const auto* ad = std::get_if<mir::MirStatement::AssignData>(&stmt->data);
            if (!ad || ad->place.projections.size() != 1 ||
                ad->place.projections[0].kind != mir::ProjectionKind::Field) {
                continue;
            }
            ++stores_by_field[ad->place.projections[0].field_id];
        }
    }
    EXPECT_EQ(stores_by_field.size(), 2u);
    EXPECT_EQ(stores_by_field[0], 1)
        << "先頭フィールドxへの格納が未知フィールドの分だけ増えています";
    EXPECT_EQ(stores_by_field[1], 1);
}

// ============================================================
// 単相化でのインラインasmの複製
// ============================================================
namespace {
// 関数の全ての基本ブロックからasm文を集める
std::vector<const mir::MirStatement*> collect_asm_statements(const mir::MirFunction& func) {
    std::vector<const mir::MirStatement*> result;
    for (const auto& block : func.basic_blocks) {
        if (!block) {
            continue;
        }
        for (const auto& stmt : block->statements) {
            if (stmt && stmt->kind == mir::MirStatement::Asm) {
                result.push_back(stmt.get());
            }
        }
    }
    return result;
}
}  // namespace

TEST_F(MirLoweringTest, MonomorphizationKeepsInlineAsm) {
    // 単相化の全ての経路で、特殊化した関数にasm文が命令列・オペランド・最適化禁止フラグごと複製される
    // （複製でNopに置き換えると、ジェネリック関数の原本は単相化の後に削除されるためasmがどこにも残らない）
    auto mir = check_and_lower_case("mono/asm");

    struct Expected {
        const char* function;
        const char* code;
        const char* constraint;
        const char* operand_name;
        bool in_must;
    };
    const Expected cases[] = {
        // 比較の基準となるジェネリックでない関数
        {"answer_plain", "plain $0", "=r", "r", false},
        // ジェネリック関数の型引数ごとの特殊化
        {"answer_generic__int", "generic $0", "=r", "r", false},
        {"answer_generic__string", "generic $0", "=r", "r", false},
        // ジェネリック関数から呼ばれ、単相化の2回目以降の反復で特殊化される関数
        {"answer_chain__double", "chain $0", "=r", "r", false},
        {"answer_generic__double", "generic $0", "=r", "r", false},
        // 型パラメータの型を持つオペランド
        {"twice__int", "twice $0", "+r", "v", false},
        {"twice__long", "twice $0", "+r", "v", false},
        // must{} の中のasm
        {"guarded__bool", "guarded $0", "=r", "r", true},
        // ジェネリック構造体のコンストラクタ、デストラクタ、メソッド
        {"Box__int__ctor", "ctor $0", "=r", "r", false},
        {"Box__int__dtor", "dtor $0", "=r", "r", false},
        {"Box__int__method", "method $0", "=r", "r", false},
        // ジェネリック構造体へのインターフェースと演算子の実装
        {"Box__int__answer", "iface $0", "=r", "r", false},
        {"Box__int__op_eq", "op_eq $0", "=r", "r", false},
    };
    for (const auto& expected : cases) {
        SCOPED_TRACE(expected.function);
        const auto* func = find_function(*mir, expected.function);
        ASSERT_NE(func, nullptr);
        const auto asm_stmts = collect_asm_statements(*func);
        ASSERT_EQ(asm_stmts.size(), 1u) << "asm文が関数に残っていません";
        const auto* stmt = asm_stmts[0];
        EXPECT_EQ(stmt->no_opt, expected.in_must);
        const auto* data = std::get_if<mir::MirStatement::AsmData>(&stmt->data);
        ASSERT_NE(data, nullptr);
        EXPECT_EQ(data->code, expected.code);
        EXPECT_TRUE(data->is_must);
        ASSERT_EQ(data->operands.size(), 1u);
        const auto& operand = data->operands[0];
        EXPECT_EQ(operand.constraint, expected.constraint);
        EXPECT_FALSE(operand.is_constant);
        // オペランドは特殊化した関数自身のローカル変数を指す
        ASSERT_LT(operand.local_id, func->locals.size());
        EXPECT_EQ(func->locals[operand.local_id].name, expected.operand_name);
    }

    // 型パラメータの型を持つオペランドは、特殊化した関数では型引数の型のローカル変数を指す
    const std::pair<const char*, hir::TypeKind> typed_operands[] = {
        {"twice__int", hir::TypeKind::Int},
        {"twice__long", hir::TypeKind::Long},
    };
    for (const auto& [name, kind] : typed_operands) {
        SCOPED_TRACE(name);
        const auto* func = find_function(*mir, name);
        ASSERT_NE(func, nullptr);
        const auto asm_stmts = collect_asm_statements(*func);
        ASSERT_EQ(asm_stmts.size(), 1u);
        const auto& data = std::get<mir::MirStatement::AsmData>(asm_stmts[0]->data);
        ASSERT_EQ(data.operands.size(), 1u);
        ASSERT_LT(data.operands[0].local_id, func->locals.size());
        const auto& local = func->locals[data.operands[0].local_id];
        ASSERT_NE(local.type, nullptr);
        EXPECT_EQ(local.type->kind, kind);
    }
}

TEST_F(MirLoweringTest, MonomorphizationKeepsMustFlag) {
    // must{} の中の代入の最適化禁止フラグ（no_opt）も特殊化した関数へ引き継がれる
    // （落とすと特殊化した関数でだけ must{} の中の代入がDSEや定数伝播で消える）
    auto mir = check_and_lower_case("mono/must");

    const auto count_no_opt = [](const mir::MirFunction& func) {
        int count = 0;
        for (const auto& block : func.basic_blocks) {
            if (!block) {
                continue;
            }
            for (const auto& stmt : block->statements) {
                if (stmt && stmt->no_opt) {
                    ++count;
                }
            }
        }
        return count;
    };
    const auto* plain = find_function(*mir, "keep_plain");
    ASSERT_NE(plain, nullptr);
    const auto* specialized = find_function(*mir, "keep_generic__int");
    ASSERT_NE(specialized, nullptr);
    // must{} の中には代入が2つあるため、基準の関数にも最適化禁止の文が2つ以上ある
    EXPECT_GE(count_no_opt(*plain), 2);
    EXPECT_EQ(count_no_opt(*specialized), count_no_opt(*plain));
}
