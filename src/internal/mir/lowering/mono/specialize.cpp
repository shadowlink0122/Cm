// 単相化 - ジェネリック関数の特殊化生成と元関数の削除（旧実装スタブを含む）

#include "internal/base/debug.hpp"
#include "internal/base/target.hpp"
#include "internal/mir/lowering/context.hpp"
#include "internal/mir/lowering/expr.hpp"
#include "internal/mir/lowering/layout.hpp"
#include "internal/mir/lowering/mono/internal.hpp"
#include "internal/mir/lowering/mono/monomorphization.hpp"
#include "internal/mir/lowering/mono/utils.hpp"
#include "internal/syntax/ast/typekey.hpp"

#include <algorithm>
#include <cstdio>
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

// 特殊化で値型が確定したジェネリック関数の本体のインターフェースへのCastをiface_upcastへ置き換える（宣言はmonomorphization.hpp）
void Monomorphization::promote_iface_upcast_cast(
    MirRvalue::CastData& cast_data, const MirFunction& func,
    const std::unordered_map<std::string, hir::TypePtr>& type_subst) const {
    if (cast_data.check_only || !cast_data.target_type || !cast_data.operand) {
        return;
    }
    // 具象型名が確定済みのupcast（型パラメータを含まない値・ポインタ）はそのまま使う
    if (!cast_data.iface_concrete.empty() && type_subst.count(cast_data.iface_concrete) == 0) {
        return;
    }
    if (cast_data.operand->kind != MirOperand::Copy &&
        cast_data.operand->kind != MirOperand::Move) {
        return;
    }
    const auto* place = std::get_if<MirPlace>(&cast_data.operand->data);
    if (!place) {
        return;
    }
    hir::TypePtr src;
    if (!place->projections.empty()) {
        src = place->projections.back().result_type;
    } else if (place->local < func.locals.size()) {
        src = func.locals[place->local].type;
    }
    if (!src) {
        return;
    }
    auto is_iface = [this](const hir::TypePtr& t) {
        return t && t->kind == hir::TypeKind::Struct && is_interface_type(t->name);
    };
    auto is_concrete_struct = [this](const hir::TypePtr& t) {
        return t && t->kind == hir::TypeKind::Struct && !t->name.empty() &&
               !is_interface_type(t->name);
    };
    const hir::TypePtr& tgt = cast_data.target_type;
    // 具象構造体値 → インターフェース値（ペイロードをboxして包む）
    if (is_iface(tgt) && is_concrete_struct(src)) {
        cast_data.iface_concrete = src->name;
        cast_data.iface_from_pointer = false;
        cast_data.iface_boxed = true;
        return;
    }
    // 具象構造体ポインタ → インターフェースポインタ（boxせず既存ストレージを指す）
    if (tgt->kind == hir::TypeKind::Pointer && is_iface(tgt->element_type) &&
        src->kind == hir::TypeKind::Pointer && is_concrete_struct(src->element_type)) {
        cast_data.iface_concrete = src->element_type->name;
        cast_data.iface_from_pointer = true;
        cast_data.iface_boxed = false;
        cast_data.iface_static = false;
        return;
    }
    // 型パラメータが具象構造体以外（インターフェース自身等）に確定した場合は、型パラメータ名のままvtableを引かないよう恒等の生Castへ戻す
    if (!cast_data.iface_concrete.empty()) {
        cast_data.iface_concrete.clear();
        cast_data.iface_from_pointer = false;
        cast_data.iface_boxed = false;
        cast_data.iface_static = false;
    }
}

// ジェネリック関数の特殊化を生成

void Monomorphization::generate_generic_specializations(
    MirProgram& program,
    const std::unordered_map<std::string, const hir::HirFunction*>& hir_functions,
    const SpecRequests& needed) {
    for (const auto& [specialized_name, req] : needed) {
        const std::string& func_name = req.generic_name;
        const std::vector<hir::TypePtr>& type_args = req.type_args;

        debug_msg("MONO", "Generating specialization: " + specialized_name);

        // 元のMIR関数を検索
        MirFunction* original_mir = nullptr;
        for (auto& func : program.functions) {
            if (func && func->name == func_name) {
                original_mir = func.get();
                break;
            }
        }

        if (!original_mir)
            continue;

        // HIR関数から型パラメータ名を取得（総称演算子implはHIR関数(HirFunction)を持たないためnull許容。
        // その場合は総称シンボル名の<...>部から型パラメータ名を復元する）
        auto hir_it = hir_functions.find(func_name);
        const hir::HirFunction* hir_func =
            (hir_it != hir_functions.end()) ? hir_it->second : nullptr;

        // 型置換マップを作成（パラメータ名→型引数ツリー。名前からの型復元は行わない）
        std::unordered_map<std::string, hir::TypePtr> type_subst;

        // 型パラメータ名の取得: 総称関数はgeneric_params、implメソッドは総称シンボル名の<...>部
        std::vector<std::string> param_names;
        if (hir_func && !hir_func->generic_params.empty()) {
            for (const auto& gp : hir_func->generic_params) {
                param_names.push_back(gp.name);
            }
        } else {
            auto angle_start = func_name.find('<');
            auto angle_end = func_name.find('>');
            if (angle_start != std::string::npos && angle_end != std::string::npos) {
                for (auto& p : split_type_args(
                         func_name.substr(angle_start + 1, angle_end - angle_start - 1))) {
                    param_names.push_back(std::move(p));
                }
            }
        }
        for (size_t i = 0; i < param_names.size() && i < type_args.size(); ++i) {
            type_subst[param_names[i]] = type_args[i];
            debug_msg("MONO", "Type substitution: " + param_names[i] + " -> " +
                                  get_type_name(type_args[i]));
        }

        // 特殊化関数を生成（MIR関数をコピーして型を置換）
        auto specialized = std::make_unique<MirFunction>();
        specialized->name = specialized_name;
        specialized->entry_block = original_mir->entry_block;
        specialized->return_local = original_mir->return_local;
        specialized->arg_locals = original_mir->arg_locals;

        // ローカル変数をコピーして型を置換
        // ジェネリックimplメソッドの場合、self型は基底構造体名+型引数ツリーのシンボルキーで確定する
        std::string inferred_self_type;
        auto angle_pos = func_name.find("<");
        auto dunder_pos = func_name.find(">__");
        if (angle_pos != std::string::npos && dunder_pos != std::string::npos) {
            inferred_self_type = struct_symbol_key(func_name.substr(0, angle_pos), type_args);
        }
        // 総称演算子impl（Foo<T>__op_eq等）は、self/other等の値パラメータが基底構造体名（型引数なし）で
        // 型付けされている。substitute_type_in_typeでは基底名は変化しないため、特殊化構造体キーへ明示的に再型付けする
        const bool is_operator_fn = func_name.find(">__op_") != std::string::npos;
        const std::string op_base =
            (angle_pos != std::string::npos) ? func_name.substr(0, angle_pos) : std::string();

        for (const auto& local : original_mir->locals) {
            LocalDecl new_local = local;
            if (new_local.type) {
                // selfパラメータで型名が空のPointer型の場合、推論した型を使用
                if (local.name == "self" && new_local.type->kind == hir::TypeKind::Pointer &&
                    new_local.type->name.empty() && !inferred_self_type.empty()) {
                    // Container__intへのポインタ型を作成
                    auto struct_type = std::make_shared<hir::Type>(hir::TypeKind::Struct);
                    struct_type->name = inferred_self_type;
                    auto new_ptr_type = std::make_shared<hir::Type>(hir::TypeKind::Pointer);
                    new_ptr_type->element_type = struct_type;
                    new_ptr_type->name = inferred_self_type + "*";
                    new_local.type = new_ptr_type;

                } else {
                    auto old_type = new_local.type;
                    new_local.type = substitute_type_in_type(new_local.type, type_subst, this);

                    // ✅ 置換後の型がジェネリック構造体の具象化を含む場合、構造体を生成
                    // 例: Node<T> -> Node<Item> の場合、Node__Itemを生成
                    auto ensure_struct_specialization = [&](const hir::TypePtr& t) {
                        if (!t)
                            return;
                        hir::TypePtr target = t;
                        // ポインタ型の場合は要素型をチェック
                        if (t->kind == hir::TypeKind::Pointer && t->element_type) {
                            target = t->element_type;
                        }
                        // 型引数ツリーを持つ場合はそのまま特殊化を生成（C7: 再パース不要）
                        if (target && target->kind == hir::TypeKind::Struct &&
                            !target->type_args.empty() && !tree_has_generic_param(target)) {
                            std::string base = target->name;
                            auto lt = base.find('<');
                            if (lt != std::string::npos)
                                base = base.substr(0, lt);
                            generate_specialized_struct(program, base, target->type_args);
                        }
                        // 構造体型でマングリング済みの名前（__を含む）を持つ場合
                        // （ユーザー定義に同名の構造体がある場合は特殊化と混同しない。C8）
                        else if (target && target->kind == hir::TypeKind::Struct &&
                                 (target->name.find("__") != std::string::npos ||
                                  ast::typekey::is_encoded_key(target->name)) &&
                                 (!hir_struct_defs ||
                                  hir_struct_defs->find(target->name) == hir_struct_defs->end())) {
                            // 基本名と型引数を抽出（$エンコード名のみtypekeyで可逆復号。曖昧なフラット名の逆算は廃止済み）
                            std::string base_name;
                            std::vector<hir::TypePtr> struct_type_args;
                            if (ast::typekey::is_encoded_key(target->name)) {
                                base_name = ast::typekey::base_name_of(target->name);
                                struct_type_args = ast::typekey::decode_type_args(target->name);
                            }
                            // 構造体特殊化を生成
                            if (!struct_type_args.empty()) {
                                generate_specialized_struct(program, base_name, struct_type_args);
                            }
                        }
                    };
                    ensure_struct_specialization(new_local.type);

                    // 総称演算子implの値パラメータ等（型引数なしの基底構造体名）を特殊化構造体キーへ再型付け
                    if (is_operator_fn && !inferred_self_type.empty() && new_local.type &&
                        new_local.type->kind == hir::TypeKind::Struct &&
                        new_local.type->name == op_base && new_local.type->type_args.empty()) {
                        auto spec_struct_type = std::make_shared<hir::Type>(hir::TypeKind::Struct);
                        spec_struct_type->name = inferred_self_type;
                        new_local.type = spec_struct_type;
                    }
                }
            }
            specialized->locals.push_back(new_local);
        }

        // 基本ブロックをコピー
        for (const auto& block : original_mir->basic_blocks) {
            if (!block)
                continue;

            auto new_block = std::make_unique<BasicBlock>(block->id);

            // 文をコピー（クローン関数を使用）
            for (const auto& stmt : block->statements) {
                if (stmt) {
                    new_block->statements.push_back(clone_statement(stmt));
                }
            }

            // 終端命令をコピーし、呼び出し名に埋め込まれた型パラメータを型ツリーで置換して特殊化シンボル名へ書き換える
            // 次パスのスキャンは書き換え後の名前から同じ規約で型引数を復元する
            if (block->terminator) {
                new_block->terminator =
                    clone_terminator_with_subst(block->terminator, [&](const std::string& callee) {
                        return substitute_callee_type_params(callee, type_subst);
                    });
            }

            specialized->basic_blocks.push_back(std::move(new_block));
        }

        // プロジェクション内の型を置換
        auto substitute_place_types = [&](MirPlace& place) {
            for (auto& proj : place.projections) {
                if (proj.result_type) {
                    proj.result_type = substitute_type_in_type(proj.result_type, type_subst, this);
                }
                if (proj.pointee_type) {
                    proj.pointee_type =
                        substitute_type_in_type(proj.pointee_type, type_subst, this);
                }
            }
            if (place.type) {
                place.type = substitute_type_in_type(place.type, type_subst, this);
            }
            if (place.pointee_type) {
                place.pointee_type = substitute_type_in_type(place.pointee_type, type_subst, this);
            }
        };

        auto substitute_operand_types = [&](MirOperandPtr& op) {
            if (!op)
                return;
            if (op->kind == MirOperand::Copy || op->kind == MirOperand::Move) {
                auto* place = std::get_if<MirPlace>(&op->data);
                if (place) {
                    substitute_place_types(*place);
                }
            }

            // sizeof_for_Tマーカー型を持つ定数オペランドの値を再計算
            // ジェネリック型パラメータのsizeofがHIR段階でマーカー型として保存され、モノモフィゼーション時に実際の型サイズに置換される
            if (op->kind == MirOperand::Constant) {
                auto* const_data = std::get_if<MirConstant>(&op->data);
                if (!const_data)
                    goto normal_type_subst;

                // MirConstant.typeからマーカーを検出
                hir::TypePtr marker_type = nullptr;
                if (const_data->type && const_data->type->kind == hir::TypeKind::Generic &&
                    const_data->type->name.find("sizeof_for_") == 0) {
                    marker_type = const_data->type;
                }
                // op->typeからもマーカーを検出（両方チェック）
                else if (op->type && op->type->kind == hir::TypeKind::Generic &&
                         op->type->name.find("sizeof_for_") == 0) {
                    marker_type = op->type;
                }

                if (marker_type) {
                    // "sizeof_for_T" から "T" を抽出
                    std::string type_param_name = marker_type->name.substr(11);

                    // type_substから置換後の型を取得
                    auto param_it = type_subst.find(type_param_name);
                    if (param_it != type_subst.end()) {
                        // 置換後の型のサイズを計算
                        int64_t actual_size = calculate_specialized_type_size(param_it->second);

                        // 定数オペランドの値を更新
                        const_data->value = actual_size;
                        const_data->type = hir::make_long();
                    } else if (type_param_name.find('<') != std::string::npos) {
                        // 複合ジェネリック型（sizeof_for_QueueNode<T> 等）:
                        // 型引数をtype_substで置換し、置換後フィールドの自然アライメントレイアウトでサイズを再計算する
                        std::string base = type_param_name.substr(0, type_param_name.find('<'));
                        std::string args_str = type_param_name.substr(base.size() + 1);
                        if (!args_str.empty() && args_str.back() == '>') {
                            args_str.pop_back();
                        }
                        const hir::HirStruct* base_struct = nullptr;
                        if (hir_struct_defs && hir_struct_defs->count(base)) {
                            base_struct = hir_struct_defs->at(base);
                        }
                        if (base_struct) {
                            auto arg_names = split_type_args(args_str);
                            std::unordered_map<std::string, hir::TypePtr> field_subst;
                            for (size_t ai = 0;
                                 ai < base_struct->generic_params.size() && ai < arg_names.size();
                                 ++ai) {
                                auto sit = type_subst.find(arg_names[ai]);
                                field_subst[base_struct->generic_params[ai].name] =
                                    (sit != type_subst.end()) ? sit->second
                                                              : make_type_from_name(arg_names[ai]);
                            }
                            auto align_to = [](int64_t offset, int64_t align) {
                                return (offset + align - 1) / align * align;
                            };
                            int64_t offset = 0;
                            int64_t max_align = 1;
                            for (const auto& f : base_struct->fields) {
                                auto ft = substitute_type_in_type(f.type, field_subst, this);
                                int64_t fa = calculate_specialized_type_align(ft);
                                int64_t fs = calculate_specialized_type_size(ft);
                                max_align = std::max(max_align, fa);
                                offset = align_to(offset, fa) + fs;
                            }
                            int64_t total = align_to(offset, max_align);
                            const_data->value = total > 0 ? total : 8;
                            const_data->type = hir::make_long();
                        }
                    }
                    // 型を通常の整数型に変更（マーカーは不要に）
                    op->type = hir::make_long();
                    goto normal_type_subst;
                }
            }

        normal_type_subst:
            if (op->type) {
                op->type = substitute_type_in_type(op->type, type_subst, this);
            }
        };

        for (auto& block : specialized->basic_blocks) {
            if (!block)
                continue;
            for (auto& stmt : block->statements) {
                if (!stmt || stmt->kind != MirStatement::Assign)
                    continue;
                auto& assign_data = std::get<MirStatement::AssignData>(stmt->data);
                // place側のプロジェクション
                substitute_place_types(assign_data.place);

                // rvalue側のオペランド
                if (assign_data.rvalue) {
                    switch (assign_data.rvalue->kind) {
                        case MirRvalue::Use: {
                            auto& use_data = std::get<MirRvalue::UseData>(assign_data.rvalue->data);
                            substitute_operand_types(use_data.operand);
                            break;
                        }
                        case MirRvalue::BinaryOp: {
                            auto& bin_data =
                                std::get<MirRvalue::BinaryOpData>(assign_data.rvalue->data);
                            substitute_operand_types(bin_data.lhs);
                            substitute_operand_types(bin_data.rhs);
                            if (bin_data.result_type) {
                                bin_data.result_type =
                                    substitute_type_in_type(bin_data.result_type, type_subst, this);
                            }
                            break;
                        }
                        case MirRvalue::UnaryOp: {
                            auto& unary_data =
                                std::get<MirRvalue::UnaryOpData>(assign_data.rvalue->data);
                            substitute_operand_types(unary_data.operand);
                            break;
                        }
                        case MirRvalue::Ref: {
                            auto& ref_data = std::get<MirRvalue::RefData>(assign_data.rvalue->data);
                            substitute_place_types(ref_data.place);
                            break;
                        }
                        case MirRvalue::Cast: {
                            auto& cast_data =
                                std::get<MirRvalue::CastData>(assign_data.rvalue->data);
                            substitute_operand_types(cast_data.operand);
                            if (cast_data.target_type) {
                                cast_data.target_type = substitute_type_in_type(
                                    cast_data.target_type, type_subst, this);
                            }
                            promote_iface_upcast_cast(cast_data, *specialized, type_subst);
                            break;
                        }
                        case MirRvalue::Aggregate: {
                            auto& agg_data =
                                std::get<MirRvalue::AggregateData>(assign_data.rvalue->data);
                            for (auto& operand : agg_data.operands) {
                                substitute_operand_types(operand);
                            }
                            break;
                        }
                        default:
                            break;
                    }
                }
            }
        }

        // ターミネータ（呼び出しの引数・戻り値格納先・分岐判別値）の型も置換する。
        // 従来はstatementの場所・オペランドのみが対象で、terminator側のplace型
        // （フィールド宛先のresult_type等）が未置換のまま残っていた
        for (auto& block : specialized->basic_blocks) {
            if (!block || !block->terminator)
                continue;
            if (block->terminator->kind == MirTerminator::Call) {
                auto& term_call = std::get<MirTerminator::CallData>(block->terminator->data);
                for (auto& term_arg : term_call.args) {
                    substitute_operand_types(term_arg);
                }
                if (term_call.destination) {
                    substitute_place_types(*term_call.destination);
                }
            } else if (block->terminator->kind == MirTerminator::SwitchInt) {
                auto& term_sw = std::get<MirTerminator::SwitchIntData>(block->terminator->data);
                substitute_operand_types(term_sw.discriminant);
            }
        }

        // 暗黙return（return漏れ経路）のゼロ値を補う。総称の戻り型（T）はlowering時にゼロ値を決められず未代入のため、具体化した戻り型がスカラ・文字列なら非総称関数と同一の型付きゼロ定数を暗黙returnのブロック末尾へ格納する。
        // 未代入のままだとLLVM系は未初期化の戻り値スロットを返し、native -O0ではstring戻りがクラッシュする
        // ゼロ値は初期化子なしのTのローカルと同じ規則で選び、型引数のtypedef別名は実体の型へ、値enumはintへ解決する
        specialized->falloff_block = original_mir->falloff_block;
        if (specialized->falloff_block && specialized->return_local < specialized->locals.size()) {
            LoweringContext zero_ctx(specialized.get());
            zero_ctx.typedef_defs = typedef_defs_;
            zero_ctx.mir_enums = mir_enums_;
            auto zero = zero_ctx.zero_constant_for_specialized(
                specialized->locals[specialized->return_local].type);
            if (zero) {
                for (auto& block : specialized->basic_blocks) {
                    if (block && block->id == *specialized->falloff_block) {
                        block->statements.push_back(MirStatement::assign(
                            MirPlace{specialized->return_local},
                            MirRvalue::use(MirOperand::constant(std::move(*zero)))));
                        break;
                    }
                }
            }
        }

        // cm_slice_new の要素サイズ定数を置換後の宛先スライス型から再計算する。
        // ジェネリック関数のMIRは要素サイズを未解決のK（blob幅の既定値）で定数化しており、
        // 特殊化後もヘッダelem_sizeが誤ったままだと呼び出し側の静的ストライドと食い違い、
        // K[]戻り値の要素読みがずれる（交互にゴミ値が混入）。blob系push/getはサイズ非依存の
        // 呼び出し規約（アドレス渡し＋ヘッダelem_sizeバイトのインラインコピー）のため、
        // ヘッダサイズの補正だけで全経路が整合する
        for (auto& block : specialized->basic_blocks) {
            if (!block || !block->terminator)
                continue;
            if (block->terminator->kind != MirTerminator::Call)
                continue;
            auto& call_data = std::get<MirTerminator::CallData>(block->terminator->data);
            if (!call_data.func || call_data.func->kind != MirOperand::FunctionRef)
                continue;
            const std::string& slice_fn = std::get<std::string>(call_data.func->data);
            const bool is_slice_new = slice_fn == "cm_slice_new";
            const bool is_array_to_slice = slice_fn == "cm_array_to_slice";
            // 要素ポインタ取得の第3引数は範囲外・NULLスライス時の代替領域サイズで、宛先は要素型へのポインタ
            const bool is_elem_ptr = slice_fn == "cm_slice_elem_ptr_for_load" ||
                                     slice_fn == "cm_slice_elem_ptr_for_store";
            if (!is_slice_new && !is_array_to_slice && !is_elem_ptr)
                continue;
            // elem_size引数の位置: cm_slice_new(elem_size, cap)は第1引数、
            // cm_array_to_slice(ptr, len, elem_size)とcm_slice_elem_ptr_for_*(slice, index, elem_size)は第3引数
            const size_t size_arg_idx = is_slice_new ? 0 : 2;
            if (call_data.args.size() <= size_arg_idx || !call_data.destination)
                continue;
            // 宛先スライス型を解決する: 投影付きplace（self.tmp等のフィールド宛先）は最後の投影の
            // result_type / placeのtype、投影なしはローカル型を使う（いずれもmono置換済み）
            hir::TypePtr dest_type = nullptr;
            if (!call_data.destination->projections.empty()) {
                dest_type = call_data.destination->projections.back().result_type;
                if (!dest_type) {
                    dest_type = call_data.destination->type;
                }
            } else if (call_data.destination->local < specialized->locals.size()) {
                dest_type = specialized->locals[call_data.destination->local].type;
            }
            hir::TypePtr elem_type = nullptr;
            if (is_elem_ptr) {
                if (dest_type && dest_type->kind == hir::TypeKind::Pointer)
                    elem_type = dest_type->element_type;
            } else if (dest_type && dest_type->kind == hir::TypeKind::Array &&
                       !dest_type->array_size.has_value()) {
                elem_type = dest_type->element_type;
            }
            if (!elem_type)
                continue;
            int64_t stride = layout::slice_elem_stride_of(elem_type, [this](const hir::TypePtr& t) {
                return calculate_specialized_type_size(t);
            });
            if (is_elem_ptr) {
                // 代替領域サイズは大きい側が常に安全なため、lowering時の定数を下回る再計算値では上書きしない
                const auto& old_arg = call_data.args[size_arg_idx];
                if (old_arg && old_arg->kind == MirOperand::Constant) {
                    const auto& old_const = std::get<MirConstant>(old_arg->data);
                    if (const auto* old_size = std::get_if<int64_t>(&old_const.value)) {
                        stride = std::max(stride, *old_size);
                    }
                }
            }
            MirConstant stride_const;
            stride_const.value = stride;
            stride_const.type = hir::make_long();
            call_data.args[size_arg_idx] = MirOperand::constant(stride_const);
            debug_msg("MONO", "Recomputed " + slice_fn + " elem_size=" + std::to_string(stride) +
                                  " in specialized function " + specialized_name);
        }

        // メソッド呼び出しの self 引数に対する参照修正
        // 構造体メソッド呼び出しで、第1引数が値型の場合に &ref を追加
        for (auto& block : specialized->basic_blocks) {
            if (!block || !block->terminator)
                continue;
            if (block->terminator->kind != MirTerminator::Call)
                continue;

            auto& call_data = std::get<MirTerminator::CallData>(block->terminator->data);
            if (!call_data.func || call_data.func->kind != MirOperand::FunctionRef)
                continue;

            const auto& func_name_ref = std::get<std::string>(call_data.func->data);

            // 関数名が TypeName__method の形式かチェック
            auto dunder_pos = func_name_ref.find("__");
            if (dunder_pos == std::string::npos || call_data.args.empty())
                continue;

            // 型名を抽出
            std::string type_name = func_name_ref.substr(0, dunder_pos);

            // この型名に対応する構造体が存在するか確認（hir_struct_defsから）
            if (!hir_struct_defs || hir_struct_defs->find(type_name) == hir_struct_defs->end())
                continue;

            // 第1引数が値型（非ポインタ）かチェック
            auto& first_arg = call_data.args[0];
            if (!first_arg || first_arg->kind != MirOperand::Copy)
                continue;

            auto& place = std::get<MirPlace>(first_arg->data);
            if (place.local >= specialized->locals.size())
                continue;

            auto& local_type = specialized->locals[place.local].type;
            if (!local_type)
                continue;

            // 既にポインタ型ならスキップ
            if (local_type->kind == hir::TypeKind::Pointer)
                continue;

            // 構造体型またはエイリアス型であれば、参照を取る必要がある
            if (local_type->kind == hir::TypeKind::Struct ||
                local_type->kind == hir::TypeKind::TypeAlias || local_type->name == type_name ||
                local_type->name.find(type_name + "__") == 0) {
                // 新しいローカル変数を追加（ポインタ型）
                LocalId ref_id = static_cast<LocalId>(specialized->locals.size());
                std::string ref_name = "_ref_" + std::to_string(ref_id);
                auto ref_type = hir::make_pointer(local_type);
                specialized->locals.emplace_back(ref_id, ref_name, ref_type, false, false);

                // Ref文を追加
                auto ref_stmt = MirStatement::assign(MirPlace{ref_id},
                                                     MirRvalue::ref(place, false));  // 不変参照
                block->statements.push_back(std::move(ref_stmt));

                // 呼び出しの第1引数を参照に変更
                call_data.args[0] = MirOperand::copy(MirPlace{ref_id});

                debug_msg("MONO", "Added self-ref fixup for " + func_name_ref +
                                      " in specialized function " + specialized_name);
            }
        }

        // 特殊化関数内の自己再帰呼び出しを特殊化版に書き換え
        for (auto& block : specialized->basic_blocks) {
            if (!block || !block->terminator)
                continue;
            if (block->terminator->kind != MirTerminator::Call)
                continue;

            auto& call_data = std::get<MirTerminator::CallData>(block->terminator->data);
            if (!call_data.func || call_data.func->kind != MirOperand::FunctionRef)
                continue;

            auto& called_func_name = std::get<std::string>(call_data.func->data);

            // 自己再帰呼び出しのみを書き換え
            if (called_func_name == func_name) {
                call_data.func = MirOperand::function_ref(specialized_name);
                debug_msg("MONO",
                          "Rewrote recursive call: " + func_name + " -> " + specialized_name);
            }
        }

        // ========== デストラクタループ挿入（Vectorレイアウトの要素デストラクタ呼び出し） ==========
        // 要素dtorループは「先頭フィールド data: T* / 第2フィールド size: int」のVector実レイアウトを持つ総称構造体のdtorに限って本体の前に挿入する
        // この形状以外へ挿入すると、1フィールド構造体では存在しないフィールドへの不正GEPでLLVM検証が失敗する
        // 2フィールド以上の構造体ではフィールド値をサイズ/データポインタと誤読したdtor呼び出しでSIGSEGV・メモリ破壊になる
        const bool is_vector_layout_dtor = [&]() {
            if (specialized_name.find("__dtor") == std::string::npos || type_args.empty())
                return false;
            if (!hir_struct_defs || angle_pos == std::string::npos)
                return false;
            auto sit = hir_struct_defs->find(func_name.substr(0, angle_pos));
            if (sit == hir_struct_defs->end() || !sit->second)
                return false;
            const hir::HirStruct& self_def = *sit->second;
            if (self_def.generic_params.empty() || self_def.fields.size() < 2)
                return false;
            const auto& data_f = self_def.fields[0];
            const auto& size_f = self_def.fields[1];
            return data_f.name == "data" && data_f.type &&
                   data_f.type->kind == hir::TypeKind::Pointer && data_f.type->element_type &&
                   data_f.type->element_type->name == self_def.generic_params[0].name &&
                   size_f.name == "size" && size_f.type && size_f.type->kind == hir::TypeKind::Int;
        }();
        if (is_vector_layout_dtor) {
            // 要素型のデストラクタ名を型引数ツリーのシンボルキーから構築する
            // 要素の構造体正準キー（$）を関数名ドメイン（base__argkey）へ変換してdtor名を組む
            std::string element_type = arg_symbol_key(type_args[0]);
            std::string element_dtor_name = ast::typekey::spec_fn_prefix(element_type) + "__dtor";

            // 要素型にデストラクタが存在するかチェック
            bool has_element_dtor = false;
            for (const auto& func : program.functions) {
                if (func && func->name == element_dtor_name) {
                    has_element_dtor = true;
                    break;
                }
            }

            // M15: 要素型自身がジェネリック特殊化（Vector__int等）の場合、その特殊化デストラクタは
            // この時点では未生成のことがある。基底のジェネリックデストラクタ（Vector<T>__dtor）が
            // 存在すれば呼び出しを挿入してよい（不動点ループが本関数の呼び出しをスキャンして
            // 特殊化を連鎖生成するため、多段ネストの各段で要素データが解放される）
            if (!has_element_dtor && (element_type.find("__") != std::string::npos ||
                                      ast::typekey::is_encoded_key(element_type))) {
                std::string elem_base = ast::typekey::spec_base_name(element_type);
                for (const auto& func : program.functions) {
                    if (func && func->name.rfind(elem_base + "<", 0) == 0 &&
                        func->name.size() > 6 &&
                        func->name.substr(func->name.size() - 6) == "__dtor") {
                        has_element_dtor = true;
                        break;
                    }
                }
            }

            // デストラクタがある場合のみループを挿入
            if (has_element_dtor) {
                debug_msg("MONO", "Inserting destructor loop for " + specialized_name +
                                      " with element dtor " + element_dtor_name);

                // 元のentry blockを保存
                BlockId original_entry = specialized->entry_block;

                // 新しいローカル変数を追加
                LocalId loop_idx_id = static_cast<LocalId>(specialized->locals.size());
                specialized->locals.emplace_back(loop_idx_id, "_loop_idx", hir::make_ulong(), false,
                                                 false);

                LocalId elem_size_id = static_cast<LocalId>(specialized->locals.size());
                specialized->locals.emplace_back(elem_size_id, "_elem_size", hir::make_ulong(),
                                                 false, false);

                LocalId loop_cond_id = static_cast<LocalId>(specialized->locals.size());
                specialized->locals.emplace_back(loop_cond_id, "_loop_cond", hir::make_bool(),
                                                 false, false);

                // 要素型のポインタ型を作成
                auto element_type_ptr = make_type_from_name(element_type);
                auto element_ptr_type = hir::make_pointer(element_type_ptr);

                LocalId data_ptr_id = static_cast<LocalId>(specialized->locals.size());
                specialized->locals.emplace_back(data_ptr_id, "_data_ptr", element_ptr_type, false,
                                                 false);

                LocalId elem_ptr_id = static_cast<LocalId>(specialized->locals.size());
                specialized->locals.emplace_back(elem_ptr_id, "_elem_ptr", element_ptr_type, false,
                                                 false);

                // ブロックIDを割り当て（現在のサイズから順番に）
                BlockId loop_init_id = static_cast<BlockId>(specialized->basic_blocks.size());
                BlockId loop_header_id = loop_init_id + 1;
                BlockId loop_body_id = loop_init_id + 2;
                BlockId after_dtor_id = loop_init_id + 3;

                // ====== loop_init ブロック ======
                auto loop_init = std::make_unique<BasicBlock>(loop_init_id);

                // _loop_idx = 0
                MirConstant zero_const;
                zero_const.type = hir::make_ulong();
                zero_const.value = int64_t{0};
                loop_init->statements.push_back(MirStatement::assign(
                    MirPlace{loop_idx_id}, MirRvalue::use(MirOperand::constant(zero_const))));

                // _elem_size = (*self).size (field index 1 for Vector)
                // self は LocalId(1)
                // 注意: size フィールドは int 型なので、まずint型で読み込んでからulongにキャスト
                MirPlace self_place{LocalId(1)};
                MirPlace self_deref = self_place;
                self_deref.projections.push_back(PlaceProjection::deref());
                MirPlace size_field = self_deref;
                size_field.projections.push_back(PlaceProjection::field(1));  // size is field 1

                // int型の一時変数を作成してsizeを読み込む
                LocalId size_int_id = static_cast<LocalId>(specialized->locals.size());
                specialized->locals.emplace_back(size_int_id, "_size_int", hir::make_int(), false,
                                                 false);
                loop_init->statements.push_back(MirStatement::assign(
                    MirPlace{size_int_id}, MirRvalue::use(MirOperand::copy(size_field))));

                // int から ulong へのキャスト
                loop_init->statements.push_back(MirStatement::assign(
                    MirPlace{elem_size_id},
                    MirRvalue::cast(MirOperand::copy(MirPlace{size_int_id}), hir::make_ulong())));

                // _data_ptr = (*self).data (field index 0 for Vector)
                MirPlace data_field = self_deref;
                data_field.projections.push_back(PlaceProjection::field(0));  // data is field 0
                loop_init->statements.push_back(MirStatement::assign(
                    MirPlace{data_ptr_id}, MirRvalue::use(MirOperand::copy(data_field))));

                // goto loop_header
                loop_init->terminator = MirTerminator::goto_block(loop_header_id);
                loop_init->successors = {loop_header_id};
                specialized->basic_blocks.push_back(std::move(loop_init));

                // ====== loop_header ブロック ======
                auto loop_header = std::make_unique<BasicBlock>(loop_header_id);

                // _loop_cond = _loop_idx < _elem_size
                loop_header->statements.push_back(MirStatement::assign(
                    MirPlace{loop_cond_id},
                    MirRvalue::binary(MirBinaryOp::Lt, MirOperand::copy(MirPlace{loop_idx_id}),
                                      MirOperand::copy(MirPlace{elem_size_id}))));

                // switch_int _loop_cond: true -> loop_body, false -> original_entry
                loop_header->terminator = MirTerminator::switch_int(
                    MirOperand::copy(MirPlace{loop_cond_id}),
                    {{1, loop_body_id}},  // true -> loop_body
                    original_entry        // false -> original_entry (free処理など)
                );
                loop_header->successors = {loop_body_id, original_entry};
                specialized->basic_blocks.push_back(std::move(loop_header));

                // ====== loop_body ブロック ======
                auto loop_body = std::make_unique<BasicBlock>(loop_body_id);

                // _elem_ptr = &(_data_ptr[_loop_idx]) using PlaceProjection::index
                MirPlace indexed_elem{data_ptr_id};
                indexed_elem.projections.push_back(PlaceProjection::deref());
                indexed_elem.projections.push_back(PlaceProjection::index(loop_idx_id));
                loop_body->statements.push_back(MirStatement::assign(
                    MirPlace{elem_ptr_id}, MirRvalue::ref(indexed_elem, false)  // immutable ref
                    ));

                // Call element_dtor(_elem_ptr) -> after_dtor
                auto dtor_call_term = std::make_unique<MirTerminator>();
                dtor_call_term->kind = MirTerminator::Call;
                std::vector<MirOperandPtr> dtor_args;
                dtor_args.push_back(MirOperand::copy(MirPlace{elem_ptr_id}));
                dtor_call_term->data = MirTerminator::CallData{
                    MirOperand::function_ref(element_dtor_name),
                    std::move(dtor_args),
                    std::nullopt,  // 戻り値なし（void）
                    after_dtor_id,
                    std::nullopt,  // unwind無し
                    "",
                    "",
                    false  // 通常の関数呼び出し
                };
                loop_body->terminator = std::move(dtor_call_term);
                loop_body->successors = {after_dtor_id};
                specialized->basic_blocks.push_back(std::move(loop_body));

                // ====== after_dtor ブロック ======
                auto after_dtor = std::make_unique<BasicBlock>(after_dtor_id);

                // _loop_idx = _loop_idx + 1
                MirConstant one_const;
                one_const.type = hir::make_ulong();
                one_const.value = int64_t{1};
                after_dtor->statements.push_back(MirStatement::assign(
                    MirPlace{loop_idx_id},
                    MirRvalue::binary(MirBinaryOp::Add, MirOperand::copy(MirPlace{loop_idx_id}),
                                      MirOperand::constant(one_const))));

                // goto loop_header
                after_dtor->terminator = MirTerminator::goto_block(loop_header_id);
                after_dtor->successors = {loop_header_id};
                specialized->basic_blocks.push_back(std::move(after_dtor));

                // entry_blockをloop_initに変更
                specialized->entry_block = loop_init_id;

                debug_msg("MONO", "Destructor loop inserted: entry_block now " +
                                      std::to_string(loop_init_id) + ", blocks=" +
                                      std::to_string(specialized->basic_blocks.size()));
            }
        }

        // 置換完了の検証（monomorphization-typed-instantiation 第3段）:
        // 生成した特殊化関数のローカル型に未置換のジェネリック型パラメータが残っていないことを検査する。
        // 残存は無置換特殊化（N2の根因）であり、警告出力でテストスイートが検出する
        for (size_t li = 0; li < specialized->locals.size(); ++li) {
            const auto& lt = specialized->locals[li].type;
            if (lt && tree_has_generic_param(lt)) {
                std::fprintf(stderr,
                             "[MONO] WARNING: unsubstituted generic type remains in %s "
                             "(local %zu '%s': %s)\n",
                             specialized_name.c_str(), li, specialized->locals[li].name.c_str(),
                             get_type_name(lt).c_str());
            }
        }

        // 特殊化後の正準化: 総称本体の生Eq/Neはローワ時に型がT（未確定）でHIRの脱糖対象外のため、
        // 型確定後のここでユニオン=タグ+ペイロード比較・動的スライス=内容比較（cm_slice_equal）へ書き換える。
        // 放置すると生MIR Eqがcodegenでタグのみ比較/strcmp扱いになり、無言の誤値・境界外アクセスになる。
        // 同様にジェネリック関数の本体のT op リテラルの比較（x < 0等）は型検査が昇格Castを挿入できないため、浮動小数と整数の混在が確定した特殊化で整数側を昇格する
        // 初期化子なしで宣言したTのローカルへのゼロ値マーカーも、ここで置換後の型の型別ゼロ値へ確定させる
        canonicalize_specialized_function(*specialized);
        program.functions.push_back(std::move(specialized));
        // 呼び出しサイトの書き換えは生成済みの特殊化への要求と合わせてrewrite_generic_callsが一括で行う
    }
}

// 単相化で型が確定したローカルを引数に取るprintln/print系呼び出しのディスパッチを選び直す（N2）。
// println(first_of(s))のようにT型のまま既定のcm_println_intへloweringされた呼び出しが対象
void Monomorphization::fixup_println_dispatch(MirFunction* caller, LocalId local_id) {
    if (!caller || local_id >= caller->locals.size() || !caller->locals[local_id].type) {
        return;
    }
    const auto kind = caller->locals[local_id].type->kind;
    std::string suffix;
    switch (kind) {
        case hir::TypeKind::String:
            suffix = "string";
            break;
        case hir::TypeKind::Double:
        case hir::TypeKind::Float:
            suffix = "double";
            break;
        case hir::TypeKind::Long:
        case hir::TypeKind::ISize:
            suffix = "long";
            break;
        case hir::TypeKind::ULong:
        case hir::TypeKind::USize:
            suffix = "ulong";
            break;
        case hir::TypeKind::UInt:
            suffix = "uint";
            break;
        case hir::TypeKind::Bool:
            suffix = "bool";
            break;
        default:
            return;  // int系はそのまま
    }
    for (auto& block : caller->basic_blocks) {
        if (!block || !block->terminator || block->terminator->kind != MirTerminator::Call) {
            continue;
        }
        auto& cd = std::get<MirTerminator::CallData>(block->terminator->data);
        if (!cd.func || cd.func->kind != MirOperand::FunctionRef || cd.args.size() != 1) {
            continue;
        }
        const auto& cname = std::get<std::string>(cd.func->data);
        if (cname != "cm_println_int" && cname != "cm_print_int") {
            continue;
        }
        const auto& arg = cd.args[0];
        if (!arg || (arg->kind != MirOperand::Copy && arg->kind != MirOperand::Move)) {
            continue;
        }
        const auto* pl = std::get_if<MirPlace>(&arg->data);
        if (!pl || pl->local != local_id || !pl->projections.empty()) {
            continue;
        }
        const std::string prefix = (cname == "cm_println_int") ? "cm_println_" : "cm_print_";
        cd.func = MirOperand::function_ref(prefix + suffix);
        debug_msg("MONO", "Fixed println dispatch for local " + std::to_string(local_id) + " -> " +
                              prefix + suffix);
    }
}

// ジェネリック関数を削除
void Monomorphization::cleanup_generic_functions(
    MirProgram& program, const std::unordered_set<std::string>& generic_funcs) {
    // ジェネリック関数を削除（特殊化されたものに置き換えられたため）
    auto it = program.functions.begin();
    while (it != program.functions.end()) {
        bool should_remove = false;
        if (*it) {
            const std::string& func_name = (*it)->name;
            // 1. 明示的なジェネリック関数リストに含まれる
            if (generic_funcs.count(func_name) > 0) {
                should_remove = true;
            }
            // 2. 関数名に未置換の型パラメータパターン(__T__)が含まれる
            // 例: Queue__T__clear, Container__T__method
            else if (func_name.find("__T__") != std::string::npos ||
                     func_name.find("__K__") != std::string::npos ||
                     func_name.find("__V__") != std::string::npos) {
                should_remove = true;
                debug_msg("MONO", "Removing unspecialized generic function: " + func_name);
            }
            // 3. 総称演算子impl原本（Foo<T>__op_eq等。特殊化済みで到達不能）。
            // ジェネリック関数集合(generic_funcs)はhir_functions由来で演算子を含まないため個別に除去する
            else if (func_name.find('<') != std::string::npos &&
                     func_name.find(">__op_") != std::string::npos) {
                should_remove = true;
                debug_msg("MONO", "Removing unspecialized generic operator: " + func_name);
            }
        }
        if (should_remove) {
            debug_msg("MONO", "Removing generic function: " + (*it)->name);
            it = program.functions.erase(it);
        } else {
            ++it;
        }
    }
}

// 生成済み構造体特殊化を起点に、総称演算子implの特殊化要求を種蒔きする。
// 演算子（==/<等）の呼び出しは生のBinaryOpのままPass 6まで残り、scan_generic_callsに現れない。
// そのため呼び出しサイト駆動では特殊化できず、構造体特殊化集合（Foo__int等）から要求を組み立てる
void Monomorphization::seed_operator_specializations(MirProgram& program, SpecRequests& needed) {
    // 総称演算子impl関数（名前に'<'と">__op_"を含む）を基底名・接尾辞で収集する
    struct GenOp {
        std::string func_name;  // 例: Foo<T>__op_eq
        std::string base;       // 例: Foo
        std::string suffix;     // 例: op_eq
    };
    std::vector<GenOp> gen_ops;
    for (const auto& func : program.functions) {
        if (!func)
            continue;
        const std::string& n = func->name;
        auto lt = n.find('<');
        auto op_pos = n.find(">__op_");
        if (lt == std::string::npos || op_pos == std::string::npos)
            continue;
        // ">__op_" の ">__" 3文字を飛ばした残り("op_...")が接尾辞
        gen_ops.push_back({n, n.substr(0, lt), n.substr(op_pos + 3)});
    }
    if (gen_ops.empty())
        return;

    // 演算子接尾辞→impl_infoキー（Pass 6のrewrite_struct_comparison_operatorsが引き当てる名称）
    auto op_kind_of = [](const std::string& suffix) -> std::string {
        static const std::unordered_map<std::string, std::string> kMap = {
            {"op_eq", "Eq"},         {"op_lt", "Ord"},        {"op_add", "Add"},
            {"op_sub", "Sub"},       {"op_mul", "Mul"},       {"op_div", "Div"},
            {"op_mod", "Mod"},       {"op_bitand", "BitAnd"}, {"op_bitor", "BitOr"},
            {"op_bitxor", "BitXor"}, {"op_shl", "Shl"},       {"op_shr", "Shr"}};
        auto it = kMap.find(suffix);
        return it != kMap.end() ? it->second : std::string();
    };

    for (const auto& struct_name : generated_struct_specializations) {
        // 特殊化構造体名（Foo__int / Foo$1$...）を基底名+型引数ツリーへ復元する
        auto decoded = decode_type_name(struct_name);
        if (!decoded || decoded->type_args.empty())
            continue;
        for (const auto& go : gen_ops) {
            if (go.base != decoded->name)
                continue;
            std::string kind = op_kind_of(go.suffix);
            if (kind.empty())
                continue;
            std::string spec_name = make_specialized_name(go.func_name, decoded->type_args);
            // 固定点反復での重複種蒔きを防ぐ（生成済み判定は駆動側のall_generatedが担う）
            if (!seeded_operator_specs_.insert(spec_name).second)
                continue;
            SpecRequest& req = needed[spec_name];
            if (req.generic_name.empty()) {
                req.generic_name = go.func_name;
                req.type_args = decoded->type_args;
            }
            // MirLoweringがモノモーフ化後にimpl_info[struct_name][kind]=spec_nameとして登録する
            specialized_operators_.push_back({struct_name, kind, spec_name});
            debug_msg("MONO", "Seeded operator specialization: " + spec_name + " for struct " +
                                  struct_name + " (" + kind + ")");
        }
    }
}

// ============================================================
// 旧実装（インターフェース特殊化用）- 互換性のため残す
// ============================================================

void Monomorphization::scan_function_calls(
    MirFunction* func, const std::string& /* caller_name */,
    const std::unordered_map<std::string, const hir::HirFunction*>& /* hir_functions */,
    std::unordered_map<std::string, std::vector<std::tuple<std::string, size_t, std::string>>>&
    /* needed */) {
    if (!func)
        return;
    // 旧実装は使用しない
}

void Monomorphization::generate_specializations(
    MirProgram& /* program */,
    const std::unordered_map<std::string, const hir::HirFunction*>& /* hir_functions */,
    const std::unordered_map<
        std::string, std::vector<std::tuple<std::string, size_t, std::string>>>& /* needed */) {
    // 旧実装は使用しない
}

MirFunctionPtr Monomorphization::generate_specialized_function(
    const hir::HirFunction& /* original */, const std::string& /* actual_type */,
    size_t /* param_idx */) {
    return nullptr;  // 旧実装は使用しない
}

void Monomorphization::cleanup_generic_functions(
    MirProgram& /* program */,
    const std::unordered_map<
        std::string, std::vector<std::tuple<std::string, size_t, std::string>>>& /* needed */) {
    // 旧実装は使用しない
}

}  // namespace cm::mir
