// ============================================================
// SVコード生成: typedef enum型への値の型合わせ（メンバ名・型名キャスト）
// ============================================================
// SVのenumは強い型付けで、整数値（32'sd1 等）をenum型の変数へ代入するとiverilogは明示キャスト要求、VerilatorはENUMVALUEとして拒否する。
// MIRは値enumをintへ解決するため、代入先がtypedef enum型で宣言された変数かどうかはCmの宣言型で判定し、代入する値をメンバ名か型名キャストへ変換する
#include "internal/codegen/sv/codegen.hpp"
#include "internal/codegen/sv/internal.hpp"

#include <memory>
#include <string>
#include <variant>

namespace cm::codegen::sv {

namespace {

// 関数内で local を投影なしで代入する文の右辺値を返す（単一定義テンポラリの定義元を辿るために使用。Callの戻り先として定義される場合はnullptr）
const mir::MirRvalue* find_assign_rvalue(const mir::MirFunction& func, mir::LocalId local) {
    for (const auto& block : func.basic_blocks) {
        if (!block) {
            continue;
        }
        for (const auto& stmt : block->statements) {
            if (!stmt || stmt->kind != mir::MirStatement::Assign) {
                continue;
            }
            const auto& ad = std::get<mir::MirStatement::AssignData>(stmt->data);
            if (ad.place.local == local && ad.place.projections.empty()) {
                return ad.rvalue.get();
            }
        }
    }
    return nullptr;
}

}  // namespace

const mir::MirEnum* SVCodeGen::enumTypedefOf(const hir::TypePtr& type) const {
    if (!type) {
        return nullptr;
    }
    // wire/reg修飾は要素型で宣言される（mapTypeと同じ規則）
    if ((type->kind == hir::TypeKind::Wire || type->kind == hir::TypeKind::Reg) &&
        type->element_type) {
        return enumTypedefOf(type->element_type);
    }
    // mapTypeがtypedef名で宣言するのはStruct種別の名前付き型だけで、値enumもこの種別で現れる
    if (type->kind != hir::TypeKind::Struct) {
        return nullptr;
    }
    auto it = enum_typedefs_.find(type->name);
    return it != enum_typedefs_.end() ? it->second : nullptr;
}

std::string SVCodeGen::enumValueText(const mir::MirEnum& e, int64_t value) const {
    for (const auto& member : e.members) {
        if (member.tag_value == value) {
            return member.name;
        }
    }
    // どのメンバにも一致しない値（整数からのasキャスト等）は型名キャストで明示する
    return sv_type_name(e.name) + "'(" + std::to_string(value) + ")";
}

hir::TypePtr SVCodeGen::placeDeclType(const mir::MirPlace& place,
                                      const mir::MirFunction& func) const {
    if (place.local >= func.locals.size()) {
        return nullptr;
    }
    const auto& local = func.locals[place.local];
    hir::TypePtr type = local.type;
    if (local.is_global) {
        // emitPlaceと同じ規則でSV信号名へ正規化して宣言型を引く
        std::string name = local.name;
        if (name.rfind("self.", 0) == 0) {
            name = name.substr(5);
        }
        auto it = signal_decl_types_.find(strip_namespace(name));
        if (it != signal_decl_types_.end()) {
            type = it->second;
        }
    }
    for (const auto& proj : place.projections) {
        if (type && proj.kind == mir::ProjectionKind::Index && type->kind == hir::TypeKind::Array) {
            type = type->element_type;
            continue;
        }
        // 構造体フィールドはMIRでenumをintへ解決した型で宣言されるため、enum型の代入先にはならない
        return nullptr;
    }
    return type;
}

std::string SVCodeGen::coerceRvalueToEnum(const mir::MirEnum& e, const mir::MirRvalue* rvalue,
                                          const std::string& rhs,
                                          const mir::MirFunction& func) const {
    const std::string casted = sv_type_name(e.name) + "'(" + rhs + ")";
    // 右辺テキストが辿った先の値をそのまま表しているか（式ツリーへ展開されていないテンポラリを経由すると、テキストはint型で宣言されたテンポラリ名になる）
    bool text_is_source = true;
    // 単一定義テンポラリのコピー連鎖を辿って右辺の実体（定数・信号の読み出し・キャスト）を求める。
    // 正しいMIRでは連鎖がローカル数を超えないため、それを上限にして無限ループを防ぐ
    const mir::MirRvalue* rv = rvalue;
    for (size_t depth = 0; rv && depth <= func.locals.size(); ++depth) {
        if (rv->kind == mir::MirRvalue::Cast) {
            // 同じenum型へのasキャストは式出力側が型名キャスト E'(...) を出力済み
            const auto& cast = std::get<mir::MirRvalue::CastData>(rv->data);
            if (text_is_source && cast.target_type) {
                auto it = enum_typedefs_.find(cast.target_type->name);
                if (it != enum_typedefs_.end() && it->second == &e) {
                    return rhs;
                }
            }
            return casted;
        }
        if (rv->kind != mir::MirRvalue::Use) {
            return casted;
        }
        const auto& use = std::get<mir::MirRvalue::UseData>(rv->data);
        if (!use.operand) {
            return casted;
        }
        const mir::MirOperand& op = *use.operand;
        if (op.kind == mir::MirOperand::Constant) {
            // enumメンバの参照はMIRで整数定数になっているためメンバ名へ戻す
            const auto& constant = std::get<mir::MirConstant>(op.data);
            if (const auto* value = std::get_if<int64_t>(&constant.value)) {
                return enumValueText(e, *value);
            }
            return casted;
        }
        if (op.kind != mir::MirOperand::Copy && op.kind != mir::MirOperand::Move) {
            return casted;
        }
        const auto& place = std::get<mir::MirPlace>(op.data);
        if (place.projections.empty() && single_def_temps_.count(place.local) > 0) {
            if (temp_trees_.count(place.local) == 0) {
                text_is_source = false;
            }
            rv = find_assign_rvalue(func, place.local);
            continue;
        }
        // 同じenum型で宣言された信号の読み出しはそのまま代入できる
        const bool same_enum = enumTypedefOf(placeDeclType(place, func)) == &e;
        return (text_is_source && same_enum) ? rhs : casted;
    }
    return casted;
}

hir::TypePtr SVCodeGen::hirSignalDeclType(const hir::HirExpr& expr) const {
    // 宣言型を引くのは変数を直接指す参照に限る（HIR式の出力emitHirExprは配列添字に対応しない）
    if (const auto* var = std::get_if<std::unique_ptr<hir::HirVarRef>>(&expr.kind)) {
        if (!*var) {
            return nullptr;
        }
        // initialブロック内のローカル変数は同名のモジュールレベル信号を隠す
        auto local_it = initial_local_types_.find((*var)->name);
        if (local_it != initial_local_types_.end()) {
            return local_it->second;
        }
        auto it = signal_decl_types_.find(strip_namespace((*var)->name));
        return it != signal_decl_types_.end() ? it->second : nullptr;
    }
    return nullptr;
}

std::string SVCodeGen::emitHirValueFor(const hir::HirExpr& expr, const hir::TypePtr& dest_type) {
    // 配列リテラルは要素ごとに要素型へ合わせる（多次元enum配列の行ごとの初期値用。emitHirExprと同じ '{...} 形式）
    if (dest_type && dest_type->kind == hir::TypeKind::Array) {
        if (const auto* arr = std::get_if<std::unique_ptr<hir::HirArrayLiteral>>(&expr.kind)) {
            if (*arr) {
                std::string res = "'{";
                for (size_t i = 0; i < (*arr)->elements.size(); ++i) {
                    if (i > 0) {
                        res += ", ";
                    }
                    if ((*arr)->elements[i]) {
                        res += emitHirValueFor(*(*arr)->elements[i], dest_type->element_type);
                    }
                }
                return res + "}";
            }
        }
        return emitHirExpr(expr);
    }
    const mir::MirEnum* e = enumTypedefOf(dest_type);
    if (!e) {
        return emitHirExpr(expr);
    }
    // enumメンバの参照はHIRで整数リテラルになっているためメンバ名へ戻す
    if (const auto* lit = std::get_if<std::unique_ptr<hir::HirLiteral>>(&expr.kind)) {
        if (*lit) {
            if (const auto* value = std::get_if<int64_t>(&(*lit)->value)) {
                return enumValueText(*e, *value);
            }
        }
    }
    // 条件演算子は両腕をメンバ名等へ合わせ、iverilogが条件演算子の結果をenum型と認めないため全体を型名キャストで包む
    if (const auto* ternary = std::get_if<std::unique_ptr<hir::HirTernary>>(&expr.kind)) {
        if (*ternary && (*ternary)->condition && (*ternary)->then_expr && (*ternary)->else_expr) {
            return sv_type_name(e->name) + "'((" + emitHirExpr(*(*ternary)->condition) + " ? " +
                   emitHirValueFor(*(*ternary)->then_expr, dest_type) + " : " +
                   emitHirValueFor(*(*ternary)->else_expr, dest_type) + "))";
        }
    }
    std::string text = emitHirExpr(expr);
    // 同じenum型で宣言された変数の読み出しはそのまま代入できる（それ以外の整数式は型名キャストで明示する）
    if (enumTypedefOf(hirSignalDeclType(expr)) == e) {
        return text;
    }
    return sv_type_name(e->name) + "'(" + text + ")";
}

}  // namespace cm::codegen::sv
