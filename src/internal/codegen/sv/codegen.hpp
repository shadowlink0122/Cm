#pragma once

#include "internal/codegen/buffered.hpp"
#include "internal/codegen/sv/codegen/tree.hpp"
#include "internal/mir/nodes.hpp"

#include <fstream>
#include <map>
#include <set>
#include <sstream>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace cm::ast {
struct Program;
}

namespace cm::codegen::sv {

/// `module NAME;` ヘッダ宣言からトップモジュール名を取得する。
/// トップレベルの本体なしModuleDecl（最初のもの）を採用し、無ければ空文字を返す
std::string extract_top_module_name(const ast::Program& program);

/// SystemVerilog（IEEE 1800-2017）の予約語かどうかを判定する
bool is_sv_reserved_word(const std::string& name);

// SystemVerilog コード生成オプション
struct SVCodeGenOptions {
    std::string outputFile = "output.sv";
    std::string sourceFile;  // 入力ソースファイル（テストベンチ生成用）
    std::string
        topModule;  // `module NAME;` 宣言由来のトップモジュール名（空ならファイル名から推定）
    bool verbose = false;      // 詳細出力
    int indentSpaces = 4;      // インデント幅
    bool emitMemfile = false;  // 配列リテラル初期値を.hexファイルとして書き出す
    bool strictLint = false;   // lint_off抑止を一切出力しない（--sv-strict-lint）
    bool keepAlwaysFF = false;  // always_ff/always_comb等を保持（--sv-always-ff。
                                // 既定はGowin EDA互換のためalways @へ置換する）
    bool warnNba = false;  // posedge関数内で代入済み状態変数の参照を警告（--sv-warn-nba）
    bool emitConstraints = false;  // #[sv::pin]属性から.cst/.tclを生成（--emit-constraints）
    std::string devicePN;          // //! sv: device: の型番（.tcl生成に使用）
    std::string deviceVersion;     // //! sv: device: の版（例: C）
    std::vector<std::string> toolOptions;  // //! sv: option: の列（set_option -<name> 1）
};

// モジュールポート情報
struct SVPort {
    enum Direction { Input, Output, InOut };
    Direction direction;
    std::string name;
    std::string sv_type;  // "logic", "logic [7:0]" 等
    int bit_width = 1;
    std::string array_suffix;  // アンパックド次元 " [0:N-1]"（配列型ポート用）
    std::string init_value;  // 出力ポートの電源投入時初期値（空なら初期化子なし）
};

// SVモジュール情報
struct SVModule {
    std::string name;
    std::vector<SVPort> ports;
    std::vector<std::string> parameters;           // localparam宣言
    std::vector<std::string> header_parameters;    // module #(parameter ...) 宣言
    std::vector<std::string> type_declarations;    // typedef enum/struct packed 宣言
    std::vector<std::string> always_ff_blocks;     // always_ff ブロック
    std::vector<std::string> always_comb_blocks;   // always_comb ブロック
    std::vector<std::string> always_latch_blocks;  // always_latch ブロック
    std::vector<std::string> assign_statements;    // assign 文
    std::vector<std::string> function_blocks;      // function automatic ブロック
    std::vector<std::string> wire_declarations;    // 内部ワイヤ宣言
    std::vector<std::string> reg_declarations;     // 内部レジスタ宣言
    std::vector<std::string> instance_blocks;      // extern struct インスタンス化文
    std::vector<std::string> initial_blocks;  // initial ブロック（シミュレーション用）
};

// SystemVerilog コードジェネレータ
class SVCodeGen : public BufferedCodeGenerator {
   public:
    explicit SVCodeGen(const SVCodeGenOptions& options = {});

    // MIRプログラムからSystemVerilogを生成
    void compile(const mir::MirProgram& program);

    // SV予約語と衝突する識別子を検査し、衝突があれば例外で停止する
    void validateReservedIdentifiers(const mir::MirProgram& program) const;
    // --sv-warn-nba: posedge関数内で代入済み状態変数の参照を警告する
    void warnNbaReadback(const mir::MirProgram& program) const;

    // 生成されたSVコードを取得
    std::string getGeneratedCode() const { return generated_code_; }
    // 生成されたテストベンチコードを取得（#[test]も//! test:も無い場合は空）
    std::string getTestbenchCode() const { return testbench_code_; }

   private:
    SVCodeGenOptions options_;
    std::string generated_code_;
    std::string testbench_code_;
    // #[sv::parameter] 付きconstの名前（幅の記号出力用）
    std::set<std::string> sv_param_names_;
    // #[test] 関数（テストベンチ生成で使用、宣言順）
    std::vector<const mir::MirFunction*> testbench_fns_;
    // プロセスのクロック信号名（テストベンチのクロック検出用）
    std::set<std::string> process_clock_names_;
    // テストベンチで使用するクロックポート名（generateTestbenchで決定）
    std::string tb_clk_name_;
    // テストベンチ生成中フラグ（#[test] からのDUT内部信号参照を dut. 階層参照へ解決）
    bool emitting_testbench_ = false;
    // テストベンチ対象モジュールのポート名 / 入力ポート名
    std::set<std::string> tb_port_names_;
    std::set<std::string> tb_input_names_;
    // モジュールスコープ信号名（内部レジスタ含む。dut. 階層参照の判定用）
    std::set<std::string> module_signal_names_;
    int indent_level_ = 0;
    std::unordered_map<std::string, int> global_string_lengths_;
    // IOインスタンス（#[input]/#[output]フィールドを持つ構造体のグローバル変数）。
    // インスタンス名 → フィールド名リスト（field_id順）。
    // フィールドはモジュールポートへ展開され、io.field アクセスはポート名へ写像される
    std::unordered_map<std::string, std::vector<std::string>> io_instance_fields_;

    // モジュール情報
    std::vector<SVModule> modules_;

    // whileループ再構成中のexitブロックIDスタック（ループ本体内からexitへの分岐をループ脱出として出力するために使用）
    std::vector<size_t> loop_exit_stack_;

    // ループを囲む名前付きブロックの名前スタック。
    // ループ脱出は break（SV-2005キーワード）ではなく
    // disable <名前>（Verilog-1995互換）で出力する。
    // 古いIcarus Verilog（v11以前）やGowin系ツールはbreak未対応のため
    std::vector<std::string> loop_name_stack_;
    int loop_name_counter_ = 0;

    // 式ツリー化 Phase 1: 単一定義テンポラリの式ツリー（関数ごとにリセット）
    std::unordered_map<mir::LocalId, SVExprPtr> temp_trees_;
    // データ構造体の定義（名前→MirStruct）。フィールドをメンバ名で出力するために使用
    std::unordered_map<std::string, const mir::MirStruct*> struct_defs_;
    // typedef enum として出力される値enumの定義（enum名→MirEnum）。type'(expr) キャスト出力の判定（SV-N8）と、enum型信号へ代入する値のメンバ名出力に使用する
    std::unordered_map<std::string, const mir::MirEnum*> enum_typedefs_;
    // モジュールレベル信号のCm宣言型（SV信号名→宣言型）。
    // MIRのローカル型はenumをintへ解決済みのため、代入先がtypedef enum型で宣言された信号かどうかはこの宣言型で判定する
    std::unordered_map<std::string, hir::TypePtr> signal_decl_types_;
    // 出力中のinitialブロックでlet宣言したローカル変数の宣言型（変数名→宣言型）。同名のモジュールレベル信号より優先して引く
    std::unordered_map<std::string, hir::TypePtr> initial_local_types_;
    // 出力中の関数でtypedef enum型の代入先として出力した左辺テキスト→enum定義（両分岐の単一代入を三項演算子へ畳む際に型名キャストを付けるために使用）
    std::unordered_map<std::string, const mir::MirEnum*> enum_assign_targets_;
    std::unordered_set<mir::LocalId> single_def_temps_;
    // 整数定数だけを代入した単一定義テンポラリの値（シフト量のマスク要否の判定に使う）
    std::unordered_map<mir::LocalId, int64_t> temp_const_values_;

    // 現在出力中の関数のループヘッダ→ラッチ一覧（DominatorTree構築は高コストのため関数ごとに1回だけ計算してキャッシュ）
    std::unordered_map<size_t, std::vector<size_t>> current_loop_latches_;

    // カウントループのfor形再構成（generate/genvar系）。合成ツールはalways内のwhileを
    // 「定数関数のみ」と拒否するため、初期値・増分が単純パターン（var=定数 … var=var±定数）の
    // ループをSVのfor文で出力する。パラメータ境界（#[sv::parameter]）のループが合成可能になる
    struct ForLoopInfo {
        std::string var;        // ループ変数のSV名
        std::string init_expr;  // 初期値式
        std::string step_expr;  // 増分の右辺式（var + 1 等）
    };
    std::unordered_map<size_t, ForLoopInfo> for_loops_;  // ヘッダブロックID→for情報
    std::set<std::pair<size_t, size_t>> suppressed_stmts_;  // for形へ吸収した(ブロックID,文index)
    void computeForLoops(const mir::MirFunction& func);

    // === 型マッピング ===
    // Cm型 → SV型文字列（packed dimension のみ）
    std::string mapType(const hir::TypePtr& type) const;
    // ビット幅を取得
    int getBitWidth(const hir::TypePtr& type) const;
    // 配列型のアンパックドディメンションサフィックスを生成
    // 例: uint[1024] → " [0:1023]", bit[8] → "" (packedとして処理済み)
    std::string getArraySuffix(const hir::TypePtr& type) const;

    // === コード出力ヘルパー ===
    void emit(const std::string& code);
    void emitLine(const std::string& code);
    void emitIndented(const std::string& code);
    void increaseIndent();
    void decreaseIndent();
    std::string indent() const;

    // === モジュール生成 ===
    void emitFileHeader();
    void emitModule(const SVModule& mod);
    void emitPortList(const std::vector<SVPort>& ports);

    // === MIR解析 ===
    // MIRからSVモジュール情報を抽出（analyze/配下の各フェーズ関数を逐次呼び出すオーケストレータ）
    void analyzeMIR(const mir::MirProgram& program);
    // 事前収集フェーズ: #[sv::parameter]名・文字列定数長・モジュールスコープ信号名をメンバへ集める（analyze/globals.cpp）
    void analyzeCollectGlobals(const mir::MirProgram& program);
    // モジュール名決定フェーズ: `module NAME;`宣言・ソースファイル名・出力ファイル名の優先順で決める（analyze/globals.cpp）
    void analyzeModuleName(SVModule& mod);
    // 事前パスフェーズ: IOインスタンス写像・インスタンス駆動信号・配列信号名を収集する（analyze/globals.cpp）
    void analyzePrepassInstances(const mir::MirProgram& program,
                                 std::set<std::string>& instance_driven_signals,
                                 std::set<std::string>& array_signal_names);
    // ポート生成フェーズ: グローバル変数からポート・localparam・内部シグナル・インスタンス化文を生成する（analyze/ports.cpp）
    void analyzeGlobalPorts(const mir::MirProgram& program, SVModule& mod,
                            const std::set<std::string>& instance_driven_signals,
                            const std::set<std::string>& array_signal_names, bool& has_clk,
                            bool& has_rst);
    // クロック解決フェーズ: 不足クロック入力ポートの補完と暗黙clk/rstの自動追加を行う（analyze/clock.cpp）
    void analyzeClockPorts(const mir::MirProgram& program, SVModule& mod, bool has_clk,
                           bool has_rst);
    // 宣言生成フェーズ: 関数解析ループ・enum/struct typedef・initialブロックを出力する（analyze/declarations.cpp）
    void analyzeDeclarations(const mir::MirProgram& program, SVModule& mod);
    // 関数からalways_ff/always_combブロックを生成
    void analyzeFunction(const mir::MirFunction& func, SVModule& mod);
    // 基本ブロックから文を生成
    std::string emitBlock(const mir::BasicBlock& block, const mir::MirFunction& func);
    // 文を生成
    std::string emitStatement(const mir::MirStatement& stmt, const mir::MirFunction& func);
    // 式（オペランド）を生成
    std::string emitOperand(const mir::MirOperand& operand, const mir::MirFunction& func,
                            int target_width = 0);
    // 右辺値を生成
    // === 式ツリー（式ツリー化 Phase 1）===
    // rvalueを式ツリーとして構築する。単一定義テンポラリの参照は記録済みのツリーを構造的にスプライスし、優先順位括弧はプリンタが構造から決定する（テキスト置換の括弧補正を不要にする）
    SVExprPtr buildRvalueTree(const mir::MirRvalue& rvalue, const mir::MirFunction& func,
                              int target_width = 0);
    SVExprPtr buildOperandTree(const mir::MirOperand& op, const mir::MirFunction& func,
                               int target_width = 0);
    // 単一定義テンポラリの記録済みツリーをスプライス用に返す（ツリー化済みテンポラリでなければnullptr）。
    // 非Atomツリーは宣言型の幅でサイズキャストし、MIRの評価幅境界を保存する（全てのスプライス箇所が共有する）
    SVExprPtr spliceTempTree(mir::LocalId local, const mir::MirFunction& func) const;
    // オペランドが[0, width)に収まる整数定数か（直接の定数、または定数だけを代入した単一定義テンポラリ）
    bool isIntConstantBelow(const mir::MirOperand& op, int width) const;

    // 関数内で1回だけ代入されるコンパイラ生成テンポラリ（_tNNN）を収集する
    void collectSingleDefTemps(const mir::MirFunction& func);

    // 組み合わせブロックの代入完全性解析（式ツリー化 Phase 3）。
    // 関数内で書き込まれるモジュールレベル信号のうち、entryから各returnまでのすべての制御パスで代入されるとは限らないものを返す（must-assignデータフロー）。
    // 空でなければラッチ推論となる
    std::vector<std::string> findIncompletelyAssignedSignals(const mir::MirFunction& func);

    std::string emitRvalue(const mir::MirRvalue& rvalue, const mir::MirFunction& func,
                           int target_width = 0);
    // Place（左辺値）を生成
    std::string emitPlace(const mir::MirPlace& place, const mir::MirFunction& func);

    // === CFG走査ベースのSV出力 ===
    // 基本ブロックを再帰的に走査してif/else等を構造化出力
    void emitBlockRecursive(const mir::MirFunction& func, size_t block_id,
                            std::set<size_t>& visited, std::ostringstream& ss,
                            size_t merge_block = SIZE_MAX);
    // ターミネータをSVに変換
    // current_block: このターミネータを持つブロックのID（ループヘッダ検出用）
    void emitTerminator(const mir::MirTerminator& term, const mir::MirFunction& func,
                        std::set<size_t>& visited, std::ostringstream& ss, size_t merge_block,
                        size_t current_block = SIZE_MAX);
    // 2つの分岐先が合流するブロックを探す
    size_t findMergeBlock(const mir::MirFunction& func, size_t then_block, size_t else_block);

    // === ターミネータ腕別ヘルパー（codegen/control.cpp） ===
    // for形再構成: ヘッダの全文が出力行を持たない単一定義テンポラリ代入のみか判定する
    bool forHeaderClean(const mir::MirFunction& func, size_t header) const;
    // for形再構成: ラッチ末尾側から増分文 var = var ± 定数 を検出する（見つかればtrue）
    bool findForStep(const mir::MirFunction& func, size_t latch, mir::LocalId& loop_var,
                     size_t& step_idx, std::string& step_rhs);
    // for形再構成: ヘッダへ入るループ外先行ブロック末尾の var = 定数（初期値）を検出する（見つかればtrue）
    bool findForInit(const mir::MirFunction& func, size_t header, size_t latch,
                     const std::vector<size_t>& latches, mir::LocalId loop_var, size_t& init_block,
                     size_t& init_idx, std::string& init_expr);
    // SwitchInt単一ターゲット腕: ループヘッダ検出とwhile/for形ループ再構成（再構成して出力した場合true）
    bool tryEmitLoop(const std::string& cond, size_t then_block, size_t else_block, bool is_negated,
                     const mir::MirFunction& func, std::set<size_t>& visited,
                     std::ostringstream& ss, size_t merge_block, size_t current_block);
    // SwitchInt単一ターゲット腕: ループ再構成を試みた後のif/else・三項演算子の出力
    void emitTermBranch(const mir::MirTerminator::SwitchIntData& sd, const std::string& cond,
                        const mir::MirFunction& func, std::set<size_t>& visited,
                        std::ostringstream& ss, size_t merge_block, size_t current_block);
    // SwitchInt複数ターゲット腕: case/casez文の出力
    void emitTermCase(const mir::MirTerminator::SwitchIntData& sd, const std::string& cond,
                      const mir::MirFunction& func, std::set<size_t>& visited,
                      std::ostringstream& ss, size_t merge_block);
    // case腕: casezのワイルドカードビット付きcase項の出力
    void emitCasezArms(const mir::MirTerminator::SwitchIntData& sd, const mir::MirFunction& func,
                       std::set<size_t>& visited, std::ostringstream& ss, size_t merge);
    // case腕: 同一遷移先ごとに値をまとめた通常case項の出力
    void emitCaseArms(const mir::MirTerminator::SwitchIntData& sd, const mir::MirFunction& func,
                      std::set<size_t>& visited, std::ostringstream& ss, size_t merge);
    // Callターミネータの引数解決用逆引きマップ（テンポラリ→Ref元Place・コピー元Place・定数）
    struct CallArgMaps {
        std::map<mir::LocalId, mir::MirPlace> ref_map;
        std::map<mir::LocalId, mir::MirPlace> copy_map;
        std::map<mir::LocalId, std::pair<mir::MirConstant, hir::TypePtr>> const_map;
    };
    // Call腕: 全ブロックを走査してRef/copy/定数の逆引きマップを構築する
    static CallArgMaps buildCallArgMaps(const mir::MirFunction& func);
    // Call腕: 呼び出し引数のテンポラリを元のPlace名・定数値・式ツリーへ解決する
    std::string resolveCallArg(const mir::MirOperand& op, const CallArgMaps& maps,
                               const mir::MirFunction& func);
    // Call腕: ノンブロッキング代入(<=)を使うかの判定（宛先のグローバル性とposedge/negedge型パラメータの規則）
    static bool useNonblockingForCall(const mir::MirFunction& func,
                                      const mir::MirTerminator::CallData& cd);
    // Call腕のディスパッチ（関数名で各出力ヘルパーへ振り分けて成功ブロックへ続行する）
    void emitTermCall(const mir::MirTerminator::CallData& cd, const mir::MirFunction& func,
                      std::set<size_t>& visited, std::ostringstream& ss, size_t merge_block);
    // Call腕: assert組み込み（即時アサーション）の出力
    void emitCallAssert(const mir::MirTerminator::CallData& cd, const CallArgMaps& maps,
                        const mir::MirFunction& func, std::ostringstream& ss);
    // Call腕: SV連接 __builtin_concat の出力
    void emitCallConcat(const mir::MirTerminator::CallData& cd, const CallArgMaps& maps,
                        const mir::MirFunction& func, bool use_nb, std::ostringstream& ss);
    // Call腕: SV複製 __builtin_replicate の出力
    void emitCallReplicate(const mir::MirTerminator::CallData& cd, const CallArgMaps& maps,
                           const mir::MirFunction& func, bool use_nb, std::ostringstream& ss);
    // Call腕: native part-select __builtin_sv_* の出力
    void emitCallPartSelect(const std::string& func_name, const mir::MirTerminator::CallData& cd,
                            const CallArgMaps& maps, const mir::MirFunction& func, bool use_nb,
                            std::ostringstream& ss);
    // Call腕: SVリダクション演算子 __builtin_reduce_* の出力
    void emitCallReduce(const std::string& func_name, const mir::MirTerminator::CallData& cd,
                        const CallArgMaps& maps, const mir::MirFunction& func, bool use_nb,
                        std::ostringstream& ss);
    // Call腕: 文字列添字 __builtin_string_charAt/byte_at の出力
    void emitCallStringCharAt(const mir::MirTerminator::CallData& cd, const CallArgMaps& maps,
                              const mir::MirFunction& func, std::ostringstream& ss);
    // Call腕: 一般関数呼び出しの出力
    void emitCallGeneric(const std::string& func_name, const mir::MirTerminator::CallData& cd,
                         const mir::MirFunction& func, std::ostringstream& ss);

    // === 配列初期値 ===
    // 配列リテラル初期値をinitialブロックとして生成
    std::string buildArrayInitial(const mir::MirGlobalVar& gv, const std::string& var_name);

    // #[sv::memfile("path.hex")] 属性からパスを取り出す（無ければ空文字列）
    static std::string getMemfilePath(const mir::MirGlobalVar& gv);

    // 配列初期値のinitial出力（memfile属性があれば $readmemh、無ければ要素代入）
    std::string buildArrayInitialOrReadmem(const mir::MirGlobalVar& gv,
                                           const std::string& var_name);

    // --emit-memfile: 配列リテラル初期値を.hexファイルとして書き出す
    void emitMemfileIfRequested(const mir::MirGlobalVar& gv, const std::string& memfile_path);

    // === 定数リテラル ===
    std::string emitConstant(const mir::MirConstant& constant, const hir::TypePtr& type,
                             int target_width = 0);

    // === typedef enum型への値の型合わせ（codegen/enum.cpp） ===
    // SVのenumは強い型付けで、整数値をenum型の変数へ代入するとiverilog/Verilatorが拒否するため、enum型の代入先へ出す値はメンバ名か型名キャストにする
    // 型がtypedef enumとして宣言される値enumならその定義を返す（それ以外はnullptr）
    const mir::MirEnum* enumTypedefOf(const hir::TypePtr& type) const;
    // enum型の定数値をSV式にする（一致するメンバがあればメンバ名、無ければ型名キャスト）
    std::string enumValueText(const mir::MirEnum& e, int64_t value) const;
    // 代入先placeのSV宣言型（モジュールレベル信号はCmの宣言型、配列添字は要素型を辿る）
    hir::TypePtr placeDeclType(const mir::MirPlace& place, const mir::MirFunction& func) const;
    // enum型の代入先へ右辺値を合わせる（定数はメンバ名、同じenum型の値はそのまま、それ以外は型名キャスト）
    std::string coerceRvalueToEnum(const mir::MirEnum& e, const mir::MirRvalue* rvalue,
                                   const std::string& rhs, const mir::MirFunction& func) const;
    // HIRの変数参照が指す変数（initialブロックのローカル変数かモジュールレベル信号）のSV宣言型（HIRの式の型は値enumをenum名付きのintへ解決済みで、initialブロックの式には型が付かないため、宣言型の判定には使えない）
    hir::TypePtr hirSignalDeclType(const hir::HirExpr& expr) const;
    // HIR式を代入先の宣言型へ合わせて出力する（宣言型がenum型ならメンバ名・型名キャストにする。initialブロック・assign文・配列初期値用）
    std::string emitHirValueFor(const hir::HirExpr& expr, const hir::TypePtr& dest_type);

    // === HIR式/文（assign文、initial block用） ===
    std::string emitHirExpr(const hir::HirExpr& expr);
    std::string emitHirStmt(const hir::HirStmt& stmt);

    // === テストベンチ自動生成 ===
    std::string generateTestbench(const SVModule& mod);
    std::string emitTestbenchStmt(const hir::HirStmt& stmt);
    // 並行アサーション（SVA）の性質式をSVA構文へ翻訳する（implies→|->・after→##N等）
    std::string translateSvaExpr(const hir::HirExpr& expr);
    // #[test]本体から巻き上げた並行アサーション（モジュールスコープのassert propertyとして出力）
    std::vector<std::string> sva_assertions_;
    // #[test] からの代入先を検証（入力ポート以外への代入をエラーにする）
    void validateTestbenchAssignTarget(const hir::HirExpr& lhs);

    // === XDC制約ファイル出力 ===
    std::string generateXDC(const mir::MirProgram& program);

    // 物理制約生成（constraints.cpp）
    struct CollectedPin {
        std::string port_name;
        std::string pin_loc;
        std::vector<std::pair<std::string, std::string>> params;
    };
    std::vector<CollectedPin> collectPins(const mir::MirProgram& program);
    std::string generateCST(const mir::MirProgram& program);
    std::string generateProjectTCL(const std::string& module_name, const std::string& sv_path,
                                   const std::string& cst_path);

    // === 非合成型チェック ===
    bool validateSynthesizableTypes(const mir::MirProgram& program);

    // === ファイル出力 ===
    void writeToFile(const std::string& content, const std::string& path);
};

// //! sv: device: / //! sv: option: ディレクティブの抽出結果
struct SvProjectDirectives {
    std::string device_pn;
    std::string device_version;
    std::vector<std::string> tool_options;
};
SvProjectDirectives parse_sv_project_directives(const std::string& source);

}  // namespace cm::codegen::sv
