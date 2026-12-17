// MIR lowering - 代入で上書きされる旧値の破棄（overwrite.hpp）の実装

#include "internal/mir/lowering/drop/overwrite.hpp"

#include "internal/mir/lowering/drop/glue.hpp"

#include <cctype>
#include <string>

namespace cm::mir::drop {

namespace {

// 関数名がコンストラクタ（Type__ctor・Type__ctor_N）か
bool is_constructor_name(const std::string& name) {
    const auto pos = name.rfind("__ctor");
    if (pos == std::string::npos) {
        return false;
    }
    const size_t rest = pos + 6;
    if (rest == name.size()) {
        return true;
    }
    if (name[rest] != '_' || rest + 1 == name.size()) {
        return false;
    }
    for (size_t i = rest + 1; i < name.size(); ++i) {
        if (!std::isdigit(static_cast<unsigned char>(name[i]))) {
            return false;
        }
    }
    return true;
}

// ローカルが現在の関数のselfパラメータ（ポインタ渡しのレシーバ）か
bool is_receiver_self(LoweringContext& ctx, LocalId local) {
    auto self_local = ctx.resolve_variable("self");
    if (!self_local || *self_local != local || local >= ctx.func->locals.size()) {
        return false;
    }
    bool is_arg = false;
    for (LocalId arg : ctx.func->arg_locals) {
        if (arg == local) {
            is_arg = true;
            break;
        }
    }
    const auto& t = ctx.func->locals[local].type;
    return is_arg && t && t->kind == hir::TypeKind::Pointer;
}

// 場所の経路が所有者の破棄対象だけを辿るか（非総称構造体のフィールドと固定長配列の要素、先頭のselfのポインタ先のみ）。
// ポインタの添字（p[i]・self.data[i]）やそれ以外のポインタ先は未初期化メモリの可能性があり、所有者も破棄しないため対象外
bool is_owned_path(LoweringContext& ctx, const MirPlace& place) {
    if (place.local >= ctx.func->locals.size()) {
        return false;
    }
    hir::TypePtr cur = ctx.resolve_typedef(ctx.func->locals[place.local].type);
    for (size_t i = 0; i < place.projections.size(); ++i) {
        const auto& proj = place.projections[i];
        if (!cur) {
            return false;
        }
        if (proj.kind == ProjectionKind::Deref) {
            if (i != 0 || cur->kind != hir::TypeKind::Pointer) {
                return false;
            }
            cur = ctx.resolve_typedef(cur->element_type);
        } else if (proj.kind == ProjectionKind::Field) {
            if (cur->kind != hir::TypeKind::Struct || !ctx.struct_defs) {
                return false;
            }
            auto it = ctx.struct_defs->find(cur->name);
            if (it == ctx.struct_defs->end() || !it->second ||
                !it->second->generic_params.empty() || proj.field_id >= it->second->fields.size()) {
                return false;
            }
            cur = ctx.resolve_typedef(it->second->fields[proj.field_id].type);
        } else if (proj.kind == ProjectionKind::Index) {
            if (cur->kind != hir::TypeKind::Array || !cur->array_size.has_value()) {
                return false;
            }
            cur = ctx.resolve_typedef(cur->element_type);
        } else {
            return false;
        }
    }
    return true;
}

}  // namespace

void drop_before_overwrite(LoweringContext& ctx, const MirPlace& place,
                           const hir::TypePtr& value_type) {
    if (place.projections.empty()) {
        // 変数全体: 破棄登録中（所有中）の変数のみ旧値を破棄する。ビューは所有しない
        if (ctx.borrowed_sources.count(place.local)) {
            return;
        }
        if (auto name = registered_name_of(ctx, place.local)) {
            emit_drop_registered(ctx, place.local, *name);
        }
        return;
    }

    auto name = drop_name_of(ctx, value_type);
    if (!name || !is_owned_path(ctx, place)) {
        return;
    }
    bool owned = false;
    if (place.projections.front().kind == ProjectionKind::Deref) {
        // メソッドのselfのフィールド・要素（呼び出し側の所有者が破棄する初期化済みの値）。
        // コンストラクタ内の代入はフィールドの初期化として扱い旧値（ゼロ値）を破棄しない
        owned = is_receiver_self(ctx, place.local) && !is_constructor_name(ctx.func->name);
    } else {
        // 所有中の変数のフィールド・要素（変数が破棄時にこの場所も破棄する）
        owned = !ctx.borrowed_sources.count(place.local) &&
                registered_name_of(ctx, place.local).has_value();
    }
    if (owned) {
        emit_drop_place(ctx, place, value_type, *name);
    }
}

}  // namespace cm::mir::drop
