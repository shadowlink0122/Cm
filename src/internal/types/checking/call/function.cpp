// ============================================================
// TypeChecker 実装 - 関数呼び出し（ビルトイン・ジェネリック・関数ポインタ・静的メソッド・enumコンストラクタ）の型推論
// ============================================================

#include "internal/base/i18n.hpp"
#include "internal/base/inlineasm/operand.hpp"
#include "internal/types/type_checker.hpp"

#include <algorithm>
#include <functional>
#include <memory>
#include <optional>
#include <string>
#include <unordered_map>
#include <vector>

namespace cm {

// 静的メソッド呼び出しの受け手型名のプリミティブ葉を構築する
static ast::TypePtr make_static_recv_leaf(const std::string& n) {
    if (n == "int")
        return ast::make_int();
    if (n == "uint")
        return ast::make_uint();
    if (n == "long")
        return ast::make_long();
    if (n == "ulong")
        return ast::make_ulong();
    if (n == "short")
        return ast::make_short();
    if (n == "ushort")
        return ast::make_ushort();
    if (n == "tiny")
        return ast::make_tiny();
    if (n == "utiny")
        return ast::make_utiny();
    if (n == "isize")
        return ast::make_isize();
    if (n == "usize")
        return ast::make_usize();
    if (n == "float")
        return ast::make_float();
    if (n == "double")
        return ast::make_double();
    if (n == "bool")
        return ast::make_bool();
    if (n == "char")
        return ast::make_char();
    if (n == "string")
        return ast::make_string();
    return ast::make_named(n);
}

// 静的メソッド呼び出しの受け手型名（"Box<Box<int>>"等のフラット文字列）から構造化型を再帰構築する（
// 従来はトップレベルのカンマ区切り単純名のみ対応で、ネスト総称の型引数が構造なしのmake_namedになり
// 「expected Box<int>, got Box<int>」の同名不一致でコンパイル不能だった）
static ast::TypePtr parse_static_recv_type(const std::string& s) {
    size_t b = s.find_first_not_of(' ');
    size_t e = s.find_last_not_of(' ');
    if (b == std::string::npos)
        return ast::make_error();
    std::string t = s.substr(b, e - b + 1);
    // 末尾のスライス・ポインタ修飾を再帰で剥がす
    if (t.size() >= 2 && t.compare(t.size() - 2, 2, "[]") == 0) {
        return ast::make_array(parse_static_recv_type(t.substr(0, t.size() - 2)));
    }
    if (!t.empty() && t.back() == '*') {
        return ast::make_pointer(parse_static_recv_type(t.substr(0, t.size() - 1)));
    }
    size_t lt = t.find('<');
    if (lt == std::string::npos || t.back() != '>') {
        return make_static_recv_leaf(t);
    }
    auto recv = ast::make_named(t.substr(0, lt));
    // 山括弧深さを数えてトップレベルのカンマで分割する（Map<string, Box<int>>等のネスト対応）
    std::string args = t.substr(lt + 1, t.size() - lt - 2);
    int depth = 0;
    size_t start = 0;
    for (size_t i = 0; i <= args.size(); ++i) {
        if (i == args.size() || (args[i] == ',' && depth == 0)) {
            if (i > start)
                recv->type_args.push_back(parse_static_recv_type(args.substr(start, i - start)));
            start = i + 1;
        } else if (args[i] == '<') {
            depth++;
        } else if (args[i] == '>') {
            depth--;
        }
    }
    return recv;
}

ast::TypePtr TypeChecker::infer_call(ast::CallExpr& call) {
    if (auto* ident = call.callee->as<ast::IdentExpr>()) {
        // 関数ポインタ・ラムダを保持する変数経由の呼び出しを使用としてマークする（W001未使用の誤検出防止。関数名の場合はlookup対象外なので影響しない）
        scopes_.current().mark_used(ident->name);

        // R7: #[deprecated]が付いた関数の呼び出しを警告する
        if (deprecated_functions_.count(ident->name) > 0) {
            warning(current_span_, i18n::msgf(i18n::MsgId::TcDeprecatedFunctionCall, ident->name));
        }

        // __asm__ / __llvm__ intrinsic - インラインアセンブリ
        // __asm__: ネイティブアセンブリ（x86, ARM64等）- 推奨
        // __llvm__: 後方互換性のため残す（将来はLLVM IR対応予定）
        if (ident->name == "__asm__" || ident->name == "__llvm__") {
            if (call.args.size() != 1) {
                error(current_span_,
                      i18n::msgf(i18n::MsgId::TcRequiresExactly1ArgumentAssembly, ident->name));
                return ast::make_error();
            }
            // 引数が文字列リテラルであることを確認
            if (auto* lit = call.args[0]->as<ast::LiteralExpr>()) {
                if (!std::holds_alternative<std::string>(lit->value)) {
                    error(current_span_,
                          i18n::msgf(i18n::MsgId::TcArgumentMustStringLiteral, ident->name));
                    return ast::make_error();
                }
                // 命令列の ${制約:変数名} と ${定数名} の名前を検証する。
                // 解決できない名前は従来HIR・MIRへの変換で黙って捨てられ、後ろのオペランドの番号がずれて別の値を使うコードになっていたため、ここで位置つきで診断する
                const std::string& asm_text = std::get<std::string>(lit->value);
                // 名前空間の中の非修飾名は修飾名（hw::K 等）へ解決される。HIR・MIRへの変換は命令列に書かれた名前で探すため、解決した名前へ書き換えた命令列を作る
                std::string resolved_text;
                size_t resolved_until = 0;
                bool renamed = false;
                for (const auto& ph : inlineasm::find_placeholders(asm_text)) {
                    if (ph.has_constraint && ph.constraint.empty()) {
                        error(current_span_,
                              i18n::msgf(i18n::MsgId::TcAsmOperandEmptyConstraint, ph.text));
                        continue;
                    }
                    if (!inlineasm::is_operand_name(ph.name)) {
                        error(current_span_,
                              i18n::msgf(i18n::MsgId::TcAsmOperandNotVariableName, ph.text));
                        continue;
                    }
                    ast::IdentExpr probe(ph.name);
                    auto sym = lookup_var_ident(probe);
                    if (!sym) {
                        error(current_span_, i18n::msgf(i18n::MsgId::TcUndefinedVariable, ph.name));
                        continue;
                    }
                    // ラムダの外側の関数で宣言された名前か（グローバルは含まない）。
                    // レジスタ・メモリのオペランドはキャプチャとして渡る（infer_lambda がキャプチャへ加える）が、即値と ${名前} の埋め込みにはコンパイル時の値が要り、キャプチャでは渡せない
                    const bool outside_lambda = !lambda_body_scope_levels_.empty() &&
                                                sym->scope_level > 0 &&
                                                sym->scope_level < lambda_body_scope_levels_.back();
                    if (probe.name != ph.name) {
                        resolved_text += asm_text.substr(resolved_until, ph.begin - resolved_until);
                        resolved_text += ph.has_constraint
                                             ? "${" + ph.constraint + ":" + probe.name + "}"
                                             : "${" + probe.name + "}";
                        resolved_until = ph.end;
                        renamed = true;
                    }
                    if (!ph.has_constraint) {
                        // ${定数名} は定数・マクロの値を即値として埋め込む（MIRへの変換で展開する）
                        if (!sym->is_const || sym->is_function) {
                            error(current_span_, i18n::msgf(i18n::MsgId::TcAsmConstantNotConstant,
                                                            ph.name, ph.text));
                            continue;
                        }
                        scopes_.current().mark_used(probe.name);
                        if (outside_lambda) {
                            error(current_span_,
                                  i18n::msgf(i18n::MsgId::TcAsmImmediateOutsideLambda, ph.name,
                                             ph.text));
                        }
                        continue;
                    }
                    if (sym->is_function) {
                        error(current_span_,
                              i18n::msgf(i18n::MsgId::TcAsmOperandNotVariable, ph.name, ph.text));
                        continue;
                    }
                    if (outside_lambda && inlineasm::constraint_accepts_immediate(ph.constraint)) {
                        error(current_span_, i18n::msgf(i18n::MsgId::TcAsmImmediateOutsideLambda,
                                                        ph.name, ph.text));
                    }
                    // オペランドの変数を使用・変更・初期化済みとしてマークする（=r/+r制約はasmが書き込むため、Lintの誤検出を防ぐ）
                    scopes_.current().mark_used(probe.name);
                    mark_variable_modified(probe.name);
                    mark_variable_initialized(probe.name);
                }
                if (renamed) {
                    resolved_text += asm_text.substr(resolved_until);
                    lit->value = std::move(resolved_text);
                }
            } else {
                error(current_span_,
                      i18n::msgf(i18n::MsgId::TcArgumentMustStringLiteral, ident->name));
                return ast::make_error();
            }
            return ast::make_void();
        }

        // 組み込み関数の特別処理（printlnはstd::io::printlnからインポート推奨だが互換性のため残す）
        if (ident->name == "println" || ident->name == "print") {
            // println() は引数なしでも許可（空行出力）
            if (ident->name == "print" && call.args.empty()) {
                error(current_span_,
                      i18n::msgf(i18n::MsgId::TcRequiresAtLeast1Argument, ident->name));
                return ast::make_error();
            }
            if (call.args.size() > 1) {
                error(current_span_, i18n::msgf(i18n::MsgId::TcTakesOnly1Argument, ident->name,
                                                std::to_string(call.args.size())));
                return ast::make_error();
            }

            for (auto& arg : call.args) {
                auto arg_type = infer_type(*arg);
                // 集約型（配列/スライス・構造体・ユニオン）の直接引数は診断で停止する（局所処理調査G3）。
                // 従来はnative/jitがLLVM検証失敗でクラッシュし、JSだけ[ 1, 2, 3 ]等を出力する分裂だった
                check_print_aggregate(arg_type, arg->span.start != 0 ? arg->span : current_span_);
            }

            // 補間プレースホルダのスコープ・move検査は、infer_literalの脱糖（desugar_interpolation_parts）後の通常推論が行う（第4段b）

            return ast::make_void();
        }

        // 標準エラー出力の組み込み（std::ioが公開するeprint/eprintln）
        // モジュールグラフはstd::io経由のimportでCm定義を取り込まないため、呼び出しの実体をここで与える
        // 利用者の同名定義（変数・関数・名前空間内の関数）がある場合はそちらを優先し、組み込みとして扱った呼び出しはランタイム関数名へ書き換えてHIR以降へ渡す
        {
            const bool is_stderr_name = ident->name == "eprint" || ident->name == "eprintln";
            const bool is_stderr_symbol =
                ident->name == "cm_eprint_string" || ident->name == "cm_eprintln_string";
            bool user_defined = false;
            if (is_stderr_name || is_stderr_symbol) {
                user_defined = scopes_.current().lookup(ident->name).has_value() ||
                               generic_functions_.count(ident->name) > 0;
                for (std::string ns = current_namespace_; !user_defined && !ns.empty();) {
                    const std::string qualified = ns + "::" + ident->name;
                    auto ns_sym = scopes_.current().lookup(qualified);
                    user_defined =
                        (ns_sym && ns_sym->is_function) || generic_functions_.count(qualified) > 0;
                    const auto pos = ns.rfind("::");
                    ns = (pos == std::string::npos) ? std::string() : ns.substr(0, pos);
                }
            }
            if ((is_stderr_name || is_stderr_symbol) && !user_defined) {
                const bool newline =
                    ident->name == "eprintln" || ident->name == "cm_eprintln_string";
                // eprintln() は引数なしでも許可する（printlnと同じく改行のみ出力）
                if (!newline && call.args.empty()) {
                    error(current_span_,
                          i18n::msgf(i18n::MsgId::TcRequiresAtLeast1Argument, ident->name));
                    return ast::make_error();
                }
                if (call.args.size() > 1) {
                    error(current_span_, i18n::msgf(i18n::MsgId::TcTakesOnly1Argument, ident->name,
                                                    std::to_string(call.args.size())));
                    return ast::make_error();
                }
                // 引数はstd::ioの宣言（eprint(string)・eprintln(string)）どおりstringに限る
                for (auto& arg : call.args) {
                    auto string_type = ast::make_string();
                    auto arg_type = infer_type_expecting(*arg, string_type);
                    if (!types_compatible(string_type, arg_type)) {
                        error(current_span_,
                              i18n::msgf(i18n::MsgId::TcArgumentTypeMismatchCallExpected,
                                         ident->name, ast::type_to_string(*string_type),
                                         ast::type_to_string(*arg_type)));
                        return ast::make_error();
                    }
                }
                ident->name = newline ? "cm_eprintln_string" : "cm_eprint_string";
                return ast::make_void();
            }
        }

        // ジェネリック関数かチェック
        auto gen_it = generic_functions_.find(ident->name);
        if (gen_it != generic_functions_.end()) {
            return infer_generic_call(call, ident->name, gen_it->second);
        }

        // 明示的型引数付きジェネリック関数呼び出し: size_of<WorkerArg>()
        // パーサーが "size_of<WorkerArg>" という識別子名を生成するケース
        size_t lt_pos = ident->name.find('<');
        if (lt_pos != std::string::npos && ident->name.back() == '>') {
            std::string base_name = ident->name.substr(0, lt_pos);
            auto base_gen_it = generic_functions_.find(base_name);
            if (base_gen_it != generic_functions_.end()) {
                // 型引数をパースしてcallに設定する（"size_of<WorkerArg>"・"mapv<int, double>"の山括弧内）。
                // 静的メソッドの受け手型と同じ再帰パースで構造化し、プリミティブ葉は正しいTypeKindで作る（従来はカンマ単純分割のmake_namedでint・double等が同名の構造体型になり、「expected double, got double」の誤診断になっていた）
                std::vector<ast::TypePtr> explicit_type_args =
                    parse_static_recv_type(ident->name)->type_args;

                // H15: 明示的型引数の個数がジェネリックパラメータ数と一致するか検証する
                if (explicit_type_args.size() != base_gen_it->second.size()) {
                    error(current_span_,
                          i18n::msgf(i18n::MsgId::TypeGenericFunctionArgumentCountMismatch,
                                     base_name, std::to_string(base_gen_it->second.size()),
                                     std::to_string(explicit_type_args.size())));
                }

                // 明示的型引数を設定
                call.ordered_type_args = explicit_type_args;
                std::unordered_map<std::string, ast::TypePtr> inferred;
                for (size_t i = 0; i < base_gen_it->second.size() && i < explicit_type_args.size();
                     ++i) {
                    inferred[base_gen_it->second[i]] = explicit_type_args[i];
                }
                call.inferred_type_args = inferred;

                // 呼び出し名をベース名に変更してモノモーフィゼーションエンジンに委ねる
                ident->name = base_name;
                return infer_generic_call(call, base_name, base_gen_it->second);
            }
        }

        // 構造体のコンストラクタ呼び出しかチェック
        if (get_struct(ident->name) != nullptr) {
            for (auto& arg : call.args) {
                infer_type(*arg);
            }
            return ast::make_named(ident->name);
        }

        // exit(code) ビルトイン: プロセスを終了する（HIRビルトインとして各バックエンドが処理する。std::debug::assert等が使用）
        if (ident->name == "exit") {
            if (call.args.size() != 1) {
                error(current_span_, i18n::msg(i18n::MsgId::TypeExitMustBeUsedAs));
                return ast::make_void();
            }
            auto code_type = infer_type(*call.args[0]);
            if (code_type && code_type->kind != ast::TypeKind::Bool && !code_type->is_integer()) {
                error(current_span_, i18n::msg(i18n::MsgId::TypeTheExitCodeForExit));
            }
            return ast::make_void();
        }

        // step(n): テスト関数（#[test]、SVプラットフォーム）専用の組み込み。
        // nクロック進める（SVでは repeat(n) @(posedge clk) に変換される）
        // #[test]本体に限ってビルトイン扱いし、通常コードのユーザー定義step関数を横取りしない。
        // 非SVプラットフォームの#[test]でもビルトイン扱いを維持する（cm testのJITフローがMIR中のstep呼び出しを検出して「platform: sv専用」ガードを出す設計のため。src/cmd/cm/backend/run.cpp）
        if (ident->name == "step" && in_test_function_) {
            if (call.args.size() != 1) {
                error(current_span_, i18n::msg(i18n::MsgId::TypeStepMustBeUsedAs));
                return ast::make_void();
            }
            auto step_arg = infer_type(*call.args[0]);
            if (!step_arg || !step_arg->is_integer()) {
                error(current_span_, i18n::msg(i18n::MsgId::TypeTheArgumentToStepMust));
            }
            return ast::make_void();
        }

        // 並行アサーション（SVA）組み込み（#[test]テストベンチ専用）:
        // sv_assert_property(clk, 性質) はSVのassert propertyへ、時相演算子
        // implies/implies_next/after/rose/fell/stable/past は |->・|=>・##N・$rose等へ写像される
        if (ident->name == "sv_assert_property") {
            if (call.args.size() != 2) {
                error(current_span_, i18n::msgf(i18n::MsgId::TcSvaBuiltinArity, ident->name,
                                                "2 (clock, property)"));
                return ast::make_void();
            }
            for (auto& a : call.args) {
                infer_type(*a);
            }
            return ast::make_void();
        }
        if (ident->name == "implies" || ident->name == "implies_next") {
            if (call.args.size() != 2) {
                error(current_span_, i18n::msgf(i18n::MsgId::TcSvaBuiltinArity, ident->name,
                                                "2 (antecedent, consequent)"));
                return ast::make_bool();
            }
            for (auto& a : call.args) {
                infer_type(*a);
            }
            return ast::make_bool();
        }
        if (ident->name == "after") {
            if (call.args.size() != 2) {
                error(current_span_,
                      i18n::msgf(i18n::MsgId::TcSvaBuiltinArity, ident->name, "2 (expr, cycles)"));
                return ast::make_bool();
            }
            infer_type(*call.args[0]);
            auto cyc = infer_type(*call.args[1]);
            if (!cyc || !cyc->is_integer()) {
                error(current_span_, i18n::msgf(i18n::MsgId::TcSvaBuiltinArity, ident->name,
                                                "2 (expr, integer cycles)"));
            }
            return ast::make_bool();
        }
        if (ident->name == "rose" || ident->name == "fell" || ident->name == "stable") {
            if (call.args.size() != 1) {
                error(current_span_,
                      i18n::msgf(i18n::MsgId::TcSvaBuiltinArity, ident->name, "1 (signal)"));
                return ast::make_bool();
            }
            infer_type(*call.args[0]);
            return ast::make_bool();
        }
        if (ident->name == "past") {
            if (call.args.size() != 2) {
                error(current_span_, i18n::msgf(i18n::MsgId::TcSvaBuiltinArity, ident->name,
                                                "2 (signal, cycles)"));
                return ast::make_error();
            }
            auto t0 = infer_type(*call.args[0]);
            auto cyc = infer_type(*call.args[1]);
            if (!cyc || !cyc->is_integer()) {
                error(current_span_, i18n::msgf(i18n::MsgId::TcSvaBuiltinArity, ident->name,
                                                "2 (signal, integer cycles)"));
            }
            return t0 ? t0 : ast::make_error();
        }

        // リダクション演算子（SV-N2）: ベクタ全ビットを1ビットへ畳み込む単項演算。
        // SVでは native リダクション演算子（&x / |x / ^x / ~&x / ~|x / ~^x）へ写像し、
        // 非SVバックエンドでは HIR で幅ぶんの算術（マスク比較・パリティ）へ脱糖する。戻り値は bool。
        if (ident->name == "reduce_and" || ident->name == "reduce_or" ||
            ident->name == "reduce_xor" || ident->name == "reduce_nand" ||
            ident->name == "reduce_nor" || ident->name == "reduce_xnor") {
            if (call.args.size() != 1) {
                error(current_span_, i18n::msgf(i18n::MsgId::TcTakesOnly1Argument, ident->name,
                                                std::to_string(call.args.size())));
                return ast::make_error();
            }
            auto arg_type = infer_type(*call.args[0]);
            // 整数型・単一bit・bit[N] のみ受理する
            bool is_bits =
                arg_type && (arg_type->is_integer() || arg_type->kind == ast::TypeKind::Bit ||
                             (arg_type->kind == ast::TypeKind::Array && arg_type->element_type &&
                              arg_type->element_type->kind == ast::TypeKind::Bit));
            if (!is_bits) {
                error(current_span_,
                      i18n::msgf(i18n::MsgId::TcReductionArgMustBeBits, ident->name));
                return ast::make_error();
            }
            return ast::make_bool();
        }

        // SVバックエンド用ビルトイン関数のバイパス
        if (ident->name == "__builtin_concat" || ident->name == "__builtin_replicate") {
            if (ident->name == "__builtin_replicate") {
                // __builtin_replicate(count, expr): count * expr のビット幅
                ast::TypePtr result_type = nullptr;
                int64_t count = 1;
                for (size_t i = 0; i < call.args.size(); ++i) {
                    auto t = infer_type(*call.args[i]);
                    if (i == 0) {
                        // 最初の引数は繰り返し回数
                        if (auto* lit = call.args[i]->as<ast::LiteralExpr>()) {
                            if (auto* ival = std::get_if<int64_t>(&lit->value)) {
                                count = *ival;
                            }
                        }
                    } else if (i == 1) {
                        // 2番目の引数が複製対象
                        if (t && t->kind == ast::TypeKind::Array && t->element_type &&
                            t->element_type->kind == ast::TypeKind::Bit && t->array_size) {
                            // bit[N] → bit[N * count]
                            uint32_t new_size = static_cast<uint32_t>(*t->array_size * count);
                            result_type = ast::make_array(ast::make_bit(), new_size);
                        } else if (t && t->kind == ast::TypeKind::Bit) {
                            // 単一bit → bit[count]
                            result_type =
                                ast::make_array(ast::make_bit(), static_cast<uint32_t>(count));
                        } else {
                            result_type = t;
                        }
                    }
                }
                return result_type ? result_type : ast::make_void();
            } else {
                // __builtin_concat: 全引数のビット幅を合算
                std::vector<ast::TypePtr> arg_types;
                uint32_t total_bits = 0;
                bool all_bit_types = true;

                for (auto& arg : call.args) {
                    auto t = infer_type(*arg);
                    arg_types.push_back(t);
                    if (t && t->kind == ast::TypeKind::Array && t->element_type &&
                        t->element_type->kind == ast::TypeKind::Bit && t->array_size) {
                        // bit[N] 型
                        total_bits += *t->array_size;
                    } else if (t && t->kind == ast::TypeKind::Bit) {
                        // 単一bit
                        total_bits += 1;
                    } else {
                        all_bit_types = false;
                    }
                }

                if (call.args.empty()) {
                    // 空の連接は void (または 0ビット)
                    return ast::make_void();
                }

                if (all_bit_types && total_bits > 0) {
                    // bit[N] 同士の連接 → bit[合計ビット幅]
                    return ast::make_array(ast::make_bit(), total_bits);
                }

                // それ以外は最初の引数の型をフォールバック
                return arg_types.empty() ? ast::make_void() : arg_types[0];
            }
        }

        // 通常の関数はシンボルテーブルから検索
        auto sym = scopes_.current().lookup(ident->name);
        if (!sym && !current_namespace_.empty() && ident->name.find("::") == std::string::npos) {
            // 名前空間内の非修飾呼び出しは「現在の名前空間::名前」として解決する（内側から外側へ探索。解決できた場合は呼び出し名を修飾名へ書き換え、HIR/コード生成が一貫した名前を見るようにする）
            std::string ns = current_namespace_;
            while (!ns.empty()) {
                std::string qualified = ns + "::" + ident->name;
                if (auto ns_sym = scopes_.current().lookup(qualified)) {
                    if (ns_sym->is_function) {
                        ident->name = qualified;
                        sym = ns_sym;
                        break;
                    }
                }
                auto pos = ns.rfind("::");
                if (pos == std::string::npos) {
                    break;
                }
                ns = ns.substr(0, pos);
            }
        }
        if (!sym) {
            // 静的メソッド呼び出しの可能性をチェック: Type::method
            size_t last_colon = ident->name.rfind("::");
            if (last_colon != std::string::npos) {
                std::string type_name = ident->name.substr(0, last_colon);
                std::string method_name = ident->name.substr(last_colon + 2);

                // レシーバ型を構築して統一解決API（resolve_method）へ委譲する。
                // フラット名はネスト総称を含むため、再帰パースで構造化ツリーへ変換する（
                // R22の「型引数は単純名のみ」の制限を撤廃し、プリミティブ葉は正しいTypeKindで作る）
                ast::TypePtr recv = parse_static_recv_type(type_name);

                if (auto res = resolve_method(recv, method_name)) {
                    const auto& method_info = *res->info;

                    // 静的メソッドかチェック
                    if (!method_info.is_static) {
                        error(current_span_, i18n::msgf(i18n::MsgId::TcMethodTypeNotStaticMethod,
                                                        method_name, type_name));
                        return ast::make_error();
                    }

                    // パラメータ型・戻り値型へ型引数を代入する（従来は未置換のTと比較して
                    // 「expected T, got int」の誤診断だった。R22）
                    auto substituted = [&](ast::TypePtr t) -> ast::TypePtr {
                        if (t && !res->generic_params.empty() && !res->type_args.empty()) {
                            return substitute_generic_type(t, res->generic_params, res->type_args);
                        }
                        return t;
                    };

                    // 引数の型チェック
                    if (call.args.size() != method_info.param_types.size()) {
                        error(current_span_,
                              i18n::msgf(i18n::MsgId::TcStaticMethodExpectsArguments, ident->name,
                                         std::to_string(method_info.param_types.size()),
                                         std::to_string(call.args.size())));
                    } else {
                        for (size_t i = 0; i < call.args.size(); ++i) {
                            ast::TypePtr expected_type = substituted(method_info.param_types[i]);
                            propagate_literal_expected_type(*call.args[i], expected_type);
                            auto arg_type = infer_type(*call.args[i]);
                            if (!types_compatible(expected_type, arg_type)) {
                                std::string expected = ast::type_to_string(*expected_type);
                                std::string actual = ast::type_to_string(*arg_type);
                                error(current_span_,
                                      i18n::msgf(i18n::MsgId::TcArgumentTypeMismatchCallExpected,
                                                 ident->name, expected, actual));
                            }
                            // dtor持ち型の値渡し引数の暗黙コピー診断
                            check_dtor_copy_policy(arg_type, call.args[i].get(),
                                                   call.args[i]->span);
                        }
                    }

                    // 戻り値型を返す（ジェネリック型パラメータを具体化する）
                    auto return_type = substituted(method_info.return_type);
                    debug::tc::log(debug::tc::Id::Resolved,
                                   "Static method call: " + ident->name +
                                       "() : " + ast::type_to_string(*return_type),
                                   debug::Level::Debug);
                    return return_type;
                }

                // ============================================================
                // enum constructor呼び出しのチェック: Result::Ok(value)など
                // ============================================================

                auto enum_it = generic_enums_.find(type_name);
                if (enum_it != generic_enums_.end()) {
                    // ジェネリックenumのコンストラクタ呼び出し
                    auto enum_def_it = enum_defs_.find(type_name);
                    if (enum_def_it != enum_defs_.end() && enum_def_it->second) {
                        const ast::EnumDecl* enum_decl = enum_def_it->second;

                        // メンバ（バリアント）が存在するか確認
                        for (const auto& member : enum_decl->members) {
                            if (member.name == method_name) {
                                // current_return_type_から型引数を推論
                                ast::TypePtr result_type = nullptr;

                                // typedefを解決してから比較
                                ast::TypePtr resolved_return_type = nullptr;
                                if (current_return_type_) {
                                    resolved_return_type = resolve_typedef(current_return_type_);
                                }

                                if (resolved_return_type &&
                                    resolved_return_type->name == type_name &&
                                    !resolved_return_type->type_args.empty()) {
                                    // 戻り値型から型引数を取得
                                    result_type = resolved_return_type;

                                    // 引数の型チェック（バリアントにデータがある場合）
                                    if (member.has_data() && !call.args.empty()) {
                                        // バリアントのデータ型をジェネリックパラメータから解決
                                        auto& type_params = enum_it->second;
                                        auto& type_args = resolved_return_type->type_args;

                                        // member.fieldsからデータ型を取得（1フィールドのみサポート）
                                        ast::TypePtr expected_type;
                                        if (!member.fields.empty() && member.fields[0].second) {
                                            expected_type = substitute_generic_type(
                                                member.fields[0].second, type_params, type_args);
                                        }
                                        // ユニットバリアント（Opt::None等）のペイロードは関数引数と同じくペイロードのenum型で型付けする
                                        type_unit_variants_expecting(*call.args[0], expected_type);
                                        auto arg_type = infer_type(*call.args[0]);
                                        if (expected_type &&
                                            !types_compatible(expected_type, arg_type)) {
                                            error(current_span_,
                                                  i18n::msgf(
                                                      i18n::MsgId::
                                                          TcArgumentTypeMismatchEnumConstructor,
                                                      ident->name,
                                                      ast::type_to_string(*expected_type),
                                                      ast::type_to_string(*arg_type)));
                                        }
                                    }
                                } else {
                                    // 引数から型を推論（Result::Ok(5)のように）
                                    if (!call.args.empty()) {
                                        infer_type(*call.args[0]);
                                    }
                                    // enum型を返す（型引数なし）
                                    result_type = ast::make_named(type_name);
                                }

                                debug::tc::log(debug::tc::Id::Resolved,
                                               "Enum constructor: " + ident->name + "() : " +
                                                   (result_type ? ast::type_to_string(*result_type)
                                                                : type_name),
                                               debug::Level::Debug);
                                return result_type;
                            }
                        }
                    } else {
                        // 組み込み型（Result, Option）: enum_defs_にはないがgeneric_enums_にある
                        // enum_values_でバリアントを確認
                        std::string full_variant = type_name + "::" + method_name;
                        if (enum_values_.count(full_variant) > 0) {
                            // current_return_type_から型引数を推論
                            ast::TypePtr result_type = nullptr;
                            ast::TypePtr resolved_return_type = nullptr;
                            if (current_return_type_) {
                                resolved_return_type = resolve_typedef(current_return_type_);
                            }

                            if (resolved_return_type && resolved_return_type->name == type_name &&
                                !resolved_return_type->type_args.empty()) {
                                result_type = resolved_return_type;

                                // 引数の型チェック
                                if (!call.args.empty()) {
                                    auto& type_params = enum_it->second;
                                    (void)type_params;  // 将来使用予定
                                    auto& type_args = resolved_return_type->type_args;

                                    // Ok(T) -> type_args[0], Err(E) -> type_args[1]
                                    // Some(T) -> type_args[0]
                                    size_t param_idx = 0;
                                    if (type_name == "Result" && method_name == "Err") {
                                        param_idx = 1;  // E is the second type param
                                    }
                                    ast::TypePtr expected_type = param_idx < type_args.size()
                                                                     ? type_args[param_idx]
                                                                     : nullptr;
                                    // ユニットバリアント（Opt::None等）のペイロードは関数引数と同じくペイロードのenum型で型付けする
                                    type_unit_variants_expecting(*call.args[0], expected_type);
                                    auto arg_type = infer_type(*call.args[0]);
                                    if (expected_type &&
                                        !types_compatible(expected_type, arg_type)) {
                                        error(current_span_,
                                              i18n::msgf(
                                                  i18n::MsgId::TcArgumentTypeMismatchExpected,
                                                  ident->name, ast::type_to_string(*expected_type),
                                                  ast::type_to_string(*arg_type)));
                                    }
                                }
                            } else {
                                // 引数から型を推論
                                if (!call.args.empty()) {
                                    infer_type(*call.args[0]);
                                }
                                result_type = ast::make_named(type_name);
                            }

                            debug::tc::log(
                                debug::tc::Id::Resolved,
                                "Builtin enum constructor: " + ident->name + "() : " +
                                    (result_type ? ast::type_to_string(*result_type) : type_name),
                                debug::Level::Debug);
                            return result_type;
                        }
                    }
                }

                // 非ジェネリックenumもチェック
                if (enum_names_.count(type_name)) {
                    auto enum_def_it = enum_defs_.find(type_name);
                    if (enum_def_it != enum_defs_.end() && enum_def_it->second) {
                        const ast::EnumDecl* enum_decl = enum_def_it->second;
                        for (const auto& member : enum_decl->members) {
                            if (member.name == method_name) {
                                // 引数チェック
                                if (member.has_data() && !call.args.empty()) {
                                    infer_type(*call.args[0]);
                                }

                                auto result_type = ast::make_named(type_name);
                                debug::tc::log(debug::tc::Id::Resolved,
                                               "Enum constructor: " + ident->name +
                                                   "() : " + ast::type_to_string(*result_type),
                                               debug::Level::Debug);
                                return result_type;
                            }
                        }
                    }
                }
            }

            error(current_span_, i18n::msgf(i18n::MsgId::TcNotFunction, ident->name));
            return ast::make_error();
        }

        // 関数ポインタ型の変数からの呼び出しをチェック
        if (!sym->is_function && sym->type && sym->type->kind == ast::TypeKind::Function) {
            // 呼び出しもcallee変数の読み出しなので初期化前使用を検査する（未初期化（=null初期化）の関数ポインタ呼び出しを無診断にしない）
            check_uninitialized_use(ident->name, current_span_);
            auto fn_type = sym->type;
            size_t arg_count = call.args.size();
            size_t param_count = fn_type->param_types.size();

            if (arg_count != param_count) {
                error(current_span_,
                      i18n::msgf(i18n::MsgId::TcFunctionPointerExpectsArguments, ident->name,
                                 std::to_string(param_count), std::to_string(arg_count)));
            } else {
                for (size_t i = 0; i < arg_count; ++i) {
                    // パラメータ型を期待型として引数へ渡す（無名リテラル引数の型決定を一元化）
                    auto arg_type = infer_type_expecting(*call.args[i], fn_type->param_types[i]);
                    if (!types_compatible(fn_type->param_types[i], arg_type)) {
                        std::string expected = ast::type_to_string(*fn_type->param_types[i]);
                        std::string actual = ast::type_to_string(*arg_type);
                        error(current_span_,
                              i18n::msgf(i18n::MsgId::TcArgumentTypeMismatchCallFunction,
                                         ident->name, expected, actual));
                    }
                }
            }

            return fn_type->return_type ? fn_type->return_type : ast::make_void();
        }

        if (!sym->is_function) {
            error(current_span_, i18n::msgf(i18n::MsgId::TcNotFunction, ident->name));
            return ast::make_error();
        }

        // 通常の関数の引数チェック（デフォルト引数と可変長引数を考慮）
        size_t arg_count = call.args.size();
        size_t param_count = sym->param_types.size();
        size_t required_count = sym->required_params;

        // 可変長引数の場合は最低限の引数数をチェック
        if (sym->is_variadic) {
            if (arg_count < param_count) {
                error(current_span_,
                      i18n::msgf(i18n::MsgId::TcVariadicFunctionRequiresAtLeast, ident->name,
                                 std::to_string(param_count), std::to_string(arg_count)));
            } else {
                // 固定引数の型チェック
                for (size_t i = 0; i < param_count; ++i) {
                    // パラメータ型を期待型として引数へ渡す（無名リテラル引数の型決定を一元化）
                    auto arg_type = infer_type_expecting(*call.args[i], sym->param_types[i]);
                    if (!types_compatible(sym->param_types[i], arg_type)) {
                        std::string expected = ast::type_to_string(*sym->param_types[i]);
                        std::string actual = ast::type_to_string(*arg_type);
                        error(current_span_,
                              i18n::msgf(i18n::MsgId::TcArgumentTypeMismatchCallExpected,
                                         ident->name, expected, actual));
                    }
                    // dtor持ち型の値渡し引数の暗黙コピーもlet/代入/returnと同じ規則で診断する（
                    // callee所有化によりコピー引数は両方のコピーでdtorが走るため、moveの明示を促す）
                    check_dtor_copy_policy(arg_type, call.args[i].get(), call.args[i]->span);
                    // キャプチャ付きクロージャの関数引数渡しは環境喪失でゴミ値になるため拒否（V5）
                    if (sym->param_types[i] &&
                        sym->param_types[i]->kind == ast::TypeKind::Function &&
                        is_capturing_closure_expr(*call.args[i])) {
                        error(current_span_,
                              i18n::msgf(i18n::MsgId::TcCannotPassCapturingClosureFunction,
                                         std::to_string(i + 1), ident->name));
                    }
                }
                // 可変長引数の型は推論のみ
                for (size_t i = param_count; i < arg_count; ++i) {
                    infer_type(*call.args[i]);
                }
            }
        } else if (arg_count < required_count || arg_count > param_count) {
            if (required_count == param_count) {
                error(current_span_,
                      i18n::msgf(i18n::MsgId::TcFunctionExpectsArguments, ident->name,
                                 std::to_string(param_count), std::to_string(arg_count)));
            } else {
                error(current_span_,
                      i18n::msgf(i18n::MsgId::TcFunctionExpectsArguments2, ident->name,
                                 std::to_string(required_count), std::to_string(param_count),
                                 std::to_string(arg_count)));
            }
        } else {
            for (size_t i = 0; i < arg_count; ++i) {
                // パラメータ型を期待型として引数へ渡す（無名リテラル引数の型決定を一元化）
                auto arg_type = infer_type_expecting(*call.args[i], sym->param_types[i]);
                if (!types_compatible(sym->param_types[i], arg_type)) {
                    std::string expected = ast::type_to_string(*sym->param_types[i]);
                    std::string actual = ast::type_to_string(*arg_type);
                    error(current_span_, i18n::msgf(i18n::MsgId::TcArgumentTypeMismatchCallExpected,
                                                    ident->name, expected, actual));
                }
                // dtor持ち型の値渡し引数の暗黙コピーもlet/代入/returnと同じ規則で診断する（
                // callee所有化によりコピー引数は両方のコピーでdtorが走るため、moveの明示を促す）
                check_dtor_copy_policy(arg_type, call.args[i].get(), call.args[i]->span);
                // 関数引数の縮小・符号変化もlet/代入/returnと同じ規則で診断する（局所処理調査F系: 従来はこの文脈だけ無診断で値が切り詰まっていた）
                if (sym->param_types[i] && arg_type) {
                    check_numeric_conversion_policy(sym->param_types[i], arg_type,
                                                    call.args[i].get(), call.args[i]->span);
                }
                // キャプチャ付きクロージャの関数引数渡しは環境喪失でゴミ値になるため拒否（V5）
                if (sym->param_types[i] && sym->param_types[i]->kind == ast::TypeKind::Function &&
                    is_capturing_closure_expr(*call.args[i])) {
                    error(current_span_,
                          i18n::msgf(i18n::MsgId::TcCannotPassCapturingClosureFunction,
                                     std::to_string(i + 1), ident->name));
                }
            }
        }

        return sym->return_type;
    }

    // 識別子以外の式を呼び出し先にする呼び出し（ラムダ式の即時呼び出し・fs[0](args)・getf()(args)・(h.f)(args)・(c ? f : g)(args) 等）。
    // calleeの式と実引数を型検査する（従来は添字式・呼び出し結果以外のcalleeを未検査のままerror型へ落としており、即時呼び出しのラムダはキャプチャ解析・戻り値型推論・実引数検査が全て欠落して誤値になっていた）
    if (call.callee) {
        // 診断位置は呼び出し式のspanを使い、後置呼び出しで位置が未設定（オフセット0で別ファイルの先頭を指してしまう）の場合は被呼び出し式（三項演算子は条件式）・実引数の位置で代用する
        Span call_span = current_span_;
        auto fallback_span = [&](const ast::Expr* candidate) {
            if (call_span.is_empty() && candidate && !candidate->span.is_empty()) {
                call_span = candidate->span;
            }
        };
        fallback_span(call.callee.get());
        if (const auto* ternary_callee = call.callee->as<ast::TernaryExpr>()) {
            fallback_span(ternary_callee->condition.get());
        }
        for (const auto& arg : call.args) {
            fallback_span(arg.get());
        }
        // 実引数ごとの診断は実引数の位置を優先する
        auto arg_span = [&](size_t i) {
            return call.args[i]->span.is_empty() ? call_span : call.args[i]->span;
        };
        // ラムダ式の即時呼び出しはラムダが名前付き関数へ持ち上げられ、キャプチャ値を先頭引数として直接呼び出すため全ターゲットで動く
        const bool is_lambda_callee = call.callee->as<ast::LambdaExpr>() != nullptr;
        // 添字式・呼び出し結果（メソッド呼び出しを含む）が生む関数ポインタの呼び出しは式値経由の間接呼び出し（局所処理調査G4）
        const auto* member_callee = call.callee->as<ast::MemberExpr>();
        const bool is_value_callee = call.callee->as<ast::IndexExpr>() ||
                                     call.callee->as<ast::CallExpr>() ||
                                     (member_callee && member_callee->is_method_call);
        auto callee_type = infer_type(*call.callee);
        auto fn_type = resolve_typedef(callee_type);
        // 関数ポインタ型（Function、または Pointer→Function）を取り出す
        if (fn_type && fn_type->kind == ast::TypeKind::Pointer && fn_type->element_type &&
            fn_type->element_type->kind == ast::TypeKind::Function) {
            fn_type = fn_type->element_type;
        }
        if (fn_type && fn_type->kind == ast::TypeKind::Function) {
            const std::string callee_label = is_lambda_callee ? "<lambda>" : "<indirect>";
            const size_t arg_count = call.args.size();
            const size_t param_count = fn_type->param_types.size();
            if (arg_count != param_count) {
                error(call_span,
                      i18n::msgf(i18n::MsgId::TcFunctionPointerExpectsArguments, callee_label,
                                 std::to_string(param_count), std::to_string(arg_count)));
            }
            // 引数を型検査する（パラメータ型を期待型として渡し、通常の関数呼び出しと同じ受理規則を適用する）
            for (size_t i = 0; i < arg_count; ++i) {
                ast::TypePtr pt = (i < param_count) ? fn_type->param_types[i] : nullptr;
                auto at = pt ? infer_type_expecting(*call.args[i], pt) : infer_type(*call.args[i]);
                if (!pt || !at) {
                    continue;
                }
                if (!types_compatible(pt, at)) {
                    error(arg_span(i),
                          i18n::msgf(i18n::MsgId::TcArgumentTypeMismatchCallExpected, callee_label,
                                     ast::type_to_string(*pt), ast::type_to_string(*at)));
                }
                check_dtor_copy_policy(at, call.args[i].get(), call.args[i]->span);
                check_numeric_conversion_policy(pt, at, call.args[i].get(), call.args[i]->span);
                // キャプチャ付きクロージャの関数引数渡しは環境喪失でゴミ値になるため拒否（V5）
                const auto resolved_pt = resolve_typedef(pt);
                if (resolved_pt && resolved_pt->kind == ast::TypeKind::Function &&
                    is_capturing_closure_expr(*call.args[i])) {
                    error(arg_span(i), i18n::msgf(i18n::MsgId::TcCannotPassCapturingClosureFunction,
                                                  std::to_string(i + 1), callee_label));
                }
            }
            // 三項演算子・match・キャストを経由して生まれたキャプチャ付きクロージャは、値としては環境を持たない関数ポインタしか残らずキャプチャ引数を供給できないため拒否する（ラムダ式そのものの即時呼び出しは除く）
            std::function<bool(const ast::Expr&)> yields_capturing_closure =
                [&](const ast::Expr& expr) -> bool {
                if (is_capturing_closure_expr(expr)) {
                    return true;
                }
                if (const auto* ternary = expr.as<ast::TernaryExpr>()) {
                    return (ternary->then_expr && yields_capturing_closure(*ternary->then_expr)) ||
                           (ternary->else_expr && yields_capturing_closure(*ternary->else_expr));
                }
                if (const auto* match_expr = expr.as<ast::MatchExpr>()) {
                    for (const auto& arm : match_expr->arms) {
                        if (arm.expr_body && yields_capturing_closure(*arm.expr_body)) {
                            return true;
                        }
                    }
                    return false;
                }
                if (const auto* cast = expr.as<ast::CastExpr>()) {
                    return cast->operand && yields_capturing_closure(*cast->operand);
                }
                return false;
            };
            if (!is_lambda_callee && yields_capturing_closure(*call.callee)) {
                error(call_span, i18n::msg(i18n::MsgId::TcCannotCallCapturingClosureExpr));
            }
            // 式値経由の間接呼び出しのコード生成は現状js/ts（構造的lowering）のみ対応。
            // native/jit/wasmは変数へ束ねれば動くため、クラッシュではなく明確な診断で誘導する
            if (is_value_callee && !structural_array_lowering_) {
                error(call_span, i18n::msg(i18n::MsgId::TcIndirectCallExprUnsupported));
            }
            return fn_type->return_type ? fn_type->return_type : ast::make_void();
        }
        // 関数ポインタでない式の呼び出しは診断する（従来は無診断でerror型に落ちていた）
        if (callee_type && callee_type->kind != ast::TypeKind::Error) {
            error(call_span,
                  i18n::msgf(i18n::MsgId::TcNotFunction, ast::type_to_string(*callee_type)));
        }
    }

    return ast::make_error();
}

}  // namespace cm
