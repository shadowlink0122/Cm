/// @file llvm_operators.cpp
/// @brief 二項演算・単項演算・論理演算処理

#include "internal/syntax/ast/typekey.hpp"
#include "mir_to_llvm.hpp"

#include <functional>
#include <memory>
#include <string>
#include <unordered_map>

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
        // usizeも符号なし演算（USize漏れでdiv/mod/shr/比較がsdiv/srem/ashr/sltになっていた、。isizeは符号付きのため含めない）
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

// 符号付き整数のINT_MIN/-1（および%）はLLVMのsdiv/sremが未定義動作（poison）になり、最適化レベルやバックエンドごとに異なるガベージが出力されていた。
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

// ポインタ演算の要素サイズをDataLayoutから計算する（typeはポインタが指す先の型）。
// 従来は構造体名パターン（Vector→16等）のハードコード推定で、wasm32等のポインタ幅が異なるターゲットや未知の構造体で実レイアウトとずれ、隣接要素の読み書き破壊を起こしていた
int64_t MIRToLLVM::getElementAllocSize(const hir::TypePtr& type) {
    if (!type)
        return 1;

    // 指す先がポインタ（int**・void**など）の場合も、その先へは降りずにポインタ自身の大きさを返す。
    // 従来は最も内側の型まで再帰しており、int**が4バイト、void**が1バイト刻みになってポインタの表の別の位置を指していた
    llvm::Type* llvm_type = convertType(type);
    if (llvm_type && llvm_type->isSized()) {
        return static_cast<int64_t>(module->getDataLayout().getTypeAllocSize(llvm_type));
    }
    // void等のサイズ不定型はバイト単位（void*演算互換）
    return 1;
}

// ポインタ演算の刻み（指す先の型の大きさ）を、候補の型のうち最初に見つかったポインタ型から求める。
// 呼び出し側は結果型（MIRがポインタ演算の結果へ付けたポインタ型）を先に、ポインタ側のオペランドの型を後に渡す
int64_t MIRToLLVM::pointerArithElementSize(const hir::TypePtr& primary,
                                           const hir::TypePtr& fallback) {
    for (const auto* candidate : {&primary, &fallback}) {
        auto resolved = resolveTypeAlias(*candidate);
        if (resolved && resolved->kind == ast::TypeKind::Pointer && resolved->element_type) {
            return getElementAllocSize(resolved->element_type);
        }
    }
    return 1;
}

// 添字・ポインタ演算の整数をポインタ幅の演算に使う64bitへ広げる（typeはその整数のHIR型）。
// 符号なしの型（utiny・ushort・uint・char等）はゼロ拡張、符号付きの型は符号拡張にする。
// 従来は符号を見ずに符号拡張しており（8bitと16bitは拡張自体を省いてgetelementptrの符号付き解釈に任せていた）、utinyの200が-56、ushortの40000が-25536の変位になって手前の領域を読み書きしていた
llvm::Value* MIRToLLVM::widenIndexToI64(llvm::Value* value, const hir::TypePtr& type) {
    if (!value || !value->getType()->isIntegerTy()) {
        return value;
    }
    const unsigned bits = value->getType()->getIntegerBitWidth();
    if (bits == 64) {
        return value;
    }
    if (bits > 64) {
        return builder->CreateTrunc(value, ctx.getI64Type(), "idx_trunc");
    }
    // i1（比較結果のbool）は0か1なのでゼロ拡張する
    const bool zero_extend = bits == 1 || isUnsignedType(resolveTypeAlias(type));
    return zero_extend ? builder->CreateZExt(value, ctx.getI64Type(), "idx_zext")
                       : builder->CreateSExt(value, ctx.getI64Type(), "idx_ext");
}

// 型ツリーが総称パラメータ名への参照を含むか（置換後に未解決の参照が残る場合の判定）
static bool typeMentionsParam(const hir::TypePtr& t, const std::vector<std::string>& params) {
    if (!t) {
        return false;
    }
    if (!t->name.empty()) {
        for (const auto& p : params) {
            if (t->name == p) {
                return true;
            }
        }
    }
    if (typeMentionsParam(t->element_type, params)) {
        return true;
    }
    for (const auto& arg : t->type_args) {
        if (typeMentionsParam(arg, params)) {
            return true;
        }
    }
    return false;
}

// タグ付きユニオン型名からenum定義を引く（__TaggedUnion_接頭辞・型引数表記・特殊化サフィックスを剥がして照合）
const mir::MirEnum* MIRToLLVM::lookupEnumDefByTypeName(const std::string& rawName) const {
    std::string name = rawName;
    if (name.rfind("__TaggedUnion_", 0) == 0) {
        name = name.substr(14);
    }
    auto lt = name.find('<');
    if (lt != std::string::npos) {
        name = name.substr(0, lt);
    }
    auto it = enumDefs.find(name);
    if (it != enumDefs.end()) {
        return it->second;
    }
    const std::string base = cm::ast::typekey::spec_base_name(name);
    if (base != name) {
        it = enumDefs.find(base);
        if (it != enumDefs.end()) {
            return it->second;
        }
    }
    return nullptr;
}

// 総称enumのメンバフィールド型を比較サイトの型引数で具象化する。
// 置換できず総称パラメータ参照が残る場合はnullptr（呼び出し側がペイロード領域のバイト比較へフォールバック）
hir::TypePtr MIRToLLVM::concretizeEnumFieldType(const hir::TypePtr& fieldType,
                                                const mir::MirEnum& def,
                                                const hir::TypePtr& enumType) const {
    if (!fieldType) {
        return nullptr;
    }
    if (def.generic_params.empty()) {
        return fieldType;
    }
    std::vector<hir::TypePtr> args = enumType ? enumType->type_args : std::vector<hir::TypePtr>{};
    if (args.empty() && enumType) {
        // '$'エンコード名で届いた場合は名前から型引数を復元する（context.cppのstruct_layout_fieldsと同じ流儀）
        std::string n = enumType->name;
        if (n.rfind("__TaggedUnion_", 0) == 0) {
            n = n.substr(14);
        }
        if (cm::ast::typekey::is_encoded_key(n)) {
            args = cm::ast::typekey::decode_type_args(n);
        }
    }
    if (args.size() == def.generic_params.size()) {
        std::unordered_map<std::string, hir::TypePtr> subst;
        for (size_t i = 0; i < def.generic_params.size(); ++i) {
            subst[def.generic_params[i]] = args[i];
        }
        auto result = ast::substitute_type_params(fieldType, subst);
        if (!typeMentionsParam(result, def.generic_params)) {
            return result;
        }
        return nullptr;
    }
    // 型引数が失われている場合、総称参照を含まないフィールドのみ具象として扱える
    return typeMentionsParam(fieldType, def.generic_params) ? nullptr : fieldType;
}

// 型が内容比較を要する間接参照（string/動的スライス）を含むか。
// 含まない集約は全バイト比較が構造的等値と一致するため、従来の高速経路を維持する
bool MIRToLLVM::typeNeedsDeepEquals(const hir::TypePtr& type, int depth) {
    if (!type || depth > 16) {
        return false;
    }
    auto t = resolveTypeAlias(type);
    if (!t) {
        return false;
    }
    switch (t->kind) {
        case hir::TypeKind::String:
        case hir::TypeKind::CString:
            return true;
        case hir::TypeKind::Array:
            // 動的スライスはポインタ格納のため内容比較（cm_slice_equal）が必要
            if (!t->array_size.has_value()) {
                return true;
            }
            return typeNeedsDeepEquals(t->element_type, depth + 1);
        case hir::TypeKind::Struct:
        case hir::TypeKind::Generic: {
            // インターフェース値（fat pointer）は従来どおりバイト比較
            if (isInterfaceType(t->name)) {
                return false;
            }
            if (const auto* enumDef = lookupEnumDefByTypeName(t->name)) {
                for (const auto& member : enumDef->members) {
                    for (const auto& [fieldName, fieldType] : member.fields) {
                        auto concrete = concretizeEnumFieldType(fieldType, *enumDef, t);
                        if (concrete && typeNeedsDeepEquals(concrete, depth + 1)) {
                            return true;
                        }
                    }
                }
                return false;
            }
            auto it = structDefs.find(t->name);
            if (it != structDefs.end() && it->second) {
                for (const auto& field : it->second->fields) {
                    if (typeNeedsDeepEquals(field.type, depth + 1)) {
                        return true;
                    }
                }
            }
            return false;
        }
        default:
            return false;
    }
}

// 領域のバイト等値比較（cm_array_equal、要素サイズ1）
llvm::Value* MIRToLLVM::emitBytesEquals(llvm::Value* lhsPtr, llvm::Value* rhsPtr, uint64_t size) {
    auto equalFunc = declareExternalFunction("cm_array_equal");
    auto sizeVal = llvm::ConstantInt::get(ctx.getI64Type(), size);
    auto oneVal = llvm::ConstantInt::get(ctx.getI64Type(), 1);
    return builder->CreateCall(equalFunc, {lhsPtr, rhsPtr, sizeVal, sizeVal, oneVal}, "struct_eq");
}

// 指定アドレスにある値を型主導で等値比較する（string=内容、スライス=cm_slice_equal、集約=再帰、他=icmp/fcmp）。
// 比較を構成できない場合はnullptr（呼び出し側が領域バイト比較へフォールバック）
llvm::Value* MIRToLLVM::emitValueEqualsAt(llvm::Value* lhsPtr, llvm::Value* rhsPtr,
                                          const hir::TypePtr& type, int depth) {
    if (!type || depth > 16) {
        return nullptr;
    }
    auto t = resolveTypeAlias(type);
    if (!t) {
        return nullptr;
    }
    switch (t->kind) {
        case hir::TypeKind::String:
        case hir::TypeKind::CString: {
            auto lv = builder->CreateLoad(ctx.getPtrType(), lhsPtr, "deepeq_str_l");
            auto rv = builder->CreateLoad(ctx.getPtrType(), rhsPtr, "deepeq_str_r");
            auto strcmpFunc = module->getOrInsertFunction(
                "cm_strcmp", llvm::FunctionType::get(ctx.getI32Type(),
                                                     {ctx.getPtrType(), ctx.getPtrType()}, false));
            auto cmpResult = builder->CreateCall(strcmpFunc, {lv, rv}, "deepeq_strcmp");
            return builder->CreateICmpEQ(cmpResult, llvm::ConstantInt::get(ctx.getI32Type(), 0),
                                         "deepeq_streq");
        }
        case hir::TypeKind::Array: {
            if (!t->array_size.has_value()) {
                // 動的スライス: CmSlice*を取り出して内容比較
                auto lv = builder->CreateLoad(ctx.getPtrType(), lhsPtr, "deepeq_sl_l");
                auto rv = builder->CreateLoad(ctx.getPtrType(), rhsPtr, "deepeq_sl_r");
                auto sliceEqFunc = module->getOrInsertFunction(
                    "cm_slice_equal",
                    llvm::FunctionType::get(ctx.getI8Type(), {ctx.getPtrType(), ctx.getPtrType()},
                                            false));
                auto eqResult = builder->CreateCall(sliceEqFunc, {lv, rv}, "deepeq_slice");
                return builder->CreateICmpNE(eqResult, llvm::ConstantInt::get(ctx.getI8Type(), 0),
                                             "deepeq_slice_b");
            }
            llvm::Type* arrTy = convertType(t);
            if (!arrTy || !arrTy->isArrayTy()) {
                return nullptr;
            }
            const auto& dataLayout = module->getDataLayout();
            // 間接参照要素を含まない固定長配列は従来どおり全バイト比較
            if (!typeNeedsDeepEquals(t, depth)) {
                return emitBytesEquals(lhsPtr, rhsPtr, dataLayout.getTypeAllocSize(arrTy));
            }
            const uint64_t count = arrTy->getArrayNumElements();
            if (count == 0) {
                return builder->getTrue();
            }
            // 間接参照要素を含む固定長配列は要素毎に比較するループを発行する（不一致で早期脱出）
            auto& llvmCtx = ctx.getContext();
            auto* func = builder->GetInsertBlock()->getParent();
            auto* i64Ty = ctx.getI64Type();
            auto* preBB = builder->GetInsertBlock();
            auto* loopBB = llvm::BasicBlock::Create(llvmCtx, "deepeq_arr_loop", func);
            auto* latchBB = llvm::BasicBlock::Create(llvmCtx, "deepeq_arr_latch", func);
            auto* doneBB = llvm::BasicBlock::Create(llvmCtx, "deepeq_arr_done", func);
            builder->CreateBr(loopBB);
            builder->SetInsertPoint(loopBB);
            auto* idx = builder->CreatePHI(i64Ty, 2, "deepeq_arr_idx");
            idx->addIncoming(llvm::ConstantInt::get(i64Ty, 0), preBB);
            auto* zero = llvm::ConstantInt::get(i64Ty, 0);
            auto* lep = builder->CreateInBoundsGEP(arrTy, lhsPtr, {zero, idx}, "deepeq_arr_lep");
            auto* rep = builder->CreateInBoundsGEP(arrTy, rhsPtr, {zero, idx}, "deepeq_arr_rep");
            llvm::Value* elemEq = emitValueEqualsAt(lep, rep, t->element_type, depth + 1);
            if (!elemEq) {
                elemEq = emitBytesEquals(lep, rep,
                                         dataLayout.getTypeAllocSize(arrTy->getArrayElementType()));
            }
            // 要素比較が入れ子の制御フローを発行した場合に備え、現在のブロックからlatchへ分岐する
            llvm::BasicBlock* elemEndBB = builder->GetInsertBlock();
            builder->CreateCondBr(elemEq, latchBB, doneBB);
            builder->SetInsertPoint(latchBB);
            auto* nextIdx =
                builder->CreateAdd(idx, llvm::ConstantInt::get(i64Ty, 1), "deepeq_arr_next");
            idx->addIncoming(nextIdx, latchBB);
            auto* loopDone = builder->CreateICmpEQ(nextIdx, llvm::ConstantInt::get(i64Ty, count),
                                                   "deepeq_arr_done_c");
            builder->CreateCondBr(loopDone, doneBB, loopBB);
            builder->SetInsertPoint(doneBB);
            auto* phi = builder->CreatePHI(builder->getInt1Ty(), 2, "deepeq_arr_eq");
            phi->addIncoming(builder->getFalse(), elemEndBB);
            phi->addIncoming(builder->getTrue(), latchBB);
            return phi;
        }
        case hir::TypeKind::Struct:
        case hir::TypeKind::Generic:
            return emitAggregateEquals(lhsPtr, rhsPtr, t, depth + 1);
        case hir::TypeKind::Pointer: {
            auto lv = builder->CreateLoad(ctx.getPtrType(), lhsPtr, "deepeq_ptr_l");
            auto rv = builder->CreateLoad(ctx.getPtrType(), rhsPtr, "deepeq_ptr_r");
            return builder->CreateICmpEQ(lv, rv, "deepeq_ptr");
        }
        default: {
            llvm::Type* valTy = convertType(t);
            if (!valTy ||
                !(valTy->isIntegerTy() || valTy->isFloatingPointTy() || valTy->isPointerTy())) {
                return nullptr;
            }
            auto lv = builder->CreateLoad(valTy, lhsPtr, "deepeq_l");
            auto rv = builder->CreateLoad(valTy, rhsPtr, "deepeq_r");
            if (valTy->isFloatingPointTy()) {
                return builder->CreateFCmpOEQ(lv, rv, "deepeq_feq");
            }
            return builder->CreateICmpEQ(lv, rv, "deepeq_eq");
        }
    }
}

// タグ付きユニオンの等値比較: タグ一致を確認した後、タグ値でswitchして変種毎にペイロードを型に応じて比較する。
// タグ不一致はfalse、ペイロード無し変種はタグ一致のみでtrue（不一致タグのペイロード領域には触れない）
llvm::Value* MIRToLLVM::emitTaggedUnionEquals(llvm::Value* lhsPtr, llvm::Value* rhsPtr,
                                              const hir::TypePtr& type, const mir::MirEnum& def,
                                              llvm::Type* aggTy, int depth) {
    auto* tagLP = builder->CreateStructGEP(aggTy, lhsPtr, 0, "enumeq_tagp_l");
    auto* tagRP = builder->CreateStructGEP(aggTy, rhsPtr, 0, "enumeq_tagp_r");
    auto* tagL = builder->CreateLoad(ctx.getI32Type(), tagLP, "enumeq_tag_l");
    auto* tagR = builder->CreateLoad(ctx.getI32Type(), tagRP, "enumeq_tag_r");
    llvm::Value* tagEq = builder->CreateICmpEQ(tagL, tagR, "enumeq_tag");

    // ペイロード付き変種を収集（無ければタグ比較のみで完結）
    std::vector<const mir::MirEnumMember*> payloadMembers;
    for (const auto& member : def.members) {
        if (member.has_data()) {
            payloadMembers.push_back(&member);
        }
    }
    if (payloadMembers.empty()) {
        return tagEq;
    }

    auto& llvmCtx = ctx.getContext();
    auto* func = builder->GetInsertBlock()->getParent();
    auto* entryBB = builder->GetInsertBlock();
    auto* payloadBB = llvm::BasicBlock::Create(llvmCtx, "enumeq_payload", func);
    auto* defaultBB = llvm::BasicBlock::Create(llvmCtx, "enumeq_nopayload", func);
    auto* mergeBB = llvm::BasicBlock::Create(llvmCtx, "enumeq_merge", func);
    builder->CreateCondBr(tagEq, payloadBB, mergeBB);

    // タグ一致時: 変種毎に分岐（ペイロード無し変種はdefault=一致確定）
    builder->SetInsertPoint(payloadBB);
    auto* sw = builder->CreateSwitch(tagL, defaultBB, static_cast<unsigned>(payloadMembers.size()));
    const uint64_t payloadSize =
        module->getDataLayout().getTypeAllocSize(aggTy->getStructElementType(1));
    std::vector<std::pair<llvm::BasicBlock*, llvm::Value*>> variantResults;
    for (const auto* member : payloadMembers) {
        auto* caseBB = llvm::BasicBlock::Create(llvmCtx, "enumeq_v_" + member->name, func);
        sw->addCase(llvm::ConstantInt::get(builder->getInt32Ty(),
                                           static_cast<uint64_t>(member->tag_value), true),
                    caseBB);
        builder->SetInsertPoint(caseBB);
        auto* plp = builder->CreateStructGEP(aggTy, lhsPtr, 1, "enumeq_pl");
        auto* prp = builder->CreateStructGEP(aggTy, rhsPtr, 1, "enumeq_pr");
        llvm::Value* eq = nullptr;
        // Cmのenumペイロードは単一値（複数値はstructに包む仕様）。型を特定できる場合のみ型主導で比較する
        if (member->fields.size() == 1) {
            auto fieldType = concretizeEnumFieldType(member->fields[0].second, def, type);
            if (fieldType) {
                eq = emitValueEqualsAt(plp, prp, fieldType, depth + 1);
            }
        }
        if (!eq) {
            // 型を特定できないペイロードは従来どおり領域のバイト比較
            eq = emitBytesEquals(plp, prp, payloadSize);
        }
        variantResults.emplace_back(builder->GetInsertBlock(), eq);
        builder->CreateBr(mergeBB);
    }
    builder->SetInsertPoint(defaultBB);
    builder->CreateBr(mergeBB);

    builder->SetInsertPoint(mergeBB);
    auto* phi = builder->CreatePHI(
        builder->getInt1Ty(), static_cast<unsigned>(variantResults.size()) + 2, "enumeq_result");
    phi->addIncoming(builder->getFalse(), entryBB);
    phi->addIncoming(builder->getTrue(), defaultBB);
    for (const auto& [bb, value] : variantResults) {
        phi->addIncoming(value, bb);
    }
    return phi;
}

// 集約値（構造体・ペイロード付きenum）の構造的等値をIRとして発行する（Eq/Ne共用。戻り値はi1）。
// 集約allocaはH4で全体ゼロ初期化され、enum構築時も未使用ペイロード領域は0のまま・コピーは全バイト伝播のため、
// 間接参照（string/動的スライス）を含まない集約はcm_array_equal（要素サイズ1のバイト比較）で構造的等値を判定できる。
// 間接参照を含む場合はバイト比較だとポインタ値比較になり内容一致でもfalseになるため、
// enumはタグ+変種毎のペイロード比較、構造体はフィールド毎の比較を発行する。
// LLVM構造体型へ解決できない場合はnullptrでcatch-allへ委ねる（従来挙動の維持）。
// Eq実装のある構造体はMIRでop_eq呼び出しへ脱糖済みのため、ここへ届く生Eqはenum・derive合成本体のネスト構造体フィールド・総称特殊化後の本体のみ
llvm::Value* MIRToLLVM::emitAggregateEquals(llvm::Value* lhsPtr, llvm::Value* rhsPtr,
                                            const hir::TypePtr& type, int depth) {
    // LLVM型解決は従来どおり生の型で行う（typedef名の正規化はconvertType内部で処理される）
    llvm::Type* aggTy = convertType(type);
    if (!aggTy || !aggTy->isStructTy()) {
        return nullptr;
    }
    const auto& dataLayout = module->getDataLayout();
    const uint64_t allocSize = dataLayout.getTypeAllocSize(aggTy);
    auto t = resolveTypeAlias(type);
    if (!t) {
        t = type;
    }
    // 間接参照を含まない集約は従来どおり全バイト比較（PODの高速経路。深さ上限超過時も安全側で同様）
    if (depth > 16 || !typeNeedsDeepEquals(t)) {
        return emitBytesEquals(lhsPtr, rhsPtr, allocSize);
    }
    // ペイロード付きenum（タグ付きユニオン）: タグ一致+変種毎のペイロード比較
    if (const auto* enumDef = lookupEnumDefByTypeName(t->name)) {
        // LLVM型は正準の__TaggedUnion_名で引き直す（元のenum名のまま届いた場合の形状ずれを避ける）
        llvm::Type* tuTy = aggTy;
        if (t->name.rfind("__TaggedUnion_", 0) != 0) {
            auto tagged = std::make_shared<hir::Type>(hir::TypeKind::Struct);
            tagged->name = "__TaggedUnion_" + enumDef->name;
            tagged->type_args = t->type_args;
            tuTy = convertType(tagged);
        }
        if (tuTy && tuTy->isStructTy() && tuTy->getStructNumElements() == 2) {
            return emitTaggedUnionEquals(lhsPtr, rhsPtr, t, *enumDef, tuTy, depth);
        }
        return emitBytesEquals(lhsPtr, rhsPtr, allocSize);
    }
    // 構造体: フィールド毎の比較（定義が引けない・レイアウト不一致の場合は従来のバイト比較）
    auto sit = structDefs.find(t->name);
    if (sit == structDefs.end() || !sit->second ||
        aggTy->getStructNumElements() != sit->second->fields.size()) {
        return emitBytesEquals(lhsPtr, rhsPtr, allocSize);
    }
    const auto& fields = sit->second->fields;
    llvm::Value* result = builder->getTrue();
    for (size_t i = 0; i < fields.size(); ++i) {
        auto* flp = builder->CreateStructGEP(aggTy, lhsPtr, static_cast<unsigned>(i), "deepeq_f_l");
        auto* frp = builder->CreateStructGEP(aggTy, rhsPtr, static_cast<unsigned>(i), "deepeq_f_r");
        llvm::Value* fieldEq = emitValueEqualsAt(flp, frp, fields[i].type, depth + 1);
        if (!fieldEq) {
            fieldEq = emitBytesEquals(
                flp, frp,
                dataLayout.getTypeAllocSize(aggTy->getStructElementType(static_cast<unsigned>(i))));
        }
        result = builder->CreateAnd(result, fieldEq, "deepeq_and");
    }
    return result;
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
    // 構造体値（ペイロード付きenumのタグ付きユニオンを含む）の判定。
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
    // 構造体値同士の等値はemitAggregateEqualsが発行する（PODは全バイト比較・string/スライス内包時は深い構造比較）
    switch (op) {
        // 算術演算
        case mir::MirBinaryOp::Add: {
            auto lhsType = lhs->getType();
            auto rhsType = rhs->getType();

            // ポインタ演算: pointer + int
            if (lhsType->isPointerTy() && rhsType->isIntegerTy()) {
                // 要素サイズを取得（結果型はMIRがポインタ型に決めている。決まっていなければポインタ側の型を使う）
                const int64_t elem_size = pointerArithElementSize(result_type, lhs_type);
                auto idx = widenIndexToI64(rhs, rhs_type);

                // オフセットを要素サイズで乗算
                if (elem_size > 1) {
                    auto size_val = llvm::ConstantInt::get(ctx.getI64Type(), elem_size);
                    idx = builder->CreateMul(idx, size_val, "scaled_idx");
                }

                return builder->CreateGEP(ctx.getI8Type(), lhs, idx, "ptr_add");
            }

            // ポインタ演算: int + pointer（pointer + int と同じアドレスにする）
            if (lhsType->isIntegerTy() && rhsType->isPointerTy()) {
                const int64_t elem_size = pointerArithElementSize(result_type, rhs_type);
                auto idx = widenIndexToI64(lhs, lhs_type);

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
                const int64_t elem_size = pointerArithElementSize(result_type, lhs_type);
                auto idx = widenIndexToI64(rhs, rhs_type);

                // オフセットを要素サイズで乗算してから負にする
                if (elem_size > 1) {
                    auto size_val = llvm::ConstantInt::get(ctx.getI64Type(), elem_size);
                    idx = builder->CreateMul(idx, size_val, "scaled_idx");
                }

                auto negIdx = builder->CreateNeg(idx, "neg_idx");
                return builder->CreateGEP(ctx.getI8Type(), lhs, negIdx, "ptr_sub");
            }

            // ポインタ差分: pointer - pointer（型検査どおり要素数の差をlongで返す）。
            // バイト単位の差を要素の大きさで割る（結果型はlongなので、刻みは左辺のポインタ型から求める）
            if (lhsType->isPointerTy() && rhsType->isPointerTy()) {
                auto lhsInt = builder->CreatePtrToInt(lhs, ctx.getI64Type(), "ptr_to_int");
                auto rhsInt = builder->CreatePtrToInt(rhs, ctx.getI64Type(), "ptr_to_int");
                llvm::Value* diff = builder->CreateSub(lhsInt, rhsInt, "ptr_diff");
                int64_t elem_size = pointerArithElementSize(lhs_type, rhs_type);
                if (elem_size > 1) {
                    auto size_val = llvm::ConstantInt::get(ctx.getI64Type(), elem_size);
                    diff = builder->CreateSDiv(diff, size_val, "ptr_diff_elems");
                }
                return diff;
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
            // 符号付きはINT_MIN/-1のオーバーフローUBをガードしてラップ値（INT_MIN）へ確定させる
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
            // 符号付きはINT_MIN%-1のオーバーフローUBをガードしてラップ値（0）へ確定させる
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
            // 構造体値（enumのタグ付きユニオン含む）同士は構造的等値比較（strcmpのcatch-allより先に判定する）
            if (struct_value_compare && lhs->getType()->isPointerTy() &&
                rhs->getType()->isPointerTy()) {
                if (auto* structEq = emitAggregateEquals(lhs, rhs, lhs_type)) {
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
                // IEEE754/Cの!=はunordered-not-equal（NaN != NaNはtrue）なのでUNEを使う（ONEだとNaN比較で==と!=が両方falseになる）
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
            // 構造体値（enumのタグ付きユニオン含む）同士は構造的等値比較の否定（Eqと同じ理由）
            if (struct_value_compare && lhs->getType()->isPointerTy() &&
                rhs->getType()->isPointerTy()) {
                if (auto* structEq = emitAggregateEquals(lhs, rhs, lhs_type)) {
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
