// MIR lowering - インラインアセンブリ文

#include "internal/base/debug.hpp"
#include "internal/base/i18n.hpp"
#include "internal/base/inlineasm/operand.hpp"
#include "internal/mir/lowering/stmt.hpp"
#include "internal/mir/passes/scalar/const_eval.hpp"

#include <cinttypes>
#include <functional>
#include <memory>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace cm::mir {

namespace {

// 定数の値を、命令列へ即値として埋め込む整数へ変換する（文字列等の整数にできない値は nullopt）
std::optional<int64_t> asm_integer_value(const MirConstant& constant) {
    if (std::holds_alternative<int64_t>(constant.value)) {
        return std::get<int64_t>(constant.value);
    }
    if (std::holds_alternative<double>(constant.value)) {
        return static_cast<int64_t>(std::get<double>(constant.value));
    }
    if (std::holds_alternative<bool>(constant.value)) {
        return std::get<bool>(constant.value) ? 1 : 0;
    }
    if (std::holds_alternative<char>(constant.value)) {
        return static_cast<int64_t>(static_cast<unsigned char>(std::get<char>(constant.value)));
    }
    return std::nullopt;
}

}  // namespace

// インラインアセンブリのlowering
void StmtLowering::lower_asm(const hir::HirAsm& asm_stmt, const Span& span, LoweringContext& ctx) {
    debug_msg("mir_asm", "[MIR] lower_asm: " + asm_stmt.code +
                             " operands=" + std::to_string(asm_stmt.operands.size()));

    // asm code文字列中の ${CONST_NAME} をLLVM即値リテラルに展開
    // 既存のオペランド記法 ${+r:var} はHIRで $N へ置き換え済み
    //
    // cmソースでは ${CONST_NAME} と書くだけでよい。
    // 展開時に $$ プレフィクス (LLVM即値エスケープ) を自動付与する。
    //
    // 例: ${MOUSE_PHASE_ADDR} → $$0x93310
    //   LLVM: $$ → '$', 0x93310 はそのまま
    //   GAS:  $0x93310 (即値)
    //
    // 値の決まらない名前は従来そのまま命令列に残り、LLVMがソースの位置の無いエラーを出していたため、ここで位置つきで診断する
    std::string expanded_code;
    {
        size_t last = 0;
        for (const auto& ph : inlineasm::find_placeholders(asm_stmt.code)) {
            if (ph.has_constraint) {
                continue;
            }
            expanded_code += asm_stmt.code.substr(last, ph.begin - last);
            last = ph.end;
            std::optional<int64_t> val;
            if (auto const_val_opt = ctx.get_const_value(ph.name)) {
                val = asm_integer_value(*const_val_opt);
            }
            if (!val) {
                report_error(span, i18n::msgf(i18n::MsgId::MirAsmConstantUnresolved, ph.text));
                expanded_code += ph.text;
                continue;
            }
            // 型引数に依存する定数は、ジェネリック関数の原本での暫定値が全ての特殊化の命令列へそのまま残るため埋め込まない
            if (ctx.type_dependent_consts.count(ph.name) > 0) {
                report_error(
                    span, i18n::msgf(i18n::MsgId::MirAsmTypeDependentConstant, ph.text, ph.name));
                expanded_code += ph.text;
                continue;
            }
            // LLVM即値リテラル ($$0x<hex>) に変換
            char buf[32];
            snprintf(buf, sizeof(buf), "$$0x%" PRIx64, static_cast<uint64_t>(*val));
            expanded_code += buf;
            debug_msg("mir_asm", "[MIR] const expand: " + ph.text + " -> " + buf);
        }
        expanded_code += asm_stmt.code.substr(last);
    }

    // オペランドを変換: 変数名 → LocalId、またはmacro/const → 定数値
    // 命令列の $N はオペランドの並びの位置を指すため、解決できないオペランドを黙って捨てると後ろの番号がずれて別の値を使うコードになる。
    // 名前は型検査で検証済みだが、解決できなかった場合は位置つきで診断して生成を止める
    std::vector<MirStatement::MirAsmOperand> mir_operands;
    for (const auto& operand : asm_stmt.operands) {
        // HIRレベルで既に定数として解決されている場合
        if (operand.is_constant) {
            mir_operands.push_back(
                MirStatement::MirAsmOperand(operand.constraint, operand.const_value));
            debug_msg("mir_asm", "[MIR] operand: " + operand.constraint +
                                     " -> const_value=" + std::to_string(operand.const_value));
            continue;
        }

        // i/n制約の場合は優先的にconst_valueを検索
        bool isImmediateConstraint = inlineasm::constraint_accepts_immediate(operand.constraint);

        if (isImmediateConstraint) {
            // i/n制約: 定数値が必要なので優先的にconst_valueを検索
            if (auto const_val_opt = ctx.get_const_value(operand.var_name)) {
                if (auto val = asm_integer_value(*const_val_opt)) {
                    // 型引数に依存する定数の即値は、ジェネリック関数の原本での暫定値が全ての特殊化へそのまま複製されるため診断する（番号をずらさないようオペランドは残す）
                    if (ctx.type_dependent_consts.count(operand.var_name) > 0) {
                        report_error(span, i18n::msgf(i18n::MsgId::MirAsmTypeDependentConstant,
                                                      "${" + operand.constraint + ":" +
                                                          operand.var_name + "}",
                                                      operand.var_name));
                    }
                    mir_operands.push_back(MirStatement::MirAsmOperand(operand.constraint, *val));
                    debug_msg("mir_asm", "[MIR] operand: " + operand.constraint + ":" +
                                             operand.var_name +
                                             " -> const_value=" + std::to_string(*val));
                    continue;  // 次のオペランドへ
                }
            }
            debug_msg("mir_asm",
                      "[MIR] WARNING: i/n constraint requires constant: " + operand.var_name);
        }

        // 変数名をローカル変数テーブルから検索
        auto local_id_opt = ctx.resolve_variable(operand.var_name);
        if (local_id_opt) {
            mir_operands.push_back(MirStatement::MirAsmOperand(operand.constraint, *local_id_opt));
            debug_msg("mir_asm", "[MIR] operand: " + operand.constraint + ":" + operand.var_name +
                                     " -> local_id=" + std::to_string(*local_id_opt));
            continue;
        }
        // 変数が見つからない場合、macro/const定数として検索
        std::optional<int64_t> val;
        if (auto const_val_opt = ctx.get_const_value(operand.var_name)) {
            val = asm_integer_value(*const_val_opt);
        }
        if (val) {
            mir_operands.push_back(MirStatement::MirAsmOperand(operand.constraint, *val));
            debug_msg("mir_asm", "[MIR] operand: " + operand.constraint + ":" + operand.var_name +
                                     " -> const_value=" + std::to_string(*val));
            continue;
        }
        report_error(span, i18n::msgf(i18n::MsgId::MirAsmOperandUnresolved,
                                      "${" + operand.constraint + ":" + operand.var_name + "}"));
    }

    ctx.push_statement(MirStatement::asm_stmt(expanded_code, asm_stmt.is_must,
                                              std::move(mir_operands), asm_stmt.clobbers, span));
}

}  // namespace cm::mir
