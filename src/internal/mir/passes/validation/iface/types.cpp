#include "internal/mir/passes/validation/iface/types.hpp"

#include "internal/syntax/ast/typedef.hpp"
#include "internal/syntax/ast/typekey.hpp"

#include <algorithm>

namespace cm::mir::opt::iface {

namespace {

constexpr const char* kTaggedUnionPrefix = "__TaggedUnion_";

// 型がジェネリックの型引数の名前を含むか
bool mentions_param(const hir::TypePtr& t, const std::vector<std::string>& params, int depth) {
    if (!t || depth > kMaxPathDepth * 4) {
        return false;
    }
    if ((t->kind == hir::TypeKind::Generic || t->kind == hir::TypeKind::Struct ||
         t->kind == hir::TypeKind::TypeAlias) &&
        std::find(params.begin(), params.end(), t->name) != params.end()) {
        return true;
    }
    if (mentions_param(t->element_type, params, depth + 1)) {
        return true;
    }
    for (const auto& arg : t->type_args) {
        if (mentions_param(arg, params, depth + 1)) {
            return true;
        }
    }
    return false;
}

// 列挙型（タグ付きユニオン）の型の名前から、接頭辞と型引数の表記を除いた名前
std::string enum_name_of(const std::string& raw) {
    std::string name = raw;
    if (name.rfind(kTaggedUnionPrefix, 0) == 0) {
        name = name.substr(std::string(kTaggedUnionPrefix).size());
    }
    if (auto lt = name.find('<'); lt != std::string::npos) {
        name = name.substr(0, lt);
    }
    return name;
}

}  // namespace

IfaceTypes::IfaceTypes(const MirProgram& program) : program_(program) {
    for (const auto& iface : program.interfaces) {
        if (iface) {
            iface_names_.insert(iface->name);
        }
    }
    for (const auto& st : program.structs) {
        if (st) {
            structs_.emplace(st->name, st.get());
        }
    }
    for (const auto& e : program.enums) {
        if (e) {
            enums_.emplace(e->name, e.get());
        }
    }
}

hir::TypePtr IfaceTypes::resolve(hir::TypePtr t) const {
    for (int guard = 0; t && guard < 16; ++guard) {
        if (t->kind != hir::TypeKind::TypeAlias && t->kind != hir::TypeKind::Struct) {
            break;
        }
        if (t->kind == hir::TypeKind::Struct &&
            (structs_.count(t->name) > 0 || iface_names_.count(t->name) > 0 || find_enum(t))) {
            break;
        }
        auto it = program_.typedef_defs.find(t->name);
        if (it == program_.typedef_defs.end() || !it->second || it->second == t) {
            break;
        }
        t = it->second;
    }
    return t;
}

bool IfaceTypes::is_interface(const hir::TypePtr& type) const {
    auto t = resolve(type);
    if (!t) {
        return false;
    }
    if (t->kind == hir::TypeKind::Interface) {
        return true;
    }
    return t->kind == hir::TypeKind::Struct && iface_names_.count(t->name) > 0;
}

bool IfaceTypes::is_pointer(const hir::TypePtr& type) const {
    auto t = resolve(type);
    return t && (t->kind == hir::TypeKind::Pointer || t->kind == hir::TypeKind::Reference);
}

bool IfaceTypes::is_slice(const hir::TypePtr& type) const {
    auto t = resolve(type);
    return t && t->kind == hir::TypeKind::Array && !t->array_size;
}

const MirStruct* IfaceTypes::find_struct(const hir::TypePtr& t) const {
    if (!t || t->kind != hir::TypeKind::Struct) {
        return nullptr;
    }
    auto it = structs_.find(t->name);
    if (it != structs_.end()) {
        return it->second;
    }
    if (!t->type_args.empty()) {
        it = structs_.find(ast::typekey::struct_key_from_tree(t->name, t->type_args));
        if (it != structs_.end()) {
            return it->second;
        }
    }
    return nullptr;
}

const MirEnum* IfaceTypes::find_enum(const hir::TypePtr& t) const {
    if (!t || t->name.empty()) {
        return nullptr;
    }
    const std::string name = enum_name_of(t->name);
    auto it = enums_.find(name);
    if (it != enums_.end()) {
        return it->second;
    }
    const std::string base = ast::typekey::spec_base_name(name);
    if (base != name) {
        it = enums_.find(base);
        if (it != enums_.end()) {
            return it->second;
        }
    }
    return nullptr;
}

std::vector<hir::TypePtr> IfaceTypes::enum_payload_types(const MirEnum& e, const hir::TypePtr& t,
                                                         bool& unresolved) const {
    std::unordered_map<std::string, hir::TypePtr> subst;
    if (!e.generic_params.empty()) {
        std::vector<hir::TypePtr> args = t->type_args;
        if (args.empty()) {
            // '$'エンコード名で届いた場合は名前から型引数を復元する
            std::string n = t->name;
            if (n.rfind(kTaggedUnionPrefix, 0) == 0) {
                n = n.substr(std::string(kTaggedUnionPrefix).size());
            }
            if (ast::typekey::is_encoded_key(n)) {
                args = ast::typekey::decode_type_args(n);
            }
        }
        if (args.size() == e.generic_params.size()) {
            for (size_t i = 0; i < args.size(); ++i) {
                subst[e.generic_params[i]] = args[i];
            }
        }
    }
    std::vector<hir::TypePtr> out;
    for (const auto& member : e.members) {
        for (const auto& field : member.fields) {
            hir::TypePtr ft = field.second;
            if (!ft) {
                unresolved = true;
                continue;
            }
            if (!e.generic_params.empty()) {
                if (!subst.empty()) {
                    ft = ast::substitute_type_params(ft, subst);
                }
                if (mentions_param(ft, e.generic_params, 0)) {
                    unresolved = true;
                    continue;
                }
            }
            out.push_back(ft);
        }
    }
    return out;
}

bool IfaceTypes::carries(const hir::TypePtr& type) const {
    return carries_impl(type, 0);
}

bool IfaceTypes::carries_impl(const hir::TypePtr& type, int depth) const {
    auto t = resolve(type);
    if (!t || depth > kMaxPathDepth * 4) {
        return true;  // 型が分からない: 含みうる
    }
    switch (t->kind) {
        case hir::TypeKind::Interface:
            return true;
        case hir::TypeKind::Array:
            // スライスはデータを指すだけで、要素を値として含まない
            return t->array_size ? carries_impl(t->element_type, depth + 1) : false;
        case hir::TypeKind::Union: {
            const auto variants = ast::union_variant_types(t);
            if (variants.empty()) {
                return true;
            }
            for (const auto& v : variants) {
                if (carries_impl(v, depth + 1)) {
                    return true;
                }
            }
            return false;
        }
        case hir::TypeKind::Generic:
        case hir::TypeKind::Error:
        case hir::TypeKind::Inferred:
        case hir::TypeKind::TypeAlias:
            return true;
        case hir::TypeKind::Struct:
            break;
        default:
            return false;
    }
    if (iface_names_.count(t->name) > 0) {
        return true;
    }
    const std::string key = ast::typekey::encode_type_key(t);
    if (auto memo = carries_memo_.find(key); memo != carries_memo_.end()) {
        return memo->second;
    }
    // 自己参照の打ち切り（ポインタを介さない自己参照は型として作れない）
    carries_memo_[key] = false;
    bool result = false;
    if (const MirStruct* st = find_struct(t)) {
        for (const auto& field : st->fields) {
            if (carries_impl(field.type, depth + 1)) {
                result = true;
                break;
            }
        }
    } else if (const MirEnum* e = find_enum(t)) {
        bool unresolved = false;
        for (const auto& payload : enum_payload_types(*e, t, unresolved)) {
            if (carries_impl(payload, depth + 1)) {
                result = true;
                break;
            }
        }
        result |= unresolved;
    } else {
        result = true;  // 中身を辿れない型
    }
    carries_memo_[key] = result;
    return result;
}

bool IfaceTypes::may_hold_pointer(const hir::TypePtr& type) const {
    return may_hold_pointer_impl(type, 0);
}

bool IfaceTypes::may_hold_pointer_impl(const hir::TypePtr& type, int depth) const {
    auto t = resolve(type);
    if (!t || depth > kMaxPathDepth * 4) {
        return true;
    }
    switch (t->kind) {
        case hir::TypeKind::Void:
        case hir::TypeKind::Bool:
        case hir::TypeKind::Tiny:
        case hir::TypeKind::Short:
        case hir::TypeKind::Int:
        case hir::TypeKind::Long:
        case hir::TypeKind::UTiny:
        case hir::TypeKind::UShort:
        case hir::TypeKind::UInt:
        case hir::TypeKind::ULong:
        case hir::TypeKind::ISize:
        case hir::TypeKind::USize:
        case hir::TypeKind::Float:
        case hir::TypeKind::Double:
        case hir::TypeKind::UFloat:
        case hir::TypeKind::UDouble:
        case hir::TypeKind::Char:
        case hir::TypeKind::String:
        case hir::TypeKind::CString:
        case hir::TypeKind::Function:
        case hir::TypeKind::Null:
        case hir::TypeKind::LiteralUnion:
        case hir::TypeKind::Posedge:
        case hir::TypeKind::Negedge:
        case hir::TypeKind::Wire:
        case hir::TypeKind::Reg:
        case hir::TypeKind::Bit:
            return false;
        case hir::TypeKind::Interface:
        case hir::TypeKind::Pointer:
        case hir::TypeKind::Reference:
            return true;
        case hir::TypeKind::Array:
            // 長さの無い配列（スライス）はデータへのポインタを持つ
            return !t->array_size || may_hold_pointer_impl(t->element_type, depth + 1);
        case hir::TypeKind::Union: {
            const auto variants = ast::union_variant_types(t);
            if (variants.empty()) {
                return true;
            }
            for (const auto& v : variants) {
                if (may_hold_pointer_impl(v, depth + 1)) {
                    return true;
                }
            }
            return false;
        }
        case hir::TypeKind::Struct:
            break;
        default:
            return true;
    }
    if (iface_names_.count(t->name) > 0) {
        return true;
    }
    const std::string key = ast::typekey::encode_type_key(t);
    if (auto memo = pointer_memo_.find(key); memo != pointer_memo_.end()) {
        return memo->second;
    }
    pointer_memo_[key] = true;  // 自己参照の打ち切り（安全側）
    bool result = false;
    if (const MirStruct* st = find_struct(t)) {
        for (const auto& field : st->fields) {
            if (may_hold_pointer_impl(field.type, depth + 1)) {
                result = true;
                break;
            }
        }
    } else if (const MirEnum* e = find_enum(t)) {
        bool unresolved = false;
        for (const auto& payload : enum_payload_types(*e, t, unresolved)) {
            if (may_hold_pointer_impl(payload, depth + 1)) {
                result = true;
                break;
            }
        }
        result |= unresolved;
    } else {
        result = true;  // 中身を辿れない型
    }
    pointer_memo_[key] = result;
    return result;
}

std::vector<Path> IfaceTypes::leaves(const hir::TypePtr& type) const {
    std::vector<Path> out;
    Path path;
    collect_leaves(type, path, out, 0);
    return out;
}

void IfaceTypes::collect_leaves(const hir::TypePtr& type, Path& path, std::vector<Path>& out,
                                int depth) const {
    if (!carries(type)) {
        return;
    }
    auto t = resolve(type);
    if (!t || is_interface(t) || depth >= kMaxPathDepth || out.size() >= kMaxCellsPerLocal) {
        out.push_back(path);
        return;
    }
    if (t->kind == hir::TypeKind::Array) {
        if (t->array_size && *t->array_size <= kMaxExpandedArray) {
            for (uint32_t i = 0; i < *t->array_size; ++i) {
                path.push_back(i);
                collect_leaves(t->element_type, path, out, depth + 1);
                path.pop_back();
            }
        } else {
            out.push_back(path);  // 要素を区別しない1つのセル
        }
        return;
    }
    if (const MirStruct* st = find_struct(t)) {
        for (uint32_t i = 0; i < st->fields.size(); ++i) {
            if (!carries(st->fields[i].type)) {
                continue;
            }
            path.push_back(i);
            collect_leaves(st->fields[i].type, path, out, depth + 1);
            path.pop_back();
        }
        return;
    }
    out.push_back(path);  // 列挙型・共用体・中身を辿れない型は1つのセル
}

hir::TypePtr IfaceTypes::project(const hir::TypePtr& base, const PlaceProjection& proj) const {
    if (proj.result_type) {
        return proj.result_type;
    }
    auto t = resolve(base);
    if (!t) {
        return nullptr;
    }
    if (proj.kind == ProjectionKind::Field) {
        if (t->kind == hir::TypeKind::Pointer || t->kind == hir::TypeKind::Reference) {
            t = resolve(t->element_type);
        }
        const MirStruct* st = find_struct(t);
        if (st && proj.field_id < st->fields.size()) {
            return st->fields[proj.field_id].type;
        }
        return nullptr;
    }
    return t->element_type;
}

}  // namespace cm::mir::opt::iface
