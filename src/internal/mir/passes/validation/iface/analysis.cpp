#include "internal/mir/passes/validation/iface/analysis.hpp"

#include "internal/base/i18n.hpp"

#include <algorithm>

namespace cm::mir::opt::iface {

namespace {

bool is_box_drop_call(const MirTerminator::CallData& call) {
    return call.method_name == kInterfaceBoxDropMethod;
}

// コンパイラが呼び出しを生成する、本体の無いランタイム関数か
bool is_runtime_function(const std::string& name) {
    return name.rfind("cm_", 0) == 0 || name.rfind("__builtin_", 0) == 0;
}

const std::string* function_ref_name(const MirOperand* op) {
    if (op && op->kind == MirOperand::FunctionRef) {
        return std::get_if<std::string>(&op->data);
    }
    return nullptr;
}

// 仮想呼び出しの実装の関数の一覧（見つからなければnullptr）
const std::vector<std::string>* virtual_impls(const ProgramContext& ctx,
                                              const MirTerminator::CallData& call) {
    if (!call.interface_name.empty()) {
        auto it = ctx.impls.find({call.interface_name, call.method_name});
        return it == ctx.impls.end() ? nullptr : &it->second;
    }
    auto it = ctx.impls_by_method.find(call.method_name);
    return it == ctx.impls_by_method.end() ? nullptr : &it->second;
}

bool is_virtual_call(const MirTerminator::CallData& call) {
    return call.is_virtual || !call.interface_name.empty();
}

}  // namespace

std::vector<std::string> callee_names(const ProgramContext& ctx,
                                      const MirTerminator::CallData& call) {
    std::vector<std::string> out;
    if (is_box_drop_call(call)) {
        return out;
    }
    const std::vector<std::string>* candidates = nullptr;
    if (is_virtual_call(call)) {
        candidates = virtual_impls(ctx, call);
    } else if (const std::string* name = function_ref_name(call.func.get())) {
        if (ctx.bodies.count(*name) > 0) {
            out.push_back(*name);
        }
        return out;
    } else {
        candidates = &ctx.address_taken;
    }
    if (candidates) {
        for (const auto& name : *candidates) {
            if (ctx.bodies.count(name) > 0) {
                out.push_back(name);
            }
        }
    }
    return out;
}

Callee resolve_callee(const ProgramContext& ctx, const MirTerminator::CallData& call) {
    Callee callee;
    if (is_box_drop_call(call)) {
        callee.kind = CalleeKind::Skip;
        return callee;
    }
    const std::vector<std::string>* candidates = nullptr;
    if (is_virtual_call(call)) {
        candidates = virtual_impls(ctx, call);
    } else if (const std::string* name = function_ref_name(call.func.get())) {
        if (ctx.bodies.count(*name) == 0) {
            callee.kind = is_runtime_function(*name) ? CalleeKind::Runtime : CalleeKind::Unknown;
            return callee;
        }
        callee.kind = CalleeKind::Known;
        if (auto it = ctx.summaries.find(*name); it != ctx.summaries.end()) {
            callee.summary = it->second;
        }
        return callee;
    } else {
        candidates = &ctx.address_taken;
    }
    // インターフェース・関数ポインタを通した呼び出しは、呼び出しうる全ての関数の要約を合わせる（本体の無い候補があれば外部関数として扱う）
    if (!candidates || candidates->empty()) {
        return callee;
    }
    for (const auto& name : *candidates) {
        if (ctx.bodies.count(name) == 0) {
            callee.summary = Summary{};
            return callee;
        }
        if (auto it = ctx.summaries.find(name); it != ctx.summaries.end()) {
            callee.summary.merge(it->second);
        }
    }
    callee.kind = CalleeKind::Known;
    return callee;
}

// ============================================================
// 前処理
// ============================================================

FunctionAnalysis::FunctionAnalysis(const MirFunction& fn, const ProgramContext& ctx)
    : fn_(fn), ctx_(ctx), types_(ctx.types), callers_known_(ctx.indirect.count(fn.name) == 0) {
    collect_sites();
    compute_constant_indices();
    build();
}

void FunctionAnalysis::collect_sites() {
    for (BlockId b = 0; b < fn_.basic_blocks.size(); ++b) {
        const auto& block = fn_.basic_blocks[b];
        if (!block) {
            continue;
        }
        for (size_t i = 0; i < block->statements.size(); ++i) {
            const auto& stmt = block->statements[i];
            if (!stmt || stmt->kind != MirStatement::Assign) {
                continue;
            }
            const auto& assign = std::get<MirStatement::AssignData>(stmt->data);
            if (!assign.rvalue || assign.rvalue->kind != MirRvalue::Cast) {
                continue;
            }
            const auto& cast = std::get<MirRvalue::CastData>(assign.rvalue->data);
            if (cast.iface_concrete.empty() || cast.iface_from_pointer || !cast.iface_boxed ||
                cast.iface_static) {
                continue;
            }
            site_index_[{b, i}] = static_cast<uint32_t>(sites_.size());
            sites_.push_back(
                Site{b, i, stmt->span, cast.target_type ? cast.target_type->name : ""});
        }
    }
}

// 定数を1度だけ代入するローカル（配列リテラルの添字の一時）の値。添字の投影を経路として扱うために使う
void FunctionAnalysis::compute_constant_indices() {
    std::unordered_map<LocalId, int> writes;
    std::unordered_set<LocalId> address_taken;
    auto note_write = [&](const MirPlace& place) {
        writes[place.local] += place.projections.empty() ? 1 : 2;
    };
    for (const auto& block : fn_.basic_blocks) {
        if (!block) {
            continue;
        }
        for (const auto& stmt : block->statements) {
            if (!stmt) {
                continue;
            }
            if (stmt->kind == MirStatement::Assign) {
                const auto& assign = std::get<MirStatement::AssignData>(stmt->data);
                note_write(assign.place);
                if (assign.rvalue && assign.rvalue->kind == MirRvalue::Ref) {
                    address_taken.insert(
                        std::get<MirRvalue::RefData>(assign.rvalue->data).place.local);
                }
                if (assign.place.projections.empty() && assign.rvalue &&
                    assign.rvalue->kind == MirRvalue::Use) {
                    const auto& use = std::get<MirRvalue::UseData>(assign.rvalue->data);
                    if (use.operand && use.operand->kind == MirOperand::Constant) {
                        const auto& c = std::get<MirConstant>(use.operand->data);
                        if (const auto* v = std::get_if<int64_t>(&c.value)) {
                            constant_candidates_[assign.place.local] = *v;
                        }
                    }
                }
            } else if (stmt->kind == MirStatement::Asm) {
                for (const auto& op : std::get<MirStatement::AsmData>(stmt->data).operands) {
                    if (!op.is_constant) {
                        writes[op.local_id] += 2;
                    }
                }
            }
        }
        if (block->terminator && block->terminator->kind == MirTerminator::Call) {
            const auto& call = std::get<MirTerminator::CallData>(block->terminator->data);
            if (call.destination) {
                note_write(*call.destination);
            }
        }
    }
    for (LocalId arg : fn_.arg_locals) {
        writes[arg] += 2;
    }
    for (auto it = constant_candidates_.begin(); it != constant_candidates_.end();) {
        const LocalId l = it->first;
        const bool single = writes[l] == 1 && address_taken.count(l) == 0 && !is_static_local(l);
        const bool in_range = it->second >= 0 && it->second <= 0xFFFFFFFFLL;
        if (single && in_range) {
            ++it;
        } else {
            it = constant_candidates_.erase(it);
        }
    }
}

std::optional<uint32_t> FunctionAnalysis::constant_index(LocalId local) const {
    auto it = constant_candidates_.find(local);
    if (it == constant_candidates_.end()) {
        return std::nullopt;
    }
    return static_cast<uint32_t>(it->second);
}

std::optional<uint32_t> FunctionAnalysis::site_at(BlockId b, size_t i) const {
    auto it = site_index_.find({b, i});
    if (it == site_index_.end()) {
        return std::nullopt;
    }
    return it->second;
}

bool FunctionAnalysis::is_static_local(LocalId l) const {
    return l >= fn_.locals.size() || fn_.locals[l].is_global || fn_.locals[l].is_static;
}

std::string FunctionAnalysis::local_name(LocalId l) const {
    return l < fn_.locals.size() ? fn_.locals[l].name : std::string("?");
}

// ============================================================
// 制約の構築
// ============================================================

void FunctionAnalysis::build() {
    locals_ = static_cast<uint32_t>(fn_.locals.size());
    sites_count_ = static_cast<uint32_t>(sites_.size());
    params_ = static_cast<uint32_t>(fn_.arg_locals.size());
    memory_ = x_token() + 1 + 2 * params_;
    solver_ = std::make_unique<Solver>(memory_);
    nl_ = solver_->add_node();
    rx_ = solver_->add_node();
    exp_ = solver_->add_node();
    xaddr_ = solver_->add_node();

    // 関数の外のメモリの内容は「関数の外のメモリを指す値」と、この関数が関数の外へ格納した値（全ての関数の外のメモリで共有する）
    const uint32_t x = x_token();
    solver_->add_token(x, x);
    solver_->add_edge(nl_, x);
    solver_->redirect_store(x, nl_);
    // 引数の指す先の内容は「引数の値から辿れる値」で、中のポインタは引数の指す先に格納されたポインタから辿れるメモリを指す
    for (size_t k = 0; k < params_; ++k) {
        for (uint32_t t : {p_token(k), d_token(k)}) {
            solver_->add_token(t, pi_token(k));
            solver_->add_token(t, d_token(k));
            solver_->add_edge(nl_, t);
            solver_->redirect_store(t, nl_);
        }
        const LocalId arg = fn_.arg_locals[k];
        if (arg < locals_ && !is_static_local(arg) &&
            types_.may_hold_pointer(fn_.locals[arg].type)) {
            solver_->add_token(arg, pi_token(k));
            solver_->add_token(arg, p_token(k));
        }
    }
    solver_->add_token(xaddr_, x);
    solver_->add_edge(x, rx_);
    solver_->add_closure(rx_);
    // 整数へ変換したポインタは、整数として関数の外のメモリへ置かれ、別の関数でポインタへ戻されうる（指す先は関数の外から辿れる）
    solver_->add_edge(exp_, nl_);

    site_value_.assign(sites_count_, kNoNode);
    local_addr_.assign(locals_, kNoNode);
    values_.assign(fn_.basic_blocks.size(), {});
    for (BlockId b = 0; b < fn_.basic_blocks.size(); ++b) {
        const auto& block = fn_.basic_blocks[b];
        if (!block) {
            continue;
        }
        values_[b].assign(block->statements.size(), kNoNode);
        for (size_t i = 0; i < block->statements.size(); ++i) {
            const auto& stmt = block->statements[i];
            if (!stmt) {
                continue;
            }
            if (stmt->kind == MirStatement::Assign) {
                const auto& assign = std::get<MirStatement::AssignData>(stmt->data);
                if (!assign.rvalue) {
                    continue;
                }
                const uint32_t v = value_node(*assign.rvalue, b, i);
                values_[b][i] = v;
                const PlaceInfo& dest = place_info(assign.place);
                if (v != kNoNode && types_.may_hold_pointer(dest.type)) {
                    write(dest, v);
                }
            } else if (stmt->kind == MirStatement::Asm) {
                build_asm(std::get<MirStatement::AsmData>(stmt->data));
            }
        }
        if (block->terminator && block->terminator->kind == MirTerminator::Call) {
            build_call(b, std::get<MirTerminator::CallData>(block->terminator->data));
        } else if (block->terminator && block->terminator->kind == MirTerminator::SwitchInt) {
            operand_node(
                std::get<MirTerminator::SwitchIntData>(block->terminator->data).discriminant.get());
        }
    }
    solver_->solve();
}

FunctionAnalysis::PlaceInfo& FunctionAnalysis::place_info(const MirPlace& place) {
    auto found = places_.find(&place);
    if (found != places_.end()) {
        return found->second;
    }
    PlaceInfo info;
    info.local = place.local;
    info.is_static = is_static_local(place.local);
    hir::TypePtr type = place.local < fn_.locals.size() ? fn_.locals[place.local].type : nullptr;
    // 静的な記憶域の変数は関数の外のメモリとして扱う
    info.base = info.is_static ? x_token() : place.local;
    uint32_t pointer = kNoNode;
    bool direct = true;
    auto deref = [&]() {
        if (info.derefs == 0) {
            pointer = info.base;
        } else {
            const uint32_t next = solver_->add_node();
            solver_->add_load(pointer, next);
            pointer = next;
        }
        ++info.derefs;
        direct = false;
    };
    for (const auto& proj : place.projections) {
        hir::TypePtr t = types_.resolve(type);
        const bool through_pointer =
            t && (t->kind == hir::TypeKind::Pointer || t->kind == hir::TypeKind::Reference);
        const bool slice = t && t->kind == hir::TypeKind::Array && !t->array_size;
        switch (proj.kind) {
            case ProjectionKind::Deref:
                deref();
                type = proj.result_type ? proj.result_type : (t ? t->element_type : nullptr);
                break;
            case ProjectionKind::Index:
                // ポインタ・スライスへの添字は、指す先の要素への参照外し
                if (through_pointer || slice) {
                    deref();
                } else if (direct && !info.partial) {
                    if (auto k = constant_index(proj.index_local)) {
                        info.path.push_back(*k);
                    } else {
                        info.partial = true;
                    }
                }
                type = proj.result_type ? proj.result_type : (t ? t->element_type : nullptr);
                break;
            case ProjectionKind::Field:
                // ポインタのフィールドは、指す先の構造体のフィールドへの参照外し
                if (through_pointer) {
                    deref();
                    t = types_.resolve(t->element_type);
                }
                if (direct && !info.partial) {
                    info.path.push_back(static_cast<uint32_t>(proj.field_id));
                }
                type = types_.project(t, proj);
                break;
        }
    }
    info.type = type;
    info.pointer = pointer;
    return places_.emplace(&place, std::move(info)).first->second;
}

uint32_t FunctionAnalysis::read_node(const MirPlace& place) {
    PlaceInfo& info = place_info(place);
    if (!types_.may_hold_pointer(info.type)) {
        return kNoNode;
    }
    if (info.derefs == 0) {
        return info.base;
    }
    if (info.read == kNoNode) {
        info.read = solver_->add_node();
        solver_->add_load(info.pointer, info.read);
    }
    return info.read;
}

uint32_t FunctionAnalysis::operand_node(const MirOperand* op) {
    if (op && (op->kind == MirOperand::Copy || op->kind == MirOperand::Move)) {
        return read_node(std::get<MirPlace>(op->data));
    }
    return kNoNode;
}

hir::TypePtr FunctionAnalysis::operand_type(const MirOperand* op) {
    if (!op) {
        return nullptr;
    }
    if (op->kind == MirOperand::Copy || op->kind == MirOperand::Move) {
        return place_info(std::get<MirPlace>(op->data)).type;
    }
    if (op->kind == MirOperand::Constant) {
        return std::get<MirConstant>(op->data).type;
    }
    return nullptr;
}

uint32_t FunctionAnalysis::address_node(const MirPlace& place) {
    const PlaceInfo& info = place_info(place);
    if (info.derefs > 0) {
        return info.pointer;  // 指す先の中の場所のアドレスは、指す先と同じメモリ
    }
    if (info.is_static) {
        return xaddr_;
    }
    const LocalId l = info.local;
    // ポインタのローカル（メソッドの中のself）の参照は、コード生成でローカルの値そのものになることがある（self.method()の受け手）。
    // ローカルが指す先も指しうるとする
    if (place.projections.empty() && types_.is_pointer(fn_.locals[l].type)) {
        const uint32_t n = solver_->add_node();
        solver_->add_token(n, l);
        solver_->add_edge(l, n);
        return n;
    }
    if (local_addr_[l] == kNoNode) {
        local_addr_[l] = solver_->add_node();
        solver_->add_token(local_addr_[l], l);
    }
    return local_addr_[l];
}

uint32_t FunctionAnalysis::join(uint32_t a, uint32_t b) {
    if (a == kNoNode) {
        return b;
    }
    if (b == kNoNode || a == b) {
        return a;
    }
    const uint32_t n = solver_->add_node();
    solver_->add_edge(a, n);
    solver_->add_edge(b, n);
    return n;
}

uint32_t FunctionAnalysis::value_node(const MirRvalue& rv, BlockId b, size_t i) {
    switch (rv.kind) {
        case MirRvalue::Use:
            return operand_node(std::get<MirRvalue::UseData>(rv.data).operand.get());
        case MirRvalue::BinaryOp: {
            const auto& d = std::get<MirRvalue::BinaryOpData>(rv.data);
            const uint32_t lhs = operand_node(d.lhs.get());
            return join(lhs, operand_node(d.rhs.get()));
        }
        case MirRvalue::UnaryOp:
            return operand_node(std::get<MirRvalue::UnaryOpData>(rv.data).operand.get());
        case MirRvalue::Ref:
            return address_node(std::get<MirRvalue::RefData>(rv.data).place);
        case MirRvalue::Aggregate: {
            uint32_t n = kNoNode;
            for (const auto& op : std::get<MirRvalue::AggregateData>(rv.data).operands) {
                n = join(n, operand_node(op.get()));
            }
            return n;
        }
        case MirRvalue::Cast:
            return cast_node(std::get<MirRvalue::CastData>(rv.data), b, i);
        case MirRvalue::FormatConvert:
            return kNoNode;
    }
    return kNoNode;
}

uint32_t FunctionAnalysis::cast_node(const MirRvalue::CastData& cast, BlockId b, size_t i) {
    const uint32_t op = operand_node(cast.operand.get());
    if (auto s = site_at(b, i)) {
        // 変換箇所の複製先は、元の値の複製を内容に持つこの関数のスタックフレームのメモリ
        if (op != kNoNode) {
            solver_->add_edge(op, site_token(*s));
        }
        if (site_value_[*s] == kNoNode) {
            site_value_[*s] = solver_->add_node();
            solver_->add_token(site_value_[*s], site_token(*s));
        }
        return site_value_[*s];
    }
    if (!cast.iface_concrete.empty() && cast.iface_static) {
        // 静的領域への複製（グローバル変数・static変数の初期化子）: 元の値を関数の外のメモリへ格納する
        static_operands_[{b, i}] = op;
        if (op != kNoNode) {
            solver_->add_edge(op, nl_);
        }
        return xaddr_;
    }
    if (!cast.iface_concrete.empty()) {
        return op;  // ポインタからの変換は元の記憶域を指す
    }
    const bool from_pointer = types_.may_hold_pointer(operand_type(cast.operand.get()));
    const bool to_pointer = types_.may_hold_pointer(cast.target_type);
    if (from_pointer && !to_pointer) {
        // ポインタから整数への変換: 指す先のメモリは整数から作るポインタで指されうる
        if (op != kNoNode) {
            solver_->add_edge(op, exp_);
        }
        return kNoNode;
    }
    if (!from_pointer && to_pointer) {
        // 整数・文字列からポインタへの変換: 関数の外のメモリか、整数へ変換したポインタの指す先を指す
        const uint32_t n = solver_->add_node();
        solver_->add_token(n, x_token());
        solver_->add_edge(exp_, n);
        return n;
    }
    return from_pointer ? op : kNoNode;
}

void FunctionAnalysis::write(const PlaceInfo& info, uint32_t value) {
    if (info.derefs == 0) {
        solver_->add_edge(value, info.is_static ? nl_ : info.local);
        return;
    }
    solver_->add_store(info.pointer, value);
}

// インラインアセンブリは、オペランドから辿れる値と関数の外のメモリを指す値を、オペランドへ書き込みうる
void FunctionAnalysis::build_asm(const MirStatement::AsmData& data) {
    const uint32_t all = solver_->add_node();
    solver_->add_token(all, x_token());
    solver_->add_edge(exp_, all);
    for (const auto& op : data.operands) {
        if (!op.is_constant) {
            solver_->add_edge(is_static_local(op.local_id) ? x_token() : op.local_id, all);
        }
    }
    solver_->add_closure(all);
    solver_->add_edge(all, exp_);
    for (const auto& op : data.operands) {
        if (!op.is_constant) {
            solver_->add_edge(all, is_static_local(op.local_id) ? nl_ : op.local_id);
        }
    }
}

uint32_t FunctionAnalysis::reach_node(CallInfo& ci, size_t k) {
    if (k >= ci.args.size() || ci.args[k] == kNoNode) {
        return kNoNode;
    }
    if (ci.reach[k] == kNoNode) {
        ci.reach[k] = solver_->add_node();
        solver_->add_edge(ci.args[k], ci.reach[k]);
        solver_->add_closure(ci.reach[k]);
    }
    return ci.reach[k];
}

uint32_t FunctionAnalysis::deep_node(CallInfo& ci, size_t k) {
    if (k >= ci.args.size() || ci.args[k] == kNoNode) {
        return kNoNode;
    }
    if (ci.deep[k] == kNoNode) {
        ci.deep[k] = solver_->add_node();
        solver_->add_load(ci.args[k], ci.deep[k]);
        solver_->add_closure(ci.deep[k]);
    }
    return ci.deep[k];
}

void FunctionAnalysis::build_call(BlockId b, const MirTerminator::CallData& call) {
    CallInfo ci;
    ci.callee = resolve_callee(ctx_, call);
    operand_node(call.func.get());
    if (ci.callee.kind == CalleeKind::Skip) {
        calls_.emplace(b, std::move(ci));
        return;
    }
    for (const auto& arg : call.args) {
        ci.args.push_back(operand_node(arg.get()));
    }
    ci.reach.assign(ci.args.size(), kNoNode);
    ci.deep.assign(ci.args.size(), kNoNode);
    uint32_t result = kNoNode;
    if (ci.callee.kind == CalleeKind::Known) {
        const Summary& s = ci.callee.summary;
        // 戻り値が引数の値そのものを含みうるなら実引数の値を、引数の指す先に格納された値を含みうるならそこから辿れるメモリを結果に加える
        for (size_t k = 0; k < ci.args.size(); ++k) {
            const bool direct = s.ret_direct.count(k) > 0;
            const bool deep = s.ret_deep.count(k) > 0;
            if (direct) {
                result = join(result, ci.args[k]);
            }
            if (deep) {
                result = join(result, deep_node(ci, k));
            }
            if (s.ret_params.count(k) && !direct && !deep) {
                // 引数の値の由来だけが分かる場合は、実引数から辿れる全てのメモリを指しうるとみなす
                result = join(result, reach_node(ci, k));
            }
        }
        if (s.ret_ext) {
            result = join(result, rx_);
        }
        // 呼び出し先が実引数から辿れる値を格納する先
        for (const auto& [edge, span] : s.edges) {
            (void)span;
            const uint32_t src = reach_node(ci, edge.from);
            if (src == kNoNode) {
                continue;
            }
            if (edge.to == kOutside || edge.to >= ci.args.size()) {
                solver_->add_edge(src, nl_);
            } else if (!edge.deep) {
                if (ci.args[edge.to] != kNoNode) {
                    solver_->add_store(ci.args[edge.to], src);
                }
            } else if (const uint32_t d = deep_node(ci, edge.to); d != kNoNode) {
                solver_->add_store(d, src);
            }
        }
        // 関数の外のメモリから読んだインターフェース値を格納する、実引数の指す先に格納されたポインタから辿れるメモリ（判定で分類するため、ここで作っておく）
        for (const auto& [to, span] : s.ext_copies) {
            (void)span;
            if (to.second) {
                deep_node(ci, to.first);
            }
        }
        // 関数の外のメモリから来た値を、実引数から辿れるメモリへ格納しうる
        if (s.writes_ext) {
            for (size_t k = 0; k < ci.args.size(); ++k) {
                if (const uint32_t r = reach_node(ci, k); r != kNoNode) {
                    solver_->add_store(r, rx_);
                }
            }
        }
    } else {
        // 本体の無い関数は、実引数から辿れる全てのメモリの間で値を読み書きしうる（外部関数は関数の外のメモリも読みうる）
        ci.all = solver_->add_node();
        for (uint32_t a : ci.args) {
            if (a != kNoNode) {
                solver_->add_edge(a, ci.all);
            }
        }
        if (ci.callee.kind == CalleeKind::Unknown) {
            solver_->add_edge(rx_, ci.all);
        }
        solver_->add_closure(ci.all);
        solver_->add_unify(ci.all);
        result = ci.all;
    }
    ci.result = result;
    if (call.destination) {
        const PlaceInfo& dest = place_info(*call.destination);
        if (result != kNoNode && types_.may_hold_pointer(dest.type)) {
            write(dest, result);
        }
    }
    calls_.emplace(b, std::move(ci));
}

// ============================================================
// 判定
// ============================================================

Summary FunctionAnalysis::summarize() {
    judge(false, nullptr, nullptr);
    return summary_;
}

void FunctionAnalysis::check(const std::string& target, std::vector<Diagnostic>& out) {
    judge(true, &target, &out);
    check_loops(target, out);
}

FunctionAnalysis::ValueFacts FunctionAnalysis::facts(uint32_t node) {
    ValueFacts f;
    if (node == kNoNode) {
        return f;
    }
    for (uint32_t t : solver_->tokens(node)) {
        if (is_site_token(t)) {
            f.sites.push_back(t - locals_);
        } else if (t >= memory_ && t < memory_ + params_) {
            f.params.insert(t - memory_);
        } else if (t == x_token()) {
            f.ext = true;
        }
    }
    std::sort(f.sites.begin(), f.sites.end());
    return f;
}

void FunctionAnalysis::classify_targets(uint32_t node, Dest& dest) {
    if (node == kNoNode) {
        return;
    }
    for (uint32_t t : solver_->tokens(node)) {
        if (t == x_token()) {
            dest.outside = true;
        } else if (is_param_memory_token(t)) {
            const uint32_t rel = t - x_token() - 1;
            if (rel % 2 == 0) {
                dest.params.insert(rel / 2);
            } else {
                dest.deep.insert(rel / 2);
            }
        }
    }
}

FunctionAnalysis::Dest FunctionAnalysis::dest_of(const PlaceInfo& info) {
    Dest dest;
    if (info.derefs == 0) {
        if (info.is_static) {
            dest.global = info.local;
            dest.outside = true;
        } else if (info.local == fn_.return_local) {
            dest.ret = true;
        }
        return dest;
    }
    classify_targets(info.pointer, dest);
    return dest;
}

void FunctionAnalysis::add_origin_note(const ValueFacts& facts, Span span,
                                       std::vector<Diagnostic>& out) const {
    if (facts.sites.empty()) {
        return;
    }
    const Site& site = sites_[facts.sites.front()];
    if (!site.span.is_empty() && (site.span.start != span.start || site.span.end != span.end)) {
        out.emplace_back(Severity::Note, site.span,
                         i18n::msgf(i18n::MsgId::MirIfacePayloadOrigin, site.iface));
    }
}

// エラーを追加する。同じ文のエラーは1度だけ出す（同じ文から作った複数のMIRの文が同じ格納を表すことがある。位置の無い文は本文でも区別する）。
// 追加したときだけtrueを返す（注記は追加したエラーの直後にだけ付ける）
bool FunctionAnalysis::report(Span span, std::string message, std::vector<Diagnostic>& out) {
    if (!reported_.insert({span.start, span.end, span.is_empty() ? message : std::string()})
             .second) {
        return false;
    }
    out.emplace_back(Severity::Error, span, std::move(message));
    return true;
}

// 格納の辺と、関数の外のメモリとのやりとりを要約へ記録する
void FunctionAnalysis::record(const Dest& dest, const ValueFacts& facts, bool judged, bool carrying,
                              Span span) {
    for (size_t k : facts.params) {
        if (dest.outside) {
            summary_.edges.emplace(Edge{k, kOutside, false, carrying, judged}, span);
        }
        for (size_t j : dest.params) {
            summary_.edges.emplace(Edge{k, j, false, carrying, judged}, span);
        }
        for (size_t j : dest.deep) {
            summary_.edges.emplace(Edge{k, j, true, carrying, judged}, span);
        }
    }
    if (facts.ext) {
        if (!dest.params.empty() || !dest.deep.empty()) {
            summary_.writes_ext = true;
        }
        if (carrying) {
            for (size_t j : dest.params) {
                summary_.ext_copies.emplace(std::make_pair(j, false), span);
            }
            for (size_t j : dest.deep) {
                summary_.ext_copies.emplace(std::make_pair(j, true), span);
            }
        }
        if (dest.outside && carrying && !summary_.ext_escape) {
            summary_.ext_escape = span;
        }
    }
}

// 関数の外から辿れるローカルが持つ変換箇所の値が、呼び出し先によって関数の外へ持ち出されうる（変換箇所の値を関数の外へ直接格納した場合は、その格納の位置で判定済み）
void FunctionAnalysis::judge_ext_escape(Span span, Span store_span, bool emit,
                                        const std::string* target, std::vector<Diagnostic>* out) {
    if (emit) {
        std::vector<uint32_t> reachable = solver_->tokens(rx_);
        std::sort(reachable.begin(), reachable.end());
        ValueFacts f;
        std::optional<LocalId> holder;
        for (uint32_t t : reachable) {
            if (!is_local_token(t)) {
                continue;
            }
            bool holds = false;
            for (uint32_t u : solver_->tokens(t)) {
                if (is_site_token(u)) {
                    f.sites.push_back(u - locals_);
                    holds = true;
                }
            }
            if (holds && (!holder || (!fn_.locals[*holder].is_user_variable &&
                                      fn_.locals[t].is_user_variable))) {
                holder = t;
            }
        }
        std::sort(f.sites.begin(), f.sites.end());
        f.sites.erase(std::unique(f.sites.begin(), f.sites.end()), f.sites.end());
        if (holder &&
            report(span,
                   i18n::msgf(i18n::MsgId::MirIfacePayloadEscape, *target, local_name(*holder)),
                   *out)) {
            add_origin_note(f, span, *out);
            if (!store_span.is_empty()) {
                out->emplace_back(Severity::Note, store_span,
                                  i18n::msg(i18n::MsgId::MirIfacePayloadCallStore));
            }
        }
    }
    if (!summary_.ext_escape) {
        summary_.ext_escape = span;
    }
}

// 格納を判定する。関数の中で変換した値（と、呼び出し元を列挙できない関数の引数の値）を、関数より長く生きるメモリへ格納するものをエラーにする
void FunctionAnalysis::judge_store(const Dest& dest, uint32_t value, bool carrying, Span span,
                                   StoreKind kind, bool emit, const std::string* target,
                                   std::vector<Diagnostic>* out) {
    if (value == kNoNode) {
        return;
    }
    const ValueFacts f = facts(value);
    if (dest.ret) {
        if (emit && carrying && !f.sites.empty() &&
            report(span, i18n::msgf(i18n::MsgId::MirIfacePayloadReturn, *target), *out)) {
            add_origin_note(f, span, *out);
        }
        return;
    }
    if (!dest.nonlocal()) {
        return;  // この関数のローカルへの格納
    }
    if (emit && carrying && (!f.sites.empty() || (!callers_known_ && !f.params.empty()))) {
        std::string message;
        if (kind == StoreKind::Static) {
            message = i18n::msgf(i18n::MsgId::MirIfacePayloadStatic, *target);
        } else if (dest.global) {
            // 関数の中のstatic変数は、グローバル変数と同じく関数より長く生きるが、メッセージでは「static変数」と呼ぶ
            const bool function_static = *dest.global < fn_.locals.size() &&
                                         fn_.locals[*dest.global].is_static &&
                                         !fn_.locals[*dest.global].is_global;
            message = i18n::msgf(function_static ? i18n::MsgId::MirIfacePayloadStaticVar
                                                 : i18n::MsgId::MirIfacePayloadGlobal,
                                 *target, local_name(*dest.global));
        } else {
            message = i18n::msgf(i18n::MsgId::MirIfacePayloadDeref, *target);
        }
        if (report(span, std::move(message), *out)) {
            if (!f.sites.empty()) {
                add_origin_note(f, span, *out);
            } else {
                out->emplace_back(Severity::Note, span,
                                  i18n::msg(i18n::MsgId::MirIfacePayloadIndirect));
            }
        }
    }
    record(dest, f, carrying && callers_known_, carrying, span);
}

void FunctionAnalysis::judge_call(BlockId b, const MirTerminator::CallData& call, Span span,
                                  bool emit, const std::string* target,
                                  std::vector<Diagnostic>* out) {
    auto found = calls_.find(b);
    if (found == calls_.end() || found->second.callee.kind == CalleeKind::Skip) {
        return;
    }
    CallInfo& ci = found->second;
    if (ci.callee.kind == CalleeKind::Known) {
        const Summary& s = ci.callee.summary;
        // 呼び出し先が実引数から辿れる値を格納する辺を、実引数の値と格納先で判定する
        for (const auto& [edge, store_span] : s.edges) {
            const uint32_t src = edge.from < ci.reach.size() ? ci.reach[edge.from] : kNoNode;
            if (src == kNoNode) {
                continue;
            }
            Dest dest;
            if (edge.to == kOutside || edge.to >= ci.args.size()) {
                dest.outside = true;
            } else {
                classify_targets(edge.deep ? ci.deep[edge.to] : ci.args[edge.to], dest);
            }
            if (!dest.nonlocal()) {
                continue;  // この関数のローカルへの格納
            }
            const ValueFacts f = facts(src);
            if (emit && edge.judged &&
                (!f.sites.empty() || (!callers_known_ && !f.params.empty())) &&
                report(span, i18n::msgf(i18n::MsgId::MirIfacePayloadCall, *target), *out)) {
                if (!f.sites.empty()) {
                    add_origin_note(f, span, *out);
                } else {
                    out->emplace_back(Severity::Note, span,
                                      i18n::msg(i18n::MsgId::MirIfacePayloadIndirect));
                }
                if (!store_span.is_empty()) {
                    out->emplace_back(Severity::Note, store_span,
                                      i18n::msg(i18n::MsgId::MirIfacePayloadCallStore));
                }
            }
            record(dest, f, edge.judged && callers_known_, edge.carrying, span);
        }
        // 呼び出し先が関数の外のメモリから読んだインターフェース値を関数の外へ格納しうる: 関数の外から辿れるローカルが持つ変換箇所の値が持ち出されうる
        if (s.ext_escape) {
            judge_ext_escape(span, *s.ext_escape, emit, target, out);
        }
        if (s.writes_ext) {
            for (uint32_t r : ci.reach) {
                Dest dest;
                classify_targets(r, dest);
                if (!dest.params.empty() || !dest.deep.empty()) {
                    summary_.writes_ext = true;
                }
            }
        }
        // 呼び出し先が関数の外のメモリから読んだインターフェース値を引数の指す先へ格納する: その先がこの関数で関数の外のメモリなら、関数の外へ写すことになるので、
        // 関数の外へ直接格納する呼び出しと同じく判定する（グローバル変数のアドレスや、グローバル変数から読んだポインタを渡す呼び出し）。
        // この関数の引数の指す先なら、この関数の要約へ伝える
        for (const auto& [to, store_span] : s.ext_copies) {
            const auto& [k, deep] = to;
            if (k >= ci.args.size()) {
                continue;
            }
            Dest dest;
            classify_targets(deep ? ci.deep[k] : ci.args[k], dest);
            for (size_t j : dest.params) {
                summary_.ext_copies.emplace(std::make_pair(j, false), span);
            }
            for (size_t j : dest.deep) {
                summary_.ext_copies.emplace(std::make_pair(j, true), span);
            }
            if (dest.outside) {
                judge_ext_escape(span, store_span, emit, target, out);
            }
        }
    } else if (ci.callee.kind == CalleeKind::Unknown) {
        Dest dest;
        classify_targets(ci.all, dest);
        if (!dest.params.empty() || !dest.deep.empty()) {
            summary_.writes_ext = true;
        }
    }
    // 戻り値の格納
    if (call.destination && ci.result != kNoNode) {
        const PlaceInfo& info = place_info(*call.destination);
        if (types_.may_hold_pointer(info.type)) {
            judge_store(dest_of(info), ci.result, types_.carries(info.type), span, StoreKind::Plain,
                        emit, target, out);
        }
    }
}

void FunctionAnalysis::judge(bool emit, const std::string* target, std::vector<Diagnostic>* out) {
    summary_ = Summary{};
    reported_.clear();
    // 戻り値の由来の引数・戻り値が指しうる引数の指す先・関数の外のメモリ
    if (fn_.return_local < locals_ && !is_static_local(fn_.return_local)) {
        for (uint32_t t : solver_->tokens(fn_.return_local)) {
            if (t >= memory_ && t < memory_ + params_) {
                summary_.ret_params.insert(t - memory_);
            } else if (is_param_memory_token(t)) {
                const uint32_t rel = t - x_token() - 1;
                (rel % 2 == 0 ? summary_.ret_direct : summary_.ret_deep).insert(rel / 2);
            } else if (t == x_token()) {
                summary_.ret_ext = true;
            }
        }
    }
    for (BlockId b = 0; b < fn_.basic_blocks.size(); ++b) {
        const auto& block = fn_.basic_blocks[b];
        if (!block) {
            continue;
        }
        for (size_t i = 0; i < block->statements.size(); ++i) {
            const auto& stmt = block->statements[i];
            if (!stmt || stmt->kind != MirStatement::Assign) {
                continue;
            }
            const auto& assign = std::get<MirStatement::AssignData>(stmt->data);
            if (!assign.rvalue) {
                continue;
            }
            // 静的領域への複製: 元の値を関数の外のメモリへ格納する
            if (auto it = static_operands_.find({b, i});
                it != static_operands_.end() && it->second != kNoNode) {
                const auto& cast = std::get<MirRvalue::CastData>(assign.rvalue->data);
                Dest dest;
                dest.outside = true;
                judge_store(dest, it->second, types_.carries(operand_type(cast.operand.get())),
                            stmt->span, StoreKind::Static, emit, target, out);
            }
            const uint32_t v = values_[b][i];
            if (v == kNoNode) {
                continue;
            }
            const PlaceInfo& info = place_info(assign.place);
            if (!types_.may_hold_pointer(info.type)) {
                continue;
            }
            judge_store(dest_of(info), v, types_.carries(info.type), stmt->span, StoreKind::Plain,
                        emit, target, out);
        }
        if (block->terminator && block->terminator->kind == MirTerminator::Call) {
            judge_call(b, std::get<MirTerminator::CallData>(block->terminator->data),
                       block->terminator->span, emit, target, out);
        }
    }
    // 整数へ変換した（またはインラインアセンブリへ渡した）引数の値は、関数の外から辿れるようになる（格納の辺としては判定しない）
    for (uint32_t t : solver_->tokens(exp_)) {
        if (t >= memory_ && t < memory_ + params_) {
            summary_.edges.emplace(Edge{t - memory_, kOutside, false, false, false}, Span{});
        }
    }
}

}  // namespace cm::mir::opt::iface
