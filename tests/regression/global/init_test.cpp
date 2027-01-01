// グローバル変数の初期化子のMIR loweringの回帰テスト。
// 定数だけで決まる初期化子が静的な初期値（MirStaticInit）になること、実行時の初期化子が入口の関数から1回だけ呼ばれる初期化関数へまとまること、入口の関数が無い出力先では位置付きのエラーになることを確かめる
#include "../../../src/internal/hir/lowering/lowering.hpp"
#include "../../../src/internal/mir/lowering/lowering.hpp"
#include "../../../src/internal/module/graph.hpp"
#include "../../../src/internal/module/resolver.hpp"
#include "../../../src/internal/syntax/lexer/lexer.hpp"
#include "../../../src/internal/syntax/parser/parser.hpp"
#include "../../../src/internal/types/checking/checker.hpp"

#include <cmath>
#include <cstring>
#include <fstream>
#include <gtest/gtest.h>
#include <limits>
#include <memory>
#include <sstream>
#include <string>
#include <vector>

using namespace cm;

namespace {

class GlobalInitTest : public ::testing::Test {
   protected:
    std::string load_case(const std::string& name) {
        std::string path = std::string(CM_GLOBAL_INIT_CASE_DIR) + "/" + name + ".cm";
        std::ifstream ifs(path);
        EXPECT_TRUE(ifs.is_open()) << "ケースファイルを読み込めません: " << path;
        std::stringstream ss;
        ss << ifs.rdbuf();
        return ss.str();
    }

    // 型検査を通してから、指定した出力先の扱いでloweringする（実コンパイルと同じ順序）
    void lower(const std::string& code, const mir::GlobalInitPolicy& policy = {},
               const std::vector<ModuleRange>* module_ranges = nullptr) {
        Lexer lex(code);
        std::vector<Token> tokens = lex.tokenize();
        Parser p(tokens);
        ast_ = std::make_unique<ast::Program>(p.parse());

        TypeChecker checker;
        EXPECT_TRUE(checker.check(*ast_));

        hir::HirLowering hir_lowering;
        hir_ = std::make_unique<hir::HirProgram>(hir_lowering.lower(*ast_));

        mir::MirLowering mir_lowering;
        mir_lowering.set_module_ranges(module_ranges);
        mir_lowering.set_global_init_policy(policy);
        mir_ = std::make_unique<mir::MirProgram>(mir_lowering.lower(*hir_));
        diagnostics_ = mir_lowering.mir_diagnostics();
    }

    // importを含むケースを、cmコマンドと同じモジュールグラフで1つのソースへ連結してからloweringする
    void lower_with_imports(const std::string& name, const mir::GlobalInitPolicy& policy) {
        const std::string path = std::string(CM_GLOBAL_INIT_CASE_DIR) + "/" + name + ".cm";
        module::initialize_module_resolver();
        module_graph::GraphParams params;
        params.target = "baremetal-x86";
        auto graph = module_graph::build(path, load_case(name), params);
        ASSERT_TRUE(graph.ok) << graph.error;
        module_ranges_ = std::move(graph.module_ranges);
        lower(graph.combined_source, policy, &module_ranges_);
    }

    const mir::MirGlobalVar* global(const std::string& name) const {
        for (const auto& gv : mir_->global_vars) {
            if (gv && gv->name == name) {
                return gv.get();
            }
        }
        return nullptr;
    }

    const mir::MirFunction* function(const std::string& name) const {
        for (const auto& f : mir_->functions) {
            if (f && f->name == name) {
                return f.get();
            }
        }
        return nullptr;
    }

    const mir::MirStaticInit& static_init(const std::string& name) const {
        // 静的な初期値が無いときは失敗を記録し、続く検査が落ちないようゼロ値を返す
        static const mir::MirStaticInit kMissing{};
        const auto* gv = global(name);
        if (!gv || !gv->static_init) {
            ADD_FAILURE() << name << " は静的な初期値を持つはず";
            return kMissing;
        }
        return *gv->static_init;
    }

    static int64_t int_value(const mir::MirStaticInit& init) {
        EXPECT_EQ(init.kind, mir::MirStaticInit::Kind::Scalar);
        const auto* v = std::get_if<int64_t>(&init.constant.value);
        EXPECT_NE(v, nullptr);
        return v ? *v : 0;
    }

    static bool bool_value(const mir::MirStaticInit& init) {
        EXPECT_EQ(init.kind, mir::MirStaticInit::Kind::Scalar);
        const auto* v = std::get_if<bool>(&init.constant.value);
        EXPECT_NE(v, nullptr);
        return v ? *v : false;
    }

    static double double_value(const mir::MirStaticInit& init) {
        EXPECT_EQ(init.kind, mir::MirStaticInit::Kind::Scalar);
        const auto* v = std::get_if<double>(&init.constant.value);
        EXPECT_NE(v, nullptr);
        return v ? *v : 0.0;
    }

    // 関数の入口ブロックの終端が初期化関数の呼び出しか
    static bool calls_global_init_first(const mir::MirFunction& func) {
        if (func.basic_blocks.empty() || !func.basic_blocks[0] ||
            !func.basic_blocks[0]->terminator) {
            return false;
        }
        const auto& term = *func.basic_blocks[0]->terminator;
        if (term.kind != mir::MirTerminator::Call) {
            return false;
        }
        const auto& call = std::get<mir::MirTerminator::CallData>(term.data);
        if (!call.func || call.func->kind != mir::MirOperand::FunctionRef) {
            return false;
        }
        return std::get<std::string>(call.func->data) == mir::kGlobalInitFunction;
    }

    // 関数の中で代入されるグローバル変数の名前を、代入の順に返す（同じ変数への続く代入は1つにまとめる）
    static std::vector<std::string> assigned_globals(const mir::MirFunction& func) {
        std::vector<std::string> names;
        for (const auto& block : func.basic_blocks) {
            if (!block) {
                continue;
            }
            for (const auto& stmt : block->statements) {
                if (!stmt || stmt->kind != mir::MirStatement::Assign) {
                    continue;
                }
                const auto& assign = std::get<mir::MirStatement::AssignData>(stmt->data);
                const auto local = assign.place.local;
                if (local >= func.locals.size() || !func.locals[local].is_global) {
                    continue;
                }
                const auto& name = func.locals[local].name;
                if (names.empty() || names.back() != name) {
                    names.push_back(name);
                }
            }
        }
        return names;
    }

    // 集約の静的な初期値の各要素の整数値（省いた末尾の要素とゼロ値の要素は0）
    static std::vector<int64_t> int_elements(const mir::MirStaticInit& init, size_t count) {
        EXPECT_EQ(init.kind, mir::MirStaticInit::Kind::Aggregate);
        std::vector<int64_t> out(count, 0);
        for (size_t i = 0; i < init.elements.size() && i < count; ++i) {
            if (init.elements[i].kind != mir::MirStaticInit::Kind::Zero) {
                out[i] = int_value(init.elements[i]);
            }
        }
        return out;
    }

    static std::vector<bool> bool_elements(const mir::MirStaticInit& init) {
        EXPECT_EQ(init.kind, mir::MirStaticInit::Kind::Aggregate);
        std::vector<bool> out;
        for (const auto& e : init.elements) {
            out.push_back(bool_value(e));
        }
        return out;
    }

    // スカラの定数（init_value）の整数値
    int64_t init_int(const std::string& name) const {
        const auto* gv = global(name);
        if (!gv || !gv->init_value) {
            ADD_FAILURE() << name << " はスカラの定数の初期値を持つはず";
            return 0;
        }
        const auto* v = std::get_if<int64_t>(&gv->init_value->value);
        EXPECT_NE(v, nullptr) << name;
        return v ? *v : 0;
    }

    std::unique_ptr<ast::Program> ast_;
    std::unique_ptr<hir::HirProgram> hir_;
    std::unique_ptr<mir::MirProgram> mir_;
    std::vector<Diagnostic> diagnostics_;
    std::vector<ModuleRange> module_ranges_;
};

// 定数だけで決まる配列・構造体リテラル、キャスト、比較、三項演算子、グローバル変数のアドレス、constの集約の参照は静的な初期値になる
TEST_F(GlobalInitTest, ConstantInitializersBecomeStaticData) {
    lower(load_case("static-aggregate"));
    EXPECT_TRUE(diagnostics_.empty());

    const auto& cfg = static_init("g_cfg");
    ASSERT_EQ(cfg.kind, mir::MirStaticInit::Kind::Aggregate);
    ASSERT_EQ(cfg.elements.size(), 6u);
    EXPECT_EQ(int_value(cfg.elements[0]), 0xB8000);
    EXPECT_EQ(int_value(cfg.elements[1]), 16);
    EXPECT_TRUE(bool_value(cfg.elements[2]));
    ASSERT_EQ(cfg.elements[3].kind, mir::MirStaticInit::Kind::Aggregate);
    ASSERT_EQ(cfg.elements[3].elements.size(), 2u);
    EXPECT_EQ(int_value(cfg.elements[3].elements[0]), 20);
    EXPECT_EQ(int_value(cfg.elements[3].elements[1]), -10);
    ASSERT_EQ(cfg.elements[4].elements.size(), 3u);
    EXPECT_EQ(int_value(cfg.elements[4].elements[2]), 12);
    EXPECT_EQ(std::get<std::string>(cfg.elements[5].constant.value), "cfg");

    // 省いた末尾の要素は持たない（コード生成がゼロで埋める）
    const auto& partial = static_init("g_partial");
    ASSERT_EQ(partial.kind, mir::MirStaticInit::Kind::Aggregate);
    ASSERT_EQ(partial.elements.size(), 2u);
    EXPECT_EQ(int_value(partial.elements[1]), 2);

    const auto& points = static_init("g_points");
    ASSERT_EQ(points.elements.size(), 2u);
    EXPECT_EQ(int_value(points.elements[1].elements[0]), -3);

    EXPECT_FALSE(bool_value(static_init("g_cmp")));
    EXPECT_EQ(int_value(static_init("g_ternary")), 100);

    const auto& ptr = static_init("g_ptr");
    EXPECT_EQ(ptr.kind, mir::MirStaticInit::Kind::Address);
    EXPECT_EQ(ptr.global_name, "g_counter");
    EXPECT_EQ(int_value(static_init("g_vga")), 0xB8000);

    const auto& copy = static_init("g_copy");
    ASSERT_EQ(copy.elements.size(), 4u);
    EXPECT_EQ(int_value(copy.elements[3]), 7);

    // 実行時の初期化子が無いため、初期化関数も実行済みの印も作らない
    EXPECT_EQ(function(mir::kGlobalInitFunction), nullptr);
    EXPECT_EQ(global(mir::kGlobalInitDoneVar), nullptr);
    const auto* main_fn = function("main");
    ASSERT_NE(main_fn, nullptr);
    EXPECT_FALSE(calls_global_init_first(*main_fn));
}

// 静的な評価の値はコード生成の変換・演算と同じになる
TEST_F(GlobalInitTest, StaticEvaluationMatchesCodegenSemantics) {
    lower(load_case("cast-semantics"));
    EXPECT_TRUE(diagnostics_.empty());

    EXPECT_EQ(int_value(static_init("g_trunc")), 44);
    EXPECT_EQ(int_value(static_init("g_wrap")), 4294967295LL);
    EXPECT_EQ(int_value(static_init("g_sext")), -5);
    EXPECT_EQ(int_value(static_init("g_zext")), 250);
    EXPECT_EQ(int_value(static_init("g_toward_zero")), 3);
    EXPECT_EQ(int_value(static_init("g_saturate_high")), 2147483647);
    EXPECT_EQ(int_value(static_init("g_saturate_negative")), 0);
    EXPECT_EQ(int_value(static_init("g_saturate_long")), INT64_MAX);
    EXPECT_TRUE(bool_value(static_init("g_truthy")));
    EXPECT_FALSE(bool_value(static_init("g_falsy")));
    EXPECT_EQ(int_value(static_init("g_from_char")), 65);
    EXPECT_DOUBLE_EQ(double_value(static_init("g_from_uint")), 4294967295.0);
    EXPECT_EQ(int_value(static_init("g_udiv")), 2147483644);
    EXPECT_TRUE(bool_value(static_init("g_ucmp")));
    // float型はfloatの精度へ丸めた値を持つ
    EXPECT_EQ(double_value(static_init("g_float")), static_cast<double>(0.1f));
    // 符号付きの除算・剰余は0方向へ丸め、シフト量は演算幅（int）でmodを取る。
    // スカラの定数（init_value）と、集約の要素として静的に評価した値の両方で確かめる
    EXPECT_EQ(init_int("g_div"), -3);
    EXPECT_EQ(init_int("g_mod"), -1);
    EXPECT_EQ(init_int("g_shl"), 2);
    const std::vector<int64_t> int_ops = {-3, -1, 2};
    EXPECT_EQ(int_elements(static_init("g_int_ops"), 3), int_ops);
}

// isize・usize・ufloat・udoubleの演算、ジェネリック構造体（typedef経由）、集約・ポインタを選ぶ三項演算子、charとboolの比較は、
// mainの無いプログラムでも静的な初期値になり、値は実行時に評価した場合と同じになる
TEST_F(GlobalInitTest, SizedTypesAndGenericStructsBecomeStaticData) {
    mir::GlobalInitPolicy policy;
    policy.require_entry = true;
    lower(load_case("sized-types"), policy);
    EXPECT_TRUE(diagnostics_.empty()) << (diagnostics_.empty() ? "" : diagnostics_[0].message);
    EXPECT_EQ(function(mir::kGlobalInitFunction), nullptr);

    EXPECT_EQ(int_elements(static_init("g_region"), 2), (std::vector<int64_t>{4096, 16384}));
    EXPECT_EQ(int_elements(static_init("g_pages"), 2), (std::vector<int64_t>{8192, 69632}));
    EXPECT_EQ(int_elements(static_init("g_offsets"), 3), (std::vector<int64_t>{-16, -2, -4}));
    // 左辺がintの演算は結果がint（32bit）になり、usizeの要素へ符号拡張して格納する（実行時の式と同じ）
    EXPECT_EQ(int_elements(static_init("g_left_int"), 3),
              (std::vector<int64_t>{8192, 4099, -4095}));
    EXPECT_EQ(int_elements(static_init("g_shift"), 2), (std::vector<int64_t>{4294967296LL, 512}));
    EXPECT_EQ(bool_elements(static_init("g_size_cmp")), (std::vector<bool>{true, true}));
    EXPECT_EQ(int_elements(static_init("g_unary"), 2), (std::vector<int64_t>{-4096, 7}));

    const auto& uf = static_init("g_ufloat");
    ASSERT_EQ(uf.elements.size(), 2u);
    EXPECT_EQ(double_value(uf.elements[0]), 3.0);
    EXPECT_EQ(double_value(uf.elements[1]), 0.5);
    const auto& ud = static_init("g_udouble");
    ASSERT_EQ(ud.elements.size(), 1u);
    EXPECT_EQ(double_value(ud.elements[0]), 0.75);

    // ジェネリック構造体は型引数で置換したフィールドの型で評価する（省いたフィールドはゼロ値）
    EXPECT_EQ(int_elements(static_init("g_pair"), 2), (std::vector<int64_t>{3, -4}));
    EXPECT_EQ(int_elements(static_init("g_pair_copy"), 2), (std::vector<int64_t>{1, 2}));
    EXPECT_EQ(int_elements(static_init("g_wide"), 2), (std::vector<int64_t>{4294967295LL, 1}));
    const auto& pairs = static_init("g_pairs");
    ASSERT_EQ(pairs.elements.size(), 2u);
    EXPECT_EQ(pairs.elements[0].elements[0].kind, mir::MirStaticInit::Kind::Zero);
    EXPECT_EQ(int_elements(pairs.elements[0], 2), (std::vector<int64_t>{0, 6}));
    EXPECT_EQ(int_elements(pairs.elements[1], 2), (std::vector<int64_t>{1, 2}));

    // 条件が定数の三項演算子は、選ばれた腕の集約・アドレスになる
    EXPECT_EQ(int_elements(static_init("g_pick"), 2), (std::vector<int64_t>{1, 2}));
    EXPECT_EQ(int_elements(static_init("g_pick_pair"), 2), (std::vector<int64_t>{7, 8}));
    const auto& pick_ptr = static_init("g_pick_ptr");
    EXPECT_EQ(pick_ptr.kind, mir::MirStaticInit::Kind::Address);
    EXPECT_EQ(pick_ptr.global_name, "g_base");

    EXPECT_EQ(bool_elements(static_init("g_chars")), (std::vector<bool>{true, true, false, true}));
    // 浮動小数の剰余はfmod、0での除算は符号付きの無限大
    const auto& float_ops = static_init("g_float_ops");
    ASSERT_EQ(float_ops.elements.size(), 2u);
    EXPECT_EQ(double_value(float_ops.elements[0]), 1.5);
    EXPECT_EQ(double_value(float_ops.elements[1]), std::numeric_limits<double>::infinity());
}

// フィールドの中のジェネリック構造体は、関数の本体がその型の値を作らないとコード生成がレイアウトを作らないため、実行時の初期化子にする。
// ジェネリック構造体そのものとその配列は、静的な初期値になる
TEST_F(GlobalInitTest, GenericStructInsideFieldsStaysRuntime) {
    lower(load_case("generic-fields"));
    EXPECT_TRUE(diagnostics_.empty());

    EXPECT_EQ(int_elements(static_init("g_pair"), 2), (std::vector<int64_t>{1, 2}));
    const auto& pairs = static_init("g_pairs");
    ASSERT_EQ(pairs.elements.size(), 2u);
    EXPECT_EQ(int_elements(pairs.elements[1], 2), (std::vector<int64_t>{7, 8}));
    for (const char* name : {"g_holder", "g_nested"}) {
        const auto* gv = global(name);
        ASSERT_NE(gv, nullptr) << name;
        EXPECT_EQ(gv->static_init, nullptr) << name;
        EXPECT_TRUE(gv->needs_runtime_init()) << name;
    }
}

// 実行時の値が実行環境や最適化レベルで決まる演算・実行時のパニックになる演算・文字列の演算は、定数どうしでも実行時の初期化子になる
TEST_F(GlobalInitTest, NonPortableOperatorsStayRuntime) {
    lower(load_case("runtime-operators"));
    EXPECT_TRUE(diagnostics_.empty());

    for (const char* name :
         {"g_div_zero", "g_nan", "g_concat", "g_str_cmp", "g_mixed_div", "g_nested"}) {
        const auto* gv = global(name);
        ASSERT_NE(gv, nullptr) << name;
        EXPECT_EQ(gv->static_init, nullptr) << name;
        EXPECT_TRUE(gv->needs_runtime_init()) << name;
    }
    EXPECT_EQ(int_elements(static_init("g_plain"), 1), (std::vector<int64_t>{7}));
    EXPECT_NE(function(mir::kGlobalInitFunction), nullptr);
}

// 実行時の初期化子は初期化関数へまとまり、mainと#[test]関数の先頭から呼ばれる
TEST_F(GlobalInitTest, RuntimeInitializersRunFromEntryOnce) {
    lower(load_case("runtime-call"));
    EXPECT_TRUE(diagnostics_.empty());

    const auto* id = global("g_id");
    ASSERT_NE(id, nullptr);
    EXPECT_TRUE(id->needs_runtime_init());
    const auto* log = global("g_log");
    ASSERT_NE(log, nullptr);
    EXPECT_TRUE(log->needs_runtime_init());
    EXPECT_EQ(static_init("g_table").kind, mir::MirStaticInit::Kind::Aggregate);
    EXPECT_FALSE(global("g_table")->needs_runtime_init());

    const auto* init_fn = function(mir::kGlobalInitFunction);
    ASSERT_NE(init_fn, nullptr);
    // 入口ブロックは実行済みの印による分岐
    ASSERT_FALSE(init_fn->basic_blocks.empty());
    ASSERT_NE(init_fn->basic_blocks[0]->terminator, nullptr);
    EXPECT_EQ(init_fn->basic_blocks[0]->terminator->kind, mir::MirTerminator::SwitchInt);

    const auto* done = global(mir::kGlobalInitDoneVar);
    ASSERT_NE(done, nullptr);
    ASSERT_NE(done->init_value, nullptr);
    EXPECT_FALSE(std::get<bool>(done->init_value->value));

    const auto* main_fn = function("main");
    ASSERT_NE(main_fn, nullptr);
    EXPECT_TRUE(calls_global_init_first(*main_fn));
    const auto* test_fn = function("check_id");
    ASSERT_NE(test_fn, nullptr);
    EXPECT_TRUE(calls_global_init_first(*test_fn));
    // 入口でない関数は呼ばない
    const auto* helper = function("next_id");
    ASSERT_NE(helper, nullptr);
    EXPECT_FALSE(calls_global_init_first(*helper));
}

// UEFIはefi_mainが初期化関数を呼ぶ
TEST_F(GlobalInitTest, UefiEntryCallsInitFunction) {
    mir::GlobalInitPolicy policy;
    policy.entry_function = "efi_main";
    policy.require_entry = true;
    lower(load_case("uefi-entry"), policy);
    EXPECT_TRUE(diagnostics_.empty());

    ASSERT_NE(function(mir::kGlobalInitFunction), nullptr);
    const auto* entry = function("efi_main");
    ASSERT_NE(entry, nullptr);
    EXPECT_TRUE(calls_global_init_first(*entry));
    EXPECT_EQ(static_init("g_table").elements.size(), 3u);
}

// 入口の関数が無いOS無しの出力先では、実行時の初期化子を初期化子の位置でエラーにする
TEST_F(GlobalInitTest, MissingEntryReportsPositionedError) {
    mir::GlobalInitPolicy policy;
    policy.require_entry = true;
    const std::string code = load_case("no-entry");
    lower(code, policy);

    ASSERT_EQ(diagnostics_.size(), 1u);
    EXPECT_EQ(diagnostics_[0].severity, Severity::Error);
    EXPECT_NE(diagnostics_[0].message.find("g_value"), std::string::npos)
        << diagnostics_[0].message;
    EXPECT_NE(diagnostics_[0].message.find("main"), std::string::npos) << diagnostics_[0].message;
    const auto init_pos = code.find("compute();", code.find("g_value ="));
    ASSERT_NE(init_pos, std::string::npos);
    EXPECT_EQ(diagnostics_[0].span.start, static_cast<uint32_t>(init_pos));
    EXPECT_EQ(function(mir::kGlobalInitFunction), nullptr);
    // 定数だけの初期化子は静的な初期値になる
    EXPECT_EQ(static_init("g_table").elements.size(), 3u);
}

// 二項演算を根に持つ初期化子（構文解析が位置を付けない式）も、エラーが初期化子の位置を指す
TEST_F(GlobalInitTest, MissingEntryErrorPointsAtBinaryInitializer) {
    mir::GlobalInitPolicy policy;
    policy.require_entry = true;
    const std::string code = load_case("binary-no-entry");
    lower(code, policy);

    ASSERT_EQ(diagnostics_.size(), 1u);
    const std::string init = "compute() + 1";
    const auto init_pos = code.find(init, code.find("g_sum ="));
    ASSERT_NE(init_pos, std::string::npos);
    EXPECT_EQ(diagnostics_[0].span.start, static_cast<uint32_t>(init_pos));
    EXPECT_EQ(diagnostics_[0].span.end, static_cast<uint32_t>(init_pos + init.size()));
}

// importしたモジュールの変数（修飾なしの名前とモジュールの修飾名で2回登録される）は、入口の関数が無いときのエラーを1回だけ報告する
TEST_F(GlobalInitTest, MissingEntryReportsImportedGlobalOnce) {
    mir::GlobalInitPolicy policy;
    policy.require_entry = true;
    lower_with_imports("import/kern", policy);

    ASSERT_EQ(diagnostics_.size(), 1u);
    EXPECT_NE(diagnostics_[0].message.find("'g_dev'"), std::string::npos)
        << diagnostics_[0].message;
}

// 別の名前空間にある同名の変数は別の変数なので、入口の関数が無いときのエラーをそれぞれの初期化子の位置で報告する
// （同じ変数の重複の除去が名前だけで判定すると、最初の1件しか報告されない）
TEST_F(GlobalInitTest, MissingEntryReportsEachNamespaceGlobal) {
    mir::GlobalInitPolicy policy;
    policy.require_entry = true;
    const std::string code = load_case("namespace-no-entry");
    lower(code, policy);

    ASSERT_EQ(diagnostics_.size(), 3u);
    const std::vector<std::string> names = {"'inner::level'", "'outer::level'", "'level'"};
    const std::vector<std::string> inits = {"probe();", "probe() + 1;", "probe() + 2;"};
    size_t search_from = 0;
    for (size_t i = 0; i < diagnostics_.size(); ++i) {
        EXPECT_NE(diagnostics_[i].message.find(names[i]), std::string::npos)
            << diagnostics_[i].message;
        const auto init_pos = code.find(inits[i], search_from);
        ASSERT_NE(init_pos, std::string::npos);
        EXPECT_EQ(diagnostics_[i].span.start, static_cast<uint32_t>(init_pos));
        search_from = init_pos + inits[i].size();
    }
}

// 宣言型より広い整数の値になる実行時の初期化子は、宣言型へ変換してから格納する
// （グローバル変数への格納はコード生成が幅を合わせないため、変換しないと後ろに置かれた変数を上書きする）
TEST_F(GlobalInitTest, RuntimeInitializerStoresDeclaredIntegerType) {
    lower(load_case("runtime-narrowing"));
    EXPECT_TRUE(diagnostics_.empty());

    const auto* init_fn = function(mir::kGlobalInitFunction);
    ASSERT_NE(init_fn, nullptr);
    bool found = false;
    for (const auto& block : init_fn->basic_blocks) {
        if (!block) {
            continue;
        }
        for (const auto& stmt : block->statements) {
            if (!stmt || stmt->kind != mir::MirStatement::Assign) {
                continue;
            }
            const auto& assign = std::get<mir::MirStatement::AssignData>(stmt->data);
            const auto local = assign.place.local;
            if (local >= init_fn->locals.size() || !init_fn->locals[local].is_global ||
                init_fn->locals[local].name != "g_c" || !assign.place.projections.empty()) {
                continue;
            }
            ASSERT_NE(assign.rvalue, nullptr);
            ASSERT_EQ(assign.rvalue->kind, mir::MirRvalue::Use);
            const auto& use = std::get<mir::MirRvalue::UseData>(assign.rvalue->data);
            ASSERT_NE(use.operand, nullptr);
            const auto* place = std::get_if<mir::MirPlace>(&use.operand->data);
            ASSERT_NE(place, nullptr);
            ASSERT_LT(place->local, init_fn->locals.size());
            const auto& value_type = init_fn->locals[place->local].type;
            ASSERT_NE(value_type, nullptr);
            EXPECT_EQ(value_type->kind, hir::TypeKind::Tiny);
            found = true;
        }
    }
    EXPECT_TRUE(found) << "初期化関数がg_cへ格納していない";
    // 後で宣言した配列は静的な初期値のまま
    EXPECT_EQ(static_init("g_zero").kind, mir::MirStaticInit::Kind::Aggregate);
}

// 入口の関数が無くても、定数だけの初期化子しか無ければエラーにならない
TEST_F(GlobalInitTest, StaticOnlyProgramNeedsNoEntry) {
    mir::GlobalInitPolicy policy;
    policy.require_entry = true;
    lower(load_case("static-only-no-entry"), policy);
    EXPECT_TRUE(diagnostics_.empty());

    const auto& console = static_init("g_console");
    ASSERT_EQ(console.elements.size(), 2u);
    EXPECT_EQ(int_value(console.elements[0]), 0xB8000);
    EXPECT_EQ(static_init("g_column_ptr").global_name, "g_column");
    EXPECT_EQ(int_value(static_init("g_ports").elements[1]), 0x2F8);
    EXPECT_EQ(function(mir::kGlobalInitFunction), nullptr);
}

// JSは静的な初期値を使わず、全ての初期化子を初期化関数で評価する
TEST_F(GlobalInitTest, JsPolicyEvaluatesAtRunTime) {
    mir::GlobalInitPolicy policy;
    policy.static_data = false;
    lower(load_case("static-aggregate"), policy);
    EXPECT_TRUE(diagnostics_.empty());

    const auto* cfg = global("g_cfg");
    ASSERT_NE(cfg, nullptr);
    EXPECT_EQ(cfg->static_init, nullptr);
    EXPECT_TRUE(cfg->needs_runtime_init());
    const auto* main_fn = function("main");
    ASSERT_NE(main_fn, nullptr);
    EXPECT_TRUE(calls_global_init_first(*main_fn));
}

// 実行時の初期化子は、後で宣言したグローバル変数でも定数だけの初期化子なら値を読める（静的な初期値は最初の命令より前に揃う）
TEST_F(GlobalInitTest, RuntimeInitializerSeesLaterConstantInitializer) {
    lower(load_case("forward-read"));
    EXPECT_TRUE(diagnostics_.empty());

    EXPECT_EQ(static_init("g_table").elements.size(), 3u);
    // スカラの定数は従来どおりinit_valueを初期値に持つ
    const auto* scalar = global("g_scalar");
    ASSERT_NE(scalar, nullptr);
    ASSERT_NE(scalar->init_value, nullptr);
    EXPECT_FALSE(scalar->needs_runtime_init());
    const auto* init_fn = function(mir::kGlobalInitFunction);
    ASSERT_NE(init_fn, nullptr);
    // 初期化関数が代入するのは実行済みの印と実行時の初期化子だけ
    const std::vector<std::string> expected = {mir::kGlobalInitDoneVar, "g_sum"};
    EXPECT_EQ(assigned_globals(*init_fn), expected);
}

// JSは定数だけの初期化子も初期化関数で評価するが、実行時の初期化子より先に評価して同じ値を読ませる
TEST_F(GlobalInitTest, JsEvaluatesConstantInitializersFirst) {
    mir::GlobalInitPolicy policy;
    policy.static_data = false;
    lower(load_case("forward-read"), policy);
    EXPECT_TRUE(diagnostics_.empty());

    // 静的な評価は評価順を決めるためだけに使い、コード生成へは渡さない
    for (const auto& gv : mir_->global_vars) {
        ASSERT_NE(gv, nullptr);
        EXPECT_EQ(gv->static_init, nullptr) << gv->name;
    }
    const auto* init_fn = function(mir::kGlobalInitFunction);
    ASSERT_NE(init_fn, nullptr);
    const auto names = assigned_globals(*init_fn);
    // スカラの定数（g_scalar）はJSのコード生成が宣言の初期値として出力するため、初期化関数では代入しない
    const std::vector<std::string> expected = {mir::kGlobalInitDoneVar, "g_table", "g_sum"};
    EXPECT_EQ(names, expected);
}

// SVは初期化関数を合成しない（初期値はSVのコード生成が初期化式から出力する）
TEST_F(GlobalInitTest, SvPolicySynthesizesNothing) {
    mir::GlobalInitPolicy policy;
    policy.static_data = false;
    policy.runtime_function = false;
    lower(load_case("runtime-call"), policy);
    EXPECT_TRUE(diagnostics_.empty());

    EXPECT_EQ(function(mir::kGlobalInitFunction), nullptr);
    EXPECT_EQ(global(mir::kGlobalInitDoneVar), nullptr);
    const auto* main_fn = function("main");
    ASSERT_NE(main_fn, nullptr);
    EXPECT_FALSE(calls_global_init_first(*main_fn));
    const auto* id = global("g_id");
    ASSERT_NE(id, nullptr);
    EXPECT_NE(id->init_expr, nullptr);
}

}  // namespace
