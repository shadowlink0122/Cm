// ループの中の変換箇所の判定（セル単位の保持と生存のデータフロー解析）
// 変換箇所の複製先は1つだけなので、同じ変換箇所を再び実行すると前の値が上書きされる。
// 変換箇所の直前に、その変換箇所の値（前の周回の値）を持ちうるセルが生きていれば、上書きした後に古い値として読まれうるためエラーにする。
// - 保持（前向き）: セルごとに、追跡する変換箇所の値を持ちうるか。直接の全体の書き込みは置き換え、ポインタを通した書き込み・動的な添字の書き込み・呼び出しは追加にする。ループを抜ける辺（break・return）の先へは、抜けた時点の保持だけが伝わる
// - 生存（後ろ向き）: セルの値がこの後で読まれうるか
// セルは追跡する変換箇所の複製先を指しうる（フロー非依存の解析による）ローカルの、インターフェース値を含む部分

#include "internal/base/i18n.hpp"
#include "internal/mir/passes/validation/iface/analysis.hpp"
#include "internal/mir/passes/validation/iface/scc.hpp"

#include <algorithm>
#include <deque>

namespace cm::mir::opt::iface {

namespace {

// 保持のビット列の総量の上限（超えたら、フロー非依存の保持で判定する）
constexpr size_t kMaxHoldWords = size_t{1} << 22;

// aがbの接頭辞か
bool is_prefix(const Path& a, const Path& b) {
    return a.size() <= b.size() && std::equal(a.begin(), a.end(), b.begin());
}

bool overlaps(const Path& a, const Path& b) {
    return is_prefix(a, b) || is_prefix(b, a);
}

template <typename OperandFn, typename PlaceFn>
void for_each_operand(const MirRvalue& rv, OperandFn&& on_operand, PlaceFn&& on_ref) {
    switch (rv.kind) {
        case MirRvalue::Use:
            on_operand(std::get<MirRvalue::UseData>(rv.data).operand.get());
            break;
        case MirRvalue::BinaryOp: {
            const auto& d = std::get<MirRvalue::BinaryOpData>(rv.data);
            on_operand(d.lhs.get());
            on_operand(d.rhs.get());
            break;
        }
        case MirRvalue::UnaryOp:
            on_operand(std::get<MirRvalue::UnaryOpData>(rv.data).operand.get());
            break;
        case MirRvalue::Ref:
            on_ref(std::get<MirRvalue::RefData>(rv.data).place);
            break;
        case MirRvalue::Aggregate:
            for (const auto& op : std::get<MirRvalue::AggregateData>(rv.data).operands) {
                on_operand(op.get());
            }
            break;
        case MirRvalue::Cast:
            on_operand(std::get<MirRvalue::CastData>(rv.data).operand.get());
            break;
        case MirRvalue::FormatConvert:
            on_operand(std::get<MirRvalue::FormatConvertData>(rv.data).operand.get());
            break;
    }
}

const MirPlace* operand_place(const MirOperand* op) {
    if (op && (op->kind == MirOperand::Copy || op->kind == MirOperand::Move)) {
        return &std::get<MirPlace>(op->data);
    }
    return nullptr;
}

bool any_bit(const std::vector<uint64_t>& words) {
    return std::any_of(words.begin(), words.end(), [](uint64_t w) { return w != 0; });
}

void or_into(std::vector<uint64_t>& dst, const std::vector<uint64_t>& src) {
    for (size_t i = 0; i < dst.size() && i < src.size(); ++i) {
        dst[i] |= src[i];
    }
}

void set_bit(std::vector<uint64_t>& words, size_t bit) {
    words[bit / 64] |= uint64_t{1} << (bit % 64);
}

bool test_bit(const std::vector<uint64_t>& words, size_t bit) {
    return (words[bit / 64] >> (bit % 64)) & 1;
}

}  // namespace

std::vector<std::vector<BlockId>> FunctionAnalysis::successors() const {
    std::vector<std::vector<BlockId>> out(fn_.basic_blocks.size());
    for (BlockId b = 0; b < fn_.basic_blocks.size(); ++b) {
        const auto& block = fn_.basic_blocks[b];
        if (!block || !block->terminator) {
            continue;
        }
        const auto& term = *block->terminator;
        auto& s = out[b];
        switch (term.kind) {
            case MirTerminator::Goto:
                s.push_back(std::get<MirTerminator::GotoData>(term.data).target);
                break;
            case MirTerminator::SwitchInt: {
                const auto& sw = std::get<MirTerminator::SwitchIntData>(term.data);
                for (const auto& [value, target] : sw.targets) {
                    (void)value;
                    s.push_back(target);
                }
                s.push_back(sw.otherwise);
                break;
            }
            case MirTerminator::Call: {
                const auto& call = std::get<MirTerminator::CallData>(term.data);
                s.push_back(call.success);
                if (call.unwind) {
                    s.push_back(*call.unwind);
                }
                break;
            }
            case MirTerminator::Return:
            case MirTerminator::Unreachable:
                break;
        }
        s.erase(std::remove_if(s.begin(), s.end(),
                               [&](BlockId t) {
                                   return t >= fn_.basic_blocks.size() || !fn_.basic_blocks[t];
                               }),
                s.end());
    }
    return out;
}

// 閉路（ループ）の上にあるブロック
std::vector<char> FunctionAnalysis::cyclic_blocks(
    const std::vector<std::vector<BlockId>>& succ) const {
    std::vector<char> cyclic(succ.size(), 0);
    for (const auto& component : strongly_connected(succ)) {
        if (component.size() > 1) {
            for (uint32_t b : component) {
                cyclic[b] = 1;
            }
        }
    }
    for (BlockId b = 0; b < succ.size(); ++b) {
        if (std::find(succ[b].begin(), succ[b].end(), b) != succ[b].end()) {
            cyclic[b] = 1;
        }
    }
    return cyclic;
}

// メモリの間の辺（内容のポインタが指すメモリ）を強連結成分にまとめる
// フロー非依存の指し先では互いを指し合うメモリが多く、起点ごとに辿り直すと関数の大きさの3乗の時間になるため、成分ごとにまとめて辿る
void FunctionAnalysis::build_memory_components() {
    if (memory_components_built_) {
        return;
    }
    memory_components_built_ = true;
    std::vector<std::vector<uint32_t>> succ(memory_);
    for (uint32_t t = 0; t < memory_; ++t) {
        for (uint32_t u : solver_->tokens(t)) {
            if (u < memory_) {
                succ[t].push_back(u);
            }
        }
    }
    component_members_ = strongly_connected(succ);
    memory_component_.assign(memory_, 0);
    for (uint32_t c = 0; c < component_members_.size(); ++c) {
        for (uint32_t t : component_members_[c]) {
            memory_component_[t] = c;
        }
    }
    component_succ_.assign(component_members_.size(), {});
    for (uint32_t c = 0; c < component_members_.size(); ++c) {
        auto& out = component_succ_[c];
        for (uint32_t t : component_members_[c]) {
            for (uint32_t u : succ[t]) {
                if (memory_component_[u] != c) {
                    out.push_back(memory_component_[u]);
                }
            }
        }
        std::sort(out.begin(), out.end());
        out.erase(std::unique(out.begin(), out.end()), out.end());
    }
}

// トークンが指すメモリと、その内容からポインタで辿れる全てのメモリ（起点の成分の組ごとに結果を使い回す）
const std::vector<uint32_t>& FunctionAnalysis::reach_memory(const std::vector<uint32_t>& start) {
    build_memory_components();
    std::vector<uint32_t> roots;
    for (uint32_t t : start) {
        if (t < memory_) {
            roots.push_back(memory_component_[t]);
        }
    }
    std::sort(roots.begin(), roots.end());
    roots.erase(std::unique(roots.begin(), roots.end()), roots.end());
    if (auto it = reach_cache_.find(roots); it != reach_cache_.end()) {
        return it->second;
    }
    std::vector<char> seen(component_members_.size(), 0);
    std::vector<uint32_t> stack;
    std::vector<uint32_t> out;
    for (uint32_t c : roots) {
        seen[c] = 1;
        stack.push_back(c);
    }
    while (!stack.empty()) {
        const uint32_t c = stack.back();
        stack.pop_back();
        out.insert(out.end(), component_members_[c].begin(), component_members_[c].end());
        for (uint32_t d : component_succ_[c]) {
            if (!seen[d]) {
                seen[d] = 1;
                stack.push_back(d);
            }
        }
    }
    return reach_cache_.emplace(std::move(roots), std::move(out)).first->second;
}

// 呼び出しの実引数から辿れるメモリ
const std::vector<uint32_t>& FunctionAnalysis::call_reach(BlockId b, size_t k) {
    const auto key = std::make_pair(b, k);
    if (auto it = call_reach_.find(key); it != call_reach_.end()) {
        return *it->second;
    }
    static const std::vector<uint32_t> kEmpty;
    const std::vector<uint32_t>* start = &kEmpty;
    if (auto c = calls_.find(b);
        c != calls_.end() && k < c->second.args.size() && c->second.args[k] != kNoNode) {
        start = &solver_->tokens(c->second.args[k]);
    }
    const std::vector<uint32_t>& reach = reach_memory(*start);
    call_reach_.emplace(key, &reach);
    return reach;
}

// 破棄の予約メソッドの呼び出しにしか使わない一時（ヒープの無い出力先の破棄はペイロードに触れないため、生存の判定から除く）
void FunctionAnalysis::compute_drop_only() {
    std::vector<int> uses(fn_.locals.size(), 0);
    std::vector<int> drop_uses(fn_.locals.size(), 0);
    auto use_local = [&](LocalId l) {
        if (l < uses.size()) {
            ++uses[l];
        }
    };
    auto use_place = [&](const MirPlace& place) {
        use_local(place.local);
        for (const auto& proj : place.projections) {
            if (proj.kind == ProjectionKind::Index) {
                use_local(proj.index_local);
            }
        }
    };
    auto use_operand = [&](const MirOperand* op) {
        if (const MirPlace* place = operand_place(op)) {
            use_place(*place);
        }
    };
    for (BlockId b = 0; b < fn_.basic_blocks.size(); ++b) {
        const auto& block = fn_.basic_blocks[b];
        if (!block) {
            continue;
        }
        for (const auto& stmt : block->statements) {
            if (!stmt) {
                continue;
            }
            if (stmt->kind == MirStatement::Assign) {
                const auto& assign = std::get<MirStatement::AssignData>(stmt->data);
                for (const auto& proj : assign.place.projections) {
                    if (proj.kind == ProjectionKind::Index) {
                        use_local(proj.index_local);
                    }
                }
                if (place_info(assign.place).derefs > 0) {
                    use_local(assign.place.local);
                }
                if (assign.rvalue) {
                    for_each_operand(*assign.rvalue, use_operand, use_place);
                }
            } else if (stmt->kind == MirStatement::Asm) {
                for (const auto& op : std::get<MirStatement::AsmData>(stmt->data).operands) {
                    if (!op.is_constant) {
                        use_local(op.local_id);
                    }
                }
            }
        }
        const auto& term = block->terminator;
        if (!term) {
            continue;
        }
        if (term->kind == MirTerminator::SwitchInt) {
            use_operand(std::get<MirTerminator::SwitchIntData>(term->data).discriminant.get());
        } else if (term->kind == MirTerminator::Call) {
            const auto& call = std::get<MirTerminator::CallData>(term->data);
            use_operand(call.func.get());
            const auto found = calls_.find(b);
            const bool drop =
                found != calls_.end() && found->second.callee.kind == CalleeKind::Skip;
            for (const auto& arg : call.args) {
                const MirPlace* place = operand_place(arg.get());
                if (drop && place && place->projections.empty() &&
                    place->local < drop_uses.size()) {
                    ++drop_uses[place->local];
                    continue;
                }
                use_operand(arg.get());
            }
        } else if (term->kind == MirTerminator::Return) {
            use_local(fn_.return_local);
        }
    }
    drop_only_.assign(fn_.locals.size(), false);
    for (LocalId l = 0; l < fn_.locals.size(); ++l) {
        drop_only_[l] = drop_uses[l] > 0 && uses[l] == 0;
    }
}

// ---------- 保持（前向き） ----------

// ノードの値が持ちうる追跡対象の変換箇所（フロー非依存）
FunctionAnalysis::Words FunctionAnalysis::fi_mask(uint32_t node) {
    const uint32_t key = solver_->find(node);
    if (auto it = fi_cache_.find(key); it != fi_cache_.end()) {
        return it->second;
    }
    Words m(words_, 0);
    for (uint32_t t : solver_->tokens(node)) {
        if (is_site_token(t) && tracked_[t - locals_] >= 0) {
            set_bit(m, static_cast<size_t>(tracked_[t - locals_]));
        }
    }
    fi_cache_.emplace(key, m);
    return m;
}

// メモリの内容が持ちうる追跡対象の変換箇所をmaskへ加える（セルを持つローカルは現在の保持、それ以外はフロー非依存）
void FunctionAnalysis::or_memory(uint32_t token, const Words& state, Words& mask) {
    if (is_local_token(token)) {
        if (flow_insensitive_hold_) {
            or_into(mask, fi_mask(token));
            return;
        }
        for (uint32_t c : local_cells_[token]) {
            for (size_t w = 0; w < words_; ++w) {
                mask[w] |= state[c * words_ + w];
            }
        }
        return;
    }
    if (token < memory_) {
        or_into(mask, fi_mask(token));
    }
}

FunctionAnalysis::Words FunctionAnalysis::read_mask(const MirPlace& place, const Words& state) {
    Words m(words_, 0);
    const PlaceInfo& info = place_info(place);
    if (!types_.carries(info.type)) {
        return m;  // インターフェース値を値として含まない
    }
    if (info.derefs == 0) {
        if (info.is_static) {
            or_into(m, fi_mask(x_token()));
            return m;
        }
        for (uint32_t c : local_cells_[info.local]) {
            if (overlaps(info.path, cells_[c].path)) {
                for (size_t w = 0; w < words_; ++w) {
                    m[w] |= state[c * words_ + w];
                }
            }
        }
        return m;
    }
    if (info.pointer != kNoNode) {
        for (uint32_t t : solver_->tokens(info.pointer)) {
            or_memory(t, state, m);
        }
    }
    return m;
}

FunctionAnalysis::Words FunctionAnalysis::operand_mask(const MirOperand* op, const Words& state) {
    if (const MirPlace* place = operand_place(op)) {
        return read_mask(*place, state);
    }
    return Words(words_, 0);
}

FunctionAnalysis::Words FunctionAnalysis::rvalue_mask(const MirRvalue& rv, BlockId b, size_t i,
                                                      const Words& state) {
    Words m(words_, 0);
    switch (rv.kind) {
        case MirRvalue::Ref:
        case MirRvalue::FormatConvert:
            return m;
        case MirRvalue::Cast: {
            m = operand_mask(std::get<MirRvalue::CastData>(rv.data).operand.get(), state);
            if (auto s = site_at(b, i); s && tracked_[*s] >= 0) {
                set_bit(m, static_cast<size_t>(tracked_[*s]));
            }
            return m;
        }
        default:
            for_each_operand(
                rv, [&](const MirOperand* op) { or_into(m, operand_mask(op, state)); },
                [](const MirPlace&) {});
            return m;
    }
}

void FunctionAnalysis::or_locals(const std::vector<uint32_t>& tokens, const Words& mask,
                                 Words& state) {
    if (!any_bit(mask)) {
        return;
    }
    for (uint32_t t : tokens) {
        if (!is_local_token(t)) {
            continue;
        }
        for (uint32_t c : local_cells_[t]) {
            for (size_t w = 0; w < words_; ++w) {
                state[c * words_ + w] |= mask[w];
            }
        }
    }
}

void FunctionAnalysis::write_mask(const MirPlace& place, const Words& mask, Words& state) {
    const PlaceInfo& info = place_info(place);
    if (info.derefs == 0) {
        if (info.is_static) {
            return;
        }
        for (uint32_t c : local_cells_[info.local]) {
            const Path& cell = cells_[c].path;
            if (!info.partial && is_prefix(info.path, cell)) {
                // 全体を置き換える書き込み
                for (size_t w = 0; w < words_; ++w) {
                    state[c * words_ + w] = mask[w];
                }
            } else if (overlaps(info.path, cell)) {
                for (size_t w = 0; w < words_; ++w) {
                    state[c * words_ + w] |= mask[w];
                }
            }
        }
        return;
    }
    if (info.pointer != kNoNode) {
        or_locals(solver_->tokens(info.pointer), mask, state);
    }
}

void FunctionAnalysis::hold_statement(const MirStatement& stmt, BlockId b, size_t i, Words& state) {
    switch (stmt.kind) {
        case MirStatement::Assign: {
            const auto& assign = std::get<MirStatement::AssignData>(stmt.data);
            if (assign.rvalue) {
                const Words m = rvalue_mask(*assign.rvalue, b, i, state);
                write_mask(assign.place, m, state);
            }
            return;
        }
        case MirStatement::StorageLive:
        case MirStatement::StorageDead: {
            const LocalId l = std::get<MirStatement::StorageData>(stmt.data).local;
            if (l < local_cells_.size()) {
                for (uint32_t c : local_cells_[l]) {
                    std::fill(state.begin() + static_cast<std::ptrdiff_t>(c * words_),
                              state.begin() + static_cast<std::ptrdiff_t>((c + 1) * words_), 0);
                }
            }
            return;
        }
        case MirStatement::Asm: {
            // オペランドのローカルの間で値が入れ替わりうる
            const auto& operands = std::get<MirStatement::AsmData>(stmt.data).operands;
            std::vector<uint32_t> locals;
            Words m(words_, 0);
            for (const auto& op : operands) {
                if (!op.is_constant && is_local_token(op.local_id)) {
                    locals.push_back(op.local_id);
                    or_memory(op.local_id, state, m);
                }
            }
            or_locals(locals, m, state);
            return;
        }
        case MirStatement::Nop:
            return;
    }
}

void FunctionAnalysis::hold_terminator(BlockId b, const MirTerminator& term, Words& state) {
    if (term.kind != MirTerminator::Call) {
        return;
    }
    const auto& call = std::get<MirTerminator::CallData>(term.data);
    auto found = calls_.find(b);
    if (found == calls_.end() || found->second.callee.kind == CalleeKind::Skip) {
        return;
    }
    CallInfo& ci = found->second;
    // 実引数の値と、そこから辿れるメモリが持ちうる変換箇所
    auto reach_mask = [&](size_t k) {
        Words m = k < call.args.size() ? operand_mask(call.args[k].get(), state) : Words(words_, 0);
        for (uint32_t t : call_reach(b, k)) {
            or_memory(t, state, m);
        }
        return m;
    };
    Words outside(words_, 0);
    for (uint32_t t : solver_->tokens(rx_)) {
        or_memory(t, state, outside);
    }
    Words result(words_, 0);
    std::vector<std::pair<std::vector<uint32_t>, Words>> effects;
    if (ci.callee.kind == CalleeKind::Known) {
        const Summary& s = ci.callee.summary;
        for (size_t k = 0; k < call.args.size(); ++k) {
            if (s.ret_params.count(k) || s.ret_direct.count(k) || s.ret_deep.count(k)) {
                or_into(result, reach_mask(k));
            }
        }
        if (s.ret_ext) {
            or_into(result, outside);
        }
        for (const auto& [edge, span] : s.edges) {
            (void)span;
            Words m = reach_mask(edge.from);
            if (!any_bit(m)) {
                continue;
            }
            if (edge.to == kOutside || edge.to >= ci.args.size()) {
                // 関数の外のメモリへの格納は、アドレスを関数の外へ格納したローカルへ届きうる
                effects.emplace_back(solver_->tokens(rx_), std::move(m));
                continue;
            }
            const uint32_t node = edge.deep ? ci.deep[edge.to] : ci.args[edge.to];
            if (node != kNoNode) {
                effects.emplace_back(solver_->tokens(node), std::move(m));
            }
        }
        if (s.writes_ext && any_bit(outside)) {
            for (size_t k = 0; k < ci.args.size(); ++k) {
                effects.emplace_back(call_reach(b, k), outside);
            }
        }
    } else {
        for (size_t k = 0; k < call.args.size(); ++k) {
            or_into(result, reach_mask(k));
        }
        if (ci.callee.kind == CalleeKind::Unknown) {
            or_into(result, outside);
        }
        if (ci.all != kNoNode) {
            effects.emplace_back(solver_->tokens(ci.all), result);
        }
    }
    for (const auto& [tokens, mask] : effects) {
        or_locals(tokens, mask, state);
    }
    if (call.destination) {
        write_mask(*call.destination, result, state);
    }
}

// ---------- 生存（後ろ向き） ----------

void FunctionAnalysis::live_all(LocalId local, Words& live) {
    if (local >= local_cells_.size()) {
        return;
    }
    for (uint32_t c : local_cells_[local]) {
        set_bit(live, c);
    }
}

void FunctionAnalysis::live_tokens(const std::vector<uint32_t>& tokens, Words& live) {
    for (uint32_t t : tokens) {
        if (is_local_token(t)) {
            live_all(t, live);
        }
    }
}

// トークンの組に含まれるローカルの全てのセル（同じ組は使い回す。組は解き終えた解の中の、動かない配列を指す）
const FunctionAnalysis::Words& FunctionAnalysis::cells_of(const std::vector<uint32_t>& tokens) {
    if (auto it = token_cells_.find(&tokens); it != token_cells_.end()) {
        return it->second;
    }
    Words cells(live_words_, 0);
    live_tokens(tokens, cells);
    return token_cells_.emplace(&tokens, std::move(cells)).first->second;
}

// 場所の読み出し: 重なるセルを生存させる。ポインタを辿る読み出しは、指しうるローカルの全てのセルの読み出し
void FunctionAnalysis::live_read(const MirPlace& place, Words& live) {
    const PlaceInfo& info = place_info(place);
    if (!types_.carries(info.type)) {
        return;
    }
    if (info.derefs == 0) {
        if (info.is_static) {
            return;
        }
        for (uint32_t c : local_cells_[info.local]) {
            if (overlaps(info.path, cells_[c].path)) {
                set_bit(live, c);
            }
        }
        return;
    }
    if (info.pointer != kNoNode) {
        live_tokens(solver_->tokens(info.pointer), live);
    }
}

// 場所への書き込み: 全体が置き換わるセルを死なせる（ポインタを通した書き込み・動的な添字の書き込みは置き換えとみなさない）
void FunctionAnalysis::live_kill(const MirPlace& place, Words& live) {
    const PlaceInfo& info = place_info(place);
    if (info.derefs > 0 || info.is_static || info.partial) {
        return;
    }
    for (uint32_t c : local_cells_[info.local]) {
        if (is_prefix(info.path, cells_[c].path)) {
            live[c / 64] &= ~(uint64_t{1} << (c % 64));
        }
    }
}

void FunctionAnalysis::live_statement(const MirStatement& stmt, Words& live) {
    switch (stmt.kind) {
        case MirStatement::Assign: {
            const auto& assign = std::get<MirStatement::AssignData>(stmt.data);
            if (assign.place.projections.empty() && assign.place.local < drop_only_.size() &&
                drop_only_[assign.place.local]) {
                return;
            }
            live_kill(assign.place, live);
            if (assign.rvalue) {
                for_each_operand(
                    *assign.rvalue,
                    [&](const MirOperand* op) {
                        if (const MirPlace* place = operand_place(op)) {
                            live_read(*place, live);
                        }
                    },
                    [](const MirPlace&) {});
            }
            return;
        }
        case MirStatement::StorageLive:
        case MirStatement::StorageDead: {
            const LocalId l = std::get<MirStatement::StorageData>(stmt.data).local;
            if (l < local_cells_.size()) {
                for (uint32_t c : local_cells_[l]) {
                    live[c / 64] &= ~(uint64_t{1} << (c % 64));
                }
            }
            return;
        }
        case MirStatement::Asm:
            for (const auto& op : std::get<MirStatement::AsmData>(stmt.data).operands) {
                if (!op.is_constant) {
                    live_all(op.local_id, live);
                }
            }
            return;
        case MirStatement::Nop:
            return;
    }
}

void FunctionAnalysis::live_terminator(BlockId b, const MirTerminator& term, Words& live) {
    if (term.kind == MirTerminator::Call) {
        const auto& call = std::get<MirTerminator::CallData>(term.data);
        auto found = calls_.find(b);
        if (found == calls_.end() || found->second.callee.kind == CalleeKind::Skip) {
            return;
        }
        if (call.destination) {
            live_kill(*call.destination, live);
        }
        // 呼び出し先は実引数から辿れるメモリと（ランタイム関数を除き）関数の外から辿れるメモリを読みうる
        for (size_t k = 0; k < call.args.size(); ++k) {
            if (const MirPlace* place = operand_place(call.args[k].get())) {
                live_read(*place, live);
            }
            or_into(live, cells_of(call_reach(b, k)));
        }
        if (found->second.callee.kind != CalleeKind::Runtime) {
            or_into(live, cells_of(solver_->tokens(rx_)));
        }
    } else if (term.kind == MirTerminator::SwitchInt) {
        if (const MirPlace* place = operand_place(
                std::get<MirTerminator::SwitchIntData>(term.data).discriminant.get())) {
            live_read(*place, live);
        }
    } else if (term.kind == MirTerminator::Return) {
        live_all(fn_.return_local, live);
    }
}

// ---------- 判定 ----------

void FunctionAnalysis::check_loops(const std::string& target, std::vector<Diagnostic>& out) {
    if (sites_.empty()) {
        return;
    }
    const auto succ = successors();
    const auto cyclic = cyclic_blocks(succ);
    std::vector<uint32_t> loop_sites;
    for (uint32_t s = 0; s < sites_count_; ++s) {
        if (cyclic[sites_[s].block]) {
            loop_sites.push_back(s);
        }
    }
    if (loop_sites.empty()) {
        return;
    }

    // 追跡する変換箇所: ループの中の変換箇所と、その値を複製先の中に持ちうる変換箇所（そのセルは中の値も保持する）
    std::vector<char> in_loop(sites_count_, 0);
    for (uint32_t s : loop_sites) {
        in_loop[s] = 1;
    }
    std::vector<std::vector<uint32_t>> ancestors(sites_count_);
    for (uint32_t s2 = 0; s2 < sites_count_; ++s2) {
        const auto& direct = solver_->tokens(site_token(s2));
        if (std::none_of(direct.begin(), direct.end(), [&](uint32_t t) { return t < memory_; })) {
            continue;
        }
        for (uint32_t t : reach_memory(direct)) {
            if (is_site_token(t) && in_loop[t - locals_] && t - locals_ != s2) {
                ancestors[t - locals_].push_back(s2);
            }
        }
    }
    tracked_.assign(sites_count_, -1);
    int32_t tracked_count = 0;
    for (uint32_t s : loop_sites) {
        tracked_[s] = tracked_count++;
    }
    for (uint32_t s : loop_sites) {
        for (uint32_t a : ancestors[s]) {
            if (tracked_[a] < 0) {
                tracked_[a] = tracked_count++;
            }
        }
    }
    words_ = (static_cast<size_t>(tracked_count) + 63) / 64;
    fi_cache_.clear();

    // セル
    cells_.clear();
    local_cells_.assign(locals_, {});
    for (LocalId l = 0; l < locals_; ++l) {
        if (is_static_local(l)) {
            continue;
        }
        const auto& tokens = solver_->tokens(l);
        const bool relevant = std::any_of(tokens.begin(), tokens.end(), [&](uint32_t t) {
            return is_site_token(t) && tracked_[t - locals_] >= 0;
        });
        if (!relevant) {
            continue;
        }
        for (auto& path : types_.leaves(fn_.locals[l].type)) {
            local_cells_[l].push_back(static_cast<uint32_t>(cells_.size()));
            cells_.push_back(Cell{l, std::move(path)});
        }
    }
    if (cells_.empty()) {
        return;
    }
    live_words_ = (cells_.size() + 63) / 64;
    compute_drop_only();

    // 入口から辿れるブロックの逆後順
    const size_t nblocks = fn_.basic_blocks.size();
    std::vector<BlockId> post;
    std::vector<char> reachable(nblocks, 0);
    if (nblocks > 0 && fn_.basic_blocks[0]) {
        std::vector<std::pair<BlockId, size_t>> stack{{0, 0}};
        reachable[0] = 1;
        while (!stack.empty()) {
            const BlockId v = stack.back().first;
            if (stack.back().second < succ[v].size()) {
                const BlockId w = succ[v][stack.back().second++];
                if (!reachable[w]) {
                    reachable[w] = 1;
                    stack.emplace_back(w, 0);
                }
                continue;
            }
            post.push_back(v);
            stack.pop_back();
        }
    }
    const std::vector<BlockId> rpo(post.rbegin(), post.rend());

    // 保持の不動点
    const size_t state_words = cells_.size() * words_;
    flow_insensitive_hold_ = state_words * rpo.size() > kMaxHoldWords;
    std::vector<Words> hold_in(nblocks);
    if (!flow_insensitive_hold_) {
        for (BlockId b : rpo) {
            hold_in[b].assign(state_words, 0);
        }
        std::deque<BlockId> work(rpo.begin(), rpo.end());
        std::vector<char> queued(nblocks, 0);
        for (BlockId b : rpo) {
            queued[b] = 1;
        }
        while (!work.empty()) {
            const BlockId b = work.front();
            work.pop_front();
            queued[b] = 0;
            const auto& block = fn_.basic_blocks[b];
            Words state = hold_in[b];
            for (size_t i = 0; i < block->statements.size(); ++i) {
                if (block->statements[i]) {
                    hold_statement(*block->statements[i], b, i, state);
                }
            }
            if (block->terminator) {
                hold_terminator(b, *block->terminator, state);
            }
            for (BlockId s : succ[b]) {
                bool changed = false;
                for (size_t w = 0; w < state_words; ++w) {
                    const uint64_t merged = hold_in[s][w] | state[w];
                    if (merged != hold_in[s][w]) {
                        hold_in[s][w] = merged;
                        changed = true;
                    }
                }
                if (changed && !queued[s]) {
                    queued[s] = 1;
                    work.push_back(s);
                }
            }
        }
    }

    // 生存の不動点
    std::vector<Words> live_in(nblocks, Words(live_words_, 0));
    auto live_out_of = [&](BlockId b) {
        Words live(live_words_, 0);
        for (BlockId s : succ[b]) {
            or_into(live, live_in[s]);
        }
        return live;
    };
    for (bool changed = true; changed;) {
        changed = false;
        for (auto it = rpo.rbegin(); it != rpo.rend(); ++it) {
            const BlockId b = *it;
            const auto& block = fn_.basic_blocks[b];
            Words live = live_out_of(b);
            if (block->terminator) {
                live_terminator(b, *block->terminator, live);
            }
            for (size_t i = block->statements.size(); i-- > 0;) {
                if (block->statements[i]) {
                    live_statement(*block->statements[i], live);
                }
            }
            if (live != live_in[b]) {
                live_in[b] = std::move(live);
                changed = true;
            }
        }
    }

    // フロー非依存の保持は全ての変換箇所で同じため、1度だけ求める
    Words fi_hold;
    if (flow_insensitive_hold_) {
        fi_hold.assign(state_words, 0);
        for (uint32_t c = 0; c < cells_.size(); ++c) {
            const Words m = fi_mask(cells_[c].local);
            std::copy(m.begin(), m.end(),
                      fi_hold.begin() + static_cast<std::ptrdiff_t>(c * words_));
        }
    }

    // 変換箇所の直前で、その変換箇所の値を持ちうるセルが生きていればエラー
    for (uint32_t s : loop_sites) {
        const Site& site = sites_[s];
        const BlockId b = site.block;
        if (!reachable[b]) {
            continue;
        }
        const auto& block = fn_.basic_blocks[b];
        Words local_hold;
        const Words* hold = &fi_hold;
        if (!flow_insensitive_hold_) {
            local_hold = hold_in[b];
            for (size_t i = 0; i < site.index; ++i) {
                if (block->statements[i]) {
                    hold_statement(*block->statements[i], b, i, local_hold);
                }
            }
            hold = &local_hold;
        }
        Words live = live_out_of(b);
        if (block->terminator) {
            live_terminator(b, *block->terminator, live);
        }
        for (size_t i = block->statements.size(); i-- > site.index;) {
            if (block->statements[i]) {
                live_statement(*block->statements[i], live);
            }
        }
        Words wanted(words_, 0);
        set_bit(wanted, static_cast<size_t>(tracked_[s]));
        for (uint32_t a : ancestors[s]) {
            set_bit(wanted, static_cast<size_t>(tracked_[a]));
        }
        bool hazard = false;
        std::optional<LocalId> holder;
        for (uint32_t c = 0; c < cells_.size(); ++c) {
            if (!test_bit(live, c)) {
                continue;
            }
            bool held = false;
            for (size_t w = 0; w < words_; ++w) {
                held |= ((*hold)[c * words_ + w] & wanted[w]) != 0;
            }
            if (!held) {
                continue;
            }
            hazard = true;
            const LocalId l = cells_[c].local;
            if (!holder && fn_.locals[l].is_user_variable) {
                holder = l;
            }
        }
        if (!hazard ||
            !report(site.span, i18n::msgf(i18n::MsgId::MirIfacePayloadLoop, target, site.iface),
                    out)) {
            continue;
        }
        if (holder) {
            out.emplace_back(
                Severity::Note, site.span,
                i18n::msgf(i18n::MsgId::MirIfacePayloadLoopHolder, local_name(*holder)));
        }
    }
}

}  // namespace cm::mir::opt::iface
