// stmt.cpp - 文のlowering
#include "internal/base/format/text.hpp"
#include "internal/base/mangle.hpp"
#include "internal/hir/lowering/expr/internal.hpp"
#include "internal/hir/lowering/fwd.hpp"
#include "internal/syntax/ast/typekey.hpp"

#include <memory>
#include <string>
#include <utility>
#include <variant>
#include <vector>

namespace cm::hir {

// 文の変換
HirStmtPtr HirLowering::lower_stmt(ast::Stmt& stmt) {
    if (auto* let = stmt.as<ast::LetStmt>()) {
        return lower_let(*let);
    } else if (auto* ret = stmt.as<ast::ReturnStmt>()) {
        return lower_return(*ret);
    } else if (auto* if_stmt = stmt.as<ast::IfStmt>()) {
        return lower_if(*if_stmt);
    } else if (auto* while_stmt = stmt.as<ast::WhileStmt>()) {
        return lower_while(*while_stmt);
    } else if (auto* for_stmt = stmt.as<ast::ForStmt>()) {
        return lower_for(*for_stmt);
    } else if (auto* for_in = stmt.as<ast::ForInStmt>()) {
        return lower_for_in(*for_in);
    } else if (auto* switch_stmt = stmt.as<ast::SwitchStmt>()) {
        return lower_switch(*switch_stmt);
    } else if (auto* expr_stmt = stmt.as<ast::ExprStmt>()) {
        return lower_expr_stmt(*expr_stmt);
    } else if (auto* block_stmt = stmt.as<ast::BlockStmt>()) {
        return lower_block(*block_stmt);
    } else if (stmt.as<ast::BreakStmt>()) {
        return std::make_unique<HirStmt>(std::make_unique<HirBreak>());
    } else if (stmt.as<ast::ContinueStmt>()) {
        return std::make_unique<HirStmt>(std::make_unique<HirContinue>());
    } else if (auto* defer_stmt = stmt.as<ast::DeferStmt>()) {
        return lower_defer(*defer_stmt);
    } else if (auto* must_stmt = stmt.as<ast::MustBlockStmt>()) {
        return lower_must_block(*must_stmt);
    }
    return nullptr;
}

// defer文
HirStmtPtr HirLowering::lower_defer(ast::DeferStmt& defer) {
    auto hir_defer = std::make_unique<HirDefer>();
    if (defer.body) {
        hir_defer->body = lower_stmt(*defer.body);
    }
    return std::make_unique<HirStmt>(std::move(hir_defer));
}

// must {} ブロック（最適化禁止）
HirStmtPtr HirLowering::lower_must_block(ast::MustBlockStmt& must) {
    auto hir_must = std::make_unique<HirMustBlock>();
    for (auto& s : must.body) {
        if (auto hs = lower_stmt(*s)) {
            hir_must->body.push_back(std::move(hs));
        }
    }
    return std::make_unique<HirStmt>(std::move(hir_must));
}

// ブロック文
HirStmtPtr HirLowering::lower_block(ast::BlockStmt& block) {
    auto hir_block = std::make_unique<HirBlock>();
    for (auto& s : block.stmts) {
        if (auto hs = lower_stmt(*s)) {
            hir_block->stmts.push_back(std::move(hs));
        }
    }
    return std::make_unique<HirStmt>(std::move(hir_block));
}

// let文
HirStmtPtr HirLowering::lower_let(ast::LetStmt& let) {
    debug::hir::log(debug::hir::Id::LetLower, "let " + let.name, debug::Level::Debug);
    debug::hir::log(debug::hir::Id::LetName, let.name, debug::Level::Trace);

    if (let.is_const) {
        debug::hir::log(debug::hir::Id::LetConst, "const variable: " + let.name,
                        debug::Level::Trace);
    }
    if (let.is_static) {
        debug::hir::log(debug::hir::Id::LetLower, "static variable: " + let.name,
                        debug::Level::Debug);
    }

    auto hir_let = std::make_unique<HirLet>();
    hir_let->name = let.name;
    hir_let->type = let.type;
    hir_let->is_const = let.is_const;
    hir_let->is_static = let.is_static;

    if (let.type) {
        debug::hir::log(debug::hir::Id::LetType, type_to_string(*let.type), debug::Level::Trace);
    }

    if (let.init) {
        debug::hir::log(debug::hir::Id::LetInit, "initializer present", debug::Level::Trace);

        // move初期化の検出（真のゼロコストmove用）
        if (auto* move_expr = let.init->as<ast::MoveExpr>()) {
            (void)move_expr;  // 未使用警告を抑制（検出のみで実際の値は使用しない）
            hir_let->is_move = true;
            debug::hir::log(debug::hir::Id::LetInit,
                            "move initialization detected for: " + let.name, debug::Level::Debug);
        }

        // 暗黙的構造体リテラルに型を伝播
        if (let.type && let.type->kind == ast::TypeKind::Struct) {
            if (auto* struct_lit = let.init->as<ast::StructLiteralExpr>()) {
                if (struct_lit->type_name.empty()) {
                    struct_lit->type_name = let.type->name;
                    debug::hir::log(debug::hir::Id::LetInit,
                                    "Propagated type to implicit struct literal: " + let.type->name,
                                    debug::Level::Debug);
                }
            }
        }
        // 配列リテラルへの型伝播
        if (let.type && let.type->kind == ast::TypeKind::Array && let.type->element_type) {
            if (auto* array_lit = let.init->as<ast::ArrayLiteralExpr>()) {
                if (let.type->element_type->kind == ast::TypeKind::Struct) {
                    for (auto& elem : array_lit->elements) {
                        if (auto* struct_lit = elem->as<ast::StructLiteralExpr>()) {
                            if (struct_lit->type_name.empty()) {
                                struct_lit->type_name = let.type->element_type->name;
                            }
                        }
                    }
                }
            }
        }

        // initが構造体のコンストラクタ呼び出しかチェック
        bool is_constructor_init = false;
        if (auto* call = let.init->as<ast::CallExpr>()) {
            if (auto* ident = call->callee->as<ast::IdentExpr>()) {
                if (let.type && ident->name == let.type->name) {
                    is_constructor_init = true;
                    std::vector<ast::ExprPtr> ctor_args_temp;
                    for (auto& arg : call->args) {
                        ctor_args_temp.push_back(std::move(arg));
                    }
                    let.ctor_args = std::move(ctor_args_temp);
                    let.has_ctor_call = true;
                    debug::hir::log(debug::hir::Id::LetInit,
                                    "Detected constructor init: " + ident->name + " with " +
                                        std::to_string(let.ctor_args.size()) + " args",
                                    debug::Level::Debug);
                }
            }
        }

        if (!is_constructor_init) {
            auto init_type = let.init->type;
            if (let.type && let.type->kind != ast::TypeKind::Struct && init_type &&
                init_type->kind == ast::TypeKind::Struct) {
                std::string default_member = get_default_member_name(init_type->name);
                if (!default_member.empty()) {
                    debug::hir::log(debug::hir::Id::LetInit,
                                    "Converting to default member access: " + default_member,
                                    debug::Level::Debug);
                    auto member = std::make_unique<HirMember>();
                    member->object = lower_expr(*let.init);
                    member->member = default_member;
                    hir_let->init = std::make_unique<HirExpr>(std::move(member), let.type);
                } else {
                    hir_let->init = lower_expr(*let.init);
                }
            } else {
                hir_let->init = lower_expr(*let.init);
            }

            // 初期化式がTagged Union型の場合、変数の型も同様に設定
            // これによりenum変数がTagged Union構造体として正しく型付けされる
            if (hir_let->init && hir_let->init->type) {
                const auto& init_type_name = hir_let->init->type->name;
                if (init_type_name.find("__TaggedUnion_") == 0) {
                    hir_let->type = hir_let->init->type;
                    // 総称enumの型引数は宣言型（MyOpt<string> 等）から補完する
                    // （checkerは構築式の結果へ型引数を充填しないため、==の深い比較でのペイロード型具象化に必要）
                    if (hir_let->type->type_args.empty() && let.type &&
                        !let.type->type_args.empty() &&
                        init_type_name == "__TaggedUnion_" + let.type->name) {
                        auto merged = std::make_shared<ast::Type>(*hir_let->type);
                        merged->type_args = let.type->type_args;
                        hir_let->type = merged;
                        // 初期化式（enum構築temp）の型にも反映する
                        // （MIRのcopy-propagationが変数参照を構築tempへ書き換えるため、temp型にも型引数が必要）
                        hir_let->init->type = merged;
                    }
                }
            }
        }
    }

    // コンストラクタ呼び出しの処理
    bool should_call_ctor = let.has_ctor_call;

    if (!should_call_ctor && !let.init && let.type) {
        std::string type_name = type_to_string(*let.type);
        if (types_with_default_ctor_.count(type_name)) {
            should_call_ctor = true;
            debug::hir::log(debug::hir::Id::LetInit,
                            "Implicit default constructor call for: " + type_name,
                            debug::Level::Debug);
        }
    }

    if (should_call_ctor && let.type) {
        // ジェネリック型は関数名ドメインの正準接頭辞で組む（Vector<Vector<int>> ->
        // Vector__Vector$1$3$int。移行計画①: 表示形Base<args>__ctorの産生を廃止）
        std::string type_name = let.type->type_args.empty()
                                    ? type_to_string(*let.type)
                                    : ast::typekey::fn_prefix_from_tree(*let.type);
        // ctorマングル名は正準ヘルパへ一本化（C16の規則集約。checker側と同一規則を共有する）
        std::string ctor_name =
            mangle::ctor_name(type_name, !let.ctor_args.empty(), let.ctor_args.size());

        debug::hir::log(debug::hir::Id::LetInit, "Adding constructor call: " + ctor_name,
                        debug::Level::Debug);

        auto ctor_call = std::make_unique<HirCall>();
        ctor_call->func_name = ctor_name;

        auto this_ref = std::make_unique<HirVarRef>();
        this_ref->name = let.name;
        ctor_call->args.push_back(std::make_unique<HirExpr>(std::move(this_ref), let.type));

        for (auto& arg : let.ctor_args) {
            ctor_call->args.push_back(lower_expr(*arg));
        }

        hir_let->ctor_call = std::make_unique<HirExpr>(std::move(ctor_call), ast::make_void());
    }

    return std::make_unique<HirStmt>(std::move(hir_let));
}

// return文
HirStmtPtr HirLowering::lower_return(ast::ReturnStmt& ret) {
    auto hir_ret = std::make_unique<HirReturn>();
    if (ret.value) {
        hir_ret->value = lower_expr(*ret.value);
    }
    return std::make_unique<HirStmt>(std::move(hir_ret));
}

// if文
HirStmtPtr HirLowering::lower_if(ast::IfStmt& if_stmt) {
    auto hir_if = std::make_unique<HirIf>();
    hir_if->cond = lower_expr(*if_stmt.condition);

    for (auto& s : if_stmt.then_block) {
        if (auto hs = lower_stmt(*s)) {
            hir_if->then_block.push_back(std::move(hs));
        }
    }

    for (auto& s : if_stmt.else_block) {
        if (auto hs = lower_stmt(*s)) {
            hir_if->else_block.push_back(std::move(hs));
        }
    }

    return std::make_unique<HirStmt>(std::move(hir_if));
}

// while文
HirStmtPtr HirLowering::lower_while(ast::WhileStmt& while_stmt) {
    auto hir_while = std::make_unique<HirWhile>();
    hir_while->cond = lower_expr(*while_stmt.condition);

    for (auto& s : while_stmt.body) {
        if (auto hs = lower_stmt(*s)) {
            hir_while->body.push_back(std::move(hs));
        }
    }

    return std::make_unique<HirStmt>(std::move(hir_while));
}

// for文
HirStmtPtr HirLowering::lower_for(ast::ForStmt& for_stmt) {
    auto hir_for = std::make_unique<HirFor>();

    if (for_stmt.init) {
        hir_for->init = lower_stmt(*for_stmt.init);
    }

    if (for_stmt.condition) {
        hir_for->cond = lower_expr(*for_stmt.condition);
    }

    if (for_stmt.update) {
        hir_for->update = lower_expr(*for_stmt.update);
    }

    for (auto& s : for_stmt.body) {
        if (auto hs = lower_stmt(*s)) {
            hir_for->body.push_back(std::move(hs));
        }
    }

    return std::make_unique<HirStmt>(std::move(hir_for));
}

// for-in文
HirStmtPtr HirLowering::lower_for_in(ast::ForInStmt& for_in) {
    debug::hir::log(debug::hir::Id::LoopLower, "Lowering for-in statement", debug::Level::Debug);

    // イテレータベース展開: for (x in collection) → while (iter.has_next()) { x = iter.next(); ...
    // }
    if (for_in.use_iterator) {
        debug::hir::log(debug::hir::Id::LoopLower,
                        "Using iterator pattern: " + for_in.iterator_type_name,
                        debug::Level::Debug);

        // HirBlockを使ってスコープを作成
        auto hir_block = std::make_unique<HirBlock>();

        // 1. イテレータ変数の宣言: auto __iter = collection.iter();
        std::string iter_name = "__for_in_iter_" + for_in.var_name;
        auto iter_let = std::make_unique<HirLet>();
        iter_let->name = iter_name;
        // イテレータ型を設定（Struct型として作成）
        if (!for_in.iterator_type_name.empty()) {
            iter_let->type = ast::make_named(for_in.iterator_type_name);
        }

        // collection.iter() 呼び出し
        auto iter_call = std::make_unique<HirCall>();
        std::string type_name =
            for_in.iterable->type ? ast::type_to_string(*for_in.iterable->type) : "";
        iter_call->func_name = type_name + "__iter";
        iter_call->args.push_back(lower_expr(*for_in.iterable));
        iter_let->init = std::make_unique<HirExpr>(std::move(iter_call), iter_let->type);
        // 合成ノードへ付与するイテレータ型（moveされる前に捕捉する）
        const auto iter_struct_type =
            iter_let->type ? iter_let->type : ast::make_named(for_in.iterator_type_name);

        hir_block->stmts.push_back(std::make_unique<HirStmt>(std::move(iter_let)));

        // 2. whileループ: while (__iter.has_next()) { ... }
        auto hir_while = std::make_unique<HirWhile>();

        // 条件: __iter.has_next()
        auto has_next_call = std::make_unique<HirCall>();
        has_next_call->func_name = for_in.iterator_type_name + "__has_next";
        // イテレータのアドレスを渡す（selfはポインタとして受け取る）。
        // 合成ノードにも実型を付与する（typed-hir-single-source 第2段）
        auto iter_ref = std::make_unique<HirVarRef>();
        iter_ref->name = iter_name;
        auto iter_addr = std::make_unique<HirUnary>();
        iter_addr->op = HirUnaryOp::AddrOf;
        iter_addr->operand = std::make_unique<HirExpr>(std::move(iter_ref), iter_struct_type);
        has_next_call->args.push_back(
            std::make_unique<HirExpr>(std::move(iter_addr), ast::make_pointer(iter_struct_type)));
        hir_while->cond = std::make_unique<HirExpr>(std::move(has_next_call), ast::make_bool());

        // ループ本体
        // var = __iter.next()
        auto elem_let = std::make_unique<HirLet>();
        elem_let->name = for_in.var_name;
        elem_let->type = for_in.var_type;

        auto next_call = std::make_unique<HirCall>();
        next_call->func_name = for_in.iterator_type_name + "__next";
        // イテレータのアドレスを渡す（selfはポインタとして受け取る）
        auto iter_ref2 = std::make_unique<HirVarRef>();
        iter_ref2->name = iter_name;
        auto iter_addr2 = std::make_unique<HirUnary>();
        iter_addr2->op = HirUnaryOp::AddrOf;
        iter_addr2->operand = std::make_unique<HirExpr>(std::move(iter_ref2), iter_struct_type);
        next_call->args.push_back(
            std::make_unique<HirExpr>(std::move(iter_addr2), ast::make_pointer(iter_struct_type)));
        elem_let->init = std::make_unique<HirExpr>(std::move(next_call), for_in.var_type);

        hir_while->body.push_back(std::make_unique<HirStmt>(std::move(elem_let)));

        // ユーザーのループ本体
        for (auto& s : for_in.body) {
            if (auto hs = lower_stmt(*s)) {
                hir_while->body.push_back(std::move(hs));
            }
        }

        hir_block->stmts.push_back(std::make_unique<HirStmt>(std::move(hir_while)));

        return std::make_unique<HirStmt>(std::move(hir_block));
    }

    // 従来のインデックスベース展開（配列/スライス用）
    auto hir_for = std::make_unique<HirFor>();

    auto iterable_type = for_in.iterable->type;
    bool is_fixed_array = iterable_type && iterable_type->kind == ast::TypeKind::Array &&
                          iterable_type->array_size.has_value();
    bool is_slice = iterable_type && iterable_type->kind == ast::TypeKind::Array &&
                    !iterable_type->array_size.has_value();
    bool is_string = iterable_type && iterable_type->kind == ast::TypeKind::String;

    std::string idx_name = "__for_in_idx_" + for_in.var_name;

    // iterable式はループ開始時に1回だけ評価する（副作用つき式が条件・要素取得で毎反復再評価される誤りの修正）。
    // 素の変数参照は再評価しても副作用がなく、反復中の要素変更の可視性も従来どおり保てるため直接参照のままにする
    const bool hoist_iterable = (is_fixed_array || is_slice || is_string) &&
                                for_in.iterable->as<ast::IdentExpr>() == nullptr;
    const std::string coll_name = "__for_in_coll_" + for_in.var_name;
    // iterable参照式を生成する（hoist時は一時変数への参照、非hoist時は従来どおりのlower_expr）
    auto make_iterable_ref = [&]() -> HirExprPtr {
        if (!hoist_iterable) {
            return lower_expr(*for_in.iterable);
        }
        auto coll_ref = std::make_unique<HirVarRef>();
        coll_ref->name = coll_name;
        return std::make_unique<HirExpr>(std::move(coll_ref), iterable_type);
    };

    // init: int __i = 0;
    auto init_let = std::make_unique<HirLet>();
    init_let->name = idx_name;
    init_let->type = ast::make_int();
    auto zero_lit = std::make_unique<HirLiteral>();
    zero_lit->value = int64_t{0};
    init_let->init = std::make_unique<HirExpr>(std::move(zero_lit), ast::make_int());
    hir_for->init = std::make_unique<HirStmt>(std::move(init_let));

    // cond: __i < size (固定配列) または __i < slice.len() (スライス)
    auto idx_ref = std::make_unique<HirVarRef>();
    idx_ref->name = idx_name;
    auto cond_binary = std::make_unique<HirBinary>();
    cond_binary->op = HirBinaryOp::Lt;
    cond_binary->lhs = std::make_unique<HirExpr>(std::move(idx_ref), ast::make_int());

    if (is_fixed_array) {
        uint32_t size = iterable_type->array_size.value();
        auto size_lit = std::make_unique<HirLiteral>();
        size_lit->value = static_cast<int64_t>(size);
        cond_binary->rhs = std::make_unique<HirExpr>(std::move(size_lit), ast::make_int());
    } else if (is_slice) {
        // スライスの場合: iterable.len() を呼び出す
        auto len_call = std::make_unique<HirCall>();
        len_call->func_name = "__builtin_slice_len";
        len_call->args.push_back(make_iterable_ref());
        cond_binary->rhs = std::make_unique<HirExpr>(std::move(len_call), ast::make_int());
    } else if (is_string) {
        // 文字列の場合: byte_len() と同じバイト長を境界にする（要素取得の byte_at と添字空間をそろえるバイト系の反復）
        auto len_call = std::make_unique<HirCall>();
        len_call->func_name = "__builtin_string_len";
        len_call->args.push_back(make_iterable_ref());
        cond_binary->rhs = std::make_unique<HirExpr>(std::move(len_call), ast::make_int());
    } else {
        // その他（エラーケース）: 0回ループ
        auto zero = std::make_unique<HirLiteral>();
        zero->value = int64_t{0};
        cond_binary->rhs = std::make_unique<HirExpr>(std::move(zero), ast::make_int());
    }
    hir_for->cond = std::make_unique<HirExpr>(std::move(cond_binary), ast::make_bool());

    // update: __i = __i + 1（合成ASTのlower_expr経由では部分式が型注釈を持たずerror型になるため、
    // 型付きHIRを直接構築する。typed-hir-single-source 第2段）
    auto upd_lhs_ref = std::make_unique<HirVarRef>();
    upd_lhs_ref->name = idx_name;
    auto upd_rhs_ref = std::make_unique<HirVarRef>();
    upd_rhs_ref->name = idx_name;
    auto upd_one = std::make_unique<HirLiteral>();
    upd_one->value = int64_t{1};
    auto upd_add = std::make_unique<HirBinary>();
    upd_add->op = HirBinaryOp::Add;
    upd_add->lhs = std::make_unique<HirExpr>(std::move(upd_rhs_ref), ast::make_int());
    upd_add->rhs = std::make_unique<HirExpr>(std::move(upd_one), ast::make_int());
    auto upd_assign = std::make_unique<HirBinary>();
    upd_assign->op = HirBinaryOp::Assign;
    upd_assign->lhs = std::make_unique<HirExpr>(std::move(upd_lhs_ref), ast::make_int());
    upd_assign->rhs = std::make_unique<HirExpr>(std::move(upd_add), ast::make_int());
    hir_for->update = std::make_unique<HirExpr>(std::move(upd_assign), ast::make_int());

    // ループ変数の初期化
    auto elem_let = std::make_unique<HirLet>();
    elem_let->name = for_in.var_name;
    elem_let->type = for_in.var_type;

    auto idx_ref3 = std::make_unique<HirVarRef>();
    idx_ref3->name = idx_name;
    if (is_string) {
        // 文字列は s.byte_at(__i) as char で生バイト（0..255）を読む（境界の byte_len() と同じバイト添字。コードポイント添字の charAt / s[i] を使うと非ASCIIで添字空間が食い違い '\0' を量産する）
        auto byte_at = std::make_unique<HirCall>();
        byte_at->func_name = "__builtin_string_byte_at";
        byte_at->args.push_back(make_iterable_ref());
        byte_at->args.push_back(std::make_unique<HirExpr>(std::move(idx_ref3), ast::make_int()));
        // byte_at の戻り値は int のため char（符号なし8bit）へ変換する（値域0..255なので切り詰めで値は変わらない）
        auto to_char = std::make_unique<HirCast>();
        to_char->operand = std::make_unique<HirExpr>(std::move(byte_at), ast::make_int());
        to_char->target_type = ast::make_char();
        elem_let->init = std::make_unique<HirExpr>(std::move(to_char), ast::make_char());
    } else {
        auto arr_expr = make_iterable_ref();
        auto index_expr = std::make_unique<HirIndex>();
        index_expr->object = std::move(arr_expr);
        index_expr->index = std::make_unique<HirExpr>(std::move(idx_ref3), ast::make_int());
        elem_let->init = std::make_unique<HirExpr>(std::move(index_expr), for_in.var_type);
        // 固定長配列は要素を所有して破棄するため、ループ変数は要素の複製を参照するだけで破棄しない
        elem_let->is_view = is_fixed_array;
    }

    hir_for->body.push_back(std::make_unique<HirStmt>(std::move(elem_let)));

    for (auto& s : for_in.body) {
        if (auto hs = lower_stmt(*s)) {
            hir_for->body.push_back(std::move(hs));
        }
    }

    if (!hoist_iterable) {
        return std::make_unique<HirStmt>(std::move(hir_for));
    }

    // 一時変数宣言（iterable式の1回評価）とforループをブロックで包み、一時変数のスコープをループに限定する
    auto coll_let = std::make_unique<HirLet>();
    coll_let->name = coll_name;
    coll_let->type = iterable_type;
    coll_let->init = lower_expr(*for_in.iterable);
    // 場所式（h.items等）の複製は所有者が破棄するため破棄しない（関数の戻り値等の一時は従来どおり所有する。判定はMIR lowering）
    coll_let->is_view = true;

    auto hoist_block = std::make_unique<HirBlock>();
    hoist_block->stmts.push_back(std::make_unique<HirStmt>(std::move(coll_let)));
    hoist_block->stmts.push_back(std::make_unique<HirStmt>(std::move(hir_for)));
    return std::make_unique<HirStmt>(std::move(hoist_block));
}

// switch文
HirStmtPtr HirLowering::lower_switch(ast::SwitchStmt& switch_stmt) {
    auto hir_switch = std::make_unique<HirSwitch>();
    hir_switch->expr = lower_expr(*switch_stmt.expr);
    // SVのcase修飾（#[sv::priority]/#[sv::unique0]）を引き継ぐ（SV-N3）
    hir_switch->sv_case_modifier = switch_stmt.sv_case_modifier;

    for (auto& case_ : switch_stmt.cases) {
        HirSwitchCase hir_case;

        if (case_.pattern) {
            hir_case.pattern = lower_pattern(*case_.pattern);
        }

        for (auto& stmt : case_.stmts) {
            if (auto hir_stmt = lower_stmt(*stmt)) {
                hir_case.stmts.push_back(std::move(hir_stmt));
            }
        }

        hir_switch->cases.push_back(std::move(hir_case));
    }

    return std::make_unique<HirStmt>(std::move(hir_switch));
}

// パターン
std::unique_ptr<HirSwitchPattern> HirLowering::lower_pattern(ast::Pattern& pattern) {
    auto hir_pattern = std::make_unique<HirSwitchPattern>();

    switch (pattern.kind) {
        case ast::PatternKind::Value:
            hir_pattern->kind = HirSwitchPattern::SingleValue;
            hir_pattern->value = lower_expr(*pattern.value);
            break;

        case ast::PatternKind::Range:
            hir_pattern->kind = HirSwitchPattern::Range;
            hir_pattern->range_start = lower_expr(*pattern.range_start);
            hir_pattern->range_end = lower_expr(*pattern.range_end);
            break;

        case ast::PatternKind::Or:
            hir_pattern->kind = HirSwitchPattern::Or;
            for (auto& sub_pattern : pattern.or_patterns) {
                hir_pattern->or_patterns.push_back(lower_pattern(*sub_pattern));
            }
            break;
    }

    return hir_pattern;
}

// 式文
HirStmtPtr HirLowering::lower_expr_stmt(ast::ExprStmt& expr_stmt) {
    if (!expr_stmt.expr)
        return nullptr;

    // v0.13.0: match式を文としてif-elseチェーンに変換
    if (auto* match_expr = expr_stmt.expr->as<ast::MatchExpr>()) {
        return lower_match_as_stmt(*match_expr);
    }

    // __asm__ / __llvm__ の特別処理
    if (auto* call = expr_stmt.expr->as<ast::CallExpr>()) {
        if (auto* ident = call->callee->as<ast::IdentExpr>()) {
            if (ident->name == "__asm__" || ident->name == "__llvm__") {
                // 引数から文字列リテラルを取得
                if (!call->args.empty()) {
                    if (auto* arg = call->args[0]->as<ast::LiteralExpr>()) {
                        if (std::holds_alternative<std::string>(arg->value)) {
                            auto hir_asm = std::make_unique<HirAsm>();
                            std::string code = std::get<std::string>(arg->value);

                            // ${+r:varname} パターンを検出して展開
                            // フォーマット: ${constraint:variable}
                            // 例: ${+r:x} → %0 (制約+r、変数x)
                            std::string processed_code;
                            std::string constraints;
                            std::vector<std::string> operand_vars;
                            size_t operand_idx = 0;

                            size_t pos = 0;
                            while (pos < code.size()) {
                                // ${...} パターンを探す
                                size_t start = code.find("${", pos);
                                if (start == std::string::npos) {
                                    processed_code += code.substr(pos);
                                    break;
                                }

                                // ${の前の部分を追加
                                processed_code += code.substr(pos, start - pos);

                                // }を探す
                                size_t end = code.find("}", start);
                                if (end == std::string::npos) {
                                    processed_code += code.substr(start);
                                    break;
                                }

                                // ${...} の内容を解析
                                std::string inner = code.substr(start + 2, end - start - 2);
                                size_t colon = inner.find(':');
                                if (colon != std::string::npos) {
                                    std::string constraint = inner.substr(0, colon);
                                    std::string varname = inner.substr(colon + 1);

                                    // 同じ変数名かつ同じ制約が既に登録されているかチェック
                                    // 注意:
                                    // 同じ変数でも制約が異なる場合は別オペランドとして登録する
                                    // これにより ${r:x} と ${=r:x} は別々のオペランドになる
                                    int existing_idx = -1;
                                    for (size_t i = 0; i < hir_asm->operands.size(); ++i) {
                                        if (hir_asm->operands[i].var_name == varname &&
                                            hir_asm->operands[i].constraint == constraint) {
                                            existing_idx = static_cast<int>(i);
                                            break;
                                        }
                                    }

                                    if (existing_idx >= 0) {
                                        // 既存のオペランド番号を再利用
                                        processed_code += "$" + std::to_string(existing_idx);
                                    } else {
                                        // 新規オペランド: 番号を割り当て
                                        processed_code += "$" + std::to_string(operand_idx);

                                        // 制約文字列に追加
                                        if (operand_idx > 0)
                                            constraints += ",";
                                        constraints += constraint;

                                        // HirAsm.operandsにAsmOperandを格納
                                        hir_asm->operands.push_back(
                                            AsmOperand{constraint, varname});
                                        operand_idx++;

                                        debug::hir::log(
                                            debug::hir::Id::StmtLower,
                                            "asm operand: " + constraint + ":" + varname,
                                            debug::Level::Debug);
                                    }
                                } else {
                                    // 制約なし (const展開用): そのまま出力
                                    // MIR段階で ${CONST} → $$0x<hex> に展開される
                                    processed_code += "${" + inner + "}";
                                }

                                pos = end + 1;
                            }

                            hir_asm->code = processed_code;
                            hir_asm->is_must = true;

                            debug::hir::log(debug::hir::Id::StmtLower,
                                            "__llvm__: " + hir_asm->code + " operands=" +
                                                std::to_string(hir_asm->operands.size()),
                                            debug::Level::Debug);
                            return std::make_unique<HirStmt>(std::move(hir_asm));
                        }
                    }
                }
                // 引数が不正な場合
                debug::hir::log(debug::hir::Id::StmtLower,
                                "__llvm__ requires string literal argument", debug::Level::Error);
                return nullptr;
            }
        }
    }

    auto hir = std::make_unique<HirExprStmt>();
    hir->expr = lower_expr(*expr_stmt.expr);
    return std::make_unique<HirStmt>(std::move(hir));
}

// v0.13.0: match式を文として処理（if-elseチェーンに変換）
// 式形式とブロック形式の両方をサポート
// SVターゲット: don't-careビットパターン（0b1?00等）を含む整数matchをHirSwitchへ脱糖する（SV-N3）。
// if-elseチェーンでなくMIRのSwitchIntへ落とすことで、SVコード生成がnative casezを出力できるようにする。
// 変換対象はガード・束縛の無い Masked/整数リテラル/末尾ワイルドカード/それらのOr のみで、他はnullptrを返し従来のif-elseチェーンへフォールバックする
HirStmtPtr HirLowering::try_lower_match_as_masked_switch(ast::MatchExpr& match) {
    // scrutineeが整数系であること（checker非経由で型注釈が無い場合はパターン形のみで判定する）
    if (match.scrutinee && match.scrutinee->type && !is_bits_type(match.scrutinee->type)) {
        return nullptr;
    }

    // 整数リテラルパターンか判定するヘルパー
    auto is_int_literal = [](const ast::MatchPattern& p) -> bool {
        if (p.kind != ast::MatchPatternKind::Literal || !p.value) {
            return false;
        }
        auto* lit = p.value->as<ast::LiteralExpr>();
        return lit && std::holds_alternative<int64_t>(lit->value);
    };

    // 全アームの適格性検査（Maskedを1つ以上含み、他はリテラル・末尾ワイルドカード・そのOrのみ）
    bool has_masked = false;
    for (size_t i = 0; i < match.arms.size(); ++i) {
        const auto& arm = match.arms[i];
        if (!arm.pattern || arm.guard) {
            return nullptr;
        }
        switch (arm.pattern->kind) {
            case ast::MatchPatternKind::Masked:
                has_masked = true;
                break;
            case ast::MatchPatternKind::Literal:
                if (!is_int_literal(*arm.pattern)) {
                    return nullptr;
                }
                break;
            case ast::MatchPatternKind::Wildcard:
                // 途中のワイルドカードは以降のアームを隠すため末尾のみ許可（matchの先勝ち意味論を保存）
                if (i + 1 != match.arms.size()) {
                    return nullptr;
                }
                break;
            case ast::MatchPatternKind::Or:
                for (const auto& sub : arm.pattern->or_patterns) {
                    if (!sub) {
                        return nullptr;
                    }
                    if (sub->kind == ast::MatchPatternKind::Masked) {
                        has_masked = true;
                    } else if (!is_int_literal(*sub)) {
                        return nullptr;
                    }
                }
                break;
            default:
                return nullptr;
        }
    }
    if (!has_masked) {
        return nullptr;
    }

    // HirSwitchを構築（アーム順を保存。SVコード生成が順序保存のcasezへ出力する）
    auto hir_switch = std::make_unique<HirSwitch>();
    hir_switch->expr = lower_expr(*match.scrutinee);
    hir_switch->sv_case_modifier = match.sv_case_modifier;

    auto make_hir_pattern = [&](const ast::MatchPattern& p) -> std::unique_ptr<HirSwitchPattern> {
        auto hp = std::make_unique<HirSwitchPattern>();
        if (p.kind == ast::MatchPatternKind::Masked) {
            hp->kind = HirSwitchPattern::Masked;
            hp->masked_value = p.masked_value;
            hp->masked_mask = p.masked_mask;
        } else {
            hp->kind = HirSwitchPattern::SingleValue;
            hp->value = lower_expr(*p.value);
        }
        return hp;
    };

    for (auto& arm : match.arms) {
        HirSwitchCase hir_case;
        if (arm.pattern->kind == ast::MatchPatternKind::Wildcard) {
            // ワイルドカードはdefaultケース（pattern=nullptr）
        } else if (arm.pattern->kind == ast::MatchPatternKind::Or) {
            auto or_pat = std::make_unique<HirSwitchPattern>();
            or_pat->kind = HirSwitchPattern::Or;
            for (const auto& sub : arm.pattern->or_patterns) {
                or_pat->or_patterns.push_back(make_hir_pattern(*sub));
            }
            hir_case.pattern = std::move(or_pat);
        } else {
            hir_case.pattern = make_hir_pattern(*arm.pattern);
        }

        // アーム本体（ブロック形式・式形式）
        if (arm.is_block_form) {
            for (auto& stmt : arm.block_body) {
                if (auto hir_stmt = lower_stmt(*stmt)) {
                    hir_case.stmts.push_back(std::move(hir_stmt));
                }
            }
        } else if (arm.expr_body) {
            auto expr = lower_expr(*arm.expr_body);
            auto expr_stmt = std::make_unique<HirExprStmt>();
            expr_stmt->expr = std::move(expr);
            hir_case.stmts.push_back(std::make_unique<HirStmt>(std::move(expr_stmt)));
        }

        hir_switch->cases.push_back(std::move(hir_case));
    }

    return std::make_unique<HirStmt>(std::move(hir_switch));
}

HirStmtPtr HirLowering::lower_match_as_stmt(ast::MatchExpr& match) {
    debug::hir::log(debug::hir::Id::StmtLower, "Lowering match as statement", debug::Level::Debug);

    // SVターゲットではdon't-careビットパターンのmatchをswitchへ脱糖し、native casez出力を可能にする（SV-N3）
    if (sv_target_) {
        if (auto masked_switch = try_lower_match_as_masked_switch(match)) {
            return masked_switch;
        }
    }

    // AST段階の元の型名を保存（enum_defs_検索用）
    std::string original_enum_name;
    if (match.scrutinee && match.scrutinee->type) {
        original_enum_name = match.scrutinee->type->name;
    }
    // scrutinee->type->nameが空の場合、パターンのenum_variantからenum名を抽出
    if (original_enum_name.empty()) {
        for (const auto& arm : match.arms) {
            if (arm.pattern &&
                (arm.pattern->kind == ast::MatchPatternKind::EnumVariant ||
                 arm.pattern->kind == ast::MatchPatternKind::EnumVariantWithBinding)) {
                const std::string& variant_name = arm.pattern->enum_variant;
                auto sep = variant_name.rfind("::");
                if (sep != std::string::npos) {
                    original_enum_name = variant_name.substr(0, sep);
                    break;
                }
            }
        }
    }

    auto scrutinee = lower_expr(*match.scrutinee);
    auto scrutinee_type = scrutinee->type;

    if (match.arms.empty()) {
        // 空のmatchは空のブロックを返す
        return std::make_unique<HirStmt>(std::make_unique<HirBlock>());
    }

    // scrutineeが変数参照以外（関数呼び出し等）の場合、一時変数へ束縛する。
    // 各アームの条件・ペイロード抽出はscrutineeをクローンして複数回参照するが、クローンできない式はダミー値に落ちて誤マッチ・副作用の重複実行になる
    HirStmtPtr scrutinee_binding;
    if (!std::get_if<std::unique_ptr<HirVarRef>>(&scrutinee->kind)) {
        static int match_tmp_counter = 0;
        std::string tmp_name = "__match_scrutinee_" + std::to_string(match_tmp_counter++);
        auto tmp_let = std::make_unique<HirLet>();
        tmp_let->name = tmp_name;
        tmp_let->type = scrutinee_type;
        tmp_let->init = std::move(scrutinee);
        tmp_let->is_const = false;
        scrutinee_binding = std::make_unique<HirStmt>(std::move(tmp_let));
        auto tmp_ref = std::make_unique<HirVarRef>();
        tmp_ref->name = tmp_name;
        scrutinee = std::make_unique<HirExpr>(std::move(tmp_ref), scrutinee_type);
    }

    // matchをif-elseチェーンに変換
    // 逆順にarmsを処理し、ネストしたif-else構造を構築
    HirStmtPtr result = nullptr;

    // ワイルドカードアームを探す（else部分になる）
    std::vector<HirStmtPtr> else_stmts;
    int wildcard_arm_idx = -1;
    for (size_t i = 0; i < match.arms.size(); ++i) {
        if (match.arms[i].pattern->kind == ast::MatchPatternKind::Wildcard) {
            wildcard_arm_idx = static_cast<int>(i);
            auto& arm = match.arms[i];
            if (arm.is_block_form) {
                // ブロック形式
                for (auto& stmt : arm.block_body) {
                    if (auto hir_stmt = lower_stmt(*stmt)) {
                        else_stmts.push_back(std::move(hir_stmt));
                    }
                }
            } else if (arm.expr_body) {
                // 式形式（文として実行）
                auto expr = lower_expr(*arm.expr_body);
                auto expr_stmt = std::make_unique<HirExprStmt>();
                expr_stmt->expr = std::move(expr);
                else_stmts.push_back(std::make_unique<HirStmt>(std::move(expr_stmt)));
            }
            break;
        }
    }

    // 非ワイルドカードアームを逆順に処理
    for (int i = static_cast<int>(match.arms.size()) - 1; i >= 0; i--) {
        if (i == wildcard_arm_idx)
            continue;  // ワイルドカードはスキップ

        auto& arm = match.arms[i];

        // armのbodyを文のリストとしてlower
        std::vector<HirStmtPtr> body_stmts;

        // EnumVariantWithBindingパターンの場合、ペイロード抽出を生成
        if (arm.pattern && arm.pattern->kind == ast::MatchPatternKind::EnumVariantWithBinding) {
            if (!arm.pattern->binding_name.empty()) {
                // ペイロード抽出: binding_name = ペイロード値
                // enum定義からバリアントのフィールド型を取得
                TypePtr payload_type = scrutinee_type;  // フォールバック
                std::string variant_name = arm.pattern->enum_variant;

                // 元のenum名でenum定義を検索
                if (!original_enum_name.empty()) {
                    auto enum_it = enum_defs_.find(original_enum_name);
                    if (enum_it != enum_defs_.end() && enum_it->second) {
                        // バリアント名を取得（Type::Variant形式からVariantを抽出）
                        std::string short_variant = cm::text::strip_namespace(variant_name);
                        // enum定義からフィールド型を取得
                        for (const auto& member : enum_it->second->members) {
                            if (member.name == short_variant && !member.fields.empty()) {
                                payload_type = member.fields[0].second;
                                break;
                            }
                        }
                        // ジェネリック型パラメータを具体型に置換
                        // Result<T, E>のTをint等に置換する
                        if (payload_type && match.scrutinee && match.scrutinee->type &&
                            !match.scrutinee->type->type_args.empty() &&
                            !enum_it->second->generic_params.empty()) {
                            const auto& generic_params = enum_it->second->generic_params;
                            const auto& type_args = match.scrutinee->type->type_args;
                            for (size_t gi = 0; gi < generic_params.size() && gi < type_args.size();
                                 ++gi) {
                                if (payload_type->name == generic_params[gi]) {
                                    payload_type = type_args[gi];
                                    break;
                                }
                            }
                        }
                    }
                }

                // typedefエイリアスは実体型へ解決してから束縛する（未解決だとMIRの添字loweringがスライスと認識できない）
                payload_type = resolve_typedef_alias(payload_type);

                // HirEnumPayloadノードを生成してペイロード抽出を表現
                auto payload_extract = std::make_unique<HirEnumPayload>();
                payload_extract->scrutinee = clone_hir_expr(scrutinee);
                payload_extract->variant_name = variant_name;
                payload_extract->payload_type = payload_type;

                auto var_decl = std::make_unique<HirLet>();
                var_decl->name = arm.pattern->binding_name;
                var_decl->type = payload_type;
                var_decl->init =
                    std::make_unique<HirExpr>(std::move(payload_extract), payload_type);
                var_decl->is_const = false;
                body_stmts.push_back(std::make_unique<HirStmt>(std::move(var_decl)));
            }
        }

        // Typeパターンの場合、ペイロードを as で取り出して束縛（条件側の is でタグ確認済みのため as のタグ検査は成功する）
        if (arm.pattern && arm.pattern->kind == ast::MatchPatternKind::Type) {
            if (!arm.pattern->binding_name.empty() && arm.pattern->binding_name != "_") {
                auto as_cast = std::make_unique<HirCast>();
                as_cast->operand = clone_hir_expr(scrutinee);
                as_cast->target_type = arm.pattern->type_pattern;
                auto var_decl = std::make_unique<HirLet>();
                var_decl->name = arm.pattern->binding_name;
                var_decl->type = arm.pattern->type_pattern;
                var_decl->init =
                    std::make_unique<HirExpr>(std::move(as_cast), arm.pattern->type_pattern);
                var_decl->is_const = false;
                body_stmts.push_back(std::make_unique<HirStmt>(std::move(var_decl)));
            }
        }

        // Variableパターンの場合もバインディング変数に代入
        if (arm.pattern && arm.pattern->kind == ast::MatchPatternKind::Variable) {
            if (!arm.pattern->var_name.empty()) {
                auto var_decl = std::make_unique<HirLet>();
                var_decl->name = arm.pattern->var_name;
                var_decl->type = scrutinee_type;
                var_decl->init = clone_hir_expr(scrutinee);
                var_decl->is_const = false;
                // 照合対象が所有し続ける値の複製のため、束縛は破棄しない（両方が破棄すると二重破棄になる）
                var_decl->is_view = true;
                body_stmts.push_back(std::make_unique<HirStmt>(std::move(var_decl)));
            }
        }

        if (arm.is_block_form) {
            // ブロック形式
            for (auto& stmt : arm.block_body) {
                if (auto hir_stmt = lower_stmt(*stmt)) {
                    body_stmts.push_back(std::move(hir_stmt));
                }
            }
        } else if (arm.expr_body) {
            // 式形式（文として実行）
            auto expr = lower_expr(*arm.expr_body);
            auto expr_stmt = std::make_unique<HirExprStmt>();
            expr_stmt->expr = std::move(expr);
            body_stmts.push_back(std::make_unique<HirStmt>(std::move(expr_stmt)));
        }

        // 条件を構築
        auto cond = build_match_condition(scrutinee, scrutinee_type, arm);

        // ガード条件がある場合は結合
        if (arm.guard) {
            HirExprPtr guard_cond;
            // EnumVariantWithBindingの場合、ガード内のバインディング変数をペイロードで置換
            if (arm.pattern && arm.pattern->kind == ast::MatchPatternKind::EnumVariantWithBinding &&
                !arm.pattern->binding_name.empty()) {
                // ペイロード型を取得（上記のペイロード抽出と同じロジック）
                TypePtr payload_type = scrutinee_type;
                std::string variant_name = arm.pattern->enum_variant;
                if (!original_enum_name.empty()) {
                    auto enum_it = enum_defs_.find(original_enum_name);
                    if (enum_it != enum_defs_.end() && enum_it->second) {
                        std::string short_variant = cm::text::strip_namespace(variant_name);
                        for (const auto& member : enum_it->second->members) {
                            if (member.name == short_variant && !member.fields.empty()) {
                                payload_type = member.fields[0].second;
                                break;
                            }
                        }
                        // ジェネリック型パラメータを具体型に置換
                        if (payload_type && match.scrutinee && match.scrutinee->type &&
                            !match.scrutinee->type->type_args.empty() &&
                            !enum_it->second->generic_params.empty()) {
                            const auto& generic_params = enum_it->second->generic_params;
                            const auto& type_args = match.scrutinee->type->type_args;
                            for (size_t gi = 0; gi < generic_params.size() && gi < type_args.size();
                                 ++gi) {
                                if (payload_type->name == generic_params[gi]) {
                                    payload_type = type_args[gi];
                                    break;
                                }
                            }
                        }
                    }
                }
                // typedefエイリアスは実体型へ解決してから束縛する
                payload_type = resolve_typedef_alias(payload_type);
                // ペイロード抽出式を生成
                auto payload_extract = std::make_unique<HirEnumPayload>();
                payload_extract->scrutinee = clone_hir_expr(scrutinee);
                payload_extract->variant_name = variant_name;
                payload_extract->payload_type = payload_type;
                auto payload_expr =
                    std::make_unique<HirExpr>(std::move(payload_extract), payload_type);
                // ガード内のバインディング変数をペイロードで置換
                guard_cond = lower_guard_with_binding(*arm.guard, arm.pattern->binding_name,
                                                      payload_expr, payload_type);
            } else {
                guard_cond = lower_expr(*arm.guard);
            }
            auto combined = std::make_unique<HirBinary>();
            combined->op = HirBinaryOp::And;
            combined->lhs = std::move(cond);
            combined->rhs = std::move(guard_cond);
            cond = std::make_unique<HirExpr>(std::move(combined), ast::make_bool());
        }

        // if文を構築
        auto if_stmt = std::make_unique<HirIf>();
        if_stmt->cond = std::move(cond);
        if_stmt->then_block = std::move(body_stmts);

        // else部分（前に処理したarmの結果、または最後のワイルドカード）
        if (result) {
            if_stmt->else_block.push_back(std::move(result));
        } else if (!else_stmts.empty()) {
            if_stmt->else_block = std::move(else_stmts);
            else_stmts.clear();  // 使用済み
        }

        result = std::make_unique<HirStmt>(std::move(if_stmt));
    }

    // resultがない場合（ワイルドカードのみの場合）
    if (!result && !else_stmts.empty()) {
        auto block = std::make_unique<HirBlock>();
        if (scrutinee_binding) {
            block->stmts.push_back(std::move(scrutinee_binding));
        }
        for (auto& st : else_stmts) {
            block->stmts.push_back(std::move(st));
        }
        return std::make_unique<HirStmt>(std::move(block));
    }

    if (!result) {
        // 空のブロックを返す
        return std::make_unique<HirStmt>(std::make_unique<HirBlock>());
    }

    // scrutineeの一時変数束縛がある場合はブロックで包む
    if (scrutinee_binding) {
        auto block = std::make_unique<HirBlock>();
        block->stmts.push_back(std::move(scrutinee_binding));
        block->stmts.push_back(std::move(result));
        return std::make_unique<HirStmt>(std::move(block));
    }

    return result;
}

}  // namespace cm::hir
