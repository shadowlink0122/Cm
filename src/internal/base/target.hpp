#pragma once

// コンパイルターゲットの名前の表は target/name.hpp、//! platform: と #[target(...)] の判定は target/condition.hpp にある
#include "internal/base/target/name.hpp"

#include <optional>
#include <string>

namespace cm {

// ターゲットのポインタ幅（バイト）。HIR/MIRの型サイズ計算（__sizeof__の定数畳み込み・スライスblob要素サイズ等）が参照する。
// wasm32等の32bitターゲットでは4になり、codegenのDataLayoutと一致させる
inline int& target_pointer_size_ref() {
    static int size = 8;
    return size;
}

inline int target_pointer_size() {
    return target_pointer_size_ref();
}

// インターフェイス値（fat pointer: dataポインタ+vtableポインタ）のサイズとアライメント。
// codegenの{ptr, ptr}表現と一致させる基準値で、HIR/MIR/モノモーフ化の全サイズ計算系統がこの1箇所を共有する
inline int interface_fat_ptr_size() {
    return 2 * target_pointer_size();
}

inline int interface_fat_ptr_align() {
    return target_pointer_size();
}

// コンパイルターゲット決定時に一度だけ呼び出す（別名は名前の表で正規化する）
inline void set_target_pointer_size(const std::string& target_name) {
    const std::optional<Target> target = parse_target_name(target_name);
    // wasm32とbaremetal-arm（Cortex-M）は32bitポインタ
    if (target == Target::Wasm || target == Target::BaremetalArm) {
        target_pointer_size_ref() = 4;
    } else {
        target_pointer_size_ref() = 8;
    }
}

}  // namespace cm
