// lowering.cpp - メインエントリポイントとヘルパー関数
#include "fwd.hpp"
#include "internal/base/taggedunion.hpp"
#include "internal/base/target.hpp"
#include "internal/syntax/ast/typedef.hpp"

#include <algorithm>
#include <memory>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

namespace cm::hir {

// メインエントリポイント
HirProgram HirLowering::lower(ast::Program& program) {
    debug::hir::log(debug::hir::Id::LowerStart);

    HirProgram hir;
    hir.filename = program.filename;

    // Pass 1: 構造体定義、enum定義、関数定義、コンストラクタ情報、importを収集
    for (auto& decl : program.declarations) {
        if (auto* st = decl->as<ast::StructDecl>()) {
            struct_defs_[st->name] = st;
        } else if (auto* func = decl->as<ast::FunctionDecl>()) {
            func_defs_[func->name] = func;
        } else if (auto* en = decl->as<ast::EnumDecl>()) {
            // v0.13.0: enum定義を登録（Tagged Union用）
            enum_defs_[en->name] = en;
            int64_t auto_value = 0;
            for (const auto& member : en->members) {
                std::string full_name = en->name + "::" + member.name;
                if (member.value.has_value()) {
                    // 明示的な値がある場合はそれを使用
                    enum_values_[full_name] = *member.value;
                    auto_value = *member.value + 1;
                } else {
                    // 値がない場合は自動割り当て（Associated Dataを持つvariantも含む）
                    enum_values_[full_name] = auto_value;
                    auto_value++;
                }
            }
        } else if (auto* td = decl->as<ast::TypedefDecl>()) {
            typedef_defs_[td->name] = td->type;
        } else if (auto* iface = decl->as<ast::InterfaceDecl>()) {
            // インターフェイス名を収集する（sizeof/alignofのfat pointer判定用）
            interface_names_.insert(iface->name);
        } else if (auto* impl = decl->as<ast::ImplDecl>()) {
            if (impl->is_ctor_impl && impl->target_type) {
                std::string type_name = type_to_string(*impl->target_type);
                for (auto& ctor : impl->constructors) {
                    if (ctor->params.empty()) {
                        types_with_default_ctor_.insert(type_name);
                    }
                }
            }
        } else if (auto* imp = decl->as<ast::ImportDecl>()) {
            // importエイリアスを先に登録
            std::string path_str = imp->path.to_string();
            debug::hir::log(debug::hir::Id::NodeCreate, "import path: " + path_str,
                            debug::Level::Debug);
            if (path_str == "std::io::println") {
                import_aliases_["println"] = "__println__";
                debug::hir::log(debug::hir::Id::NodeCreate,
                                "registered alias: println -> __println__", debug::Level::Debug);
            } else if (path_str == "std::io::print") {
                import_aliases_["print"] = "__print__";
            } else if (path_str == "std::io") {
                for (const auto& item : imp->items) {
                    if (item.name == "println") {
                        import_aliases_["println"] = "__println__";
                    } else if (item.name == "print") {
                        import_aliases_["print"] = "__print__";
                    }
                }
            }
        }
    }

    // 組み込みResult/Option型の完全登録
    // ユーザー定義型より先に登録されるが、ユーザーが同名のenum/structを定義した場合は上書きされる
    // 注: enum_defs_/struct_defs_はconst*を期待するため、静的定義を使用

    // ユーザー定義型がない場合のみ登録
    if (enum_defs_.find("Result") == enum_defs_.end()) {
        // 組み込みResult<T, E>のenum_values_を登録
        enum_values_["Result::Ok"] = 0;
        enum_values_["Result::Err"] = 1;
        debug::hir::log(debug::hir::Id::NodeCreate, "registered builtin Result::Ok/Err",
                        debug::Level::Debug);
    } else {
        debug::hir::log(debug::hir::Id::NodeCreate, "skipped builtin Result (user-defined exists)",
                        debug::Level::Debug);
    }

    if (enum_defs_.find("Option") == enum_defs_.end()) {
        // 組み込みOption<T>のenum_values_を登録
        enum_values_["Option::Some"] = 0;
        enum_values_["Option::None"] = 1;
        debug::hir::log(debug::hir::Id::NodeCreate, "registered builtin Option::Some/None",
                        debug::Level::Debug);
    } else {
        debug::hir::log(debug::hir::Id::NodeCreate, "skipped builtin Option (user-defined exists)",
                        debug::Level::Debug);
    }

    // Pass 2: 宣言を変換
    for (auto& decl : program.declarations) {
        if (auto* mod = decl->as<ast::ModuleDecl>()) {
            process_namespace(*mod, "", hir);
        } else if (auto hir_decl = lower_decl(*decl)) {
            hir.declarations.push_back(std::move(hir_decl));
        }
    }

    // ラムダ関数を追加
    for (auto& lambda_func : lambda_functions_) {
        auto decl = std::make_unique<HirDecl>(std::move(lambda_func));
        hir.declarations.push_back(std::move(decl));
    }
    lambda_functions_.clear();

    debug::hir::log(debug::hir::Id::LowerEnd,
                    std::to_string(hir.declarations.size()) + " declarations");
    return hir;
}

// ネストしたnamespaceを再帰的に処理
void HirLowering::process_namespace(ast::ModuleDecl& mod, const std::string& parent_namespace,
                                    HirProgram& hir) {
    std::string namespace_name = mod.path.segments.empty() ? "" : mod.path.segments[0];
    std::string full_namespace =
        parent_namespace.empty() ? namespace_name : parent_namespace + "::" + namespace_name;

    debug::hir::log(debug::hir::Id::NodeCreate, "processing namespace " + full_namespace,
                    debug::Level::Debug);

    for (auto& inner_decl : mod.declarations) {
        if (auto* nested_mod = inner_decl->as<ast::ModuleDecl>()) {
            process_namespace(*nested_mod, full_namespace, hir);
        } else if (auto* func = inner_decl->as<ast::FunctionDecl>()) {
            std::string original_name = func->name;
            func->name = full_namespace + "::" + original_name;
            if (auto hir_decl = lower_function(*func)) {
                hir.declarations.push_back(std::move(hir_decl));
            }
            func->name = original_name;
        } else if (auto* st = inner_decl->as<ast::StructDecl>()) {
            std::string original_name = st->name;
            st->name = full_namespace + "::" + original_name;
            if (auto hir_decl = lower_struct(*st)) {
                hir.declarations.push_back(std::move(hir_decl));
            }
            st->name = original_name;
        } else if (auto* gvar = inner_decl->as<ast::GlobalVarDecl>()) {
            // グローバル変数も修飾名で降下し、import元の同名グローバルとの衝突を防ぐ（名前空間内の非修飾参照は型チェッカーが修飾名へ書き換え済み）
            std::string original_name = gvar->name;
            gvar->name = full_namespace + "::" + original_name;
            if (auto hir_decl = lower_decl(*inner_decl)) {
                hir.declarations.push_back(std::move(hir_decl));
            }
            gvar->name = original_name;
        } else {
            if (auto hir_decl = lower_decl(*inner_decl)) {
                hir.declarations.push_back(std::move(hir_decl));
            }
        }
    }
}

// 構造体のdefaultメンバ名を取得
std::string HirLowering::get_default_member_name(const std::string& struct_name) const {
    auto it = struct_defs_.find(struct_name);
    if (it == struct_defs_.end())
        return "";
    for (const auto& field : it->second->fields) {
        if (field.is_default) {
            return field.name;
        }
    }
    return "";
}

// 演算子変換ヘルパー
HirOperatorKind HirLowering::convert_operator_kind(ast::OperatorKind kind) {
    switch (kind) {
        case ast::OperatorKind::Eq:
            return HirOperatorKind::Eq;
        case ast::OperatorKind::Ne:
            return HirOperatorKind::Ne;
        case ast::OperatorKind::Lt:
            return HirOperatorKind::Lt;
        case ast::OperatorKind::Gt:
            return HirOperatorKind::Gt;
        case ast::OperatorKind::Le:
            return HirOperatorKind::Le;
        case ast::OperatorKind::Ge:
            return HirOperatorKind::Ge;
        case ast::OperatorKind::Add:
            return HirOperatorKind::Add;
        case ast::OperatorKind::Sub:
            return HirOperatorKind::Sub;
        case ast::OperatorKind::Mul:
            return HirOperatorKind::Mul;
        case ast::OperatorKind::Div:
            return HirOperatorKind::Div;
        case ast::OperatorKind::Mod:
            return HirOperatorKind::Mod;
        case ast::OperatorKind::BitAnd:
            return HirOperatorKind::BitAnd;
        case ast::OperatorKind::BitOr:
            return HirOperatorKind::BitOr;
        case ast::OperatorKind::BitXor:
            return HirOperatorKind::BitXor;
        case ast::OperatorKind::Shl:
            return HirOperatorKind::Shl;
        case ast::OperatorKind::Shr:
            return HirOperatorKind::Shr;
        case ast::OperatorKind::Neg:
            return HirOperatorKind::Neg;
        case ast::OperatorKind::Not:
            return HirOperatorKind::Not;
        case ast::OperatorKind::BitNot:
            return HirOperatorKind::BitNot;
        default:
            return HirOperatorKind::Eq;
    }
}

bool HirLowering::is_compound_assign(ast::BinaryOp op) {
    switch (op) {
        case ast::BinaryOp::AddAssign:
        case ast::BinaryOp::SubAssign:
        case ast::BinaryOp::MulAssign:
        case ast::BinaryOp::DivAssign:
        case ast::BinaryOp::ModAssign:
        case ast::BinaryOp::BitAndAssign:
        case ast::BinaryOp::BitOrAssign:
        case ast::BinaryOp::BitXorAssign:
        case ast::BinaryOp::ShlAssign:
        case ast::BinaryOp::ShrAssign:
            return true;
        default:
            return false;
    }
}

HirBinaryOp HirLowering::get_base_op(ast::BinaryOp op) {
    switch (op) {
        case ast::BinaryOp::AddAssign:
            return HirBinaryOp::Add;
        case ast::BinaryOp::SubAssign:
            return HirBinaryOp::Sub;
        case ast::BinaryOp::MulAssign:
            return HirBinaryOp::Mul;
        case ast::BinaryOp::DivAssign:
            return HirBinaryOp::Div;
        case ast::BinaryOp::ModAssign:
            return HirBinaryOp::Mod;
        case ast::BinaryOp::BitAndAssign:
            return HirBinaryOp::BitAnd;
        case ast::BinaryOp::BitOrAssign:
            return HirBinaryOp::BitOr;
        case ast::BinaryOp::BitXorAssign:
            return HirBinaryOp::BitXor;
        case ast::BinaryOp::ShlAssign:
            return HirBinaryOp::Shl;
        case ast::BinaryOp::ShrAssign:
            return HirBinaryOp::Shr;
        default:
            return HirBinaryOp::Add;
    }
}

HirBinaryOp HirLowering::convert_binary_op(ast::BinaryOp op) {
    switch (op) {
        case ast::BinaryOp::Add:
            return HirBinaryOp::Add;
        case ast::BinaryOp::Sub:
            return HirBinaryOp::Sub;
        case ast::BinaryOp::Mul:
            return HirBinaryOp::Mul;
        case ast::BinaryOp::Div:
            return HirBinaryOp::Div;
        case ast::BinaryOp::Mod:
            return HirBinaryOp::Mod;
        case ast::BinaryOp::BitAnd:
            return HirBinaryOp::BitAnd;
        case ast::BinaryOp::BitOr:
            return HirBinaryOp::BitOr;
        case ast::BinaryOp::BitXor:
            return HirBinaryOp::BitXor;
        case ast::BinaryOp::Shl:
            return HirBinaryOp::Shl;
        case ast::BinaryOp::Shr:
            return HirBinaryOp::Shr;
        case ast::BinaryOp::And:
            return HirBinaryOp::And;
        case ast::BinaryOp::Or:
            return HirBinaryOp::Or;
        case ast::BinaryOp::Eq:
            return HirBinaryOp::Eq;
        case ast::BinaryOp::Ne:
            return HirBinaryOp::Ne;
        case ast::BinaryOp::Lt:
            return HirBinaryOp::Lt;
        case ast::BinaryOp::Gt:
            return HirBinaryOp::Gt;
        case ast::BinaryOp::Le:
            return HirBinaryOp::Le;
        case ast::BinaryOp::Ge:
            return HirBinaryOp::Ge;
        case ast::BinaryOp::Assign:
            return HirBinaryOp::Assign;
        default:
            return HirBinaryOp::Add;
    }
}

HirUnaryOp HirLowering::convert_unary_op(ast::UnaryOp op) {
    switch (op) {
        case ast::UnaryOp::Neg:
            return HirUnaryOp::Neg;
        case ast::UnaryOp::Not:
            return HirUnaryOp::Not;
        case ast::UnaryOp::BitNot:
            return HirUnaryOp::BitNot;
        case ast::UnaryOp::Deref:
            return HirUnaryOp::Deref;
        case ast::UnaryOp::AddrOf:
            return HirUnaryOp::AddrOf;
        case ast::UnaryOp::PreInc:
            return HirUnaryOp::PreInc;
        case ast::UnaryOp::PreDec:
            return HirUnaryOp::PreDec;
        case ast::UnaryOp::PostInc:
            return HirUnaryOp::PostInc;
        case ast::UnaryOp::PostDec:
            return HirUnaryOp::PostDec;
        case ast::UnaryOp::Try:
            return HirUnaryOp::Try;
        default:
            return HirUnaryOp::Neg;
    }
}

bool HirLowering::is_comparison_op(ast::BinaryOp op) {
    return op == ast::BinaryOp::Eq || op == ast::BinaryOp::Ne || op == ast::BinaryOp::Lt ||
           op == ast::BinaryOp::Gt || op == ast::BinaryOp::Le || op == ast::BinaryOp::Ge;
}

std::string HirLowering::hir_binary_op_to_string(HirBinaryOp op) {
    switch (op) {
        case HirBinaryOp::Add:
            return "Add";
        case HirBinaryOp::Sub:
            return "Sub";
        case HirBinaryOp::Mul:
            return "Mul";
        case HirBinaryOp::Div:
            return "Div";
        case HirBinaryOp::Mod:
            return "Mod";
        case HirBinaryOp::BitAnd:
            return "BitAnd";
        case HirBinaryOp::BitOr:
            return "BitOr";
        case HirBinaryOp::BitXor:
            return "BitXor";
        case HirBinaryOp::Shl:
            return "Shl";
        case HirBinaryOp::Shr:
            return "Shr";
        case HirBinaryOp::And:
            return "And";
        case HirBinaryOp::Or:
            return "Or";
        case HirBinaryOp::Eq:
            return "Eq";
        case HirBinaryOp::Ne:
            return "Ne";
        case HirBinaryOp::Lt:
            return "Lt";
        case HirBinaryOp::Gt:
            return "Gt";
        case HirBinaryOp::Le:
            return "Le";
        case HirBinaryOp::Ge:
            return "Ge";
        case HirBinaryOp::Assign:
            return "Assign";
        default:
            return "Unknown";
    }
}

std::string HirLowering::hir_unary_op_to_string(HirUnaryOp op) {
    switch (op) {
        case HirUnaryOp::Neg:
            return "Neg";
        case HirUnaryOp::Not:
            return "Not";
        case HirUnaryOp::BitNot:
            return "BitNot";
        case HirUnaryOp::Deref:
            return "Deref";
        case HirUnaryOp::AddrOf:
            return "AddrOf";
        case HirUnaryOp::PreInc:
            return "PreInc";
        case HirUnaryOp::PreDec:
            return "PreDec";
        case HirUnaryOp::PostInc:
            return "PostInc";
        case HirUnaryOp::PostDec:
            return "PostDec";
        default:
            return "Unknown";
    }
}

// 型アラインメント計算（sizeof/alignof用）
// 型サイズ一本化: ジェネリック構造体の具体化インスタンス（Pair<char,int>等）の型引数を仮引数名へ束縛し、フィールド型を再帰置換する（sizeof/alignの実レイアウト計算用）
// UnionType等のType派生はコピーがスライスするため置換対象外（そのまま返す。バリアント内の型パラメータは未対応）
static ast::TypePtr substitute_generic_args(
    const ast::TypePtr& t, const std::unordered_map<std::string, ast::TypePtr>& subst) {
    if (!t) {
        return t;
    }
    if ((t->kind == ast::TypeKind::Generic || t->kind == ast::TypeKind::Struct) &&
        t->type_args.empty()) {
        auto it = subst.find(t->name);
        if (it != subst.end()) {
            return it->second;
        }
    }
    const bool plain_kind = t->kind == ast::TypeKind::Generic || t->kind == ast::TypeKind::Struct ||
                            t->kind == ast::TypeKind::Pointer || t->kind == ast::TypeKind::Array;
    const bool needs_recurse = t->element_type || !t->type_args.empty();
    if (!plain_kind || !needs_recurse) {
        return t;
    }
    auto copy = std::make_shared<ast::Type>(*t);
    if (copy->element_type) {
        copy->element_type = substitute_generic_args(copy->element_type, subst);
    }
    for (auto& arg : copy->type_args) {
        arg = substitute_generic_args(arg, subst);
    }
    return copy;
}

// 型サイズ一本化: 具体化インスタンスの構造体定義から仮引数名→型引数の束縛表を作る
static std::unordered_map<std::string, ast::TypePtr> build_generic_subst(
    const ast::StructDecl* struct_def, const ast::TypePtr& type) {
    std::unordered_map<std::string, ast::TypePtr> subst;
    if (struct_def) {
        for (size_t i = 0; i < struct_def->generic_params.size() && i < type->type_args.size();
             ++i) {
            subst[struct_def->generic_params[i]] = type->type_args[i];
        }
    }
    return subst;
}

// 総称enumの具体化（Option<int>等）の仮引数名→型引数の束縛表を作る（仮引数名は旧形式・制約付き形式のどちらでも宣言され得る）
static std::unordered_map<std::string, ast::TypePtr> build_enum_generic_subst(
    const ast::EnumDecl& en, const ast::TypePtr& type) {
    std::unordered_map<std::string, ast::TypePtr> subst;
    if (!type) {
        return subst;
    }
    std::vector<std::string> params = en.generic_params;
    if (params.empty()) {
        for (const auto& gp : en.generic_params_v2) {
            params.push_back(gp.name);
        }
    }
    for (size_t i = 0; i < params.size() && i < type->type_args.size(); ++i) {
        subst[params[i]] = type->type_args[i];
    }
    return subst;
}

const ast::EnumDecl* HirLowering::find_enum_decl(const TypePtr& type) const {
    if (!type || type->name.empty()) {
        return nullptr;
    }
    std::string name = type->name;
    if (name.rfind("__TaggedUnion_", 0) == 0) {
        name = name.substr(14);
    }
    const auto lt = name.find('<');
    if (lt != std::string::npos) {
        name = name.substr(0, lt);
    }
    auto it = enum_defs_.find(name);
    return (it != enum_defs_.end()) ? it->second : nullptr;
}

int64_t HirLowering::calculate_enum_size(const ast::EnumDecl& en, const TypePtr& type) {
    // ペイロード無しenumはint（i32）として表現される
    if (!en.is_tagged_union()) {
        return 4;
    }
    // ペイロード付きenumは {i32 tag, [N x i8] payload} で表現される。
    // 総称enumは型引数を仮引数へ束縛した置換後のペイロード型で測る
    const auto subst = build_enum_generic_subst(en, type);
    auto resolve = [&](const TypePtr& t) {
        return subst.empty() ? t : substitute_generic_args(t, subst);
    };
    const int64_t max_variant = cm::tagged_union::max_variant_payload(
        en.members, [&](const TypePtr& t) { return calculate_type_size(resolve(t)); },
        [&](const TypePtr& t) { return calculate_type_align(resolve(t)); });
    return cm::tagged_union::alloc_size(cm::tagged_union::payload_size(max_variant, 0));
}

// typedefエイリアス（typedef Ints = int[] 等）を実体型へ再帰解決する。
// matchのペイロード束縛型が未解決のままだとMIRの添字loweringがスライスと認識できず、生Index投影でSIGBUS/SEGVになる
TypePtr HirLowering::resolve_typedef_alias(const TypePtr& type) const {
    TypePtr t = type;
    // エイリアスのエイリアスも辿る（自己参照typedefの無限ループは深さ上限で防ぐ）
    for (int depth = 0; t && !t->name.empty() && depth < 16; ++depth) {
        auto it = typedef_defs_.find(t->name);
        if (it == typedef_defs_.end() || !it->second) {
            break;
        }
        t = it->second;
    }
    return t;
}

int64_t HirLowering::calculate_type_align(const TypePtr& type) {
    if (!type)
        return 1;

    switch (type->kind) {
        case ast::TypeKind::Bool:
        case ast::TypeKind::Tiny:
        case ast::TypeKind::UTiny:
        case ast::TypeKind::Char:
            return 1;

        case ast::TypeKind::Short:
        case ast::TypeKind::UShort:
            return 2;

        case ast::TypeKind::Int:
        case ast::TypeKind::UInt:
        case ast::TypeKind::Float:
        case ast::TypeKind::UFloat:
            return 4;

        case ast::TypeKind::Long:
        case ast::TypeKind::ULong:
        case ast::TypeKind::Double:
        case ast::TypeKind::UDouble:
            return 8;

        case ast::TypeKind::Pointer:
        case ast::TypeKind::Reference:
        case ast::TypeKind::String:
            return cm::target_pointer_size();  // ポインタ幅はターゲット依存

        case ast::TypeKind::Array:
            if (type->element_type) {
                return calculate_type_align(type->element_type);
            }
            return 8;

        case ast::TypeKind::Struct: {
            // インターフェイス値（fat pointer）のアライメントはポインタ幅
            if (interface_names_.count(type->name) > 0) {
                return cm::interface_fat_ptr_align();
            }
            // まずtypedefとして解決を試みる
            auto td_it = typedef_defs_.find(type->name);
            if (td_it != typedef_defs_.end()) {
                return calculate_type_align(td_it->second);
            }
            // 構造体のアラインメント = 最大フィールドのアラインメント
            auto it = struct_defs_.find(type->name);
            if (it != struct_defs_.end()) {
                // 型サイズ一本化: 具体化インスタンスは置換後フィールドで最大アラインメントを取る
                const auto subst = (!type->type_args.empty() && !it->second->generic_params.empty())
                                       ? build_generic_subst(it->second, type)
                                       : std::unordered_map<std::string, ast::TypePtr>{};
                int64_t max_align = 1;
                for (const auto& field : it->second->fields) {
                    const auto ft =
                        subst.empty() ? field.type : substitute_generic_args(field.type, subst);
                    int64_t field_align = calculate_type_align(ft);
                    if (field_align > max_align)
                        max_align = field_align;
                }
                return max_align;
            }
            // enumはタグ付きユニオン {i32, [N x i8]}・ペイロード無しのint（i32）のどちらもアライメント4（従来は不明な構造体の8へ落ちていた）
            if (find_enum_decl(type)) {
                return cm::tagged_union::kAlign;
            }
            return 8;
        }

        case ast::TypeKind::Union:
            // typedefユニオン（int | long等）もcodegenではタグ付きユニオン {i32, [N x i8]} で、アライメントはタグと同じ4（従来はバリアントの最大アラインメントを返し、MIR・codegenの実レイアウトとずれていた）
            return cm::tagged_union::kAlign;

        case ast::TypeKind::Generic: {
            // 型サイズ一本化: 具体化インスタンスは置換後フィールドの最大アラインメント（従来はdefaultの8で、charのみの特殊化を含む外側構造体のレイアウトが過大整列していた）
            auto it = struct_defs_.find(type->name);
            if (it != struct_defs_.end() && it->second) {
                const auto subst = build_generic_subst(it->second, type);
                int64_t max_align = 1;
                for (const auto& field : it->second->fields) {
                    int64_t field_align =
                        calculate_type_align(substitute_generic_args(field.type, subst));
                    if (field_align > max_align) {
                        max_align = field_align;
                    }
                }
                return max_align;
            }
            // 総称enumの具体化（Option<int>等）もenumと同じアライメント4
            if (find_enum_decl(type)) {
                return cm::tagged_union::kAlign;
            }
            return 8;
        }

        case ast::TypeKind::TypeAlias: {
            // typedef: 元の型のアラインメントを返す
            auto it = typedef_defs_.find(type->name);
            if (it != typedef_defs_.end()) {
                return calculate_type_align(it->second);
            }
            return 8;
        }

        case ast::TypeKind::Void:
            return 1;

        default:
            return 8;
    }
}

// 構造体のレイアウト計算（サイズ, アラインメント）
std::pair<int64_t, int64_t> HirLowering::calculate_struct_layout(
    const std::vector<ast::Field>& fields) {
    int64_t offset = 0;
    int64_t max_align = 1;

    for (const auto& field : fields) {
        int64_t field_size = calculate_type_size(field.type);
        int64_t field_align = calculate_type_align(field.type);

        if (field_align > max_align)
            max_align = field_align;

        // フィールドのアラインメントに合わせてオフセットを調整
        if (field_align > 0 && offset % field_align != 0) {
            offset = ((offset / field_align) + 1) * field_align;
        }

        offset += field_size;
    }

    // 構造体全体のサイズをアラインメントの倍数に切り上げ
    if (max_align > 0 && offset % max_align != 0) {
        offset = ((offset / max_align) + 1) * max_align;
    }

    return {offset > 0 ? offset : 1, max_align};  // 空の構造体は最小1バイト
}

// 型サイズ計算（sizeof用）
int64_t HirLowering::calculate_type_size(const TypePtr& type) {
    if (!type)
        return 0;

    switch (type->kind) {
        case ast::TypeKind::Bool:
        case ast::TypeKind::Tiny:
        case ast::TypeKind::UTiny:
        case ast::TypeKind::Char:
            return 1;

        case ast::TypeKind::Short:
        case ast::TypeKind::UShort:
            return 2;

        case ast::TypeKind::Int:
        case ast::TypeKind::UInt:
        case ast::TypeKind::Float:
        case ast::TypeKind::UFloat:
            return 4;

        case ast::TypeKind::Long:
        case ast::TypeKind::ULong:
        case ast::TypeKind::Double:
        case ast::TypeKind::UDouble:
            return 8;

        case ast::TypeKind::Pointer:
        case ast::TypeKind::Reference:
            return cm::target_pointer_size();  // ポインタ幅はターゲット依存

        case ast::TypeKind::Array:
            if (type->element_type && type->array_size.has_value()) {
                return calculate_type_size(type->element_type) * type->array_size.value();
            }
            return cm::target_pointer_size();  // 動的配列はポインタサイズ

        case ast::TypeKind::Struct: {
            // インターフェイス値はfat pointer（dataポインタ+vtableポインタ）でポインタ2個分。
            // 従来は構造体定義が引けず「不明な構造体」のポインタサイズ8に落ち、__sizeof__(インターフェース)が過小だった
            if (interface_names_.count(type->name) > 0) {
                return cm::interface_fat_ptr_size();
            }
            // まずtypedefとして解決を試みる
            auto td_it = typedef_defs_.find(type->name);
            if (td_it != typedef_defs_.end()) {
                return calculate_type_size(td_it->second);
            }
            // アラインメントを考慮した構造体のサイズを計算
            auto it = struct_defs_.find(type->name);
            if (it != struct_defs_.end()) {
                // 型サイズ一本化: 具体化インスタンス（Pair<char,int>等はStructキンドで届く）は型引数を仮引数へ束縛して置換後フィールドで畳む
                // （従来は未置換のフィールド型（仮引数名A/B→default 8）で計算され、sizeof(Pair<char,int>)=16等の誤値をユーザーへ返していた）
                if (!type->type_args.empty() && !it->second->generic_params.empty()) {
                    const auto subst = build_generic_subst(it->second, type);
                    std::vector<ast::Field> subst_fields;
                    subst_fields.reserve(it->second->fields.size());
                    for (const auto& field : it->second->fields) {
                        ast::Field f;
                        f.name = field.name;
                        f.type = substitute_generic_args(field.type, subst);
                        subst_fields.push_back(std::move(f));
                    }
                    return calculate_struct_layout(subst_fields).first;
                }
                auto [size, align] = calculate_struct_layout(it->second->fields);
                return size;
            }
            // enum（ペイロード無しはint、ペイロード付きはタグ付きユニオン）。
            // 従来はenum定義を引かず下の不明な構造体のポインタサイズへ落ち、__sizeof__(enum)・enumフィールド入り構造体のサイズが実レイアウトを下回っていた
            if (const auto* en = find_enum_decl(type)) {
                return calculate_enum_size(*en, type);
            }
            return cm::target_pointer_size();  // 不明な構造体はポインタサイズと仮定
        }

        case ast::TypeKind::Union: {
            // typedefユニオン（int | long等）もcodegenではタグ付きユニオン {i32 tag, [N x i8] payload}（MIRのlayout_sizeと同一基準）。
            // 従来はペイロードを自然アラインメントで置きペイロード下限も無い独自計算で、int | longを16・int | charを8と実レイアウト（12）からずらしていた
            int64_t max_variant = 0;
            for (const auto& variant : ast::union_variant_types(type)) {
                max_variant = std::max(max_variant, calculate_type_size(variant));
            }
            return cm::tagged_union::alloc_size(cm::tagged_union::payload_size(max_variant, 0));
        }

        case ast::TypeKind::TypeAlias: {
            // typedef: 元の型のサイズを返す
            auto it = typedef_defs_.find(type->name);
            if (it != typedef_defs_.end()) {
                return calculate_type_size(it->second);
            }
            return 8;
        }

        case ast::TypeKind::LiteralUnion:
            // リテラルユニオンは文字列として扱う
            return 8;

        case ast::TypeKind::String:
            return cm::target_pointer_size();  // 文字列はポインタサイズ

        case ast::TypeKind::Void:
            return 0;

        case ast::TypeKind::Generic: {
            // 型サイズ一本化: 具体化インスタンス（Pair<char,int>等）は型引数を仮引数へ束縛し、置換後フィールドの実レイアウトを畳む
            // （従来はフィールド数×8の見積もりでsizeof(Pair<char,int>)=16等の誤値をユーザーへ返し、未知名は暫定256バイトだった）
            if (!type->name.empty() && struct_defs_.count(type->name) > 0) {
                const auto* struct_def = struct_defs_.at(type->name);
                if (struct_def) {
                    if (struct_def->fields.empty()) {
                        // 空の構造体は最小1バイト
                        return 1;
                    }
                    const auto subst = build_generic_subst(struct_def, type);
                    std::vector<ast::Field> subst_fields;
                    subst_fields.reserve(struct_def->fields.size());
                    for (const auto& field : struct_def->fields) {
                        ast::Field f;
                        f.name = field.name;
                        f.type = substitute_generic_args(field.type, subst);
                        subst_fields.push_back(std::move(f));
                    }
                    return calculate_struct_layout(subst_fields).first;
                }
            }
            // 総称enumの具体化（Option<int>等）は型引数で置換したペイロードからタグ付きユニオンのサイズを畳む
            if (const auto* en = find_enum_decl(type)) {
                return calculate_enum_size(*en, type);
            }
            // 未解決の型パラメータ・未知名はポインタサイズを仮定する（ジェネリック関数内のsizeof(T)はsizeof_forマーカー経路がモノモーフ化時に実レイアウトで解決する）
            return 8;
        }

        default:
            return 8;  // 不明な型はポインタサイズと仮定
    }
}

}  // namespace cm::hir
