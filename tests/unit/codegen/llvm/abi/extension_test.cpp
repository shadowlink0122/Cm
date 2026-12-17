// ============================================================
// internal/codegen/llvm/core/abi/extension.hpp の単体テスト
// int未満の整数をC ABIの境界で受け渡すときの拡張属性の規則（narrowIntExtension）と、
// 呼び出し先の宣言から呼び出し命令へ拡張属性を写す処理（copyExtensionAttrs）を検証する
// ============================================================

#include "internal/codegen/llvm/core/abi/extension.hpp"

#include <gtest/gtest.h>
#include <llvm/IR/IRBuilder.h>
#include <llvm/IR/LLVMContext.h>
#include <llvm/IR/Module.h>
#include <memory>

using cm::codegen::llvm_backend::abi::copyExtensionAttrs;
using cm::codegen::llvm_backend::abi::narrowIntExtension;
using Kind = cm::hir::TypeKind;

namespace {

// 符号付きのint未満の整数（tiny・short）は符号拡張する
TEST(NarrowIntExtensionTest, SignedNarrowIntegersAreSignExtended) {
    EXPECT_EQ(narrowIntExtension(Kind::Tiny), llvm::Attribute::SExt);
    EXPECT_EQ(narrowIntExtension(Kind::Short), llvm::Attribute::SExt);
}

// 符号なしのint未満の整数（utiny・ushort）と、Cmでは符号なしのcharと、boolはゼロ拡張する
TEST(NarrowIntExtensionTest, UnsignedNarrowIntegersCharAndBoolAreZeroExtended) {
    EXPECT_EQ(narrowIntExtension(Kind::UTiny), llvm::Attribute::ZExt);
    EXPECT_EQ(narrowIntExtension(Kind::UShort), llvm::Attribute::ZExt);
    EXPECT_EQ(narrowIntExtension(Kind::Char), llvm::Attribute::ZExt);
    EXPECT_EQ(narrowIntExtension(Kind::Bool), llvm::Attribute::ZExt);
}

// int以上の整数・浮動小数点数・ポインタ・構造体は拡張しない
TEST(NarrowIntExtensionTest, OtherTypesAreNotExtended) {
    for (auto kind :
         {Kind::Int, Kind::UInt, Kind::Long, Kind::ULong, Kind::ISize, Kind::USize, Kind::Float,
          Kind::Double, Kind::Pointer, Kind::Struct, Kind::String, Kind::Void, Kind::TypeAlias}) {
        EXPECT_EQ(narrowIntExtension(kind), llvm::Attribute::None)
            << "TypeKind=" << static_cast<int>(kind);
    }
}

// 呼び出し先の宣言の拡張属性（引数と戻り値）だけを呼び出し命令へ写す
TEST(CopyExtensionAttrsTest, CopiesOnlyExtensionAttributesOfCallee) {
    llvm::LLVMContext context;
    auto module = std::make_unique<llvm::Module>("abi_extension_test", context);
    auto* i8 = llvm::Type::getInt8Ty(context);
    auto* i16 = llvm::Type::getInt16Ty(context);
    auto* i32 = llvm::Type::getInt32Ty(context);

    // signed char callee(signed char, unsigned short, int) 相当の宣言（第3引数にはnoundefだけを付ける）
    auto* calleeType = llvm::FunctionType::get(i8, {i8, i16, i32}, false);
    auto* callee =
        llvm::Function::Create(calleeType, llvm::Function::ExternalLinkage, "callee", *module);
    callee->addParamAttr(0, llvm::Attribute::SExt);
    callee->addParamAttr(1, llvm::Attribute::ZExt);
    callee->addParamAttr(2, llvm::Attribute::NoUndef);
    callee->addRetAttr(llvm::Attribute::SExt);

    auto* callerType = llvm::FunctionType::get(llvm::Type::getVoidTy(context), {}, false);
    auto* caller =
        llvm::Function::Create(callerType, llvm::Function::ExternalLinkage, "caller", *module);
    llvm::IRBuilder<> builder(llvm::BasicBlock::Create(context, "entry", caller));
    auto* call =
        builder.CreateCall(callee, {llvm::ConstantInt::get(i8, -1), llvm::ConstantInt::get(i16, 1),
                                    llvm::ConstantInt::get(i32, 2)});
    builder.CreateRetVoid();

    copyExtensionAttrs(*call, *callee);

    const auto& attrs = call->getAttributes();
    EXPECT_TRUE(attrs.hasParamAttr(0, llvm::Attribute::SExt));
    EXPECT_FALSE(attrs.hasParamAttr(0, llvm::Attribute::ZExt));
    EXPECT_TRUE(attrs.hasParamAttr(1, llvm::Attribute::ZExt));
    EXPECT_FALSE(attrs.hasParamAttr(1, llvm::Attribute::SExt));
    EXPECT_FALSE(attrs.hasParamAttr(2, llvm::Attribute::NoUndef));
    EXPECT_TRUE(attrs.hasRetAttr(llvm::Attribute::SExt));
}

// 拡張属性の無い呼び出し先からは何も写さない
TEST(CopyExtensionAttrsTest, LeavesCallUntouchedWhenCalleeHasNoExtension) {
    llvm::LLVMContext context;
    auto module = std::make_unique<llvm::Module>("abi_extension_test", context);
    auto* i8 = llvm::Type::getInt8Ty(context);

    auto* calleeType = llvm::FunctionType::get(i8, {i8}, false);
    auto* callee =
        llvm::Function::Create(calleeType, llvm::Function::ExternalLinkage, "plain", *module);

    auto* callerType = llvm::FunctionType::get(llvm::Type::getVoidTy(context), {}, false);
    auto* caller =
        llvm::Function::Create(callerType, llvm::Function::ExternalLinkage, "caller", *module);
    llvm::IRBuilder<> builder(llvm::BasicBlock::Create(context, "entry", caller));
    auto* call = builder.CreateCall(callee, {llvm::ConstantInt::get(i8, 1)});
    builder.CreateRetVoid();

    copyExtensionAttrs(*call, *callee);

    EXPECT_FALSE(call->getAttributes().hasParamAttrs(0));
    EXPECT_FALSE(call->getAttributes().hasRetAttrs());
}

}  // namespace
