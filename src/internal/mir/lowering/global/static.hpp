#pragma once

// グローバル変数の初期化子の静的評価。
// 定数だけで決まる初期化子をコンパイル時に評価し、データ領域の初期値（MirStaticInit）にする。
// 入口の関数の先頭で代入する方式は、入口の関数の名前（main・efi_main・利用者のブートコードが呼ぶ関数）に依存して実行されないことがあるため、
// 定数で決まるものは実行時のコードに頼らずプログラムの最初の命令より前に値を揃える

#include "internal/hir/nodes.hpp"
#include "internal/mir/nodes.hpp"

#include <functional>
#include <optional>
#include <string>
#include <unordered_map>
#include <unordered_set>

namespace cm::mir::global {

// 静的評価が参照する定義表（MIR loweringの登録済みの表を渡す）
struct StaticInitEnv {
    // typedef・enumの解決（MirLoweringBase::resolve_typedef）
    std::function<hir::TypePtr(const hir::TypePtr&)> resolve;
    // 構造体定義（フィールドの定義順と型）
    const std::unordered_map<std::string, const hir::HirStruct*>* struct_defs = nullptr;
    // インターフェース名（インターフェース値とそのポインタはfat pointerのため静的に表さない）
    const std::unordered_set<std::string>* interface_names = nullptr;
    // 定数畳み込み済みのスカラのconst（MirLoweringBase::global_const_values）
    const std::unordered_map<std::string, MirConstant>* const_values = nullptr;
    // グローバル変数の検索（アドレスの取得先と、参照されるconstの集約）
    std::function<const MirGlobalVar*(const std::string&)> find_global;
};

// グローバル変数の初期化子を、宣言型（declared_type）の静的な初期値へ評価する。
// 実行時の初期化コード（MIR loweringの式loweringとLLVMの変換）と同じ値になると確かめられる式だけを評価し、
// 関数呼び出しや実行時の状態に依存する式、静的に表せない型（スライス・インターフェース・ユニオン等）はnulloptを返して実行時の初期化へ回す
std::optional<MirStaticInit> evaluate_static_init(const hir::HirExpr& expr,
                                                  const hir::TypePtr& declared_type,
                                                  const StaticInitEnv& env);

}  // namespace cm::mir::global
