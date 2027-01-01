// MIR lowering - 文単位一時オブジェクトのdropパス（C12）
// let/assign/式文のlowering中に確保された無名文字列一時（cm_string_concat・cm_*_to_stringの結果）を、
// 文のMIR範囲をスキャンしてエスケープ解析し、所有権が移動しなかったものへcm_string_free呼び出しを発行する。
// 関数戻り値のdtor持ち構造体をメソッドのレシーバ等に使った右辺値一時も同じ範囲で解析し、文末でdtorを呼び出す

#include "internal/base/debug.hpp"
#include "internal/mir/lowering/stmt.hpp"
#include "internal/syntax/ast/typekey.hpp"

#include <memory>
#include <optional>
#include <string>
#include <unordered_set>
#include <utility>
#include <vector>

namespace cm::mir {

namespace {

// 呼び出し先が引数ポインタを保持しない（読み取りのみ・新規バッファを返す）ことが既知のランタイム関数。
// これらへ渡っただけの一時は解放してよい。それ以外の呼び出し先へ渡った一時は所有権移動とみなす
bool is_non_retaining_callee(const std::string& name) {
    if (name.rfind("cm_println_", 0) == 0 || name.rfind("cm_print_", 0) == 0 ||
        name.rfind("cm_format_", 0) == 0 || name.rfind("__builtin_string_", 0) == 0) {
        return true;
    }
    // スライスの読み取り系と高階関数（map/filter/len等）は引数スライスを保持しない。
    // 格納系（cm_slice_push_*等）はホワイトリストに含めない
    if (name.rfind("cm_slice_get", 0) == 0 || name.rfind("__builtin_array_", 0) == 0 ||
        name == "cm_slice_elem_ptr_for_load" || name == "cm_slice_len" || name == "cm_slice_cap" ||
        name == "cm_slice_first_i32" || name == "cm_slice_first_i64" ||
        name == "cm_slice_last_i32" || name == "cm_slice_last_i64" || name == "cm_slice_free") {
        return true;
    }
    return name == "cm_string_concat" || name == "cm_string_concat3" ||
           name == "cm_string_concat4" || name == "cm_strlen" || name == "cm_strcmp" ||
           name == "strlen" || name == "strcmp" || name == "cm_string_free";
}

// Placが一時を参照しているか（ベースまたは添字投影）
bool place_uses(const MirPlace& place, const std::unordered_set<LocalId>& temps) {
    if (temps.count(place.local) > 0) {
        return true;
    }
    for (const auto& proj : place.projections) {
        if (proj.kind == ProjectionKind::Index && temps.count(proj.index_local) > 0) {
            return true;
        }
    }
    return false;
}

// オペランドが一時を参照しているか
bool operand_uses(const MirOperandPtr& op, const std::unordered_set<LocalId>& temps) {
    if (!op) {
        return false;
    }
    if (op->kind == MirOperand::Copy || op->kind == MirOperand::Move) {
        return place_uses(std::get<MirPlace>(op->data), temps);
    }
    return false;
}

// Rvalue中の一時の使用が所有権エスケープに当たるか判定し、該当した一時をescapedへ追加する。
// BinaryOp/UnaryOp/FormatConvertはスカラ結果または新規バッファを返す読み取りのみでエスケープしない。
// Use（ポインタのコピー）・Aggregate（コンテナへの格納）・Cast・Refは所有権が移るためエスケープ
void collect_rvalue_escapes(const MirRvaluePtr& rvalue, const std::unordered_set<LocalId>& temps,
                            std::unordered_set<LocalId>& escaped) {
    if (!rvalue) {
        return;
    }
    auto mark = [&](const MirOperandPtr& op) {
        if (op && (op->kind == MirOperand::Copy || op->kind == MirOperand::Move)) {
            const auto& place = std::get<MirPlace>(op->data);
            if (temps.count(place.local) > 0) {
                escaped.insert(place.local);
            }
        }
    };
    switch (rvalue->kind) {
        case MirRvalue::Use:
            mark(std::get<MirRvalue::UseData>(rvalue->data).operand);
            break;
        case MirRvalue::BinaryOp:
        case MirRvalue::UnaryOp:
        case MirRvalue::FormatConvert:
            // 読み取りのみ（文字列比較等）。ポインタは保持されない
            break;
        case MirRvalue::Ref:
            if (temps.count(std::get<MirRvalue::RefData>(rvalue->data).place.local) > 0) {
                escaped.insert(std::get<MirRvalue::RefData>(rvalue->data).place.local);
            }
            break;
        case MirRvalue::Aggregate:
            for (const auto& op : std::get<MirRvalue::AggregateData>(rvalue->data).operands) {
                mark(op);
            }
            break;
        case MirRvalue::Cast:
            mark(std::get<MirRvalue::CastData>(rvalue->data).operand);
            break;
    }
}

// dtor持ち構造体の一時の使用のうち、値全体の持ち出し（投影なしのコピー・値渡し引数・集約への格納等）をエスケープとしてescapedへ追加する。
// レシーバとしての参照（Ref）とフィールドの読み出し（投影付きコピー）は一時を所有したままの使用で、エスケープしない
void collect_dtor_temp_escapes(const BasicBlock* block, size_t from_index,
                               const std::unordered_set<LocalId>& temps,
                               std::unordered_set<LocalId>& escaped) {
    if (!block || temps.empty()) {
        return;
    }
    auto mark_whole = [&](const MirOperandPtr& op) {
        if (op && (op->kind == MirOperand::Copy || op->kind == MirOperand::Move)) {
            const auto& place = std::get<MirPlace>(op->data);
            if (place.projections.empty() && temps.count(place.local) > 0) {
                escaped.insert(place.local);
            }
        }
    };
    for (size_t i = from_index; i < block->statements.size(); ++i) {
        const auto& stmt = block->statements[i];
        if (!stmt || stmt->kind != MirStatement::Assign) {
            continue;
        }
        const auto& assign = std::get<MirStatement::AssignData>(stmt->data);
        // 一時そのもの・そのフィールドへの書き込みは想定外の使われ方のため保守的にエスケープ扱いにする
        if (temps.count(assign.place.local) > 0) {
            escaped.insert(assign.place.local);
        }
        if (!assign.rvalue) {
            continue;
        }
        switch (assign.rvalue->kind) {
            case MirRvalue::Use:
                mark_whole(std::get<MirRvalue::UseData>(assign.rvalue->data).operand);
                break;
            case MirRvalue::BinaryOp: {
                const auto& bin = std::get<MirRvalue::BinaryOpData>(assign.rvalue->data);
                mark_whole(bin.lhs);
                mark_whole(bin.rhs);
                break;
            }
            case MirRvalue::UnaryOp:
                mark_whole(std::get<MirRvalue::UnaryOpData>(assign.rvalue->data).operand);
                break;
            case MirRvalue::Aggregate:
                for (const auto& op :
                     std::get<MirRvalue::AggregateData>(assign.rvalue->data).operands) {
                    mark_whole(op);
                }
                break;
            case MirRvalue::Cast:
                mark_whole(std::get<MirRvalue::CastData>(assign.rvalue->data).operand);
                break;
            case MirRvalue::FormatConvert:
                mark_whole(std::get<MirRvalue::FormatConvertData>(assign.rvalue->data).operand);
                break;
            case MirRvalue::Ref:
                break;
        }
    }
    if (block->terminator) {
        const auto& term = *block->terminator;
        if (term.kind == MirTerminator::Call) {
            const auto& call = std::get<MirTerminator::CallData>(term.data);
            for (const auto& arg : call.args) {
                mark_whole(arg);
            }
        } else if (term.kind == MirTerminator::SwitchInt) {
            mark_whole(std::get<MirTerminator::SwitchIntData>(term.data).discriminant);
        }
    }
}

// dtor持ち構造体の一時へdtor呼び出しを発行する。
// 形はemit_destructor_calls（stmt/scope.cpp）と同一（selfポインタの一時を作って<型>__dtorを呼ぶ）で、総称構造体のdtor名は単相化が特殊化名へ書き換える
void emit_temp_dtor_call(LoweringContext& ctx, LocalId temp, const std::string& type_name) {
    std::string actual_type_name = type_name;
    if (type_name.find("__") == std::string::npos && temp < ctx.func->locals.size()) {
        const auto& local_decl = ctx.func->locals[temp];
        if (local_decl.type && !local_decl.type->name.empty() &&
            local_decl.type->name.find("__") != std::string::npos) {
            actual_type_name = local_decl.type->name;
        }
    }
    if (actual_type_name.find('<') != std::string::npos) {
        std::string normalized;
        for (char c : actual_type_name) {
            if (c == '<') {
                normalized += "__";
            } else if (c != '>' && c != ',' && c != ' ') {
                normalized += c;
            }
        }
        actual_type_name = normalized;
    }

    hir::TypePtr self_type = std::make_shared<hir::Type>(hir::TypeKind::Struct);
    self_type->name = actual_type_name;
    LocalId ref_temp = ctx.new_temp(hir::make_pointer(self_type));
    ctx.push_statement(
        MirStatement::assign(MirPlace{ref_temp}, MirRvalue::ref(MirPlace{temp}, false)));

    std::vector<MirOperandPtr> args;
    args.push_back(MirOperand::copy(MirPlace{ref_temp}));
    BlockId next = ctx.new_block();
    auto call_term = std::make_unique<MirTerminator>();
    call_term->kind = MirTerminator::Call;
    call_term->data = MirTerminator::CallData{MirOperand::function_ref(actual_type_name + "__dtor"),
                                              std::move(args),
                                              std::nullopt,
                                              next,
                                              std::nullopt,
                                              "",
                                              "",
                                              false};
    ctx.set_terminator(std::move(call_term));
    ctx.switch_to_block(next);
}

// 指定範囲（開始ブロックの途中以降＋開始時点以降に作られた全ブロック）をエスケープ解析し、
// エスケープしなかった一時を現在位置で解放する（文スコープ・腕スコープ共通の実装）
void scan_and_free_temps(LoweringContext& ctx, BlockId start_block, size_t start_stmt_index,
                         size_t start_block_count, const std::vector<LocalId>& string_temps,
                         const std::vector<LocalId>& slice_temps,
                         const std::vector<std::pair<LocalId, std::string>>& dtor_temps) {
    if (string_temps.empty() && slice_temps.empty() && dtor_temps.empty()) {
        return;
    }

    std::unordered_set<LocalId> temps(string_temps.begin(), string_temps.end());
    temps.insert(slice_temps.begin(), slice_temps.end());
    std::unordered_set<LocalId> escaped;
    std::unordered_set<LocalId> dtor_set;
    for (const auto& entry : dtor_temps) {
        dtor_set.insert(entry.first);
    }
    std::unordered_set<LocalId> dtor_escaped;

    auto scan_block = [&](const BasicBlock* block, size_t from_index) {
        if (!block) {
            return;
        }
        collect_dtor_temp_escapes(block, from_index, dtor_set, dtor_escaped);
        for (size_t i = from_index; i < block->statements.size(); ++i) {
            const auto& stmt = block->statements[i];
            if (!stmt || stmt->kind != MirStatement::Assign) {
                continue;
            }
            const auto& assign = std::get<MirStatement::AssignData>(stmt->data);
            collect_rvalue_escapes(assign.rvalue, temps, escaped);
            // 一時自身への書き込み（投影付き）や添字使用も保守的にエスケープ扱いにする
            if (!assign.place.projections.empty() && place_uses(assign.place, temps)) {
                escaped.insert(assign.place.local);
            }
        }
        if (block->terminator) {
            const auto& term = *block->terminator;
            if (term.kind == MirTerminator::Call) {
                const auto& call = std::get<MirTerminator::CallData>(term.data);
                std::string callee;
                if (call.func && call.func->kind == MirOperand::FunctionRef) {
                    callee = std::get<std::string>(call.func->data);
                }
                bool retains = !is_non_retaining_callee(callee);
                for (const auto& arg : call.args) {
                    if (retains && operand_uses(arg, temps)) {
                        const auto& place = std::get<MirPlace>(arg->data);
                        escaped.insert(place.local);
                    }
                }
            } else if (term.kind == MirTerminator::Return) {
                // 戻り値ローカル経由の使用は事前の代入で検出済みだが、保守的に全一時を保持する
                // （トラッキング範囲でReturnが現れるのは?演算子の早期return経路のみ）
            }
        }
    };

    if (start_block < ctx.func->basic_blocks.size()) {
        scan_block(ctx.func->basic_blocks[start_block].get(), start_stmt_index);
    }
    for (size_t b = start_block_count; b < ctx.func->basic_blocks.size(); ++b) {
        scan_block(ctx.func->basic_blocks[b].get(), 0);
    }

    // エスケープしなかった一時を解放する（生成順に解放して問題ない）
    auto emit_free = [&](LocalId temp, const char* free_func, hir::TypePtr operand_type) {
        BlockId next = ctx.new_block();
        std::vector<MirOperandPtr> args;
        args.push_back(MirOperand::copy(MirPlace{temp}, std::move(operand_type)));
        auto call_term = std::make_unique<MirTerminator>();
        call_term->kind = MirTerminator::Call;
        call_term->data = MirTerminator::CallData{MirOperand::function_ref(free_func),
                                                  std::move(args),
                                                  std::nullopt,
                                                  next,
                                                  std::nullopt,
                                                  "",
                                                  "",
                                                  false};
        ctx.set_terminator(std::move(call_term));
        ctx.switch_to_block(next);
    };
    for (LocalId temp : string_temps) {
        if (escaped.count(temp) == 0) {
            emit_free(temp, "cm_string_free", hir::make_string());
        }
    }
    // スライス一時（map/filter結果）はヘッダ+データを所有するためcm_slice_freeで解放する
    for (LocalId temp : slice_temps) {
        if (escaped.count(temp) == 0) {
            hir::TypePtr slice_type = nullptr;
            if (temp < ctx.func->locals.size()) {
                slice_type = ctx.func->locals[temp].type;
            }
            emit_free(temp, "cm_slice_free", slice_type);
        }
    }
    // dtor持ち構造体の一時は生成の逆順に破棄する（チェーンの後段の一時ほど先に破棄される）
    for (auto it = dtor_temps.rbegin(); it != dtor_temps.rend(); ++it) {
        if (dtor_escaped.count(it->first) == 0) {
            emit_temp_dtor_call(ctx, it->first, it->second);
        }
    }
}

// 型が値enum（int表現。ペイロード付きenumを除く）か
bool is_value_enum(const LoweringContext& ctx, const hir::TypePtr& type) {
    return type && !type->name.empty() && ctx.enum_defs && ctx.enum_defs->count(type->name) > 0 &&
           (!ctx.tagged_union_names || ctx.tagged_union_names->count(type->name) == 0);
}

bool is_plain_value_type_impl(LoweringContext& ctx, const hir::TypePtr& type, int depth) {
    // 構造体の入れ子の深さに上限を設け、自己参照的な定義でも停止させる
    if (!type || depth > 8) {
        return false;
    }
    auto t = ctx.resolve_typedef(type);
    if (!t) {
        return false;
    }
    if (t->kind == hir::TypeKind::Void || t->is_integer() || t->is_floating() ||
        t->kind == hir::TypeKind::Bool || t->kind == hir::TypeKind::Char) {
        return true;
    }
    if (t->kind == hir::TypeKind::Array) {
        return t->array_size.has_value() &&
               is_plain_value_type_impl(ctx, t->element_type, depth + 1);
    }
    if (t->kind != hir::TypeKind::Struct) {
        return false;
    }
    if (is_value_enum(ctx, t)) {
        return true;
    }
    // ペイロード付きenum・インターフェイス値・総称構造体・dtor持ち構造体は資源を共有し得るため対象外
    if ((ctx.enum_defs && ctx.enum_defs->count(t->name) > 0) ||
        (ctx.interface_names && ctx.interface_names->count(t->name) > 0) || !t->type_args.empty() ||
        struct_dtor_name(ctx, t)) {
        return false;
    }
    if (!ctx.struct_defs) {
        return false;
    }
    auto it = ctx.struct_defs->find(t->name);
    if (it == ctx.struct_defs->end() || !it->second || !it->second->generic_params.empty()) {
        return false;
    }
    for (const auto& field : it->second->fields) {
        if (!is_plain_value_type_impl(ctx, field.type, depth + 1)) {
            return false;
        }
    }
    return true;
}

}  // namespace

std::optional<std::string> struct_dtor_name(LoweringContext& ctx, const hir::TypePtr& type) {
    if (!type) {
        return std::nullopt;
    }
    auto t = ctx.resolve_typedef(type);
    if (!t || t->kind != hir::TypeKind::Struct || t->name.empty()) {
        return std::nullopt;
    }
    if ((ctx.enum_defs && ctx.enum_defs->count(t->name) > 0) ||
        (ctx.interface_names && ctx.interface_names->count(t->name) > 0)) {
        return std::nullopt;
    }
    // 総称構造体はlet登録（stmt/let.cpp）と同じ関数名ドメインの正準接頭辞で登録する
    std::string name = t->type_args.empty() ? t->name : ast::typekey::fn_prefix_from_tree(*t);
    if (!ctx.has_destructor(name)) {
        return std::nullopt;
    }
    return name;
}

const hir::HirFunction* non_generic_named_callee(LoweringContext& ctx, const hir::HirCall& call) {
    if (call.is_indirect || call.is_closure || call.indirect_callee || call.func_name.empty() ||
        call.func_name.find('<') != std::string::npos || !ctx.hir_func_defs) {
        return nullptr;
    }
    auto it = ctx.hir_func_defs->find(call.func_name);
    if (it == ctx.hir_func_defs->end() || !it->second || !it->second->generic_params.empty()) {
        return nullptr;
    }
    const hir::HirFunction& callee = *it->second;
    // selfの型が総称構造体のメソッド（総称implのメソッド）も対象外にする
    if (!callee.params.empty() && callee.params[0].name == "self" && callee.params[0].type) {
        hir::TypePtr self_type = ctx.resolve_typedef(callee.params[0].type);
        if (self_type && self_type->kind == hir::TypeKind::Pointer) {
            self_type = self_type->element_type;
        }
        if (!self_type || !self_type->type_args.empty()) {
            return nullptr;
        }
        if (ctx.struct_defs) {
            auto sit = ctx.struct_defs->find(self_type->name);
            if (sit != ctx.struct_defs->end() && sit->second &&
                !sit->second->generic_params.empty()) {
                return nullptr;
            }
        }
    }
    return &callee;
}

std::optional<std::string> owned_call_temp_dtor_name(LoweringContext& ctx,
                                                     const hir::HirExpr& expr) {
    const auto* call_ptr = std::get_if<std::unique_ptr<hir::HirCall>>(&expr.kind);
    if (!call_ptr || !*call_ptr) {
        return std::nullopt;
    }
    const auto& call = **call_ptr;
    // ビルトイン・ランタイム関数と、構造体名そのものの呼び出し（コンストラクタ式）は対象外
    if (call.func_name.rfind("__builtin_", 0) == 0 || call.func_name.rfind("cm_", 0) == 0 ||
        (ctx.struct_defs && ctx.struct_defs->count(call.func_name) > 0)) {
        return std::nullopt;
    }
    const hir::HirFunction* callee = non_generic_named_callee(ctx, call);
    if (!callee || callee->is_constructor || callee->is_destructor || callee->is_extern) {
        return std::nullopt;
    }
    return struct_dtor_name(ctx, expr.type);
}

bool is_plain_value_type(LoweringContext& ctx, const hir::TypePtr& type) {
    return is_plain_value_type_impl(ctx, type, 0);
}

// 条件腕の一時スコープを開始する（文スコープ非アクティブ時は何もしない）
bool begin_arm_temp_scope(LoweringContext& ctx) {
    if (!ctx.stmt_temp_scope.active) {
        return false;
    }
    LoweringContext::ArmTempScope scope;
    scope.begun_in_exit_cleanup = ctx.in_exit_cleanup;
    scope.start_block = ctx.current_block;
    auto* block = ctx.get_current_block();
    scope.start_stmt_index = block ? block->statements.size() : 0;
    scope.start_block_count = ctx.func->basic_blocks.size();
    ctx.arm_temp_scopes.push_back(std::move(scope));
    return true;
}

// 条件腕の一時スコープを終了し、腕内で完結した一時を腕ブロック内で解放する。
// 腕の結果値（result = copy(値)）はUseエスケープとして自然に保護される
void end_arm_temp_scope(LoweringContext& ctx, bool pushed) {
    if (!pushed || ctx.arm_temp_scopes.empty()) {
        return;
    }
    auto scope = std::move(ctx.arm_temp_scopes.back());
    ctx.arm_temp_scopes.pop_back();
    scan_and_free_temps(ctx, scope.start_block, scope.start_stmt_index, scope.start_block_count,
                        scope.string_temps, scope.slice_temps, scope.dtor_temps);
}

// 所有権判定付きの腕スコープ終了（三項演算子用）。
// arm_valueがこの腕で登録されたfresh一時で、腕内での使用が読み取り・非保持呼び出しと
// result_localへのUseコピー1回だけの場合、所有権が結果へ移動したとみなして種別を返す。
// 両腕がともに所有を返した場合のみ、呼び出し側は結果ローカルを外側スコープの所有一時として登録できる
ArmValueOwnership end_arm_temp_scope(LoweringContext& ctx, bool pushed, LocalId arm_value,
                                     LocalId result_local) {
    if (!pushed || ctx.arm_temp_scopes.empty()) {
        return ArmValueOwnership::None;
    }
    auto scope = std::move(ctx.arm_temp_scopes.back());
    ctx.arm_temp_scopes.pop_back();

    // arm_valueの登録種別
    ArmValueOwnership kind = ArmValueOwnership::None;
    for (LocalId t : scope.string_temps) {
        if (t == arm_value) {
            kind = ArmValueOwnership::String;
            break;
        }
    }
    if (kind == ArmValueOwnership::None) {
        for (LocalId t : scope.slice_temps) {
            if (t == arm_value) {
                kind = ArmValueOwnership::Slice;
                break;
            }
        }
    }

    // 腕範囲を走査し、arm_valueの使用が「result_localへのUseコピー1回+読み取り/非保持呼び出しのみ」かを確認する
    bool sole_transfer = true;
    int result_copies = 0;
    if (kind != ArmValueOwnership::None) {
        auto uses_arm_value = [&](const MirOperandPtr& op) {
            if (!op || (op->kind != MirOperand::Copy && op->kind != MirOperand::Move)) {
                return false;
            }
            const auto& place = std::get<MirPlace>(op->data);
            return place.local == arm_value;
        };
        auto scan_block = [&](const BasicBlock* block, size_t from_index) {
            if (!block) {
                return;
            }
            for (size_t i = from_index; i < block->statements.size(); ++i) {
                const auto& stmt = block->statements[i];
                if (!stmt || stmt->kind != MirStatement::Assign) {
                    continue;
                }
                const auto& assign = std::get<MirStatement::AssignData>(stmt->data);
                if (!assign.rvalue) {
                    continue;
                }
                switch (assign.rvalue->kind) {
                    case MirRvalue::Use: {
                        const auto& use = std::get<MirRvalue::UseData>(assign.rvalue->data);
                        if (uses_arm_value(use.operand)) {
                            if (assign.place.projections.empty() &&
                                assign.place.local == result_local) {
                                result_copies++;
                            } else {
                                sole_transfer = false;
                            }
                        }
                        break;
                    }
                    case MirRvalue::BinaryOp: {
                        // 読み取りのみ（比較等）。所有権は移らない
                        break;
                    }
                    case MirRvalue::UnaryOp:
                    case MirRvalue::FormatConvert:
                        break;
                    case MirRvalue::Ref:
                        if (std::get<MirRvalue::RefData>(assign.rvalue->data).place.local ==
                            arm_value) {
                            sole_transfer = false;
                        }
                        break;
                    case MirRvalue::Aggregate:
                        for (const auto& op :
                             std::get<MirRvalue::AggregateData>(assign.rvalue->data).operands) {
                            if (uses_arm_value(op)) {
                                sole_transfer = false;
                            }
                        }
                        break;
                    case MirRvalue::Cast:
                        if (uses_arm_value(
                                std::get<MirRvalue::CastData>(assign.rvalue->data).operand)) {
                            sole_transfer = false;
                        }
                        break;
                }
            }
            if (block->terminator && block->terminator->kind == MirTerminator::Call) {
                const auto& call = std::get<MirTerminator::CallData>(block->terminator->data);
                std::string callee;
                if (call.func && call.func->kind == MirOperand::FunctionRef) {
                    callee = std::get<std::string>(call.func->data);
                }
                bool retains = callee.empty() || !is_non_retaining_callee(callee);
                for (const auto& arg : call.args) {
                    if (retains && uses_arm_value(arg)) {
                        sole_transfer = false;
                    }
                }
            } else if (block->terminator && block->terminator->kind == MirTerminator::Return) {
                // return経由の使用は保守的に所有権移動なしとみなす
                sole_transfer = false;
            }
        };
        if (scope.start_block < ctx.func->basic_blocks.size()) {
            scan_block(ctx.func->basic_blocks[scope.start_block].get(), scope.start_stmt_index);
        }
        for (size_t b = scope.start_block_count; b < ctx.func->basic_blocks.size(); ++b) {
            scan_block(ctx.func->basic_blocks[b].get(), 0);
        }
    }

    // 腕内で完結した一時の解放は従来どおり行う（arm_valueはresultへのエスケープで保護される）
    scan_and_free_temps(ctx, scope.start_block, scope.start_stmt_index, scope.start_block_count,
                        scope.string_temps, scope.slice_temps, scope.dtor_temps);

    if (kind != ArmValueOwnership::None && sole_transfer && result_copies == 1) {
        return kind;
    }
    return ArmValueOwnership::None;
}

// 文の一時トラッキングを開始する（既にアクティブなら何もしない＝最外の単純文が勝つ）。
// dtor_onlyは条件式・return値・switch判別式用で、dtor持ち構造体の一時だけを扱う
void StmtLowering::begin_stmt_temp_scope(LoweringContext& ctx, bool dtor_only) {
    if (ctx.stmt_temp_scope.active) {
        return;
    }
    ctx.stmt_temp_scope.active = true;
    ctx.stmt_temp_scope.dtor_only = dtor_only;
    ctx.stmt_temp_scope.begun_in_exit_cleanup = ctx.in_exit_cleanup;
    ctx.stmt_temp_scope.start_block = ctx.current_block;
    auto* block = ctx.get_current_block();
    ctx.stmt_temp_scope.start_stmt_index = block ? block->statements.size() : 0;
    ctx.stmt_temp_scope.start_block_count = ctx.func->basic_blocks.size();
    ctx.stmt_temp_scope.string_temps.clear();
    ctx.stmt_temp_scope.slice_temps.clear();
    ctx.stmt_temp_scope.dtor_temps.clear();
}

// 文の一時トラッキングを終了し、エスケープしなかった文字列一時へcm_string_free呼び出しを、dtor持ち構造体の一時へdtor呼び出しを発行する
void StmtLowering::end_stmt_temp_scope(LoweringContext& ctx, bool was_active) {
    if (was_active || !ctx.stmt_temp_scope.active) {
        // ネストした呼び出し（外側の文がトラッキング中）では何もしない
        return;
    }
    auto scope = std::move(ctx.stmt_temp_scope);
    ctx.stmt_temp_scope = LoweringContext::StmtTempScope{};

    // 文のlowering中に生成されたMIR範囲（開始ブロックの途中以降＋新規ブロック）をスキャンして解放する
    scan_and_free_temps(ctx, scope.start_block, scope.start_stmt_index, scope.start_block_count,
                        scope.string_temps, scope.slice_temps, scope.dtor_temps);
}

}  // namespace cm::mir
