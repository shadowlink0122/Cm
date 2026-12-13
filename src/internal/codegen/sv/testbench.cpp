// ============================================================
// SVテストベンチ生成 - #[test] 関数と //! test: ディレクティブから
// 自動テストベンチ（*_tb.sv）を生成する
// ============================================================

#include "codegen.hpp"
#include "internal.hpp"
#include "internal/syntax/ast/typedef.hpp"

#include <fstream>
#include <iostream>
#include <memory>
#include <set>
#include <sstream>
#include <string>
#include <utility>
#include <vector>

namespace cm::codegen::sv {

std::string SVCodeGen::generateTestbench(const SVModule& mod) {
    std::ostringstream ss;

    // ソースファイルから//! test:コメントをパース
    struct TestCase {
        std::vector<std::pair<std::string, std::string>> inputs;    // {name, value}
        std::vector<std::pair<std::string, std::string>> expected;  // {name, value}
        int cycles = 0;  // async用: クロックサイクル数
    };
    std::vector<TestCase> test_cases;

    if (!options_.sourceFile.empty()) {
        std::ifstream src(options_.sourceFile);
        if (src.is_open()) {
            std::string line;
            while (std::getline(src, line)) {
                // "//! test:" プレフィックスを検出（行頭のみ。通常コメント中の言及をディレクティブと誤認しない）
                auto pos = line.find("//! test:");
                if (pos == std::string::npos || line.find_first_not_of(" \t") != pos)
                    continue;
                std::string test_spec = line.substr(pos + 9);

                TestCase tc;
                // "->" で入力と期待出力を分割
                auto arrow = test_spec.find("->");
                std::string input_part, output_part;
                if (arrow != std::string::npos) {
                    input_part = test_spec.substr(0, arrow);
                    output_part = test_spec.substr(arrow + 2);
                } else {
                    input_part = test_spec;
                }

                // 入力パース: "a=3, b=5" or "cycles=5"
                std::istringstream iss(input_part);
                std::string token;
                while (std::getline(iss, token, ',')) {
                    // 空白除去
                    size_t s = token.find_first_not_of(' ');
                    size_t e = token.find_last_not_of(' ');
                    if (s == std::string::npos)
                        continue;
                    token = token.substr(s, e - s + 1);

                    auto eq = token.find('=');
                    if (eq != std::string::npos) {
                        std::string name = token.substr(0, eq);
                        std::string val = token.substr(eq + 1);
                        // 名前と値の空白除去
                        size_t ns = name.find_first_not_of(' ');
                        size_t ne = name.find_last_not_of(' ');
                        if (ns != std::string::npos)
                            name = name.substr(ns, ne - ns + 1);
                        size_t vs = val.find_first_not_of(' ');
                        size_t ve = val.find_last_not_of(' ');
                        if (vs != std::string::npos)
                            val = val.substr(vs, ve - vs + 1);

                        if (name == "cycles") {
                            tc.cycles = std::stoi(val);
                        } else {
                            tc.inputs.push_back({name, val});
                        }
                    }
                }

                // 期待出力パース: "result=8, out=0"
                if (!output_part.empty()) {
                    std::istringstream oss(output_part);
                    while (std::getline(oss, token, ',')) {
                        size_t s = token.find_first_not_of(' ');
                        size_t e = token.find_last_not_of(' ');
                        if (s == std::string::npos)
                            continue;
                        token = token.substr(s, e - s + 1);

                        auto eq = token.find('=');
                        if (eq != std::string::npos) {
                            std::string name = token.substr(0, eq);
                            std::string val = token.substr(eq + 1);
                            size_t ns = name.find_first_not_of(' ');
                            size_t ne = name.find_last_not_of(' ');
                            if (ns != std::string::npos)
                                name = name.substr(ns, ne - ns + 1);
                            size_t vs = val.find_first_not_of(' ');
                            size_t ve = val.find_last_not_of(' ');
                            if (vs != std::string::npos)
                                val = val.substr(vs, ve - vs + 1);
                            tc.expected.push_back({name, val});
                        }
                    }
                }

                test_cases.push_back(tc);
            }
        }
    }

    // テスト内容（#[test] 関数 / //! test: ディレクティブ）が無ければ
    // テストベンチ自体を生成しない
    bool has_test_fn = false;
    for (const auto* fn : testbench_fns_) {
        if (fn && !fn->hir_stmts.empty()) {
            has_test_fn = true;
            break;
        }
    }
    if (test_cases.empty() && !has_test_fn) {
        return "";
    }

    // #[test] からの参照解決用にポート名を記録し、テストベンチ生成モードへ（DUT内部信号の読み取りは dut. 階層参照として出力する）
    tb_port_names_.clear();
    tb_input_names_.clear();
    for (const auto& port : mod.ports) {
        tb_port_names_.insert(port.name);
        if (port.direction == SVPort::Input) {
            tb_input_names_.insert(port.name);
        }
    }
    emitting_testbench_ = true;

    ss << "// 自動生成テストベンチ - Cm compiler\n";
    ss << "`timescale 1ns / 1ps\n\n";

    // 事前パス: #[test]本体の並行アサーション（sv_assert_property）をモジュールスコープへ巻き上げる
    sva_assertions_.clear();
    for (const auto* fn : testbench_fns_) {
        if (!fn) {
            continue;
        }
        for (const auto* st : fn->hir_stmts) {
            if (!st) {
                continue;
            }
            const auto* es = std::get_if<std::unique_ptr<hir::HirExprStmt>>(&st->kind);
            if (!es || !*es || !(*es)->expr) {
                continue;
            }
            const auto* call = std::get_if<std::unique_ptr<hir::HirCall>>(&(*es)->expr->kind);
            if (!call || !*call) {
                continue;
            }
            const auto& c = **call;
            if (c.func_name == "sv_assert_property" && c.args.size() == 2) {
                std::string clk_sig = emitHirExpr(*c.args[0]);
                std::string prop = translateSvaExpr(*c.args[1]);
                sva_assertions_.push_back("assert property (@(posedge " + clk_sig + ") " + prop +
                                          ") else $fatal(1, \"SVA_FAIL\");");
            }
        }
    }

    ss << "module " << mod.name << "_tb;\n\n";

    // モジュールパラメータをTB側にlocalparamとして写す（信号宣言の [WIDTH-1:0] などがTB内でも解決できるように）
    for (const auto& hp : mod.header_parameters) {
        std::string lp = hp;
        const std::string pfx = "parameter ";
        if (lp.rfind(pfx, 0) == 0) {
            lp = "localparam " + lp.substr(pfx.size());
        }
        ss << "    " << lp << ";\n";
    }
    if (!mod.header_parameters.empty()) {
        ss << "\n";
    }

    // ポートに対応する信号宣言
    for (const auto& port : mod.ports) {
        ss << "    " << port.sv_type << " " << port.name << port.array_suffix << ";\n";
    }
    ss << "\n";

    // DUTインスタンス化
    ss << "    // DUTインスタンス\n";
    ss << "    " << mod.name << " dut (\n";
    for (size_t i = 0; i < mod.ports.size(); ++i) {
        ss << "        ." << mod.ports[i].name << "(" << mod.ports[i].name << ")";
        if (i + 1 < mod.ports.size())
            ss << ",";
        ss << "\n";
    }
    ss << "    );\n\n";

    // 並行アサーション（#[test]本体から巻き上げたassert property）
    if (!sva_assertions_.empty()) {
        ss << "    // 並行アサーション（SVA）\n";
        for (const auto& a : sva_assertions_) {
            ss << "    " << a << "\n";
        }
        ss << "\n";
    }

    // クロック生成: "clk" ポート、なければプロセスのクロックとして
    // 使われている入力ポート（pixel_clk 等）を採用する
    bool has_clk = false;
    std::string tb_clk = "clk";
    for (const auto& port : mod.ports) {
        if (port.name == "clk" && port.direction == SVPort::Input) {
            has_clk = true;
        }
    }
    if (!has_clk) {
        for (const auto& port : mod.ports) {
            if (port.direction == SVPort::Input && process_clock_names_.count(port.name)) {
                has_clk = true;
                tb_clk = port.name;
                break;
            }
        }
    }
    tb_clk_name_ = tb_clk;
    std::string rst_name;         // リセット信号の実際のポート名
    bool rst_active_low = false;  // アクティブLowリセットかどうか
    for (const auto& port : mod.ports) {
        if (port.direction == SVPort::Input) {
            if (port.name == "rst") {
                rst_name = "rst";
                rst_active_low = false;
            } else if (port.name == "rst_n") {
                rst_name = "rst_n";
                rst_active_low = true;
            }
        }
    }
    bool has_rst = !rst_name.empty();

    if (has_clk) {
        ss << "    // クロック生成 (10ns周期 = 100MHz)\n";
        ss << "    initial " << tb_clk << " = 0;\n";
        ss << "    always #5 " << tb_clk << " = ~" << tb_clk << ";\n\n";
    }

    // テストシーケンス
    // VCDはシミュレーション実行時のカレントディレクトリに出力する。
    // コンパイル時の-oの相対パスを埋め込むと、シミュレータを別のディレクトリから実行したときに開けず異常終了するため
    ss << "    // テストシーケンス\n";
    ss << "    initial begin\n";
    ss << "        $dumpfile(\"" << mod.name << "_tb.vcd\");\n";
    ss << "        $dumpvars(0, " << mod.name << "_tb);\n\n";

    // 入力ポート初期化（クロックはクロック生成側で駆動する）
    for (const auto& port : mod.ports) {
        if (port.direction == SVPort::Input && port.name != "clk" && port.name != tb_clk) {
            ss << "        " << port.name << " = 0;\n";
        }
    }
    ss << "\n";

    // リセットシーケンス（実際のポート名を使用）
    if (has_rst) {
        ss << "        // リセット\n";
        if (rst_active_low) {
            // アクティブLow: 0→1（リセット解除）
            ss << "        " << rst_name << " = 0;\n";
            ss << "        #20;\n";
            ss << "        " << rst_name << " = 1;\n";
        } else {
            // アクティブHigh: 1→0（リセット解除）
            ss << "        " << rst_name << " = 1;\n";
            ss << "        #20;\n";
            ss << "        " << rst_name << " = 0;\n";
        }
        ss << "        #10;\n\n";
    }

    bool has_tb_stmts = false;
    for (const auto* fn : testbench_fns_) {
        if (fn && !fn->hir_stmts.empty()) {
            has_tb_stmts = true;
            break;
        }
    }
    if (has_tb_stmts) {
        // #[test] 関数によるサイクル精度テストシーケンス（宣言順に逐次実行）
        for (const auto* fn : testbench_fns_) {
            if (!fn || fn->hir_stmts.empty()) {
                continue;
            }
            ss << "        // ---- test: " << fn->name << " ----\n";
            for (const auto* stmt : fn->hir_stmts) {
                if (stmt) {
                    ss << emitTestbenchStmt(*stmt);
                }
            }
            ss << "\n";
        }
    } else if (!test_cases.empty()) {
        // テストシナリオベースの検証
        int test_num = 1;
        for (const auto& tc : test_cases) {
            ss << "        // テスト " << test_num << "\n";

            // 入力値設定
            for (const auto& [name, val] : tc.inputs) {
                ss << "        " << name << " = " << val << ";\n";
            }

            // 評価待ち
            if (tc.cycles > 0) {
                // async: 指定サイクル分クロックを待つ
                ss << "        repeat(" << tc.cycles << ") @(posedge clk);\n";
                ss << "        #1; // 安定化\n";
            } else if (has_clk) {
                // クロック付きだがcycles未指定: 1サイクル待ち
                ss << "        @(posedge clk);\n";
                ss << "        #1;\n";
            } else {
                // 組み合わせ回路: 伝搬遅延待ち
                ss << "        #10;\n";
            }

            // 出力値の表示と検証（!==でx/zも不一致として検出し、失敗は$fatalで終了コードに反映する）
            for (const auto& [name, val] : tc.expected) {
                ss << "        $display(\"TEST " << test_num << ": " << name << "=%0d\", " << name
                   << ");\n";
                ss << "        if (" << name << " !== (" << val << ")) begin\n";
                ss << "            $display(\"FAIL: TEST " << test_num << ": " << name
                   << "=%0d expected=" << val << "\", " << name << ");\n";
                ss << "            $fatal(1);\n";
                ss << "        end\n";
            }
            ss << "\n";
            test_num++;
        }
    } else {
        // テストシナリオなし: 基本的な動作確認
        ss << "        // テスト実行\n";
        ss << "        #100;\n\n";
    }

    ss << "        $display(\"=== Test Complete ===\");\n";
    ss << "        $finish;\n";
    ss << "    end\n\n";

    ss << "endmodule\n";

    emitting_testbench_ = false;
    return ss.str();
}

// #[test] からの代入先を検証する。
// 駆動できるのはDUTの入力ポートのみ（出力ポート・内部信号への代入は意図しない多重駆動や不正な階層代入になるため明確なエラーで停止する。
// 内部信号の「読み取り」は dut. 階層参照として対応済み）
void SVCodeGen::validateTestbenchAssignTarget(const hir::HirExpr& lhs) {
    // 配列アクセス等はルートの識別子まで辿る
    const hir::HirExpr* root = &lhs;
    while (true) {
        if (auto* idx = std::get_if<std::unique_ptr<hir::HirIndex>>(&root->kind)) {
            if (*idx && (*idx)->object) {
                root = (*idx)->object.get();
                continue;
            }
        }
        break;
    }
    // IOインスタンスのフィールド（io.field）はフィールド名＝ポート名として検証する
    std::string nm;
    if (auto* mem = std::get_if<std::unique_ptr<hir::HirMember>>(&root->kind)) {
        if (*mem && (*mem)->object) {
            if (auto* base_ref =
                    std::get_if<std::unique_ptr<hir::HirVarRef>>(&(*mem)->object->kind)) {
                if (*base_ref && io_instance_fields_.count((*base_ref)->name) > 0) {
                    nm = (*mem)->member;
                }
            }
        }
        if (nm.empty()) {
            return;
        }
    } else {
        auto* var = std::get_if<std::unique_ptr<hir::HirVarRef>>(&root->kind);
        if (!var || !*var) {
            return;
        }
        nm = (*var)->name;
    }
    if (tb_input_names_.count(nm) > 0) {
        return;  // 入力ポート: OK
    }
    if (tb_port_names_.count(nm) > 0) {
        throw std::runtime_error("#[test] からDUTの出力ポート '" + nm +
                                 "' へは代入できません（読み取りのみ可能です）");
    }
    if (module_signal_names_.count(nm) > 0) {
        throw std::runtime_error("#[test] からDUT内部信号 '" + nm +
                                 "' へは代入できません（assertでの読み取りは可能です）。"
                                 "#[input] ポート経由で駆動してください");
    }
}

// #[test] 関数のHIR文をテストベンチのinitial文へ変換する。
// 対応: 代入（DUT入力の駆動）/ step(n)（nクロック待機）/ assert(cond, msg)（PASS/FAIL表示・失敗時$fatal）/ println（$display）
// SVA性質式の翻訳（SV-N7）。時相演算子の組み込み呼び出しをSVA構文へ写像し、
// それ以外の式は通常のTB式出力（DUT内部信号のdut.階層参照を含む）で埋め込む
std::string SVCodeGen::translateSvaExpr(const hir::HirExpr& expr) {
    if (const auto* call = std::get_if<std::unique_ptr<hir::HirCall>>(&expr.kind)) {
        const auto& c = **call;
        if (c.func_name == "implies" && c.args.size() == 2) {
            // implies(a, after(b, n)) は遅延結論形 a |-> ##n b と等価な $past シフト形
            // $past(a, n) |-> b で出力する（verilator/iverilogとも ##N 結論のimplicationを
            // 未対応のため、オープンソースツールで検証可能な形を正とする）
            if (const auto* inner = std::get_if<std::unique_ptr<hir::HirCall>>(&c.args[1]->kind)) {
                const auto& ic = **inner;
                if (ic.func_name == "after" && ic.args.size() == 2) {
                    return "$past(" + translateSvaExpr(*c.args[0]) + ", " +
                           emitHirExpr(*ic.args[1]) + ") |-> " + translateSvaExpr(*ic.args[0]);
                }
            }
            return translateSvaExpr(*c.args[0]) + " |-> " + translateSvaExpr(*c.args[1]);
        }
        if (c.func_name == "implies_next" && c.args.size() == 2) {
            // a |=> b は a |-> # b の略記のため、同じく $past(a, 1) |-> b で出力する
            return "$past(" + translateSvaExpr(*c.args[0]) + ", 1) |-> " +
                   translateSvaExpr(*c.args[1]);
        }
        if (c.func_name == "after" && c.args.size() == 2) {
            // implies の結論以外での after は表現手段がない（##N 単独はツール未対応）
            throw std::runtime_error(
                "エラー[SV007]: after(expr, n) は implies(antecedent, after(expr, n)) の"
                "結論としてのみ使用できます");
        }
        if (c.func_name == "rose" && c.args.size() == 1) {
            return "$rose(" + emitHirExpr(*c.args[0]) + ")";
        }
        if (c.func_name == "fell" && c.args.size() == 1) {
            return "$fell(" + emitHirExpr(*c.args[0]) + ")";
        }
        if (c.func_name == "stable" && c.args.size() == 1) {
            return "$stable(" + emitHirExpr(*c.args[0]) + ")";
        }
        if (c.func_name == "past" && c.args.size() == 2) {
            return "$past(" + emitHirExpr(*c.args[0]) + ", " + emitHirExpr(*c.args[1]) + ")";
        }
    }
    return emitHirExpr(expr);
}

std::string SVCodeGen::emitTestbenchStmt(const hir::HirStmt& stmt) {
    const std::string ind = "        ";

    // 式文（代入・step・assert・println）
    if (auto* expr_stmt = std::get_if<std::unique_ptr<hir::HirExprStmt>>(&stmt.kind)) {
        if (!*expr_stmt || !(*expr_stmt)->expr) {
            return "";
        }
        const hir::HirExpr& e = *(*expr_stmt)->expr;

        // 呼び出し
        if (auto* call = std::get_if<std::unique_ptr<hir::HirCall>>(&e.kind)) {
            const auto& c = **call;
            if (c.func_name == "step") {
                std::string n = c.args.empty() ? "1" : emitHirExpr(*c.args[0]);
                const std::string& ck = tb_clk_name_.empty() ? "clk" : tb_clk_name_;
                return ind + "repeat (" + n + ") @(posedge " + ck + ");\n" + ind +
                       "#1; // NBA確定待ち\n";
            }
            if (c.func_name == "assert") {
                std::string cond = c.args.empty() ? "1" : emitHirExpr(*c.args[0]);
                std::string msg = "assertion";
                if (c.args.size() > 1) {
                    if (auto* lit =
                            std::get_if<std::unique_ptr<hir::HirLiteral>>(&c.args[1]->kind)) {
                        if (auto* sv = std::get_if<std::string>(&(*lit)->value)) {
                            msg = *sv;
                        }
                    }
                }
                std::string out;
                // 条件はCm側でbool（1-bit比較結果）が保証される。!(cond)はcond=xでif(x)=偽となり誤PASSするため、
                // !== 1'b1でx/zを不一致（FAIL）側に倒す
                out += ind + "if ((" + cond + ") !== 1'b1) begin\n";
                out += ind + "    $display(\"FAIL: " + msg + "\");\n";
                out += ind + "    $fatal(1);\n";
                out += ind + "end else begin\n";
                out += ind + "    $display(\"PASS: " + msg + "\");\n";
                out += ind + "end\n";
                return out;
            }
            if (c.func_name == "println" || c.func_name == "__println__" ||
                c.func_name == "print") {
                std::string msg;
                if (!c.args.empty()) {
                    if (auto* lit =
                            std::get_if<std::unique_ptr<hir::HirLiteral>>(&c.args[0]->kind)) {
                        if (auto* sv = std::get_if<std::string>(&(*lit)->value)) {
                            msg = *sv;
                        }
                    }
                }
                return ind + "$display(\"" + msg + "\");\n";
            }
            // 並行アサーション（SVA）: モジュールスコープのassert propertyへ巻き上げる。
            // 手続きコード内には出力しない（時相的性質はシミュレーション全体で監視される）
            if (c.func_name == "sv_assert_property" && c.args.size() == 2) {
                // 事前パスでモジュールスコープへ巻き上げ済みのため、手続きコードには何も出力しない
                return "";
            }
            // その他の呼び出しは非対応（静かに握り潰さず明示エラーにする）
            throw std::runtime_error(
                "エラー[SV007]: #[test] 関数内で非対応の呼び出しです: " + c.func_name +
                "（使用できるのは step / assert / println / sv_assert_property "
                "と入力ポートへの代入です）");
        }

        // 代入式（HirBinary Assign）: ブロッキング代入でDUT入力を駆動
        if (auto* bin = std::get_if<std::unique_ptr<hir::HirBinary>>(&e.kind)) {
            if (*bin && (*bin)->op == hir::HirBinaryOp::Assign && (*bin)->lhs && (*bin)->rhs) {
                validateTestbenchAssignTarget(*(*bin)->lhs);
                return ind + emitHirExpr(*(*bin)->lhs) + " = " + emitHirExpr(*(*bin)->rhs) + ";\n";
            }
        }

        return ind + emitHirExpr(e) + ";\n";
    }

    // 単純代入文
    if (auto* assign = std::get_if<std::unique_ptr<hir::HirAssign>>(&stmt.kind)) {
        if (*assign && (*assign)->target && (*assign)->value) {
            validateTestbenchAssignTarget(*(*assign)->target);
            return ind + emitHirExpr(*(*assign)->target) + " = " + emitHirExpr(*(*assign)->value) +
                   ";\n";
        }
    }

    // その他はベストエフォートで既存エミッタへ
    std::string sv_stmt = emitHirStmt(stmt);
    if (!sv_stmt.empty()) {
        return ind + sv_stmt + "\n";
    }
    return "";
}

// HIR式をSVに変換（assign文の非定数式用）
std::string SVCodeGen::emitHirExpr(const hir::HirExpr& expr) {
    // リテラル
    if (auto* lit = std::get_if<std::unique_ptr<hir::HirLiteral>>(&expr.kind)) {
        if (*lit) {
            const auto& value = (*lit)->value;
            if (std::holds_alternative<int64_t>(value)) {
                return std::to_string(std::get<int64_t>(value));
            } else if (std::holds_alternative<double>(value)) {
                return std::to_string(std::get<double>(value));
            } else if (std::holds_alternative<bool>(value)) {
                return std::get<bool>(value) ? "1'b1" : "1'b0";
            } else if (std::holds_alternative<char>(value)) {
                return std::to_string(static_cast<int64_t>(std::get<char>(value)));
            } else if (std::holds_alternative<std::string>(value)) {
                return "\"" + std::get<std::string>(value) + "\"";
            }
        }
    }
    // 配列リテラル
    if (auto* arr = std::get_if<std::unique_ptr<hir::HirArrayLiteral>>(&expr.kind)) {
        if (*arr) {
            std::string res = "'{";
            for (size_t i = 0; i < (*arr)->elements.size(); ++i) {
                if (i > 0)
                    res += ", ";
                res += emitHirExpr(*(*arr)->elements[i]);
            }
            res += "}";
            return res;
        }
    }

    // 識別子（変数参照）
    if (auto* var = std::get_if<std::unique_ptr<hir::HirVarRef>>(&expr.kind)) {
        if (*var) {
            const std::string& nm = (*var)->name;
            // テストベンチ生成中: ポート以外のDUT内部信号（内部レジスタ等）は階層参照（dut.名前）として読み取る
            if (emitting_testbench_ && tb_port_names_.count(nm) == 0 &&
                module_signal_names_.count(nm) > 0) {
                return "dut." + nm;
            }
            return nm;
        }
    }

    // 二項演算
    if (auto* binary = std::get_if<std::unique_ptr<hir::HirBinary>>(&expr.kind)) {
        if (*binary && (*binary)->lhs && (*binary)->rhs) {
            std::string lhs = emitHirExpr(*(*binary)->lhs);
            std::string rhs = emitHirExpr(*(*binary)->rhs);
            std::string op;
            switch ((*binary)->op) {
                case hir::HirBinaryOp::Add:
                    op = "+";
                    break;
                case hir::HirBinaryOp::Sub:
                    op = "-";
                    break;
                case hir::HirBinaryOp::Mul:
                    op = "*";
                    break;
                case hir::HirBinaryOp::Div:
                    op = "/";
                    break;
                case hir::HirBinaryOp::Mod:
                    op = "%";
                    break;
                case hir::HirBinaryOp::BitAnd:
                    op = "&";
                    break;
                case hir::HirBinaryOp::BitOr:
                    op = "|";
                    break;
                case hir::HirBinaryOp::BitXor:
                    op = "^";
                    break;
                case hir::HirBinaryOp::Shl:
                case hir::HirBinaryOp::Shr: {
                    // モジュール本体の式と同じくCmのシフト意味論に合わせる（符号なしを含む右シフトは論理シフト、シフト量は演算幅で剰余）
                    const auto& lhs_type = (*binary)->lhs->type;
                    const auto& rhs_type = (*binary)->rhs->type;
                    if ((*binary)->op == hir::HirBinaryOp::Shl) {
                        op = "<<";
                    } else {
                        op = is_arithmetic_shift_right(lhs_type, rhs_type) ? ">>>" : ">>";
                    }
                    const int mask_width = shift_amount_mask_width(lhs_type, rhs_type);
                    bool amount_in_range = false;
                    if (auto* amount_lit =
                            std::get_if<std::unique_ptr<hir::HirLiteral>>(&(*binary)->rhs->kind)) {
                        const auto* amount =
                            *amount_lit ? std::get_if<int64_t>(&(*amount_lit)->value) : nullptr;
                        amount_in_range = amount && *amount >= 0 && *amount < mask_width;
                    }
                    if (mask_width > 0 && !amount_in_range) {
                        rhs = "(" + rhs + " & " + std::to_string(mask_width) + "'d" +
                              std::to_string(mask_width - 1) + ")";
                    }
                    break;
                }
                case hir::HirBinaryOp::And:
                    op = "&&";
                    break;
                case hir::HirBinaryOp::Or:
                    op = "||";
                    break;
                case hir::HirBinaryOp::Eq:
                    op = "==";
                    break;
                case hir::HirBinaryOp::Ne:
                    op = "!=";
                    break;
                case hir::HirBinaryOp::Lt:
                    op = "<";
                    break;
                case hir::HirBinaryOp::Le:
                    op = "<=";
                    break;
                case hir::HirBinaryOp::Gt:
                    op = ">";
                    break;
                case hir::HirBinaryOp::Ge:
                    op = ">=";
                    break;
                case hir::HirBinaryOp::Assign:
                    // 代入式: SVでは式として括弧に包めないため
                    // 素の代入形式で返す（式文経由で "lhs = rhs;" になる）
                    // モジュール内（initialブロック）ではenum型で宣言された変数への代入値をメンバ名・型名キャストへ合わせる（テストベンチからはDUT内のtypedefが見えないため対象外）
                    if (!emitting_testbench_) {
                        return lhs + " = " +
                               emitHirValueFor(*(*binary)->rhs, hirSignalDeclType(*(*binary)->lhs));
                    }
                    return lhs + " = " + rhs;
                default:
                    op = "?";
                    break;
            }
            return "(" + lhs + " " + op + " " + rhs + ")";
        }
    }

    // 単項演算
    if (auto* unary = std::get_if<std::unique_ptr<hir::HirUnary>>(&expr.kind)) {
        if (*unary && (*unary)->operand) {
            std::string operand = emitHirExpr(*(*unary)->operand);
            std::string op;
            switch ((*unary)->op) {
                case hir::HirUnaryOp::Neg:
                    op = "-";
                    break;
                case hir::HirUnaryOp::Not:
                    op = "!";
                    break;
                case hir::HirUnaryOp::BitNot:
                    op = "~";
                    break;
                default:
                    op = "?";
                    break;
            }
            return op + operand;
        }
    }

    // メンバアクセス
    if (auto* member = std::get_if<std::unique_ptr<hir::HirMember>>(&expr.kind)) {
        if (*member && (*member)->object) {
            // enum比較のHIR展開（x == E::A → x.__tag == タグ値）のタグ参照は、値enum（typedef enum）では値そのものを指す。
            // 型検査済みの式は型名（値enumはenum名付きのintへ解決済み）で、型の付かないinitialブロックの式は参照先の変数の宣言型で値enumを判定する
            if ((*member)->member == "__tag") {
                const hir::TypePtr& object_type = (*member)->object->type;
                const bool is_value_enum =
                    (object_type && enum_typedefs_.count(object_type->name) > 0) ||
                    enumTypedefOf(hirSignalDeclType(*(*member)->object)) != nullptr;
                if (is_value_enum) {
                    return emitHirExpr(*(*member)->object);
                }
            }
            // IOインスタンスのフィールド参照（io.field）はフラットなポート名へ写像する
            if (auto* base_ref =
                    std::get_if<std::unique_ptr<hir::HirVarRef>>(&(*member)->object->kind)) {
                if (*base_ref && io_instance_fields_.count((*base_ref)->name) > 0) {
                    return (*member)->member;
                }
            }
            std::string obj = emitHirExpr(*(*member)->object);
            return obj + "." + (*member)->member;
        }
    }

    // 三項演算子
    if (auto* ternary = std::get_if<std::unique_ptr<hir::HirTernary>>(&expr.kind)) {
        if (*ternary && (*ternary)->condition && (*ternary)->then_expr && (*ternary)->else_expr) {
            std::string cond = emitHirExpr(*(*ternary)->condition);
            std::string then_e = emitHirExpr(*(*ternary)->then_expr);
            std::string else_e = emitHirExpr(*(*ternary)->else_expr);
            return "(" + cond + " ? " + then_e + " : " + else_e + ")";
        }
    }

    // キャスト
    if (auto* cast = std::get_if<std::unique_ptr<hir::HirCast>>(&expr.kind)) {
        if (*cast && (*cast)->operand) {
            std::string operand = emitHirExpr(*(*cast)->operand);
            // as boolは回路側の式出力と同じく真偽への正規化（x != 0）として出力する（キャストを捨てると1bitへの代入では最下位bitだけが残り、assert等の判定では1'b1との比較になって256 as boolが偽になる）
            const auto& target = (*cast)->target_type;
            const auto& source = (*cast)->operand->type;
            if (!(*cast)->check_only && target && target->kind == hir::TypeKind::Bool &&
                !(source && source->kind == hir::TypeKind::Bool)) {
                return "((" + operand + ") != 0)";
            }
            return operand;
        }
    }

    // 未対応の式: 0への静かな縮退は回路の意味を変えるため明示エラーにする（SV007）
    {
        std::string ctx = emitting_testbench_ ? "#[test] 関数内で非対応の式です"
                                              : "initialブロックで非対応のHIR式です";
        throw std::runtime_error("エラー[SV007]: " + ctx +
                                 "（variant index=" + std::to_string(expr.kind.index()) + "）");
    }
}

// HIR文をSVに変換（initial block用）
std::string SVCodeGen::emitHirStmt(const hir::HirStmt& stmt) {
    // 代入文
    if (auto* assign = std::get_if<std::unique_ptr<hir::HirAssign>>(&stmt.kind)) {
        if (*assign && (*assign)->target && (*assign)->value) {
            std::string lhs = emitHirExpr(*(*assign)->target);
            std::string rhs = emitHirExpr(*(*assign)->value);
            return lhs + " = " + rhs + ";";
        }
    }

    // 変数宣言（let文）
    if (auto* let = std::get_if<std::unique_ptr<hir::HirLet>>(&stmt.kind)) {
        if (*let) {
            std::string sv_type = mapType((*let)->type);
            std::string init_val;
            if (emitting_testbench_) {
                init_val = (*let)->init ? emitHirExpr(*(*let)->init) : "0";
            } else {
                // モジュール内（initialブロック）ではenum型で宣言したローカル変数の初期値をメンバ名・型名キャストへ合わせる（初期値の無い宣言はゼロ値に当たるメンバにする）
                const auto* e = enumTypedefOf((*let)->type);
                if ((*let)->init) {
                    init_val = emitHirValueFor(*(*let)->init, (*let)->type);
                } else {
                    init_val = e ? enumValueText(*e, 0) : "0";
                }
                // 以降の代入とenum比較で宣言型を引けるよう、ローカル変数の宣言型を記録する
                initial_local_types_[(*let)->name] = (*let)->type;
            }
            return sv_type + " " + (*let)->name + " = " + init_val + ";";
        }
    }

    // 式文
    if (auto* expr_stmt = std::get_if<std::unique_ptr<hir::HirExprStmt>>(&stmt.kind)) {
        if (*expr_stmt && (*expr_stmt)->expr) {
            return emitHirExpr(*(*expr_stmt)->expr) + ";";
        }
    }

    // ブロック文
    if (auto* block = std::get_if<std::unique_ptr<hir::HirBlock>>(&stmt.kind)) {
        if (*block) {
            std::ostringstream ss;
            ss << "begin\n";
            for (const auto& s : (*block)->stmts) {
                if (s) {
                    std::string sv_stmt = emitHirStmt(*s);
                    if (!sv_stmt.empty()) {
                        ss << "    " << sv_stmt << "\n";
                    }
                }
            }
            ss << "end";
            return ss.str();
        }
    }

    // if文
    if (auto* if_stmt = std::get_if<std::unique_ptr<hir::HirIf>>(&stmt.kind)) {
        if (*if_stmt && (*if_stmt)->cond) {
            std::ostringstream ss;
            std::string cond = emitHirExpr(*(*if_stmt)->cond);
            ss << "if (" << cond << ") begin\n";
            for (const auto& s : (*if_stmt)->then_block) {
                if (s) {
                    std::string sv_stmt = emitHirStmt(*s);
                    if (!sv_stmt.empty()) {
                        ss << "    " << sv_stmt << "\n";
                    }
                }
            }
            ss << "end";
            if (!(*if_stmt)->else_block.empty()) {
                ss << " else begin\n";
                for (const auto& s : (*if_stmt)->else_block) {
                    if (s) {
                        std::string sv_stmt = emitHirStmt(*s);
                        if (!sv_stmt.empty()) {
                            ss << "    " << sv_stmt << "\n";
                        }
                    }
                }
                ss << "end";
            }
            return ss.str();
        }
    }

    // 未対応の文: 静かなコメント化は検証漏れの温床になるため明示エラーにする（SV007）
    {
        std::string ctx = emitting_testbench_ ? "#[test] 関数内で非対応の文です"
                                                "（step/assert/代入/println/if等が使用できます）"
                                              : "initialブロックで非対応のHIR文です";
        throw std::runtime_error("エラー[SV007]: " + ctx +
                                 "（variant index=" + std::to_string(stmt.kind.index()) + "）");
    }
}
}  // namespace cm::codegen::sv
