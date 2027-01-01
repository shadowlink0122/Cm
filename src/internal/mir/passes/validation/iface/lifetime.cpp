// ============================================================
// ヒープの無い出力先での、インターフェース値のペイロードの寿命検査
// ============================================================
// 解析は次の3段で行う（関数ごとの解析は analysis.cpp と loop.cpp）
// 1. 指し先の解析（フロー非依存・包含制約）: ローカル・変換箇所の複製先・関数の外のメモリ・引数の指す先をメモリとし、各値が指しうるメモリと由来する引数を求める
// 2. 関数の要約（呼び出しグラフの強連結成分ごとに、呼び出される側から順に求める）: 戻り値が辿りうる引数・引数から辿れる値をどこへ格納するか・関数の外のメモリとのやりとり
// 3. 検査: return・関数の外や引数の指す先への格納・呼び出しによる格納を、値が変換箇所の複製先を指しうるかで判定する。ループの中の変換箇所は、前の周回の値を持つセルがまだ使われうるかをフロー依存の解析で判定する
// 呼び出し元を全て列挙できない関数（vtableに載る関数・アドレスを取る関数）は、引数の値を関数の外へ格納することをその関数の中で拒否する。
// それ以外の関数（exportする関数を含む）の引数は、プログラムの中の呼び出しの位置で実引数ごとに判定する（プログラムの外から渡される値の記憶域は、渡す側が責任を持つ）

#include "internal/mir/passes/validation/iface/lifetime.hpp"

#include "internal/mir/passes/validation/iface/analysis.hpp"
#include "internal/mir/passes/validation/iface/scc.hpp"
#include "internal/mir/passes/validation/iface/types.hpp"

#include <algorithm>
#include <memory>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace cm::mir::opt {

namespace {

// 強連結成分の中で要約を求め直す回数の上限（超えたら、要約を安全側の最大のものにする）
constexpr int kMaxSummaryRounds = 64;

bool has_body(const MirFunction& fn) {
    return !fn.is_extern && !fn.basic_blocks.empty();
}

// 関数のスタックフレームへ複製する変換（検査の対象）がプログラムにあるか
bool has_stack_conversion(const MirProgram& program) {
    for (const auto& fn : program.functions) {
        if (!fn) {
            continue;
        }
        for (const auto& block : fn->basic_blocks) {
            if (!block) {
                continue;
            }
            for (const auto& stmt : block->statements) {
                if (!stmt || stmt->kind != MirStatement::Assign) {
                    continue;
                }
                const auto& assign = std::get<MirStatement::AssignData>(stmt->data);
                if (!assign.rvalue || assign.rvalue->kind != MirRvalue::Cast) {
                    continue;
                }
                const auto& cast = std::get<MirRvalue::CastData>(assign.rvalue->data);
                if (!cast.iface_concrete.empty() && !cast.iface_from_pointer && cast.iface_boxed &&
                    !cast.iface_static) {
                    return true;
                }
            }
        }
    }
    return false;
}

// 関数の参照（呼び出し先の位置以外）を集める
void collect_function_ref(const MirOperand* op, std::unordered_set<std::string>& out) {
    if (op && op->kind == MirOperand::FunctionRef) {
        if (const auto* name = std::get_if<std::string>(&op->data)) {
            out.insert(*name);
        }
    }
}

// アドレスを取る関数（関数ポインタとして値になる関数）
std::unordered_set<std::string> address_taken_functions(const MirProgram& program) {
    std::unordered_set<std::string> out;
    for (const auto& fn : program.functions) {
        if (!fn) {
            continue;
        }
        for (const auto& block : fn->basic_blocks) {
            if (!block) {
                continue;
            }
            for (const auto& stmt : block->statements) {
                if (!stmt || stmt->kind != MirStatement::Assign) {
                    continue;
                }
                const auto& assign = std::get<MirStatement::AssignData>(stmt->data);
                if (!assign.rvalue) {
                    continue;
                }
                const MirRvalue& rv = *assign.rvalue;
                switch (rv.kind) {
                    case MirRvalue::Use:
                        collect_function_ref(std::get<MirRvalue::UseData>(rv.data).operand.get(),
                                             out);
                        break;
                    case MirRvalue::BinaryOp: {
                        const auto& d = std::get<MirRvalue::BinaryOpData>(rv.data);
                        collect_function_ref(d.lhs.get(), out);
                        collect_function_ref(d.rhs.get(), out);
                        break;
                    }
                    case MirRvalue::UnaryOp:
                        collect_function_ref(
                            std::get<MirRvalue::UnaryOpData>(rv.data).operand.get(), out);
                        break;
                    case MirRvalue::Aggregate:
                        for (const auto& op :
                             std::get<MirRvalue::AggregateData>(rv.data).operands) {
                            collect_function_ref(op.get(), out);
                        }
                        break;
                    case MirRvalue::Cast:
                        collect_function_ref(std::get<MirRvalue::CastData>(rv.data).operand.get(),
                                             out);
                        break;
                    case MirRvalue::FormatConvert:
                        collect_function_ref(
                            std::get<MirRvalue::FormatConvertData>(rv.data).operand.get(), out);
                        break;
                    case MirRvalue::Ref:
                        break;
                }
            }
            if (block->terminator && block->terminator->kind == MirTerminator::Call) {
                const auto& call = std::get<MirTerminator::CallData>(block->terminator->data);
                for (const auto& arg : call.args) {
                    collect_function_ref(arg.get(), out);
                }
            }
        }
    }
    return out;
}

void sort_unique(std::vector<std::string>& names) {
    std::sort(names.begin(), names.end());
    names.erase(std::unique(names.begin(), names.end()), names.end());
}

// 安全側の最大の要約（全ての引数を返しうり、全ての引数の値を関数の外と全ての引数の指す先へ格納しうる）
iface::Summary top_summary(const MirFunction& fn, bool judged) {
    iface::Summary s;
    const size_t n = fn.arg_locals.size();
    for (size_t k = 0; k < n; ++k) {
        s.ret_params.insert(k);
        s.ret_direct.insert(k);
        s.ret_deep.insert(k);
        s.edges.emplace(iface::Edge{k, iface::kOutside, false, true, judged}, Span{});
        s.ext_copies.emplace(std::make_pair(k, false), Span{});
        s.ext_copies.emplace(std::make_pair(k, true), Span{});
        for (size_t j = 0; j < n; ++j) {
            s.edges.emplace(iface::Edge{k, j, false, true, judged}, Span{});
            s.edges.emplace(iface::Edge{k, j, true, true, judged}, Span{});
        }
    }
    s.ret_ext = true;
    s.writes_ext = true;
    s.ext_escape = Span{};
    return s;
}

}  // namespace

std::vector<Diagnostic> check_iface_payload_lifetime(const MirProgram& program,
                                                     const std::string& target) {
    std::vector<Diagnostic> out;
    // 関数のスタックフレームへ複製する変換が無ければ、寿命を超えうる値も無い
    if (!has_stack_conversion(program)) {
        return out;
    }
    iface::IfaceTypes types(program);
    iface::ProgramContext ctx(program, types);

    std::vector<const MirFunction*> functions;
    std::unordered_map<std::string, uint32_t> index_of;
    for (const auto& fn : program.functions) {
        if (fn && has_body(*fn) &&
            index_of.emplace(fn->name, static_cast<uint32_t>(functions.size())).second) {
            functions.push_back(fn.get());
            ctx.bodies.emplace(fn->name, fn.get());
        }
    }
    for (const auto& vt : program.vtables) {
        if (!vt) {
            continue;
        }
        for (const auto& entry : vt->entries) {
            ctx.indirect.insert(entry.impl_function_name);
            ctx.impls[{vt->interface_name, entry.method_name}].push_back(entry.impl_function_name);
            ctx.impls_by_method[entry.method_name].push_back(entry.impl_function_name);
        }
    }
    for (auto& [key, names] : ctx.impls) {
        (void)key;
        sort_unique(names);
    }
    for (auto& [key, names] : ctx.impls_by_method) {
        (void)key;
        sort_unique(names);
    }
    for (const auto& name : address_taken_functions(program)) {
        ctx.indirect.insert(name);
        ctx.address_taken.push_back(name);
    }
    sort_unique(ctx.address_taken);

    // 呼び出しグラフ（インターフェース・関数ポインタを通した呼び出しは、呼び出しうる全ての関数への辺）
    std::vector<std::vector<uint32_t>> graph(functions.size());
    for (uint32_t i = 0; i < functions.size(); ++i) {
        for (const auto& block : functions[i]->basic_blocks) {
            if (!block || !block->terminator || block->terminator->kind != MirTerminator::Call) {
                continue;
            }
            const auto& call = std::get<MirTerminator::CallData>(block->terminator->data);
            for (const auto& name : iface::callee_names(ctx, call)) {
                if (auto it = index_of.find(name); it != index_of.end()) {
                    graph[i].push_back(it->second);
                }
            }
        }
    }
    for (const auto* fn : functions) {
        ctx.summaries.emplace(fn->name, iface::Summary{});
    }

    // 呼び出される側の成分から順に要約を求め、要約が確定した成分の関数を検査する（診断は関数の順に並べ直す）
    std::vector<std::vector<Diagnostic>> per_function(functions.size());
    for (const auto& component : iface::strongly_connected(graph)) {
        bool recursive = component.size() > 1;
        for (uint32_t i : component) {
            recursive |= std::find(graph[i].begin(), graph[i].end(), i) != graph[i].end();
        }
        std::vector<std::unique_ptr<iface::FunctionAnalysis>> analyses;
        for (int round = 0;; ++round) {
            analyses.clear();
            bool changed = false;
            for (uint32_t i : component) {
                auto analysis = std::make_unique<iface::FunctionAnalysis>(*functions[i], ctx);
                changed |= ctx.summaries[functions[i]->name].merge(analysis->summarize());
                analyses.push_back(std::move(analysis));
            }
            if (!recursive || !changed) {
                break;
            }
            if (round + 1 >= kMaxSummaryRounds) {
                // 収束しない極端な入力では、成分の全ての関数の要約を安全側の最大のものにする
                for (uint32_t i : component) {
                    ctx.summaries[functions[i]->name] =
                        top_summary(*functions[i], ctx.indirect.count(functions[i]->name) == 0);
                }
                analyses.clear();
                for (uint32_t i : component) {
                    analyses.push_back(
                        std::make_unique<iface::FunctionAnalysis>(*functions[i], ctx));
                }
                break;
            }
        }
        for (size_t j = 0; j < component.size(); ++j) {
            analyses[j]->check(target, per_function[component[j]]);
        }
    }
    for (auto& diagnostics : per_function) {
        for (auto& d : diagnostics) {
            out.push_back(std::move(d));
        }
    }
    return out;
}

}  // namespace cm::mir::opt
