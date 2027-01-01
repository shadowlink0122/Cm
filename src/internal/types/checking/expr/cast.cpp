// ============================================================
// TypeChecker 実装 - インターフェース型が関わるasキャストの検査
// ============================================================
// インターフェース値とインターフェースへのポインタはどちらも {data, vtable} のfat pointerで表現され、実行時の型情報を持たない。
// そのためインターフェースからのダウンキャスト（具象型・別インターフェース・スカラ等への変換）は実装できず、生のキャストはfat pointerのビット再解釈となってゴミ値を返す。
// 受理するのは表現が変わらない変換（同一インターフェースの値・ポインタ間）と、暗黙変換と同じ規則で成り立つ変換（変種への包み込み・実装済み構造体からのupcast）と、境界にそのインターフェースを持つ型パラメータからのupcastに限る

#include "internal/base/i18n.hpp"
#include "internal/types/type_checker.hpp"

#include <algorithm>
#include <string>

namespace cm {

bool TypeChecker::check_interface_cast(const ast::TypePtr& operand_type,
                                       const ast::TypePtr& target_type, const Span& span) {
    if (!operand_type || !target_type) {
        return false;
    }
    ast::TypePtr op = resolve_typedef(operand_type);
    if (!op) {
        op = operand_type;
    }
    ast::TypePtr tgt = resolve_typedef(target_type);
    if (!tgt) {
        tgt = target_type;
    }
    // 先行エラーの連鎖と、配列型への変換（配列キャスト検査が診断する）は対象外
    if (op->kind == ast::TypeKind::Error || tgt->kind == ast::TypeKind::Error ||
        tgt->kind == ast::TypeKind::Array) {
        return false;
    }

    // インターフェース値（Struct種で名前がインターフェースのもの）ならその型を返す
    auto iface_of = [this](const ast::TypePtr& t) -> ast::TypePtr {
        if (!t) {
            return nullptr;
        }
        if (t->kind == ast::TypeKind::Interface ||
            (t->kind == ast::TypeKind::Struct && interface_names_.count(t->name) > 0)) {
            return t;
        }
        return nullptr;
    };
    // インターフェースへのポインタ（*I）ならインターフェース型を返す
    auto iface_ptr_of = [this, &iface_of](const ast::TypePtr& t) -> ast::TypePtr {
        if (!t || (t->kind != ast::TypeKind::Pointer && t->kind != ast::TypeKind::Reference) ||
            !t->element_type) {
            return nullptr;
        }
        ast::TypePtr elem = resolve_typedef(t->element_type);
        return iface_of(elem ? elem : t->element_type);
    };

    const std::string op_str = ast::type_to_string(*operand_type);
    const std::string tgt_str = ast::type_to_string(*target_type);

    // インターフェース値・ポインタからのキャスト
    ast::TypePtr src_iface = iface_of(op);
    if (!src_iface) {
        src_iface = iface_ptr_of(op);
    }
    if (src_iface) {
        ast::TypePtr dst_iface = iface_of(tgt);
        if (!dst_iface) {
            dst_iface = iface_ptr_of(tgt);
        }
        // 同一インターフェースの値・ポインタ間は表現が同じfat pointerのため恒等変換として許可する
        if (dst_iface && ast::type_to_string(*dst_iface) == ast::type_to_string(*src_iface)) {
            return false;
        }
        // インターフェースを変種に持つユニオンへの包み込みは暗黙変換と同じ規則で許可する
        if (tgt->kind == ast::TypeKind::Union && types_compatible(tgt, op)) {
            return false;
        }
        error(span, i18n::msgf(i18n::MsgId::TcInterfaceDowncastUnsupported, op_str, tgt_str));
        return true;
    }

    // インターフェース値・ポインタへのキャスト（upcast）
    const ast::TypePtr dst_value_iface = iface_of(tgt);
    const ast::TypePtr dst_ptr_iface = dst_value_iface ? nullptr : iface_ptr_of(tgt);
    if (!dst_value_iface && !dst_ptr_iface) {
        return false;
    }
    // ユニオンからの変種の取り出しは変種検査が扱う
    if (op->kind == ast::TypeKind::Union) {
        return false;
    }
    const ast::TypePtr& iface = dst_value_iface ? dst_value_iface : dst_ptr_iface;
    // 値へのupcastは値そのもの、ポインタへのupcastは指し先の型を変換元として照合する
    ast::TypePtr src = op;
    if (dst_ptr_iface) {
        src = nullptr;
        if (op->kind == ast::TypeKind::Pointer && op->element_type) {
            src = resolve_typedef(op->element_type);
            if (!src) {
                src = op->element_type;
            }
        }
    }
    if (src) {
        // ジェネリック関数の本体の型パラメータは、境界がそのインターフェースを含む場合に限り許可する（特殊化で具象型が確定した時点でupcastへ置き換わる）
        const std::string src_name = ast::type_to_string(*src);
        const std::string param_name = src->kind == ast::TypeKind::Generic ? src->name : src_name;
        if ((src->kind == ast::TypeKind::Generic || src->kind == ast::TypeKind::Struct) &&
            generic_context_.has_type_param(param_name)) {
            const auto* param = generic_context_.get_type_param(param_name);
            if (param && std::find(param->bounds.begin(), param->bounds.end(), iface->name) !=
                             param->bounds.end()) {
                return false;
            }
        } else if (src->kind == ast::TypeKind::Struct && !src->name.empty() &&
                   types_compatible(iface, src)) {
            // 実装済み構造体からのupcastは暗黙変換（I i = a;）と同じ規則で受理する
            return false;
        }
    }
    error(span, i18n::msgf(i18n::MsgId::TcCastToInterfaceUnsupported, op_str, tgt_str));
    return true;
}

}  // namespace cm
