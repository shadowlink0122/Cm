/// @file llvm_operators.cpp
/// @brief 二項演算・単項演算・論理演算処理

#include "internal/syntax/ast/typekey.hpp"
#include "mir_to_llvm.hpp"

#include <functional>
#include <string>

namespace cm::codegen::llvm_backend {

// 符号なし型かどうかを判定するヘルパー（charは符号なし8bit=0..255。キャストのzextと比較の符号性を一致させる）
static bool isUnsignedType(const hir::TypePtr& type) {
    if (!type)
        return false;
    switch (type->kind) {
        case ast::TypeKind::UTiny:
        case ast::TypeKind::UShort:
        case ast::TypeKind::UInt:
        case ast::TypeKind::ULong:
        // usizeも符号なし演算（USize漏れでdiv/mod/shr/比較がsdiv/srem/ashr/sltになっていた、#72。isizeは符号付きのため含めない）
        case ast::TypeKind::USize:
        case ast::TypeKind::UFloat:
        case ast::TypeKind::UDouble:
        case ast::TypeKind::Char:
            return true;
        default:
            return false;
    }
}

// 整数ゼロ除算の実行時チェックを挿入する。
// 除数が定数0なら無条件で、非定数なら分岐でトラップする（従来はLLVMのsdiv/udivの未定義動作でゴミ値が返っていた）
static void emitDivByZeroCheck(llvm::IRBuilder<>* builder, llvm::LLVMContext& llvm_ctx,
                               llvm::Value* rhs,
                               const std::function<void(const std::string&)>& panic) {
    if (!rhs->getType()->isIntegerTy()) {
        return;
    }
    // 非ゼロ定数はチェック不要
    if (auto* c = llvm::dyn_cast<llvm::ConstantInt>(rhs)) {
        if (!c->isZero()) {
            return;
        }
    }
    auto func = builder->GetInsertBlock()->getParent();
    auto zero = llvm::ConstantInt::get(rhs->getType(), 0);
    auto is_zero = builder->CreateICmpEQ(rhs, zero, "divzero.check");
    auto failBB = llvm::BasicBlock::Create(llvm_ctx, "divzero.fail", func);
    auto contBB = llvm::BasicBlock::Create(llvm_ctx, "divzero.cont", func);
    builder->CreateCondBr(is_zero, failBB, contBB);
    builder->SetInsertPoint(failBB);
    panic("integer division by zero");
    builder->SetInsertPoint(contBB);
}

// 符号付き整数のINT_MIN/-1（および%）はLLVMのsdiv/sremが未定義動作（poison）になり、最適化レベルやバックエンドごとに異なるガベージが出力されていた（#74）。
// -O0の実測挙動（ハードウェアラップ: INT_MIN/-1=INT_MIN、INT_MIN%-1=0）を全レベル・全LLVM系バックエンドの確定仕様とし、該当時は除数を1へ差し替えてsdiv/sremのUBを回避した上でselectで確定値（div=lhs自身、rem=0）を選択する。
static llvm::Value* emitGuardedSignedDivRem(llvm::IRBuilder<>* builder, llvm::Value* lhs,
                                            llvm::Value* rhs, bool is_rem) {
    auto* type = lhs->getType();
    // ビット幅統一済みの整数同士のみ対象（それ以外は従来どおり直接発行）
    if (!type->isIntegerTy() || type != rhs->getType()) {
        return is_rem ? builder->CreateSRem(lhs, rhs, "mod") : builder->CreateSDiv(lhs, rhs, "div");
    }
    // 定数でオーバーフローが起きないと確定する場合はガード不要（除数が-1以外、または被除数が最小値以外）
    bool may_overflow = true;
    if (auto* c = llvm::dyn_cast<llvm::ConstantInt>(rhs)) {
        if (!c->isMinusOne()) {
            may_overflow = false;
        }
    }
    if (auto* c = llvm::dyn_cast<llvm::ConstantInt>(lhs)) {
        if (!c->isMinValue(/*isSigned=*/true)) {
            may_overflow = false;
        }
    }
    if (!may_overflow) {
        return is_rem ? builder->CreateSRem(lhs, rhs, "mod") : builder->CreateSDiv(lhs, rhs, "div");
    }
    const auto bits = type->getIntegerBitWidth();
    auto min_val = llvm::ConstantInt::get(type, llvm::APInt::getSignedMinValue(bits));
    auto minus_one = llvm::Constant::getAllOnesValue(type);
    auto lhs_is_min = builder->CreateICmpEQ(lhs, min_val, "divovf.lhs_min");
    auto rhs_is_m1 = builder->CreateICmpEQ(rhs, minus_one, "divovf.rhs_m1");
    auto is_ovf = builder->CreateAnd(lhs_is_min, rhs_is_m1, "divovf.check");
    // 除数を1へ差し替えることでsdiv/srem自体が定義された演算になる（LLVMのsdivオーバーフローは実行即UBなので結果selectだけでは不十分）
    auto one = llvm::ConstantInt::get(type, 1);
    auto safe_rhs = builder->CreateSelect(is_ovf, one, rhs, "divovf.safe_rhs");
    if (is_rem) {
        auto rem = builder->CreateSRem(lhs, safe_rhs, "mod");
        return builder->CreateSelect(is_ovf, llvm::ConstantInt::get(type, 0), rem, "divovf.rem");
    }
    auto div = builder->CreateSDiv(lhs, safe_rhs, "div");
    return builder->CreateSelect(is_ovf, lhs, div, "divovf.div");
}

// 浮動小数点型の型昇格（float/doubleの統一）
static void coerceFloatTypes(llvm::IRBuilder<>* builder, llvm::Value*& lhs, llvm::Value*& rhs) {
    auto lhsType = lhs->getType();
    auto rhsType = rhs->getType();

    // 両方が浮動小数点で型が異なる場合
    if (lhsType->isFloatingPointTy() && rhsType->isFloatingPointTy() && lhsType != rhsType) {
        // floatをdoubleに拡張
        if (lhsType->isFloatTy() && rhsType->isDoubleTy()) {
            lhs = builder->CreateFPExt(lhs, rhsType, "fpext");
        } else if (lhsType->isDoubleTy() && rhsType->isFloatTy()) {
            rhs = builder->CreateFPExt(rhs, lhsType, "fpext");
        }
    }
}

// ポインタ演算の要素サイズをDataLayoutから計算する。
// 従来は構造体名パターン（Vector→16等）のハードコード推定で、wasm32等のポインタ幅が異なるターゲットや未知の構造体で実レイアウトとずれ、隣接要素の読み書き破壊を起こしていた
int64_t MIRToLLVM::getElementAllocSize(const hir::TypePtr& type) {
    if (!type)
        return 1;

    // ポインタ型の場合、要素型のサイズを返す
    if (type->kind == ast::TypeKind::Pointer && type->element_type) {
        return getElementAllocSize(type->element_type);
    }

    llvm::Type* llvm_type = convertType(type);
    if (llvm_type && llvm_type->isSized()) {
        return static_cast<int64_t>(module->getDataLayout().getTypeAllocSize(llvm_type));
    }
    // void等のサイズ不定型はバイト単位（void*演算互換）
    return 1;
}

// 二項演算変換
llvm::Value* MIRToLLVM::convertBinaryOp(mir::MirBinaryOp op, llvm::Value* lhs, llvm::Value* rhs,
                                        const hir::TypePtr& result_type,
                                        const hir::TypePtr& lhs_type,
                                        const hir::TypePtr& rhs_type) {
    // 符号なしセマンティクスの判定:
    // 比較の result_type は bool になるため、オペランド型も参照する
    const bool operands_unsigned =
        isUnsignedType(lhs_type) || isUnsignedType(rhs_type) || isUnsignedType(result_type);
    // 文字列比較の判定: LLVM上はstringも他のポインタも同じptr型のため、
    // オペランドのCm型がstring/cstringのときだけ内容比較（cm_strcmp）にする。
    // これを見ないと int* 同士の順序/等値比較までstrcmpになりポインタ演算が壊れる（C2の回帰防止）。
    auto is_string_type = [](const hir::TypePtr& t) {
        return t && (t->kind == ast::TypeKind::String || t->kind == ast::TypeKind::CString);
    };
    const bool string_compare = is_string_type(lhs_type) || is_string_type(rhs_type);
    // ポインタ比較の判定: HIR型がポインタ型のオペランド（キャスト結果 null as T* を含む）はアドレスのicmp比較にする（B5）。
    // かつてはptr同士のEq/Neを無条件にstrcmpしていたため、キャスト付きnull比較が文字列比較に落ちてnullへのstrcmpで未定義動作になっていた。
    auto is_pointer_type = [](const hir::TypePtr& t) {
        return t && t->kind == ast::TypeKind::Pointer;
    };
    const bool pointer_compare = is_pointer_type(lhs_type) || is_pointer_type(rhs_type);
    // 動的スライスの等値は正準ランタイムcm_slice_equalの内容比較にする。
    // 総称derive合成のEq本体（self.v == other.v・v: T）は生MIR Eqのまま特殊化されるため、
    // ここでスライス型を見ないとCmSlice*がstrcmpのcatch-allへ落ち、ヘッダをC文字列として
    // 読む境界外アクセス（環境依存SIGSEGV）になっていた
    auto is_dyn_slice_type = [](const hir::TypePtr& t) {
        return t && t->kind == ast::TypeKind::Array && !t->array_size.has_value();
    };
    const bool slice_compare = is_dyn_slice_type(lhs_type) && is_dyn_slice_type(rhs_type);
    // 構造体値（ペイロード付きenumのタグ付きユニオンを含む）の判定（#44）。
    // MIRローカルのenumは__TaggedUnion_名へ正規化済みだが、構造体フィールド経由などは元のenum名のまま届くため、enumDefs照合でも判定する。
    // インターフェース値（fat pointer）は除外する
    auto is_struct_value_type = [this](const hir::TypePtr& t) {
        if (!t || (t->kind != ast::TypeKind::Struct && t->kind != ast::TypeKind::Generic)) {
            return false;
        }
        if (t->name.rfind("__TaggedUnion_", 0) == 0) {
            return true;
        }
        return !isInterfaceType(t->name);
    };
    const bool struct_value_compare =
        is_struct_value_type(lhs_type) && is_struct_value_type(rhs_type);
    // 構造体値同士の等値を全バイト内容比較として発行する（Eq/Ne共用。LLVM構造体型へ解決できない場合はnullptrでcatch-allへ委ねる。#44）。
    // 従来はstrcmpのcatch-allへ落ち、enumはタグ1のリトルエンディアン表現01 00 00 00の2バイト目のNULで比較が打ち切られSome(5)==Some(6)がtrue、構造体は最初の0バイトで打ち切られP{256,1}==P{512,2}がtrueになっていた。
    // 集約allocaはH4で全体ゼロ初期化され、enum構築時も未使用ペイロード領域は0のまま・コピーは全バイト伝播のため、cm_array_equal（要素サイズ1のバイト比較）で構造的等値を判定できる。
    // Eq実装のある構造体はMIRでop_eq呼び出しへ脱糖済みのため、ここへ届く生Eqはenum・derive合成本体のネスト構造体フィールド・総称特殊化後の本体のみ
    auto emitStructByteEquals = [this](llvm::Value* lp, llvm::Value* rp,
                                       const hir::TypePtr& t) -> llvm::Value* {
        llvm::Type* aggTy = convertType(t);
        if (!aggTy || !aggTy->isStructTy()) {
            return nullptr;
        }
        const uint64_t size = module->getDataLayout().getTypeAllocSize(aggTy);
        auto equalFunc = declareExternalFunction("cm_array_equal");
        auto sizeVal = llvm::ConstantInt::get(ctx.getI64Type(), size);
        auto oneVal = llvm::ConstantInt::get(ctx.getI64Type(), 1);
        return builder->CreateCall(equalFunc, {lp, rp, sizeVal, sizeVal, oneVal}, "struct_eq");
    };
    switch (op) {
        // 算術演算
        case mir::MirBinaryOp::Add: {
            auto lhsType = lhs->getType();
            auto rhsType = rhs->getType();

            // ポインタ演算: pointer + int
            if (lhsType->isPointerTy() && rhsType->isIntegerTy()) {
                // 要素サイズを取得
                int64_t elem_size = 1;
                if (result_type && result_type->kind == ast::TypeKind::Pointer &&
                    result_type->element_type) {
                    elem_size = getElementAllocSize(result_type->element_type);
                }

                auto idx = rhs;
                if (rhsType->getIntegerBitWidth() != 64) {
                    idx = builder->CreateSExt(rhs, ctx.getI64Type(), "idx_ext");
                }

                // オフセットを要素サイズで乗算
                if (elem_size > 1) {
                    auto size_val = llvm::ConstantInt::get(ctx.getI64Type(), elem_size);
                    idx = builder->CreateMul(idx, size_val, "scaled_idx");
                }

                return builder->CreateGEP(ctx.getI8Type(), lhs, idx, "ptr_add");
            }

            // ポインタ演算: int + pointer
            if (lhsType->isIntegerTy() && rhsType->isPointerTy()) {
                int64_t elem_size = 1;
                if (result_type && result_type->kind == ast::TypeKind::Pointer &&
                    result_type->element_type) {
                    elem_size = getElementAllocSize(result_type->element_type);
                }

                auto idx = lhs;
                if (lhsType->getIntegerBitWidth() != 64) {
                    idx = builder->CreateSExt(lhs, ctx.getI64Type(), "idx_ext");
                }

                if (elem_size > 1) {
                    auto size_val = llvm::ConstantInt::get(ctx.getI64Type(), elem_size);
                    idx = builder->CreateMul(idx, size_val, "scaled_idx");
                }

                return builder->CreateGEP(ctx.getI8Type(), rhs, idx, "ptr_add");
            }

            // 文字列連結の処理（両方がポインタ）
            if (lhsType->isPointerTy() && rhsType->isPointerTy()) {
                // 左側を文字列に変換
                llvm::Value* lhsStr = lhs;
                if (!lhsType->isPointerTy()) {
                    if (lhsType->isFloatingPointTy()) {
                        auto formatFunc = module->getOrInsertFunction(
                            "cm_format_double",
                            llvm::FunctionType::get(ctx.getPtrType(), {ctx.getF64Type()}, false));
                        auto lhsDouble = lhs;
                        if (lhsType->isFloatTy()) {
                            lhsDouble = builder->CreateFPExt(lhs, ctx.getF64Type());
                        }
                        lhsStr = builder->CreateCall(formatFunc, {lhsDouble});
                    } else if (lhsType->isIntegerTy()) {
                        auto intType = llvm::cast<llvm::IntegerType>(lhsType);
                        if (intType->getBitWidth() == 8) {
                            auto formatFunc = module->getOrInsertFunction(
                                "cm_format_char", llvm::FunctionType::get(
                                                      ctx.getPtrType(), {ctx.getI8Type()}, false));
                            lhsStr = builder->CreateCall(formatFunc, {lhs});
                        } else {
                            auto formatFunc = module->getOrInsertFunction(
                                "cm_format_int", llvm::FunctionType::get(
                                                     ctx.getPtrType(), {ctx.getI32Type()}, false));
                            auto lhsInt = lhs;
                            if (lhsType->getIntegerBitWidth() != 32) {
                                lhsInt = builder->CreateSExt(lhs, ctx.getI32Type());
                            }
                            lhsStr = builder->CreateCall(formatFunc, {lhsInt});
                        }
                    }
                }

                // 右側を文字列に変換
                llvm::Value* rhsStr = rhs;
                if (!rhsType->isPointerTy()) {
                    if (rhsType->isFloatingPointTy()) {
                        auto formatFunc = module->getOrInsertFunction(
                            "cm_format_double",
                            llvm::FunctionType::get(ctx.getPtrType(), {ctx.getF64Type()}, false));
                        auto rhsDouble = rhs;
                        if (rhsType->isFloatTy()) {
                            rhsDouble = builder->CreateFPExt(rhs, ctx.getF64Type());
                        }
                        rhsStr = builder->CreateCall(formatFunc, {rhsDouble});
                    } else if (rhsType->isIntegerTy()) {
                        auto intType = llvm::cast<llvm::IntegerType>(rhsType);
                        if (intType->getBitWidth() == 8) {
                            auto formatFunc = module->getOrInsertFunction(
                                "cm_format_char", llvm::FunctionType::get(
                                                      ctx.getPtrType(), {ctx.getI8Type()}, false));
                            rhsStr = builder->CreateCall(formatFunc, {rhs});
                        } else {
                            auto formatFunc = module->getOrInsertFunction(
                                "cm_format_int", llvm::FunctionType::get(
                                                     ctx.getPtrType(), {ctx.getI32Type()}, false));
                            auto rhsInt = rhs;
                            if (rhsType->getIntegerBitWidth() != 32) {
                                rhsInt = builder->CreateSExt(rhs, ctx.getI32Type());
                            }
                            rhsStr = builder->CreateCall(formatFunc, {rhsInt});
                        }
                    }
                }

                // 文字列連結関数を呼び出す
                auto concatFunc = module->getOrInsertFunction(
                    "cm_string_concat",
                    llvm::FunctionType::get(ctx.getPtrType(), {ctx.getPtrType(), ctx.getPtrType()},
                                            false));
                return builder->CreateCall(concatFunc, {lhsStr, rhsStr});
            }

            // 通常の数値加算
            if (lhs->getType()->isFloatingPointTy() || rhs->getType()->isFloatingPointTy()) {
                coerceFloatTypes(builder, lhs, rhs);
                return builder->CreateFAdd(lhs, rhs, "fadd");
            }

            // 配列型（文字列リテラル [n x i8]）の場合は文字列連結として処理
            if (lhsType->isArrayTy() || rhsType->isArrayTy()) {
                // 配列をポインタに変換
                llvm::Value* lhsPtr = lhs;
                llvm::Value* rhsPtr = rhs;

                if (lhsType->isArrayTy()) {
                    // 配列をallocaに格納してGEPでポインタ取得
                    auto lhsAlloca = builder->CreateAlloca(lhsType, nullptr, "str_tmp");
                    builder->CreateStore(lhs, lhsAlloca);
                    lhsPtr = builder->CreateGEP(lhsType, lhsAlloca,
                                                {llvm::ConstantInt::get(ctx.getI32Type(), 0),
                                                 llvm::ConstantInt::get(ctx.getI32Type(), 0)},
                                                "str_ptr");
                }

                if (rhsType->isArrayTy()) {
                    auto rhsAlloca = builder->CreateAlloca(rhsType, nullptr, "str_tmp");
                    builder->CreateStore(rhs, rhsAlloca);
                    rhsPtr = builder->CreateGEP(rhsType, rhsAlloca,
                                                {llvm::ConstantInt::get(ctx.getI32Type(), 0),
                                                 llvm::ConstantInt::get(ctx.getI32Type(), 0)},
                                                "str_ptr");
                }

                // 文字列連結関数を呼び出す
                auto concatFunc = module->getOrInsertFunction(
                    "cm_string_concat",
                    llvm::FunctionType::get(ctx.getPtrType(), {ctx.getPtrType(), ctx.getPtrType()},
                                            false));
                return builder->CreateCall(concatFunc, {lhsPtr, rhsPtr});
            }

            // 整数型のビット幅を揃える（long + int 等）
            if (lhs->getType()->isIntegerTy() && rhs->getType()->isIntegerTy()) {
                auto lhsBits = lhs->getType()->getIntegerBitWidth();
                auto rhsBits = rhs->getType()->getIntegerBitWidth();
                // 拡張は拡張されるオペランド自身の符号で選ぶ（結果型基準だとushort+intでsext誤用）
                if (lhsBits < rhsBits) {
                    lhs = isUnsignedType(lhs_type)
                              ? builder->CreateZExt(lhs, rhs->getType(), "zext")
                              : builder->CreateSExt(lhs, rhs->getType(), "sext");
                } else if (rhsBits < lhsBits) {
                    rhs = isUnsignedType(rhs_type)
                              ? builder->CreateZExt(rhs, lhs->getType(), "zext")
                              : builder->CreateSExt(rhs, lhs->getType(), "sext");
                }
            }

            return builder->CreateAdd(lhs, rhs, "add");
        }
        case mir::MirBinaryOp::Sub: {
            auto lhsType = lhs->getType();
            auto rhsType = rhs->getType();

            // ポインタ演算: pointer - int
            if (lhsType->isPointerTy() && rhsType->isIntegerTy()) {
                int64_t elem_size = 1;
                if (result_type && result_type->kind == ast::TypeKind::Pointer &&
                    result_type->element_type) {
                    elem_size = getElementAllocSize(result_type->element_type);
                }

                auto idx = rhs;
                if (rhsType->getIntegerBitWidth() != 64) {
                    idx = builder->CreateSExt(rhs, ctx.getI64Type(), "idx_ext");
                }

                // オフセットを要素サイズで乗算してから負にする
                if (elem_size > 1) {
                    auto size_val = llvm::ConstantInt::get(ctx.getI64Type(), elem_size);
                    idx = builder->CreateMul(idx, size_val, "scaled_idx");
                }

                auto negIdx = builder->CreateNeg(idx, "neg_idx");
                return builder->CreateGEP(ctx.getI8Type(), lhs, negIdx, "ptr_sub");
            }

            // ポインタ差分: pointer - pointer (バイト単位の差)
            if (lhsType->isPointerTy() && rhsType->isPointerTy()) {
                auto lhsInt = builder->CreatePtrToInt(lhs, ctx.getI64Type(), "ptr_to_int");
                auto rhsInt = builder->CreatePtrToInt(rhs, ctx.getI64Type(), "ptr_to_int");
                return builder->CreateSub(lhsInt, rhsInt, "ptr_diff");
            }

            if (lhsType->isFloatingPointTy() || rhsType->isFloatingPointTy()) {
                coerceFloatTypes(builder, lhs, rhs);
                return builder->CreateFSub(lhs, rhs, "fsub");
            }
            // 整数型のビット幅を揃える（long - int 等）
            if (lhsType->isIntegerTy() && rhsType->isIntegerTy()) {
                auto lhsBits = lhsType->getIntegerBitWidth();
                auto rhsBits = rhsType->getIntegerBitWidth();
                // 拡張は拡張されるオペランド自身の符号で選ぶ（Addと同じ理由）
                if (lhsBits < rhsBits) {
                    lhs = isUnsignedType(lhs_type) ? builder->CreateZExt(lhs, rhsType, "zext")
                                                   : builder->CreateSExt(lhs, rhsType, "sext");
                } else if (rhsBits < lhsBits) {
                    rhs = isUnsignedType(rhs_type) ? builder->CreateZExt(rhs, lhsType, "zext")
                                                   : builder->CreateSExt(rhs, lhsType, "sext");
                }
            }
            return builder->CreateSub(lhs, rhs, "sub");
        }
        case mir::MirBinaryOp::Mul: {
            if (lhs->getType()->isFloatingPointTy() || rhs->getType()->isFloatingPointTy()) {
                coerceFloatTypes(builder, lhs, rhs);
                return builder->CreateFMul(lhs, rhs, "fmul");
            }
            // 整数型のビット幅を揃える（long * int 等）
            if (lhs->getType()->isIntegerTy() && rhs->getType()->isIntegerTy()) {
                auto lhsBits = lhs->getType()->getIntegerBitWidth();
                auto rhsBits = rhs->getType()->getIntegerBitWidth();
                // 拡張は拡張されるオペランド自身の符号で選ぶ（結果型基準だとushort+intでsext誤用）
                if (lhsBits < rhsBits) {
                    lhs = isUnsignedType(lhs_type)
                              ? builder->CreateZExt(lhs, rhs->getType(), "zext")
                              : builder->CreateSExt(lhs, rhs->getType(), "sext");
                } else if (rhsBits < lhsBits) {
                    rhs = isUnsignedType(rhs_type)
                              ? builder->CreateZExt(rhs, lhs->getType(), "zext")
                              : builder->CreateSExt(rhs, lhs->getType(), "sext");
                }
            }
            return builder->CreateMul(lhs, rhs, "mul");
        }
        case mir::MirBinaryOp::Div: {
            if (lhs->getType()->isFloatingPointTy() || rhs->getType()->isFloatingPointTy()) {
                coerceFloatTypes(builder, lhs, rhs);
                return builder->CreateFDiv(lhs, rhs, "fdiv");
            }
            // 整数型のビット幅を揃える（long / int 等）
            if (lhs->getType()->isIntegerTy() && rhs->getType()->isIntegerTy()) {
                auto lhsBits = lhs->getType()->getIntegerBitWidth();
                auto rhsBits = rhs->getType()->getIntegerBitWidth();
                // 拡張は拡張されるオペランド自身の符号で選ぶ（結果型基準だとushort+intでsext誤用）
                if (lhsBits < rhsBits) {
                    lhs = isUnsignedType(lhs_type)
                              ? builder->CreateZExt(lhs, rhs->getType(), "zext")
                              : builder->CreateSExt(lhs, rhs->getType(), "sext");
                } else if (rhsBits < lhsBits) {
                    rhs = isUnsignedType(rhs_type)
                              ? builder->CreateZExt(rhs, lhs->getType(), "zext")
                              : builder->CreateSExt(rhs, lhs->getType(), "sext");
                }
            }
            // ゼロ除算の実行時トラップ
            emitDivByZeroCheck(builder, ctx.getContext(), rhs,
                               [this](const std::string& msg) { generatePanic(msg); });
            // 符号なし型は符号なし除算
            if (operands_unsigned) {
                return builder->CreateUDiv(lhs, rhs, "udiv");
            }
            // 符号付きはINT_MIN/-1のオーバーフローUBをガードしてラップ値（INT_MIN）へ確定させる（#74）
            return emitGuardedSignedDivRem(builder, lhs, rhs, /*is_rem=*/false);
        }
        case mir::MirBinaryOp::Mod: {
            if (lhs->getType()->isFloatingPointTy() || rhs->getType()->isFloatingPointTy()) {
                coerceFloatTypes(builder, lhs, rhs);
                return builder->CreateFRem(lhs, rhs, "fmod");
            }
            // 整数型のビット幅を揃える（long % int 等）
            if (lhs->getType()->isIntegerTy() && rhs->getType()->isIntegerTy()) {
                auto lhsBits = lhs->getType()->getIntegerBitWidth();
                auto rhsBits = rhs->getType()->getIntegerBitWidth();
                // 拡張は拡張されるオペランド自身の符号で選ぶ（結果型基準だとushort+intでsext誤用）
                if (lhsBits < rhsBits) {
                    lhs = isUnsignedType(lhs_type)
                              ? builder->CreateZExt(lhs, rhs->getType(), "zext")
                              : builder->CreateSExt(lhs, rhs->getType(), "sext");
                } else if (rhsBits < lhsBits) {
                    rhs = isUnsignedType(rhs_type)
                              ? builder->CreateZExt(rhs, lhs->getType(), "zext")
                              : builder->CreateSExt(rhs, lhs->getType(), "sext");
                }
            }
            // ゼロ除算の実行時トラップ
            emitDivByZeroCheck(builder, ctx.getContext(), rhs,
                               [this](const std::string& msg) { generatePanic(msg); });
            // 符号なし型は符号なし剰余
            if (operands_unsigned) {
                return builder->CreateURem(lhs, rhs, "umod");
            }
            // 符号付きはINT_MIN%-1のオーバーフローUBをガードしてラップ値（0）へ確定させる（#74）
            return emitGuardedSignedDivRem(builder, lhs, rhs, /*is_rem=*/true);
        }

        // 比較演算
        case mir::MirBinaryOp::Eq: {
            if (lhs->getType()->isFloatingPointTy() || rhs->getType()->isFloatingPointTy()) {
                coerceFloatTypes(builder, lhs, rhs);
                return builder->CreateFCmpOEQ(lhs, rhs, "feq");
            }
            // HIR型がポインタ型のオペランド同士はアドレスのicmp比較（キャスト付きnull比較 p == null as T* を含む、B5）
            if (pointer_compare && !string_compare && lhs->getType()->isPointerTy() &&
                rhs->getType()->isPointerTy()) {
                return builder->CreateICmpEQ(lhs, rhs, "ptr_eq");
            }
            // 動的スライス同士は内容比較（cm_slice_equal）
            if (slice_compare && lhs->getType()->isPointerTy() && rhs->getType()->isPointerTy()) {
                auto sliceEqFunc = module->getOrInsertFunction(
                    "cm_slice_equal",
                    llvm::FunctionType::get(ctx.getI8Type(), {ctx.getPtrType(), ctx.getPtrType()},
                                            false));
                auto eqResult = builder->CreateCall(sliceEqFunc, {lhs, rhs}, "slice_eq");
                return builder->CreateICmpNE(eqResult, llvm::ConstantInt::get(ctx.getI8Type(), 0),
                                             "slice_eq_b");
            }
            // 構造体値（enumのタグ付きユニオン含む）同士は全バイト内容比較（#44。strcmpのcatch-allより先に判定する）
            if (struct_value_compare && lhs->getType()->isPointerTy() &&
                rhs->getType()->isPointerTy()) {
                if (auto* structEq = emitStructByteEquals(lhs, rhs, lhs_type)) {
                    return structEq;
                }
            }
            // 文字列比較 (cm_strcmp: 自前実装、no_std対応)
            // 残りのptr同士（string/cstringのほか、派生Eqが構造体フィールドを直接Eqに落とすケース等）は既存挙動のstrcmpを維持する（C2）
            if (lhs->getType()->isPointerTy() && rhs->getType()->isPointerTy()) {
                auto strcmpFunc = module->getOrInsertFunction(
                    "cm_strcmp",
                    llvm::FunctionType::get(ctx.getI32Type(), {ctx.getPtrType(), ctx.getPtrType()},
                                            false));
                auto cmpResult = builder->CreateCall(strcmpFunc, {lhs, rhs}, "cm_strcmp");
                return builder->CreateICmpEQ(cmpResult, llvm::ConstantInt::get(ctx.getI32Type(), 0),
                                             "streq");
            }
            // ポインタとnull（整数0）の比較
            if (lhs->getType()->isPointerTy() && rhs->getType()->isIntegerTy()) {
                // 整数（null）をポインタ型に変換
                rhs = builder->CreateIntToPtr(rhs, lhs->getType(), "null_to_ptr");
                return builder->CreateICmpEQ(lhs, rhs, "ptr_eq");
            }
            if (lhs->getType()->isIntegerTy() && rhs->getType()->isPointerTy()) {
                // 整数（null）をポインタ型に変換
                lhs = builder->CreateIntToPtr(lhs, rhs->getType(), "null_to_ptr");
                return builder->CreateICmpEQ(lhs, rhs, "ptr_eq");
            }
            // 整数型のビット幅を揃える。拡張は拡張されるオペランド自身の符号で選ぶ
            // （uintをsextするとint32超の値が負値化し、4277009103 == 0xFEEDFACFがfalseになる）
            if (lhs->getType()->isIntegerTy() && rhs->getType()->isIntegerTy()) {
                auto lhsBits = lhs->getType()->getIntegerBitWidth();
                auto rhsBits = rhs->getType()->getIntegerBitWidth();
                if (lhsBits < rhsBits) {
                    lhs = isUnsignedType(lhs_type) ? builder->CreateZExt(lhs, rhs->getType())
                                                   : builder->CreateSExt(lhs, rhs->getType());
                } else if (rhsBits < lhsBits) {
                    rhs = isUnsignedType(rhs_type) ? builder->CreateZExt(rhs, lhs->getType())
                                                   : builder->CreateSExt(rhs, lhs->getType());
                }
            }
            return builder->CreateICmpEQ(lhs, rhs, "eq");
        }
        case mir::MirBinaryOp::Ne: {
            if (lhs->getType()->isFloatingPointTy() || rhs->getType()->isFloatingPointTy()) {
                coerceFloatTypes(builder, lhs, rhs);
                // IEEE754/Cの!=はunordered-not-equal（NaN != NaNはtrue）なのでUNEを使う（ONEだとNaN比較で==と!=が両方falseになる、#55）
                return builder->CreateFCmpUNE(lhs, rhs, "fne");
            }
            // HIR型がポインタ型のオペランド同士はアドレスのicmp比較（キャスト付きnull比較を含む、B5、Eqと同じ理由）
            if (pointer_compare && !string_compare && lhs->getType()->isPointerTy() &&
                rhs->getType()->isPointerTy()) {
                return builder->CreateICmpNE(lhs, rhs, "ptr_ne");
            }
            // 動的スライス同士は内容比較の否定（cm_slice_equal）
            if (slice_compare && lhs->getType()->isPointerTy() && rhs->getType()->isPointerTy()) {
                auto sliceEqFunc = module->getOrInsertFunction(
                    "cm_slice_equal",
                    llvm::FunctionType::get(ctx.getI8Type(), {ctx.getPtrType(), ctx.getPtrType()},
                                            false));
                auto eqResult = builder->CreateCall(sliceEqFunc, {lhs, rhs}, "slice_eq");
                return builder->CreateICmpEQ(eqResult, llvm::ConstantInt::get(ctx.getI8Type(), 0),
                                             "slice_ne_b");
            }
            // 構造体値（enumのタグ付きユニオン含む）同士は全バイト内容比較の否定（#44。Eqと同じ理由）
            if (struct_value_compare && lhs->getType()->isPointerTy() &&
                rhs->getType()->isPointerTy()) {
                if (auto* structEq = emitStructByteEquals(lhs, rhs, lhs_type)) {
                    return builder->CreateNot(structEq, "struct_ne");
                }
            }
            // 文字列比較 (cm_strcmp: 自前実装、no_std対応)
            // 残りのptr同士は既存挙動のstrcmpを維持する（Eqと同じ理由、C2）
            if (lhs->getType()->isPointerTy() && rhs->getType()->isPointerTy()) {
                auto strcmpFunc = module->getOrInsertFunction(
                    "cm_strcmp",
                    llvm::FunctionType::get(ctx.getI32Type(), {ctx.getPtrType(), ctx.getPtrType()},
                                            false));
                auto cmpResult = builder->CreateCall(strcmpFunc, {lhs, rhs}, "cm_strcmp");
                return builder->CreateICmpNE(cmpResult, llvm::ConstantInt::get(ctx.getI32Type(), 0),
                                             "strne");
            }
            // ポインタとnull（整数0）の比較
            if (lhs->getType()->isPointerTy() && rhs->getType()->isIntegerTy()) {
                rhs = builder->CreateIntToPtr(rhs, lhs->getType(), "null_to_ptr");
                return builder->CreateICmpNE(lhs, rhs, "ptr_ne");
            }
            if (lhs->getType()->isIntegerTy() && rhs->getType()->isPointerTy()) {
                lhs = builder->CreateIntToPtr(lhs, rhs->getType(), "null_to_ptr");
                return builder->CreateICmpNE(lhs, rhs, "ptr_ne");
            }
            // 整数型のビット幅を揃える。拡張は拡張されるオペランド自身の符号で選ぶ（Eqと同じ理由）
            if (lhs->getType()->isIntegerTy() && rhs->getType()->isIntegerTy()) {
                auto lhsBits = lhs->getType()->getIntegerBitWidth();
                auto rhsBits = rhs->getType()->getIntegerBitWidth();
                if (lhsBits < rhsBits) {
                    lhs = isUnsignedType(lhs_type) ? builder->CreateZExt(lhs, rhs->getType())
                                                   : builder->CreateSExt(lhs, rhs->getType());
                } else if (rhsBits < lhsBits) {
                    rhs = isUnsignedType(rhs_type) ? builder->CreateZExt(rhs, lhs->getType())
                                                   : builder->CreateSExt(rhs, lhs->getType());
                }
            }
            return builder->CreateICmpNE(lhs, rhs, "ne");
        }
        case mir::MirBinaryOp::Lt: {
            if (lhs->getType()->isFloatingPointTy() || rhs->getType()->isFloatingPointTy()) {
                coerceFloatTypes(builder, lhs, rhs);
                return builder->CreateFCmpOLT(lhs, rhs, "flt");
            }
            // 文字列比較（ポインタ同士）は内容比較にする（C2）
            if (string_compare && lhs->getType()->isPointerTy() && rhs->getType()->isPointerTy()) {
                auto strcmpFunc = module->getOrInsertFunction(
                    "cm_strcmp",
                    llvm::FunctionType::get(ctx.getI32Type(), {ctx.getPtrType(), ctx.getPtrType()},
                                            false));
                auto cmpResult = builder->CreateCall(strcmpFunc, {lhs, rhs}, "cm_strcmp");
                return builder->CreateICmpSLT(cmpResult,
                                              llvm::ConstantInt::get(ctx.getI32Type(), 0), "strlt");
            }
            if (lhs->getType()->isIntegerTy() && rhs->getType()->isIntegerTy()) {
                auto lhsBits = lhs->getType()->getIntegerBitWidth();
                auto rhsBits = rhs->getType()->getIntegerBitWidth();
                if (lhsBits < rhsBits) {
                    lhs = isUnsignedType(lhs_type) ? builder->CreateZExt(lhs, rhs->getType())
                                                   : builder->CreateSExt(lhs, rhs->getType());
                } else if (rhsBits < lhsBits) {
                    rhs = isUnsignedType(rhs_type) ? builder->CreateZExt(rhs, lhs->getType())
                                                   : builder->CreateSExt(rhs, lhs->getType());
                }
            }
            if (operands_unsigned) {
                return builder->CreateICmpULT(lhs, rhs, "ult");
            }
            return builder->CreateICmpSLT(lhs, rhs, "lt");
        }
        case mir::MirBinaryOp::Le: {
            if (lhs->getType()->isFloatingPointTy() || rhs->getType()->isFloatingPointTy()) {
                coerceFloatTypes(builder, lhs, rhs);
                return builder->CreateFCmpOLE(lhs, rhs, "fle");
            }
            // 文字列比較（ポインタ同士）は内容比較にする（C2）
            if (string_compare && lhs->getType()->isPointerTy() && rhs->getType()->isPointerTy()) {
                auto strcmpFunc = module->getOrInsertFunction(
                    "cm_strcmp",
                    llvm::FunctionType::get(ctx.getI32Type(), {ctx.getPtrType(), ctx.getPtrType()},
                                            false));
                auto cmpResult = builder->CreateCall(strcmpFunc, {lhs, rhs}, "cm_strcmp");
                return builder->CreateICmpSLE(cmpResult,
                                              llvm::ConstantInt::get(ctx.getI32Type(), 0), "strle");
            }
            if (lhs->getType()->isIntegerTy() && rhs->getType()->isIntegerTy()) {
                auto lhsBits = lhs->getType()->getIntegerBitWidth();
                auto rhsBits = rhs->getType()->getIntegerBitWidth();
                if (lhsBits < rhsBits) {
                    lhs = isUnsignedType(lhs_type) ? builder->CreateZExt(lhs, rhs->getType())
                                                   : builder->CreateSExt(lhs, rhs->getType());
                } else if (rhsBits < lhsBits) {
                    rhs = isUnsignedType(rhs_type) ? builder->CreateZExt(rhs, lhs->getType())
                                                   : builder->CreateSExt(rhs, lhs->getType());
                }
            }
            if (operands_unsigned) {
                return builder->CreateICmpULE(lhs, rhs, "ule");
            }
            return builder->CreateICmpSLE(lhs, rhs, "le");
        }
        case mir::MirBinaryOp::Gt: {
            if (lhs->getType()->isFloatingPointTy() || rhs->getType()->isFloatingPointTy()) {
                coerceFloatTypes(builder, lhs, rhs);
                return builder->CreateFCmpOGT(lhs, rhs, "fgt");
            }
            // 文字列比較（ポインタ同士）は内容比較にする（C2）
            if (string_compare && lhs->getType()->isPointerTy() && rhs->getType()->isPointerTy()) {
                auto strcmpFunc = module->getOrInsertFunction(
                    "cm_strcmp",
                    llvm::FunctionType::get(ctx.getI32Type(), {ctx.getPtrType(), ctx.getPtrType()},
                                            false));
                auto cmpResult = builder->CreateCall(strcmpFunc, {lhs, rhs}, "cm_strcmp");
                return builder->CreateICmpSGT(cmpResult,
                                              llvm::ConstantInt::get(ctx.getI32Type(), 0), "strgt");
            }
            if (lhs->getType()->isIntegerTy() && rhs->getType()->isIntegerTy()) {
                auto lhsBits = lhs->getType()->getIntegerBitWidth();
                auto rhsBits = rhs->getType()->getIntegerBitWidth();
                if (lhsBits < rhsBits) {
                    lhs = isUnsignedType(lhs_type) ? builder->CreateZExt(lhs, rhs->getType())
                                                   : builder->CreateSExt(lhs, rhs->getType());
                } else if (rhsBits < lhsBits) {
                    rhs = isUnsignedType(rhs_type) ? builder->CreateZExt(rhs, lhs->getType())
                                                   : builder->CreateSExt(rhs, lhs->getType());
                }
            }
            if (operands_unsigned) {
                return builder->CreateICmpUGT(lhs, rhs, "ugt");
            }
            return builder->CreateICmpSGT(lhs, rhs, "gt");
        }
        case mir::MirBinaryOp::Ge: {
            if (lhs->getType()->isFloatingPointTy() || rhs->getType()->isFloatingPointTy()) {
                coerceFloatTypes(builder, lhs, rhs);
                return builder->CreateFCmpOGE(lhs, rhs, "fge");
            }
            // 文字列比較（ポインタ同士）は内容比較にする（C2）
            if (string_compare && lhs->getType()->isPointerTy() && rhs->getType()->isPointerTy()) {
                auto strcmpFunc = module->getOrInsertFunction(
                    "cm_strcmp",
                    llvm::FunctionType::get(ctx.getI32Type(), {ctx.getPtrType(), ctx.getPtrType()},
                                            false));
                auto cmpResult = builder->CreateCall(strcmpFunc, {lhs, rhs}, "cm_strcmp");
                return builder->CreateICmpSGE(cmpResult,
                                              llvm::ConstantInt::get(ctx.getI32Type(), 0), "strge");
            }
            if (lhs->getType()->isIntegerTy() && rhs->getType()->isIntegerTy()) {
                auto lhsBits = lhs->getType()->getIntegerBitWidth();
                auto rhsBits = rhs->getType()->getIntegerBitWidth();
                if (lhsBits < rhsBits) {
                    lhs = isUnsignedType(lhs_type) ? builder->CreateZExt(lhs, rhs->getType())
                                                   : builder->CreateSExt(lhs, rhs->getType());
                } else if (rhsBits < lhsBits) {
                    rhs = isUnsignedType(rhs_type) ? builder->CreateZExt(rhs, lhs->getType())
                                                   : builder->CreateSExt(rhs, lhs->getType());
                }
            }
            if (operands_unsigned) {
                return builder->CreateICmpUGE(lhs, rhs, "uge");
            }
            return builder->CreateICmpSGE(lhs, rhs, "ge");
        }

        // ビット演算（整数型のビット幅を揃える: ulong & int 等）
        case mir::MirBinaryOp::BitXor: {
            if (lhs->getType()->isIntegerTy() && rhs->getType()->isIntegerTy()) {
                auto lhsBits = lhs->getType()->getIntegerBitWidth();
                auto rhsBits = rhs->getType()->getIntegerBitWidth();
                // 拡張は拡張されるオペランド自身の符号で選ぶ（結果型基準だとushort+intでsext誤用）
                if (lhsBits < rhsBits) {
                    lhs = isUnsignedType(lhs_type)
                              ? builder->CreateZExt(lhs, rhs->getType(), "zext")
                              : builder->CreateSExt(lhs, rhs->getType(), "sext");
                } else if (rhsBits < lhsBits) {
                    rhs = isUnsignedType(rhs_type)
                              ? builder->CreateZExt(rhs, lhs->getType(), "zext")
                              : builder->CreateSExt(rhs, lhs->getType(), "sext");
                }
            }
            return builder->CreateXor(lhs, rhs, "xor");
        }
        case mir::MirBinaryOp::BitAnd: {
            if (lhs->getType()->isIntegerTy() && rhs->getType()->isIntegerTy()) {
                auto lhsBits = lhs->getType()->getIntegerBitWidth();
                auto rhsBits = rhs->getType()->getIntegerBitWidth();
                // 拡張は拡張されるオペランド自身の符号で選ぶ（結果型基準だとushort+intでsext誤用）
                if (lhsBits < rhsBits) {
                    lhs = isUnsignedType(lhs_type)
                              ? builder->CreateZExt(lhs, rhs->getType(), "zext")
                              : builder->CreateSExt(lhs, rhs->getType(), "sext");
                } else if (rhsBits < lhsBits) {
                    rhs = isUnsignedType(rhs_type)
                              ? builder->CreateZExt(rhs, lhs->getType(), "zext")
                              : builder->CreateSExt(rhs, lhs->getType(), "sext");
                }
            }
            return builder->CreateAnd(lhs, rhs, "bitand");
        }
        case mir::MirBinaryOp::BitOr: {
            if (lhs->getType()->isIntegerTy() && rhs->getType()->isIntegerTy()) {
                auto lhsBits = lhs->getType()->getIntegerBitWidth();
                auto rhsBits = rhs->getType()->getIntegerBitWidth();
                // 拡張は拡張されるオペランド自身の符号で選ぶ（結果型基準だとushort+intでsext誤用）
                if (lhsBits < rhsBits) {
                    lhs = isUnsignedType(lhs_type)
                              ? builder->CreateZExt(lhs, rhs->getType(), "zext")
                              : builder->CreateSExt(lhs, rhs->getType(), "sext");
                } else if (rhsBits < lhsBits) {
                    rhs = isUnsignedType(rhs_type)
                              ? builder->CreateZExt(rhs, lhs->getType(), "zext")
                              : builder->CreateSExt(rhs, lhs->getType(), "sext");
                }
            }
            return builder->CreateOr(lhs, rhs, "bitor");
        }
        case mir::MirBinaryOp::Shl: {
            // ビット幅を揃える（LLVMはShlの両オペランドに同一型を要求）
            if (lhs->getType()->isIntegerTy() && rhs->getType()->isIntegerTy()) {
                auto lhsBits = lhs->getType()->getIntegerBitWidth();
                auto rhsBits = rhs->getType()->getIntegerBitWidth();
                if (lhsBits < rhsBits) {
                    lhs = isUnsignedType(lhs_type) ? builder->CreateZExt(lhs, rhs->getType())
                                                   : builder->CreateSExt(lhs, rhs->getType());
                } else if (rhsBits < lhsBits) {
                    rhs = isUnsignedType(rhs_type) ? builder->CreateZExt(rhs, lhs->getType())
                                                   : builder->CreateSExt(rhs, lhs->getType());
                }
            }
            // 型幅以上のシフト量はLLVMのshlがpoisonになり経路間で結果が分裂するため、
            // シフト量を幅-1でマスクして全経路同一の挙動（Rust/AArch64/x86実挙動と同じmod幅）を保証する（V8）
            if (lhs->getType()->isIntegerTy()) {
                auto width = lhs->getType()->getIntegerBitWidth();
                rhs = builder->CreateAnd(rhs, llvm::ConstantInt::get(lhs->getType(), width - 1),
                                         "shl_amt");
            }
            return builder->CreateShl(lhs, rhs, "shl");
        }
        case mir::MirBinaryOp::Shr: {
            // ビット幅を揃える（LLVMはAShrの両オペランドに同一型を要求）
            if (lhs->getType()->isIntegerTy() && rhs->getType()->isIntegerTy()) {
                auto lhsBits = lhs->getType()->getIntegerBitWidth();
                auto rhsBits = rhs->getType()->getIntegerBitWidth();
                if (lhsBits < rhsBits) {
                    lhs = isUnsignedType(lhs_type) ? builder->CreateZExt(lhs, rhs->getType())
                                                   : builder->CreateSExt(lhs, rhs->getType());
                } else if (rhsBits < lhsBits) {
                    rhs = isUnsignedType(rhs_type) ? builder->CreateZExt(rhs, lhs->getType())
                                                   : builder->CreateSExt(rhs, lhs->getType());
                }
            }
            // シフト量を幅-1でマスク（Shlと同じくpoison回避で全経路統一。V8）
            if (lhs->getType()->isIntegerTy()) {
                auto width = lhs->getType()->getIntegerBitWidth();
                rhs = builder->CreateAnd(rhs, llvm::ConstantInt::get(lhs->getType(), width - 1),
                                         "shr_amt");
            }
            // 符号なし型は論理シフト、符号付き型は算術シフト
            if (operands_unsigned) {
                return builder->CreateLShr(lhs, rhs, "lshr");
            }
            return builder->CreateAShr(lhs, rhs, "shr");
        }

        // 論理演算
        case mir::MirBinaryOp::And: {
            // bool（i8）を i1 に変換してAND、結果をi8に戻す
            llvm::Value* lhsBool = lhs;
            llvm::Value* rhsBool = rhs;

            if (lhs->getType()->isIntegerTy(8)) {
                lhsBool = builder->CreateICmpNE(lhs, llvm::ConstantInt::get(ctx.getI8Type(), 0),
                                                "lhs_bool");
            }
            if (rhs->getType()->isIntegerTy(8)) {
                rhsBool = builder->CreateICmpNE(rhs, llvm::ConstantInt::get(ctx.getI8Type(), 0),
                                                "rhs_bool");
            }

            auto result = builder->CreateAnd(lhsBool, rhsBool, "logical_and");
            return builder->CreateZExt(result, ctx.getI8Type(), "and_ext");
        }
        case mir::MirBinaryOp::Or: {
            // bool（i8）を i1 に変換してOR、結果をi8に戻す
            llvm::Value* lhsBool = lhs;
            llvm::Value* rhsBool = rhs;

            if (lhs->getType()->isIntegerTy(8)) {
                lhsBool = builder->CreateICmpNE(lhs, llvm::ConstantInt::get(ctx.getI8Type(), 0),
                                                "lhs_bool");
            }
            if (rhs->getType()->isIntegerTy(8)) {
                rhsBool = builder->CreateICmpNE(rhs, llvm::ConstantInt::get(ctx.getI8Type(), 0),
                                                "rhs_bool");
            }

            auto result = builder->CreateOr(lhsBool, rhsBool, "logical_or");
            return builder->CreateZExt(result, ctx.getI8Type(), "or_ext");
        }

        default:
            return nullptr;
    }
}

// 単項演算変換
llvm::Value* MIRToLLVM::convertUnaryOp(mir::MirUnaryOp op, llvm::Value* operand) {
    switch (op) {
        case mir::MirUnaryOp::Not: {
            auto operandType = operand->getType();
            if (operandType->isIntegerTy(1)) {
                // i1のbool値の場合：単純なxor
                return builder->CreateXor(operand, llvm::ConstantInt::getTrue(ctx.getContext()),
                                          "logical_not");
            } else if (operandType->isIntegerTy(8)) {
                // i8のbool値の場合：0との比較
                auto zero = llvm::ConstantInt::get(ctx.getI8Type(), 0);
                auto cmp = builder->CreateICmpEQ(operand, zero, "not_cmp");
                return builder->CreateZExt(cmp, ctx.getI8Type(), "logical_not");
            } else if (operandType->isIntegerTy()) {
                // その他の整数型（i32等）がbool値として使われる場合
                // 0か非0かを判定して論理否定
                auto zero = llvm::ConstantInt::get(operandType, 0);
                auto cmp = builder->CreateICmpEQ(operand, zero, "not_cmp");
                return builder->CreateZExt(cmp, operandType, "logical_not");
            } else {
                // フォールバック：ビット反転
                return builder->CreateNot(operand, "not");
            }
        }
        case mir::MirUnaryOp::Neg: {
            auto operandType = operand->getType();
            // ポインタ型の場合（プリミティブ型implメソッドのself）
            // i8*からi32*にキャストしてloadしてからNeg
            if (operandType->isPointerTy()) {
                // MIRの型情報から実際の型を取得すべきだが、ここでは整数と仮定
                auto intPtrType = llvm::PointerType::get(ctx.getI32Type(), 0);
                auto castedPtr = builder->CreateBitCast(operand, intPtrType, "neg_ptr_cast");
                operand = builder->CreateLoad(ctx.getI32Type(), castedPtr, "neg_ptr_load");
                operandType = operand->getType();
            }
            // 浮動小数点の場合はFNeg、整数の場合はNeg
            if (operandType->isFloatingPointTy()) {
                return builder->CreateFNeg(operand, "fneg");
            }
            return builder->CreateNeg(operand, "neg");
        }
        case mir::MirUnaryOp::BitNot: {
            // ビット反転: ~operand → xor operand, -1
            return builder->CreateNot(operand, "bitnot");
        }
        default:
            return nullptr;
    }
}

// 論理AND演算（短絡評価付き）
llvm::Value* MIRToLLVM::convertLogicalAnd(llvm::Value* lhs, llvm::Value* rhs) {
    auto currentBB = builder->GetInsertBlock();
    auto func = currentBB->getParent();

    auto rhsBB = llvm::BasicBlock::Create(ctx.getContext(), "and.rhs", func);
    auto mergeBB = llvm::BasicBlock::Create(ctx.getContext(), "and.merge", func);

    auto zero = llvm::ConstantInt::get(lhs->getType(), 0);
    auto lhsBool = builder->CreateICmpNE(lhs, zero, "lhs.bool");
    builder->CreateCondBr(lhsBool, rhsBB, mergeBB);

    builder->SetInsertPoint(rhsBB);
    builder->CreateBr(mergeBB);

    builder->SetInsertPoint(mergeBB);
    auto phi = builder->CreatePHI(ctx.getI8Type(), 2, "and.result");
    phi->addIncoming(llvm::ConstantInt::get(ctx.getI8Type(), 0), currentBB);
    phi->addIncoming(rhs, rhsBB);

    return phi;
}

// 論理OR演算（短絡評価付き）
llvm::Value* MIRToLLVM::convertLogicalOr(llvm::Value* lhs, llvm::Value* rhs) {
    auto currentBB = builder->GetInsertBlock();
    auto func = currentBB->getParent();

    auto rhsBB = llvm::BasicBlock::Create(ctx.getContext(), "or.rhs", func);
    auto mergeBB = llvm::BasicBlock::Create(ctx.getContext(), "or.merge", func);

    auto zero = llvm::ConstantInt::get(lhs->getType(), 0);
    auto lhsBool = builder->CreateICmpNE(lhs, zero, "lhs.bool");
    builder->CreateCondBr(lhsBool, mergeBB, rhsBB);

    builder->SetInsertPoint(rhsBB);
    builder->CreateBr(mergeBB);

    builder->SetInsertPoint(mergeBB);
    auto phi = builder->CreatePHI(ctx.getI8Type(), 2, "or.result");
    phi->addIncoming(llvm::ConstantInt::get(ctx.getI8Type(), 1), currentBB);
    phi->addIncoming(rhs, rhsBB);

    return phi;
}

}  // namespace cm::codegen::llvm_backend
