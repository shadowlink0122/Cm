#pragma once

#include "internal/base/diag/diagnostics.hpp"
#include "internal/mir/nodes.hpp"
#include "internal/mir/passes/validation/iface/solver.hpp"
#include "internal/mir/passes/validation/iface/summary.hpp"
#include "internal/mir/passes/validation/iface/types.hpp"

#include <map>
#include <memory>
#include <optional>
#include <set>
#include <string>
#include <tuple>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace cm::mir::opt::iface {

// ============================================================
// プログラム全体の情報
// ============================================================
struct ProgramContext {
    ProgramContext(const MirProgram& p, const IfaceTypes& t) : program(p), types(t) {}

    const MirProgram& program;
    const IfaceTypes& types;
    std::unordered_map<std::string, const MirFunction*> bodies;  // 本体を持つ関数
    // 呼び出し元を全て列挙できない関数（vtableに載る関数・アドレスを取る関数）。引数の値の格納をその関数の中で判定する
    std::unordered_set<std::string> indirect;
    // (インターフェース, メソッド) → 実装の関数
    std::map<std::pair<std::string, std::string>, std::vector<std::string>> impls;
    // メソッド → 実装の関数（インターフェース名の分からない仮想呼び出し用）
    std::map<std::string, std::vector<std::string>> impls_by_method;
    // アドレスを取る関数（関数ポインタを通した呼び出し先の候補）
    std::vector<std::string> address_taken;
    Summaries summaries;
};

// 呼び出し先の種類
enum class CalleeKind {
    Skip,  // 検査に関わらない呼び出し（ヒープの無い出力先でペイロードに触れない破棄）
    Known,    // 本体を持つ関数（要約を使う）
    Runtime,  // 本体の無いランタイム関数（実引数から辿れるメモリの中だけで値を読み書きする）
    Unknown,  // 本体の無い外部関数・解決できない間接呼び出し
};

struct Callee {
    CalleeKind kind = CalleeKind::Unknown;
    Summary summary;  // Knownのとき、呼び出しうる関数の要約を合わせたもの
};

// 呼び出しうる関数の名前（Knownのときだけ空でない）と種類
Callee resolve_callee(const ProgramContext& ctx, const MirTerminator::CallData& call);

// 呼び出しうる本体を持つ関数の名前（呼び出しグラフ用）
std::vector<std::string> callee_names(const ProgramContext& ctx,
                                      const MirTerminator::CallData& call);

// ============================================================
// 関数ごとの解析
// ============================================================
// 1. 指し先の解析（フロー非依存）: ローカル・変換箇所の複製先・関数の外のメモリ・引数の指す先をメモリとし、各値が指しうるメモリと引数の由来を求める
// 2. 判定（フロー非依存）: return・関数の外や引数の指す先への格納・呼び出しによる格納を、値が変換箇所の複製先を指しうるかで判定し、関数の要約を作る
// 3. ループの判定（フロー依存）: ループの中の変換箇所で、前の周回の値を持つセルがまだ使われうるかを、保持（前向き）と生存（後ろ向き）のデータフロー解析で判定する
class FunctionAnalysis {
   public:
    FunctionAnalysis(const MirFunction& fn, const ProgramContext& ctx);

    // 呼び出し元で使う要約
    Summary summarize();

    // 検査する（エラーと注記をoutへ加える）
    void check(const std::string& target, std::vector<Diagnostic>& out);

   private:
    // 値からインターフェースへの変換箇所（関数のスタックフレームへ複製するもの）
    struct Site {
        BlockId block;
        size_t index;
        Span span;
        std::string iface;
    };

    // 場所の形（暗黙の参照外し（ポインタ・スライスへの添字、ポインタのフィールド）を含めて正規化したもの）
    struct PlaceInfo {
        LocalId local = 0;
        bool is_static = false;  // 静的な記憶域（グローバル変数・static変数）を起点とする
        size_t derefs = 0;           // 辿るポインタの数
        Path path;                   // 最初の参照外しより前の経路
        bool partial = false;        // 経路が動的な添字で打ち切られた
        hir::TypePtr type;           // 場所の型
        uint32_t base = kNoNode;     // 起点の内容のノード
        uint32_t pointer = kNoNode;  // 最後に辿るポインタの値のノード（derefs > 0）
        uint32_t read = kNoNode;     // 読み出した値のノード
    };

    // 呼び出しの情報
    struct CallInfo {
        Callee callee;
        std::vector<uint32_t> args;  // 実引数の値のノード
        std::vector<uint32_t> reach;  // 実引数から辿れる全てのノード（必要なものだけ作る）
        std::vector<uint32_t> deep;  // 実引数の指す先に格納されたポインタから辿れるメモリのノード
        uint32_t all = kNoNode;  // 外部関数・ランタイム関数が読み書きしうる全て
        uint32_t result = kNoNode;  // 戻り値のノード
    };

    // 格納先の分類
    struct Dest {
        bool ret = false;
        std::optional<LocalId> global;  // 静的な記憶域の変数への直接の格納
        bool outside = false;           // 関数の外のメモリ
        std::set<size_t> params;        // 引数の指す先
        std::set<size_t> deep;  // 引数の指す先に格納されたポインタから辿れるメモリ
        bool nonlocal() const { return outside || !params.empty() || !deep.empty(); }
    };

    // 値の性質
    struct ValueFacts {
        std::vector<uint32_t> sites;  // 指しうる変換箇所の複製先（番号の昇順）
        std::set<size_t> params;      // 由来しうる引数
        bool ext = false;  // 関数の外のメモリから来た値・そこを指すポインタを含みうる
    };

    enum class StoreKind { Plain, Static };

    // ---------- トークン ----------
    uint32_t site_token(uint32_t s) const { return locals_ + s; }
    uint32_t x_token() const { return locals_ + sites_count_; }
    uint32_t p_token(size_t k) const { return x_token() + 1 + 2 * static_cast<uint32_t>(k); }
    uint32_t d_token(size_t k) const { return x_token() + 2 + 2 * static_cast<uint32_t>(k); }
    uint32_t pi_token(size_t k) const { return memory_ + static_cast<uint32_t>(k); }
    bool is_local_token(uint32_t t) const { return t < locals_; }
    bool is_site_token(uint32_t t) const { return t >= locals_ && t < x_token(); }
    bool is_param_memory_token(uint32_t t) const { return t > x_token() && t < memory_; }

    // ---------- 前処理 ----------
    void collect_sites();
    void compute_constant_indices();
    std::optional<uint32_t> constant_index(LocalId local) const;
    std::optional<uint32_t> site_at(BlockId b, size_t i) const;
    bool is_static_local(LocalId l) const;

    // ---------- 制約の構築 ----------
    void build();
    PlaceInfo& place_info(const MirPlace& place);
    uint32_t read_node(const MirPlace& place);
    uint32_t operand_node(const MirOperand* op);
    uint32_t address_node(const MirPlace& place);
    uint32_t value_node(const MirRvalue& rv, BlockId b, size_t i);
    uint32_t cast_node(const MirRvalue::CastData& cast, BlockId b, size_t i);
    uint32_t join(uint32_t a, uint32_t b);
    void write(const PlaceInfo& info, uint32_t value);
    void build_asm(const MirStatement::AsmData& data);
    void build_call(BlockId b, const MirTerminator::CallData& call);
    uint32_t reach_node(CallInfo& ci, size_t k);
    uint32_t deep_node(CallInfo& ci, size_t k);
    hir::TypePtr operand_type(const MirOperand* op);

    // ---------- 判定 ----------
    void judge(bool emit, const std::string* target, std::vector<Diagnostic>* out);
    void judge_store(const Dest& dest, uint32_t value, bool carrying, Span span, StoreKind kind,
                     bool emit, const std::string* target, std::vector<Diagnostic>* out);
    void judge_call(BlockId b, const MirTerminator::CallData& call, Span span, bool emit,
                    const std::string* target, std::vector<Diagnostic>* out);
    void record(const Dest& dest, const ValueFacts& facts, bool judged, bool carrying, Span span);
    // 呼び出し先が関数の外のメモリから読んだインターフェース値を関数の外へ写しうる呼び出しを判定する（store_spanは呼び出し先の格納の位置）
    void judge_ext_escape(Span span, Span store_span, bool emit, const std::string* target,
                          std::vector<Diagnostic>* out);
    Dest dest_of(const PlaceInfo& info);
    void classify_targets(uint32_t node, Dest& dest);
    ValueFacts facts(uint32_t node);
    void add_origin_note(const ValueFacts& facts, Span span, std::vector<Diagnostic>& out) const;
    bool report(Span span, std::string message, std::vector<Diagnostic>& out);
    std::string local_name(LocalId l) const;

    // ---------- ループの判定（loop.cpp） ----------
    using Words = std::vector<uint64_t>;

    struct Cell {
        LocalId local;
        Path path;
    };

    void check_loops(const std::string& target, std::vector<Diagnostic>& out);
    std::vector<std::vector<BlockId>> successors() const;
    std::vector<char> cyclic_blocks(const std::vector<std::vector<BlockId>>& succ) const;
    void build_memory_components();
    const std::vector<uint32_t>& reach_memory(const std::vector<uint32_t>& start);
    const std::vector<uint32_t>& call_reach(BlockId b, size_t k);
    void compute_drop_only();

    // 保持（前向き）: セルごとに、追跡する変換箇所の値を持ちうるかのビット列
    Words fi_mask(uint32_t node);
    void or_memory(uint32_t token, const Words& state, Words& mask);
    Words read_mask(const MirPlace& place, const Words& state);
    Words operand_mask(const MirOperand* op, const Words& state);
    Words rvalue_mask(const MirRvalue& rv, BlockId b, size_t i, const Words& state);
    void write_mask(const MirPlace& place, const Words& mask, Words& state);
    void or_locals(const std::vector<uint32_t>& tokens, const Words& mask, Words& state);
    void hold_statement(const MirStatement& stmt, BlockId b, size_t i, Words& state);
    void hold_terminator(BlockId b, const MirTerminator& term, Words& state);

    // 生存（後ろ向き）: セルごとのビット
    void live_read(const MirPlace& place, Words& live);
    void live_kill(const MirPlace& place, Words& live);
    void live_all(LocalId local, Words& live);
    void live_tokens(const std::vector<uint32_t>& tokens, Words& live);
    const Words& cells_of(const std::vector<uint32_t>& tokens);
    void live_statement(const MirStatement& stmt, Words& live);
    void live_terminator(BlockId b, const MirTerminator& term, Words& live);

    // ---------- 状態 ----------
    const MirFunction& fn_;
    const ProgramContext& ctx_;
    const IfaceTypes& types_;
    const bool callers_known_;

    uint32_t locals_ = 0;
    uint32_t sites_count_ = 0;
    uint32_t params_ = 0;
    uint32_t memory_ = 0;

    std::unique_ptr<Solver> solver_;
    uint32_t nl_ =
        kNoNode;  // 関数の外のメモリ（グローバル変数・引数の指す先）へこの関数が格納した値
    uint32_t rx_ = kNoNode;     // 関数の外のメモリから辿れる全て
    uint32_t exp_ = kNoNode;    // 整数へ変換したポインタの値
    uint32_t xaddr_ = kNoNode;  // 関数の外のメモリを指す値

    std::vector<Site> sites_;
    std::map<std::pair<BlockId, size_t>, uint32_t> site_index_;
    std::unordered_map<LocalId, int64_t> constant_candidates_;
    std::unordered_map<const MirPlace*, PlaceInfo> places_;
    std::vector<uint32_t> site_value_;
    std::vector<uint32_t> local_addr_;
    std::vector<std::vector<uint32_t>> values_;  // ブロック・文ごとの代入する値のノード
    std::map<std::pair<BlockId, size_t>, uint32_t> static_operands_;  // 静的領域へ複製する変換の値
    std::unordered_map<BlockId, CallInfo> calls_;

    Summary summary_;
    std::set<std::tuple<uint32_t, uint32_t, std::string>> reported_;

    // ループの判定の状態
    std::vector<Cell> cells_;
    std::vector<std::vector<uint32_t>> local_cells_;
    std::vector<int32_t> tracked_;  // 変換箇所 → 追跡するビットの番号（追跡しないものは-1）
    size_t words_ = 0;       // 保持のビット列の語数（セルごと）
    size_t live_words_ = 0;  // 生存のビット列の語数
    bool flow_insensitive_hold_ = false;
    std::vector<bool> drop_only_;
    // メモリの間の辺（内容のポインタが指すメモリ）の強連結成分（到達の計算を成分の組ごとに使い回す）
    bool memory_components_built_ = false;
    std::vector<uint32_t> memory_component_;
    std::vector<std::vector<uint32_t>> component_members_;
    std::vector<std::vector<uint32_t>> component_succ_;
    std::map<std::vector<uint32_t>, std::vector<uint32_t>> reach_cache_;
    std::map<std::pair<BlockId, size_t>, const std::vector<uint32_t>*> call_reach_;
    std::unordered_map<const std::vector<uint32_t>*, Words> token_cells_;
    std::unordered_map<uint32_t, Words> fi_cache_;
};

}  // namespace cm::mir::opt::iface
