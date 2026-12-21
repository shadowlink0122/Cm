#pragma once

#include "base.hpp"
#include "expr.hpp"

namespace cm::mir {

// 前方宣言
class ExprLowering;

// ============================================================
// 文のLowering
// HIRの各種文をMIRに変換
// ============================================================
class StmtLowering : public MirLoweringBase {
   private:
    ExprLowering* expr_lowering;

   public:
    void set_expr_lowering(ExprLowering* el) { expr_lowering = el; }

    // 文のlowering
    void lower_statement(const hir::HirStmt& stmt, LoweringContext& ctx);

    // 関数退出時のクリーンアップ（全スコープのdefer展開→全デストラクタ呼び出し）を生成する。
    // return文と?演算子の早期return経路が同じ順序（defer→dtor→return）を共有する（実装はstmt/scope.cpp）
    void emit_function_exit_cleanup(LoweringContext& ctx);

   private:
    // let文のlowering
    void lower_let(const hir::HirLet& let, LoweringContext& ctx);
    // let文の初期化を下げる（宣言した名前をスコープへ登録する前に呼び、変数自身はlocalで直接参照する）
    void lower_let_init(const hir::HirLet& let, LocalId local, const hir::TypePtr& actual_type,
                        bool owns_value, LoweringContext& ctx);

    // 代入文のlowering
    void lower_assign(const hir::HirAssign& assign, LoweringContext& ctx);

    // return文のlowering
    void lower_return(const hir::HirReturn& ret, LoweringContext& ctx);

    // if文のlowering
    void lower_if(const hir::HirIf& if_stmt, LoweringContext& ctx);

    // while文のlowering
    void lower_while(const hir::HirWhile& while_stmt, LoweringContext& ctx);

    // for文のlowering
    void lower_for(const hir::HirFor& for_stmt, LoweringContext& ctx);

    // loop文のlowering
    void lower_loop(const hir::HirLoop& loop_stmt, LoweringContext& ctx);

    // switch文のlowering
    void lower_switch(const hir::HirSwitch& switch_stmt, LoweringContext& ctx);

    // defer文のlowering
    void lower_defer(const hir::HirDefer& defer_stmt, LoweringContext& ctx);

    // ブロック文のlowering
    void lower_block(const hir::HirBlock& block, LoweringContext& ctx);

    // スコープ終了時のデストラクタ呼び出しを生成
    void emit_scope_destructors(LoweringContext& ctx);

    // 指定したデストラクタ変数列の呼び出しを生成（break/continueのスコープ横断脱出用。実装はstmt/scope.cpp）
    void emit_destructor_calls(const std::vector<std::pair<LocalId, std::string>>& vars,
                               LoweringContext& ctx);

    // 文列を独立したdeferスコープ境界で下げる（if/matchアーム・switch case・ループ本体共通。退出時にdefer逆順→デストラクタの順で発火し、lower_blockと同一規約にする）
    void lower_scoped_stmts(const std::vector<hir::HirStmtPtr>& stmts, LoweringContext& ctx);

    // 現在のスコープを閉じる（defer逆順→デストラクタの順で後始末を発行してからpopする。lower_scoped_stmtsとfor文全体のスコープで共有する）
    void close_scope(LoweringContext& ctx);

    // 文単位一時オブジェクトのトラッキング開始/終了（C12 dropパス、実装はstmt/temp_drop.cpp）。
    // dtor_onlyは条件式・return値・switch判別式用で、dtor持ち構造体の右辺値一時だけを扱う
    void begin_stmt_temp_scope(LoweringContext& ctx, bool dtor_only = false);
    void end_stmt_temp_scope(LoweringContext& ctx, bool was_active);

    // インラインアセンブリのlowering（spanは解決できないオペランド・定数の診断位置）
    void lower_asm(const hir::HirAsm& asm_stmt, const Span& span, LoweringContext& ctx);

    // must {} ブロックのlowering
    void lower_must_block(const hir::HirMustBlock& must_block, LoweringContext& ctx);
};

}  // namespace cm::mir