// MIR lowering - スコープ後始末（defer登録・デストラクタ呼び出し・mustブロック）

#include "internal/base/debug.hpp"
#include "internal/mir/lowering/drop/glue.hpp"
#include "internal/mir/lowering/iface/ownership.hpp"
#include "internal/mir/lowering/stmt.hpp"
#include "internal/mir/passes/scalar/const_eval.hpp"

#include <cinttypes>
#include <functional>
#include <memory>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace cm::mir {

// defer文のlowering
void StmtLowering::lower_defer(const hir::HirDefer& defer_stmt, LoweringContext& ctx) {
    // defer文を現在のスコープに登録
    // defer文は、スコープ終了時に逆順で実行される
    if (defer_stmt.body) {
        ctx.add_defer(defer_stmt.body.get());
    }
}

// スコープ終了時のデストラクタ呼び出しを生成
void StmtLowering::emit_scope_destructors(LoweringContext& ctx) {
    emit_destructor_calls(ctx.get_current_scope_destructor_vars(), ctx);
}

// 関数退出時のクリーンアップ（全スコープのdefer展開→全デストラクタ呼び出し）を生成する。
// return文と?演算子の早期return経路で共有し、どちらの退出でもdefer→dtor→returnの順序を保証する
void StmtLowering::emit_function_exit_cleanup(LoweringContext& ctx) {
    // defer本体内の?演算子が再びクリーンアップを展開すると無限再帰になるため、展開中は発行しない
    if (ctx.in_exit_cleanup) {
        return;
    }
    ctx.in_exit_cleanup = true;
    // 有効な全スコープのdefer文を内側から外側の順に実行する（分岐・ブロック内からの早期returnでも外側スコープのdeferを発火させる）
    for (const auto* defer_stmt : ctx.get_all_defer_stmts()) {
        lower_statement(*defer_stmt, ctx);
    }
    // デストラクタを呼び出す（逆順。マングル名フォールバック付きの共通実装を使う）
    emit_destructor_calls(ctx.get_all_destructor_vars(), ctx);
    ctx.in_exit_cleanup = false;
}

// 指定したデストラクタ変数列の呼び出しを生成（break/continueのスコープ横断脱出用）
void StmtLowering::emit_destructor_calls(const std::vector<std::pair<LocalId, std::string>>& vars,
                                         LoweringContext& ctx) {
    // 登録名の解決とself参照渡しの呼び出し（固定長配列は要素の破棄ループ）は破棄グルーの共通実装へ委ねる
    for (const auto& [local_id, type_name] : vars) {
        // インターフェース値が所有するboxは所有フラグを確かめてから破棄する
        if (iface::emit_scope_drop(ctx, local_id)) {
            continue;
        }
        drop::emit_drop_registered(ctx, local_id, type_name);
    }
}

// must {} ブロックのlowering（最適化禁止）
void StmtLowering::lower_must_block(const hir::HirMustBlock& must_block, LoweringContext& ctx) {
    debug_msg("mir_must", "[MIR] lower_must_block");

    // mustブロック開始：最適化禁止フラグをON
    ctx.in_must_block = true;

    // mustブロック内の各文を独立スコープで下げる（型検査器と同じブロック境界。内側の宣言が外側の同名変数の名前解決を乗っ取らないようにする）
    lower_scoped_stmts(must_block.body, ctx);

    // mustブロック終了：最適化禁止フラグをOFF
    ctx.in_must_block = false;
}

}  // namespace cm::mir
