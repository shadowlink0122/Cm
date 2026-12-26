#pragma once

/// @file extension.hpp
/// @brief C ABIの境界でint未満の整数を受け渡すときの拡張（signext/zeroext）の規則

#include "internal/hir/types.hpp"

#include <llvm/IR/Attributes.h>
#include <llvm/IR/Function.h>
#include <llvm/IR/InstrTypes.h>

namespace cm::codegen::llvm_backend::abi {

/// int未満の整数をC ABIの境界（引数と戻り値）で受け渡すときの拡張属性を返す。
/// - `tiny`と`short`は符号拡張（`signext`）
/// - `utiny`と`ushort`と`char`（Cmでは符号なし）と`bool`はゼロ拡張（`zeroext`）
/// - それ以外の型は拡張しない（`llvm::Attribute::None`）
/// kindにはtypedefを解決した後の型の種類を渡す。
llvm::Attribute::AttrKind narrowIntExtension(hir::TypeKind kind);

/// 直接呼び出しの命令へ、呼び出し先の宣言が持つ拡張属性（引数と戻り値の`signext`/`zeroext`）を写す。
/// 呼び出し先が拡張を前提にしない仮引数や、拡張を約束しない戻り値には何も付けない。
void copyExtensionAttrs(llvm::CallBase& call, const llvm::Function& callee);

}  // namespace cm::codegen::llvm_backend::abi
