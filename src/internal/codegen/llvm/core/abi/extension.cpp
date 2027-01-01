/// @file extension.cpp
/// @brief C ABIの境界でint未満の整数を受け渡すときの拡張（signext/zeroext）の規則
///
/// x86_64のSystem V、arm64のmacOS、32bitのARM（AAPCS）、wasm32では、int未満の整数を受け取る側が上位のビットを拡張済みとみなす。
/// LLVMは`signext`/`zeroext`の属性が無いと上位のビットを不定のまま渡すため、Cの関数へ渡した値や、Cの側が受け取るCmの関数の戻り値が化ける。
/// Cmは「渡す側（extern宣言への引数・関数ポインタ経由の引数・Cmの関数の戻り値）で必ず拡張し、受け取る側では拡張済みを仮定しない」方針をとる。
/// - 拡張を要求するABIでは、要求どおりに拡張した値が渡る
/// - 拡張を要求しないABI（Linux等のAArch64、Windows x64のchar・short）でも、受け取る側は上位のビットを見ないため余分な拡張は無害になる
/// - 受け取る側で仮定しないため、拡張しない呼び出し元（GCCのAArch64やMSVC、Cmのランタイムがint8_tで呼ぶコールバック等）から呼ばれても値が化けない

#include "internal/codegen/llvm/core/abi/extension.hpp"

#include <algorithm>

namespace cm::codegen::llvm_backend::abi {

llvm::Attribute::AttrKind narrowIntExtension(hir::TypeKind kind) {
    switch (kind) {
        case hir::TypeKind::Tiny:
        case hir::TypeKind::Short:
            return llvm::Attribute::SExt;
        case hir::TypeKind::UTiny:
        case hir::TypeKind::UShort:
        case hir::TypeKind::Char:
        case hir::TypeKind::Bool:
            return llvm::Attribute::ZExt;
        default:
            return llvm::Attribute::None;
    }
}

void copyExtensionAttrs(llvm::CallBase& call, const llvm::Function& callee) {
    const auto& attrs = callee.getAttributes();
    const unsigned params = std::min<unsigned>(call.arg_size(), callee.arg_size());
    for (unsigned i = 0; i < params; ++i) {
        for (auto kind : {llvm::Attribute::SExt, llvm::Attribute::ZExt}) {
            if (attrs.hasParamAttr(i, kind)) {
                call.addParamAttr(i, kind);
            }
        }
    }
    for (auto kind : {llvm::Attribute::SExt, llvm::Attribute::ZExt}) {
        if (attrs.hasRetAttr(kind)) {
            call.addRetAttr(kind);
        }
    }
}

}  // namespace cm::codegen::llvm_backend::abi
