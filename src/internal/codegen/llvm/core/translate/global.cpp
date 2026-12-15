/// @file global.cpp
/// @brief グローバル変数の定義と初期値（スカラのinit_valueと、MIR loweringが評価した静的な初期値）の変換

#include "internal/codegen/llvm/core/mir_to_llvm.hpp"

#include <cstdint>
#include <cstring>
#include <stdexcept>
#include <string>
#include <variant>
#include <vector>

namespace cm::codegen::llvm_backend {

namespace {

// 整数値を型の幅へ切り詰めた定数にする（値はMIR loweringが型の幅と符号へ正規化済み）
llvm::Constant* make_int_constant(llvm::Type* type, uint64_t bits) {
    auto* int_type = llvm::cast<llvm::IntegerType>(type);
    const unsigned width = int_type->getBitWidth();
    if (width < 64) {
        bits &= (uint64_t{1} << width) - 1;
    }
    return llvm::ConstantInt::get(int_type, bits, /*isSigned=*/false);
}

[[noreturn]] void static_init_mismatch(const std::string& global_name, const std::string& detail) {
    throw std::runtime_error("internal error: static initializer of global variable '" +
                             global_name + "' does not match its LLVM type (" + detail + ")");
}

// 整数と浮動小数の要素の配列を、要素ごとの定数を並べずに詰めたデータの定数にする（省いた末尾の要素はゼロ）。
// 要素数の大きい配列（カーネルのヒープやバッファ）でも、コンパイル時のメモリが要素数×要素の大きさで済む。
// 要素の型が対象外か、要素が整数・浮動小数の定数でない場合はnullptrを返す
llvm::Constant* make_packed_array(llvm::ArrayType* arrayType,
                                  const std::vector<llvm::Constant*>& given) {
    llvm::Type* elemType = arrayType->getElementType();
    unsigned elemBytes = 0;
    if (auto* intType = llvm::dyn_cast<llvm::IntegerType>(elemType)) {
        const unsigned width = intType->getBitWidth();
        if (width != 8 && width != 16 && width != 32 && width != 64) {
            return nullptr;
        }
        elemBytes = width / 8;
    } else if (elemType->isFloatTy()) {
        elemBytes = 4;
    } else if (elemType->isDoubleTy()) {
        elemBytes = 8;
    } else {
        return nullptr;
    }
    const uint64_t count = arrayType->getNumElements();
    // 要素の値は、ホストのバイト順で詰める（ConstantDataArray::getRawの約束。出力時にターゲットのバイト順へ変換される）
    std::vector<char> raw(static_cast<size_t>(count * elemBytes), 0);
    for (size_t i = 0; i < given.size(); ++i) {
        uint64_t bits = 0;
        if (const auto* ci = llvm::dyn_cast<llvm::ConstantInt>(given[i])) {
            bits = ci->getZExtValue();
        } else if (const auto* cf = llvm::dyn_cast<llvm::ConstantFP>(given[i])) {
            bits = cf->getValueAPF().bitcastToAPInt().getZExtValue();
        } else {
            return nullptr;
        }
        char* dst = raw.data() + i * elemBytes;
        switch (elemBytes) {
            case 1: {
                const auto v = static_cast<uint8_t>(bits);
                std::memcpy(dst, &v, sizeof(v));
                break;
            }
            case 2: {
                const auto v = static_cast<uint16_t>(bits);
                std::memcpy(dst, &v, sizeof(v));
                break;
            }
            case 4: {
                const auto v = static_cast<uint32_t>(bits);
                std::memcpy(dst, &v, sizeof(v));
                break;
            }
            default:
                std::memcpy(dst, &bits, sizeof(bits));
                break;
        }
    }
    return llvm::ConstantDataArray::getRaw(llvm::StringRef(raw.data(), raw.size()), count,
                                           elemType);
}

}  // namespace

llvm::Constant* MIRToLLVM::convertGlobalInitValue(const mir::MirGlobalVar& gv, llvm::Type* type) {
    if (!gv.init_value) {
        return nullptr;
    }
    const auto& value = gv.init_value->value;
    // 文字列型の場合: IRBuilderなしでグローバル文字列定数を作成
    if (std::holds_alternative<std::string>(value)) {
        const auto& str = std::get<std::string>(value);
        // 文字列データをグローバル定数として配置
        auto strConstant = llvm::ConstantDataArray::getString(ctx.getContext(), str, true);
        auto strGlobal = new llvm::GlobalVariable(*module, strConstant->getType(), true,
                                                  llvm::GlobalValue::PrivateLinkage, strConstant,
                                                  gv.name + ".str");
        strGlobal->setUnnamedAddr(llvm::GlobalValue::UnnamedAddr::Global);
        // i8* へのポインタを取得
        return llvm::ConstantExpr::getBitCast(
            llvm::ConstantExpr::getInBoundsGetElementPtr(
                strConstant->getType(), strGlobal,
                llvm::ArrayRef<llvm::Constant*>{llvm::ConstantInt::get(ctx.getI64Type(), 0),
                                                llvm::ConstantInt::get(ctx.getI64Type(), 0)}),
            ctx.getPtrType());
    }
    // 整数型の場合
    if (std::holds_alternative<int64_t>(value)) {
        return llvm::ConstantInt::get(type, std::get<int64_t>(value));
    }
    // 浮動小数点型の場合
    if (std::holds_alternative<double>(value)) {
        return llvm::ConstantFP::get(type, std::get<double>(value));
    }
    // bool型の場合
    if (std::holds_alternative<bool>(value)) {
        return llvm::ConstantInt::get(type, std::get<bool>(value) ? 1 : 0);
    }
    return nullptr;
}

llvm::GlobalVariable* MIRToLLVM::defineGlobalVariable(const mir::MirGlobalVar& gv,
                                                      llvm::GlobalValue::LinkageTypes linkage) {
    auto* llvmType = convertType(gv.type);
    if (!llvmType) {
        return nullptr;
    }
    llvm::Constant* initialValue = convertGlobalInitValue(gv, llvmType);
    // 初期値が無い変数と静的な初期値を持つ変数はゼロで生成する（静的な初期値は全変数の生成後に設定する）
    if (!initialValue) {
        initialValue = llvm::Constant::getNullValue(llvmType);
    }
    // 実行時の初期化関数が書き込むconstは、書き込み可能な領域へ置く（読み取り専用の領域への書き込みでフォールトさせない）
    const bool isConstGlobal = gv.is_const && !gv.needs_runtime_init();
    auto* globalVar =
        new llvm::GlobalVariable(*module, llvmType, isConstGlobal, linkage, initialValue, gv.name);
    globalVariables[gv.name] = globalVar;
    return globalVar;
}

llvm::GlobalVariable* MIRToLLVM::declareExternGlobalVariable(const mir::MirGlobalVar& gv) {
    auto* llvmType = convertType(gv.type);
    if (!llvmType) {
        return nullptr;
    }
    // 定義側モジュールと同じ判定でconst性を決める
    const bool isConstGlobal = gv.is_const && !gv.needs_runtime_init();
    auto* globalVar = new llvm::GlobalVariable(
        *module, llvmType, isConstGlobal, llvm::GlobalValue::ExternalLinkage, nullptr, gv.name);
    globalVariables[gv.name] = globalVar;
    return globalVar;
}

void MIRToLLVM::applyStaticInit(const mir::MirGlobalVar& gv) {
    if (!gv.static_init) {
        return;
    }
    auto it = globalVariables.find(gv.name);
    if (it == globalVariables.end() || !it->second || it->second->isDeclaration()) {
        return;
    }
    it->second->setInitializer(
        convertStaticInit(*gv.static_init, it->second->getValueType(), gv.name));
}

llvm::Constant* MIRToLLVM::convertStaticInit(const mir::MirStaticInit& init, llvm::Type* type,
                                             const std::string& global_name) {
    using Kind = mir::MirStaticInit::Kind;
    switch (init.kind) {
        case Kind::Zero:
            return llvm::Constant::getNullValue(type);

        case Kind::Address: {
            auto it = globalVariables.find(init.global_name);
            if (it == globalVariables.end() || !it->second || !type->isPointerTy()) {
                static_init_mismatch(global_name, "address of '" + init.global_name + "'");
            }
            return it->second;
        }

        case Kind::Aggregate: {
            if (auto* arrayType = llvm::dyn_cast<llvm::ArrayType>(type)) {
                if (init.elements.size() > arrayType->getNumElements()) {
                    static_init_mismatch(global_name, "too many array elements");
                }
                std::vector<llvm::Constant*> elements;
                elements.reserve(init.elements.size());
                bool allZero = true;
                for (const auto& element : init.elements) {
                    elements.push_back(
                        convertStaticInit(element, arrayType->getElementType(), global_name));
                    allZero = allZero && elements.back()->isNullValue();
                }
                // 全ての要素がゼロなら、要素を並べずにゼロの配列にする（`utiny[N] g_heap = [0];` が要素数に比例したメモリと時間を使わない）
                if (allZero) {
                    return llvm::ConstantAggregateZero::get(arrayType);
                }
                if (auto* packed = make_packed_array(arrayType, elements)) {
                    return packed;
                }
                // 省いた末尾の要素はゼロ
                elements.reserve(arrayType->getNumElements());
                while (elements.size() < arrayType->getNumElements()) {
                    elements.push_back(llvm::Constant::getNullValue(arrayType->getElementType()));
                }
                return llvm::ConstantArray::get(arrayType, elements);
            }
            if (auto* structType = llvm::dyn_cast<llvm::StructType>(type)) {
                if (structType->isOpaque() ||
                    init.elements.size() != structType->getNumElements()) {
                    static_init_mismatch(global_name, "struct field count");
                }
                std::vector<llvm::Constant*> fields;
                fields.reserve(init.elements.size());
                for (size_t i = 0; i < init.elements.size(); ++i) {
                    fields.push_back(convertStaticInit(
                        init.elements[i], structType->getElementType(static_cast<unsigned>(i)),
                        global_name));
                }
                return llvm::ConstantStruct::get(structType, fields);
            }
            static_init_mismatch(global_name, "aggregate value for a scalar type");
        }

        case Kind::Scalar: {
            const auto& value = init.constant.value;
            if (type->isPointerTy()) {
                auto* pointerType = llvm::cast<llvm::PointerType>(type);
                if (std::holds_alternative<std::monostate>(value)) {
                    return llvm::ConstantPointerNull::get(pointerType);
                }
                if (const auto* address = std::get_if<int64_t>(&value)) {
                    // 整数のアドレス（ポインタ幅はターゲットのデータレイアウトに従う）
                    auto* intPtrType = module->getDataLayout().getIntPtrType(pointerType);
                    return llvm::ConstantExpr::getIntToPtr(
                        make_int_constant(intPtrType, static_cast<uint64_t>(*address)),
                        pointerType);
                }
                if (const auto* str = std::get_if<std::string>(&value)) {
                    // 文字列リテラル（実行時の代入と同じ長さヘッダ付きの表現）
                    return createHeaderedStringLiteral(*str);
                }
                static_init_mismatch(global_name, "pointer value");
            }
            if (type->isIntegerTy()) {
                if (const auto* i = std::get_if<int64_t>(&value)) {
                    return make_int_constant(type, static_cast<uint64_t>(*i));
                }
                if (const auto* b = std::get_if<bool>(&value)) {
                    return make_int_constant(type, *b ? 1 : 0);
                }
                if (const auto* c = std::get_if<char>(&value)) {
                    return make_int_constant(type, static_cast<unsigned char>(*c));
                }
                static_init_mismatch(global_name, "integer value");
            }
            if (type->isFloatingPointTy()) {
                if (const auto* d = std::get_if<double>(&value)) {
                    // float型の値はMIR loweringがfloatの精度へ丸め済みのため、変換で値は変わらない
                    return llvm::ConstantFP::get(type, *d);
                }
                static_init_mismatch(global_name, "floating-point value");
            }
            static_init_mismatch(global_name, "scalar value for an aggregate type");
        }
    }
    static_init_mismatch(global_name, "unknown kind");
}

}  // namespace cm::codegen::llvm_backend
