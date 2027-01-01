#include "internal/mir/passes/validation/iface/solver.hpp"

#include <algorithm>

namespace cm::mir::opt::iface {

bool TokenSet::contains(uint32_t token) const {
    if (index_.empty()) {
        return std::find(items_.begin(), items_.end(), token) != items_.end();
    }
    return index_.count(token) > 0;
}

bool TokenSet::insert(uint32_t token) {
    if (contains(token)) {
        return false;
    }
    items_.push_back(token);
    if (!index_.empty()) {
        index_.insert(token);
    } else if (items_.size() > kIndexThreshold) {
        index_.insert(items_.begin(), items_.end());
    }
    return true;
}

Solver::Solver(uint32_t memory_count) : memory_count_(memory_count) {
    nodes_.resize(memory_count);
    parent_.resize(memory_count);
    store_target_.resize(memory_count);
    queued_.assign(memory_count, 0);
    for (uint32_t i = 0; i < memory_count; ++i) {
        parent_[i] = i;
        store_target_[i] = i;
    }
}

uint32_t Solver::add_node() {
    const auto id = static_cast<uint32_t>(nodes_.size());
    nodes_.emplace_back();
    parent_.push_back(id);
    queued_.push_back(0);
    return id;
}

void Solver::redirect_store(uint32_t token, uint32_t node) {
    store_target_[token] = node;
}

uint32_t Solver::find(uint32_t node) {
    uint32_t root = node;
    while (parent_[root] != root) {
        root = parent_[root];
    }
    while (parent_[node] != root) {
        const uint32_t next = parent_[node];
        parent_[node] = root;
        node = next;
    }
    return root;
}

const std::vector<uint32_t>& Solver::tokens(uint32_t node) {
    return nodes_[find(node)].tokens.items();
}

bool Solver::has_token(uint32_t node, uint32_t token) {
    return nodes_[find(node)].tokens.contains(token);
}

void Solver::enqueue(uint32_t node) {
    if (!queued_[node]) {
        queued_[node] = 1;
        worklist_.push_back(node);
    }
}

void Solver::add_tokens(uint32_t node, const std::vector<uint32_t>& tokens) {
    node = find(node);
    Node& n = nodes_[node];
    bool added = false;
    for (uint32_t t : tokens) {
        if (n.tokens.insert(t)) {
            n.pending.push_back(t);
            added = true;
        }
    }
    if (added) {
        enqueue(node);
    }
}

void Solver::add_token(uint32_t node, uint32_t token) {
    add_tokens(node, {token});
}

std::vector<uint32_t> Solver::memory_tokens(uint32_t node) const {
    std::vector<uint32_t> out;
    for (uint32_t t : nodes_[node].tokens.items()) {
        if (t < memory_count_) {
            out.push_back(t);
        }
    }
    return out;
}

void Solver::add_edge(uint32_t from, uint32_t to) {
    from = find(from);
    to = find(to);
    if (from == to) {
        return;
    }
    const uint64_t key = (static_cast<uint64_t>(from) << 32) | to;
    if (!edges_.insert(key).second) {
        return;
    }
    nodes_[from].succ.push_back(to);
    if (!nodes_[from].tokens.empty()) {
        add_tokens(to, nodes_[from].tokens.items());
    }
}

void Solver::add_load(uint32_t pointer, uint32_t dst) {
    pointer = find(pointer);
    nodes_[pointer].loads.push_back(dst);
    for (uint32_t t : memory_tokens(pointer)) {
        add_edge(t, dst);
    }
}

void Solver::add_store(uint32_t pointer, uint32_t src) {
    pointer = find(pointer);
    nodes_[pointer].stores.push_back(src);
    for (uint32_t t : memory_tokens(pointer)) {
        add_edge(src, store_target_[t]);
    }
}

void Solver::add_closure(uint32_t node) {
    node = find(node);
    if (nodes_[node].closure) {
        return;
    }
    nodes_[node].closure = true;
    for (uint32_t t : memory_tokens(node)) {
        add_edge(t, node);
    }
}

void Solver::add_unify(uint32_t node) {
    node = find(node);
    if (nodes_[node].unify) {
        return;
    }
    nodes_[node].unify = true;
    for (uint32_t t : memory_tokens(node)) {
        unify_queue_.emplace_back(node, t);
    }
}

void Solver::unify_with(uint32_t node, uint32_t token) {
    node = find(node);
    if (store_target_[token] != token) {
        // 内容を共有する関数の外のメモリは、内容を読むだけにする
        add_edge(token, node);
        return;
    }
    const uint32_t other = find(token);
    if (other != node) {
        merge(node, other);
    }
}

void Solver::merge(uint32_t keep, uint32_t absorb) {
    parent_[absorb] = keep;
    Node o = std::move(nodes_[absorb]);
    nodes_[absorb] = Node{};
    // keepの制約を、absorbだけが持っていたトークンへ伝える（保留に入る）
    add_tokens(keep, o.tokens.items());
    // absorbの制約を、keepの全てのトークンへ伝える（登録し直す）
    for (uint32_t s : o.succ) {
        add_edge(keep, s);
    }
    for (uint32_t d : o.loads) {
        add_load(keep, d);
    }
    for (uint32_t s : o.stores) {
        add_store(keep, s);
    }
    if (o.closure) {
        add_closure(keep);
    }
    if (o.unify) {
        add_unify(keep);
    }
}

void Solver::process(uint32_t node) {
    if (find(node) != node) {
        return;  // 併合済み（保留していたトークンは併合先へ伝わっている）
    }
    std::vector<uint32_t> delta;
    delta.swap(nodes_[node].pending);
    if (delta.empty()) {
        return;
    }
    for (uint32_t t : delta) {
        if (t >= memory_count_) {
            continue;
        }
        for (size_t j = 0; j < nodes_[node].loads.size(); ++j) {
            add_edge(t, nodes_[node].loads[j]);
        }
        for (size_t j = 0; j < nodes_[node].stores.size(); ++j) {
            add_edge(nodes_[node].stores[j], store_target_[t]);
        }
        if (nodes_[node].closure) {
            add_edge(t, node);
        }
        if (nodes_[node].unify) {
            unify_queue_.emplace_back(node, t);
        }
    }
    for (size_t j = 0; j < nodes_[node].succ.size(); ++j) {
        add_tokens(nodes_[node].succ[j], delta);
    }
}

void Solver::solve() {
    while (true) {
        if (!unify_queue_.empty()) {
            const auto [node, token] = unify_queue_.back();
            unify_queue_.pop_back();
            unify_with(node, token);
            continue;
        }
        if (worklist_.empty()) {
            break;
        }
        const uint32_t node = worklist_.front();
        worklist_.pop_front();
        queued_[node] = 0;
        process(node);
    }
}

}  // namespace cm::mir::opt::iface
