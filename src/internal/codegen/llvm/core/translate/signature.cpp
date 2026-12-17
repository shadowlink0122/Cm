/// @file signature.cpp
/// @brief 関数シグネチャ変換（LLVMの関数の宣言、C ABIの境界での整数の拡張属性、同じ名前の関数のシグネチャの照合）

#include "internal/base/debug/codegen.hpp"
#include "internal/codegen/llvm/core/abi/extension.hpp"
#include "internal/codegen/llvm/core/mir_to_llvm.hpp"
#include "internal/codegen/llvm/monitoring/compilation_guard.hpp"

#include <iostream>
#include <llvm/IR/InlineAsm.h>
#include <llvm/IR/Verifier.h>
#include <llvm/Support/raw_ostream.h>
#include <map>
#include <queue>
#include <set>
#include <sstream>
#include <stdexcept>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace cm::codegen::llvm_backend {

// 型（typedefは解決する）に対応するC ABIの拡張属性
llvm::Attribute::AttrKind MIRToLLVM::narrowIntExtensionOf(const hir::TypePtr& type) const {
    auto resolved = resolveTypeAlias(type);
    return resolved ? abi::narrowIntExtension(resolved->kind) : llvm::Attribute::None;
}

// C ABIの境界でint未満の整数を拡張する属性を付ける（方針は abi/extension.cpp の冒頭を参照）
void MIRToLLVM::applyNarrowIntAbi(llvm::Function* llvmFunc, const mir::MirFunction& func,
                                  bool returnsFromAsm) {
    if (!llvmFunc) {
        return;
    }
    // i8とi16以外へ付けるとLLVMの検証で不正な属性になるため、型が合う位置にだけ付ける
    auto narrow = [](llvm::Type* type) { return type->isIntegerTy(8) || type->isIntegerTy(16); };

    if (func.is_extern) {
        // extern宣言の仮引数: 呼び出す側のCmが拡張してから渡す（Cの関数は拡張済みを前提に読む）
        if (llvmFunc->arg_size() != func.arg_locals.size()) {
            return;  // 別のシグネチャで宣言済みの関数は位置が対応しないため触らない
        }
        for (unsigned i = 0; i < llvmFunc->arg_size(); ++i) {
            const auto arg_local = func.arg_locals[i];
            if (arg_local >= func.locals.size()) {
                continue;
            }
            const auto kind = narrowIntExtensionOf(func.locals[arg_local].type);
            if (kind != llvm::Attribute::None && narrow(llvmFunc->getArg(i)->getType())) {
                llvmFunc->addParamAttr(i, kind);
            }
        }
        return;
    }

    // 本体を持つCmの関数の戻り値: 返す側のCmが拡張する（Cから直接呼ばれる場合と関数ポインタで渡される場合を含む）
    // 本体の無い宣言（アセンブリやCで実装した関数の前方宣言）は拡張を保証できないため付けない
    // アセンブリのret命令で直接戻る関数（naked関数を含む）も、戻り値はアセンブリが置いたレジスタの値そのもので拡張を保証できないため付けない
    // 仮引数には付けない（拡張しない呼び出し元から呼ばれても値が化けないよう、受け取る側では拡張済みを仮定しない）
    if (func.basic_blocks.empty() || returnsFromAsm ||
        llvmFunc->hasFnAttribute(llvm::Attribute::Naked) ||
        func.return_local >= func.locals.size()) {
        return;
    }
    const auto kind = narrowIntExtensionOf(func.locals[func.return_local].type);
    if (kind != llvm::Attribute::None && narrow(llvmFunc->getReturnType())) {
        llvmFunc->addRetAttr(kind);
    }
}

llvm::Function* MIRToLLVM::convertFunctionSignature(const mir::MirFunction& func) {
    // ランタイム関数（cm_で始まる）は既存の宣言を使用
    if (func.name.find("cm_") == 0) {
        // 既存の関数があればそれを返す
        if (auto existingFunc = module->getFunction(func.name)) {
            return existingFunc;
        }
        // なければ declareExternalFunction で宣言
        return declareExternalFunction(func.name);
    }

    // パラメータ型
    std::vector<llvm::Type*> paramTypes;
    // ホストOS環境のmainはargc/argvを受け取る（Cm言語仕様のmainは無引数のまま、
    // プロローグでcm_args_initへ保存しstd::env::args()から取得する。セルフホスト準備 第3段）
    if (func.name == "main" && isHostedTarget) {
        paramTypes.push_back(ctx.getI32Type());
        paramTypes.push_back(ctx.getPtrType());
    }
    for (const auto& arg_local : func.arg_locals) {
        // 引数の型を適切に変換
        if (arg_local < func.locals.size()) {
            auto& local = func.locals[arg_local];
            if (local.type) {
                // インターフェース型かチェック
                if (isInterfaceType(local.type->name)) {
                    // インターフェース型はfat pointer構造体を値渡し
                    auto fatPtrType = getInterfaceFatPtrType(local.type->name);
                    paramTypes.push_back(fatPtrType);
                } else {
                    auto llvmType = convertType(local.type);
                    // 構造体の場合、ABIに従って値渡しかポインタ渡しを決定
                    if (local.type->kind == hir::TypeKind::Struct) {
                        if (isSmallStruct(local.type)) {
                            // 16バイト以下: 値渡し（System V ABI準拠）
                            paramTypes.push_back(llvmType);
                        } else {
                            // 16バイト超: ポインタ渡し
                            paramTypes.push_back(ctx.getPtrType());
                        }
                    } else {
                        paramTypes.push_back(llvmType);
                    }
                }
            } else {
                paramTypes.push_back(ctx.getI32Type());  // デフォルト
            }
        } else {
            paramTypes.push_back(ctx.getI32Type());  // デフォルト
        }
    }

    // 戻り値型
    // main関数は常にi32を返す（C標準準拠）
    // 16バイト超構造体の戻り値はsret（先頭の隠し出力ポインタ）へ変換する（C14 Phase 4。
    // 第一級集約returnのSROA全展開によるO2二次爆発を防ぐ）
    bool useSret = needsSretReturn(func);
    llvm::Type* returnType;
    if (func.name == "main") {
        returnType = ctx.getI32Type();
    } else if (useSret) {
        returnType = ctx.getVoidType();
        paramTypes.insert(paramTypes.begin(), ctx.getPtrType());
    } else {
        returnType = ctx.getVoidType();
        if (func.return_local < func.locals.size()) {
            auto& returnLocal = func.locals[func.return_local];
            if (returnLocal.type && returnLocal.type->kind != hir::TypeKind::Void) {
                returnType = convertType(returnLocal.type);
            }
        }
    }

    // 関数型（可変長引数を考慮）
    auto funcType = llvm::FunctionType::get(returnType, paramTypes, func.is_variadic);

    // extern関数の場合は既存の関数を再利用（重複宣言を防ぐ）
    if (func.is_extern) {
        // 既存の関数があればそれを使い、なければ宣言のみ作成
        llvm::Function* externFunc = module->getFunction(func.name);
        if (!externFunc) {
            auto callee = module->getOrInsertFunction(func.name, funcType);
            externFunc = llvm::cast<llvm::Function>(callee.getCallee());
        }
        applyNarrowIntAbi(externFunc, func);
        return externFunc;
    }

    // 関数作成
    // 同名の関数が先に宣言されている場合（コンテキストが用意した補助関数の宣言等）、シグネチャ不一致なら削除して正しいシグネチャで再作成する
    // MIRの同名の関数は宣言ループで1つにまとめるため、ここで別のCm関数の宣言を消すことはない
    if (auto existingFunc = module->getFunction(func.name)) {
        if (existingFunc->getFunctionType() != funcType) {
            existingFunc->eraseFromParent();
        } else {
            return existingFunc;  // 同じシグネチャなら既存関数を返す
        }
    }
    auto llvmFunc =
        llvm::Function::Create(funcType, llvm::Function::ExternalLinkage, func.name, module);

    // sretパラメータへ属性を付与（最適化に呼び出し元バッファへの直接書き込みであることを伝える）
    if (useSret && func.return_local < func.locals.size()) {
        auto retLlvmType = convertType(func.locals[func.return_local].type);
        llvmFunc->addParamAttr(
            0, llvm::Attribute::get(ctx.getContext(), llvm::Attribute::StructRet, retLlvmType));
        llvmFunc->addParamAttr(0, llvm::Attribute::get(ctx.getContext(), llvm::Attribute::NoAlias));
    }

    // R11: inline修飾子をinlinehint属性へ伝搬する（従来はパースのみで黙殺されIRに現れなかった）
    if (func.is_inline) {
        llvmFunc->addFnAttr(llvm::Attribute::InlineHint);
    }

    // アロケータ関数にはnoinline属性を追加
    // LLVMが積極的にインライン化してから削除するのを防ぐ
    if (func.name.find("alloc") != std::string::npos ||
        func.name.find("dealloc") != std::string::npos ||
        func.name.find("reallocate") != std::string::npos) {
        llvmFunc->addFnAttr(llvm::Attribute::NoInline);
    }

    // ASM文を含む関数にnoinline属性を追加
    // MIRレベルではshould_inlineで抑制済みだが、LLVMの最適化パスによる
    // インライン展開も防止する必要がある（レジスタ割当変更・ret先不在を防ぐ）
    // ASMのret/iret命令で直接戻るかどうかは、戻り値の拡張属性の判定（applyNarrowIntAbi）にも使う
    bool hasRetInAsm = false;
    {
        bool hasAsm = false;
        bool hasNonAsmStmt = false;  // ASM以外のステートメントが存在するか
        for (const auto& bb : func.basic_blocks) {
            if (!bb)
                continue;
            for (const auto& stmt : bb->statements) {
                if (!stmt)
                    continue;
                if (stmt->kind == mir::MirStatement::Asm) {
                    hasAsm = true;
                    const auto& asmData = std::get<mir::MirStatement::AsmData>(stmt->data);
                    // ASMコード内にret/iret命令があるか検出
                    std::string code = asmData.code;
                    for (size_t p = 0; p < code.size(); ++p) {
                        bool found = false;
                        if (p + 3 <= code.size() && code.substr(p, 3) == "ret") {
                            size_t end = p + 3;
                            if (end < code.size() && code[end] == 'q')
                                end++;
                            bool prevOk = (p == 0 || !std::isalnum(code[p - 1]));
                            bool nextOk = (end >= code.size() || !std::isalnum(code[end]));
                            if (prevOk && nextOk)
                                found = true;
                        }
                        if (p + 4 <= code.size() && code.substr(p, 4) == "iret") {
                            size_t end = p + 4;
                            if (end < code.size() && code[end] == 'q')
                                end++;
                            bool prevOk = (p == 0 || !std::isalnum(code[p - 1]));
                            bool nextOk = (end >= code.size() || !std::isalnum(code[end]));
                            if (prevOk && nextOk)
                                found = true;
                        }
                        if (found)
                            hasRetInAsm = true;
                    }
                } else {
                    // ASM以外のステートメント（関数呼び出し、変数宣言等）
                    hasNonAsmStmt = true;
                }
            }
        }
        if (hasAsm) {
            llvmFunc->addFnAttr(llvm::Attribute::NoInline);
            // ret/iretを含む純ASM関数にのみNaked属性を付与
            // Naked属性でprologue/epilogue除去（operandの有無に関わらず）
            // 注意: ASMとCmコードが混在する関数（例: syscall_entry）には
            // Naked属性を付与しない。Naked関数ではASM文のみ出力されるため、混在関数の通常コード（関数呼び出し等）が省略されてGPFを引き起こす
            if (hasRetInAsm && !hasNonAsmStmt) {
                llvmFunc->addFnAttr(llvm::Attribute::Naked);
            }
        }
    }

    // UEFIターゲットでは全関数にWin64呼出規約を設定
    // UEFIはWindows x64 ABIを使用（RCX, RDX, R8, R9）
    // efi_mainだけでなく全関数に適用しないと3引数以上の関数でポインタが破損する
    if (isUefiTarget) {
        llvmFunc->setCallingConv(llvm::CallingConv::Win64);
        // LLVMのO2パイプラインのインライン展開を防止
        // インライン展開されるとefi_mainの引数レジスタ(rcx/rdx)がインライン展開されたコードのself/引数として上書きされ、UEFIデータ構造が破壊される
        llvmFunc->addFnAttr(llvm::Attribute::NoInline);
        // スタックプローブ無効化
        // LLVMはWindowsターゲットで4KB以上のスタックフレームに___chkstk_msを挿入するが、UEFI/ベアメタル環境ではこの関数が存在しないためリンクエラーになる
        llvmFunc->addFnAttr("no-stack-arg-probe");
        // efi_mainはDLLExportで最適化除去を防ぎ、optnoneで全最適化を無効化
        // optnoneはインライン展開 + DCE(デッドコード削除)を両方防止
        if (func.name == "efi_main") {
            llvmFunc->setDLLStorageClass(llvm::GlobalValue::DLLExportStorageClass);
            llvmFunc->addFnAttr(llvm::Attribute::OptimizeNone);
        }
    }

    // C ABIの境界でのint未満の整数の拡張（naked判定の後に行う）
    applyNarrowIntAbi(llvmFunc, func, hasRetInAsm);

    // パラメータ名設定
    size_t idx = 0;
    for (auto& arg : llvmFunc->args()) {
        if (idx < func.arg_locals.size()) {
            arg.setName("arg" + std::to_string(idx));
        }
        idx++;
    }

    return llvmFunc;
}

// MIRの関数のシグネチャの表記（同じ名前の関数の比較と診断に使う）
std::string MIRToLLVM::signatureText(const mir::MirFunction& func) const {
    // 型の表記（typedefはポインタと参照の指す先まで解決する）
    auto typeText = [this](const hir::TypePtr& type) {
        std::string prefix;
        auto resolved = resolveTypeAlias(type);
        while (resolved && (resolved->kind == hir::TypeKind::Pointer ||
                            resolved->kind == hir::TypeKind::Reference)) {
            prefix += resolved->kind == hir::TypeKind::Pointer ? "*" : "&";
            resolved = resolveTypeAlias(resolved->element_type);
        }
        return prefix + (resolved ? hir::type_to_string(*resolved) : std::string("?"));
    };

    std::string text = "(";
    for (size_t i = 0; i < func.arg_locals.size(); ++i) {
        if (i > 0) {
            text += ", ";
        }
        const auto local = func.arg_locals[i];
        text += local < func.locals.size() ? typeText(func.locals[local].type) : std::string("?");
    }
    if (func.is_variadic) {
        text += func.arg_locals.empty() ? "..." : ", ...";
    }
    // 戻り値の型が無い関数はvoidとして扱う（convertFunctionSignatureと同じ）
    const bool hasReturnType =
        func.return_local < func.locals.size() && func.locals[func.return_local].type;
    text += ") -> ";
    text += hasReturnType ? typeText(func.locals[func.return_local].type) : std::string("void");
    return text;
}

// 関数を宣言するループで関数名を登録する（同じ名前の関数は最初の1つだけを宣言し、本体も最初の1つだけを生成する）
bool MIRToLLVM::registerFunctionName(
    std::unordered_map<std::string, const mir::MirFunction*>& firstByName,
    const mir::MirFunction& func) const {
    auto [it, inserted] = firstByName.emplace(func.name, &func);
    if (inserted || it->second == &func) {
        return inserted;
    }
    const mir::MirFunction& first = *it->second;
    // 同じ外部関数を複数のモジュールが宣言した場合は、最初の宣言を使う（実引数は最初の宣言の仮引数の型へ変換する）
    if (first.is_extern && func.is_extern) {
        return false;
    }
    const std::string firstSignature = signatureText(first);
    const std::string signature = signatureText(func);
    if (firstSignature == signature) {
        return false;
    }

    // 型の違う2つ目の関数を読み飛ばすと、その呼び出しが最初の関数へ向き、実引数を別の型の値として渡すかLLVMの検証で失敗する。
    // 呼び出し先を決められないため、resolveDirectCalleeと同じく内部の不整合としてlogic_errorで止める
    std::string message = "functions named '" + func.name +
                          "' have different parameter or return types: " + firstSignature +
                          " and " + signature + "; the callee cannot be determined";
    // コンストラクタの名前（Type__ctor_N）は引数の数だけで決まるため、引数の数が同じ多重定義は同じ名前になる
    const auto ctorPos = func.name.rfind("__ctor_");
    if (ctorPos != std::string::npos && ctorPos > 0) {
        const std::string count = func.name.substr(ctorPos + 7);
        const bool isCtor =
            !count.empty() && count.find_first_not_of("0123456789") == std::string::npos;
        if (isCtor) {
            message += " (constructors of '" + func.name.substr(0, ctorPos) +
                       "' with the same number of parameters cannot yet be overloaded by "
                       "parameter type)";
        }
    }
    throw std::logic_error(message);
}

}  // namespace cm::codegen::llvm_backend
