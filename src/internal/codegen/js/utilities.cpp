#include "codegen.hpp"
#include "internal/codegen/js/emit/builtins.hpp"
#include "internal/codegen/js/emit/runtime.hpp"
#include "internal/syntax/ast/typedef.hpp"
#include "internal/syntax/ast/typekey.hpp"
#include "types.hpp"

#include <algorithm>
#include <iostream>
#include <string>
#include <unordered_set>

namespace cm::codegen::js {

using ast::TypeKind;

// Cmの型をTypeScriptの型注釈へ写像する。
// 数値は全てnumber、charも数値表現（ランタイムのchar表現に一致）、stringはstring、boolはboolean、
// 構造体・enumは名前（interface宣言を別途出力）、関数型は (a: number, ...) => R、配列はT[]、ポインタ/参照は指す先の型で近似する。
std::string JSCodeGen::tsType(const hir::Type* type) const {
    if (!type) {
        return "any";
    }
    switch (type->kind) {
        case TypeKind::Void:
            return "void";
        case TypeKind::Bool:
            return "boolean";
        case TypeKind::Tiny:
        case TypeKind::Short:
        case TypeKind::Int:
        case TypeKind::UTiny:
        case TypeKind::UShort:
        case TypeKind::UInt:
        case TypeKind::Float:
        case TypeKind::Double:
        case TypeKind::UFloat:
        case TypeKind::UDouble:
        case TypeKind::Char:
            return "number";
        case TypeKind::Long:
        case TypeKind::ULong:
        case TypeKind::ISize:
        case TypeKind::USize:
            // 64ビット整数はBigInt表現（H5）
            return "bigint";
        case TypeKind::String:
        case TypeKind::CString:
            return "string";
        case TypeKind::Pointer:
        case TypeKind::Reference:
            // JS/TSにポインタは無い。ランタイム表現はfat pointerオブジェクト・配列decay・構造体参照が混在し単一の型に定まらないためanyで安全側に倒す
            return "any";
        case TypeKind::Array:
            return type->element_type ? (tsType(type->element_type.get()) + "[]") : "any[]";
        case TypeKind::Function: {
            std::string sig = "(";
            for (size_t i = 0; i < type->param_types.size(); ++i) {
                if (i > 0) {
                    sig += ", ";
                }
                sig += "a" + std::to_string(i) + ": " + tsType(type->param_types[i].get());
            }
            sig += ") => ";
            sig += type->return_type ? tsType(type->return_type.get()) : "void";
            return sig;
        }
        case TypeKind::Struct: {
            // export interface を実際に出力した素の構造体のみ型名として使う。
            // コンパイラ内部型（__TaggedUnion_*）・ジェネリックのマングリング名（Foo__int）・
            // ジェネリックパラメータ名（T等でstruct_map_に無いもの）はinterface宣言が無いためanyにする
            if (!type->name.empty() && struct_map_.count(type->name) > 0) {
                return sanitizeIdentifier(type->name);
            }
            return "any";
        }
        case TypeKind::Interface:
            // interface型はfat object {data, vtable}のランタイム表現でinterface宣言も出力しないためany
            return "any";
        case TypeKind::Generic:
            return "any";
        case TypeKind::TypeAlias:
            return type->element_type
                       ? tsType(type->element_type.get())
                       : (type->name.empty() ? "any" : sanitizeIdentifier(type->name));
        case TypeKind::Null:
            return "null";
        default:
            // Generic/Union/LiteralUnion/Inferred/Error等はanyで安全側に倒す
            return "any";
    }
}

std::string JSCodeGen::tsAnnotation(const hir::Type* type) const {
    if (!options_.emitTypeScript) {
        return "";
    }
    return ": " + tsType(type);
}

void JSCodeGen::emitStructInterface(const mir::MirStruct& st) {
    if (!options_.emitTypeScript) {
        return;
    }
    emitter_.emitLine("export interface " + sanitizeIdentifier(st.name) + " {");
    emitter_.increaseIndent();
    for (const auto& field : st.fields) {
        emitter_.emitLine(formatStructFieldKey(st, field.name) + tsAnnotation(field.type.get()) +
                          ";");
    }
    emitter_.decreaseIndent();
    emitter_.emitLine("}");
    emitter_.emitLine();
}

const mir::MirStruct* JSCodeGen::findStructDef(const hir::Type& type) const {
    auto it = struct_map_.find(type.name);
    if (it != struct_map_.end() && it->second) {
        return it->second;
    }
    // ジェネリック構造体: base nameで見つからない場合、$正準キーで再検索（旧フラット名Krate__int等の残置キーにも直引きで対応済み）
    if (!type.type_args.empty()) {
        std::string base = type.name;
        auto lt = base.find('<');
        if (lt != std::string::npos) {
            base = base.substr(0, lt);
        }
        base = cm::ast::typekey::spec_base_name(base);
        auto key = cm::ast::typekey::struct_key_from_tree(base, type.type_args);
        it = struct_map_.find(key);
        if (it != struct_map_.end() && it->second) {
            return it->second;
        }
    }
    return nullptr;
}

hir::TypePtr JSCodeGen::resolveUnionAlias(const hir::TypePtr& type) const {
    if (!type) {
        return type;
    }
    // 既に変種を持つユニオンはそのまま
    if (!ast::union_variant_types(type).empty()) {
        return type;
    }
    // typedef名（IU等）を実体解決し、連鎖typedefは再帰で辿る。実体がユニオンの場合のみ採用する
    if (!type->name.empty()) {
        auto it = typedef_map_.find(type->name);
        if (it != typedef_map_.end() && it->second && it->second != type) {
            auto resolved = resolveUnionAlias(it->second);
            if (resolved && resolved->kind == TypeKind::Union) {
                return resolved;
            }
        }
    }
    return type;
}

bool JSCodeGen::isCssStruct(const std::string& struct_name) const {
    auto it = struct_map_.find(struct_name);
    return it != struct_map_.end() && it->second && it->second->is_css;
}

bool JSCodeGen::structIsForeignObject(const std::string& struct_name) const {
    auto it = struct_map_.find(struct_name);
    if (it == struct_map_.end() || !it->second) {
        return false;
    }
    // 関数型フィールドを1つでも持つ構造体はJSメソッドを束ねた外部オブジェクトとみなす
    for (const auto& field : it->second->fields) {
        if (field.type && field.type->kind == ast::TypeKind::Function) {
            return true;
        }
    }
    return false;
}

std::string JSCodeGen::structCopyHelperName(const mir::MirStruct& st) const {
    return "__cm_copy_" + sanitizeIdentifier(st.name);
}

bool JSCodeGen::isInterfaceValueType(const hir::TypePtr& type) const {
    if (!type) {
        return false;
    }
    return type->kind == ast::TypeKind::Interface ||
           (type->kind == ast::TypeKind::Struct && interface_names_.count(type->name) > 0);
}

bool JSCodeGen::typeHoldsInterfaceValue(const hir::TypePtr& type,
                                        std::unordered_set<std::string>& visiting) const {
    if (!type) {
        return false;
    }
    if (isInterfaceValueType(type)) {
        return true;
    }
    if (type->kind == ast::TypeKind::Array) {
        // スライスはヘッダ共有で要素を複製しないため、固定長配列の要素だけを辿る
        return type->array_size.has_value() &&
               typeHoldsInterfaceValue(type->element_type, visiting);
    }
    if (type->kind == ast::TypeKind::Struct && !structIsForeignObject(type->name)) {
        const auto* sd = findStructDef(*type);
        // 訪問済みの構造体は既に判定中か判定済み（偽）なので再帰しない
        if (!sd || !visiting.insert(sd->name).second) {
            return false;
        }
        for (const auto& field : sd->fields) {
            if (typeHoldsInterfaceValue(field.type, visiting)) {
                return true;
            }
        }
    }
    return false;
}

// 型に応じた値コピー式を生成する。
// スライス（サイズ未確定Array）はヘッダ共有（裸スライス代入のエイリアス仕様に一致）、固定長配列は要素ごとの深複製、
// ネスト構造体は専用ヘルパーへ再帰、インターフェース値はdataを共有する浅いコピー、定義を引けない型（union等）は従来の__cm_clone深複製へフォールバックする。
// discover/seenを渡すとヘルパー生成時のネスト構造体発見に使う（呼び出し式生成だけなら不要）
std::string JSCodeGen::structCopyExprFor(const hir::TypePtr& type, const std::string& expr,
                                         std::vector<const mir::MirStruct*>* discover,
                                         std::unordered_set<std::string>* seen) const {
    if (!type) {
        return "__cm_clone(" + expr + ")";
    }
    // インターフェース値はLLVM系のfat pointerコピーと同じくdataを共有し、{data, vtable}の外側だけを別実体にする。
    // 深複製するとメソッド呼び出しや変数コピーのたびにペイロードが複製され、selfへの変異が複製側に落ちて失われる。
    // 値upcastのペイロード複製（box化）はupcast前のMIRの一時コピーが担うため、元の具象値とは共有しない
    if (isInterfaceValueType(type)) {
        return "__cm_iface_copy(" + expr + ")";
    }
    if (type->kind == ast::TypeKind::Array) {
        if (!type->array_size.has_value()) {
            return expr;
        }
        return expr + ".map((e_) => " +
               structCopyExprFor(type->element_type, "e_", discover, seen) + ")";
    }
    if (type->kind == ast::TypeKind::Struct && !structIsForeignObject(type->name)) {
        if (const auto* sd = findStructDef(*type)) {
            if (discover && seen && seen->insert(sd->name).second) {
                discover->push_back(sd);
            }
            return structCopyHelperName(*sd) + "(" + expr + ")";
        }
    }
    if (type->kind == ast::TypeKind::Struct || type->kind == ast::TypeKind::Union) {
        return "__cm_clone(" + expr + ")";
    }
    return expr;
}

// 生成コード本文が参照する__cm_copy_*ヘルパーを、ネスト構造体の分も含む閉包で関数定義として生成する。
// ヘルパー名はsanitizeIdentifierの$を含みused_runtime_helpers_の識別子スキャンでは途中で切れるため、本文の直接検索で判定する
std::string JSCodeGen::buildStructCopyHelpers() const {
    const std::string code = emitter_.getCode();
    std::vector<const mir::MirStruct*> queue;
    std::unordered_set<std::string> seen;
    for (const auto& [name, st] : struct_map_) {
        if (st && code.find(structCopyHelperName(*st) + "(") != std::string::npos &&
            seen.insert(st->name).second) {
            queue.push_back(st);
        }
    }
    std::string out;
    for (size_t qi = 0; qi < queue.size(); ++qi) {
        const auto* st = queue[qi];
        std::string body = "{ ";
        for (size_t i = 0; i < st->fields.size(); ++i) {
            const auto& f = st->fields[i];
            if (i > 0) {
                body += ", ";
            }
            const std::string key = formatStructFieldKey(*st, f.name);
            const std::string access =
                (!key.empty() && key[0] == '"') ? "v[" + key + "]" : "v." + key;
            body += key + ": " + structCopyExprFor(f.type, access, &queue, &seen);
        }
        body += " }";
        out += "function " + structCopyHelperName(*st) + "(v) {\n";
        out += "  if (v === null || typeof v !== \"object\") return v;\n";
        out += "  return " + body + ";\n";
        out += "}\n";
    }
    return out;
}

// 集約値の格納コピー式。
// interface値は{data, vtable}のfat pointerで、ネイティブの格納もdataポインタを写すだけなので共有のまま格納する。
// 外部JSオブジェクト（関数型フィールドを持つ構造体）はクローンするとプロトタイプ上のメソッドが失われるため参照のまま格納する
std::string JSCodeGen::storedValueCopyExpr(const hir::TypePtr& type,
                                           const std::string& expr) const {
    if (type && type->kind == TypeKind::Struct &&
        (interface_names_.count(type->name) > 0 || structIsForeignObject(type->name))) {
        return expr;
    }
    return structCopyExprFor(type, expr);
}

// ネイティブランタイムは集約要素をmemcpyで複製して格納するため、JSも格納時に値コピーする。
// 参照のままpushすると、MIRがループ内で使い回すリテラル用一時を全要素が共有し、全要素が最終イテレーションの値になる
std::string JSCodeGen::sliceStoreValueExpr(const std::string& funcName, const mir::MirOperand& arg,
                                           const std::string& argStr,
                                           const mir::MirFunction& func) {
    if (funcName == "cm_slice_push_blob") {
        // blob規約の値引数は要素へのポインタ（fat pointer {__arr, __idx} か構造体の直接参照）なので、指し先の値を複製する
        hir::TypePtr ptr_type = getOperandType(arg, func);
        hir::TypePtr elem_type =
            (ptr_type && ptr_type->kind == TypeKind::Pointer) ? ptr_type->element_type : nullptr;
        return storedValueCopyExpr(elem_type, "__cm_deref(" + argStr + ")");
    }
    if (funcName == "cm_slice_push_slice") {
        // 内側スライスの格納時スナップショット（ネイティブはdataバッファを複製する）。
        // バッファ複製で集約要素も値として複製されるため、JSも要素ごとに値コピーする
        const std::string inner = "__cm_unwrap(" + argStr + ")";
        hir::TypePtr slice_type = getOperandType(arg, func);
        if (slice_type && slice_type->kind == TypeKind::Array && slice_type->element_type) {
            const std::string elem_copy = storedValueCopyExpr(slice_type->element_type, "e_");
            if (elem_copy != "e_") {
                return inner + ".map((e_) => " + elem_copy + ")";
            }
        }
        return "[..." + inner + "]";
    }
    return argStr;
}

std::unordered_set<std::string> JSCodeGen::collectUsedRuntimeHelpers(
    const std::string& code) const {
    std::unordered_set<std::string> used;
    const std::string prefix = "__cm_";

    size_t pos = 0;
    while (true) {
        pos = code.find(prefix, pos);
        if (pos == std::string::npos) {
            break;
        }
        size_t start = pos;
        size_t end = pos + prefix.size();
        while (end < code.size()) {
            char c = code[end];
            if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') ||
                c == '_') {
                end++;
            } else {
                break;
            }
        }
        if (end > start) {
            used.insert(code.substr(start, end - start));
        }
        pos = end;
    }

    return used;
}

void JSCodeGen::expandRuntimeHelperDependencies(std::unordered_set<std::string>& used) const {
    if (used.count("__cm_web_set_html") || used.count("__cm_web_append_html")) {
        used.insert("__cm_dom_root");
    }
    if (used.count("__cm_output")) {
        used.insert("__cm_output_element");
    }
    if (used.count("__cm_format") || used.count("__cm_format_string")) {
        // __cm_formatのspec無し経路が数値整形に__cm_fmt_double/__cm_fmt_floatを使う
        used.insert("__cm_fmt_double");
        used.insert("__cm_fmt_float");
    }
    if (used.count("__cm_fmt_float")) {
        // f32最短表現の検証にfroundを使うのみで追加依存は無いが、doubleフォールバックを共有する
        used.insert("__cm_fmt_double");
    }
}

std::string JSCodeGen::toKebabCase(const std::string& name) const {
    std::string result;
    result.reserve(name.size());
    for (char c : name) {
        result += (c == '_') ? '-' : c;
    }
    return result;
}

std::string JSCodeGen::formatStructFieldKey(const mir::MirStruct& st,
                                            const std::string& field_name) const {
    if (!st.is_css) {
        return sanitizeIdentifier(field_name);
    }
    std::string kebab = toKebabCase(field_name);
    return "\"" + escapeString(kebab) + "\"";
}

std::string JSCodeGen::mapExternJsName(const std::string& name) const {
    std::string result = name;
    std::replace(result.begin(), result.end(), '_', '.');
    return result;
}

std::string JSCodeGen::getStructDefaultValue(const hir::Type& type) const {
    if (type.kind != ast::TypeKind::Struct) {
        return jsDefaultValue(type);
    }
    const auto* mirStruct = findStructDef(type);
    if (!mirStruct || mirStruct->fields.empty()) {
        return "{}";
    }
    std::string result = "{ ";
    for (size_t i = 0; i < mirStruct->fields.size(); ++i) {
        if (i > 0)
            result += ", ";
        std::string key = mirStruct->is_css
                              ? formatStructFieldKey(*mirStruct, mirStruct->fields[i].name)
                              : sanitizeIdentifier(mirStruct->fields[i].name);
        std::string val;
        if (mirStruct->fields[i].type && mirStruct->fields[i].type->kind == ast::TypeKind::Struct) {
            // ネスト構造体：再帰的にデフォルト値を生成
            val = getStructDefaultValue(*mirStruct->fields[i].type);
        } else if (mirStruct->fields[i].type) {
            val = jsDefaultValue(*mirStruct->fields[i].type);
        } else {
            val = "null";
        }
        result += key + ": " + val;
    }
    result += " }";
    return result;
}

std::string JSCodeGen::sliceElemZeroValue(const hir::TypePtr& raw_type) const {
    if (!raw_type) {
        return "null";
    }
    const hir::TypePtr type = resolveUnionAlias(raw_type);
    if (type->kind == ast::TypeKind::Union) {
        const auto variants = ast::union_variant_types(type);
        if (!variants.empty() && variants[0]) {
            return "{ field0: 0, field1: " + sliceElemZeroValue(variants[0]) + " }";
        }
        return "null";
    }
    if (type->kind == ast::TypeKind::Interface ||
        (type->kind == ast::TypeKind::Struct && interface_names_.count(type->name) > 0)) {
        return "{data: null, vtable: null}";
    }
    if (type->kind == ast::TypeKind::Struct && type->name.rfind("__TaggedUnion_", 0) == 0) {
        // ペイロード付きenumもLLVM系のゼロ埋めメモリと同じく、タグ0の変種とそのペイロードのゼロ値を{field0: タグ, field1: ペイロード}で表す
        std::string enum_name = type->name.substr(14);
        const auto lt = enum_name.find('<');
        if (lt != std::string::npos) {
            enum_name = enum_name.substr(0, lt);
        }
        const mir::MirEnum* enum_def = nullptr;
        if (enum_defs_) {
            for (const auto& e : *enum_defs_) {
                if (e && e->name == enum_name) {
                    enum_def = e.get();
                    break;
                }
            }
        }
        if (enum_def) {
            for (const auto& member : enum_def->members) {
                if (member.tag_value == 0 && member.fields.size() == 1) {
                    return "{ field0: 0, field1: " + sliceElemZeroValue(member.fields[0].second) +
                           " }";
                }
            }
        }
        return "{ field0: 0 }";
    }
    if (type->kind == ast::TypeKind::Struct) {
        return getStructDefaultValue(*type);
    }
    if (type->kind == ast::TypeKind::Array && type->array_size && *type->array_size > 0 &&
        type->element_type) {
        // 固定長配列は要素ごとに新しいゼロ値を作る（fillは構造体要素を同一参照で共有するため）
        return "Array.from({length: " + std::to_string(*type->array_size) + "}, () => (" +
               sliceElemZeroValue(type->element_type) + "))";
    }
    return jsDefaultValue(*type);
}

void JSCodeGen::attachSliceElemZeroThunk(const std::string& funcName,
                                         const mir::MirTerminator::CallData& data,
                                         const mir::MirFunction& func,
                                         std::vector<std::string>& args) const {
    if (funcName != "cm_slice_elem_ptr_for_load" && funcName != "cm_slice_elem_ptr_for_store") {
        return;
    }
    hir::TypePtr elem_type = nullptr;
    if (data.destination && data.destination->projections.empty() &&
        data.destination->local < func.locals.size()) {
        const auto& dest_type = func.locals[data.destination->local].type;
        if (dest_type && dest_type->kind == ast::TypeKind::Pointer) {
            elem_type = dest_type->element_type;
        }
    }
    // 呼び出しごとに新しいゼロ値を作るサンクにし、範囲外要素への書き込みを後続の読みへ漏らさない
    const std::string thunk = "() => (" + sliceElemZeroValue(elem_type) + ")";
    if (args.size() >= 3) {
        args[2] = thunk;
    } else {
        args.push_back(thunk);
    }
}

}  // namespace cm::codegen::js
