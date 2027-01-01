// 単相化 - プログラム全体の単相化を駆動するエントリポイント

#include "internal/base/debug.hpp"
#include "internal/base/target.hpp"
#include "internal/mir/lowering/layout.hpp"
#include "internal/mir/lowering/mono/internal.hpp"
#include "internal/mir/lowering/mono/monomorphization.hpp"
#include "internal/mir/lowering/mono/utils.hpp"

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

// タグ付きユニオンのペイロード実需要を集計する。
// 総称enum（Option<T>等）はcodegenで1個の共有型 {i32, [N x i8]} になるが、Nは定義（未置換のT）から
// 計算されるため、fat pointerや大型構造体の実体化でペイロードが溢れてスタック・隣接ローカルを破壊していた。
// ペイロードフィールド（.1）への格納と取り出しの実型サイズを全関数から集計し、下限としてMirEnumへ記録する
void Monomorphization::record_payload_demands(MirProgram& program) {
    // place終端が.1（ペイロード）で、その基底がタグ付きユニオンならenum定義を返す
    auto enum_of_payload_place = [&](const MirFunction& func, const MirPlace& pl) -> MirEnum* {
        if (pl.projections.empty()) {
            return nullptr;
        }
        const auto& last = pl.projections.back();
        if (last.kind != ProjectionKind::Field || last.field_id != 1) {
            return nullptr;
        }
        hir::TypePtr base_t;
        if (pl.projections.size() >= 2) {
            base_t = pl.projections[pl.projections.size() - 2].result_type;
        } else if (pl.local < func.locals.size()) {
            base_t = func.locals[pl.local].type;
        }
        if (base_t && base_t->kind == hir::TypeKind::Pointer && base_t->element_type) {
            base_t = base_t->element_type;
        }
        if (!base_t || base_t->kind != hir::TypeKind::Struct) {
            return nullptr;
        }
        const MirEnum* e = layout::find_tagged_enum_def(&program.enums, base_t->name);
        if (!e || !e->is_tagged_union()) {
            return nullptr;
        }
        return const_cast<MirEnum*>(e);
    };
    // オペランドの値型を解決する（明示型 → place投影の結果型 → 基底ローカル型 → 定数型）
    auto type_of_operand = [&](const MirFunction& func, const MirOperandPtr& op) -> hir::TypePtr {
        if (!op) {
            return nullptr;
        }
        if (op->type) {
            return op->type;
        }
        if (op->kind == MirOperand::Copy || op->kind == MirOperand::Move) {
            if (const auto* p = std::get_if<MirPlace>(&op->data)) {
                if (!p->projections.empty()) {
                    return p->projections.back().result_type;
                }
                if (p->local < func.locals.size()) {
                    return func.locals[p->local].type;
                }
            }
        } else if (op->kind == MirOperand::Constant) {
            if (const auto* c = std::get_if<MirConstant>(&op->data)) {
                return c->type;
            }
        }
        return nullptr;
    };
    auto bump = [&](MirEnum* e, const hir::TypePtr& t) {
        if (!e || !t) {
            return;
        }
        const int64_t need = calculate_specialized_type_size(t);
        if (need > 0 && need > static_cast<int64_t>(e->payload_demand)) {
            e->payload_demand = static_cast<uint32_t>(need);
        }
    };
    for (auto& func : program.functions) {
        if (!func) {
            continue;
        }
        for (auto& block : func->basic_blocks) {
            if (!block) {
                continue;
            }
            for (auto& stmt : block->statements) {
                if (!stmt || stmt->kind != MirStatement::Assign) {
                    continue;
                }
                auto* ad = std::get_if<MirStatement::AssignData>(&stmt->data);
                if (!ad || !ad->rvalue) {
                    continue;
                }
                // 格納: <tagged union>.1 = rvalue（格納値の型が需要）
                if (MirEnum* e = enum_of_payload_place(*func, ad->place)) {
                    if (ad->rvalue->kind == MirRvalue::Use) {
                        auto& ud = std::get<MirRvalue::UseData>(ad->rvalue->data);
                        bump(e, type_of_operand(*func, ud.operand));
                    }
                    continue;
                }
                // 取り出し: dest = <tagged union>.1（取り出し先の型が需要）
                if (ad->rvalue->kind == MirRvalue::Use) {
                    auto& ud = std::get<MirRvalue::UseData>(ad->rvalue->data);
                    if (ud.operand && (ud.operand->kind == MirOperand::Copy ||
                                       ud.operand->kind == MirOperand::Move)) {
                        if (const auto* p = std::get_if<MirPlace>(&ud.operand->data)) {
                            if (MirEnum* e = enum_of_payload_place(*func, *p)) {
                                hir::TypePtr dest_t;
                                if (!ad->place.projections.empty()) {
                                    dest_t = ad->place.projections.back().result_type;
                                } else if (ad->place.local < func->locals.size()) {
                                    dest_t = func->locals[ad->place.local].type;
                                }
                                bump(e, dest_t);
                            }
                        }
                    }
                }
            }
        }
    }
}

// プログラム全体のモノモーフィゼーション（1パス実行）
void Monomorphization::monomorphize(
    MirProgram& program,
    const std::unordered_map<std::string, const hir::HirFunction*>& hir_functions,
    const std::unordered_map<std::string, const hir::HirStruct*>& hir_structs,
    const std::unordered_set<std::string>& iface_names) {
    hir_funcs = &hir_functions;
    hir_struct_defs = &hir_structs;
    // ユニオンtypedefの実体解決用（特殊化キーのtypedef同一視。normalize_spec_arg_treeが参照する）
    typedef_defs_ = &program.typedef_defs;
    // タグ付きユニオンのペイロードサイズ計算用（特殊化内のスライス要素ストライド再計算が参照する）
    mir_enums_ = &program.enums;
    // インターフェイス名（特殊化型サイズ計算のfat pointer判定用）
    interface_names = iface_names;

    // 構造体のモノモーフィゼーション（関数より先に実行、1回のみ）
    monomorphize_structs(program);

    // ジェネリック関数を特定
    std::unordered_set<std::string> generic_funcs;
    for (const auto& [name, func] : hir_functions) {
        if (!func)
            continue;
        bool is_generic = !func->generic_params.empty() || name.find('<') != std::string::npos;
        if (is_generic) {
            generic_funcs.insert(name);
            debug_msg("MONO", "Found generic function: " + name + " with " +
                                  std::to_string(func->generic_params.size()) + " type params" +
                                  (name.find('<') != std::string::npos ? " (impl method)" : ""));
        }
    }

    // 総称演算子impl（impl<T> Foo<T> for Eq { operator ... }）はHIR関数を持たずgeneric_funcsに含まれない。
    // 演算子implだけを持つプログラム（総称関数が無い）でも種蒔き経路を回すため、その有無を別途判定する
    bool has_generic_operator_impl = false;
    for (const auto& func : program.functions) {
        if (func && func->name.find('<') != std::string::npos &&
            func->name.find(">__op_") != std::string::npos) {
            has_generic_operator_impl = true;
            break;
        }
    }

    if (generic_funcs.empty() && !has_generic_operator_impl) {
        debug_msg("MONO", "No generic functions found");
        // 総称関数が無くてもOption/Result等の組み込み総称enumは使われるため、ペイロード需要は常に集計する
        record_payload_demands(program);
        fix_struct_method_self_args(program);
        return;
    }

    for (const auto& gf : generic_funcs) {
        debug_msg("MONO", "Generic func in set: " + gf);
    }

    // モノモーフィゼーションを不動点まで反復する。
    // 1パス目: 全関数をスキャン。以降のパス: 直前に新規生成された特殊化関数のみスキャンし、
    // その本体から芋づる式に必要になる特殊化を生成する（メソッドチェーン A->B->C... の深さに依らず全て生成）。
    // 新規特殊化が無くなれば下の new_needed.empty() で抜ける。上限は暴走防止の安全弁（実コードのネスト深度を大きく超える）。
    std::unordered_set<std::string> all_generated;
    // 生成した特殊化名から総称シンボル名への対応（総称パラメータの値渡し引数のcallee所有破棄の判定に使う）
    std::map<std::string, std::string> generated_generic_names;
    const int MAX_PASSES = 64;

    for (int pass = 0; pass < MAX_PASSES; ++pass) {
        SpecRequests needed;

        for (auto& func : program.functions) {
            if (!func)
                continue;
            // 2パス目: 新規生成された特殊化関数のみスキャン
            if (pass > 0 && all_generated.count(func->name) == 0)
                continue;
            // 総称本体そのものはスキャンしない。総称本体内の総称呼び出しは型パラメータが未確定で
            // 推論が既定intへ退化した偽リクエストを作り、その即時書き換えがclone前の総称本体を汚染する
            // （呼び出し先は特殊化された呼び出し元を次パスで走査したときに正しい実型で要求される）
            if (generic_funcs.count(func->name) > 0)
                continue;
            scan_generic_calls(func.get(), generic_funcs, hir_functions, needed);
        }

        // 総称演算子impl（impl<T> Foo<T> for Eq { operator ... }）の特殊化を種蒔きする。
        // 演算子呼び出しは生のBinaryOpのままでスキャンに現れないため、構造体特殊化集合を起点に要求を作る。
        // 固定点内で呼ぶことで、後続パスで新たに現れる構造体特殊化にも追随する
        seed_operator_specializations(program, needed);

        // 生成は未生成の特殊化だけに絞る（キー=特殊化シンボル名）
        SpecRequests new_needed;
        for (const auto& [spec_name, req] : needed) {
            if (all_generated.count(spec_name) == 0) {
                new_needed.emplace(spec_name, req);
            }
        }

        if (!new_needed.empty()) {
            debug_msg("MONO", "Pass " + std::to_string(pass) + ": " +
                                  std::to_string(new_needed.size()) + " specializations");

            generate_generic_specializations(program, hir_functions, new_needed);

            for (const auto& [spec_name, req] : new_needed) {
                all_generated.insert(spec_name);
                generated_generic_names.emplace(spec_name, req.generic_name);
            }
        }

        // 呼び出しサイトの書き換えは、特殊化が今回生成されたか先行パスで生成済みかに依らず全要求へ行う。
        // 生成済みの要求を除外すると、後のパスで生成した特殊化の本体から既存の特殊化への呼び出しが総称名のまま残る
        rewrite_generic_calls(program, needed);

        if (new_needed.empty()) {
            debug_msg("MONO", "Pass " + std::to_string(pass) + ": No new specializations needed");
            break;
        }
    }

    // 特殊化関数の実型が出揃った後にタグ付きユニオンのペイロード需要を集計する
    record_payload_demands(program);
    fix_struct_method_self_args(program);
    // 呼び出しサイトの書き換えが出揃った後に、総称パラメータの値渡し引数のcallee所有破棄を確定して挿入する
    insert_owned_param_drops(program, generic_funcs, generated_generic_names);
    cleanup_generic_functions(program, generic_funcs);
}

}  // namespace cm::mir
