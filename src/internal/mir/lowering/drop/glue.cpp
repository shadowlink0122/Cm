// MIR lowering - 集約の破棄グルーと代入・moveの破棄規則（glue.hpp）の実装

#include "internal/mir/lowering/drop/glue.hpp"

#include "internal/base/mangle.hpp"
#include "internal/syntax/ast/typekey.hpp"

#include <cctype>
#include <memory>
#include <optional>
#include <string>
#include <utility>
#include <vector>

namespace cm::mir::drop {

namespace {

constexpr const char* kTaggedUnionPrefix = "__TaggedUnion_";
// HIRのmatch文lowering（hir/lowering/stmt.cpp）が場所式以外のmatch対象を束縛する一時の名前接頭辞
constexpr const char* kMatchScrutineePrefix = "__match_scrutinee_";

// 固定長配列の破棄名から要素数と要素の破棄名を取り出す（配列の破棄名でなければfalse）
bool decode_array_drop_name(const std::string& name, uint32_t& size, std::string& elem_name) {
    if (name.size() < 4 || name.compare(0, 2, "$A") != 0) {
        return false;
    }
    size_t pos = 2;
    uint64_t n = 0;
    while (pos < name.size() && std::isdigit(static_cast<unsigned char>(name[pos]))) {
        n = n * 10 + static_cast<uint64_t>(name[pos] - '0');
        ++pos;
    }
    if (pos == 2 || pos >= name.size() || name[pos] != '$') {
        return false;
    }
    size = static_cast<uint32_t>(n);
    elem_name = name.substr(pos + 1);
    return !elem_name.empty();
}

// ネストジェネリック型名を関数名ドメインへ正規化する（Vector<int> → Vector__int。スコープ退出時の従来規則と同一）
std::string normalize_generic_name(const std::string& name) {
    if (name.find('<') == std::string::npos) {
        return name;
    }
    std::string result;
    for (char c : name) {
        if (c == '<') {
            result += "__";
        } else if (c == '>' || c == ',' || c == ' ') {
            // 閉じ括弧・カンマ・空白は省略
        } else {
            result += c;
        }
    }
    return result;
}

MirOperandPtr int_operand(int64_t v) {
    MirConstant c;
    c.type = hir::make_int();
    c.value = v;
    return MirOperand::constant(c);
}

// placeがビューを根とする場合、実体の場所へ付け替える
MirPlace rebase_borrowed(const LoweringContext& ctx, const MirPlace& place) {
    auto it = ctx.borrowed_sources.find(place.local);
    if (it == ctx.borrowed_sources.end()) {
        return place;
    }
    MirPlace rebased = it->second;
    for (const auto& proj : place.projections) {
        rebased.projections.push_back(proj);
    }
    return rebased;
}

// 固定長配列の要素を末尾から破棄するループを発行する（C++の配列破棄と同じ逆順）
void emit_array_drop(LoweringContext& ctx, const MirPlace& place, uint32_t size,
                     const hir::TypePtr& elem_type, const std::string& elem_name) {
    if (size == 0) {
        return;
    }
    LocalId idx = ctx.new_temp(hir::make_int());
    ctx.push_statement(MirStatement::assign(MirPlace{idx}, MirRvalue::use(int_operand(size))));
    BlockId header = ctx.new_block();
    BlockId body = ctx.new_block();
    BlockId exit = ctx.new_block();
    ctx.set_terminator(MirTerminator::goto_block(header));

    ctx.switch_to_block(header);
    LocalId cond = ctx.new_temp(hir::make_bool());
    ctx.push_statement(MirStatement::assign(
        MirPlace{cond}, MirRvalue::binary(MirBinaryOp::Gt, MirOperand::copy(MirPlace{idx}),
                                          int_operand(0), hir::make_bool())));
    ctx.set_terminator(
        MirTerminator::switch_int(MirOperand::copy(MirPlace{cond}), {{1, body}}, exit));

    ctx.switch_to_block(body);
    ctx.push_statement(MirStatement::assign(
        MirPlace{idx}, MirRvalue::binary(MirBinaryOp::Sub, MirOperand::copy(MirPlace{idx}),
                                         int_operand(1), hir::make_int())));
    MirPlace elem = place;
    elem.projections.push_back(elem_type ? PlaceProjection::index(idx, elem_type)
                                         : PlaceProjection::index(idx));
    emit_drop_place(ctx, elem, elem_type, elem_name);
    ctx.set_terminator(MirTerminator::goto_block(header));

    ctx.switch_to_block(exit);
}

}  // namespace

std::optional<std::string> drop_name_of(LoweringContext& ctx, const hir::TypePtr& type) {
    if (!type) {
        return std::nullopt;
    }
    hir::TypePtr t = ctx.resolve_typedef(type);
    if (!t) {
        return std::nullopt;
    }
    if (t->kind == hir::TypeKind::Array) {
        // スライスは共有参照のため所有しない（要素の破棄は対象外）
        if (!t->array_size.has_value() || *t->array_size == 0 || !t->element_type) {
            return std::nullopt;
        }
        auto elem = drop_name_of(ctx, t->element_type);
        if (!elem) {
            return std::nullopt;
        }
        return array_drop_name(*t->array_size, *elem);
    }
    if (t->kind != hir::TypeKind::Struct || t->name.empty()) {
        return std::nullopt;
    }
    // let文の破棄登録と同じ規則で名前を決める（総称は関数名ドメインの正準接頭辞）
    std::string name = t->type_args.empty() ? t->name : ast::typekey::fn_prefix_from_tree(*t);
    if (!ctx.has_destructor(name)) {
        return std::nullopt;
    }
    return name;
}

std::string array_drop_name(uint32_t size, const std::string& elem_name) {
    return "$A" + std::to_string(size) + "$" + elem_name;
}

void emit_drop_place(LoweringContext& ctx, const MirPlace& place, const hir::TypePtr& value_type,
                     const std::string& name) {
    uint32_t size = 0;
    std::string elem_name;
    if (decode_array_drop_name(name, size, elem_name)) {
        hir::TypePtr arr = value_type ? ctx.resolve_typedef(value_type) : nullptr;
        hir::TypePtr elem =
            (arr && arr->kind == hir::TypeKind::Array) ? arr->element_type : nullptr;
        emit_array_drop(ctx, place, size, elem, elem_name);
        return;
    }

    const std::string type_name = normalize_generic_name(name);
    // selfはポインタとして渡す（モノモーフィゼーションの型駆動dtor書き換えはこのポインタの要素型名を参照する）
    LocalId ref_temp = ctx.new_temp(hir::make_pointer(hir::make_named(type_name)));
    ctx.push_statement(MirStatement::assign(MirPlace{ref_temp}, MirRvalue::ref(place, false)));

    std::vector<MirOperandPtr> args;
    args.push_back(MirOperand::copy(MirPlace{ref_temp}));

    BlockId success_block = ctx.new_block();
    auto call_term = std::make_unique<MirTerminator>();
    call_term->kind = MirTerminator::Call;
    call_term->data =
        MirTerminator::CallData{MirOperand::function_ref(mangle::dtor_name(type_name)),
                                std::move(args),
                                std::nullopt,  // void戻り値
                                success_block,
                                std::nullopt,
                                "",
                                "",
                                false};
    ctx.set_terminator(std::move(call_term));
    ctx.switch_to_block(success_block);
}

void emit_drop_registered(LoweringContext& ctx, LocalId local, const std::string& registered_name) {
    // 登録時の型名を優先する（ジェネリック型はマングル済み名が登録されている）。
    // 登録名が未マングルでローカルの型名がマングル済みならローカルの型名を使う
    std::string actual_type_name = registered_name;
    hir::TypePtr local_type =
        local < ctx.func->locals.size() ? ctx.func->locals[local].type : nullptr;
    if (registered_name.find("__") == std::string::npos && local_type &&
        !local_type->name.empty() && local_type->name.find("__") != std::string::npos) {
        actual_type_name = local_type->name;
    }
    emit_drop_place(ctx, MirPlace{local}, local_type, actual_type_name);
}

std::optional<std::string> registered_name_of(const LoweringContext& ctx, LocalId local) {
    for (const auto& scope : ctx.destructor_vars) {
        for (const auto& [id, name] : scope) {
            if (id == local) {
                return name;
            }
        }
    }
    return std::nullopt;
}

void register_aggregate_local(LoweringContext& ctx, LocalId local, const hir::TypePtr& type) {
    if (registered_name_of(ctx, local)) {
        return;
    }
    hir::TypePtr t = type ? ctx.resolve_typedef(type) : nullptr;
    if (!t) {
        return;
    }
    const bool fixed_array = t->kind == hir::TypeKind::Array && t->array_size.has_value();
    const bool tagged_union =
        t->kind == hir::TypeKind::Struct && t->name.rfind(kTaggedUnionPrefix, 0) == 0;
    if (!fixed_array && !tagged_union) {
        return;
    }
    if (auto name = drop_name_of(ctx, t)) {
        ctx.register_destructor_var(local, *name);
    }
}

bool let_owns_value(LoweringContext& ctx, const hir::HirLet& let, LocalId local) {
    if (!let.init) {
        return true;
    }
    auto* payload = std::get_if<std::unique_ptr<hir::HirEnumPayload>>(&let.init->kind);
    if (!payload || !*payload || !(*payload)->scrutinee) {
        return true;
    }
    auto* var = std::get_if<std::unique_ptr<hir::HirVarRef>>(&(*payload)->scrutinee->kind);
    if (!var || !*var) {
        return true;
    }
    auto src = ctx.resolve_variable((*var)->name);
    if (!src || *src >= ctx.func->locals.size()) {
        return true;
    }
    hir::TypePtr src_type = ctx.resolve_typedef(ctx.func->locals[*src].type);
    const bool via_pointer = src_type && src_type->kind == hir::TypeKind::Pointer;
    hir::TypePtr union_type = via_pointer ? ctx.resolve_typedef(src_type->element_type) : src_type;
    // 破棄グルーの対象外のenum（総称enum等）は所有者が破棄しないため、従来どおり束縛が所有する
    if (!drop_name_of(ctx, union_type)) {
        return true;
    }
    // 照合対象（変数・ポインタ先・ビュー）がペイロードを所有し続けるため、束縛は所有しないビューとする。
    // 照合対象の破棄登録を静的に解除すると、同じ値を再びmatchしたりmoveで渡したりしたときに二重破棄になる
    MirPlace source{*src};
    if (via_pointer) {
        source.projections.push_back(PlaceProjection::deref());
    }
    source.projections.push_back(PlaceProjection::field(1));
    record_borrowed(ctx, local, source);
    return false;
}

bool is_place_chain(const hir::HirExpr& expr) {
    const hir::HirExpr* cur = &expr;
    while (cur) {
        if (std::get_if<std::unique_ptr<hir::HirVarRef>>(&cur->kind)) {
            return true;
        }
        if (auto* member = std::get_if<std::unique_ptr<hir::HirMember>>(&cur->kind)) {
            cur = *member ? (*member)->object.get() : nullptr;
        } else if (auto* index = std::get_if<std::unique_ptr<hir::HirIndex>>(&cur->kind)) {
            cur = *index ? (*index)->object.get() : nullptr;
        } else if (auto* unary = std::get_if<std::unique_ptr<hir::HirUnary>>(&cur->kind)) {
            if (!*unary || (*unary)->op != hir::HirUnaryOp::Deref) {
                return false;
            }
            cur = (*unary)->operand.get();
        } else {
            return false;
        }
    }
    return false;
}

bool is_view_binding(LoweringContext& ctx, const hir::HirLet& let) {
    if (!let.init || !is_place_chain(*let.init) || !drop_name_of(ctx, let.type)) {
        return false;
    }
    if (let.is_view) {
        return true;
    }
    // 変数そのもののmatch対象は一時を作らないため、フィールド・要素・ポインタ先の連鎖だけが対象
    return let.name.rfind(kMatchScrutineePrefix, 0) == 0 &&
           !std::get_if<std::unique_ptr<hir::HirVarRef>>(&let.init->kind);
}

void record_borrowed(LoweringContext& ctx, LocalId local, const MirPlace& source) {
    ctx.borrowed_sources.insert_or_assign(local, rebase_borrowed(ctx, source));
}

void reset_to_zero(LoweringContext& ctx, const MirPlace& place, const hir::TypePtr& type) {
    if (!type || !drop_name_of(ctx, type)) {
        return;
    }
    MirPlace target = rebase_borrowed(ctx, place);
    // 一度も代入しない一時は型のゼロ値を持つ（LLVMは集約allocaをゼロ初期化し、JSは型の既定値で宣言する）
    LocalId zero = ctx.new_temp(type);
    ctx.push_statement(
        MirStatement::assign(target, MirRvalue::use(MirOperand::copy(MirPlace{zero}))));
}

void release_moved_local(LoweringContext& ctx, LocalId local) {
    if (!ctx.borrowed_sources.count(local) || local >= ctx.func->locals.size()) {
        return;
    }
    reset_to_zero(ctx, MirPlace{local}, ctx.func->locals[local].type);
}

}  // namespace cm::mir::drop
