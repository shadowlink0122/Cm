#pragma once

#include "base.hpp"
#include "expr.hpp"
#include "internal/mir/lowering/mono/monomorphization.hpp"
#include "stmt.hpp"

#include <algorithm>
#include <memory>
#include <numeric>
#include <string>
#include <unordered_map>
#include <vector>

namespace cm::mir {

// ============================================================
// MIR Lowering
// HIRからMIRへの変換のメインクラス
// ============================================================
class MirLowering : public MirLoweringBase {
   private:
    StmtLowering stmt_lowering;
    ExprLowering expr_lowering;
    Monomorphization monomorphizer;

    // インターフェース定義のキャッシュ
    std::unordered_map<std::string, const hir::HirInterface*> interface_defs_;
    // HIR構造体の名前引き（演算子auto-implのネスト再帰生成用）
    std::unordered_map<std::string, const hir::HirStruct*> hir_structs_by_name_;

    // ジェネリック構造体のauto_implsを保存

   public:
    MirLowering() {
        // 相互参照の設定
        stmt_lowering.set_expr_lowering(&expr_lowering);
        expr_lowering.set_stmt_lowering(&stmt_lowering);
        // impl_infoを共有
        expr_lowering.set_shared_impl_info(&impl_info);
        stmt_lowering.set_shared_impl_info(&impl_info);
        // 診断ベクタを共有（expr/stmtの報告が親のmir_diagnostics()へ集まる）
        expr_lowering.set_shared_diagnostics(&mir_diagnostics_);
        stmt_lowering.set_shared_diagnostics(&mir_diagnostics_);
    }

    // HIRプログラムをMIRに変換
    MirProgram lower(const hir::HirProgram& hir_program);

    // 高階関数呼び出し（map/filter）をクロージャ対応版に書き換え
    void rewrite_hof_calls_for_closures();

    // クロージャ情報を代入先変数に伝播（固定点まで繰り返し）
    void propagate_closure_info();

   private:
    // MIRにエラー型成果物（__error__*シンボル）が残っていないことを検査する（第3段）
    void check_error_artifacts(const MirProgram& mir_program);

    // 宣言の登録
    void register_declarations(const hir::HirProgram& hir_program);

    // HirOperatorKindをMirOperatorKindに変換
    MirOperatorKind convert_hir_operator_kind(hir::HirOperatorKind kind);

    // インターフェース定義を登録
    void register_interface(const hir::HirInterface& iface);

    // vtable生成
    void generate_vtables();

    // impl定義を登録
    void register_impl(const hir::HirImpl& impl);

    // with キーワードによる自動実装を生成
    void generate_auto_impls(const hir::HirProgram& hir_program);

    // モノモーフィゼーション後のジェネリック構造体に対する自動実装を生成

    // 組み込み演算子/メソッドの自動生成（非ジェネリック構造体用）
    void generate_builtin_eq_operator(const hir::HirStruct& st);
    void generate_builtin_lt_operator(const hir::HirStruct& st);

    // 組み込み演算子/メソッドの自動生成（モノモーフィゼーション版）

    // 構造体の比較演算子を関数呼び出しに変換するパス
    void rewrite_struct_comparison_operators();

    // 演算子の自動実装を生成（ユーザー定義インターフェース用）
    void generate_auto_operator_impl(const hir::HirStruct& st, const hir::HirInterface& iface,
                                     const hir::HirOperatorSig& op);

    // kebab-case変換ヘルパー
    std::string to_kebab_case(const std::string& name);

    // 通常の関数をlowering
    void lower_functions(const hir::HirProgram& hir_program);

    // impl内のメソッドをlowering
    void lower_impl_methods(const hir::HirProgram& hir_program);

    // モノモーフィゼーションを実行
    void perform_monomorphization();

    // 関数のlowering（is_top_levelはトップレベルの関数宣言か。implのメソッドと区別し、入口の関数の判定に使う）
    std::unique_ptr<MirFunction> lower_function(const hir::HirFunction& func,
                                                bool is_top_level = false);

    // 演算子実装のlowering
    std::unique_ptr<MirFunction> lower_operator(
        const hir::HirOperatorImpl& op_impl, const std::string& type_name,
        const std::vector<hir::HirGenericParam>& generic_params);

    // impl内のメソッドをlowering
    void lower_impl(const hir::HirImpl& impl);

    // デストラクタ呼び出しを挿入
    void emit_destructors(LoweringContext& ctx);

    // 関数末尾へ到達する暗黙return（return漏れ経路）で戻り値ローカルへ戻り型のゼロ値を格納する（関数版と演算子版で共有）
    void emit_falloff_return_value(LoweringContext& ctx, const hir::TypePtr& resolved_return_type);

    // 集約の破棄グルー（実装はdrop/synth.cpp）
    // 内包値の破棄が必要な非総称構造体・タグ付きenumを破棄対象型へ登録する（関数のloweringより前に実行する）
    void register_drop_glue_types();
    // 破棄グルー関数（<型>__dtor）を合成し、明示dtorの本体の後へフィールドの破棄を連結する（モノモーフィゼーションより前に実行する）
    void synthesize_drop_glue();
    // 破棄判定・グルー合成用のコンテキストへ定義表と破棄対象型を設定する
    void setup_drop_context(LoweringContext& ctx);

    // 破棄グルーを合成する構造体（明示dtorなし）・明示dtorへフィールド破棄を連結する構造体・タグ付きenum
    std::vector<std::string> drop_glue_structs_;
    std::vector<std::string> drop_chain_structs_;
    std::vector<std::string> drop_glue_enums_;

    // グローバル変数の実行時の初期化（実装は global/runtime.cpp）
    // 入口の関数（出力先の入口と#[test]関数）なら、本体の前に初期化関数（kGlobalInitFunction）の呼び出しを置く
    void emit_global_init_call(const hir::HirFunction& func, LoweringContext& ctx,
                               bool is_top_level);
    // 実行時にしか決まらない初期化子を宣言順に評価する初期化関数を合成する（入口の関数が無い出力先では位置付きのエラーを報告する）
    void synthesize_global_init_function();
    // synthesize_global_init_functionの本体（初期化関数の生成と、入口の関数が無いときの診断）
    void build_global_init_function();
    // 1つのグローバル変数の初期化子を評価して格納する（中の値からインターフェースへの変換は静的領域へ複製する）
    void emit_global_initializer(LoweringContext& ctx, const MirGlobalVar& gv);
    // emit_global_initializerの本体（初期化子の評価と格納）
    void emit_global_initializer_body(LoweringContext& ctx, const MirGlobalVar& gv);
    // 出力先の入口の関数（GlobalInitPolicy::entry_function）をloweringしたか
    bool global_init_entry_found_ = false;
};

}  // namespace cm::mir
