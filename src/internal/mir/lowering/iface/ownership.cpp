// MIR lowering - インターフェース値が所有するboxの破棄（ownership.hpp）の実装。
// 値upcast（I a = s;）はペイロードをヒープへ実体化（box）して包み、boxの所有者はそのインターフェース値になる。
// let宣言したインターフェース型ローカルを所有者候補とし、実行時の所有フラグで「今のboxを所有しているか」を追跡する（ポインタupcastや他の値のコピーは所有しない）。
// 所有フラグが真なら再代入の直前に旧boxを、スコープ退出時に現boxを破棄する（具象型のdtor実行とboxの解放はバックエンドがvtableの破棄スロットで行う）。
// インターフェース値のコピーはboxを共有するため、boxを他所へコピーした所有者候補は関数単位のエスケープ判定で所有を確定せず、従来どおり破棄しない

#include "internal/mir/lowering/iface/ownership.hpp"

#include "internal/base/mangle.hpp"

#include <cstddef>
#include <memory>
#include <optional>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace cm::mir::iface {

namespace {

// デストラクタ変数としての登録名（破棄はemit_scope_dropが発行するため、型のdtor名としては使われない）
constexpr const char* kOwnerRegistrationName = "$iface_box";

MirConstant bool_constant(bool value) {
    MirConstant c;
    c.value = value;
    c.type = hir::make_bool();
    return c;
}

MirStatementPtr assign_bool(LocalId target, bool value) {
    return MirStatement::assign(MirPlace{target},
                                MirRvalue::use(MirOperand::constant(bool_constant(value))));
}

// 所有フラグへの代入文の右辺を定数へ書き換える
void rewrite_to_bool(MirStatement* stmt, bool value) {
    if (!stmt || stmt->kind != MirStatement::Assign) {
        return;
    }
    auto& assign = std::get<MirStatement::AssignData>(stmt->data);
    assign.rvalue = MirRvalue::use(MirOperand::constant(bool_constant(value)));
}

// ローカルの型がインターフェース型か
bool is_interface_local(LoweringContext& ctx, LocalId local) {
    if (local >= ctx.func->locals.size() || !ctx.interface_names) {
        return false;
    }
    auto t = ctx.resolve_typedef(ctx.func->locals[local].type);
    return t && t->kind == hir::TypeKind::Struct && ctx.interface_names->count(t->name) > 0;
}

// 値が直前の値upcastでヒープへ実体化した新しいboxか（現在のブロックでvalueへ最後に書き込んだ文がboxedな値upcastか）
bool is_fresh_boxed_upcast(LoweringContext& ctx, LocalId value) {
    auto* block = ctx.get_current_block();
    if (!block) {
        return false;
    }
    for (auto it = block->statements.rbegin(); it != block->statements.rend(); ++it) {
        const auto& stmt = *it;
        if (!stmt || stmt->kind != MirStatement::Assign) {
            continue;
        }
        const auto& assign = std::get<MirStatement::AssignData>(stmt->data);
        if (assign.place.local != value) {
            continue;
        }
        if (!assign.place.projections.empty() || !assign.rvalue ||
            assign.rvalue->kind != MirRvalue::Cast) {
            return false;
        }
        const auto& cast = std::get<MirRvalue::CastData>(assign.rvalue->data);
        return !cast.iface_concrete.empty() && cast.iface_boxed && !cast.iface_from_pointer;
    }
    return false;
}

// 書き込む値がmoveで所有を手放した別の所有者候補ならそのローカルを返す
std::optional<LocalId> moved_owner(LoweringContext& ctx, const hir::HirExpr* source, LocalId dest) {
    if (!source) {
        return std::nullopt;
    }
    const auto* var_ref = std::get_if<std::unique_ptr<hir::HirVarRef>>(&source->kind);
    if (!var_ref || !*var_ref || !(*var_ref)->is_moved_from) {
        return std::nullopt;
    }
    auto src = ctx.resolve_variable((*var_ref)->name);
    if (!src || *src == dest || ctx.iface_boxes.flags.count(*src) == 0) {
        return std::nullopt;
    }
    return src;
}

// 所有フラグが真のときだけ所有者候補のboxを破棄する（破棄したらフラグを偽へ戻す）
void emit_guarded_drop(LoweringContext& ctx, LocalId owner, LocalId flag) {
    const hir::TypePtr owner_type = ctx.func->locals[owner].type;
    const hir::TypePtr resolved = ctx.resolve_typedef(owner_type);
    const std::string iface_name = resolved ? resolved->name : std::string();

    LocalId cond = ctx.new_temp(hir::make_bool());
    ctx.push_statement(
        MirStatement::assign(MirPlace{cond}, MirRvalue::use(MirOperand::copy(MirPlace{flag}))));
    BlockId drop_block = ctx.new_block();
    BlockId next_block = ctx.new_block();
    ctx.set_terminator(
        MirTerminator::switch_int(MirOperand::copy(MirPlace{cond}), {{0, next_block}}, drop_block));

    ctx.switch_to_block(drop_block);
    // 受け手はtypedefを解決したインターフェース型で持つ（バックエンドは受け手の型名で動的ディスパッチを判定する）
    LocalId receiver = ctx.new_temp(resolved ? resolved : owner_type);
    ctx.push_statement(MirStatement::assign(MirPlace{receiver},
                                            MirRvalue::use(MirOperand::copy(MirPlace{owner}))));
    ctx.push_statement(assign_bool(flag, false));

    // 予約メソッドの仮想呼び出し（バックエンドがvtableの破棄スロットでペイロードを破棄しboxを解放する）
    std::vector<MirOperandPtr> args;
    args.push_back(MirOperand::copy(MirPlace{receiver}));
    auto call = std::make_unique<MirTerminator>();
    call->kind = MirTerminator::Call;
    call->data = MirTerminator::CallData{
        MirOperand::function_ref(mangle::method_name(iface_name, kInterfaceBoxDropMethod)),
        std::move(args),
        std::nullopt,
        next_block,
        std::nullopt,
        iface_name,
        kInterfaceBoxDropMethod,
        true};
    ctx.set_terminator(std::move(call));
    ctx.iface_boxes.drop_blocks.emplace_back(owner, drop_block);
    ctx.switch_to_block(next_block);
}

// オペランドが投影なしのローカル全体のコピー/ムーブならそのローカルを返す
std::optional<LocalId> whole_local(const MirOperandPtr& op) {
    if (!op || (op->kind != MirOperand::Copy && op->kind != MirOperand::Move)) {
        return std::nullopt;
    }
    const auto& place = std::get<MirPlace>(op->data);
    if (!place.projections.empty()) {
        return std::nullopt;
    }
    return place.local;
}

template <typename F>
void for_each_place_local(const MirPlace& place, F&& fn) {
    fn(place.local);
    for (const auto& proj : place.projections) {
        if (proj.kind == ProjectionKind::Index) {
            fn(proj.index_local);
        }
    }
}

template <typename F>
void for_each_operand_local(const MirOperandPtr& op, F&& fn) {
    if (op && (op->kind == MirOperand::Copy || op->kind == MirOperand::Move)) {
        for_each_place_local(std::get<MirPlace>(op->data), fn);
    }
}

template <typename F>
void for_each_rvalue_local(const MirRvalue& rvalue, F&& fn) {
    switch (rvalue.kind) {
        case MirRvalue::Use:
            for_each_operand_local(std::get<MirRvalue::UseData>(rvalue.data).operand, fn);
            break;
        case MirRvalue::BinaryOp: {
            const auto& bin = std::get<MirRvalue::BinaryOpData>(rvalue.data);
            for_each_operand_local(bin.lhs, fn);
            for_each_operand_local(bin.rhs, fn);
            break;
        }
        case MirRvalue::UnaryOp:
            for_each_operand_local(std::get<MirRvalue::UnaryOpData>(rvalue.data).operand, fn);
            break;
        case MirRvalue::Ref:
            for_each_place_local(std::get<MirRvalue::RefData>(rvalue.data).place, fn);
            break;
        case MirRvalue::Aggregate:
            for (const auto& op : std::get<MirRvalue::AggregateData>(rvalue.data).operands) {
                for_each_operand_local(op, fn);
            }
            break;
        case MirRvalue::Cast:
            for_each_operand_local(std::get<MirRvalue::CastData>(rvalue.data).operand, fn);
            break;
        case MirRvalue::FormatConvert:
            for_each_operand_local(std::get<MirRvalue::FormatConvertData>(rvalue.data).operand, fn);
            break;
    }
}

// 終端の遷移先
std::vector<BlockId> successors_of(const BasicBlock& block) {
    std::vector<BlockId> result;
    if (!block.terminator) {
        return result;
    }
    const auto& term = *block.terminator;
    switch (term.kind) {
        case MirTerminator::Goto:
            result.push_back(std::get<MirTerminator::GotoData>(term.data).target);
            break;
        case MirTerminator::SwitchInt: {
            const auto& data = std::get<MirTerminator::SwitchIntData>(term.data);
            for (const auto& target : data.targets) {
                result.push_back(target.second);
            }
            result.push_back(data.otherwise);
            break;
        }
        case MirTerminator::Call: {
            const auto& data = std::get<MirTerminator::CallData>(term.data);
            result.push_back(data.success);
            if (data.unwind) {
                result.push_back(*data.unwind);
            }
            break;
        }
        default:
            break;
    }
    return result;
}

// メソッド呼び出しの受け手にした所有者候補のコピー
struct OwnerCopy {
    LocalId owner;
    BlockId block;
    size_t index;
};

// 受け手のコピー（copy.blockのcopy.index番目の文）から受け手としての使用（use_blockの終端の呼び出し）までの経路上で、所有者候補への書き込みか破棄が起きうるか。
// 起きうると、呼び出し時点の受け手は破棄済みのboxを指しうる（例: a.m((a = s).id())）
bool owner_killed_before_use(const MirFunction& func, const OwnerCopy& copy, BlockId use_block,
                             const std::unordered_set<BlockId>& owner_drop_blocks,
                             const std::vector<std::vector<BlockId>>& preds) {
    auto writes_owner = [&](BlockId b, size_t from) {
        const BasicBlock* block = func.get_block(b);
        if (!block) {
            return false;
        }
        for (size_t i = from; i < block->statements.size(); ++i) {
            const auto& stmt = block->statements[i];
            if (stmt && stmt->kind == MirStatement::Assign &&
                std::get<MirStatement::AssignData>(stmt->data).place.local == copy.owner) {
                return true;
            }
        }
        return false;
    };
    if (writes_owner(copy.block, copy.index + 1)) {
        return true;
    }
    if (copy.block == use_block) {
        return false;
    }
    // 使用ブロックへ到達できるブロック（逆向きにたどる）
    std::unordered_set<BlockId> reaches_use{use_block};
    std::vector<BlockId> work{use_block};
    while (!work.empty()) {
        const BlockId b = work.back();
        work.pop_back();
        if (b >= preds.size()) {
            continue;
        }
        for (BlockId p : preds[b]) {
            if (reaches_use.insert(p).second) {
                work.push_back(p);
            }
        }
    }
    // コピーの後続から使用ブロックの終端までの経路上のブロックを調べる
    std::unordered_set<BlockId> visited;
    const BasicBlock* def_block = func.get_block(copy.block);
    work = def_block ? successors_of(*def_block) : std::vector<BlockId>{};
    while (!work.empty()) {
        const BlockId b = work.back();
        work.pop_back();
        if (reaches_use.count(b) == 0 || !visited.insert(b).second) {
            continue;
        }
        if (owner_drop_blocks.count(b) > 0 || writes_owner(b, 0)) {
            return true;
        }
        if (b == use_block) {
            continue;
        }
        if (const BasicBlock* block = func.get_block(b)) {
            for (BlockId s : successors_of(*block)) {
                work.push_back(s);
            }
        }
    }
    return false;
}

// 所有を確定し、boxを所有しうる所有者候補（所有フラグが真になりうるもの）を返す
std::unordered_set<LocalId> confirm_ownership(LoweringContext& ctx) {
    auto& state = ctx.iface_boxes;
    const MirFunction& func = *ctx.func;
    auto is_owner = [&](LocalId l) { return state.flags.count(l) > 0; };

    // 各ローカルへの書き込み回数（投影付きの書き込みと呼び出しの戻り値を含む）
    std::unordered_map<LocalId, int> write_count;
    for (const auto& block : func.basic_blocks) {
        if (!block) {
            continue;
        }
        for (const auto& stmt : block->statements) {
            if (stmt && stmt->kind == MirStatement::Assign) {
                write_count[std::get<MirStatement::AssignData>(stmt->data).place.local]++;
            }
        }
        if (block->terminator && block->terminator->kind == MirTerminator::Call) {
            const auto& call = std::get<MirTerminator::CallData>(block->terminator->data);
            if (call.destination) {
                write_count[call.destination->local]++;
            }
        }
    }

    // 所有者候補の値を投影なしでコピーした、1回だけ書かれる関数内のローカル（メソッド呼び出しの受け手やmoveの引き継ぎに使う）
    // 戻り値の格納先・引数・グローバル・static・クロージャは値を関数の外へ持ち出すため対象外
    std::unordered_set<LocalId> arg_locals(func.arg_locals.begin(), func.arg_locals.end());
    auto is_function_local = [&](LocalId l) {
        if (l == func.return_local || l >= func.locals.size() || is_owner(l) ||
            arg_locals.count(l) > 0) {
            return false;
        }
        const auto& decl = func.locals[l];
        return !decl.is_static && !decl.is_global && !decl.is_closure;
    };
    std::unordered_map<LocalId, OwnerCopy> copies;
    std::unordered_set<const MirStatement*> allowed_reads;
    for (BlockId b = 0; b < func.basic_blocks.size(); ++b) {
        const auto& block = func.basic_blocks[b];
        if (!block) {
            continue;
        }
        for (size_t i = 0; i < block->statements.size(); ++i) {
            const auto& stmt = block->statements[i];
            if (!stmt || stmt->kind != MirStatement::Assign) {
                continue;
            }
            const auto& assign = std::get<MirStatement::AssignData>(stmt->data);
            if (!assign.place.projections.empty() || !is_function_local(assign.place.local) ||
                write_count[assign.place.local] != 1 || !assign.rvalue ||
                assign.rvalue->kind != MirRvalue::Use) {
                continue;
            }
            auto src = whole_local(std::get<MirRvalue::UseData>(assign.rvalue->data).operand);
            if (src && is_owner(*src)) {
                copies[assign.place.local] = OwnerCopy{*src, b, i};
                allowed_reads.insert(stmt.get());
            }
        }
    }

    // 値upcastの一時 → 書き込みの番号
    // 所有者候補への書き込みとmoveの引き継ぎの書き込みは、右辺の読み出しを許す
    std::unordered_map<LocalId, size_t> box_writes;
    std::unordered_set<size_t> shared_writes;
    for (size_t i = 0; i < state.owned_writes.size(); ++i) {
        const auto& w = state.owned_writes[i];
        auto [it, inserted] = box_writes.emplace(w.box, i);
        if (!inserted || write_count[w.box] != 1) {
            shared_writes.insert(i);
            shared_writes.insert(it->second);
        }
        allowed_reads.insert(w.write);
    }
    for (const auto& t : state.transfers) {
        allowed_reads.insert(t.write);
    }

    // 許可した形（受け手のコピー・所有者候補への書き込み・moveの引き継ぎ）以外で現れた所有者候補・コピー・boxの一時は、boxを他所と共有しうる
    std::unordered_set<LocalId> escaped;
    auto escape = [&](LocalId l) {
        if (is_owner(l)) {
            escaped.insert(l);
        } else if (auto cit = copies.find(l); cit != copies.end()) {
            escaped.insert(cit->second.owner);
        } else if (auto bit = box_writes.find(l); bit != box_writes.end()) {
            shared_writes.insert(bit->second);
        }
    };
    std::vector<std::pair<LocalId, BlockId>> receiver_uses;
    for (BlockId b = 0; b < func.basic_blocks.size(); ++b) {
        const auto& block = func.basic_blocks[b];
        if (!block) {
            continue;
        }
        for (const auto& stmt : block->statements) {
            if (!stmt) {
                continue;
            }
            if (stmt->kind == MirStatement::Asm) {
                for (const auto& operand : std::get<MirStatement::AsmData>(stmt->data).operands) {
                    if (!operand.is_constant) {
                        escape(operand.local_id);
                    }
                }
                continue;
            }
            if (stmt->kind != MirStatement::Assign) {
                continue;
            }
            const auto& assign = std::get<MirStatement::AssignData>(stmt->data);
            if (!assign.place.projections.empty()) {
                for_each_place_local(assign.place, escape);
            } else if (is_owner(assign.place.local) && state.owner_writes.count(stmt.get()) == 0) {
                // 所有フラグを更新しない書き込み（想定外の経路）
                escaped.insert(assign.place.local);
            }
            if (assign.rvalue && allowed_reads.count(stmt.get()) == 0) {
                for_each_rvalue_local(*assign.rvalue, escape);
            }
        }
        if (!block->terminator) {
            continue;
        }
        const auto& term = *block->terminator;
        if (term.kind == MirTerminator::Call) {
            const auto& call = std::get<MirTerminator::CallData>(term.data);
            for_each_operand_local(call.func, escape);
            for (size_t i = 0; i < call.args.size(); ++i) {
                // 仮想呼び出しの受け手はboxを指すだけで保持しない（selfはペイロードへのポインタ）
                if (i == 0 && call.is_virtual) {
                    if (auto receiver = whole_local(call.args[0])) {
                        if (copies.count(*receiver) > 0) {
                            receiver_uses.emplace_back(*receiver, b);
                            continue;
                        }
                        if (is_owner(*receiver)) {
                            continue;
                        }
                    }
                }
                for_each_operand_local(call.args[i], escape);
            }
            if (call.destination) {
                for_each_place_local(*call.destination, escape);
            }
        } else if (term.kind == MirTerminator::SwitchInt) {
            for_each_operand_local(std::get<MirTerminator::SwitchIntData>(term.data).discriminant,
                                   escape);
        }
    }

    // クロージャのキャプチャは呼び出し時点の値を渡すため、旧boxの破棄後に解放済みメモリを指しうる
    for (const auto& local : func.locals) {
        for (LocalId captured : local.captured_locals) {
            escape(captured);
        }
    }

    // 受け手のコピーから呼び出しまでの間に所有者候補へ書き込む・破棄する経路があれば所有しない
    if (!receiver_uses.empty()) {
        std::unordered_map<LocalId, std::unordered_set<BlockId>> drop_blocks;
        for (const auto& [owner, block] : state.drop_blocks) {
            drop_blocks[owner].insert(block);
        }
        std::vector<std::vector<BlockId>> preds(func.basic_blocks.size());
        for (BlockId b = 0; b < func.basic_blocks.size(); ++b) {
            if (!func.basic_blocks[b]) {
                continue;
            }
            for (BlockId s : successors_of(*func.basic_blocks[b])) {
                if (s < preds.size()) {
                    preds[s].push_back(b);
                }
            }
        }
        for (const auto& [copy_local, use_block] : receiver_uses) {
            const OwnerCopy& copy = copies.at(copy_local);
            if (escaped.count(copy.owner) > 0) {
                continue;
            }
            if (owner_killed_before_use(func, copy, use_block, drop_blocks[copy.owner], preds)) {
                escaped.insert(copy.owner);
            }
        }
    }

    // 確定: 共有していないboxを所有者候補へ書き込んだときだけ所有フラグを真にする
    std::unordered_set<LocalId> live;
    for (size_t i = 0; i < state.owned_writes.size(); ++i) {
        const auto& w = state.owned_writes[i];
        if (escaped.count(w.owner) > 0 || shared_writes.count(i) > 0) {
            continue;
        }
        rewrite_to_bool(w.set_flag, true);
        live.insert(w.owner);
    }
    // moveの引き継ぎ先の所有を確定できなければ所有を引き継がない（boxは誰も破棄しない）
    for (const auto& t : state.transfers) {
        if (escaped.count(t.owner) > 0) {
            rewrite_to_bool(t.take_flag, false);
        }
    }
    bool changed = true;
    while (changed) {
        changed = false;
        for (const auto& t : state.transfers) {
            if (escaped.count(t.owner) == 0 && live.count(t.source) > 0 &&
                live.insert(t.owner).second) {
                changed = true;
            }
        }
    }
    return live;
}

}  // namespace

void declare_owner(LoweringContext& ctx, LocalId local) {
    if (!is_interface_local(ctx, local) || ctx.func->locals[local].is_static ||
        ctx.iface_boxes.flags.count(local) > 0) {
        return;
    }
    LocalId flag = ctx.new_temp(hir::make_bool());
    ctx.push_statement(assign_bool(flag, false));
    ctx.iface_boxes.flags[local] = flag;
    ctx.register_destructor_var(local, kOwnerRegistrationName);
}

bool assign_owner(LoweringContext& ctx, LocalId local, LocalId value, const hir::HirExpr* source,
                  bool drop_old) {
    auto& state = ctx.iface_boxes;
    auto it = state.flags.find(local);
    if (it == state.flags.end()) {
        return false;
    }
    const LocalId flag = it->second;

    // 書き込む値の種類は、旧boxの破棄でブロックが分かれる前に判定する
    const bool fresh_box = value != local && is_fresh_boxed_upcast(ctx, value);
    const std::optional<LocalId> from_owner =
        fresh_box ? std::nullopt : moved_owner(ctx, source, local);

    // 右辺の評価後・書き込み前に旧boxを破棄する（右辺が旧値を読む場合も破棄前の値を使う）
    if (drop_old) {
        emit_guarded_drop(ctx, local, flag);
    }

    auto write =
        MirStatement::assign(MirPlace{local}, MirRvalue::use(MirOperand::copy(MirPlace{value})));
    const MirStatement* write_ptr = write.get();
    state.owner_writes.insert(write_ptr);
    ctx.push_statement(std::move(write));

    if (fresh_box) {
        auto set = assign_bool(flag, false);
        state.owned_writes.push_back({local, value, write_ptr, set.get()});
        ctx.push_statement(std::move(set));
    } else if (from_owner) {
        const LocalId source_flag = state.flags.at(*from_owner);
        auto take = MirStatement::assign(MirPlace{flag},
                                         MirRvalue::use(MirOperand::copy(MirPlace{source_flag})));
        state.transfers.push_back({local, *from_owner, write_ptr, take.get()});
        ctx.push_statement(std::move(take));
        ctx.push_statement(assign_bool(source_flag, false));
    } else if (drop_old) {
        ctx.push_statement(assign_bool(flag, false));
    }
    return true;
}

bool emit_scope_drop(LoweringContext& ctx, LocalId local) {
    auto it = ctx.iface_boxes.flags.find(local);
    if (it == ctx.iface_boxes.flags.end()) {
        return false;
    }
    emit_guarded_drop(ctx, local, it->second);
    return true;
}

void finalize(LoweringContext& ctx) {
    auto& state = ctx.iface_boxes;
    if (state.drop_blocks.empty()) {
        return;
    }
    std::unordered_set<LocalId> live;
    if (!state.owned_writes.empty()) {
        live = confirm_ownership(ctx);
    }
    // 所有を確定できなかった所有者候補は所有フラグが真にならないため、破棄の呼び出しを取り除く
    for (const auto& [owner, block_id] : state.drop_blocks) {
        if (live.count(owner) > 0) {
            continue;
        }
        BasicBlock* block = ctx.func->get_block(block_id);
        if (!block || !block->terminator || block->terminator->kind != MirTerminator::Call) {
            continue;
        }
        const BlockId next = std::get<MirTerminator::CallData>(block->terminator->data).success;
        block->statements.clear();
        block->set_terminator(MirTerminator::goto_block(next));
    }
}

}  // namespace cm::mir::iface
