#pragma once

#include "internal/base/debug.hpp"
#include "internal/hir/nodes.hpp"
#include "internal/mir/nodes.hpp"

#include <functional>
#include <memory>
#include <string>
#include <unordered_map>
#include <variant>
#include <vector>

namespace cm::mir {

// ============================================================
// モノモーフィゼーション用ユーティリティ関数
// ============================================================

// ヘルパー関数：MirOperandのクローン
MirOperandPtr clone_operand(const MirOperandPtr& op);

// ヘルパー関数：MirRvalueのクローン
MirRvaluePtr clone_rvalue(const MirRvaluePtr& rv);

// ヘルパー関数：MirStatementのクローン
// 特殊化は原本の文を全てこの関数で複製するため、どの種類の文も落とさず、最適化禁止フラグ（no_opt）とasm文のデータも引き継ぐ
MirStatementPtr clone_statement(const MirStatementPtr& stmt);

// ヘルパー関数：MirTerminatorをクローンし、呼び出し先の関数名をrename_calleeで書き換える
// 特殊化クローンで呼び出し名に埋め込まれた型パラメータを置換する用途で、置換規則は呼び出し側が型ツリーで実装する
MirTerminatorPtr clone_terminator_with_subst(
    const MirTerminatorPtr& term,
    const std::function<std::string(const std::string&)>& rename_callee);

// 型から型名文字列を取得するヘルパー
std::string get_type_name(const hir::TypePtr& type);

// 型名から正しいTypePtr型を作成するヘルパー
hir::TypePtr make_type_from_name(const std::string& name);

// 複数パラメータジェネリクス対応: 型引数文字列を分割
// "T, U" -> ["T", "U"], "int, string" -> ["int", "string"]
std::vector<std::string> split_type_args(const std::string& type_arg_str);

}  // namespace cm::mir
