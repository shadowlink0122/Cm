#pragma once

#include "nodes.hpp"

#include <string>
#include <unordered_map>

// ============================================================
// 組み込みトレイトのderive（with / #[derive]）のフィールド型規則
// ============================================================
// 型検査（types/checking/auto_impl.cpp）とソース展開器（macro/derive.cpp）が同じ規則と同じenum情報で判定する。
// 両者が別々の条件分岐を持っていた従来は、型検査が許容した構造体を展開器が展開せず、MIR loweringで内部エラーになっていた。

namespace cm::ast::derivable {

// enum名 → ペイロード付き（タグ付きユニオン）か（値enumはfalse）
using EnumKinds = std::unordered_map<std::string, bool>;

// プログラム中のenum宣言の種別表を収集する。
// 構造体より後ろで宣言したenumも判定に効くよう全宣言を先に走査し、名前空間内のenumは型検査の登録と同じ非修飾名で載せる。
// 型検査が注入する組み込みprelude（Option/Result）は最上位に同名のenumが無ければペイロード付きとして載せる
EnumKinds collect_enum_kinds(const Program& program);

// フィールド型がトレイトのderive対象として妥当か（未対応なら理由文・対応済みなら空文字列）
std::string field_unsupported_reason(const std::string& iface, const TypePtr& type,
                                     const EnumKinds& enums);

// 要素数が型に確定していない1次元配列（動的スライス）か。
// 名前付き定数で要素数を書いた配列（int[N]）も展開時点では要素数が未確定のため含め、Eqは要素ごとのループで比較する
bool is_slice_field(const TypePtr& type);

}  // namespace cm::ast::derivable
