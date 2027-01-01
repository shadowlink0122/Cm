// MIR lowering - 代入で上書きされる旧値の破棄（drop-before-overwrite）
#pragma once

#include "internal/mir/lowering/context.hpp"

namespace cm::mir::drop {

// 代入で上書きされる旧値を破棄する（所有中の変数・そのフィールド/要素・非コンストラクタメソッドのselfのフィールド/要素が対象）。
// 右辺の評価後・書き込み前に呼ぶ。ポインタ経由の任意の場所は未初期化メモリの可能性があるため対象外
void drop_before_overwrite(LoweringContext& ctx, const MirPlace& place,
                           const hir::TypePtr& value_type);

}  // namespace cm::mir::drop
