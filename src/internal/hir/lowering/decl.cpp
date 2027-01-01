// lowering_decl.cpp - 宣言のlowering
#include "fwd.hpp"
#include "internal/base/mangle.hpp"

#include <memory>
#include <string>
#include <utility>
#include <vector>

namespace cm::hir {

namespace {

// 式の位置。構文解析が位置を付けない式（二項演算・三項演算子・添字・メンバ参照など）は、部分式の位置を合わせた範囲にする
Span expr_extent(const ast::Expr& expr, int depth = 0) {
    if (expr.span.start != 0 || expr.span.end != 0 || depth > 256) {
        return expr.span;
    }
    Span out = Span::empty();
    bool found = false;
    auto add = [&](const ast::ExprPtr& sub) {
        if (!sub) {
            return;
        }
        const Span s = expr_extent(*sub, depth + 1);
        if (s.start == 0 && s.end == 0) {
            return;
        }
        out = found ? out.merge(s) : s;
        found = true;
    };
    if (const auto* bin = expr.as<ast::BinaryExpr>()) {
        add(bin->left);
        add(bin->right);
    } else if (const auto* un = expr.as<ast::UnaryExpr>()) {
        add(un->operand);
    } else if (const auto* tern = expr.as<ast::TernaryExpr>()) {
        add(tern->condition);
        add(tern->then_expr);
        add(tern->else_expr);
    } else if (const auto* cast = expr.as<ast::CastExpr>()) {
        add(cast->operand);
    } else if (const auto* idx = expr.as<ast::IndexExpr>()) {
        add(idx->object);
        add(idx->index);
    } else if (const auto* mem = expr.as<ast::MemberExpr>()) {
        add(mem->object);
        for (const auto& arg : mem->args) {
            add(arg);
        }
    }
    return out;
}

}  // namespace

// 宣言の変換
HirDeclPtr HirLowering::lower_decl(ast::Decl& decl) {
    if (auto* func = decl.as<ast::FunctionDecl>()) {
        return lower_function(*func);
    } else if (auto* st = decl.as<ast::StructDecl>()) {
        return lower_struct(*st);
    } else if (auto* iface = decl.as<ast::InterfaceDecl>()) {
        return lower_interface(*iface);
    } else if (auto* impl = decl.as<ast::ImplDecl>()) {
        return lower_impl(*impl);
    } else if (auto* imp = decl.as<ast::ImportDecl>()) {
        return lower_import(*imp);
    } else if (auto* use = decl.as<ast::UseDecl>()) {
        return lower_use(*use);
    } else if (auto* en = decl.as<ast::EnumDecl>()) {
        return lower_enum(*en);
    } else if (auto* td = decl.as<ast::TypedefDecl>()) {
        return lower_typedef(*td);
    } else if (auto* gv = decl.as<ast::GlobalVarDecl>()) {
        return lower_global_var(*gv);
    } else if (auto* mod = decl.as<ast::ModuleDecl>()) {
        return lower_module(*mod);
    } else if (auto* extern_block = decl.as<ast::ExternBlockDecl>()) {
        return lower_extern_block(*extern_block);
    } else if (auto* initial_block = decl.as<ast::InitialBlockDecl>()) {
        return lower_initial_block(*initial_block);
    } else if (auto* macro = decl.as<ast::MacroDecl>()) {
        // v0.13.0: 型付きマクロをconst変数として処理
        return lower_macro(*macro);
    }
    return nullptr;
}

// extern "C" ブロック
HirDeclPtr HirLowering::lower_extern_block(ast::ExternBlockDecl& extern_block) {
    auto hir_extern = std::make_unique<HirExternBlock>();
    hir_extern->language = extern_block.language;
    for (const auto& func : extern_block.declarations) {
        auto hir_func = std::make_unique<HirFunction>();
        hir_func->name = func->name;
        hir_func->return_type = func->return_type;
        hir_func->is_extern = true;
        for (const auto& p : func->params) {
            hir_func->params.push_back(
                {p.name, p.type, p.default_value ? lower_expr(*p.default_value) : nullptr});
        }
        hir_extern->functions.push_back(std::move(hir_func));
    }
    return std::make_unique<HirDecl>(std::move(hir_extern));
}

// SV initial ブロック
HirDeclPtr HirLowering::lower_initial_block(ast::InitialBlockDecl& initial_block) {
    auto hir_initial = std::make_unique<HirInitialBlock>();
    // initialブロックはSVコード生成がHIR文を直接消費するため、SV専用ビルトインへの脱糖を抑止する（SV-N1）
    const bool saved_retained = hir_retained_context_;
    hir_retained_context_ = true;
    for (const auto& stmt : initial_block.body) {
        if (auto hir_stmt = lower_stmt(*stmt)) {
            hir_initial->body.push_back(std::move(hir_stmt));
        }
    }
    hir_retained_context_ = saved_retained;
    for (const auto& attr : initial_block.attributes) {
        hir_initial->attributes.push_back(attr.name);
    }
    return std::make_unique<HirDecl>(std::move(hir_initial));
}

// 関数
HirDeclPtr HirLowering::lower_function(ast::FunctionDecl& func) {
    debug::hir::log(debug::hir::Id::FunctionNode, "function " + func.name, debug::Level::Debug);
    debug::hir::log(debug::hir::Id::FunctionName, func.name, debug::Level::Trace);

    auto hir_func = std::make_unique<HirFunction>();
    hir_func->name = func.name;
    hir_func->return_type = func.return_type;
    hir_func->is_export = func.visibility == ast::Visibility::Export;
    hir_func->is_extern = func.is_extern;  // externフラグを伝播
    hir_func->is_inline = func.is_inline;  // R11: inlineフラグを伝播（従来はASTで消えていた）
    hir_func->is_async = func.is_async;    // asyncフラグを伝播
    hir_func->is_always = func.is_always;  // alwaysフラグを伝播
    // always_kind を伝搬（AST→HIR: enum値をintでキャスト）
    hir_func->always_kind =
        static_cast<hir::HirFunction::AlwaysKind>(static_cast<int>(func.always_kind));

    // SV属性を伝播（sv::latch, sv::clock_domain等）
    for (const auto& attr : func.attributes) {
        hir_func->attributes.push_back(attr.name);
    }

    // ジェネリックパラメータを処理
    for (const auto& param_name : func.generic_params) {
        HirGenericParam param;
        param.name = param_name;
        hir_func->generic_params.push_back(param);
    }

    debug::hir::log(debug::hir::Id::FunctionReturn,
                    func.return_type ? type_to_string(*func.return_type) : "void",
                    debug::Level::Trace);

    debug::hir::log(debug::hir::Id::FunctionParams, "count=" + std::to_string(func.params.size()),
                    debug::Level::Trace);
    for (const auto& param : func.params) {
        HirParam hp;
        hp.name = param.name;
        hp.type = param.type;
        // デフォルト引数式を保持（呼び出し省略時のMIR側補完に使用）
        if (param.default_value) {
            hp.default_value = lower_expr(*param.default_value);
        }
        hir_func->params.push_back(std::move(hp));
        debug::hir::dump_symbol(param.name, func.name,
                                param.type ? type_to_string(*param.type) : "auto");
    }

    debug::hir::log(debug::hir::Id::FunctionBody, "statements=" + std::to_string(func.body.size()),
                    debug::Level::Trace);
    // #[test]関数はSVテストベンチ生成がHIR文を直接消費するため、SV専用ビルトインへの脱糖を抑止する（SV-N1）
    bool is_test_fn = false;
    for (const auto& attr : func.attributes) {
        if (attr.name == "test") {
            is_test_fn = true;
            break;
        }
    }
    const bool saved_retained = hir_retained_context_;
    if (is_test_fn) {
        hir_retained_context_ = true;
    }
    for (auto& stmt : func.body) {
        if (auto hir_stmt = lower_stmt(*stmt)) {
            hir_func->body.push_back(std::move(hir_stmt));
        }
    }
    hir_retained_context_ = saved_retained;

    return std::make_unique<HirDecl>(std::move(hir_func));
}

// 構造体
HirDeclPtr HirLowering::lower_struct(ast::StructDecl& st) {
    debug::hir::log(debug::hir::Id::StructNode, "struct " + st.name, debug::Level::Debug);

    auto hir_st = std::make_unique<HirStruct>();
    hir_st->name = st.name;
    hir_st->is_export = st.visibility == ast::Visibility::Export;
    hir_st->is_extern = st.is_extern;
    hir_st->auto_impls = st.auto_impls;
    // 構造体属性を伝播（sv::packed/sv::unpacked 等、SV用）
    for (const auto& attr : st.attributes) {
        hir_st->attributes.push_back(attr.name);
    }
    for (const auto& iface_name : st.auto_impls) {
        if (iface_name == "Css") {
            hir_st->is_css = true;
            break;
        }
    }

    // ジェネリックパラメータを処理
    for (const auto& param_name : st.generic_params) {
        HirGenericParam param;
        param.name = param_name;
        hir_st->generic_params.push_back(param);
    }

    for (const auto& field : st.fields) {
        HirField hir_field;
        hir_field.name = field.name;
        hir_field.type = field.type;
        // フィールド属性を伝播（sv::param, output 等）
        for (const auto& attr : field.attributes) {
            hir_field.attributes.push_back(attr.name);
        }
        // フィールドデフォルト値を文字列表現に変換（SV用）
        if (field.default_value) {
            if (auto* lit = field.default_value->as<ast::LiteralExpr>()) {
                if (auto* ival = std::get_if<int64_t>(&lit->value)) {
                    hir_field.default_value_str = std::to_string(*ival);
                } else if (auto* bval = std::get_if<bool>(&lit->value)) {
                    hir_field.default_value_str = *bval ? "1'b1" : "1'b0";
                } else if (auto* sval = std::get_if<std::string>(&lit->value)) {
                    hir_field.default_value_str = *sval;
                }
            } else if (auto* ident = field.default_value->as<ast::IdentExpr>()) {
                // 識別子（ポート接続信号名など）
                hir_field.default_value_str = ident->name;
            } else if (auto* idx = field.default_value->as<ast::IndexExpr>()) {
                // 配列インデックスアクセス (例: tmds_r[0])
                if (auto* obj_ident = idx->object->as<ast::IdentExpr>()) {
                    std::string idx_str;
                    if (auto* idx_lit = idx->index->as<ast::LiteralExpr>()) {
                        if (auto* ival = std::get_if<int64_t>(&idx_lit->value)) {
                            idx_str = std::to_string(*ival);
                        }
                    } else if (auto* idx_ident = idx->index->as<ast::IdentExpr>()) {
                        idx_str = idx_ident->name;
                    }
                    if (!idx_str.empty()) {
                        hir_field.default_value_str = obj_ident->name + "[" + idx_str + "]";
                    }
                }
            }
        }
        hir_st->fields.push_back(std::move(hir_field));
        debug::hir::log(debug::hir::Id::StructField,
                        field.name + " : " + (field.type ? type_to_string(*field.type) : "auto"),
                        debug::Level::Trace);
    }

    return std::make_unique<HirDecl>(std::move(hir_st));
}

// インターフェース
HirDeclPtr HirLowering::lower_interface(ast::InterfaceDecl& iface) {
    debug::hir::log(debug::hir::Id::NodeCreate, "interface " + iface.name, debug::Level::Trace);

    auto hir_iface = std::make_unique<HirInterface>();
    hir_iface->name = iface.name;
    hir_iface->is_export = iface.visibility == ast::Visibility::Export;

    // ジェネリックパラメータを処理
    for (const auto& param_name : iface.generic_params) {
        HirGenericParam param;
        param.name = param_name;
        hir_iface->generic_params.push_back(param);
    }

    // 通常のメソッドシグネチャ
    for (const auto& method : iface.methods) {
        HirMethodSig sig;
        sig.name = method.name;
        sig.return_type = method.return_type;
        for (const auto& param : method.params) {
            sig.params.push_back(
                {param.name, param.type,
                 param.default_value ? lower_expr(*param.default_value) : nullptr});
        }
        hir_iface->methods.push_back(std::move(sig));
    }

    // 演算子シグネチャ
    for (const auto& op : iface.operators) {
        HirOperatorSig sig;
        sig.op = convert_operator_kind(op.op);
        sig.return_type = op.return_type;
        for (const auto& param : op.params) {
            sig.params.push_back(
                {param.name, param.type,
                 param.default_value ? lower_expr(*param.default_value) : nullptr});
        }
        hir_iface->operators.push_back(std::move(sig));
    }

    return std::make_unique<HirDecl>(std::move(hir_iface));
}

// impl
HirDeclPtr HirLowering::lower_impl(ast::ImplDecl& impl) {
    debug::hir::log(debug::hir::Id::NodeCreate, "impl " + impl.interface_name, debug::Level::Trace);

    auto hir_impl = std::make_unique<HirImpl>();
    hir_impl->interface_name = impl.interface_name;
    hir_impl->target_type = impl.target_type ? type_to_string(*impl.target_type) : "";
    hir_impl->is_ctor_impl = impl.is_ctor_impl;

    // ジェネリックパラメータを処理
    for (const auto& param_name : impl.generic_params) {
        HirGenericParam param;
        param.name = param_name;
        hir_impl->generic_params.push_back(param);
    }

    // where句を処理
    for (const auto& clause : impl.where_clauses) {
        HirWhereClause hir_clause;
        hir_clause.type_param = clause.type_param;
        hir_clause.constraint_type = clause.constraint_type;
        hir_impl->where_clauses.push_back(hir_clause);
    }

    // コンストラクタ専用implの場合、コンストラクタ/デストラクタをlower
    if (impl.is_ctor_impl) {
        for (auto& ctor : impl.constructors) {
            auto hir_func = std::make_unique<HirFunction>();
            std::string mangled_name = mangle::ctor_name(
                hir_impl->target_type, !ctor->params.empty(), ctor->params.size());
            hir_func->name = mangled_name;
            hir_func->return_type = ast::make_void();
            hir_func->is_constructor = true;

            // selfはポインタ型として定義（MIRで暗黙的にポインタとして扱う）
            hir_func->params.push_back({"self", ast::make_pointer(impl.target_type), nullptr});
            for (const auto& param : ctor->params) {
                hir_func->params.push_back(
                    {param.name, param.type,
                     param.default_value ? lower_expr(*param.default_value) : nullptr});
            }

            for (auto& stmt : ctor->body) {
                if (auto hir_stmt = lower_stmt(*stmt)) {
                    hir_func->body.push_back(std::move(hir_stmt));
                }
            }

            hir_impl->methods.push_back(std::move(hir_func));
        }

        // デストラクタをlower
        if (impl.destructor) {
            auto hir_func = std::make_unique<HirFunction>();
            hir_func->name = mangle::dtor_name(hir_impl->target_type);
            hir_func->return_type = ast::make_void();
            hir_func->is_destructor = true;

            // selfはポインタ型として定義（MIRで暗黙的にポインタとして扱う）
            hir_func->params.push_back({"self", ast::make_pointer(impl.target_type), nullptr});

            for (auto& stmt : impl.destructor->body) {
                if (auto hir_stmt = lower_stmt(*stmt)) {
                    hir_func->body.push_back(std::move(hir_stmt));
                }
            }

            hir_impl->methods.push_back(std::move(hir_func));
        }

        // 早期リターンを削除: メソッドも処理を続行
    }

    // メソッド実装の場合（is_ctor_impl時もメソッドがあれば処理）
    for (auto& method : impl.methods) {
        auto hir_func = std::make_unique<HirFunction>();

        // コンストラクタ判定: メソッド名が構造体名と一致する場合
        // target_type が "Point<T>" の場合、基本名 "Point" とメソッド名を比較
        std::string target_base_name = hir_impl->target_type;
        auto angle_pos = target_base_name.find('<');
        if (angle_pos != std::string::npos) {
            target_base_name = target_base_name.substr(0, angle_pos);
        }

        bool is_ctor = (method->name == target_base_name);
        if (is_ctor) {
            // コンストラクタとして__ctor_N形式にマングリング
            std::string mangled_name = mangle::ctor_name(
                hir_impl->target_type, !method->params.empty(), method->params.size());
            hir_func->name = mangled_name;
            hir_func->is_constructor = true;
        } else {
            hir_func->name = method->name;
        }

        hir_func->return_type = method->return_type;
        hir_func->is_static = method->is_static;  // staticフラグを継承

        for (const auto& gp : hir_impl->generic_params) {
            hir_func->generic_params.push_back(gp);
        }

        // staticメソッドではselfパラメータを追加しない
        if (impl.target_type && !method->is_static) {
            // selfはポインタ型として定義（MIRで暗黙的にポインタとして扱う）
            // Q5: 値enum（ペイロードなし）のselfは素の値渡しにする。実体はintで呼び出し側も値を渡すため、ポインタ形だとjs等のバックエンドで表現が割れる（LLVMはself特別処理で偶然整合していた）。メソッド内のself再代入はコピーに閉じる（enumは値意味論）
            bool value_enum_self = false;
            if (impl.target_type->kind == ast::TypeKind::Struct &&
                !impl.target_type->name.empty()) {
                auto en_it = enum_defs_.find(impl.target_type->name);
                if (en_it != enum_defs_.end() && en_it->second &&
                    !en_it->second->is_tagged_union()) {
                    value_enum_self = true;
                }
            }
            hir_func->params.push_back(
                {"self", value_enum_self ? impl.target_type : ast::make_pointer(impl.target_type),
                 nullptr});
        }

        for (const auto& param : method->params) {
            hir_func->params.push_back(
                {param.name, param.type,
                 param.default_value ? lower_expr(*param.default_value) : nullptr});
        }

        for (auto& stmt : method->body) {
            if (auto hir_stmt = lower_stmt(*stmt)) {
                hir_func->body.push_back(std::move(hir_stmt));
            }
        }

        hir_impl->methods.push_back(std::move(hir_func));
    }

    // 演算子実装
    for (auto& op : impl.operators) {
        auto hir_op = std::make_unique<HirOperatorImpl>();
        hir_op->op = convert_operator_kind(op->op);
        hir_op->return_type = op->return_type;

        for (const auto& param : op->params) {
            hir_op->params.push_back(
                {param.name, param.type,
                 param.default_value ? lower_expr(*param.default_value) : nullptr});
        }

        for (auto& stmt : op->body) {
            if (auto hir_stmt = lower_stmt(*stmt)) {
                hir_op->body.push_back(std::move(hir_stmt));
            }
        }

        hir_impl->operators.push_back(std::move(hir_op));
    }

    return std::make_unique<HirDecl>(std::move(hir_impl));
}

// インポート
HirDeclPtr HirLowering::lower_import(ast::ImportDecl& imp) {
    debug::hir::log(debug::hir::Id::NodeCreate, "import " + imp.path.to_string(),
                    debug::Level::Trace);

    auto hir_imp = std::make_unique<HirImport>();
    hir_imp->path = imp.path.segments;
    hir_imp->alias = "";

    // std::io からのインポート
    std::string path_str = imp.path.to_string();

    if (path_str == "std::io::println") {
        import_aliases_["println"] = "__println__";
    } else if (path_str == "std::io::print") {
        import_aliases_["print"] = "__print__";
    } else if (path_str == "std::io") {
        // ワイルドカードインポート時
        for (const auto& item : imp.items) {
            if (item.name == "println") {
                import_aliases_["println"] = "__println__";
            } else if (item.name == "print") {
                import_aliases_["print"] = "__print__";
            }
        }
    }

    return std::make_unique<HirDecl>(std::move(hir_imp));
}

// Use（FFI/モジュール）
HirDeclPtr HirLowering::lower_use(ast::UseDecl& use) {
    debug::hir::log(debug::hir::Id::NodeCreate, "use " + use.path.to_string(), debug::Level::Trace);

    // FFI useの場合はexternブロックとして処理
    if (use.kind == ast::UseDecl::FFIUse) {
        auto hir_extern = std::make_unique<HirExternBlock>();
        hir_extern->language = "C";                   // デフォルトはC ABI
        hir_extern->package_name = use.package_name;  // パッケージ名

        for (const auto& ffi_func : use.ffi_funcs) {
            auto hir_func = std::make_unique<HirFunction>();
            hir_func->name = ffi_func.name;
            hir_func->return_type = ffi_func.return_type;
            hir_func->is_extern = true;
            hir_func->is_variadic = ffi_func.is_variadic;  // 可変長引数フラグを伝播

            for (const auto& [param_name, param_type] : ffi_func.params) {
                // FFI宣言（名前と型のペアのみ）はデフォルト引数を持たない
                hir_func->params.push_back({param_name, param_type, nullptr});
            }

            // 名前空間エイリアスの場合、呼び出し時の名前をマップ
            if (use.alias) {
                std::string aliased_name = *use.alias + "::" + ffi_func.name;
                import_aliases_[aliased_name] = ffi_func.name;
            }

            hir_extern->functions.push_back(std::move(hir_func));
        }

        return std::make_unique<HirDecl>(std::move(hir_extern));
    }

    // 通常のモジュールuseの場合
    auto hir_imp = std::make_unique<HirImport>();
    hir_imp->path = use.path.segments;
    hir_imp->package_name = use.package_name;
    hir_imp->alias = use.alias.value_or("");

    return std::make_unique<HirDecl>(std::move(hir_imp));
}

// Enum（Associated Data対応）
HirDeclPtr HirLowering::lower_enum(ast::EnumDecl& en) {
    debug::hir::log(debug::hir::Id::NodeCreate, "enum " + en.name, debug::Level::Debug);

    auto hir_enum = std::make_unique<HirEnum>();
    hir_enum->name = en.name;
    hir_enum->is_export = en.visibility == ast::Visibility::Export;
    // 総称パラメータ名を保持（MIRのenum定義へ伝搬し、ペイロード型の具象化に使う）
    hir_enum->generic_params = en.generic_params;

    // タグ値は実行時タグの採番（enum_values_の自動割り当て）と同一規則で確定させる。
    // value_or(0)だと自動採番メンバが全て0になり、==の変種別比較やSVのenum宣言が実行時タグと食い違う
    int64_t auto_tag_value = 0;
    for (const auto& member : en.members) {
        HirEnumMember hir_member;
        hir_member.name = member.name;
        if (member.value.has_value()) {
            hir_member.value = *member.value;
            auto_tag_value = *member.value + 1;
        } else {
            hir_member.value = auto_tag_value;
            auto_tag_value++;
        }

        // Associated data フィールドをコピー
        for (const auto& [field_name, field_type] : member.fields) {
            hir_member.fields.emplace_back(field_name, field_type);
        }

        if (hir_member.has_data()) {
            debug::hir::log(debug::hir::Id::NodeCreate,
                            "  " + member.name + "(...) with " +
                                std::to_string(hir_member.fields.size()) + " fields",
                            debug::Level::Trace);
        }

        hir_enum->members.push_back(std::move(hir_member));
    }

    return std::make_unique<HirDecl>(std::move(hir_enum));
}

// Typedef
HirDeclPtr HirLowering::lower_typedef(ast::TypedefDecl& td) {
    debug::hir::log(debug::hir::Id::NodeCreate, "typedef " + td.name, debug::Level::Debug);

    auto hir_typedef = std::make_unique<HirTypedef>();
    hir_typedef->name = td.name;
    hir_typedef->type = td.type;

    return std::make_unique<HirDecl>(std::move(hir_typedef));
}

// グローバル変数/定数
HirDeclPtr HirLowering::lower_global_var(ast::GlobalVarDecl& gv) {
    debug::hir::log(debug::hir::Id::NodeCreate,
                    std::string(gv.is_const ? "const " : "var ") + gv.name, debug::Level::Debug);

    auto hir_global = std::make_unique<HirGlobalVar>();
    hir_global->name = gv.name;
    hir_global->type = gv.type;
    hir_global->is_const = gv.is_const;
    hir_global->is_assign = gv.is_assign;
    hir_global->is_export = (gv.visibility == ast::Visibility::Export);

    // 属性を伝搬（#[input], #[output] 等、SV用）
    // 引数付き属性（#[sv::memfile("font.hex")] 等）は name("arg") 形式で保持する
    for (const auto& attr : gv.attributes) {
        if (attr.args.empty()) {
            hir_global->attributes.push_back(attr.name);
        } else {
            std::string attr_str = attr.name + "(";
            for (size_t i = 0; i < attr.args.size(); ++i) {
                if (i > 0) {
                    attr_str += ", ";
                }
                attr_str += "\"" + attr.args[i] + "\"";
            }
            attr_str += ")";
            hir_global->attributes.push_back(attr_str);
        }
    }

    if (gv.init_expr) {
        hir_global->init = lower_expr(*gv.init_expr);
        // 初期化子の位置を保持する（入口の関数が無い出力先で実行時の初期化子を診断するときに指す。位置の無い二項演算などは部分式の位置から求める）
        if (hir_global->init) {
            hir_global->init->span = expr_extent(*gv.init_expr);
        }
    }

    return std::make_unique<HirDecl>(std::move(hir_global));
}

// Module/Namespace
HirDeclPtr HirLowering::lower_module(ast::ModuleDecl& mod) {
    std::string namespace_name = mod.path.segments.empty() ? "" : mod.path.segments[0];

    debug::hir::log(debug::hir::Id::NodeCreate, "namespace " + namespace_name, debug::Level::Debug);

    return nullptr;
}

// v0.13.0: マクロ定義（型付きマクロ = const変数として処理）
HirDeclPtr HirLowering::lower_macro(ast::MacroDecl& macro) {
    // 定数マクロのみサポート
    if (macro.kind != ast::MacroDecl::Kind::Constant) {
        debug::hir::log(debug::hir::Id::NodeCreate, "skipping non-constant macro: " + macro.name,
                        debug::Level::Debug);
        return nullptr;
    }

    debug::hir::log(debug::hir::Id::NodeCreate, "const macro " + macro.name, debug::Level::Debug);

    // v0.13.0: マクロ値を取得してmacro_*_values_に登録（定数展開用）
    if (macro.value) {
        // ラムダ式マクロの場合は関数として登録
        if (auto* lambda = macro.value->as<ast::LambdaExpr>()) {
            debug::hir::log(debug::hir::Id::NodeCreate,
                            "registered lambda macro as function: " + macro.name,
                            debug::Level::Debug);

            // ラムダ式をHirFunctionとして登録
            auto hir_func = std::make_unique<HirFunction>();
            hir_func->name = macro.name;
            hir_func->return_type = lambda->return_type ? lambda->return_type : ast::make_void();

            // パラメータをコピー
            for (const auto& param : lambda->params) {
                HirParam hir_param;
                hir_param.name = param.name;
                hir_param.type = param.type;
                hir_func->params.push_back(std::move(hir_param));
            }

            // ボディをlower
            if (lambda->is_expr_body()) {
                // 式形式: => expr を return expr; として処理
                auto& expr_body = std::get<ast::ExprPtr>(lambda->body);
                auto ret_stmt = std::make_unique<HirReturn>();
                ret_stmt->value = lower_expr(*expr_body);
                auto hir_stmt = std::make_unique<HirStmt>(std::move(ret_stmt));
                hir_func->body.push_back(std::move(hir_stmt));
            } else {
                // ステートメントブロック形式
                auto& stmts = std::get<std::vector<ast::StmtPtr>>(lambda->body);
                for (const auto& stmt : stmts) {
                    hir_func->body.push_back(lower_stmt(*stmt));
                }
            }

            // lambda_functions_に追加（既存の仕組みを再利用）
            lambda_functions_.push_back(std::move(hir_func));

            return nullptr;  // グローバル変数ではなく関数として登録したのでnull
        }

        if (auto* lit = macro.value->as<ast::LiteralExpr>()) {
            // int型
            if (std::holds_alternative<int64_t>(lit->value)) {
                int64_t val = std::get<int64_t>(lit->value);
                macro_values_[macro.name] = val;
                debug::hir::log(debug::hir::Id::NodeCreate,
                                "registered int macro: " + macro.name + " = " + std::to_string(val),
                                debug::Level::Debug);
            }
            // string型
            else if (std::holds_alternative<std::string>(lit->value)) {
                std::string val = std::get<std::string>(lit->value);
                macro_string_values_[macro.name] = val;
                debug::hir::log(debug::hir::Id::NodeCreate,
                                "registered string macro: " + macro.name + " = \"" + val + "\"",
                                debug::Level::Debug);
            }
            // bool型
            else if (std::holds_alternative<bool>(lit->value)) {
                bool val = std::get<bool>(lit->value);
                macro_bool_values_[macro.name] = val;
                debug::hir::log(
                    debug::hir::Id::NodeCreate,
                    "registered bool macro: " + macro.name + " = " + (val ? "true" : "false"),
                    debug::Level::Debug);
            }
        }
    }

    // マクロをconst変数（HirGlobalVar）として変換
    auto hir_global = std::make_unique<HirGlobalVar>();
    hir_global->name = macro.name;
    hir_global->type = macro.type;
    hir_global->is_const = true;  // マクロは常にconst
    hir_global->is_export = macro.is_exported;

    // 値をlower
    if (macro.value) {
        hir_global->init = lower_expr(*macro.value);
    }

    return std::make_unique<HirDecl>(std::move(hir_global));
}

}  // namespace cm::hir
