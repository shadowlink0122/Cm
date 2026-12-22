// インラインアセンブリの命令列解析（internal/base/inlineasm）の単体テスト
// ${...} の解析、戻り命令の検出、直書きレジスタの検出、naked関数の引数レジスタの割り当てを、ターゲットごとの規則で検証する

#include "internal/base/inlineasm/abi.hpp"
#include "internal/base/inlineasm/operand.hpp"
#include "internal/base/inlineasm/scan.hpp"
#include "internal/base/inlineasm/target.hpp"

#include <gtest/gtest.h>
#include <string>
#include <vector>

using namespace cm::inlineasm;

namespace {

const Target kX86 = target_from_triple("x86_64-unknown-none-elf");
const Target kUefi = target_from_triple("x86_64-unknown-windows-gnu");
const Target kArm64Linux = target_from_triple("aarch64-unknown-linux-gnu");
const Target kArm64Apple = target_from_triple("arm64-apple-macosx14.0.0");
const Target kThumb = target_from_triple("thumbv7m-none-eabi");

std::vector<std::string> regs(const std::string& code, const Target& t) {
    return clobbered_registers(code, t);
}

}  // namespace

// ============================================================
// ターゲット
// ============================================================

TEST(InlineAsmTarget, FromTriple) {
    EXPECT_EQ(kX86.arch, Arch::X86_64);
    EXPECT_FALSE(kX86.windows);
    EXPECT_EQ(kUefi.arch, Arch::X86_64);
    EXPECT_TRUE(kUefi.windows);
    EXPECT_EQ(kArm64Linux.arch, Arch::AArch64);
    EXPECT_FALSE(kArm64Linux.apple);
    EXPECT_EQ(kArm64Apple.arch, Arch::AArch64);
    EXPECT_TRUE(kArm64Apple.apple);
    EXPECT_EQ(kThumb.arch, Arch::Arm32);
    EXPECT_EQ(target_from_triple("wasm32-unknown-wasi").arch, Arch::Other);
}

// ============================================================
// ${...} の解析
// ============================================================

TEST(InlineAsmOperand, FindsOperandsAndConstants) {
    auto phs = find_placeholders("movq ${r:src}, ${=r:dst}; addq ${CONST}, ${+r:acc}");
    ASSERT_EQ(phs.size(), 4u);
    EXPECT_TRUE(phs[0].has_constraint);
    EXPECT_EQ(phs[0].constraint, "r");
    EXPECT_EQ(phs[0].name, "src");
    EXPECT_EQ(phs[0].text, "${r:src}");
    EXPECT_EQ(phs[1].constraint, "=r");
    EXPECT_FALSE(phs[2].has_constraint);
    EXPECT_EQ(phs[2].name, "CONST");
    EXPECT_EQ(phs[3].constraint, "+r");
    EXPECT_EQ(phs[3].name, "acc");
}

TEST(InlineAsmOperand, SkipsEscapedDollarAndKeepsNamespaces) {
    // "$$" は '$' のエスケープなので、"$${x}" は ${x} ではない
    auto phs =
        find_placeholders("movq $$1, %rax; movq $${x}, %rbx; movl ${r:ns::v}, %eax; ${ns::K}");
    ASSERT_EQ(phs.size(), 2u);
    EXPECT_EQ(phs[0].constraint, "r");
    EXPECT_EQ(phs[0].name, "ns::v");
    EXPECT_FALSE(phs[1].has_constraint);
    EXPECT_EQ(phs[1].name, "ns::K");
}

TEST(InlineAsmOperand, TrimsSpacesAndKeepsInvalidNamesForDiagnostics) {
    auto phs = find_placeholders("${ r : x } ${r:r.a} ${:y} ${r:}");
    ASSERT_EQ(phs.size(), 4u);
    EXPECT_EQ(phs[0].constraint, "r");
    EXPECT_EQ(phs[0].name, "x");
    EXPECT_EQ(phs[1].name, "r.a");
    EXPECT_FALSE(is_operand_name(phs[1].name));
    EXPECT_TRUE(phs[2].has_constraint);
    EXPECT_TRUE(phs[2].constraint.empty());
    EXPECT_TRUE(phs[3].name.empty());
}

TEST(InlineAsmOperand, UnterminatedPlaceholderIsText) {
    EXPECT_TRUE(find_placeholders("movq ${r:x, %rax").empty());
}

TEST(InlineAsmOperand, OperandNames) {
    EXPECT_TRUE(is_operand_name("x"));
    EXPECT_TRUE(is_operand_name("_tmp1"));
    EXPECT_TRUE(is_operand_name("a::b::C"));
    EXPECT_FALSE(is_operand_name(""));
    EXPECT_FALSE(is_operand_name("1x"));
    EXPECT_FALSE(is_operand_name("r.a"));
    EXPECT_FALSE(is_operand_name("arr[0]"));
    EXPECT_FALSE(is_operand_name("a::"));
    EXPECT_FALSE(is_operand_name("f(x)"));
}

// 変数の置き場所（スタックへ写した仮引数など）が要るのは、書き戻す出力・読み書きと、メモリのオペランドだけ。
// 入力だけのレジスタ・即値のオペランドは値を渡すだけなので、仮引数をスタックへ写さない（入出力用の小さな関数がスタックを使わない）
TEST(InlineAsmOperand, ConstraintNeedsStorage) {
    EXPECT_TRUE(constraint_needs_storage("=r"));
    EXPECT_TRUE(constraint_needs_storage("+r"));
    EXPECT_TRUE(constraint_needs_storage("=&r"));
    EXPECT_TRUE(constraint_needs_storage("m"));
    EXPECT_TRUE(constraint_needs_storage("+m"));
    EXPECT_TRUE(constraint_needs_storage("rm"));
    EXPECT_FALSE(constraint_needs_storage("r"));
    EXPECT_FALSE(constraint_needs_storage("g"));
    EXPECT_FALSE(constraint_needs_storage("i"));
    EXPECT_FALSE(constraint_needs_storage("n"));
}

// ============================================================
// 戻り命令の検出
// ============================================================

TEST(InlineAsmReturn, X86LabelsAndCommentsAreNotReturns) {
    EXPECT_FALSE(has_return_instruction("jmp ret_skip; nop; ret_skip: nop", kX86));
    EXPECT_FALSE(has_return_instruction("jmp do_ret; nop; do_ret: nop", kX86));
    EXPECT_FALSE(has_return_instruction("jmp iret_done; nop; iret_done: nop", kX86));
    EXPECT_FALSE(has_return_instruction("nop # no ret here", kX86));
    EXPECT_FALSE(has_return_instruction("nop // ret", kX86));
    EXPECT_FALSE(has_return_instruction("nop /* ret */", kX86));
    EXPECT_FALSE(has_return_instruction("call ret; .globl ret", kX86));
    // 特権レベルやセグメントを切り替える命令は戻り命令として扱わない
    EXPECT_FALSE(has_return_instruction("lretq", kX86));
    EXPECT_FALSE(has_return_instruction("sysretq", kX86));
}

TEST(InlineAsmReturn, X86ReturnInstructions) {
    EXPECT_TRUE(has_return_instruction("xorq %rax, %rax; ret", kX86));
    EXPECT_TRUE(has_return_instruction("movq %rsp, %rax\n    retq\n", kX86));
    EXPECT_TRUE(has_return_instruction("jmp done; nop; done: ret", kX86));
    EXPECT_TRUE(has_return_instruction("rep ret", kX86));
    EXPECT_TRUE(has_return_instruction("ret $$8", kX86));
    EXPECT_TRUE(has_return_instruction("popq %rax; iretq", kX86));
    EXPECT_TRUE(has_return_instruction("RET", kX86));
    EXPECT_TRUE(has_return_instruction("nop # c\nret", kX86));
    // 文字定数の中の '#' の後ろの戻り命令も数える
    EXPECT_TRUE(has_return_instruction("movq $$'#', (%rdi); ret", kX86));
}

TEST(InlineAsmReturn, AArch64SeparatorsDependOnPlatform) {
    // ELF では ';' が文の区切り、Apple系では ';' から行末までが注釈
    EXPECT_TRUE(has_return_instruction("nop; ret", kArm64Linux));
    EXPECT_FALSE(has_return_instruction("nop; ret", kArm64Apple));
    EXPECT_TRUE(has_return_instruction("nop %% ret", kArm64Apple));
    EXPECT_TRUE(has_return_instruction("str x1, [x0]\nret", kArm64Apple));
    EXPECT_TRUE(has_return_instruction("eret", kArm64Linux));
    EXPECT_FALSE(has_return_instruction("b ret_skip\nnop\nret_skip:\nnop", kArm64Apple));
    EXPECT_FALSE(has_return_instruction("nop // ret", kArm64Linux));
    // AArch64 の '#' は即値の接頭辞で注釈ではない
    EXPECT_TRUE(has_return_instruction("mov x0, #1; ret", kArm64Linux));
}

TEST(InlineAsmReturn, Arm32AndOtherTargetsHaveNoDetection) {
    EXPECT_FALSE(has_return_instruction("bx lr", kThumb));
    EXPECT_FALSE(has_return_instruction("ret", kThumb));
    EXPECT_FALSE(has_return_instruction("ret", target_from_triple("wasm32-unknown-wasi")));
}

TEST(InlineAsmReturn, StatementMnemonic) {
    EXPECT_EQ(statement_mnemonic("a: b: ret", kX86), "ret");
    EXPECT_EQ(statement_mnemonic("1: nop", kX86), "nop");
    EXPECT_EQ(statement_mnemonic("lock xaddq %rax, (%rdi)", kX86), "xaddq");
    EXPECT_EQ(statement_mnemonic("only_label:", kX86), "");
    EXPECT_EQ(statement_mnemonic("b.eq done", kArm64Linux), "b.eq");
}

// ============================================================
// 直書きレジスタの検出（自動クロバー）
// ============================================================

TEST(InlineAsmClobber, X86AliasesMapTo64BitNames) {
    EXPECT_EQ(regs("xorl %r8d, %r8d", kX86), (std::vector<std::string>{"r8"}));
    EXPECT_EQ(regs("movb $$0, %sil; movb $$0, %dil", kX86),
              (std::vector<std::string>{"rsi", "rdi"}));
    EXPECT_EQ(regs("movw $$0x80, %dx; movb $$0, %al; outb %al, %dx", kX86),
              (std::vector<std::string>{"rdx", "rax"}));
    EXPECT_EQ(regs("movb %ah, %bpl; movw %r15w, %r9w; movb %r10b, %r11b", kX86),
              (std::vector<std::string>{"rax", "rbp", "r15", "r9", "r10", "r11"}));
    EXPECT_EQ(regs("movl %EBX, %ecx", kX86), (std::vector<std::string>{"rbx", "rcx"}));
}

TEST(InlineAsmClobber, X86ExcludesReservedAndNonGprNames) {
    EXPECT_TRUE(regs("movq %rsp, %rbp", kX86) == (std::vector<std::string>{"rbp"}));
    EXPECT_TRUE(regs("leaq 0(%rip), %r12", kX86) == (std::vector<std::string>{"r12"}));
    EXPECT_TRUE(regs("movq %cr3, %rax; movq %xmm0, %rbx", kX86) ==
                (std::vector<std::string>{"rax", "rbx"}));
    EXPECT_TRUE(regs("pushq %rsp; movl %esp, %esp; movw %sp, %sp", kX86).empty());
    // 注釈の中の名前は数えない
    EXPECT_TRUE(regs("nop # %rax", kX86).empty());
    // オペランド番号はレジスタ名ではない
    EXPECT_TRUE(regs("movq $0, $1", kX86).empty());
}

TEST(InlineAsmClobber, QuotedCharactersAreNotCommentsOrSeparators) {
    // 文字定数の中の '#' は注釈の始まりではない（後ろの %cl を見落とさない）
    EXPECT_EQ(regs("movq $0, $1; movb $$'#', %cl", kX86), (std::vector<std::string>{"rcx"}));
    // 閉じる引用符の無い GNU as の形と、エスケープした文字定数
    EXPECT_EQ(regs("movb $$'#, %dl", kX86), (std::vector<std::string>{"rdx"}));
    EXPECT_EQ(regs("movb $$'\\'', %bl", kX86), (std::vector<std::string>{"rbx"}));
    // 文字定数の中の ';' は文の区切りではない（Apple系の AArch64 では注釈でもない）
    EXPECT_EQ(regs("mov w9, #';'\nmov w10, w9", kArm64Apple),
              (std::vector<std::string>{"x9", "x10"}));
    // 文字列の中の '#' も注釈の始まりではない
    EXPECT_EQ(regs(".ascii \"#\"; movl $$0, %esi", kX86), (std::vector<std::string>{"rsi"}));
    // 引用符の外の '#' は従来どおり注釈
    EXPECT_TRUE(regs("movb $$'a', %al # %rbx", kX86) == (std::vector<std::string>{"rax"}));
}

TEST(InlineAsmClobber, AArch64Registers) {
    EXPECT_EQ(regs("mov x9, #0\nmov w10, w11", kArm64Linux),
              (std::vector<std::string>{"x9", "x10", "x11"}));
    EXPECT_EQ(regs("mov lr, ip0; mov ip1, x30", kArm64Linux),
              (std::vector<std::string>{"x30", "x16", "x17"}));
    // フレームポインタ・sp・ゼロレジスタは対象外
    EXPECT_TRUE(regs("mov x29, sp\nmov wzr, w29\nmov xzr, x29", kArm64Linux).empty());
    // 即値 0x10 の x10 やシンボル名の一部は数えない
    EXPECT_TRUE(regs("mov x0, #0x10", kArm64Linux) == (std::vector<std::string>{"x0"}));
    EXPECT_TRUE(regs("b ret_x1\nadr x2, .x3", kArm64Linux) == (std::vector<std::string>{"x2"}));
    // x18 はApple系では予約、ELFでは汎用
    EXPECT_TRUE(regs("mov x18, #1", kArm64Apple).empty());
    EXPECT_EQ(regs("mov x18, #1", kArm64Linux), (std::vector<std::string>{"x18"}));
    // x31 や x01 はレジスタ名ではない
    EXPECT_TRUE(regs("mov x31, x01", kArm64Linux).empty());
    // Apple系の ';' 以降は注釈
    EXPECT_EQ(regs("mov x1, #0 ; x2", kArm64Apple), (std::vector<std::string>{"x1"}));
}

TEST(InlineAsmClobber, AppendConstraintsWithoutDuplicates) {
    std::string constraints = "=r,r,~{memory},~{rax}";
    append_clobber_constraints(constraints, "movq %rax, %rbx; movl %ebx, %eax", kX86);
    EXPECT_EQ(constraints, "=r,r,~{memory},~{rax},~{rbx}");
    std::string empty;
    append_clobber_constraints(empty, "mov w1, #0", kArm64Linux);
    EXPECT_EQ(empty, "~{x1}");
    std::string thumb = "~{memory}";
    append_clobber_constraints(thumb, "movs r0, #0", kThumb);
    EXPECT_EQ(thumb, "~{memory}");
}

// ============================================================
// naked関数の引数レジスタの割り当て
// ============================================================

namespace {

ParamInfo integer(unsigned bits) {
    ParamInfo p;
    p.cls = ParamClass::Integer;
    p.bits = bits;
    return p;
}

ParamInfo floating() {
    ParamInfo p;
    p.cls = ParamClass::Float;
    return p;
}

ParamInfo aggregate() {
    ParamInfo p;
    p.cls = ParamClass::Aggregate;
    return p;
}

}  // namespace

TEST(InlineAsmAbi, SysVAssignsByPositionWithSizedNames) {
    auto locs = assign_arguments(
        {integer(64), integer(32), integer(16), integer(8), integer(64), integer(64), integer(64)},
        kX86);
    ASSERT_EQ(locs.size(), 7u);
    EXPECT_EQ(locs[0].reg, "%rdi");
    EXPECT_EQ(locs[1].reg, "%esi");
    EXPECT_EQ(locs[2].reg, "%dx");
    EXPECT_EQ(locs[3].reg, "%cl");
    EXPECT_EQ(locs[4].reg, "%r8");
    EXPECT_EQ(locs[5].reg, "%r9");
    EXPECT_EQ(locs[6].place, ArgPlace::Stack);
}

TEST(InlineAsmAbi, SysVFloatsDoNotConsumeGprs) {
    auto locs = assign_arguments({floating(), integer(64), floating(), integer(64)}, kX86);
    EXPECT_EQ(locs[0].place, ArgPlace::FloatRegister);
    EXPECT_EQ(locs[1].reg, "%rdi");
    EXPECT_EQ(locs[2].place, ArgPlace::FloatRegister);
    EXPECT_EQ(locs[3].reg, "%rsi");
}

TEST(InlineAsmAbi, Win64SharesPositionsBetweenIntegersAndFloats) {
    auto locs =
        assign_arguments({integer(64), floating(), integer(32), integer(64), integer(64)}, kUefi);
    EXPECT_EQ(locs[0].reg, "%rcx");
    EXPECT_EQ(locs[1].place, ArgPlace::FloatRegister);
    EXPECT_EQ(locs[2].reg, "%r8d");
    EXPECT_EQ(locs[3].reg, "%r9");
    EXPECT_EQ(locs[4].place, ArgPlace::Stack);
}

TEST(InlineAsmAbi, AArch64UsesXAndWRegisters) {
    std::vector<ParamInfo> params;
    for (int i = 0; i < 9; ++i) {
        params.push_back(integer(i % 2 == 0 ? 64 : 32));
    }
    auto locs = assign_arguments(params, kArm64Apple);
    EXPECT_EQ(locs[0].reg, "x0");
    EXPECT_EQ(locs[1].reg, "w1");
    EXPECT_EQ(locs[7].reg, "w7");
    EXPECT_EQ(locs[8].place, ArgPlace::Stack);
}

TEST(InlineAsmAbi, IndirectResultRegister) {
    ParamInfo sret = integer(64);
    sret.indirect_result = true;
    // x86_64 では隠し引数が第1引数のレジスタを使い、AArch64 では x8 を使う
    auto x86 = assign_arguments({sret, integer(64)}, kX86);
    EXPECT_EQ(x86[0].reg, "%rdi");
    EXPECT_EQ(x86[1].reg, "%rsi");
    auto arm = assign_arguments({sret, integer(64)}, kArm64Linux);
    EXPECT_EQ(arm[0].reg, "x8");
    EXPECT_EQ(arm[1].reg, "x0");
}

TEST(InlineAsmAbi, AggregateMakesFollowingPositionsUnknown) {
    auto locs = assign_arguments({integer(64), aggregate(), integer(64)}, kX86);
    EXPECT_EQ(locs[0].reg, "%rdi");
    EXPECT_EQ(locs[1].place, ArgPlace::Unknown);
    EXPECT_EQ(locs[2].place, ArgPlace::Unknown);
}

TEST(InlineAsmAbi, UnsupportedArchitectureIsUnknown) {
    auto locs = assign_arguments({integer(32)}, kThumb);
    EXPECT_EQ(locs[0].place, ArgPlace::Unknown);
}
