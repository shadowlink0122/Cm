/// @file print_codegen.cpp
/// @brief Print/Format関連のコード生成
/// terminator.cppから分離したprint/println/format処理

#include "internal/base/debug.hpp"
#include "internal/syntax/ast/typedef.hpp"
#include "mir_to_llvm.hpp"

#include <iostream>
#include <string>
#include <utility>
#include <vector>

namespace cm::codegen::llvm_backend {

// ============================================================
// Helper: 値を文字列に変換
// ============================================================

llvm::Value* MIRToLLVM::generateValueToString(llvm::Value* value, const hir::TypePtr& hirType) {
    auto valueType = value->getType();

    if (valueType->isPointerTy()) {
        // 既に文字列
        return value;
    }

    if (valueType->isIntegerTy()) {
        auto intType = llvm::cast<llvm::IntegerType>(valueType);
        bool isBoolType = hirType && hirType->kind == hir::TypeKind::Bool;
        bool isCharType = hirType && hirType->kind == hir::TypeKind::Char;
        // usizeも符号なし表示（USize漏れで2^63以上が符号付き表示になっていた）
        bool isUnsigned =
            hirType &&
            (hirType->kind == hir::TypeKind::UTiny || hirType->kind == hir::TypeKind::UShort ||
             hirType->kind == hir::TypeKind::UInt || hirType->kind == hir::TypeKind::ULong ||
             hirType->kind == hir::TypeKind::USize);

        if (isBoolType) {
            auto boolVal = value;
            if (intType->getBitWidth() != 8) {
                boolVal = builder->CreateTrunc(value, ctx.getI8Type());
            }
            auto formatFunc = module->getOrInsertFunction(
                "cm_format_bool",
                llvm::FunctionType::get(ctx.getPtrType(), {ctx.getI8Type()}, false));
            return builder->CreateCall(formatFunc, {boolVal});
        }

        if (isCharType) {
            auto charVal = value;
            if (intType->getBitWidth() != 8) {
                charVal = builder->CreateTrunc(value, ctx.getI8Type());
            }
            auto formatFunc = module->getOrInsertFunction(
                "cm_format_char",
                llvm::FunctionType::get(ctx.getPtrType(), {ctx.getI8Type()}, false));
            return builder->CreateCall(formatFunc, {charVal});
        }

        // 整数型: 64bit整数は専用のフォーマット関数を使用
        unsigned srcBits = intType->getBitWidth();
        if (srcBits > 32) {
            // 64bit整数: cm_format_long / cm_format_ulong を使用
            auto longVal = value;
            if (srcBits != 64) {
                if (srcBits < 64) {
                    longVal = isUnsigned ? builder->CreateZExt(value, ctx.getI64Type())
                                         : builder->CreateSExt(value, ctx.getI64Type());
                } else {
                    longVal = builder->CreateTrunc(value, ctx.getI64Type());
                }
            }
            auto formatFunc = module->getOrInsertFunction(
                isUnsigned ? "cm_format_ulong" : "cm_format_long",
                llvm::FunctionType::get(ctx.getPtrType(), {ctx.getI64Type()}, false));
            return builder->CreateCall(formatFunc, {longVal});
        } else {
            // 32bit以下: cm_format_int / cm_format_uint を使用
            auto intVal = value;
            if (srcBits != 32) {
                if (srcBits < 32) {
                    intVal = isUnsigned ? builder->CreateZExt(value, ctx.getI32Type())
                                        : builder->CreateSExt(value, ctx.getI32Type());
                }
            }
            auto formatFunc = module->getOrInsertFunction(
                isUnsigned ? "cm_format_uint" : "cm_format_int",
                llvm::FunctionType::get(ctx.getPtrType(), {ctx.getI32Type()}, false));
            return builder->CreateCall(formatFunc, {intVal});
        }
    }

    if (valueType->isFloatingPointTy()) {
        // float値はdoubleへ昇格させず型専用のランタイム関数へ渡す（
        // 昇格すると型情報が失われ、値ベース判定ではfloat精度とdouble精度を正しく選べない）
        if (valueType->isFloatTy()) {
            auto formatFunc = module->getOrInsertFunction(
                "cm_format_float",
                llvm::FunctionType::get(ctx.getPtrType(), {ctx.getF32Type()}, false));
            return builder->CreateCall(formatFunc, {value});
        }
        auto formatFunc = module->getOrInsertFunction(
            "cm_format_double",
            llvm::FunctionType::get(ctx.getPtrType(), {ctx.getF64Type()}, false));
        return builder->CreateCall(formatFunc, {value});
    }

    // 未対応の型
    return builder->CreateGlobalStringPtr("<?>");
}

// ============================================================
// Helper: フォーマット置換を生成
// ============================================================

llvm::Value* MIRToLLVM::generateFormatReplace(llvm::Value* currentStr, llvm::Value* value,
                                              const hir::TypePtr& hirType) {
    auto valueType = value->getType();

    // HIR型がPointer型の場合、ポインタを16進数で表示
    // ただし、value自体がプリミティブ型（整数、浮動小数点）の場合は除外（プリミティブimplのself参照がポインタ経由で渡されるケース）
    if (hirType && hirType->kind == hir::TypeKind::Pointer &&
        (valueType->isPointerTy() ||
         (valueType->isIntegerTy() && valueType->getIntegerBitWidth() == 64))) {
        // ポインタを整数（64ビット）にキャストして16進数表示
        llvm::Value* ptrAsInt = nullptr;
        if (value->getType()->isPointerTy()) {
            ptrAsInt = builder->CreatePtrToInt(value, ctx.getI64Type(), "ptr_to_int");
        } else if (value->getType()->isIntegerTy()) {
            // すでに整数の場合（アドレス演算子の結果など）
            ptrAsInt = value;
        } else {
            return currentStr;
        }

        // cm_format_replace_ptr を使用してポインタをフォーマット
        // デフォルトで16進数表示、{:X} で大文字16進数
        auto replaceFunc = module->getOrInsertFunction(
            "cm_format_replace_ptr",
            llvm::FunctionType::get(ctx.getPtrType(), {ctx.getPtrType(), ctx.getI64Type()}, false));
        auto result = builder->CreateCall(replaceFunc, {currentStr, ptrAsInt});
        return result;
    }

    // タグ付きユニオン値: 実行時タグで分岐し、有効なバリアントの値として整形する（従来は未対応型として素通りし、プレースホルダが空になっていた）
    // 値は集約（{i32, [N x i8]}）またはそのポインタの両形式で届く
    {
        auto resolvedU = resolveTypeAlias(hirType);
        if (resolvedU && resolvedU->kind == hir::TypeKind::Union) {
            auto variants = ast::union_variant_types(resolvedU);
            auto* unionTy = llvm::dyn_cast<llvm::StructType>(convertType(resolvedU));
            if (!variants.empty() && unionTy &&
                (valueType->isPointerTy() || valueType == unionTy)) {
                llvm::Value* alloca = nullptr;
                if (valueType->isPointerTy()) {
                    alloca = value;
                } else {
                    alloca = builder->CreateAlloca(unionTy, nullptr, "union_fmt_tmp");
                    builder->CreateStore(value, alloca);
                }
                auto* tagPtr = builder->CreateStructGEP(unionTy, alloca, 0, "ufmt_tag_ptr");
                auto* tagVal = builder->CreateLoad(ctx.getI32Type(), tagPtr, "ufmt_tag");
                auto* payloadGEP = builder->CreateStructGEP(unionTy, alloca, 1, "ufmt_payload");

                auto* func = builder->GetInsertBlock()->getParent();
                auto* mergeBB = llvm::BasicBlock::Create(ctx.getContext(), "ufmt.merge", func);
                std::vector<std::pair<llvm::Value*, llvm::BasicBlock*>> incoming;

                for (size_t vi = 0; vi < variants.size(); ++vi) {
                    auto& vt = variants[vi];
                    auto* matchBB = llvm::BasicBlock::Create(ctx.getContext(), "ufmt.case", func);
                    auto* nextBB = llvm::BasicBlock::Create(ctx.getContext(), "ufmt.next", func);
                    auto* isMatch = builder->CreateICmpEQ(
                        tagVal, llvm::ConstantInt::get(ctx.getI32Type(), static_cast<int32_t>(vi)),
                        "ufmt.is_case");
                    builder->CreateCondBr(isMatch, matchBB, nextBB);

                    builder->SetInsertPoint(matchBB);
                    llvm::Value* branchStr = nullptr;
                    auto* vLLVM = vt ? convertType(vt) : nullptr;
                    if (vLLVM && !vLLVM->isStructTy() && !vLLVM->isArrayTy()) {
                        auto* payloadAsType = builder->CreateBitCast(
                            payloadGEP, llvm::PointerType::get(vLLVM, 0), "ufmt_payload_as");
                        auto* vVal = builder->CreateLoad(vLLVM, payloadAsType, "ufmt_val");
                        branchStr = generateFormatReplace(currentStr, vVal, vt);
                    } else {
                        // 構造体バリアント等の詳細表示は未対応（プレースホルダのみ消費）
                        auto* structStr = builder->CreateGlobalStringPtr("<struct>");
                        auto replaceFunc = module->getOrInsertFunction(
                            "cm_format_replace",
                            llvm::FunctionType::get(ctx.getPtrType(),
                                                    {ctx.getPtrType(), ctx.getPtrType()}, false));
                        branchStr = builder->CreateCall(replaceFunc, {currentStr, structStr});
                    }
                    incoming.push_back({branchStr, builder->GetInsertBlock()});
                    builder->CreateBr(mergeBB);

                    builder->SetInsertPoint(nextBB);
                }

                // どのタグにも一致しない場合（不正なタグ）は "<?>" で置換する
                auto* unknownStr = builder->CreateGlobalStringPtr("<?>");
                auto replaceFunc = module->getOrInsertFunction(
                    "cm_format_replace",
                    llvm::FunctionType::get(ctx.getPtrType(), {ctx.getPtrType(), ctx.getPtrType()},
                                            false));
                auto* defaultStr = builder->CreateCall(replaceFunc, {currentStr, unknownStr});
                incoming.push_back({defaultStr, builder->GetInsertBlock()});
                builder->CreateBr(mergeBB);

                builder->SetInsertPoint(mergeBB);
                auto* phi = builder->CreatePHI(
                    ctx.getPtrType(), static_cast<unsigned>(incoming.size()), "ufmt.result");
                for (auto& [v, bb] : incoming) {
                    phi->addIncoming(v, bb);
                }
                return phi;
            }
        }
    }

    if (valueType->isPointerTy()) {
        // 文字列型（HIRがString型の場合）
        auto replaceFunc = module->getOrInsertFunction(
            "cm_format_replace_string",
            llvm::FunctionType::get(ctx.getPtrType(), {ctx.getPtrType(), ctx.getPtrType()}, false));
        return builder->CreateCall(replaceFunc, {currentStr, value});
    }

    if (valueType->isIntegerTy()) {
        auto intType = llvm::cast<llvm::IntegerType>(valueType);
        bool isBoolType = hirType && hirType->kind == hir::TypeKind::Bool;
        bool isCharType = hirType && hirType->kind == hir::TypeKind::Char;
        // usizeも符号なし表示（USize漏れで2^63以上が符号付き表示になっていた）
        bool isUnsigned =
            hirType &&
            (hirType->kind == hir::TypeKind::UTiny || hirType->kind == hir::TypeKind::UShort ||
             hirType->kind == hir::TypeKind::UInt || hirType->kind == hir::TypeKind::ULong ||
             hirType->kind == hir::TypeKind::USize);

        if (isBoolType) {
            auto boolVal = value;
            if (intType->getBitWidth() != 8) {
                boolVal = builder->CreateTrunc(value, ctx.getI8Type());
            }
            auto formatFunc = module->getOrInsertFunction(
                "cm_format_bool",
                llvm::FunctionType::get(ctx.getPtrType(), {ctx.getI8Type()}, false));
            auto boolStr = builder->CreateCall(formatFunc, {boolVal});
            // 表示文字列（true/false）は文字列と同じく幅・整列・フィルを適用する（既定は左詰め）
            auto replaceFunc = module->getOrInsertFunction(
                "cm_format_replace_string",
                llvm::FunctionType::get(ctx.getPtrType(), {ctx.getPtrType(), ctx.getPtrType()},
                                        false));
            return builder->CreateCall(replaceFunc, {currentStr, boolStr});
        }

        if (isCharType) {
            auto charVal = value;
            if (intType->getBitWidth() != 8) {
                charVal = builder->CreateTrunc(value, ctx.getI8Type());
            }
            auto formatFunc = module->getOrInsertFunction(
                "cm_format_char",
                llvm::FunctionType::get(ctx.getPtrType(), {ctx.getI8Type()}, false));
            auto charStr = builder->CreateCall(formatFunc, {charVal});
            // charは1文字の文字列として幅・整列・フィルを適用する（既定は左詰め、:cは値そのものなので変化なし）
            auto replaceFunc = module->getOrInsertFunction(
                "cm_format_replace_string",
                llvm::FunctionType::get(ctx.getPtrType(), {ctx.getPtrType(), ctx.getPtrType()},
                                        false));
            return builder->CreateCall(replaceFunc, {currentStr, charStr});
        }

        // 整数型
        unsigned srcBits = intType->getBitWidth();

        // 64ビット整数の場合は専用の関数を使用
        if (srcBits > 32) {
            // アドレスやlongの値は64ビットとして処理
            auto longVal = value;
            if (srcBits != 64) {
                if (srcBits < 64) {
                    longVal = isUnsigned ? builder->CreateZExt(value, ctx.getI64Type())
                                         : builder->CreateSExt(value, ctx.getI64Type());
                } else {
                    longVal = builder->CreateTrunc(value, ctx.getI64Type());
                }
            }

            auto replaceFunc = module->getOrInsertFunction(
                isUnsigned ? "cm_format_replace_ulong" : "cm_format_replace_long",
                llvm::FunctionType::get(ctx.getPtrType(), {ctx.getPtrType(), ctx.getI64Type()},
                                        false));
            return builder->CreateCall(replaceFunc, {currentStr, longVal});
        } else {
            // 32ビット以下の場合は従来通り
            auto intVal = value;
            if (srcBits != 32) {
                if (srcBits < 32) {
                    intVal = isUnsigned ? builder->CreateZExt(value, ctx.getI32Type())
                                        : builder->CreateSExt(value, ctx.getI32Type());
                } else {
                    intVal = builder->CreateTrunc(value, ctx.getI32Type());
                }
            }

            auto replaceFunc = module->getOrInsertFunction(
                isUnsigned ? "cm_format_replace_uint" : "cm_format_replace_int",
                llvm::FunctionType::get(ctx.getPtrType(), {ctx.getPtrType(), ctx.getI32Type()},
                                        false));
            return builder->CreateCall(replaceFunc, {currentStr, intVal});
        }
    }

    if (valueType->isFloatingPointTy()) {
        // float値はdoubleへ昇格させず型専用の置換関数へ渡す
        if (valueType->isFloatTy()) {
            auto replaceFunc = module->getOrInsertFunction(
                "cm_format_replace_float",
                llvm::FunctionType::get(ctx.getPtrType(), {ctx.getPtrType(), ctx.getF32Type()},
                                        false));
            return builder->CreateCall(replaceFunc, {currentStr, value});
        }
        auto replaceFunc = module->getOrInsertFunction(
            "cm_format_replace_double",
            llvm::FunctionType::get(ctx.getPtrType(), {ctx.getPtrType(), ctx.getF64Type()}, false));
        return builder->CreateCall(replaceFunc, {currentStr, value});
    }

    // 未対応の型はそのまま返す
    return currentStr;
}

// ============================================================
// cm_println_format / cm_print_format の処理
// ============================================================

void MIRToLLVM::generatePrintFormatCall(const mir::MirTerminator::CallData& callData,
                                        bool isNewline) {
    if (callData.args.size() < 2)
        return;

    // MIR形式: [format_string, arg_count, arg1, arg2, ...]
    auto formatStr = convertOperand(*callData.args[0]);
    llvm::Value* currentStr = formatStr;

    // 引数インデックス2以降が実際の値。
    // プレースホルダ置換を先に行い、{{/}}のエスケープ復元は最後に行う
    // （先にunescapeするとリテラル{a}が置換対象に誤認され、値の挿入位置がずれていた）
    for (size_t i = 2; i < callData.args.size(); ++i) {
        auto value = convertOperand(*callData.args[i]);
        auto hirType = getOperandType(*callData.args[i]);

        // プリミティブimplメソッドのself引数の場合：ポインタからプリミティブ値をロード
        // valueがポインタ型で、hirTypeがPointerで、カレント関数がプリミティブimplメソッドの場合
        if (value->getType()->isPointerTy() && hirType && hirType->kind == hir::TypeKind::Pointer &&
            currentMIRFunction) {
            const std::string& funcName = currentMIRFunction->name;
            size_t dunderPos = funcName.find("__");
            if (dunderPos != std::string::npos) {
                std::string typeName = funcName.substr(0, dunderPos);
                if (typeName == "int" || typeName == "uint" || typeName == "long" ||
                    typeName == "ulong" || typeName == "short" || typeName == "ushort" ||
                    typeName == "float" || typeName == "double" || typeName == "bool" ||
                    typeName == "char") {
                    // selfポインタからプリミティブ値をロード
                    llvm::Type* primType = nullptr;
                    if (typeName == "int" || typeName == "uint") {
                        primType = ctx.getI32Type();
                    } else if (typeName == "long" || typeName == "ulong") {
                        primType = ctx.getI64Type();
                    } else if (typeName == "short" || typeName == "ushort") {
                        primType = ctx.getI16Type();
                    } else if (typeName == "float") {
                        primType = ctx.getF32Type();
                    } else if (typeName == "double") {
                        primType = ctx.getF64Type();
                    } else if (typeName == "bool" || typeName == "char") {
                        primType = ctx.getI8Type();
                    }
                    if (primType) {
                        value = builder->CreateLoad(primType, value, "print_prim_self_load");
                        // hirTypeも更新してプリミティブとして処理されるようにする
                        if (typeName == "int")
                            hirType = hir::make_int();
                        else if (typeName == "uint")
                            hirType = hir::make_uint();
                        else if (typeName == "long")
                            hirType = hir::make_long();
                        else if (typeName == "ulong")
                            hirType = hir::make_ulong();
                        else if (typeName == "short")
                            hirType = hir::make_short();
                        else if (typeName == "ushort")
                            hirType = hir::make_ushort();
                        else if (typeName == "float")
                            hirType = hir::make_float();
                        else if (typeName == "double")
                            hirType = hir::make_double();
                        else if (typeName == "bool")
                            hirType = hir::make_bool();
                        else if (typeName == "char")
                            hirType = hir::make_char();
                    }
                }
            }
        }

        currentStr = generateFormatReplace(currentStr, value, hirType);
    }

    // {{と}}のエスケープ復元（置換後に行う）
    {
        auto unescapeBraces = module->getOrInsertFunction(
            "cm_format_unescape_braces",
            llvm::FunctionType::get(ctx.getPtrType(), {ctx.getPtrType()}, false));
        currentStr = builder->CreateCall(unescapeBraces, {currentStr});
    }

    // 結果を出力
    auto printFunc = module->getOrInsertFunction(
        isNewline ? "cm_println_string" : "cm_print_string",
        llvm::FunctionType::get(ctx.getVoidType(), {ctx.getPtrType()}, false));
    builder->CreateCall(printFunc, {currentStr});
}

// ============================================================
// cm_format_string の処理
// ============================================================

void MIRToLLVM::generateFormatStringCall(const mir::MirTerminator::CallData& callData) {
    if (callData.args.size() < 2)
        return;

    // MIR形式: [format_string, arg_count, arg1, arg2, ...]
    auto formatStr = convertOperand(*callData.args[0]);
    llvm::Value* currentStr = formatStr;

    // 引数インデックス2以降が実際の値。
    // プレースホルダ置換を先に行い、{{/}}のエスケープ復元は最後に行う
    // （先にunescapeするとリテラル{a}が置換対象に誤認され、値の挿入位置がずれていた）
    for (size_t i = 2; i < callData.args.size(); ++i) {
        auto value = convertOperand(*callData.args[i]);
        auto hirType = getOperandType(*callData.args[i]);
        currentStr = generateFormatReplace(currentStr, value, hirType);
    }

    // {{と}}のエスケープ復元
    auto unescapeFunc = module->getOrInsertFunction(
        "cm_format_unescape_braces",
        llvm::FunctionType::get(ctx.getPtrType(), {ctx.getPtrType()}, false));
    currentStr = builder->CreateCall(unescapeFunc, {currentStr});

    // 結果をローカル変数に格納
    if (callData.destination.has_value()) {
        auto destPlace = callData.destination.value();
        auto destLocal = locals[destPlace.local];
        if (destLocal) {
            builder->CreateStore(currentStr, destLocal);
        }
    }
}

// ============================================================
// print/println の処理
// ============================================================

void MIRToLLVM::generatePrintCall(const mir::MirTerminator::CallData& callData, bool isNewline) {
    if (callData.args.empty()) {
        // 引数なしの場合：改行のみ出力
        if (isNewline) {
            auto printFunc = module->getOrInsertFunction(
                "cm_println_string",
                llvm::FunctionType::get(ctx.getVoidType(), {ctx.getPtrType()}, false));
            auto emptyStr = builder->CreateGlobalStringPtr("", "empty_str");
            builder->CreateCall(printFunc, {emptyStr});
        }
        return;
    }

    if (callData.args.size() >= 2) {
        // 複数引数の場合
        auto firstArg = convertOperand(*callData.args[0]);
        auto firstType = firstArg->getType();

        if (firstType->isPointerTy()) {
            // 最初の引数が文字列の場合：フォーマット文字列として処理
            llvm::Value* formattedStr = nullptr;

            // フォーマット指定子（{:}）があるかチェック
            bool hasFormatSpecifiers = false;
            if (auto globalStr =
                    llvm::dyn_cast<llvm::GlobalVariable>(firstArg->stripPointerCasts())) {
                if (globalStr->hasInitializer()) {
                    if (auto constData =
                            llvm::dyn_cast<llvm::ConstantDataArray>(globalStr->getInitializer())) {
                        std::string str = constData->getAsString().str();
                        hasFormatSpecifiers = str.find("{:") != std::string::npos;
                    }
                }
            }

            // WASM用の特別処理（フォーマット指定子がない場合のみ）
            if (ctx.getTargetConfig().target == BuildTarget::Wasm && callData.args.size() >= 3 &&
                callData.args.size() <= 6 && !hasFormatSpecifiers) {
                std::vector<llvm::Value*> stringArgs;
                stringArgs.push_back(firstArg);

                for (size_t i = 2; i < callData.args.size(); ++i) {
                    auto value = convertOperand(*callData.args[i]);
                    auto hirType = getOperandType(*callData.args[i]);
                    auto strValue = generateValueToString(value, hirType);
                    if (strValue) {
                        stringArgs.push_back(strValue);
                    }
                }

                // 引数の数に応じて適切な関数を呼び出す
                const char* funcNames[] = {nullptr, "cm_format_string_1", "cm_format_string_2",
                                           "cm_format_string_3", "cm_format_string_4"};
                size_t numArgs = stringArgs.size() - 1;  // フォーマット文字列を除く

                if (numArgs >= 1 && numArgs <= 4) {
                    std::vector<llvm::Type*> paramTypes(stringArgs.size(), ctx.getPtrType());
                    auto formatFunc = module->getOrInsertFunction(
                        funcNames[numArgs],
                        llvm::FunctionType::get(ctx.getPtrType(), paramTypes, false));
                    formattedStr = builder->CreateCall(formatFunc, stringArgs);
                }
            }

            // WASMで処理されなかった場合は従来の処理
            if (!formattedStr) {
                llvm::Value* currentStr = firstArg;

                // MIR形式: [format_string, arg_count, arg1, arg2, ...]
                size_t startIdx = 2;
                if (callData.args.size() == 2) {
                    startIdx = 1;  // 旧形式
                }

                for (size_t i = startIdx; i < callData.args.size(); ++i) {
                    auto value = convertOperand(*callData.args[i]);
                    auto hirType = getOperandType(*callData.args[i]);
                    currentStr = generateFormatReplace(currentStr, value, hirType);
                }

                formattedStr = currentStr;
            }

            // 出力
            auto printFunc = module->getOrInsertFunction(
                isNewline ? "cm_println_string" : "cm_print_string",
                llvm::FunctionType::get(ctx.getVoidType(), {ctx.getPtrType()}, false));
            builder->CreateCall(printFunc, {formattedStr});
        } else {
            // 最初の引数が文字列でない場合：全ての引数を連結
            llvm::Value* resultStr = builder->CreateGlobalStringPtr("", "concat_str");

            for (size_t i = 0; i < callData.args.size(); ++i) {
                auto value = convertOperand(*callData.args[i]);
                auto hirType = getOperandType(*callData.args[i]);
                auto valueStr = generateValueToString(value, hirType);

                auto concatFunc = module->getOrInsertFunction(
                    "cm_string_concat",
                    llvm::FunctionType::get(ctx.getPtrType(), {ctx.getPtrType(), ctx.getPtrType()},
                                            false));
                resultStr = builder->CreateCall(concatFunc, {resultStr, valueStr});
            }

            auto printFunc = module->getOrInsertFunction(
                isNewline ? "cm_println_string" : "cm_print_string",
                llvm::FunctionType::get(ctx.getVoidType(), {ctx.getPtrType()}, false));
            builder->CreateCall(printFunc, {resultStr});
        }
    } else {
        // 単一引数の場合
        auto arg = convertOperand(*callData.args[0]);
        auto argType = arg->getType();
        auto hirType = getOperandType(*callData.args[0]);

        if (argType->isPointerTy()) {
            auto printFunc = module->getOrInsertFunction(
                isNewline ? "cm_println_string" : "cm_print_string",
                llvm::FunctionType::get(ctx.getVoidType(), {ctx.getPtrType()}, false));
            builder->CreateCall(printFunc, {arg});
        } else if (argType->isIntegerTy()) {
            auto intType = llvm::cast<llvm::IntegerType>(argType);
            bool isBoolType = hirType && hirType->kind == hir::TypeKind::Bool;
            bool isCharType = hirType && hirType->kind == hir::TypeKind::Char;
            // usizeも符号なし表示（USize漏れで2^63以上が符号付き表示になっていた）
            bool isUnsigned =
                hirType &&
                (hirType->kind == hir::TypeKind::UTiny || hirType->kind == hir::TypeKind::UShort ||
                 hirType->kind == hir::TypeKind::UInt || hirType->kind == hir::TypeKind::ULong ||
                 hirType->kind == hir::TypeKind::USize);

            if (isBoolType) {
                auto boolArg = arg;
                if (intType->getBitWidth() != 8) {
                    boolArg = builder->CreateTrunc(arg, ctx.getI8Type());
                }
                auto printBoolFunc = module->getOrInsertFunction(
                    isNewline ? "cm_println_bool" : "cm_print_bool",
                    llvm::FunctionType::get(ctx.getVoidType(), {ctx.getI8Type()}, false));
                builder->CreateCall(printBoolFunc, {boolArg});
            } else if (isCharType) {
                auto charArg = arg;
                if (intType->getBitWidth() != 8) {
                    charArg = builder->CreateTrunc(arg, ctx.getI8Type());
                }
                auto printCharFunc = module->getOrInsertFunction(
                    isNewline ? "cm_println_char" : "cm_print_char",
                    llvm::FunctionType::get(ctx.getVoidType(), {ctx.getI8Type()}, false));
                builder->CreateCall(printCharFunc, {charArg});
            } else {
                // 64bit整数はcm_println_long/cm_println_ulongを使用
                unsigned bits = intType->getBitWidth();
                bool isLong = (hirType && (hirType->kind == hir::TypeKind::Long ||
                                           hirType->kind == hir::TypeKind::ULong ||
                                           hirType->kind == hir::TypeKind::ISize ||
                                           hirType->kind == hir::TypeKind::USize)) ||
                              bits > 32;

                if (isLong) {
                    llvm::FunctionCallee printFunc;
                    if (isUnsigned) {
                        printFunc = module->getOrInsertFunction(
                            isNewline ? "cm_println_ulong" : "cm_print_ulong",
                            llvm::FunctionType::get(ctx.getVoidType(), {ctx.getI64Type()}, false));
                    } else {
                        printFunc = module->getOrInsertFunction(
                            isNewline ? "cm_println_long" : "cm_print_long",
                            llvm::FunctionType::get(ctx.getVoidType(), {ctx.getI64Type()}, false));
                    }
                    auto longArg = arg;
                    if (bits != 64) {
                        if (bits < 64) {
                            longArg = isUnsigned ? builder->CreateZExt(arg, ctx.getI64Type())
                                                 : builder->CreateSExt(arg, ctx.getI64Type());
                        } else {
                            longArg = builder->CreateTrunc(arg, ctx.getI64Type());
                        }
                    }
                    builder->CreateCall(printFunc, {longArg});
                } else {
                    llvm::FunctionCallee printFunc;
                    if (isUnsigned) {
                        printFunc = module->getOrInsertFunction(
                            isNewline ? "cm_println_uint" : "cm_print_uint",
                            llvm::FunctionType::get(ctx.getVoidType(), {ctx.getI32Type()}, false));
                    } else {
                        printFunc = module->getOrInsertFunction(
                            isNewline ? "cm_println_int" : "cm_print_int",
                            llvm::FunctionType::get(ctx.getVoidType(), {ctx.getI32Type()}, false));
                    }
                    auto intArg = arg;
                    if (bits < 32) {
                        intArg = isUnsigned ? builder->CreateZExt(arg, ctx.getI32Type())
                                            : builder->CreateSExt(arg, ctx.getI32Type());
                    }
                    builder->CreateCall(printFunc, {intArg});
                }
            }
        } else if (argType->isFloatingPointTy()) {
            // float値はdoubleへ昇格させずfloat専用のprint関数へ渡す
            if (argType->isFloatTy()) {
                auto printFunc = module->getOrInsertFunction(
                    isNewline ? "cm_println_float" : "cm_print_float",
                    llvm::FunctionType::get(ctx.getVoidType(), {ctx.getF32Type()}, false));
                builder->CreateCall(printFunc, {arg});
            } else {
                auto printFunc = module->getOrInsertFunction(
                    isNewline ? "cm_println_double" : "cm_print_double",
                    llvm::FunctionType::get(ctx.getVoidType(), {ctx.getF64Type()}, false));
                builder->CreateCall(printFunc, {arg});
            }
        }
    }
}

}  // namespace cm::codegen::llvm_backend
