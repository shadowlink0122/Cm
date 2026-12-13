// 単相化 - 特殊化後正準化パス（specialization-canonicalization-framework）
// 総称本体は型パラメータTが未確定のままMIRへローワされるため、HIR段の型駆動脱糖（ユニオン等値のタグ+ペイロード展開・スライス等値の内容比較展開など）が総称本体内の式には適用されない。
// 特殊化はローワ済みMIRへの型置換であり、置換後に「本来なら脱糖されていたはずの生命令」が残る。
// このパスが特殊化で型が確定した文をHIR脱糖と同じ判定表で検出し、正準形へ書き換える。
// 書き換え規則はkRulesへの登録制（対象判定matchesと正準形発行emitの組）。
// 発行はHIR/MIRローワの既存正準実装（cm_lower_union_equality・cm_slice_equal呼び出し生成）を再利用し、このパス内での意味論の再実装は禁止する

#include "internal/base/debug.hpp"
#include "internal/mir/lowering/context.hpp"
#include "internal/mir/lowering/expr.hpp"
#include "internal/mir/lowering/mono/monomorphization.hpp"
#include "internal/mir/lowering/zero.hpp"

#include <memory>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace cm::mir {

namespace {

// 射影なしのCopy/Moveオペランドからローカルを取り出す（それ以外はnullopt）
std::optional<LocalId> plain_local_of(const MirOperandPtr& op, const MirFunction& func) {
    if (!op || (op->kind != MirOperand::Copy && op->kind != MirOperand::Move)) {
        return std::nullopt;
    }
    const auto& pl = std::get<MirPlace>(op->data);
    if (!pl.projections.empty() || pl.local >= func.locals.size()) {
        return std::nullopt;
    }
    return pl.local;
}

// 等値書き換えの対象情報（matchesとemitが共有する抽出結果）
struct EqualityTarget {
    bool is_ne;
    LocalId target;
    LocalId lhs;
    LocalId rhs;
    hir::TypePtr lt;
    hir::TypePtr rt;
    bool l_union;
    bool r_union;
};

// 判定: ユニオン/動的スライス同士の生Eq/Ne（HIRのユニオン等値・スライス等値脱糖と同じ判定表）
std::optional<EqualityTarget> extract_equality(const MirStatement& stmt, const MirFunction& func) {
    if (stmt.kind != MirStatement::Assign) {
        return std::nullopt;
    }
    const auto& ad = std::get<MirStatement::AssignData>(stmt.data);
    if (!ad.rvalue || ad.rvalue->kind != MirRvalue::BinaryOp || !ad.place.projections.empty()) {
        return std::nullopt;
    }
    const auto& bd = std::get<MirRvalue::BinaryOpData>(ad.rvalue->data);
    if (bd.op != MirBinaryOp::Eq && bd.op != MirBinaryOp::Ne) {
        return std::nullopt;
    }
    auto ll = plain_local_of(bd.lhs, func);
    auto rl = plain_local_of(bd.rhs, func);
    if (!ll || !rl) {
        return std::nullopt;
    }
    hir::TypePtr lt = func.locals[*ll].type;
    hir::TypePtr rt = func.locals[*rl].type;
    const bool l_union = lt && lt->kind == hir::TypeKind::Union;
    const bool r_union = rt && rt->kind == hir::TypeKind::Union;
    const bool both_dyn_slice = lt && rt && lt->kind == hir::TypeKind::Array &&
                                rt->kind == hir::TypeKind::Array && !lt->array_size.has_value() &&
                                !rt->array_size.has_value();
    if (!l_union && !r_union && !both_dyn_slice) {
        return std::nullopt;
    }
    return EqualityTarget{
        (bd.op == MirBinaryOp::Ne), ad.place.local, *ll, *rl, lt, rt, l_union, r_union};
}

bool match_equality(const MirStatement& stmt, const MirFunction& func) {
    return extract_equality(stmt, func).has_value();
}

// 発行: ユニオンはタグ+ペイロード比較のCFG（cm_lower_union_equality）、動的スライスはcm_slice_equal内容比較。
// 分割済みブロック末尾のctxへ発行し、元文の宛先への代入まで行う
void emit_equality(const MirStatement& stmt, LoweringContext& ctx) {
    auto t = extract_equality(stmt, *ctx.func);
    if (!t) {
        return;
    }
    LocalId result;
    if (t->l_union || t->r_union) {
        result = cm_lower_union_equality(t->is_ne, t->lhs, t->rhs, t->lt, t->rt, t->l_union,
                                         t->r_union, ctx);
    } else {
        LocalId eq = ctx.new_temp(hir::make_bool());
        BlockId success = ctx.new_block();
        std::vector<MirOperandPtr> args;
        args.push_back(MirOperand::copy(MirPlace{t->lhs}, t->lt));
        args.push_back(MirOperand::copy(MirPlace{t->rhs}, t->rt));
        auto call_term = std::make_unique<MirTerminator>();
        call_term->kind = MirTerminator::Call;
        call_term->data = MirTerminator::CallData{MirOperand::function_ref("cm_slice_equal"),
                                                  std::move(args),
                                                  MirPlace{eq},
                                                  success,
                                                  std::nullopt,
                                                  "",
                                                  "",
                                                  false};
        ctx.set_terminator(std::move(call_term));
        ctx.switch_to_block(success);
        if (t->is_ne) {
            LocalId neg = ctx.new_temp(hir::make_bool());
            ctx.push_statement(MirStatement::assign(
                MirPlace{neg}, MirRvalue::unary(MirUnaryOp::Not, MirOperand::copy(MirPlace{eq}))));
            result = neg;
        } else {
            result = eq;
        }
    }
    ctx.push_statement(MirStatement::assign(MirPlace{t->target},
                                            MirRvalue::use(MirOperand::copy(MirPlace{result}))));
}

// 判定: 初期化子なしで宣言した総称型パラメータのローカルへのゼロ値マーカー代入（let loweringが型未確定のTへ発行したもの）
bool match_type_param_zero(const MirStatement& stmt, const MirFunction& func) {
    if (stmt.kind != MirStatement::Assign) {
        return false;
    }
    const auto& ad = std::get<MirStatement::AssignData>(stmt.data);
    if (!ad.rvalue || ad.rvalue->kind != MirRvalue::Use || !ad.place.projections.empty() ||
        ad.place.local >= func.locals.size()) {
        return false;
    }
    const auto& op = std::get<MirRvalue::UseData>(ad.rvalue->data).operand;
    if (!op || op->kind != MirOperand::Constant) {
        return false;
    }
    // 特殊化のクローンはオペランド側の型を引き継がないため、定数自身が持つ型でマーカーを判定する
    const auto* constant = std::get_if<MirConstant>(&op->data);
    return constant && is_type_param_zero_marker(constant->type);
}

// 発行: 置換後の型がスカラなら型別ゼロ値を代入する（型の解決とゼロ値の選択は暗黙returnのT戻りの補完と同じ規則を使う）。
// 構造体・ユニオン・固定長配列はallocaのゼロ初期化とjsの既定値が担うため何も発行しない（元のマーカー代入は分割で切り落とされる）
void emit_type_param_zero(const MirStatement& stmt, LoweringContext& ctx) {
    const auto& ad = std::get<MirStatement::AssignData>(stmt.data);
    const LocalId dst = ad.place.local;
    if (auto zero = ctx.zero_constant_for_specialized(ctx.func->locals[dst].type)) {
        ctx.push_statement(MirStatement::assign(
            MirPlace{dst}, MirRvalue::use(MirOperand::constant(std::move(*zero)))));
    }
}

// 混合数値比較の昇格対象（matchesとemitが共有する抽出結果）
struct PromotionTarget {
    bool promote_lhs;  // trueなら左オペランド、falseなら右オペランドが整数側
    LocalId int_side;
    hir::TypePtr float_type;
};

// 判定: 特殊化で浮動小数と整数の混在が確定した比較の二項演算（仕様10.2の昇格対象）。
// 非ジェネリックの式は型検査が昇格Castを挿入済みのため、ジェネリック関数の本体のT op リテラル（x < 0等。Tが未確定でCastを挿入できない）が該当する。
// 比較は結果がboolで後続の文へ浮動小数の値が流れないため、オペランドの昇格だけで意味論が閉じる。
// 算術（+ - * / %）は結果の値の型が後続の代入先（Tの型）と食い違いうるため対象外とする
std::optional<PromotionTarget> extract_promotion(const MirStatement& stmt,
                                                 const MirFunction& func) {
    if (stmt.kind != MirStatement::Assign) {
        return std::nullopt;
    }
    const auto& ad = std::get<MirStatement::AssignData>(stmt.data);
    if (!ad.rvalue || ad.rvalue->kind != MirRvalue::BinaryOp) {
        return std::nullopt;
    }
    const auto& bd = std::get<MirRvalue::BinaryOpData>(ad.rvalue->data);
    switch (bd.op) {
        case MirBinaryOp::Eq:
        case MirBinaryOp::Ne:
        case MirBinaryOp::Lt:
        case MirBinaryOp::Le:
        case MirBinaryOp::Gt:
        case MirBinaryOp::Ge:
            break;
        default:
            return std::nullopt;
    }
    auto ll = plain_local_of(bd.lhs, func);
    auto rl = plain_local_of(bd.rhs, func);
    if (!ll || !rl) {
        return std::nullopt;
    }
    const hir::TypePtr& lt = func.locals[*ll].type;
    const hir::TypePtr& rt = func.locals[*rl].type;
    if (!lt || !rt) {
        return std::nullopt;
    }
    if (lt->is_floating() && rt->is_integer()) {
        return PromotionTarget{false, *rl, lt};
    }
    if (lt->is_integer() && rt->is_floating()) {
        return PromotionTarget{true, *ll, rt};
    }
    return std::nullopt;
}

bool match_promotion(const MirStatement& stmt, const MirFunction& func) {
    return extract_promotion(stmt, func).has_value();
}

// 発行: 整数側を浮動小数側の型へ変換してから元の比較を行う（非ジェネリック式で型検査が挿入する昇格Castと同じMIR形）
void emit_promotion(const MirStatement& stmt, LoweringContext& ctx) {
    auto t = extract_promotion(stmt, *ctx.func);
    if (!t) {
        return;
    }
    const auto& ad = std::get<MirStatement::AssignData>(stmt.data);
    const auto& bd = std::get<MirRvalue::BinaryOpData>(ad.rvalue->data);
    LocalId promoted = ctx.new_temp(t->float_type);
    auto cast_stmt = MirStatement::assign(
        MirPlace{promoted}, MirRvalue::cast(MirOperand::copy(MirPlace{t->int_side}), t->float_type),
        stmt.span);
    cast_stmt->no_opt = stmt.no_opt;
    ctx.push_statement(std::move(cast_stmt));
    // 浮動小数側のオペランドは元の受け渡し（copy/move）をそのまま保つ
    auto keep = [&](const MirOperandPtr& op) {
        const auto& pl = std::get<MirPlace>(op->data);
        return op->kind == MirOperand::Move ? MirOperand::move(MirPlace{pl.local}, op->type)
                                            : MirOperand::copy(MirPlace{pl.local}, op->type);
    };
    MirOperandPtr lhs = t->promote_lhs ? MirOperand::copy(MirPlace{promoted}) : keep(bd.lhs);
    MirOperandPtr rhs = t->promote_lhs ? keep(bd.rhs) : MirOperand::copy(MirPlace{promoted});
    auto op_stmt = MirStatement::assign(
        ad.place, MirRvalue::binary(bd.op, std::move(lhs), std::move(rhs), bd.result_type),
        stmt.span);
    op_stmt->no_opt = stmt.no_opt;
    ctx.push_statement(std::move(op_stmt));
}

// 書き換え規則（判定と発行の組）。特殊化後に正準化が必要な生命令の族はここへ追加する
struct CanonicalizeRule {
    const char* name;
    bool (*matches)(const MirStatement& stmt, const MirFunction& func);
    void (*emit)(const MirStatement& stmt, LoweringContext& ctx);
};

constexpr CanonicalizeRule kRules[] = {
    {"equality", match_equality, emit_equality},
    {"type_param_zero", match_type_param_zero, emit_type_param_zero},
    {"numeric-compare-promotion", match_promotion, emit_promotion},
};

}  // namespace

// 特殊化関数の正準化パス本体。対象文でブロックを分割し（後続文とターミネータを継続ブロックへ退避）、
// 規則のemitが正準形を発行した後に継続ブロックへ接続する。元の文は分割で切り落とされる
void Monomorphization::canonicalize_specialized_function(MirFunction& func) {
    for (size_t bi = 0; bi < func.basic_blocks.size(); ++bi) {
        auto* block = func.basic_blocks[bi].get();
        if (!block) {
            continue;
        }
        for (size_t si = 0; si < block->statements.size(); ++si) {
            auto& stmt = block->statements[si];
            if (!stmt) {
                continue;
            }
            const CanonicalizeRule* rule = nullptr;
            for (const auto& r : kRules) {
                if (r.matches(*stmt, func)) {
                    rule = &r;
                    break;
                }
            }
            if (!rule) {
                continue;
            }
            debug_msg("MONO", std::string("canonicalize ") + rule->name + " in " + func.name);

            // 対象文を退避してからブロックを分割する（分割で文の所有権が動くため）
            MirStatementPtr target_stmt = std::move(block->statements[si]);
            LoweringContext ctx(&func);
            // 規則の発行がlet loweringと同じ型解決（typedef・値enum）を使えるよう、単相化が持つ定義表を渡す
            ctx.typedef_defs = typedef_defs_;
            ctx.mir_enums = mir_enums_;
            BlockId cont = ctx.new_block();
            auto* cont_block = func.get_block(cont);
            auto* cur = func.basic_blocks[bi].get();  // new_blockで再取得（vector再確保対策）
            for (size_t mi = si + 1; mi < cur->statements.size(); ++mi) {
                cont_block->statements.push_back(std::move(cur->statements[mi]));
            }
            cur->statements.resize(si);
            cont_block->terminator = std::move(cur->terminator);
            ctx.switch_to_block(static_cast<BlockId>(bi));

            rule->emit(*target_stmt, ctx);
            ctx.set_terminator(MirTerminator::goto_block(cont));
            break;  // このブロックは分割済み。継続ブロックは外側ループが後続indexで走査する
        }
    }
}

}  // namespace cm::mir
