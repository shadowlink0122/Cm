#include "program_dce.hpp"

#include "internal/syntax/ast/typekey.hpp"

#include <set>
#include <string>
#include <unordered_map>
#include <vector>

namespace cm::mir::opt {

bool ProgramDeadCodeElimination::run(MirProgram& program) {
    bool changed = false;

    // 1. 使用されている関数を収集
    std::set<std::string> used_functions;
    collect_used_functions(program, used_functions);

    // 2. 未使用関数を削除
    changed |= remove_unused_functions(program, used_functions);

    // 3. 使用されている構造体を収集
    std::set<std::string> used_structs;
    collect_used_structs(program, used_structs, used_functions);

    // 4. 未使用構造体を削除
    changed |= remove_unused_structs(program, used_structs);

    return changed;
}

void ProgramDeadCodeElimination::collect_used_functions(const MirProgram& program,
                                                        std::set<std::string>& used) {
    // 関数名→MirFunction*の逆引きマップを構築
    // モジュール修飾名（module::func）→単純名（func）の解決にも使用
    std::unordered_map<std::string, const MirFunction*> func_map;
    // 型名→その型のメソッド関数名（TypeName__method の TypeName で分類する）
    std::unordered_map<std::string, std::vector<std::string>> methods_by_type;
    for (const auto& func : program.functions) {
        if (!func)
            continue;
        func_map[func->name] = func.get();
        size_t sep = func->name.find("__");
        if (sep != std::string::npos) {
            methods_by_type[func->name.substr(0, sep)].push_back(func->name);
        }
    }

    // 保持すると決めた関数は必ずworklistを通して本体を走査し、保持集合が呼び出し先について閉じる（不動点に達する）まで広げる
    // 走査せずにusedへ足すだけだと、その本体からしか呼ばれない関数が削除され、残した関数が未定義シンボルを参照してしまう
    std::queue<std::string> worklist;
    auto mark_used = [&](const std::string& name) {
        if (used.insert(name).second) {
            worklist.push(name);
        }
    };

    // エントリポイントは常に使用される
    mark_used("main");
    mark_used("_start");
    mark_used("start_kernel");
    mark_used("efi_main");

    // 組み込み関数は常に使用される
    static const std::set<std::string> builtins = {"println",
                                                   "__println__",
                                                   "print",
                                                   "__print__",
                                                   "printf",
                                                   "sprintf",
                                                   "exit",
                                                   "panic",
                                                   "__builtin_string_len",
                                                   "__builtin_string_codepoint_len",
                                                   "__builtin_string_codepoint_at",
                                                   "__builtin_string_chars",
                                                   "__builtin_string_charAt",
                                                   "__builtin_string_substring",
                                                   "__builtin_string_indexOf",
                                                   "__builtin_string_toUpperCase",
                                                   "__builtin_string_toLowerCase",
                                                   "__builtin_string_trim",
                                                   "__builtin_string_startsWith",
                                                   "__builtin_string_endsWith",
                                                   "__builtin_string_includes",
                                                   "__builtin_string_repeat",
                                                   "__builtin_string_replace",
                                                   "__builtin_array_forEach",
                                                   "__builtin_array_reduce",
                                                   "__builtin_array_some_i32",
                                                   "__builtin_array_every_i32",
                                                   "__builtin_array_findIndex_i32",
                                                   "__builtin_array_indexOf_i32",
                                                   "__builtin_array_includes_i32",
                                                   "cm_format_int",
                                                   "cm_format_double",
                                                   "cm_format_char",
                                                   "cm_string_concat",
                                                   "cm_string_free",
                                                   "cm_slice_free",
                                                   "strcmp",
                                                   "strlen",
                                                   "malloc",
                                                   "free"};

    for (const auto& b : builtins) {
        mark_used(b);
    }

    // export関数は常にusedとして扱う
    // exportされた関数はクロスモジュールリンクで使用されるため削除してはならない
    for (const auto& func : program.functions) {
        if (func && func->is_export) {
            mark_used(func->name);
        }
    }

    // vtableエントリのimpl関数を根として保持する
    // インターフェース値経由の呼び出しはディスパッチ名（InterfaceName__method）で現れ、呼び出しグラフから具象のimpl関数へ辿れない
    // vtableはimpl関数を参照する形でバックエンドから出力されるため、impl関数に加えてその本体から呼ばれる関数（privateヘルパー等）も残す必要がある
    for (const auto& vt : program.vtables) {
        if (!vt)
            continue;
        for (const auto& entry : vt->entries) {
            mark_used(entry.impl_function_name);
        }
    }

    // vtable末尾の破棄スロットが指す具象型のdtor（インターフェース値が所有するboxの破棄で呼ぶ）は、呼び出し先も含めて保持する
    // usedへ直接入れると走査の対象に積まれず、同じ型のメソッドとして後から保持するときも既に使用済みとして本体を辿らないため、根と同じく走査へ積む
    for (const auto& vt : program.vtables) {
        if (vt && func_map.count(vt->type_name + "__dtor") > 0) {
            mark_used(vt->type_name + "__dtor");
        }
    }

    // 呼び出しグラフをたどって使用される関数を収集
    std::set<std::string> used_types;
    while (!worklist.empty()) {
        std::string current = worklist.front();
        worklist.pop();

        // implメソッドの保持: TypeName__method が使われていれば、同じ型の他メソッドも保持する
        // 保持したメソッドもworklistへ積むため、その本体から呼ばれる関数も残る
        size_t sep = current.find("__");
        if (sep != std::string::npos) {
            std::string type_name = current.substr(0, sep);
            if (used_types.insert(type_name).second) {
                auto methods = methods_by_type.find(type_name);
                if (methods != methods_by_type.end()) {
                    for (const auto& method : methods->second) {
                        mark_used(method);
                    }
                }
            }
        }

        // この関数から呼び出される関数を収集
        const MirFunction* func = nullptr;
        auto it = func_map.find(current);
        if (it != func_map.end()) {
            func = it->second;
        }
        if (!func)
            continue;

        // calleeを収集するヘルパー: FunctionRefからcallee名を取得
        auto resolve_callee = [&](const std::string& callee) {
            // 直接一致する関数を探す
            if (func_map.count(callee) > 0) {
                return callee;
            }
            // モジュール修飾名の場合、単純名で再検索
            auto pos = callee.rfind("::");
            if (pos != std::string::npos) {
                std::string simple = callee.substr(pos + 2);
                if (func_map.count(simple) > 0) {
                    return simple;
                }
            }
            return callee;  // そのまま返す
        };

        for (const auto& block : func->basic_blocks) {
            if (!block)
                continue;

            // ステートメントから関数参照を収集
            for (const auto& stmt : block->statements) {
                if (!stmt || stmt->kind != MirStatement::Assign)
                    continue;

                const auto& assign = std::get<MirStatement::AssignData>(stmt->data);
                if (!assign.rvalue)
                    continue;

                if (assign.rvalue->kind == MirRvalue::Use) {
                    const auto& use_data = std::get<MirRvalue::UseData>(assign.rvalue->data);
                    if (use_data.operand && use_data.operand->kind == MirOperand::FunctionRef) {
                        if (const auto* name = std::get_if<std::string>(&use_data.operand->data)) {
                            mark_used(resolve_callee(*name));
                        }
                    }
                }
            }

            // ターミネータの呼び出しから関数名を収集
            if (block->terminator && block->terminator->kind == MirTerminator::Call) {
                const auto& call_data = std::get<MirTerminator::CallData>(block->terminator->data);

                // 関数名を取得
                std::string callee;
                if (call_data.func) {
                    if (call_data.func->kind == MirOperand::FunctionRef) {
                        if (const auto* name = std::get_if<std::string>(&call_data.func->data)) {
                            callee = resolve_callee(*name);
                        }
                    } else if (call_data.func->kind == MirOperand::Constant) {
                        if (const auto* c = std::get_if<MirConstant>(&call_data.func->data)) {
                            if (const auto* s = std::get_if<std::string>(&c->value)) {
                                callee = resolve_callee(*s);
                            }
                        }
                    }
                }

                if (!callee.empty()) {
                    mark_used(callee);
                }

                // 呼び出しの引数から関数参照を収集（クロージャサポート）
                for (const auto& arg : call_data.args) {
                    if (!arg)
                        continue;
                    if (arg->kind == MirOperand::FunctionRef) {
                        if (const auto* name = std::get_if<std::string>(&arg->data)) {
                            mark_used(resolve_callee(*name));
                        }
                    }
                }
            }
        }
    }
}

bool ProgramDeadCodeElimination::remove_unused_functions(MirProgram& program,
                                                         const std::set<std::string>& used) {
    bool changed = false;

    auto it = program.functions.begin();
    while (it != program.functions.end()) {
        if (*it && used.find((*it)->name) == used.end()) {
            it = program.functions.erase(it);
            changed = true;
        } else {
            ++it;
        }
    }

    return changed;
}

// 型ノードからポインタ・配列・型引数を再帰的に辿り、参照される構造体名を収集する。
// 従来は値型の構造体（と配列直下）だけを見ており、Ctr*のようにポインタ経由でしか現れない構造体が「未使用」と誤判定されて定義ごと削除され、AOTのフィールド投影がstruct型を解決できず命令が黙って脱落していた（JITはプログラムDCEを通らないため顕在化しない）
static void collect_struct_names_from_type(const ast::TypePtr& type, std::set<std::string>& used,
                                           std::queue<std::string>& worklist) {
    if (!type)
        return;
    if (type->kind == ast::TypeKind::Struct || type->kind == ast::TypeKind::Generic) {
        if (!type->name.empty() && used.insert(type->name).second) {
            worklist.push(type->name);
        }
    }
    collect_struct_names_from_type(type->element_type, used, worklist);
    for (const auto& targ : type->type_args)
        collect_struct_names_from_type(targ, used, worklist);
    for (const auto& pt : type->param_types)
        collect_struct_names_from_type(pt, used, worklist);
    collect_struct_names_from_type(type->return_type, used, worklist);
}

// グローバル変数の型から、データ領域のレイアウトに要る構造体の名前を集める。
// 型はtypedef名や型引数付きのジェネリック構造体の形のまま残るため、typedefの実体へたどり、ジェネリック構造体はコード生成が引く特殊化した構造体の名前へ直す
static void collect_global_struct_names(const MirProgram& program, const hir::TypePtr& type_in,
                                        std::set<std::string>& used,
                                        std::queue<std::string>& worklist, int depth) {
    if (!type_in || depth > 64)
        return;
    hir::TypePtr type = type_in;
    for (int i = 0; i < 64 && type; ++i) {
        if (type->kind == hir::TypeKind::TypeAlias && type->element_type) {
            type = type->element_type;
            continue;
        }
        if ((type->kind != hir::TypeKind::Struct && type->kind != hir::TypeKind::TypeAlias) ||
            !type->type_args.empty())
            break;
        auto td = program.typedef_defs.find(type->name);
        if (td == program.typedef_defs.end() || !td->second)
            break;
        type = td->second;
    }
    if (!type)
        return;
    if (type->kind == hir::TypeKind::Array) {
        collect_global_struct_names(program, type->element_type, used, worklist, depth + 1);
        return;
    }
    if (type->kind != hir::TypeKind::Struct || type->name.empty())
        return;
    const std::string name = type->type_args.empty()
                                 ? type->name
                                 : ast::typekey::struct_key_from_tree(type->name, type->type_args);
    if (used.insert(name).second)
        worklist.push(name);
}

void ProgramDeadCodeElimination::collect_used_structs(const MirProgram& program,
                                                      std::set<std::string>& used,
                                                      const std::set<std::string>& used_functions) {
    std::queue<std::string> worklist;

    // 使用される関数の引数・戻り値・ローカル変数から構造体を収集（ポインタ・配列・型引数の中も辿る）
    for (const auto& func : program.functions) {
        if (!func)
            continue;
        if (used_functions.find(func->name) == used_functions.end())
            continue;

        for (const auto& local : func->locals) {
            collect_struct_names_from_type(local.type, used, worklist);
        }
    }

    // グローバル変数の型の構造体も残す。
    // 定数だけの初期化子はデータ領域の初期値になり、関数の局所変数にその型が現れないことがある（関数の無いプログラムや、ジェネリック構造体の配列など）
    for (const auto& gv : program.global_vars) {
        if (gv)
            collect_global_struct_names(program, gv->type, used, worklist, 0);
    }

    // 構造体のフィールドからも収集（再帰的。フィールドのポインタ・配列型の中も辿る）
    while (!worklist.empty()) {
        std::string current = worklist.front();
        worklist.pop();

        const MirStruct* st = program.find_struct(current);
        if (!st)
            continue;

        for (const auto& field : st->fields) {
            collect_struct_names_from_type(field.type, used, worklist);
        }
    }
}

bool ProgramDeadCodeElimination::remove_unused_structs(MirProgram& program,
                                                       const std::set<std::string>& used) {
    bool changed = false;

    auto it = program.structs.begin();
    while (it != program.structs.end()) {
        if (*it && used.find((*it)->name) == used.end()) {
            it = program.structs.erase(it);
            changed = true;
        } else {
            ++it;
        }
    }

    return changed;
}

}  // namespace cm::mir::opt
