#pragma once

#include <cstddef>
#include <cstdint>
#include <deque>
#include <unordered_set>
#include <utility>
#include <vector>

namespace cm::mir::opt::iface {

constexpr uint32_t kNoNode = UINT32_MAX;

// 小さいうちは配列の線形探索、大きくなったらハッシュの索引で所属を判定する集合（挿入順を保つ）
class TokenSet {
   public:
    bool contains(uint32_t token) const;
    // 新たに加えたときだけtrueを返す
    bool insert(uint32_t token);
    const std::vector<uint32_t>& items() const { return items_; }
    bool empty() const { return items_.empty(); }
    size_t size() const { return items_.size(); }

   private:
    static constexpr size_t kIndexThreshold = 16;
    std::vector<uint32_t> items_;
    std::unordered_set<uint32_t> index_;
};

// ============================================================
// 指し先の解析（フロー非依存・包含制約）
// ============================================================
// ノードはトークンの集合を持ち、制約に従ってトークンを不動点まで伝える（差分だけを伝える）。
// トークン [0, memory_count) はメモリを表し、同じ番号のノードがそのメモリの内容を表す。それ以外のトークン（引数の由来など）は値の印としてだけ伝わる。
// 制約の種類
// - add_edge(a, b): bはaのトークンを全て含む
// - add_load(p, d): pが指しうる全てのメモリの内容をdが含む
// - add_store(p, s): pが指しうる全てのメモリの内容がsを含む（redirect_storeしたメモリは付け替え先のノードへ）
// - add_closure(n): nが指しうる全てのメモリの内容をn自身が含む（ポインタで辿れる全て）
// - add_unify(n): nが指しうる全てのメモリの内容をnと同じにする（併合する。redirect_storeしたメモリは内容を読むだけ）
class Solver {
   public:
    explicit Solver(uint32_t memory_count);

    uint32_t add_node();
    // tokenのメモリへの格納を、内容のノードの代わりにnodeへ付け替える（内容を共有する関数の外のメモリ）
    void redirect_store(uint32_t token, uint32_t node);
    void add_token(uint32_t node, uint32_t token);
    void add_edge(uint32_t from, uint32_t to);
    void add_load(uint32_t pointer, uint32_t dst);
    void add_store(uint32_t pointer, uint32_t src);
    void add_closure(uint32_t node);
    void add_unify(uint32_t node);
    // 不動点まで伝える（制約を足したあとに再び呼んでよい）
    void solve();

    uint32_t find(uint32_t node);
    const std::vector<uint32_t>& tokens(uint32_t node);
    bool has_token(uint32_t node, uint32_t token);
    bool is_memory(uint32_t token) const { return token < memory_count_; }
    uint32_t memory_count() const { return memory_count_; }
    size_t node_count() const { return nodes_.size(); }

   private:
    struct Node {
        TokenSet tokens;
        std::vector<uint32_t> pending;  // まだ制約へ伝えていないトークン
        std::vector<uint32_t> succ;
        std::vector<uint32_t> loads;
        std::vector<uint32_t> stores;
        bool closure = false;
        bool unify = false;
    };

    void add_tokens(uint32_t node, const std::vector<uint32_t>& tokens);
    std::vector<uint32_t> memory_tokens(uint32_t node) const;
    void unify_with(uint32_t node, uint32_t token);
    void merge(uint32_t keep, uint32_t absorb);
    void process(uint32_t node);
    void enqueue(uint32_t node);

    uint32_t memory_count_;
    std::vector<Node> nodes_;
    std::vector<uint32_t> parent_;
    std::vector<uint32_t> store_target_;
    std::vector<char> queued_;
    std::deque<uint32_t> worklist_;
    std::vector<std::pair<uint32_t, uint32_t>> unify_queue_;
    std::unordered_set<uint64_t> edges_;
};

}  // namespace cm::mir::opt::iface
