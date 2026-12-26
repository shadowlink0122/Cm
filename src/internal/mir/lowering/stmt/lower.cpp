// MIR lowering - 文のディスパッチ（HirStmt variantを各lower_*へ振り分け）

#include "internal/base/debug.hpp"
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

// 文のlowering（variant dispatch）
void StmtLowering::lower_statement(const hir::HirStmt& stmt, LoweringContext& ctx) {
    // 文の位置をlowering中の位置にし、文の終わりで外側の文の位置へ戻す（MIRの文・終端命令の位置になる）
    struct SpanScope {
        LoweringContext& ctx;
        Span saved;
        SpanScope(LoweringContext& c, Span s) : ctx(c), saved(c.current_span) {
            if (!s.is_empty()) {
                ctx.current_span = s;
            }
        }
        ~SpanScope() { ctx.current_span = saved; }
        SpanScope(const SpanScope&) = delete;
        SpanScope& operator=(const SpanScope&) = delete;
    } span_scope(ctx, stmt.span);

    // variant訪問用のvisitor
    std::visit(
        [&](const auto& stmt_ptr) {
            using T = std::decay_t<decltype(stmt_ptr)>;

            if constexpr (std::is_same_v<T, std::unique_ptr<hir::HirLet>>) {
                // 文単位一時のdropパス（C12）: 単純文の前後でトラッキングし、
                // エスケープしなかったコンパイラ生成文字列一時を文末で解放する
                bool was_active = ctx.stmt_temp_scope.active;
                begin_stmt_temp_scope(ctx);
                lower_let(*stmt_ptr, ctx);
                end_stmt_temp_scope(ctx, was_active);
            } else if constexpr (std::is_same_v<T, std::unique_ptr<hir::HirAssign>>) {
                bool was_active = ctx.stmt_temp_scope.active;
                begin_stmt_temp_scope(ctx);
                lower_assign(*stmt_ptr, ctx);
                end_stmt_temp_scope(ctx, was_active);
            } else if constexpr (std::is_same_v<T, std::unique_ptr<hir::HirReturn>>) {
                lower_return(*stmt_ptr, ctx);
            } else if constexpr (std::is_same_v<T, std::unique_ptr<hir::HirIf>>) {
                lower_if(*stmt_ptr, ctx);
            } else if constexpr (std::is_same_v<T, std::unique_ptr<hir::HirWhile>>) {
                lower_while(*stmt_ptr, ctx);
            } else if constexpr (std::is_same_v<T, std::unique_ptr<hir::HirFor>>) {
                lower_for(*stmt_ptr, ctx);
            } else if constexpr (std::is_same_v<T, std::unique_ptr<hir::HirLoop>>) {
                lower_loop(*stmt_ptr, ctx);
            } else if constexpr (std::is_same_v<T, std::unique_ptr<hir::HirSwitch>>) {
                lower_switch(*stmt_ptr, ctx);
            } else if constexpr (std::is_same_v<T, std::unique_ptr<hir::HirBlock>>) {
                lower_block(*stmt_ptr, ctx);
            } else if constexpr (std::is_same_v<T, std::unique_ptr<hir::HirBreak>>) {
                // break文の処理
                if (auto* loop = ctx.current_loop()) {
                    const BlockId exit_block = loop->exit;
                    const size_t depth = loop->scope_depth;
                    // ループ本体内で有効な全スコープ（分岐・ブロック含む）のdefer文を内側から実行してからbreak
                    auto defers = ctx.get_defer_stmts_from(depth);
                    for (const auto* defer_stmt : defers) {
                        lower_statement(*defer_stmt, ctx);
                    }
                    // 同範囲のスコープのデストラクタを実行してから脱出する（C13）
                    emit_destructor_calls(ctx.get_destructor_vars_from(depth), ctx);
                    auto term = MirTerminator::goto_block(exit_block);
                    ctx.set_terminator(std::move(term));
                    ctx.switch_to_block(ctx.new_block());
                }
            } else if constexpr (std::is_same_v<T, std::unique_ptr<hir::HirContinue>>) {
                // continue文の処理
                if (auto* loop = ctx.current_loop()) {
                    const BlockId update_block = loop->update;
                    const size_t depth = loop->scope_depth;
                    // ループ本体内で有効な全スコープ（分岐・ブロック含む）のdefer文を内側から実行してからcontinue
                    auto defers = ctx.get_defer_stmts_from(depth);
                    for (const auto* defer_stmt : defers) {
                        lower_statement(*defer_stmt, ctx);
                    }
                    // 同範囲のスコープのデストラクタを実行してから次の周期へ進む（C13）
                    emit_destructor_calls(ctx.get_destructor_vars_from(depth), ctx);
                    // forループの場合は更新ブロックへ、whileループの場合はヘッダーへ
                    auto term = MirTerminator::goto_block(update_block);
                    ctx.set_terminator(std::move(term));
                    ctx.switch_to_block(ctx.new_block());
                }
            } else if constexpr (std::is_same_v<T, std::unique_ptr<hir::HirDefer>>) {
                lower_defer(*stmt_ptr, ctx);
            } else if constexpr (std::is_same_v<T, std::unique_ptr<hir::HirExprStmt>>) {
                // 式文
                if (stmt_ptr->expr) {
                    bool was_active = ctx.stmt_temp_scope.active;
                    begin_stmt_temp_scope(ctx);
                    LocalId value = expr_lowering->lower_expression(*stmt_ptr->expr, ctx);
                    // 捨てられる関数戻り値（dtor持ち構造体）は誰にも所有されないため文末で破棄する
                    if (auto dtor_name = owned_call_temp_dtor_name(ctx, *stmt_ptr->expr)) {
                        ctx.note_dtor_temp(value, *dtor_name);
                    }
                    end_stmt_temp_scope(ctx, was_active);
                }
            } else if constexpr (std::is_same_v<T, std::unique_ptr<hir::HirAsm>>) {
                // インラインアセンブリ
                lower_asm(*stmt_ptr, stmt.span, ctx);
            } else if constexpr (std::is_same_v<T, std::unique_ptr<hir::HirMustBlock>>) {
                // must {} ブロック（最適化禁止）
                lower_must_block(*stmt_ptr, ctx);
            }
        },
        stmt.kind);
}

}  // namespace cm::mir
