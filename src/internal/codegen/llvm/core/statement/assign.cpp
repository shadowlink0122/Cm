/// @file assign.cpp
/// @brief MIR Assign文 → LLVM IR 変換（convertStatementのAssignケースを分離）

#include "internal/base/debug/codegen.hpp"
#include "internal/codegen/llvm/core/mir_to_llvm.hpp"
#include "internal/codegen/llvm/monitoring/compilation_guard.hpp"
#include "internal/syntax/ast/typekey.hpp"

#include <iostream>
#include <llvm/IR/InlineAsm.h>
#include <llvm/IR/Verifier.h>
#include <llvm/Support/raw_ostream.h>
#include <map>
#include <queue>
#include <set>
#include <sstream>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace cm::codegen::llvm_backend {

namespace {
constexpr const char* kTaggedUnionPrefix = "__TaggedUnion_";
}  // namespace

// ユニオンのローカル自体（u.1）に加え、ポインタ越し（self.*.1）・構造体フィールド（h.s.1）・配列要素のユニオンも射影の型を辿って判定する。
// ペイロード領域は型を持たないバイト列のため、判定できないとオペランドの一般経路が既定のi64で読み書きし、8バイト未満のペイロードでは領域外アクセスになる
hir::TypePtr MIRToLLVM::taggedUnionOfPayloadPlace(const mir::MirPlace& place) {
    if (!currentMIRFunction || place.local >= currentMIRFunction->locals.size() ||
        place.projections.empty()) {
        return nullptr;
    }
    const auto& last = place.projections.back();
    if (last.kind != mir::ProjectionKind::Field || last.field_id != 1) {
        return nullptr;
    }
    hir::TypePtr t = currentMIRFunction->locals[place.local].type;
    for (size_t i = 0; t && i + 1 < place.projections.size(); ++i) {
        if (auto resolved = resolveTypeAlias(t)) {
            t = resolved;
        }
        const auto& proj = place.projections[i];
        if (proj.kind == mir::ProjectionKind::Deref) {
            if ((t->kind == hir::TypeKind::Pointer || t->kind == hir::TypeKind::Reference) &&
                t->element_type) {
                t = t->element_type;
            }
            continue;
        }
        if (proj.kind == mir::ProjectionKind::Index) {
            // デリファレンス直後のポインタ演算の添字（p[i] = *(p + i)）は指す先の型のまま（convertPlaceToAddressと同じ分類）
            if (classifyDerefIndex(place, i, t) == DerefIndexKind::PointerArith) {
                continue;
            }
            const bool indexable =
                t->kind == hir::TypeKind::Array || t->kind == hir::TypeKind::Pointer;
            t = indexable ? t->element_type : nullptr;
            continue;
        }
        // ユニオン自体のフィールド（タグ・ペイロード）の先は構造体ではないため打ち切る
        if ((t->kind != hir::TypeKind::Struct && t->kind != hir::TypeKind::Generic) ||
            t->name.rfind(kTaggedUnionPrefix, 0) == 0) {
            return nullptr;
        }
        // 構造体の参照キーはconvertPlaceToAddressと同じくモノモーフ化の正準関数で組み立てる
        std::string key = t->name;
        if (!t->type_args.empty() && key.find("__") == std::string::npos &&
            key.find('$') == std::string::npos) {
            key =
                cm::ast::typekey::struct_key_from_tree(key.substr(0, key.find('<')), t->type_args);
        }
        auto it = structDefs.find(key);
        if (it == structDefs.end() || !it->second || proj.field_id >= it->second->fields.size()) {
            return nullptr;
        }
        t = it->second->fields[proj.field_id].type;
    }
    if (t) {
        if (auto resolved = resolveTypeAlias(t)) {
            t = resolved;
        }
    }
    if (!t || t->kind != hir::TypeKind::Struct) {
        return nullptr;
    }
    if (t->name.rfind(kTaggedUnionPrefix, 0) == 0) {
        return t;
    }
    // 構造体フィールド経由のユニオンは元のenum名のまま届くため、enum定義から__TaggedUnion_名の型へ引き直す
    const auto* enumDef = lookupEnumDefByTypeName(t->name);
    if (!enumDef || !enumDef->is_tagged_union()) {
        return nullptr;
    }
    auto tagged = std::make_shared<hir::Type>(hir::TypeKind::Struct);
    tagged->name = kTaggedUnionPrefix + enumDef->name;
    tagged->type_args = t->type_args;
    return tagged;
}

/// Assign文の変換本体（分離元のswitch脱出用breakはreturnに置換済み）
void MIRToLLVM::convertAssignStatement(const mir::MirStatement::AssignData& assign) {
    // 初期化子をinitializerへ畳み込み済みのconstグローバルにはmainエントリの初期化storeを発行しない（B1修正）。
    // rodataに配置されたconstantへのstoreはO0でSIGBUS、最適化時は読み出しとの順序保証がなく誤値になる。
    // constグローバルへの代入は型検査で拒否されるため、ここへ到達するstoreは初期化経路のみでありrvalueは副作用を持たない
    if (currentMIRFunction && assign.place.local < currentMIRFunction->locals.size()) {
        const auto& destLocal = currentMIRFunction->locals[assign.place.local];
        if (destLocal.is_global && constFoldedGlobals.count(destLocal.name) > 0) {
            return;
        }
    }
    // interface値のアドレス取得（&sh）: fat pointerのコピーとして扱う。
    // 具象→interfaceのupcast（fat pointer構築）はMIRのiface_upcast Cast構築物へ一元化済みのため、
    // 旧来のassign認識（値upcast・ポインタupcast・射影スロットupcast）はここには存在しない（coercion第2段）
    if (assign.place.projections.empty() && currentMIRFunction &&
        assign.place.local < currentMIRFunction->locals.size()) {
        const auto& destType = currentMIRFunction->locals[assign.place.local].type;
        if (destType && destType->kind == hir::TypeKind::Pointer && destType->element_type &&
            destType->element_type->kind == hir::TypeKind::Struct &&
            isInterfaceType(destType->element_type->name) &&
            assign.rvalue->kind == mir::MirRvalue::Ref) {
            auto& refData2 = std::get<mir::MirRvalue::RefData>(assign.rvalue->data);
            const auto& rp = refData2.place;
            if (rp.projections.empty() && rp.local < currentMIRFunction->locals.size()) {
                const auto& st = currentMIRFunction->locals[rp.local].type;
                if (st && st->kind == hir::TypeKind::Struct && isInterfaceType(st->name) &&
                    locals[rp.local]) {
                    auto fatType = getInterfaceFatPtrType(st->name);
                    llvm::Value* fatVal = locals[rp.local];
                    if (fatVal->getType()->isPointerTy()) {
                        fatVal = builder->CreateLoad(fatType, fatVal, "iface_copy");
                    }
                    if (allocatedLocals.count(assign.place.local) > 0 &&
                        locals[assign.place.local]) {
                        builder->CreateStore(fatVal, locals[assign.place.local]);
                    } else {
                        locals[assign.place.local] = fatVal;
                    }
                    return;
                }
            }
        }
    }

    // Tagged Unionペイロード読み込みの特別処理
    // rvalueがUse/Copyで、ソースがTagged Unionのfield[1]かつターゲットが構造体の場合
    // memcpyを使用して直接コピー
    if (assign.rvalue->kind == mir::MirRvalue::Use) {
        auto& useData = std::get<mir::MirRvalue::UseData>(assign.rvalue->data);
        if (useData.operand && (useData.operand->kind == mir::MirOperand::Copy ||
                                useData.operand->kind == mir::MirOperand::Move)) {
            auto& srcPlace = std::get<mir::MirPlace>(useData.operand->data);

            // ソースがTagged Unionのfield[1]か確認（ポインタ越し・構造体フィールドのユニオンも含む）。
            // 以下は代入先をローカルそのものとして書き込むため、射影なしのローカルへの代入に限る
            const bool isSrcTaggedUnionPayload =
                assign.place.projections.empty() && taggedUnionOfPayloadPlace(srcPlace) != nullptr;

            // ターゲットが構造体型か確認
            bool isTargetStruct = false;
            hir::TypePtr targetType = nullptr;
            if (currentMIRFunction && assign.place.local < currentMIRFunction->locals.size()) {
                targetType = currentMIRFunction->locals[assign.place.local].type;
                if (targetType && targetType->kind == hir::TypeKind::Struct) {
                    isTargetStruct = true;
                }
            }

            // Tagged Unionペイロードからの値コピー
            if (isSrcTaggedUnionPayload) {
                if (isTargetStruct) {
                    // 構造体ペイロード → memcpyで直接コピー
                    auto srcAddr = convertPlaceToAddress(srcPlace);

                    // ターゲットアドレス（構造体ローカル）
                    auto destAddr = locals[assign.place.local];
                    if (!destAddr && allocatedLocals.count(assign.place.local) > 0) {
                        destAddr = locals[assign.place.local];
                    }

                    if (srcAddr && destAddr) {
                        // 構造体サイズを取得
                        auto llvmTargetType = convertType(targetType);
                        auto dataLayout = module->getDataLayout();
                        auto structSize = dataLayout.getTypeAllocSize(llvmTargetType);

                        // memcpy: dest=構造体ローカル, src=i8配列, size=構造体サイズ
                        builder->CreateMemCpy(destAddr, llvm::MaybeAlign(), srcAddr,
                                              llvm::MaybeAlign(), structSize);
                        return;
                    }
                } else if (targetType) {
                    // 非構造体ペイロード（string/ptr/int等）
                    // ペイロードバイト配列からターゲット型でロード
                    auto srcAddr = convertPlaceToAddress(srcPlace);
                    if (srcAddr) {
                        auto llvmTargetType = convertType(targetType);
                        auto loadVal = builder->CreateLoad(llvmTargetType, srcAddr, "payload_load");

                        auto destAddr = locals[assign.place.local];
                        if (destAddr && allocatedLocals.count(assign.place.local) > 0) {
                            // allocaモード: load→store
                            builder->CreateStore(loadVal, destAddr);
                        } else {
                            // SSAモード（string等allocaなし）: 直接値を設定
                            locals[assign.place.local] = loadVal;
                        }
                        return;
                    }
                }
            }
        }
    }

    auto rvalue = convertRvalue(*assign.rvalue);

    if (rvalue) {
        // 関数参照の特別処理
        // 投影がある場合（構造体の関数型フィールドへの代入 ops.apply = f 等）はこのショートカットを使わず、
        // 通常のstore経路で関数ポインタをフィールドへ書き込む（ここでlocalsを上書きすると構造体ローカルのスロット自体が関数値に化けて後続のフィールドアクセスが壊れる）
        if (llvm::isa<llvm::Function>(rvalue) && assign.place.projections.empty()) {
            // Function*の場合、直接localsに格納（allocaせずにSSA形式で扱う）
            locals[assign.place.local] = rvalue;
            // 確認: 実際に格納されたか
            if (cm::debug::debug_mode() && currentMIRFunction &&
                currentMIRFunction->name == "main") {
                auto func = llvm::cast<llvm::Function>(rvalue);
                debug_msg("MIR", "Stored function '" + func->getName().str() + "' to local " +
                                     std::to_string(assign.place.local) +
                                     " (locals.size=" + std::to_string(locals.size()) + ")");
                // local 2の状態を確認
                if (locals.size() > 2 && locals[2]) {
                    debug_msg("MIR",
                              "Local 2 is now: " + std::string(llvm::isa<llvm::Function>(locals[2])
                                                                   ? "Function"
                                                                   : "Other"));
                }
            }
            return;
        }

        // projectionsがある場合（構造体フィールドなど）は常にstoreが必要
        bool hasProjections = !assign.place.projections.empty();

        // allocaされた変数かどうかをチェック
        bool isAllocated = allocatedLocals.count(assign.place.local) > 0;

        // 関数ポインタのSSA形式での代入も処理
        if (!hasProjections && !isAllocated) {
            // SSA形式の変数への代入（関数ポインタ等）
            locals[assign.place.local] = rvalue;
            return;
        }

        if (hasProjections || isAllocated) {
            // Placeに値を格納
            auto addr = convertPlaceToAddress(assign.place);

            if (addr) {
                // ターゲット型を取得（allocaまたはGEPの場合）
                llvm::Type* targetType = nullptr;
                if (auto alloca = llvm::dyn_cast<llvm::AllocaInst>(addr)) {
                    targetType = alloca->getAllocatedType();
                } else if (auto gep = llvm::dyn_cast<llvm::GetElementPtrInst>(addr)) {
                    targetType = gep->getResultElementType();
                }

                // Derefプロジェクションがある場合、MIRの型情報から要素型を取得
                bool hasDeref = false;
                hir::TypePtr derefTargetType = nullptr;
                for (const auto& proj : assign.place.projections) {
                    if (proj.kind == mir::ProjectionKind::Deref) {
                        hasDeref = true;
                        break;
                    }
                }

                // Tagged Unionペイロードへの書き込み（ポインタ越し・構造体フィールドのユニオンも含む）。
                // ペイロード領域はGEPの結果型（i8配列）のまま扱う（射影の型を辿るとユニオン自体の型になり、ペイロード領域を越えて書き込む）
                const hir::TypePtr payloadUnionType = taggedUnionOfPayloadPlace(assign.place);

                if (hasDeref && !payloadUnionType && currentMIRFunction &&
                    assign.place.local < currentMIRFunction->locals.size()) {
                    auto& local = currentMIRFunction->locals[assign.place.local];
                    // プロジェクションチェーンを辿って最終的なターゲット型を取得
                    hir::TypePtr currentType = local.type;
                    for (size_t projIdx = 0; projIdx < assign.place.projections.size(); ++projIdx) {
                        const auto& proj = assign.place.projections[projIdx];
                        if (!currentType)
                            break;
                        if (proj.kind == mir::ProjectionKind::Deref) {
                            if (currentType->kind == hir::TypeKind::Pointer &&
                                currentType->element_type) {
                                currentType = currentType->element_type;
                            }
                        } else if (proj.kind == mir::ProjectionKind::Index) {
                            // デリファレンス直後の添字は格納先の要素型へ進める（(*pp)[i]・指す先の固定長配列の要素）。
                            // ポインタ演算の添字（p[i] = *(p + i)）は指す先の型のまま。それ以外の添字は従来どおり型を変えない
                            const auto derefIndex =
                                classifyDerefIndex(assign.place, projIdx, currentType);
                            if (derefIndex == DerefIndexKind::PointeeArray ||
                                derefIndex == DerefIndexKind::PointeePointer) {
                                currentType = resolveTypeAlias(currentType)->element_type;
                            }
                        } else if (proj.kind == mir::ProjectionKind::Field) {
                            if (currentType->kind == hir::TypeKind::Struct) {
                                // ジェネリック構造体の場合、型引数を考慮した名前を生成
                                std::string structLookupName = currentType->name;
                                if (!currentType->type_args.empty()) {
                                    for (const auto& typeArg : currentType->type_args) {
                                        if (typeArg) {
                                            structLookupName += "__";
                                            if (typeArg->kind == hir::TypeKind::Struct) {
                                                structLookupName += typeArg->name;
                                            } else {
                                                switch (typeArg->kind) {
                                                    case hir::TypeKind::Int:
                                                        structLookupName += "int";
                                                        break;
                                                    case hir::TypeKind::UInt:
                                                        structLookupName += "uint";
                                                        break;
                                                    case hir::TypeKind::Long:
                                                        structLookupName += "long";
                                                        break;
                                                    case hir::TypeKind::ULong:
                                                        structLookupName += "ulong";
                                                        break;
                                                    case hir::TypeKind::Float:
                                                        structLookupName += "float";
                                                        break;
                                                    case hir::TypeKind::Double:
                                                        structLookupName += "double";
                                                        break;
                                                    case hir::TypeKind::Bool:
                                                        structLookupName += "bool";
                                                        break;
                                                    case hir::TypeKind::Char:
                                                        structLookupName += "char";
                                                        break;
                                                    case hir::TypeKind::String:
                                                        structLookupName += "string";
                                                        break;
                                                    default:
                                                        if (!typeArg->name.empty()) {
                                                            structLookupName += typeArg->name;
                                                        }
                                                        break;
                                                }
                                            }
                                        }
                                    }
                                }
                                auto structIt = structDefs.find(structLookupName);
                                if (structIt != structDefs.end() &&
                                    proj.field_id < structIt->second->fields.size()) {
                                    currentType = structIt->second->fields[proj.field_id].type;
                                }
                            }
                        }
                    }
                    // 最終的な型（フィールドの型など）を使用
                    if (currentType) {
                        targetType = convertType(currentType);
                    }
                }

                auto sourceType = rvalue->getType();

                if (targetType) {
                    // sourceがポインタで、targetが構造体の場合（構造体のコピー）
                    // 重要: rvalueがalloca（スタック上のアドレス）の場合のみloadする
                    // rvalueがポインタ値（nullポインタを含む）の場合はloadしてはいけない
                    bool isRvalueAlloca = llvm::isa<llvm::AllocaInst>(rvalue);
                    if (sourceType->isPointerTy() && targetType->isStructTy() && isRvalueAlloca) {
                        // C14: しきい値超の集約はload/storeの第一級集約コピーにせずmemcpyで転写する
                        // （第一級集約コピーはO2のSROA/instcombineが全要素をSSA展開し、
                        // int[16384]フィールドで24秒/6.4GBに達する二次爆発の原因だった）
                        const auto& dataLayout = module->getDataLayout();
                        const uint64_t copySize = dataLayout.getTypeAllocSize(targetType);
                        constexpr uint64_t kAggregateMemcpyThreshold = 128;
                        if (copySize >= kAggregateMemcpyThreshold && addr != rvalue) {
                            builder->CreateMemCpy(addr, llvm::MaybeAlign(), rvalue,
                                                  llvm::MaybeAlign(), copySize);
                            return;
                        }
                        // ポインタからロードして構造体値を取得
                        rvalue = builder->CreateLoad(targetType, rvalue, "struct_load");
                        sourceType = rvalue->getType();
                    }
                    // sourceがポインタで、targetがプリミティブ整数型の場合
                    // (プリミティブ型implメソッドのselfコピー: i8* -> i32)
                    else if (sourceType->isPointerTy() && targetType->isIntegerTy() &&
                             targetType->getIntegerBitWidth() >= 8) {
                        // i8*をtargetType*にキャストしてload
                        auto targetPtrType = llvm::PointerType::get(targetType, 0);
                        auto castedPtr = builder->CreateBitCast(rvalue, targetPtrType, "prim_cast");
                        rvalue = builder->CreateLoad(targetType, castedPtr, "prim_load");
                        sourceType = rvalue->getType();
                    }
                    // sourceがポインタで、targetが浮動小数点型の場合
                    else if (sourceType->isPointerTy() && targetType->isFloatingPointTy()) {
                        auto targetPtrType = llvm::PointerType::get(targetType, 0);
                        auto castedPtr =
                            builder->CreateBitCast(rvalue, targetPtrType, "float_cast");
                        rvalue = builder->CreateLoad(targetType, castedPtr, "float_load");
                        sourceType = rvalue->getType();
                    }

                    // i1からi8への変換が必要な場合（bool値の格納）
                    if (sourceType->isIntegerTy(1) && targetType->isIntegerTy(8)) {
                        rvalue = builder->CreateZExt(rvalue, ctx.getI8Type(), "bool_ext");
                    }
                    // i1からの拡張は常にゼロ拡張
                    else if (sourceType->isIntegerTy(1) && targetType->isIntegerTy()) {
                        rvalue = builder->CreateZExt(rvalue, targetType, "bool_zext");
                    }
                    // 整数型間の変換
                    else if (sourceType->isIntegerTy() && targetType->isIntegerTy()) {
                        auto sourceBits = sourceType->getIntegerBitWidth();
                        auto targetBits = targetType->getIntegerBitWidth();
                        if (sourceBits > targetBits) {
                            // 縮小変換 (例: i32 -> i8, i32 -> i16)
                            rvalue = builder->CreateTrunc(rvalue, targetType, "trunc");
                        } else if (sourceBits < targetBits) {
                            // 拡大変換 (例: i8 -> i32)。符号なしソースはゼロ拡張
                            // （sext固定だとushort(60000)をintローカルへ格納した時点で-5536になる）
                            bool src_unsigned = false;
                            if (assign.rvalue->kind == mir::MirRvalue::Use) {
                                auto& ud = std::get<mir::MirRvalue::UseData>(assign.rvalue->data);
                                if (ud.operand) {
                                    if (auto src_hir = getOperandType(*ud.operand)) {
                                        auto k = src_hir->kind;
                                        src_unsigned =
                                            k == hir::TypeKind::UTiny ||
                                            k == hir::TypeKind::UShort ||
                                            k == hir::TypeKind::UInt || k == hir::TypeKind::ULong ||
                                            k == hir::TypeKind::USize || k == hir::TypeKind::Bool ||
                                            k == hir::TypeKind::Char;
                                    }
                                }
                            }
                            rvalue = src_unsigned ? builder->CreateZExt(rvalue, targetType, "zext")
                                                  : builder->CreateSExt(rvalue, targetType, "sext");
                        }
                    }
                    // 浮動小数点型間の変換
                    else if (sourceType->isFloatingPointTy() && targetType->isFloatingPointTy()) {
                        if (sourceType->isDoubleTy() && targetType->isFloatTy()) {
                            // double -> float
                            rvalue = builder->CreateFPTrunc(rvalue, targetType, "fptrunc");
                        } else if (sourceType->isFloatTy() && targetType->isDoubleTy()) {
                            // float -> double
                            rvalue = builder->CreateFPExt(rvalue, targetType, "fpext");
                        }
                    }
                    // LLVM 14+: opaque pointersではポインタ間のBitCastは不要すべてのポインタは単に ptr 型
                    else if (sourceType->isPointerTy() && targetType->isPointerTy()) {
                        // opaque pointersでは何もしない
                        // rvalueはそのまま使用可能
                    }
                }

                // LLVM 14+対応: ポインタ型の場合は、すべてopaque pointerとして扱う
                // 型検証を追加して安全にstore
                if (addr && rvalue) {
                    // Deref時: アドレスをターゲット型のポインタにbitcast
                    // LLVM 14 typed pointers modeでは、store先のポインタ型とrvalueの型が一致する必要がある
                    if (hasDeref && targetType && !targetType->isPointerTy()) {
                        auto targetPtrType = llvm::PointerType::get(targetType, 0);
                        if (addr->getType() != targetPtrType) {
                            addr = builder->CreateBitCast(addr, targetPtrType, "typed_ptr");
                        }
                    }
                    // LLVM 14+: opaque pointerでは型情報をMIRから取得する必要がある
                    // 正しい型でストアするため、必要に応じてキャストを行う

                    // MIRの型情報からstore先の型を取得
                    hir::TypePtr targetType = nullptr;

                    // Placeから型情報を取得
                    if (assign.place.local < currentMIRFunction->locals.size()) {
                        auto& local = currentMIRFunction->locals[assign.place.local];
                        targetType = local.type;

                        // プロジェクションがある場合、最終的な型を取得
                        for (const auto& proj : assign.place.projections) {
                            if (!targetType)
                                break;

                            switch (proj.kind) {
                                case mir::ProjectionKind::Field:
                                    if (targetType->kind == hir::TypeKind::Struct) {
                                        // ジェネリック構造体の場合、型引数を考慮した名前を生成
                                        std::string structLookupName = targetType->name;
                                        if (!targetType->type_args.empty()) {
                                            for (const auto& typeArg : targetType->type_args) {
                                                if (typeArg) {
                                                    structLookupName += "__";
                                                    if (typeArg->kind == hir::TypeKind::Struct) {
                                                        structLookupName += typeArg->name;
                                                    } else {
                                                        switch (typeArg->kind) {
                                                            case hir::TypeKind::Int:
                                                                structLookupName += "int";
                                                                break;
                                                            case hir::TypeKind::UInt:
                                                                structLookupName += "uint";
                                                                break;
                                                            case hir::TypeKind::Long:
                                                                structLookupName += "long";
                                                                break;
                                                            case hir::TypeKind::ULong:
                                                                structLookupName += "ulong";
                                                                break;
                                                            case hir::TypeKind::Float:
                                                                structLookupName += "float";
                                                                break;
                                                            case hir::TypeKind::Double:
                                                                structLookupName += "double";
                                                                break;
                                                            case hir::TypeKind::Bool:
                                                                structLookupName += "bool";
                                                                break;
                                                            case hir::TypeKind::Char:
                                                                structLookupName += "char";
                                                                break;
                                                            case hir::TypeKind::String:
                                                                structLookupName += "string";
                                                                break;
                                                            default:
                                                                if (!typeArg->name.empty()) {
                                                                    structLookupName +=
                                                                        typeArg->name;
                                                                }
                                                                break;
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                        auto structDefIt = structDefs.find(structLookupName);
                                        if (structDefIt != structDefs.end() &&
                                            proj.field_id < structDefIt->second->fields.size()) {
                                            targetType =
                                                structDefIt->second->fields[proj.field_id].type;
                                        }
                                    }
                                    break;
                                case mir::ProjectionKind::Deref:
                                    targetType = targetType->element_type;
                                    break;
                                case mir::ProjectionKind::Index:
                                    targetType = targetType->element_type;
                                    break;
                            }
                        }
                    }

                    // ポインタ型同士の場合、型が異なればキャストを行う
                    if (targetType && targetType->kind == hir::TypeKind::Pointer &&
                        rvalue->getType()->isPointerTy()) {
                        // allocaされたポインタ変数にポインタ値を格納する場合
                        // addrは i8** 型、rvalueは具体的なポインタ型（例：i32*）
                        // rvalueを i8* にビットキャストしてから格納
                        if (rvalue->getType() != ctx.getPtrType()) {
                            rvalue = builder->CreateBitCast(rvalue, ctx.getPtrType(), "ptr_cast");
                        }
                    }

                    // Tagged Unionペイロードへの書き込みを検出
                    // field[1]への書き込みで、ターゲットがi8配列の場合はmemcpyを使用
                    const bool isTaggedUnionPayload = payloadUnionType != nullptr;

                    // rvalueが構造体値、またはallocaポインタで構造体を指す場合
                    bool isStructPayload = rvalue->getType()->isStructTy();
                    llvm::Type* structType = nullptr;
                    if (!isStructPayload && rvalue->getType()->isPointerTy()) {
                        if (auto* allocaInst = llvm::dyn_cast<llvm::AllocaInst>(rvalue)) {
                            if (allocaInst->getAllocatedType()->isStructTy()) {
                                isStructPayload = true;
                                structType = allocaInst->getAllocatedType();
                            }
                        }
                    }
                    if (!structType && isStructPayload) {
                        structType = rvalue->getType();
                    }

                    // Index projectionがあるか確認（配列要素への代入）
                    bool hasIndexProjection = false;
                    for (const auto& proj : assign.place.projections) {
                        if (proj.kind == mir::ProjectionKind::Index) {
                            hasIndexProjection = true;
                            break;
                        }
                    }

                    // 構造体代入でmemcpyを使用する条件:
                    // 1. Tagged Unionペイロードへの書き込み
                    bool needsStructCopy =
                        (isTaggedUnionPayload && isStructPayload && structType) ||
                        (hasIndexProjection && isStructPayload && structType);

                    if (needsStructCopy) {
                        // 構造体ペイロードの場合: memcpyを使用
                        llvm::Value* srcPtr = rvalue;
                        if (!rvalue->getType()->isPointerTy()) {
                            // 一時的なallocaを作成してstoreし、そのポインタを使用
                            auto tempAlloca =
                                builder->CreateAlloca(rvalue->getType(), nullptr, "tmp_payload");
                            builder->CreateStore(rvalue, tempAlloca);
                            srcPtr = tempAlloca;
                        }

                        // ペイロードサイズを取得
                        auto dataLayout = module->getDataLayout();
                        auto payloadSize = dataLayout.getTypeAllocSize(structType);

                        // memcpy: dest=addr, src=srcPtr, size=payloadSize
                        builder->CreateMemCpy(addr, llvm::MaybeAlign(), srcPtr, llvm::MaybeAlign(),
                                              payloadSize);
                    } else {
                        // 通常のStore操作を実行

                        // Tagged Unionペイロードへの書き込み:
                        // ペイロードフィールドはi8[N]配列。プリミティブ値(i32等)の場合、配列全体がストアされず上位バイトにゴミが残る。
                        // → ストア前にペイロード領域をゼロクリアして安全性を確保
                        if (isTaggedUnionPayload && addr) {
                            // ペイロードi8配列のサイズを取得
                            // addrはGEPでfield[1]を指すポインタ
                            uint64_t payloadSize = 8;  // デフォルト8バイト
                            auto llvmStructType = convertType(payloadUnionType);
                            if (llvmStructType && llvmStructType->isStructTy()) {
                                auto structTy = llvm::cast<llvm::StructType>(llvmStructType);
                                if (structTy->getNumElements() >= 2) {
                                    auto payloadFieldType = structTy->getElementType(1);
                                    auto dataLayout = module->getDataLayout();
                                    payloadSize = dataLayout.getTypeAllocSize(payloadFieldType);
                                }
                            }
                            // ペイロード領域をゼロクリア
                            builder->CreateMemSet(addr, llvm::ConstantInt::get(ctx.getI8Type(), 0),
                                                  payloadSize, llvm::MaybeAlign());

                            // ペイロード値のビット幅がペイロード領域より小さい場合、ゼロ拡張して全バイトを定義済みにする
                            // 例: Result<ulong, long>::Ok(0) で i32(0) → i64(0) に拡張
                            // これによりLLVM最適化がmemset+storeをconstant phiに畳み込む際にundefinedバイトが生成されない
                            if (rvalue->getType()->isIntegerTy() && payloadSize > 0) {
                                unsigned valueBits = rvalue->getType()->getIntegerBitWidth();
                                unsigned payloadBits = static_cast<unsigned>(payloadSize * 8);
                                if (valueBits < payloadBits) {
                                    rvalue = builder->CreateZExt(
                                        rvalue,
                                        llvm::IntegerType::get(ctx.getContext(), payloadBits),
                                        "payload_zext");
                                }
                            }
                        }

                        // 構造体値の代入でソースが一時構造体のalloca（アドレス）の場合、
                        // ポインタ値をstoreせず構造体本体をmemcpyする
                        // （グローバル構造体の初期化代入で一時のアドレスが書き込まれていた）
                        // インターフェース値もfat pointer {data, vtable} の集約として同様にコピーする（upcastはMIRのiface_upcastで構築済みのため、ソースは常にfat pointerの一時である）
                        // 除外するとグローバル・staticのインターフェース値へ一時のアドレスが書き込まれ、ディスパッチがゴミvtableを読んでクラッシュしていた
                        bool storedAsStructCopy = false;
                        const bool target_is_aggregate =
                            targetType && (targetType->kind == hir::TypeKind::Struct ||
                                           targetType->kind == hir::TypeKind::Union ||
                                           (targetType->kind == hir::TypeKind::Array &&
                                            targetType->array_size.has_value()));
                        if (target_is_aggregate && rvalue->getType()->isPointerTy() &&
                            llvm::isa<llvm::AllocaInst>(rvalue)) {
                            auto llvmAggTy = convertType(targetType);
                            if (llvmAggTy && (llvmAggTy->isStructTy() || llvmAggTy->isArrayTy())) {
                                auto copySize = module->getDataLayout().getTypeAllocSize(llvmAggTy);
                                builder->CreateMemCpy(addr, llvm::MaybeAlign(), rvalue,
                                                      llvm::MaybeAlign(), copySize);
                                storedAsStructCopy = true;
                            }
                        }

                        // BUG修正(v0.14.2): asm入出力で参照される変数のみvolatileにする
                        if (!storedAsStructCopy) {
                            auto* storeInst = builder->CreateStore(rvalue, addr);
                            if (isAllocated && asmReferencedLocals.count(assign.place.local) > 0) {
                                storeInst->setVolatile(true);
                            }
                        }
                    }
                }
            } else {
                // addr取得失敗: フォールバックとしてlocalsに直接格納（SSA形式）
                locals[assign.place.local] = rvalue;
            }
        } else {
            // SSA形式：allocaがない変数に直接値を格納
            locals[assign.place.local] = rvalue;
        }
    }
}

}  // namespace cm::codegen::llvm_backend
