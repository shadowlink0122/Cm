// MIR lowering - インターフェース値が所有するbox（値upcastでヒープへ実体化したペイロード）の破棄
#pragma once

#include "internal/mir/lowering/context.hpp"

namespace cm::mir::iface {

// let宣言したインターフェース型ローカルを所有者候補として登録し、所有フラグを偽で初期化する。
// スコープ退出時の破棄はデストラクタ変数と同じ登録で発行する（宣言の逆順・return/break/continue/?の早期退出も同じ経路）
void declare_owner(LoweringContext& ctx, LocalId local);

// 所有者候補へ値を書き込む。
// 所有者候補でなければ何もせずfalseを返す（呼び出し側が通常の代入を発行する）。
// drop_oldが真なら右辺の評価後・書き込み前に所有中の旧boxを破棄する（再代入）。
// 書き込み後は、値upcastで作った新しいboxなら所有し（関数のlowering完了時に確定）、moveで渡された所有者候補の値なら所有を引き継ぎ、それ以外は所有しない
bool assign_owner(LoweringContext& ctx, LocalId local, LocalId value, const hir::HirExpr* source,
                  bool drop_old);

// スコープ退出時の破棄（所有フラグが真のときだけ破棄する）を発行する。
// 所有者候補でなければfalseを返す
bool emit_scope_drop(LoweringContext& ctx, LocalId local);

// 関数のlowering完了時に所有を確定する。
// 所有者候補の値をメソッド呼び出しの受け手以外へコピーしている場合（別の変数・引数・戻り値・フィールドへの格納・キャプチャ等）は、破棄すると残ったコピーが解放済みのboxを指すため所有を確定しない。
// 所有を確定できなかった所有者候補の破棄の呼び出しは取り除き、従来どおり破棄しない
void finalize(LoweringContext& ctx);

}  // namespace cm::mir::iface
