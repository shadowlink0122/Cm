// MIR lowering - 集約の破棄グルー（構造体フィールド・固定長配列要素・タグ付きenumペイロードへのdtor連鎖）と代入・moveの破棄規則
#pragma once

#include "internal/mir/lowering/context.hpp"

#include <cstdint>
#include <optional>
#include <string>

namespace cm::mir::drop {

// 値を破棄する関数（<破棄名>__dtor）の破棄名を返す。破棄の不要な型はnullopt。
// 明示dtor持ちの構造体（総称は明示dtor持ちのみ）・内包値の破棄が必要な構造体とタグ付きenum・それらの固定長配列を対象とする。
// スライス・ポインタ・文字列は値を所有しないため対象外
std::optional<std::string> drop_name_of(LoweringContext& ctx, const hir::TypePtr& type);

// 固定長配列の破棄名（$A<要素数>$<要素の破棄名>）を組み立てる。配列は関数を持たず破棄地点で要素ループへ展開する
std::string array_drop_name(uint32_t size, const std::string& elem_name);

// placeが保持する値を破棄する（構造体・enumは<破棄名>__dtor(&place)の呼び出し、固定長配列は末尾要素からの破棄ループ）。
// value_typeはplaceの値の型
void emit_drop_place(LoweringContext& ctx, const MirPlace& place, const hir::TypePtr& value_type,
                     const std::string& name);

// 破棄登録済みのローカルを登録名で破棄する（スコープ退出・関数退出・代入前の破棄で共通の名前解決）
void emit_drop_registered(LoweringContext& ctx, LocalId local, const std::string& registered_name);

// ローカルが破棄登録されていれば登録名を返す
std::optional<std::string> registered_name_of(const LoweringContext& ctx, LocalId local);

// 既存のlet登録（構造体型）が扱わない固定長配列・タグ付きenumのローカルを破棄登録する
void register_aggregate_local(LoweringContext& ctx, LocalId local, const hir::TypePtr& type);

// let文の束縛が値を所有するか判定する（所有しない場合は破棄登録しない）。
// 破棄グルーを持つenumのmatchのペイロード束縛は照合対象が所有し続けるため、所有しないビューとして記録する
bool let_owns_value(LoweringContext& ctx, const hir::HirLet& let, LocalId local);

// 変数を根とする場所式の連鎖（フィールド・要素・ポインタ先）か
bool is_place_chain(const hir::HirExpr& expr);

// 照合対象の値を複製して参照するだけの束縛（場所式のmatch対象を束縛した一時・matchの変数パターン）で、破棄の必要な型か
bool is_view_binding(LoweringContext& ctx, const hir::HirLet& let);

// ローカルを所有しないビューとして記録する（sourceは実体の場所。moveで取り出したときは実体側をゼロ値へ戻す）
void record_borrowed(LoweringContext& ctx, LocalId local, const MirPlace& source);

// 破棄の必要な型の場所を型のゼロ値（資源を持たない値）へ戻す（破棄の不要な型は何もしない）。
// move式で値を取り出した場所（フィールド・要素・ポインタ先・ビュー）は所有者が破棄時に同じ場所を再び破棄するため、ゼロ値にして二重破棄を防ぐ
void reset_to_zero(LoweringContext& ctx, const MirPlace& place, const hir::TypePtr& type);

// move式で取り出した変数がビューなら実体側をゼロ値へ戻す（変数自身の登録解除は呼び出し側が行う）
void release_moved_local(LoweringContext& ctx, LocalId local);

}  // namespace cm::mir::drop
