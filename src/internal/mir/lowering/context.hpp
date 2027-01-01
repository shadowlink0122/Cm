#pragma once

#include "internal/base/debug.hpp"
#include "internal/hir/nodes.hpp"
#include "internal/mir/lowering/iface/state.hpp"
#include "internal/mir/nodes.hpp"
#include "internal/syntax/ast/typedef.hpp"

#include <algorithm>
#include <optional>
#include <stack>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace cm::mir {

// ============================================================
// ループコンテキスト
// break/continue先のブロックを管理
// ============================================================
struct LoopContext {
    BlockId header;      // ループヘッダ（whileループのcontinue先）
    BlockId exit;        // ループ出口（break先）
    BlockId update;      // forループの更新ブロック（forループのcontinue先）
    LocalId update_var;  // for文の更新変数（オプション）
    // ループ進入時のスコープ深さ（push_loopが記録）。break/continueはこの深さ以降のスコープ（ループ本体と内側の分岐・ブロック）のdefer/デストラクタを発火してから脱出する
    size_t scope_depth = 0;

    // whileループ用コンストラクタ（continueはヘッダへ）
    LoopContext(BlockId h, BlockId e)
        : header(h), exit(e), update(h), update_var(static_cast<LocalId>(-1)) {}

    // forループ用コンストラクタ（continueは更新ブロックへ）
    LoopContext(BlockId h, BlockId e, BlockId upd)
        : header(h), exit(e), update(upd), update_var(static_cast<LocalId>(-1)) {}
};

// ============================================================
// Lowering コンテキスト
// 関数のlowering中の状態を管理
// ============================================================
class LoweringContext {
   public:
    MirFunction* func;                   // 現在lowering中の関数
    BlockId current_block = 0;           // 現在のブロック
    LocalId next_temp_id = 1000;         // 次の一時変数ID
    std::stack<LoopContext> loop_stack;  // ループコンテキストのスタック

    // 変数スコープ管理（変数名 → LocalId）
    std::vector<std::unordered_map<std::string, LocalId>> scopes;

    // defer文管理（スコープごとのdefer文のスタック）
    std::vector<std::vector<const hir::HirStmt*>> defer_stacks;

    // デストラクタを持つ変数の追跡（スコープごと）
    std::vector<std::vector<std::pair<LocalId, std::string>>> destructor_vars;

    // 所有しないビュー（場所式のmatch対象の複製・ポインタ先のペイロード束縛）→ 実体の場所。
    // ビューからmoveで取り出したときは実体側をゼロ値へ戻し、実体の所有者による二重破棄を防ぐ（drop/glue.cpp）
    std::unordered_map<LocalId, MirPlace> borrowed_sources;

    // デストラクタを持つ型のセット
    std::unordered_set<std::string> types_with_destructor;

    // enum値のキャッシュ - 親クラスから参照
    const std::unordered_map<std::string, std::unordered_map<std::string, int64_t>>* enum_defs =
        nullptr;

    // typedef定義へのポインタ - 親クラスから参照
    const std::unordered_map<std::string, hir::TypePtr>* typedef_defs = nullptr;

    // 構造体定義へのポインタ - 親クラスから参照
    const std::unordered_map<std::string, const hir::HirStruct*>* struct_defs = nullptr;

    // インターフェース名のセット - 親クラスから参照
    const std::unordered_set<std::string>* interface_names = nullptr;
    // HIR関数定義（デフォルト引数補完用）
    const std::unordered_map<std::string, const hir::HirFunction*>* hir_func_defs = nullptr;
    // インターフェイスメソッドの戻り値型（マングル名`Iface__method`→戻り値型）- 親クラスから参照（B7: 補間ミニパイプラインはimplの具象名しか引けず動的ディスパッチ呼び出しの戻り値型が解決できないため、HIRのインターフェイス宣言からシードする）
    const std::unordered_map<std::string, hir::TypePtr>* interface_method_returns = nullptr;

    // Tagged Union名のセット - 親クラスから参照
    const std::unordered_set<std::string>* tagged_union_names = nullptr;
    // ペイロード付きenum（タグ付きユニオン）のMIR定義一覧（layout_size/layout_alignのペイロードサイズ計算用）
    const std::vector<MirEnumPtr>* mir_enums = nullptr;

    // グローバルconst変数の値 - 親クラスから参照
    const std::unordered_map<std::string, MirConstant>* global_const_values = nullptr;

    // must{}ブロック内かどうか（最適化禁止フラグ）
    bool in_must_block = false;

    // lowering中の文の位置。位置を持たずに追加したMIRの文・終端命令へ写し、MIR段階の診断が元の文を指せるようにする
    Span current_span{};

    // グローバル変数の初期化子のlowering中か。値からインターフェースへの変換の複製先を静的領域にする（初期化子は1度だけ評価される）
    bool in_global_initializer = false;

    // 関数退出クリーンアップ（defer展開・dtor呼び出し）の生成中フラグ（defer本体内の?演算子による再帰展開を防ぐ）
    bool in_exit_cleanup = false;

    // ============================================================
    // 文単位一時オブジェクトのトラッキング（C12 dropパス）
    // コンパイラが生成する無名文字列一時（concat・型変換の結果）を文ごとに記録し、
    // 文の評価完了後にエスケープしなかったものをcm_string_freeで解放する
    // ============================================================
    struct StmtTempScope {
        // 単純文（let/assign/式文）と条件式・return値・switch判別式のlowering中のみtrue
        bool active = false;
        // 条件式・return値・switch判別式のトラッキング中はtrue。dtor持ち構造体の一時だけを扱い、文字列・スライス一時は従来どおり登録しない
        bool dtor_only = false;
        BlockId start_block = 0;  // 文開始時のカレントブロック（スキャン起点）
        size_t start_stmt_index = 0;  // 文開始時のstart_block内statement数
        size_t start_block_count = 0;  // 文開始時のブロック総数（以降のブロックが対象）
        std::vector<LocalId> string_temps;  // 文中で新規確保された文字列一時
        std::vector<LocalId> slice_temps;  // 文中で新規確保されたスライス一時（map/filter結果）
        // 文中で生成されたdtor持ち構造体の右辺値一時（ローカル, dtor登録名）。文末で生成の逆順に破棄する
        std::vector<std::pair<LocalId, std::string>> dtor_temps;
        // 関数退出クリーンアップ（defer展開）の生成中に開始したスコープか
        bool begun_in_exit_cleanup = false;
    };
    StmtTempScope stmt_temp_scope;

    // 条件付き実行の腕（三項演算子・短絡評価の右辺）の内側では文スコープへ一時を登録しない。
    // 文末尾の解放地点で未初期化ポインタをfreeする危険があるため、深度>0の間は文スコープ登録を抑止する
    int conditional_expr_depth = 0;

    // 条件腕の一時スコープ（C12）。
    // 腕内で確保され腕内で完結する一時は、腕ブロック内（mergeへの分岐前）で解放する。
    // 腕の結果値は result = copy(値) のUseエスケープとして自然に保護される
    struct ArmTempScope {
        BlockId start_block = 0;
        size_t start_stmt_index = 0;
        size_t start_block_count = 0;
        std::vector<LocalId> string_temps;
        std::vector<LocalId> slice_temps;
        std::vector<std::pair<LocalId, std::string>> dtor_temps;
        bool begun_in_exit_cleanup = false;
    };
    std::vector<ArmTempScope> arm_temp_scopes;

    // 文字列一時を現在のスコープへ登録する（腕スコープ内なら最内の腕、そうでなければ文スコープ）
    void note_string_temp(LocalId id) {
        if (!stmt_temp_scope.active || stmt_temp_scope.dtor_only) {
            return;
        }
        if (!arm_temp_scopes.empty()) {
            arm_temp_scopes.back().string_temps.push_back(id);
            return;
        }
        if (conditional_expr_depth == 0) {
            stmt_temp_scope.string_temps.push_back(id);
        }
    }

    // スライス一時（データ所有権を持つ新規確保スライス）を現在のスコープへ登録する
    void note_slice_temp(LocalId id) {
        if (!stmt_temp_scope.active || stmt_temp_scope.dtor_only) {
            return;
        }
        if (!arm_temp_scopes.empty()) {
            arm_temp_scopes.back().slice_temps.push_back(id);
            return;
        }
        if (conditional_expr_depth == 0) {
            stmt_temp_scope.slice_temps.push_back(id);
        }
    }

    // dtor持ち構造体の右辺値一時（メソッドのレシーバ・捨てられる式文の値等）を現在のスコープへ登録する。
    // ?演算子の早期return経路で展開するdefer内の一時は、その経路の外で開始したスコープへ登録すると通常経路の文末で未初期化のまま破棄されるため登録しない
    void note_dtor_temp(LocalId id, const std::string& dtor_type_name) {
        if (!stmt_temp_scope.active) {
            return;
        }
        if (!arm_temp_scopes.empty()) {
            auto& arm = arm_temp_scopes.back();
            if (!in_exit_cleanup || arm.begun_in_exit_cleanup) {
                arm.dtor_temps.emplace_back(id, dtor_type_name);
            }
            return;
        }
        if (conditional_expr_depth == 0 &&
            (!in_exit_cleanup || stmt_temp_scope.begun_in_exit_cleanup)) {
            stmt_temp_scope.dtor_temps.emplace_back(id, dtor_type_name);
        }
    }

    // const変数の値のキャッシュ
    std::unordered_map<std::string, MirConstant> const_values;

    // const_values のうち、値がジェネリック関数の型引数に依存する定数の名前（__sizeof__(T) から求めた値など）。
    // ジェネリック関数の原本での値は暫定値で、特殊化ごとの値へ置き換わるのは文の中の定数だけなので、__asm__ の即値には使えない（lower_asm が診断する）
    std::unordered_set<std::string> type_dependent_consts;

    // enumペイロードキャッシュ（Tagged Union用）
    std::optional<LocalId> last_enum_payload_local;

    // ジェネリック型パラメータのマッピング（T → 具体型）
    std::unordered_map<std::string, hir::TypePtr> type_param_map;

    // lowering中の総称関数・総称implメソッド・総称演算子implの型パラメータ名（非総称関数では空）
    std::unordered_set<std::string> generic_param_names;

    // 型が未置換の総称型パラメータそのもの（T。T*やVector<T>は含まない）か
    bool is_generic_param_type(const hir::TypePtr& type) const {
        return type && type->type_args.empty() && !type->element_type &&
               (type->kind == hir::TypeKind::Generic || type->kind == hir::TypeKind::Struct) &&
               generic_param_names.count(type->name) > 0;
    }

    // インターフェース値が所有するbox（値upcastでヒープへ実体化したペイロード）の追跡（iface/ownership.cpp）
    iface::BoxOwnershipState iface_boxes;

    // コンストラクタ
    explicit LoweringContext(MirFunction* f) : func(f) { push_scope(); }

    // ブロック管理
    BlockId new_block();
    void switch_to_block(BlockId block) { current_block = block; }
    BasicBlock* get_current_block() { return func->get_block(current_block); }

    // ローカル変数管理
    LocalId new_local(const std::string& name, hir::TypePtr type, bool is_mutable = true,
                      bool is_user = true, bool is_static = false, bool is_global = false);
    LocalId new_temp(hir::TypePtr type);

    // 文・ターミネータ管理
    void push_statement(MirStatementPtr stmt);
    void set_terminator(MirTerminatorPtr term);

    // ループコンテキスト管理
    void push_loop(BlockId header, BlockId exit) {
        loop_stack.emplace(header, exit);
        loop_stack.top().scope_depth = defer_stacks.size();
    }
    void push_loop(BlockId header, BlockId exit, BlockId continue_target);
    void pop_loop();
    LoopContext* current_loop() { return loop_stack.empty() ? nullptr : &loop_stack.top(); }

    // enum値を取得
    std::optional<int64_t> get_enum_value(const std::string& enum_name,
                                          const std::string& member_name);

    // スコープ管理
    void push_scope();
    void pop_scope();

    // defer文管理
    void add_defer(const hir::HirStmt* stmt);
    std::vector<const hir::HirStmt*> get_defer_stmts();
    // 指定深さ以降の全スコープのdefer文を内側から外側の順（各スコープ内は逆順）で取得する（break/continueのループ脱出用）
    std::vector<const hir::HirStmt*> get_defer_stmts_from(size_t depth);
    // 有効な全スコープのdefer文を内側から外側の順で取得する（return用）
    std::vector<const hir::HirStmt*> get_all_defer_stmts();

    // デストラクタ変数管理
    void register_destructor_var(LocalId id, const std::string& type_name);
    // move済み変数のデストラクタ登録を全スコープから解除する（moved-outの二重解放防止）
    void unregister_destructor_var(LocalId id);
    std::vector<std::pair<LocalId, std::string>> get_all_destructor_vars();
    std::vector<std::pair<LocalId, std::string>> get_current_scope_destructor_vars();
    // 指定深さ以降の全スコープのデストラクタ変数を内側から外側の順で取得する（break/continueのループ脱出用）
    std::vector<std::pair<LocalId, std::string>> get_destructor_vars_from(size_t depth);

    // デストラクタ型管理
    bool has_destructor(const std::string& type_name) const;
    void register_type_with_destructor(const std::string& type_name) {
        types_with_destructor.insert(type_name);
    }
    const std::unordered_set<std::string>& get_types_with_destructor() const {
        return types_with_destructor;
    }

    // 型パラメータ解決
    hir::TypePtr resolve_type_param(const std::string& param_name) const;
    int64_t calculate_type_size(const hir::TypePtr& type) const;

    // 変数管理
    void register_variable(const std::string& name, LocalId id);
    std::optional<LocalId> resolve_variable(const std::string& name);

    // const変数管理
    void register_const_value(const std::string& name, const MirConstant& value);
    std::optional<MirConstant> get_const_value(const std::string& name);

    // 構造体フィールド管理
    std::optional<FieldId> get_field_index(const std::string& struct_name,
                                           const std::string& field_name);

    // typedefとenumを解決（必要に応じて再帰的に）
    hir::TypePtr resolve_typedef(const hir::TypePtr& type);

    // 解決済みのスカラ・文字列型のゼロ値を型付き定数で返す（整数・浮動小数・bool・char・文字列・ポインタ・関数ポインタ）。
    // 初期化子なしのlet宣言と関数末尾の暗黙returnが共有する正準表で、構造体・ユニオン・配列等の集約型と未知の型はnulloptを返す
    static std::optional<MirConstant> zero_constant_for(const hir::TypePtr& resolved_type);

    // 単相化で確定した型のゼロ値を型付き定数で返す（初期化子なしのTのローカルと暗黙returnのT戻りが共有する）。
    // 置換後の型に残るtypedef別名は実体の型へ、値enumはintへ解決してからzero_constant_forを引くため、typedef_defsとmir_enumsを設定したコンテキストで呼ぶ
    std::optional<MirConstant> zero_constant_for_specialized(const hir::TypePtr& type);

    // 浮動小数が絡む数値文脈の暗黙変換Castを挿入する（B2/Z5）。整数→浮動小数（sitofp/uitofp相当）・
    // float/double幅違い（fpext/fptrunc相当）・浮動小数→整数（fptosi/fptoui相当）を宛先型へ揃える。変換不要ならvalueをそのまま返す
    LocalId coerce_numeric_context(LocalId value, const hir::TypePtr& target_type);

    // 宛先型がスライスで値が固定長配列の場合、cm_array_to_sliceでヒープスライスへ実体化した一時を返す（Y5）。
    // 該当しない場合はvalueをそのまま返す。変換はヒープコピーであり、呼び出し先での変異は元配列へ反映されない
    LocalId coerce_fixed_array_to_slice(LocalId value, const hir::TypePtr& dest_type);

    // 固定長配列のplace（変数・deref先・return値等）をcm_array_to_sliceでヒープスライスへ実体化する正準ヘルパ。
    // src_array_typeは固定長配列型（サイズ・要素ストライドの真実）、destを渡すとそこへ格納し、省略時はslice_typeの一時を確保して返す。
    // elem_hintは空配列リテラル等でsrc_array_typeのelement_typeが無い場合のストライド計算用フォールバック。
    // 検査は行わない（呼び出し側が固定長配列→スライスであることを確認してから呼ぶ。ゲート付きはcoerce_fixed_array_to_slice）
    LocalId materialize_array_to_slice(const MirPlace& src, const hir::TypePtr& src_array_type,
                                       const hir::TypePtr& slice_type,
                                       std::optional<MirPlace> dest = std::nullopt,
                                       const hir::TypePtr& elem_hint = nullptr);

    // 宛先型がユニオンで値が変種型の場合、タグ+ペイロードを書き込むユニオン構築Castを経由した一時を返す（Y1〜Y3）。
    // 該当しない（宛先が非ユニオン・値が既にユニオン）場合はvalueをそのまま返す。
    // 値消費サイト（return・構造体リテラルフィールド・push引数・スライスリテラル要素等）はこのヘルパを通し、タグ未構築のペイロード直書きを防ぐ
    LocalId coerce_to_union(LocalId value, const hir::TypePtr& dest_type);

    // 暗黙変換の統一ドライバ（変換統一ドライバ第1段）: 値消費サイトを「値を作る→coerce_to_expected→格納」の1形へ集約する。
    // 宛先がユニオンの場合は変種を解決し、必要なら値を変種型へ再帰的にcoerce（固定長配列→スライス変種・唯一の数値変種への正規化）してからwrapする。
    // 非ユニオンはnumeric→固定長配列→スライスの順で既存ヘルパを連鎖する。変換不要ならvalueをそのまま返す
    LocalId coerce_to_expected(LocalId value, const hir::TypePtr& expected);

    // 値型value_typeを宛先型expectedへ合わせるときにcoerce_to_expectedが変換を挿入するかを、同じ分類表で判定する。
    // moveエイリアスのように「変換が不要な場合に限り新しいローカルへの格納を省く」経路の可否判定に使う
    bool needs_implicit_conversion(const hir::TypePtr& value_type, const hir::TypePtr& expected);

    // LLVMのDataLayout（自然アライメント）と一致する型サイズ/アライメントを計算する
    // スライスのblob要素サイズ算出用（calculate_type_sizeは見積もりでありレイアウト非互換）
    int64_t layout_size(const hir::TypePtr& type) const;
    // タグ付きユニオン型名（__TaggedUnion_接頭辞・enum名・特殊化名）に対応するMIR enum定義を引く（なければnullptr）
    const MirEnum* find_tagged_enum(const std::string& raw_name) const;
    int64_t layout_align(const hir::TypePtr& type) const;
};

// 腕の値の所有権判定結果（C12三項結果一時）。
// 腕の値がその腕で登録されたfresh一時で、唯一のエスケープ先が結果ローカルの場合に所有権が結果へ移動する
enum class ArmValueOwnership { None, String, Slice };

// 条件腕の一時スコープの開始/終了（C12。実装はstmt/temp_drop.cpp）。
// beginは文スコープがアクティブなときだけ腕スコープを積み、積んだかどうかを返す。
// endはbeginの戻り値を受け取り、積んだ場合のみ腕範囲をエスケープ解析して非エスケープ一時を腕内で解放する。
// 腕の終端（mergeへの分岐）を設定する前に呼ぶこと
bool begin_arm_temp_scope(LoweringContext& ctx);
void end_arm_temp_scope(LoweringContext& ctx, bool pushed);

// 所有権判定付きの腕スコープ終了（三項演算子用）。
// arm_valueが腕内登録のfresh一時で、腕内での使用が読み取り・非保持呼び出しと
// result_localへのUseコピー1回だけの場合、所有権がresultへ移動したとみなし種別を返す
ArmValueOwnership end_arm_temp_scope(LoweringContext& ctx, bool pushed, LocalId arm_value,
                                     LocalId result_local);

// 型がdtor持ち構造体なら、そのdtor登録名（総称構造体は関数名ドメインの正準接頭辞）を返す（実装はstmt/temp_drop.cpp）
std::optional<std::string> struct_dtor_name(LoweringContext& ctx, const hir::TypePtr& type);

// 呼び出し先が非総称の名前付き関数・メソッドならそのHIR定義を返す（実装はstmt/temp_drop.cpp）。
// 総称関数・総称implのメソッド・間接呼び出し・HIR定義を引けない呼び出し先はnullptr
const hir::HirFunction* non_generic_named_callee(LoweringContext& ctx, const hir::HirCall& call);

// 式が文末で破棄すべき右辺値一時（非総称の関数・メソッドがdtor持ち構造体を値で返す呼び出し）なら、そのdtor登録名を返す（実装はstmt/temp_drop.cpp）。
// 総称関数・総称implのメソッドは格納中の値の浅いコピーを返し得る（型検査の暗黙コピー診断が及ばない）ため対象外とし、従来どおり破棄しない
std::optional<std::string> owned_call_temp_dtor_name(LoweringContext& ctx,
                                                     const hir::HirExpr& expr);

// 型の値が、取り出し元の一時の資源を共有し得ない値か（スカラ・値enum・それらだけを含む構造体と固定長配列）。
// ポインタ・文字列・スライス・dtor持ち構造体など一時の破棄後に無効になり得る値はfalse（実装はstmt/temp_drop.cpp）
bool is_plain_value_type(LoweringContext& ctx, const hir::TypePtr& type);

}  // namespace cm::mir