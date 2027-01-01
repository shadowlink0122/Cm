// 単相化 - ジェネリック呼び出しの特殊化呼び出しへの書き換え
// （monomorphization-typed-instantiation: スキャンで記録した呼び出しサイト表の引き当てのみで書き換え、
//   呼び出し名の再解析・型パラメータ名の仮定（T/U/V/W）による総称名の再構築は行わない）

#include "internal/base/debug.hpp"
#include "internal/base/target.hpp"
#include "internal/mir/lowering/mono/internal.hpp"
#include "internal/mir/lowering/mono/monomorphization.hpp"
#include "internal/mir/lowering/mono/utils.hpp"

#include <algorithm>
#include <map>
#include <memory>
#include <optional>
#include <string>
#include <tuple>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace cm::mir {

// 型からtype_argsを文字列として抽出
std::vector<std::string> Monomorphization::extract_type_args_strings(const hir::TypePtr& type) {
    std::vector<std::string> result;
    if (!type)
        return result;

    for (const auto& arg : type->type_args) {
        if (arg) {
            result.push_back(get_type_name(arg));
        }
    }
    return result;
}

// ジェネリック呼び出しを特殊化呼び出しへ書き換える。
// スキャンが記録した（呼び出し元, ブロック）サイトへ特殊化シンボル名を直接引き当てる。
// 特殊化を今回のパスで生成したか先行パスで生成済みかに依らず、渡された全要求のサイトを同じ規則で書き換える
void Monomorphization::rewrite_generic_calls(MirProgram& program, const SpecRequests& needed) {
    // 呼び出し元関数名 → MirFunction* の索引
    std::unordered_map<std::string, MirFunction*> func_index;
    for (auto& func : program.functions) {
        if (func) {
            func_index[func->name] = func.get();
        }
    }

    // 呼び出し結果ローカルに残る未置換の型パラメータ型（T・T[]）を型引数ツリーへ差し替える。
    // 残ったままだと後続利用の型解決がptrtointへフォールバックし、値でなくアドレスが流れる
    auto patch_result_local = [&](MirFunction* caller, const MirTerminator::CallData& call_data,
                                  const hir::HirFunction* callee,
                                  const std::vector<hir::TypePtr>& type_args) {
        if (!callee || !call_data.destination)
            return;
        const LocalId dl = call_data.destination->local;
        if (dl >= caller->locals.size() || !caller->locals[dl].type)
            return;
        const hir::TypePtr dtype = caller->locals[dl].type;
        const auto& gps = callee->generic_params;
        bool patched = false;
        for (size_t gi = 0; gi < gps.size() && gi < type_args.size(); ++gi) {
            if (dtype->name == gps[gi].name) {
                caller->locals[dl].type = type_args[gi];
                patched = true;
                break;
            }
            if (dtype->kind == hir::TypeKind::Array && dtype->element_type &&
                dtype->element_type->name == gps[gi].name) {
                auto nt = std::make_shared<hir::Type>(*dtype);
                nt->element_type = type_args[gi];
                caller->locals[dl].type = nt;
                patched = true;
                break;
            }
        }
        // println/print系のディスパッチは単相化前のT型（int既定）で焼き付いているため、パッチしたローカルを引数に取る出力呼び出しを具体型に合わせて選び直す
        if (patched) {
            fixup_println_dispatch(caller, dl);
        }
    };

    for (const auto& [spec_name, req] : needed) {
        // 総称関数のHIR定義（総称演算子implはHIR関数を持たないためnull）
        const hir::HirFunction* callee_hir = nullptr;
        if (hir_funcs) {
            auto hit = hir_funcs->find(req.generic_name);
            if (hit != hir_funcs->end()) {
                callee_hir = hit->second;
            }
        }
        for (const auto& [caller_name, block_idx] : req.call_sites) {
            auto fit = func_index.find(caller_name);
            if (fit == func_index.end())
                continue;
            MirFunction* caller = fit->second;
            if (block_idx >= caller->basic_blocks.size())
                continue;
            auto& block = caller->basic_blocks[block_idx];
            if (!block || !block->terminator || block->terminator->kind != MirTerminator::Call)
                continue;
            auto& call_data = std::get<MirTerminator::CallData>(block->terminator->data);
            if (!call_data.func || call_data.func->kind != MirOperand::FunctionRef)
                continue;
            auto& func_name = std::get<std::string>(call_data.func->data);
            if (func_name != spec_name) {
                debug_msg("MONO",
                          "Rewrote call in " + caller_name + ": " + func_name + " -> " + spec_name);
                // 総称シンボル名そのものの呼び出しは結果ローカルが総称の戻り値型（T等）のまま残り得るため型を補正する
                const bool from_generic_symbol = func_name == req.generic_name;
                func_name = spec_name;
                if (from_generic_symbol) {
                    patch_result_local(caller, call_data, callee_hir, req.type_args);
                }
            }
            // 特殊化で確定したパラメータ型へ実引数を整合させる。
            // 初期loweringは総称パラメータ型（V等）しか見えずcoerce_to_expectedのupcastが効かないため、
            // 具象構造体値をインターフェイスパラメータへ渡す呼び出しはfat pointer構築（iface_upcast）が
            // 挿入されず、生の具象値がfat pointerとして誤読されクラッシュ・誤ディスパッチになっていた
            auto sit = func_index.find(spec_name);
            if (sit == func_index.end())
                continue;
            MirFunction* spec_fn = sit->second;
            const size_t argc = std::min(call_data.args.size(), spec_fn->arg_locals.size());
            for (size_t ai = 0; ai < argc; ++ai) {
                auto& arg = call_data.args[ai];
                if (!arg || (arg->kind != MirOperand::Copy && arg->kind != MirOperand::Move))
                    continue;
                const LocalId param_local = spec_fn->arg_locals[ai];
                if (param_local >= spec_fn->locals.size())
                    continue;
                // 自己再帰の呼び出しサイトでは呼び出し元と特殊化が同じ関数で、下のadd_localがlocalsを再確保し得るため参照でなく複製で保持する
                const hir::TypePtr param_type = spec_fn->locals[param_local].type;
                if (!param_type || param_type->kind != hir::TypeKind::Struct ||
                    !is_interface_type(param_type->name))
                    continue;
                const auto* place = std::get_if<MirPlace>(&arg->data);
                if (!place)
                    continue;
                hir::TypePtr arg_type;
                if (!place->projections.empty()) {
                    arg_type = place->projections.back().result_type;
                } else if (place->local < caller->locals.size()) {
                    arg_type = caller->locals[place->local].type;
                }
                if (!arg_type || arg_type->kind != hir::TypeKind::Struct ||
                    arg_type->name.empty() || arg_type->name == param_type->name ||
                    is_interface_type(arg_type->name))
                    continue;
                // 具象値→インターフェイス値のupcast（ペイロードをboxして包む。coerce_to_expectedと同一規約）
                LocalId fat = caller->add_local("_iface_up", param_type, true, false);
                block->statements.push_back(MirStatement::assign(
                    MirPlace{fat}, MirRvalue::iface_upcast(std::move(arg), param_type,
                                                           arg_type->name, false, true)));
                arg = MirOperand::copy(MirPlace{fat});
                debug_msg("MONO", "Inserted iface upcast for arg " + std::to_string(ai) + " (" +
                                      arg_type->name + " -> " + param_type->name + ") in call to " +
                                      spec_name);
            }
        }
    }

    // デストラクタ呼び出し（Base__dtor形式）の型駆動書き換え:
    // temp-drop等が基底名で発行したdtor呼び出しを、実引数（selfポインタ）のローカル型ツリーから
    // 特殊化シンボル名（arg_symbol_key）へ引き当てる。名前文字列の切り出しは行わない
    std::unordered_set<std::string> existing;
    for (const auto& func : program.functions) {
        if (func) {
            existing.insert(func->name);
        }
    }
    for (auto& func : program.functions) {
        if (!func)
            continue;
        for (auto& block : func->basic_blocks) {
            if (!block || !block->terminator || block->terminator->kind != MirTerminator::Call)
                continue;
            auto& call_data = std::get<MirTerminator::CallData>(block->terminator->data);
            if (!call_data.func || call_data.func->kind != MirOperand::FunctionRef)
                continue;
            auto& func_name = std::get<std::string>(call_data.func->data);
            if (func_name.size() <= 6 || func_name.compare(func_name.size() - 6, 6, "__dtor") != 0)
                continue;
            if (call_data.args.empty() || !call_data.args[0])
                continue;
            if (call_data.args[0]->kind != MirOperand::Copy &&
                call_data.args[0]->kind != MirOperand::Move)
                continue;
            const auto& place = std::get<MirPlace>(call_data.args[0]->data);
            if (place.local >= func->locals.size())
                continue;
            const auto& local_type = func->locals[place.local].type;
            if (!local_type || local_type->kind != hir::TypeKind::Pointer ||
                !local_type->element_type)
                continue;
            // 要素型ツリーから特殊化dtor名を生成（型引数ツリーがあればフラット規約でエンコード、
            // 無ければフラット名縮退した型名をそのまま使う）
            const auto& elem = local_type->element_type;
            std::string specialized_dtor;
            if (!elem->type_args.empty() && !tree_has_generic_param(elem)) {
                std::string base = elem->name;
                auto lt = base.find('<');
                if (lt != std::string::npos) {
                    base = base.substr(0, lt);
                }
                specialized_dtor = struct_symbol_key(base, elem->type_args) + "__dtor";
            } else if (!elem->name.empty() && elem->name.find('<') == std::string::npos) {
                specialized_dtor = elem->name + "__dtor";
            }
            if (!specialized_dtor.empty() && specialized_dtor != func_name &&
                existing.count(specialized_dtor)) {
                debug_msg("MONO",
                          "Rewriting destructor call: " + func_name + " -> " + specialized_dtor);
                func_name = specialized_dtor;
            }
        }
    }
}

}  // namespace cm::mir
