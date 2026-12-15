/// @file interface.cpp
/// @brief インターフェース/vtable関連のLLVMコード生成

#include "internal/base/debug/codegen.hpp"
#include "mir_to_llvm.hpp"

#include <string>
#include <unordered_map>
#include <vector>

namespace cm::codegen::llvm_backend {

// インターフェース用のfat pointer型を取得
llvm::StructType* MIRToLLVM::getInterfaceFatPtrType(const std::string& interfaceName) {
    auto it = interfaceTypes.find(interfaceName);
    if (it != interfaceTypes.end()) {
        return it->second;
    }

    // fat pointer = {i8* data, i8** vtable}
    std::vector<llvm::Type*> fatPtrFields = {
        ctx.getPtrType(),  // data pointer
        ctx.getPtrType()   // vtable pointer
    };

    auto fatPtrType =
        llvm::StructType::create(ctx.getContext(), fatPtrFields, interfaceName + "_fat_ptr");
    interfaceTypes[interfaceName] = fatPtrType;
    return fatPtrType;
}

// 具象構造体へのポインタから interface fat pointer 値 {data, vtable} を構築する。
// 変数初期化・代入・引数渡しの coercion で共通使用する
llvm::Value* MIRToLLVM::createInterfaceFatPtr(llvm::Value* dataPtr,
                                              const std::string& concreteTypeName,
                                              const std::string& interfaceName) {
    auto fatPtrType = getInterfaceFatPtrType(interfaceName);

    llvm::Value* vtablePtr = nullptr;
    auto it = vtableGlobals.find(concreteTypeName + "_" + interfaceName);
    if (it != vtableGlobals.end()) {
        vtablePtr = it->second;
    } else {
        vtablePtr = llvm::Constant::getNullValue(ctx.getPtrType());
    }

    llvm::Value* fat = llvm::UndefValue::get(fatPtrType);
    auto dataCast = builder->CreateBitCast(dataPtr, ctx.getPtrType(), "iface_data");
    fat = builder->CreateInsertValue(fat, dataCast, {0}, "iface_fat");
    auto vtableCast = builder->CreateBitCast(vtablePtr, ctx.getPtrType(), "iface_vtable");
    fat = builder->CreateInsertValue(fat, vtableCast, {1}, "iface_fat");
    return fat;
}

// インターフェースupcast（MIRのiface_upcast Cast構築物）をfat pointer値へ変換する。
// 値upcast: 具象構造体のアドレスをdataとし、boxed指定時はヒープへ実体化してから包む
// （戻り値経由でスタックローカルを指したままダングリングする分裂の恒久修正）。
// ポインタupcast: 具象ポインタ値をそのままdataとする（既存ストレージを指す）
llvm::Value* MIRToLLVM::convertInterfaceUpcast(const mir::MirRvalue::CastData& castData) {
    if (!castData.operand || !castData.target_type) {
        return nullptr;
    }
    // 宛先interface名（値upcastは構造体名・ポインタupcastは指し先名）
    std::string ifaceName = castData.target_type->name;
    if (castData.iface_from_pointer && castData.target_type->element_type) {
        ifaceName = castData.target_type->element_type->name;
    }

    if (castData.iface_from_pointer) {
        auto ptrVal = convertOperand(*castData.operand);
        if (!ptrVal) {
            return nullptr;
        }
        return createInterfaceFatPtr(ptrVal, castData.iface_concrete, ifaceName);
    }

    // 値upcast: オペランド（具象構造体ローカル）の実体アドレスを得る
    llvm::Value* srcAddr = nullptr;
    hir::TypePtr srcHirType = getOperandType(*castData.operand);
    if (castData.operand->kind == mir::MirOperand::Copy ||
        castData.operand->kind == mir::MirOperand::Move) {
        const auto& place = std::get<mir::MirPlace>(castData.operand->data);
        if (place.projections.empty() && place.local < locals.size()) {
            srcAddr = locals[place.local];
        } else {
            srcAddr = convertPlaceToAddress(place);
        }
    }
    if (srcAddr && !srcAddr->getType()->isPointerTy()) {
        // SSA値はスタックへ退避して実体アドレスを得る（関数の入口に置き、ループ内の変換でもスタックを積み増さない）
        auto* func = builder->GetInsertBlock()->getParent();
        llvm::IRBuilder<> entryBuilder(&func->getEntryBlock(), func->getEntryBlock().begin());
        auto* tmp = entryBuilder.CreateAlloca(srcAddr->getType(), nullptr, "iface_src_tmp");
        builder->CreateStore(srcAddr, tmp);
        srcAddr = tmp;
    }
    if (!srcAddr) {
        return nullptr;
    }

    llvm::Value* dataPtr = srcAddr;
    llvm::Type* payloadTy =
        (castData.iface_boxed && srcHirType) ? convertType(srcHirType) : nullptr;
    if (payloadTy && payloadTy->isSized() && interfaceBoxUsesHeap()) {
        // ペイロードをヒープへ実体化（boxing）してから包む（wasmはランタイムがmallocを提供する）。
        // boxは所有者のインターフェース値の再代入・スコープ退出時にgenerateInterfaceBoxDropで解放する
        const auto& dl = module->getDataLayout();
        const uint64_t payload_size = dl.getTypeAllocSize(payloadTy);
        auto sizeTy = dl.getIntPtrType(module->getContext());
        auto mallocCallee = module->getOrInsertFunction(
            "malloc", llvm::FunctionType::get(ctx.getPtrType(), {sizeTy}, false));
        auto heap = builder->CreateCall(
            mallocCallee, {llvm::ConstantInt::get(sizeTy, payload_size)}, "iface_box");
        builder->CreateMemCpy(heap, llvm::MaybeAlign(), srcAddr, llvm::MaybeAlign(), payload_size);
        dataPtr = heap;
    } else if (payloadTy && payloadTy->isSized()) {
        // ヒープの無い出力先（uefi・baremetal）: ペイロードを変換箇所ごとの専用領域へ複製してから包む。
        // 元の値を指したままにすると、変換後の元の値の変更がインターフェース値から見え、最適化で一時の複製が消えると元の変数そのものを指す（値の変換は複製する、という規則に反する）。
        // 専用領域は関数の入口のスタック領域（グローバル変数の初期化子の中の変換は静的領域）で、寿命を超える使い方はMIR段階の検査（validation/iface/lifetime）がコンパイルエラーにする
        const auto& dl = module->getDataLayout();
        llvm::Value* slot = nullptr;
        if (castData.iface_static) {
            slot = new llvm::GlobalVariable(
                *module, payloadTy, false, llvm::GlobalValue::InternalLinkage,
                llvm::Constant::getNullValue(payloadTy), "iface_payload_static");
        } else {
            auto* func = builder->GetInsertBlock()->getParent();
            llvm::IRBuilder<> entryBuilder(&func->getEntryBlock(), func->getEntryBlock().begin());
            slot = entryBuilder.CreateAlloca(payloadTy, nullptr, "iface_payload");
        }
        // 大きさが定まっているため、必ずその場で展開する複製（llvm.memcpy.inline）にする（ヒープの無い出力先はmemcpyを持たないことがある）
        const auto sizeTy = dl.getIntPtrType(module->getContext());
        builder->CreateMemCpyInline(slot, llvm::MaybeAlign(dl.getABITypeAlign(payloadTy)), srcAddr,
                                    llvm::MaybeAlign(),
                                    llvm::ConstantInt::get(sizeTy, dl.getTypeAllocSize(payloadTy)));
        dataPtr = slot;
    }
    return createInterfaceFatPtr(dataPtr, castData.iface_concrete, ifaceName);
}

// 値upcastのペイロードをヒープへ確保するターゲットか（malloc無しのベアメタルnoStdは変換箇所ごとの専用領域へ複製し、wasmはランタイムがmallocを提供する）
bool MIRToLLVM::interfaceBoxUsesHeap() const {
    const auto& targetConfig = ctx.getTargetConfig();
    return !targetConfig.noStd || targetConfig.target == BuildTarget::Wasm;
}

// インターフェース値が所有するboxの破棄（MIRの予約メソッドkInterfaceBoxDropMethodの仮想呼び出し）。
// vtable末尾の破棄スロット（具象型のdtorで、無ければnull）でペイロードを破棄してから、ヒープへ確保したboxを解放する
void MIRToLLVM::generateInterfaceBoxDrop(const std::string& interfaceName, llvm::Value* dataPtr,
                                         llvm::Value* vtablePtr) {
    // boxを作らないターゲットではdataが変換箇所ごとの専用領域を指し、インターフェース値はペイロードを所有しない（解放するものが無い）
    if (!interfaceBoxUsesHeap() || !dataPtr) {
        return;
    }
    size_t methodCount = 0;
    bool found = false;
    if (currentProgram) {
        for (const auto& iface : currentProgram->interfaces) {
            if (iface && iface->name == interfaceName) {
                methodCount = iface->methods.size();
                found = true;
                break;
            }
        }
    }
    auto* func = builder->GetInsertBlock()->getParent();
    if (found && vtablePtr) {
        // vtable未解決（null）のfat pointerではスロットを読まない
        auto* hasVtable = builder->CreateICmpNE(
            vtablePtr, llvm::Constant::getNullValue(vtablePtr->getType()), "box_has_vtable");
        auto* loadBlock = llvm::BasicBlock::Create(ctx.getContext(), "box_drop_slot", func);
        auto* callBlock = llvm::BasicBlock::Create(ctx.getContext(), "box_drop_dtor", func);
        auto* doneBlock = llvm::BasicBlock::Create(ctx.getContext(), "box_drop_free", func);
        builder->CreateCondBr(hasVtable, loadBlock, doneBlock);

        builder->SetInsertPoint(loadBlock);
        const auto ptrSize = module->getDataLayout().getPointerSize();
        auto* slotPtr = builder->CreateGEP(
            ctx.getI8Type(), vtablePtr,
            llvm::ConstantInt::get(ctx.getI64Type(), methodCount * ptrSize), "box_drop_slot_ptr");
        auto* dtorPtr = builder->CreateLoad(ctx.getPtrType(), slotPtr, "box_dtor");
        auto* hasDtor = builder->CreateICmpNE(
            dtorPtr, llvm::Constant::getNullValue(ctx.getPtrType()), "box_has_dtor");
        builder->CreateCondBr(hasDtor, callBlock, doneBlock);

        builder->SetInsertPoint(callBlock);
        auto* dtorType = llvm::FunctionType::get(ctx.getVoidType(), {ctx.getPtrType()}, false);
        builder->CreateCall(dtorType, dtorPtr, {dataPtr});
        builder->CreateBr(doneBlock);

        builder->SetInsertPoint(doneBlock);
    }
    auto freeCallee = module->getOrInsertFunction(
        "free", llvm::FunctionType::get(ctx.getVoidType(), {ctx.getPtrType()}, false));
    builder->CreateCall(freeCallee, {dataPtr});
}

// vtable生成
void MIRToLLVM::generateVTables(const mir::MirProgram& program) {
    // 具象型のdtor（MIR名 Type__dtor）→ LLVM関数（引数型サフィックス付きの関数IDで宣言されている）
    std::unordered_map<std::string, llvm::Function*> dtorFunctions;
    for (const auto& func : program.functions) {
        if (!func || func->name.size() < 6 ||
            func->name.compare(func->name.size() - 6, 6, "__dtor") != 0) {
            continue;
        }
        auto it = functions.find(generateFunctionId(*func));
        if (it != functions.end() && it->second) {
            dtorFunctions[func->name] = it->second;
        }
    }

    for (const auto& vtable : program.vtables) {
        if (!vtable)
            continue;

        std::string vtableName = vtable->type_name + "_" + vtable->interface_name + "_vtable";

        // vtableは関数ポインタの配列
        std::vector<llvm::Constant*> vtableEntries;

        for (const auto& entry : vtable->entries) {
            // 実装関数を検索
            llvm::Function* implFunc = nullptr;

            // まず直接名前で検索
            auto funcIt = functions.find(entry.impl_function_name);
            if (funcIt != functions.end()) {
                implFunc = funcIt->second;
            } else {
                // サフィックス付きの名前で検索（例: Point__print_SPoint）
                for (const auto& [funcName, func] : functions) {
                    if (funcName.find(entry.impl_function_name + "_") == 0) {
                        implFunc = func;
                        break;
                    }
                }
            }

            if (implFunc) {
                vtableEntries.push_back(implFunc);
            } else {
                // 関数がまだ宣言されていない場合は、後で解決するためにnullを入れる
                vtableEntries.push_back(llvm::Constant::getNullValue(ctx.getPtrType()));
            }
        }

        // 末尾は破棄スロット: インターフェース値が所有するboxを破棄するときに呼ぶ具象型のdtor（無ければnull）
        auto dtorIt = dtorFunctions.find(vtable->type_name + "__dtor");
        if (dtorIt != dtorFunctions.end()) {
            vtableEntries.push_back(dtorIt->second);
        } else {
            vtableEntries.push_back(llvm::Constant::getNullValue(ctx.getPtrType()));
        }

        // vtable配列型を作成
        auto vtableArrayType = llvm::ArrayType::get(ctx.getPtrType(), vtableEntries.size());
        auto vtableArray = llvm::ConstantArray::get(vtableArrayType, vtableEntries);

        // グローバル変数として定義
        auto vtableGlobal =
            new llvm::GlobalVariable(*module, vtableArrayType,
                                     true,  // isConstant
                                     llvm::GlobalValue::PrivateLinkage, vtableArray, vtableName);

        vtableGlobals[vtable->type_name + "_" + vtable->interface_name] = vtableGlobal;
    }
}

// インターフェースメソッド呼び出し生成
llvm::Value* MIRToLLVM::generateInterfaceMethodCall(const std::string& interfaceName,
                                                    const std::string& methodName,
                                                    llvm::Value* receiver,
                                                    llvm::ArrayRef<llvm::Value*> args) {
    // receiverはfat pointer型
    [[maybe_unused]] auto fatPtrType = getInterfaceFatPtrType(interfaceName);

    // dataポインタを取得
    auto dataPtr = builder->CreateExtractValue(receiver, {0}, "data_ptr");

    // vtableポインタを取得
    auto vtablePtr = builder->CreateExtractValue(receiver, {1}, "vtable_ptr");

    // インターフェース定義からメソッドインデックスを検索
    int methodIndex = -1;
    if (currentProgram) {
        for (const auto& iface : currentProgram->interfaces) {
            if (iface && iface->name == interfaceName) {
                for (size_t i = 0; i < iface->methods.size(); ++i) {
                    if (iface->methods[i].name == methodName) {
                        methodIndex = static_cast<int>(i);
                        break;
                    }
                }
                break;
            }
        }
    }

    if (methodIndex < 0) {
        cm::debug::codegen::log(
            cm::debug::codegen::Id::LLVMError,
            "Method not found in interface: " + interfaceName + "::" + methodName,
            cm::debug::Level::Error);
        return nullptr;
    }

    // vtableから関数ポインタを取得
    auto vtableArrayType = llvm::ArrayType::get(ctx.getPtrType(), 1);  // 仮のサイズ
    auto funcPtrPtr = builder->CreateGEP(vtableArrayType, vtablePtr,
                                         {llvm::ConstantInt::get(ctx.getI32Type(), 0),
                                          llvm::ConstantInt::get(ctx.getI32Type(), methodIndex)},
                                         "func_ptr_ptr");
    auto funcPtr = builder->CreateLoad(ctx.getPtrType(), funcPtrPtr, "func_ptr");

    // 関数を呼び出す（最初の引数はdataPtr）
    std::vector<llvm::Value*> callArgs;
    callArgs.push_back(dataPtr);
    callArgs.insert(callArgs.end(), args.begin(), args.end());

    // 関数型を構築（void戻り値、最初の引数はi8*）
    std::vector<llvm::Type*> paramTypes = {ctx.getPtrType()};
    for (auto arg : args) {
        paramTypes.push_back(arg->getType());
    }
    auto funcType = llvm::FunctionType::get(ctx.getVoidType(), paramTypes, false);

    return builder->CreateCall(funcType, funcPtr, callArgs);
}

}  // namespace cm::codegen::llvm_backend
