/// @file naked.cpp
/// @brief プロローグ無しで出力する関数（本体が __asm__ だけで戻り命令を含む関数）の変換
///
/// この関数はLLVMの naked 属性を持ち、引数をスタックへ写さずに命令列だけを出力する。
/// 命令列のオペランド（${r:x}）は、変数 x が何番目の仮引数かから呼び出し規約で引数レジスタを求めて、その名前へ直接置き換える。
/// 仮引数でない変数やスタックで渡される仮引数は置き換え先が無いため、関数名とオペランドを示して生成を止める

#include "internal/base/i18n.hpp"
#include "internal/base/inlineasm/abi.hpp"
#include "internal/base/inlineasm/scan.hpp"
#include "internal/codegen/llvm/core/mir_to_llvm.hpp"

#include <algorithm>
#include <cctype>
#include <iterator>
#include <llvm/IR/InlineAsm.h>
#include <string>
#include <vector>

namespace cm::codegen::llvm_backend {

namespace {

// LLVMの仮引数の型を、呼び出し規約で受け渡し場所を決めるための分類へ変換する
inlineasm::ParamInfo classifyParam(llvm::Type* type, bool indirectResult) {
    inlineasm::ParamInfo info;
    info.indirect_result = indirectResult;
    if (type->isPointerTy()) {
        info.cls = inlineasm::ParamClass::Integer;
        info.bits = 64;
    } else if (type->isIntegerTy() && type->getIntegerBitWidth() <= 64) {
        info.cls = inlineasm::ParamClass::Integer;
        info.bits = type->getIntegerBitWidth();
    } else if (type->isFloatTy() || type->isDoubleTy()) {
        info.cls = inlineasm::ParamClass::Float;
    } else {
        info.cls = inlineasm::ParamClass::Aggregate;
    }
    return info;
}

// 制約から修飾（= + &）を除いた本体が汎用レジスタ1個を表すか（r と、レジスタとして扱う g）
bool isRegisterConstraint(const std::string& constraint) {
    std::string body;
    for (char c : constraint) {
        if (c != '=' && c != '+' && c != '&') {
            body += c;
        }
    }
    return body == "r" || body == "g";
}

// UEFI向けに、System V の第1・第2引数レジスタの名前を Win64 の名前へ書き換える（従来からの挙動を保つ）
std::string remapSysVArgumentRegistersForUefi(std::string code) {
    struct RegMapping {
        std::string sysV;
        std::string placeholder;
        std::string win64;
    };
    static const std::vector<RegMapping> regMappings = {
        {"%rdi", "@@SYSV_ARG1_64@@", "%rcx"}, {"%rsi", "@@SYSV_ARG2_64@@", "%rdx"},
        {"%edi", "@@SYSV_ARG1_32@@", "%ecx"}, {"%esi", "@@SYSV_ARG2_32@@", "%edx"},
        {"%di", "@@SYSV_ARG1_16@@", "%cx"},   {"%si", "@@SYSV_ARG2_16@@", "%dx"},
    };
    for (const auto& m : regMappings) {
        size_t pos = 0;
        while ((pos = code.find(m.sysV, pos)) != std::string::npos) {
            code.replace(pos, m.sysV.size(), m.placeholder);
            pos += m.placeholder.size();
        }
    }
    for (const auto& m : regMappings) {
        size_t pos = 0;
        while ((pos = code.find(m.placeholder, pos)) != std::string::npos) {
            code.replace(pos, m.placeholder.size(), m.win64);
            pos += m.win64.size();
        }
    }
    return code;
}

// 命令列の $N（N はオペランドの位置）を置き換え先の文字列へ置き換える。$$ は '$' のエスケープなのでそのまま残す
std::string substituteOperands(const std::string& code, const std::vector<std::string>& texts) {
    std::string out;
    out.reserve(code.size());
    size_t i = 0;
    while (i < code.size()) {
        if (code[i] != '$') {
            out += code[i++];
            continue;
        }
        if (i + 1 < code.size() && code[i + 1] == '$') {
            out += "$$";
            i += 2;
            continue;
        }
        size_t j = i + 1;
        while (j < code.size() && std::isdigit(static_cast<unsigned char>(code[j]))) {
            ++j;
        }
        if (j == i + 1) {
            out += code[i++];
            continue;
        }
        const size_t index = std::stoul(code.substr(i + 1, j - i - 1));
        // 範囲外の番号はプロローグのある関数と同じくそのまま残し、LLVMの診断に任せる
        out += (index < texts.size()) ? texts[index] : code.substr(i, j - i);
        i = j;
    }
    return out;
}

}  // namespace

void MIRToLLVM::convertNakedFunction(const mir::MirFunction& func) {
    // エントリーブロック作成（ASM呼び出しのみ。naked関数ではalloca/load/storeを生成しない）
    auto entryBB = llvm::BasicBlock::Create(ctx.getContext(), "entry", currentFunction);
    builder->SetInsertPoint(entryBB);

    const auto target = inlineasm::target_from_triple(module->getTargetTriple());

    // LLVMの仮引数（構造体の戻り値を受け取る隠し引数を含む）の受け渡し場所を、呼び出し規約に従って求める
    const bool useSret = needsSretReturn(func);
    std::vector<inlineasm::ParamInfo> params;
    for (auto& arg : currentFunction->args()) {
        params.push_back(classifyParam(arg.getType(), useSret && arg.getArgNo() == 0));
    }
    const auto locations = inlineasm::assign_arguments(params, target);
    const size_t firstParamArg = useSret ? 1 : 0;

    // オペランド1個の置き換え先（引数レジスタの名前、または定数の即値）
    auto operandText = [&](const mir::MirStatement::MirAsmOperand& operand) -> std::string {
        if (operand.is_constant) {
            // 定数は即値として埋め込む（プロローグのある関数でLLVMが i 制約の値を出力する形と同じく、x86_64 は '$' を付け、AArch64 は数値のまま）
            if (target.arch == inlineasm::Arch::X86_64) {
                return "$$" + std::to_string(operand.const_value);
            }
            return std::to_string(operand.const_value);
        }
        std::string name = "_" + std::to_string(operand.local_id);
        if (operand.local_id < func.locals.size()) {
            name = func.locals[operand.local_id].name;
        }
        const std::string shown = "${" + operand.constraint + ":" + name + "}";
        if (!isRegisterConstraint(operand.constraint)) {
            throw CodegenSourceError(i18n::msgf(i18n::MsgId::CodegenNakedAsmOperandConstraint,
                                                shown, func.name, operand.constraint));
        }
        auto it = std::find(func.arg_locals.begin(), func.arg_locals.end(), operand.local_id);
        const size_t argIndex =
            firstParamArg + static_cast<size_t>(std::distance(func.arg_locals.begin(), it));
        if (it == func.arg_locals.end() || argIndex >= locations.size()) {
            throw CodegenSourceError(
                i18n::msgf(i18n::MsgId::CodegenNakedAsmOperandNotParam, shown, func.name));
        }
        const auto& loc = locations[argIndex];
        switch (loc.place) {
            case inlineasm::ArgPlace::Register:
                return loc.reg;
            case inlineasm::ArgPlace::Stack:
                throw CodegenSourceError(
                    i18n::msgf(i18n::MsgId::CodegenNakedAsmOperandOnStack, shown, func.name));
            case inlineasm::ArgPlace::FloatRegister:
            case inlineasm::ArgPlace::Unknown:
                break;
        }
        throw CodegenSourceError(
            i18n::msgf(i18n::MsgId::CodegenNakedAsmOperandNotGpr, shown, func.name));
    };

    for (const auto& bb : func.basic_blocks) {
        if (!bb) {
            continue;
        }
        for (const auto& stmt : bb->statements) {
            if (!stmt || stmt->kind != mir::MirStatement::Asm) {
                continue;
            }
            const auto& asmData = std::get<mir::MirStatement::AsmData>(stmt->data);

            std::string code = asmData.code;
            if (isUefiTarget) {
                code = remapSysVArgumentRegistersForUefi(code);
            }

            // オペランドを引数レジスタの名前へ置き換え、オペランドの無いASMとして生成する（LLVM17 naked+operand crash回避）。
            // 置き換え先は出現順ではなく、変数が何番目の仮引数かで決める（従来は N 番目のオペランドへ N 番目の引数レジスタを当てていた）
            std::vector<std::string> texts;
            texts.reserve(asmData.operands.size());
            for (const auto& operand : asmData.operands) {
                texts.push_back(operandText(operand));
            }
            const std::string finalAsmCode = texts.empty() ? code : substituteOperands(code, texts);

            // クロバー制約（命令列に直書きされた汎用レジスタ。プロローグが無いので保存はされないが、通常の __asm__ と同じ規則で付ける）
            std::string constraints = "~{memory},~{dirflag},~{fpsr},~{flags}";
            inlineasm::append_clobber_constraints(constraints, finalAsmCode, target);

            auto* asmFuncTy = llvm::FunctionType::get(ctx.getVoidType(), false);
            auto* inlineAsm = llvm::InlineAsm::get(asmFuncTy, finalAsmCode, constraints, true);
            builder->CreateCall(asmFuncTy, inlineAsm);
        }
    }

    // naked関数はASM内の戻り命令で戻るため、unreachableで終了
    builder->CreateUnreachable();
}

}  // namespace cm::codegen::llvm_backend
