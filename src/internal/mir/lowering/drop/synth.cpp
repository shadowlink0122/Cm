// MIR lowering - 集約の破棄グルー関数の合成（非総称構造体・タグ付きenum）
//
// 構造体の破棄は「明示dtorの本体 → フィールドを宣言の逆順に破棄」の順（C++のメンバ破棄順）で行う。
// 明示dtorを持たない構造体は内包値の破棄だけを行うグルー関数<型>__dtorを合成し、明示dtorを持つ構造体は本体の全return直前へフィールドの破棄を連結する。
// タグ付きenumはタグで分岐して現在の変種のペイロードを破棄する__TaggedUnion_<enum>__dtorを合成する

#include "internal/base/mangle.hpp"
#include "internal/mir/lowering/drop/glue.hpp"
#include "internal/mir/lowering/lowering.hpp"

#include <algorithm>
#include <memory>
#include <string>
#include <unordered_set>
#include <utility>
#include <vector>

namespace cm::mir {

namespace {

constexpr const char* kTaggedUnionPrefix = "__TaggedUnion_";

// 構造体のフィールドを宣言の逆順に破棄する（selfは構造体へのポインタ）
void emit_field_drops(LoweringContext& ctx, LocalId self_local, const hir::HirStruct& st) {
    for (size_t i = st.fields.size(); i-- > 0;) {
        const auto& field = st.fields[i];
        auto name = drop::drop_name_of(ctx, field.type);
        if (!name) {
            continue;
        }
        MirPlace place{self_local};
        place.projections.push_back(PlaceProjection::deref());
        place.projections.push_back(PlaceProjection::field(static_cast<FieldId>(i)));
        drop::emit_drop_place(ctx, place, field.type, *name);
    }
}

// self（指定型へのポインタ）を唯一の引数に持つvoid関数の骨組みを作る
std::unique_ptr<MirFunction> make_drop_function(const std::string& name,
                                                const hir::TypePtr& self_type) {
    auto func = std::make_unique<MirFunction>();
    func->name = name;
    // パラメータ=ローカル1..Nの規約（LLVM側のself判定が前提とする）に合わせて戻り値ローカルを0番に置く
    func->return_local = func->add_local("@return", hir::make_void(), true, false);
    LocalId self_local = func->add_local("self", hir::make_pointer(self_type), false, true);
    func->arg_locals.push_back(self_local);
    func->entry_block = func->add_block();
    return func;
}

}  // namespace

void MirLowering::setup_drop_context(LoweringContext& ctx) {
    ctx.enum_defs = &enum_defs;
    ctx.typedef_defs = &typedef_defs;
    ctx.struct_defs = &struct_defs;
    ctx.interface_names = &interface_names;
    ctx.hir_func_defs = &hir_functions;
    ctx.interface_method_returns = &interface_method_returns_;
    ctx.tagged_union_names = &tagged_union_names;
    ctx.mir_enums = &mir_program.enums;
    ctx.global_const_values = &global_const_values;
    for (const auto& type_name : types_with_destructor) {
        ctx.register_type_with_destructor(type_name);
    }
}

void MirLowering::register_drop_glue_types() {
    MirFunction scratch;
    LoweringContext ctx(&scratch);
    setup_drop_context(ctx);
    const std::unordered_set<std::string> explicit_dtors = types_with_destructor;

    auto add_type = [&](const std::string& type_name) {
        types_with_destructor.insert(type_name);
        ctx.register_type_with_destructor(type_name);
    };

    // 内包値の破棄が必要な型が増えなくなるまで繰り返す（構造体・enumの入れ子は外側へ伝播する）
    bool changed = true;
    while (changed) {
        changed = false;
        for (const auto& [name, st] : struct_defs) {
            if (!st || !st->generic_params.empty() || st->is_extern || ctx.has_destructor(name)) {
                continue;
            }
            for (const auto& field : st->fields) {
                if (drop::drop_name_of(ctx, field.type)) {
                    add_type(name);
                    drop_glue_structs_.push_back(name);
                    changed = true;
                    break;
                }
            }
        }
        for (const auto& en : mir_program.enums) {
            if (!en || !en->generic_params.empty() || !en->is_tagged_union()) {
                continue;
            }
            const std::string union_name = kTaggedUnionPrefix + en->name;
            if (ctx.has_destructor(union_name)) {
                continue;
            }
            for (const auto& member : en->members) {
                if (!member.fields.empty() && drop::drop_name_of(ctx, member.fields[0].second)) {
                    add_type(union_name);
                    drop_glue_enums_.push_back(en->name);
                    changed = true;
                    break;
                }
            }
        }
    }

    // 明示dtorを持ちフィールドの破棄が必要な構造体は本体の後へフィールドの破棄を連結する
    for (const auto& [name, st] : struct_defs) {
        if (!st || !st->generic_params.empty() || !explicit_dtors.count(name)) {
            continue;
        }
        for (const auto& field : st->fields) {
            if (drop::drop_name_of(ctx, field.type)) {
                drop_chain_structs_.push_back(name);
                break;
            }
        }
    }

    // 生成順を決定的にする（unordered_mapの走査順に依存させない）
    std::sort(drop_glue_structs_.begin(), drop_glue_structs_.end());
    std::sort(drop_chain_structs_.begin(), drop_chain_structs_.end());
    std::sort(drop_glue_enums_.begin(), drop_glue_enums_.end());
}

void MirLowering::synthesize_drop_glue() {
    auto find_struct_decl = [&](const std::string& name) -> const MirStruct* {
        for (const auto& s : mir_program.structs) {
            if (s && s->name == name) {
                return s.get();
            }
        }
        return nullptr;
    };

    // 明示dtorを持たない構造体: フィールドだけを破棄するグルー関数を合成する
    for (const auto& name : drop_glue_structs_) {
        auto it = struct_defs.find(name);
        if (it == struct_defs.end() || !it->second) {
            continue;
        }
        auto func = make_drop_function(mangle::dtor_name(name), hir::make_named(name));
        if (const auto* decl = find_struct_decl(name)) {
            func->module_path = decl->module_path;
            func->source_file = decl->source_file;
            func->is_export = decl->is_export;
        }
        LoweringContext ctx(func.get());
        setup_drop_context(ctx);
        ctx.switch_to_block(func->entry_block);
        emit_field_drops(ctx, func->arg_locals[0], *it->second);
        ctx.set_terminator(MirTerminator::return_value());
        mir_program.functions.push_back(std::move(func));
    }

    // 明示dtorを持つ構造体: 本体の全returnをフィールド破棄ブロックへ付け替える
    for (const auto& name : drop_chain_structs_) {
        auto it = struct_defs.find(name);
        if (it == struct_defs.end() || !it->second) {
            continue;
        }
        const std::string dtor = mangle::dtor_name(name);
        MirFunction* func = nullptr;
        for (const auto& f : mir_program.functions) {
            if (f && f->name == dtor && !f->arg_locals.empty()) {
                func = f.get();
                break;
            }
        }
        if (!func) {
            continue;
        }
        LoweringContext ctx(func);
        setup_drop_context(ctx);
        const size_t body_blocks = func->basic_blocks.size();
        BlockId chain = ctx.new_block();
        for (size_t b = 0; b < body_blocks; ++b) {
            auto* block = func->basic_blocks[b].get();
            if (block && block->terminator && block->terminator->kind == MirTerminator::Return) {
                block->set_terminator(MirTerminator::goto_block(chain));
            }
        }
        ctx.switch_to_block(chain);
        emit_field_drops(ctx, func->arg_locals[0], *it->second);
        ctx.set_terminator(MirTerminator::return_value());
    }

    // タグ付きenum: 現在の変種のペイロードを破棄する関数を合成する
    for (const auto& enum_name : drop_glue_enums_) {
        const MirEnum* en = nullptr;
        for (const auto& e : mir_program.enums) {
            if (e && e->name == enum_name) {
                en = e.get();
                break;
            }
        }
        if (!en) {
            continue;
        }
        const std::string union_name = kTaggedUnionPrefix + enum_name;
        auto func = make_drop_function(mangle::dtor_name(union_name), hir::make_named(union_name));
        func->module_path = en->module_path;
        func->source_file = en->source_file;
        func->is_export = en->is_export;
        LoweringContext ctx(func.get());
        setup_drop_context(ctx);
        ctx.switch_to_block(func->entry_block);
        const LocalId self_local = func->arg_locals[0];

        // タグ（field 0）を読む
        LocalId tag = ctx.new_temp(hir::make_int());
        MirPlace tag_place{self_local};
        tag_place.projections.push_back(PlaceProjection::deref());
        tag_place.projections.push_back(PlaceProjection::field(0));
        ctx.push_statement(
            MirStatement::assign(MirPlace{tag}, MirRvalue::use(MirOperand::copy(tag_place))));

        BlockId dispatch = ctx.current_block;
        BlockId exit = ctx.new_block();
        std::vector<std::pair<int64_t, BlockId>> targets;
        for (const auto& member : en->members) {
            if (member.fields.empty()) {
                continue;
            }
            const hir::TypePtr& payload_type = member.fields[0].second;
            auto payload_name = drop::drop_name_of(ctx, payload_type);
            if (!payload_name) {
                continue;
            }
            BlockId arm = ctx.new_block();
            targets.emplace_back(member.tag_value, arm);
            ctx.switch_to_block(arm);
            // ペイロード（field 1）を変種の型で取り出して破棄する（ペイロード領域は型を持たないバイト列のため型付きの値として読む）
            LocalId payload = ctx.new_temp(payload_type);
            MirPlace payload_place{self_local};
            payload_place.projections.push_back(PlaceProjection::deref());
            payload_place.projections.push_back(PlaceProjection::field(1));
            ctx.push_statement(MirStatement::assign(
                MirPlace{payload}, MirRvalue::use(MirOperand::copy(payload_place))));
            drop::emit_drop_place(ctx, MirPlace{payload}, payload_type, *payload_name);
            ctx.set_terminator(MirTerminator::goto_block(exit));
        }
        ctx.switch_to_block(dispatch);
        ctx.set_terminator(
            MirTerminator::switch_int(MirOperand::copy(MirPlace{tag}), std::move(targets), exit));
        ctx.switch_to_block(exit);
        ctx.set_terminator(MirTerminator::return_value());
        mir_program.functions.push_back(std::move(func));
    }
}

}  // namespace cm::mir
