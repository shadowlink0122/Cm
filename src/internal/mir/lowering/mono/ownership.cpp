// 単相化 - 総称パラメータ（T）の値渡し引数のcallee所有破棄
// 非総称関数はdtor持ちの値渡しパラメータをcallee退出時に破棄する（move引数のcallee所有モデル）。
// 総称パラメータはlowering時点でdtorの有無が確定しないため、型が確定した特殊化ごとに次の条件を全て満たす引数だけ、各returnの直前へ破棄呼び出しを挿入する。
//   1. 特殊化の全呼び出しサイトが、その引数へ所有権を移す一時（move式の値・非総称関数の値戻り）を渡している（moveなしの暗黙コピーは呼び出し元も破棄するため、callee側で破棄すると二重破棄になる）
//   2. 特殊化が関数値として参照されていない（関数ポインタ・vtable経由の未知の呼び出し元がない）
//   3. 本体がパラメータの値を使っていない（総称本体のレシーバ呼び出し等はパラメータのコピーに対して行われ、変更後の資源を元のパラメータが指さないことがあるため、別名へのコピー以外の使用は全て対象外）
// 条件を満たさない引数は従来どおり破棄しない（二重破棄・解放済み資源の破棄を避け、安全側に倒す）
// ラムダのキャプチャ由来のパラメータは外側の変数の借用で所有者は外側のスコープのため、loweringのcallee所有登録（lower_function）と同じく条件に依らず対象外にする（破棄するとクロージャ呼び出しごとに生存中の資源のdtorが走る）

#include "internal/base/debug.hpp"
#include "internal/mir/lowering/mono/monomorphization.hpp"
#include "internal/mir/lowering/mono/utils.hpp"
#include "internal/syntax/ast/typekey.hpp"

#include <algorithm>
#include <map>
#include <memory>
#include <optional>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace cm::mir {

namespace {

// モジュール修飾（a::b::f）を除いた関数名
std::string simple_function_name(const std::string& name) {
    auto pos = name.rfind("::");
    return pos == std::string::npos ? name : name.substr(pos + 2);
}

// 総称関数の型パラメータ名（総称関数はgeneric_params、総称implのメソッドは総称シンボル名の<...>部）
std::vector<std::string> generic_param_names(const std::string& generic_name,
                                             const hir::HirFunction& hir_func) {
    std::vector<std::string> names;
    if (!hir_func.generic_params.empty()) {
        for (const auto& gp : hir_func.generic_params) {
            names.push_back(gp.name);
        }
        return names;
    }
    auto open = generic_name.find('<');
    auto close = generic_name.find('>');
    if (open != std::string::npos && close != std::string::npos && close > open) {
        names = split_type_args(generic_name.substr(open + 1, close - open - 1));
    }
    return names;
}

// パラメータ型が型パラメータそのもの（T。T*やVector<T>ではない値渡し）か
bool is_bare_type_param(const hir::TypePtr& type, const std::vector<std::string>& names) {
    if (!type || !type->type_args.empty() ||
        (type->kind != hir::TypeKind::Struct && type->kind != hir::TypeKind::Generic)) {
        return false;
    }
    return std::find(names.begin(), names.end(), type->name) != names.end();
}

// オペランドが参照するplace（Copy/Move）。定数・関数参照はnullptr
const MirPlace* operand_place(const MirOperandPtr& op) {
    if (!op || (op->kind != MirOperand::Copy && op->kind != MirOperand::Move)) {
        return nullptr;
    }
    return std::get_if<MirPlace>(&op->data);
}

// 呼び出しの引数が所有権を移す一時（loweringが印を付けたローカルの丸ごとのコピー）か
bool is_transfer_operand(const MirFunction& caller, const MirOperandPtr& op) {
    const MirPlace* place = operand_place(op);
    return place && place->projections.empty() && place->local < caller.locals.size() &&
           caller.locals[place->local].transfers_ownership;
}

// Rvalueが読むオペランドを列挙する（Refのplaceは含まない）
template <typename F>
void for_each_rvalue_operand(const MirRvalue& rv, F&& f) {
    switch (rv.kind) {
        case MirRvalue::Use:
            f(std::get<MirRvalue::UseData>(rv.data).operand);
            break;
        case MirRvalue::BinaryOp: {
            const auto& bin = std::get<MirRvalue::BinaryOpData>(rv.data);
            f(bin.lhs);
            f(bin.rhs);
            break;
        }
        case MirRvalue::UnaryOp:
            f(std::get<MirRvalue::UnaryOpData>(rv.data).operand);
            break;
        case MirRvalue::Aggregate:
            for (const auto& op : std::get<MirRvalue::AggregateData>(rv.data).operands) {
                f(op);
            }
            break;
        case MirRvalue::Cast:
            f(std::get<MirRvalue::CastData>(rv.data).operand);
            break;
        case MirRvalue::FormatConvert:
            f(std::get<MirRvalue::FormatConvertData>(rv.data).operand);
            break;
        case MirRvalue::Ref:
            break;
    }
}

// オペランドが関数値（FunctionRef）なら単純名を集合へ追加する
void collect_function_value(const MirOperandPtr& op, std::unordered_set<std::string>& out) {
    if (op && op->kind == MirOperand::FunctionRef) {
        out.insert(simple_function_name(std::get<std::string>(op->data)));
    }
}

// パラメータ（とその別名）の値が本体で使われているか。
// 別名はパラメータまたは別名の投影なしコピーで定義されたローカルで、別名同士のコピー以外の使用（読み出し・格納・返却・値渡し・参照取得・演算・上書き）は全て使用とみなす
bool param_value_used(const MirFunction& func, LocalId param_local) {
    auto is_plain_local = [&](LocalId id) {
        return id != func.return_local && id < func.locals.size() && !func.locals[id].is_global &&
               !func.locals[id].is_static;
    };

    std::unordered_set<LocalId> aliases{param_local};
    bool changed = true;
    while (changed) {
        changed = false;
        for (const auto& block : func.basic_blocks) {
            if (!block) {
                continue;
            }
            for (const auto& stmt : block->statements) {
                if (!stmt || stmt->kind != MirStatement::Assign) {
                    continue;
                }
                const auto& assign = std::get<MirStatement::AssignData>(stmt->data);
                if (!assign.rvalue || assign.rvalue->kind != MirRvalue::Use ||
                    !assign.place.projections.empty() || aliases.count(assign.place.local) > 0 ||
                    !is_plain_local(assign.place.local)) {
                    continue;
                }
                const MirPlace* src =
                    operand_place(std::get<MirRvalue::UseData>(assign.rvalue->data).operand);
                if (src && src->projections.empty() && aliases.count(src->local) > 0) {
                    aliases.insert(assign.place.local);
                    changed = true;
                }
            }
        }
    }

    // placeが別名を基底またはインデックスに使うか
    auto place_refers_alias = [&](const MirPlace& place) {
        if (aliases.count(place.local) > 0) {
            return true;
        }
        for (const auto& proj : place.projections) {
            if (proj.kind == ProjectionKind::Index && aliases.count(proj.index_local) > 0) {
                return true;
            }
        }
        return false;
    };
    auto operand_refers_alias = [&](const MirOperandPtr& op) {
        const MirPlace* place = operand_place(op);
        return place && place_refers_alias(*place);
    };

    for (const auto& block : func.basic_blocks) {
        if (!block) {
            continue;
        }
        for (const auto& stmt : block->statements) {
            if (!stmt) {
                continue;
            }
            if (stmt->kind == MirStatement::Asm) {
                for (const auto& op : std::get<MirStatement::AsmData>(stmt->data).operands) {
                    if (!op.is_constant && aliases.count(op.local_id) > 0) {
                        return true;
                    }
                }
                continue;
            }
            if (stmt->kind != MirStatement::Assign) {
                continue;
            }
            const auto& assign = std::get<MirStatement::AssignData>(stmt->data);
            if (!assign.rvalue) {
                continue;
            }
            // 別名を定義する投影なしのコピー（別名→別名）だけが許される使用
            if (assign.rvalue->kind == MirRvalue::Use && assign.place.projections.empty() &&
                aliases.count(assign.place.local) > 0) {
                const MirPlace* src =
                    operand_place(std::get<MirRvalue::UseData>(assign.rvalue->data).operand);
                if (src && src->projections.empty() && aliases.count(src->local) > 0) {
                    continue;
                }
            }
            if (place_refers_alias(assign.place)) {
                return true;
            }
            if (assign.rvalue->kind == MirRvalue::Ref &&
                place_refers_alias(std::get<MirRvalue::RefData>(assign.rvalue->data).place)) {
                return true;
            }
            bool used = false;
            for_each_rvalue_operand(*assign.rvalue, [&](const MirOperandPtr& op) {
                used = used || operand_refers_alias(op);
            });
            if (used) {
                return true;
            }
        }
        if (!block->terminator) {
            continue;
        }
        const auto& term = *block->terminator;
        if (term.kind == MirTerminator::Call) {
            const auto& call = std::get<MirTerminator::CallData>(term.data);
            if (operand_refers_alias(call.func)) {
                return true;
            }
            for (const auto& arg : call.args) {
                if (operand_refers_alias(arg)) {
                    return true;
                }
            }
            if (call.destination && place_refers_alias(*call.destination)) {
                return true;
            }
        } else if (term.kind == MirTerminator::SwitchInt) {
            if (operand_refers_alias(
                    std::get<MirTerminator::SwitchIntData>(term.data).discriminant)) {
                return true;
            }
        }
    }
    return false;
}

// 特殊化パラメータの破棄候補
struct ParamDropCandidate {
    MirFunction* func = nullptr;
    std::string generic_name;
    size_t param_index = 0;
    LocalId param_local = 0;
    std::string dtor_name;
    size_t call_count = 0;
    bool rejected = false;
};

}  // namespace

void Monomorphization::insert_owned_param_drops(
    MirProgram& program, const std::unordered_set<std::string>& generic_funcs,
    const std::map<std::string, std::string>& specializations) {
    if (!hir_funcs || specializations.empty()) {
        return;
    }

    std::unordered_map<std::string, MirFunction*> func_index;
    std::unordered_set<std::string> existing;
    for (auto& func : program.functions) {
        if (func) {
            func_index[func->name] = func.get();
            existing.insert(func->name);
        }
    }

    // 型のdtor関数名（生成済みのものに限る）。総称構造体は関数名ドメインの正準接頭辞（base__argkey）で引く
    auto dtor_function_name = [&](const hir::TypePtr& type) -> std::optional<std::string> {
        if (!type || type->kind != hir::TypeKind::Struct || type->name.empty() ||
            is_interface_type(type->name) || tree_has_generic_param(type)) {
            return std::nullopt;
        }
        std::string prefix;
        if (!type->type_args.empty()) {
            prefix = ast::typekey::fn_prefix_from_tree(*type);
        } else if (ast::typekey::is_encoded_key(type->name)) {
            prefix = ast::typekey::spec_fn_prefix(type->name);
        } else if (type->name.find('<') == std::string::npos) {
            prefix = type->name;
        }
        if (prefix.empty() || existing.count(prefix + "__dtor") == 0) {
            return std::nullopt;
        }
        return prefix + "__dtor";
    };

    // インターフェイスのメソッドと同名の総称implメソッドはvtable経由で未知の呼び出し元から呼ばれ得るため対象外にする
    std::unordered_set<std::string> interface_methods;
    for (const auto& iface : program.interfaces) {
        if (!iface) {
            continue;
        }
        for (const auto& m : iface->methods) {
            interface_methods.insert(m.name);
        }
    }

    std::vector<ParamDropCandidate> candidates;
    for (const auto& [spec_name, generic_name] : specializations) {
        auto fit = func_index.find(spec_name);
        if (fit == func_index.end() || fit->second->is_async || fit->second->is_extern) {
            continue;
        }
        auto hit = hir_funcs->find(generic_name);
        if (hit == hir_funcs->end() || !hit->second) {
            continue;
        }
        const hir::HirFunction& hir_func = *hit->second;
        auto method_sep = generic_name.find(">__");
        if (method_sep != std::string::npos) {
            const std::string method = generic_name.substr(method_sep + 3);
            if (interface_methods.count(method) > 0 || method.rfind("op_", 0) == 0) {
                continue;
            }
        }
        const auto names = generic_param_names(generic_name, hir_func);
        if (names.empty()) {
            continue;
        }
        MirFunction* spec = fit->second;
        const size_t param_count = std::min(hir_func.params.size(), spec->arg_locals.size());
        for (size_t idx = 0; idx < param_count; ++idx) {
            const auto& param = hir_func.params[idx];
            // selfはレシーバのポインタ渡し、キャプチャ由来のパラメータは外側の変数の借用で、どちらもcalleeが所有しない
            if (param.is_capture || param.name == "self" ||
                !is_bare_type_param(param.type, names)) {
                continue;
            }
            const LocalId param_local = spec->arg_locals[idx];
            if (param_local >= spec->locals.size()) {
                continue;
            }
            auto dtor = dtor_function_name(spec->locals[param_local].type);
            if (!dtor) {
                continue;
            }
            ParamDropCandidate cand;
            cand.func = spec;
            cand.generic_name = generic_name;
            cand.param_index = idx;
            cand.param_local = param_local;
            cand.dtor_name = *dtor;
            candidates.push_back(std::move(cand));
        }
    }
    if (candidates.empty()) {
        return;
    }

    std::unordered_map<std::string, std::vector<size_t>> by_name;
    for (size_t i = 0; i < candidates.size(); ++i) {
        by_name[simple_function_name(candidates[i].func->name)].push_back(i);
    }

    // 全呼び出しサイトの引数と関数値参照を集計する（総称本体は直後に削除されるため呼び出し元として数えない）
    std::unordered_set<std::string> function_values;
    for (const auto& func : program.functions) {
        if (!func || generic_funcs.count(func->name) > 0) {
            continue;
        }
        for (const auto& block : func->basic_blocks) {
            if (!block) {
                continue;
            }
            for (const auto& stmt : block->statements) {
                if (stmt && stmt->kind == MirStatement::Assign) {
                    const auto& rv = std::get<MirStatement::AssignData>(stmt->data).rvalue;
                    if (rv) {
                        for_each_rvalue_operand(*rv, [&](const MirOperandPtr& op) {
                            collect_function_value(op, function_values);
                        });
                    }
                }
            }
            if (!block->terminator || block->terminator->kind != MirTerminator::Call) {
                continue;
            }
            const auto& call = std::get<MirTerminator::CallData>(block->terminator->data);
            for (const auto& arg : call.args) {
                collect_function_value(arg, function_values);
            }
            if (!call.func || call.func->kind != MirOperand::FunctionRef) {
                continue;
            }
            auto it = by_name.find(simple_function_name(std::get<std::string>(call.func->data)));
            if (it == by_name.end()) {
                continue;
            }
            for (size_t ci : it->second) {
                auto& cand = candidates[ci];
                cand.call_count++;
                if (cand.param_index >= call.args.size() ||
                    !is_transfer_operand(*func, call.args[cand.param_index])) {
                    cand.rejected = true;
                }
            }
        }
    }
    for (const auto& vt : program.vtables) {
        if (!vt) {
            continue;
        }
        for (const auto& entry : vt->entries) {
            function_values.insert(simple_function_name(entry.impl_function_name));
        }
    }

    // 後ろのパラメータから挿入し、returnの直前で前のパラメータほど後に破棄されるようにする（ローカルの破棄順＝宣言の逆順と同じ）
    for (auto it = candidates.rbegin(); it != candidates.rend(); ++it) {
        const auto& cand = *it;
        MirFunction& func = *cand.func;
        if (cand.rejected || cand.call_count == 0 ||
            function_values.count(simple_function_name(func.name)) > 0 ||
            function_values.count(simple_function_name(cand.generic_name)) > 0 ||
            param_value_used(func, cand.param_local)) {
            debug_msg("MONO", "Param drop skipped: " + func.name + " param " +
                                  std::to_string(cand.param_index));
            continue;
        }

        std::vector<BlockId> return_blocks;
        for (size_t b = 0; b < func.basic_blocks.size(); ++b) {
            const auto& block = func.basic_blocks[b];
            if (block && block->terminator && block->terminator->kind == MirTerminator::Return) {
                return_blocks.push_back(static_cast<BlockId>(b));
            }
        }
        if (return_blocks.empty()) {
            continue;
        }

        const hir::TypePtr param_type = func.locals[cand.param_local].type;
        const LocalId ref_local =
            func.add_local("_param_drop_ref", hir::make_pointer(param_type), false, false);
        for (BlockId bid : return_blocks) {
            const Span span = func.get_block(bid)->terminator->span;
            const BlockId ret_block = func.add_block();
            // add_blockでbasic_blocksが再確保されてもBasicBlock自体は移動しないが、取得し直してから使う
            func.get_block(ret_block)->set_terminator(MirTerminator::return_value(span));
            BasicBlock* block = func.get_block(bid);
            block->statements.push_back(MirStatement::assign(
                MirPlace{ref_local}, MirRvalue::ref(MirPlace{cand.param_local}, false), span));
            std::vector<MirOperandPtr> args;
            args.push_back(MirOperand::copy(MirPlace{ref_local}));
            auto call_term = std::make_unique<MirTerminator>();
            call_term->kind = MirTerminator::Call;
            call_term->span = span;
            call_term->data = MirTerminator::CallData{MirOperand::function_ref(cand.dtor_name),
                                                      std::move(args),
                                                      std::nullopt,
                                                      ret_block,
                                                      std::nullopt,
                                                      "",
                                                      "",
                                                      false};
            block->set_terminator(std::move(call_term));
        }
        debug_msg("MONO", "Param drop inserted: " + func.name + " param " +
                              std::to_string(cand.param_index) + " -> " + cand.dtor_name);
    }
}

}  // namespace cm::mir
