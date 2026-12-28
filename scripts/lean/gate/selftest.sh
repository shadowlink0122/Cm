#!/usr/bin/env bash
# GATE-14（GATE-05、GATE-06、GATE-09 の分）: 失敗するはずの入力で、検査が実際に失敗することを確かめる
#
# 使い方: scripts/lean/gate/selftest.sh
#
# - GATE-09: 一時的なリポジトリで、既にある命題を変えた変更（行の書き換え、前提の行の追加、注釈にしての置き換え、命題の外の行の追加、削除）に警告が出て、足しただけの変更には出ないこと（どのOSでも動く）
# - GATE-06 の突き合わせ: 小さいLeanのプロジェクトで、命題のファイルが取り込まないモジュールの定理と、命題のディレクトリが無い状態が不合格になること（どのOSでも動く）
# - LEAN_GATE: auto と require 以外の値がエラーになること（どのOSでも動く）
# - GATE-05 と GATE-06: 小さいLeanのプロジェクトで、許可していない公理と、弱めた命題が不合格になること（Linuxでしか動かない）
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# shellcheck source=scripts/lean/gate/common.sh
. "$root/scripts/lean/gate/common.sh"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
passed=0
failed=0

# report <説明> <期待どおりなら 0>: 結果を1行で出して、数える
report() {
    if [ "$2" -eq 0 ]; then
        echo "  ✅ $1"
        passed=$((passed + 1))
    else
        echo "  ❌ $1"
        failed=$((failed + 1))
    fi
}

# ---------- GATE-09 ----------
echo "GATE-09: 既にある命題の変更の警告"
repo="$work/repo"
mkdir -p "$repo/lean/Challenge"
# commit <メッセージ>: 一時的なリポジトリに、利用者の設定に左右されない形でコミットする
commit() {
    git -C "$repo" add -A
    git -C "$repo" -c user.name=gate-selftest -c user.email=gate-selftest@example.invalid -c commit.gpgsign=false commit -q --no-verify -m "$1"
}
git -C "$repo" init -q
statement="$repo/lean/Challenge/A.lean"
printf 'namespace N\n\ntheorem a.stmt : 1 = 1 := sorry\n\ntheorem c.stmt (n : Nat) :\n    n = n := sorry\n\nend N\n' > "$statement"
commit "元の命題"
printf 'namespace N\n\n-- 注釈\ntheorem a.stmt :  1 = 1 := sorry\n\ntheorem c.stmt (n : Nat) :\n    n = n := sorry\n\ntheorem b.stmt : 2 = 2 := sorry\n\nend N\n' > "$statement"
commit "命題を足し、注釈と空白を変える"
printf 'namespace N\n\ntheorem a.stmt : 1 = 1 ∨ True := sorry\n\ntheorem c.stmt (n : Nat) :\n    n = n := sorry\n\ntheorem b.stmt : 2 = 2 := sorry\n\nend N\n' > "$statement"
commit "命題の行を書き換える"
printf 'namespace N\n\ntheorem a.stmt : 1 = 1 ∨ True := sorry\n\ntheorem c.stmt (n : Nat) :\n    n < 0 →\n    n = n := sorry\n\ntheorem b.stmt : 2 = 2 := sorry\n\nend N\n' > "$statement"
commit "行を足して、前提を足す"
printf 'namespace N\n\ntheorem a.stmt : 1 = 1 ∨ True := sorry\n\ntheorem c.stmt (n : Nat) :\n    n < 0 →\n    n = n := sorry\n\n/-\ntheorem b.stmt : 2 = 2 := sorry\n-/\ntheorem b.stmt (h : False) : 2 = 2 := sorry\n\nend N\n' > "$statement"
commit "注釈にして、弱めた命題を足す"
printf 'namespace N\n\nvariable (h : False)\ninclude h\n\ntheorem a.stmt : 1 = 1 ∨ True := sorry\n\ntheorem c.stmt (n : Nat) :\n    n < 0 →\n    n = n := sorry\n\n/-\ntheorem b.stmt : 2 = 2 := sorry\n-/\ntheorem b.stmt (h : False) : 2 = 2 := sorry\n\nend N\n' > "$statement"
commit "命題の外に、変数の行を足す"
git -C "$repo" rm -q lean/Challenge/A.lean
commit "命題を消す"

# changed <元> <先>: 一時的なリポジトリの2つのコミットを比べる
changed() {
    GATE_REPO="$repo" GITHUB_ACTIONS="${3:-}" GITHUB_STEP_SUMMARY='' "$root/scripts/lean/gate/changed.sh" "$1" "$2"
}
added="$(changed HEAD~6 HEAD~5)"
grep -q '既にある命題（lean/Challenge/）は変わっていない' <<< "$added"
report "命題を足し、注釈と空白を変えただけの変更には、警告を出さない" $?
rewritten="$(changed HEAD~5 HEAD~4)"
grep -q '既にある命題が変わっています' <<< "$rewritten" && grep -q '命題が変わった: N.a.stmt' <<< "$rewritten" && grep -q '元: theorem a.stmt : 1 = 1 := sorry' <<< "$rewritten"
report "命題の行を書き換えた変更に、警告と、変わる前の命題を出す" $?
premise="$(changed HEAD~4 HEAD~3)"
grep -q '命題が変わった: N.c.stmt' <<< "$premise" && grep -q '先: theorem c.stmt (n : Nat) : n < 0 → n = n := sorry' <<< "$premise"
report "行を足して前提を足した変更に、警告を出す" $?
commented="$(changed HEAD~3 HEAD~2)"
grep -q '命題が変わった: N.b.stmt' <<< "$commented"
report "命題を注釈にして、弱めた命題を足した変更に、警告を出す" $?
outside="$(changed HEAD~2 HEAD~1)"
grep -q '命題の外の行が変わった' <<< "$outside" && grep -q '先: include h' <<< "$outside"
report "命題の外に変数の行を足した変更に、警告を出す" $?
removed="$(changed HEAD~1 HEAD)"
grep -q '既にある命題が変わっています' <<< "$removed" && grep -q '命題のファイルが消えた' <<< "$removed"
report "命題のファイルを消した変更に、警告を出す" $?
annotated="$(changed HEAD~5 HEAD~4 true)"
grep -q '^::warning file=lean/Challenge/A.lean,line=3,' <<< "$annotated"
report "GitHubでは、変わった命題の行に注釈を付ける" $?
annotated="$(changed HEAD~3 HEAD~2 true)"
grep -q '^::warning file=lean/Challenge/A.lean,line=12,' <<< "$annotated" && ! grep -q '^::warning file=lean/Challenge/A.lean,line=9,' <<< "$annotated"
report "GitHubでは、足しただけの行でなく、変わった命題の行に注釈を付ける" $?

# ---------- GATE-06 の突き合わせ ----------
echo "GATE-06: 命題と定理の突き合わせ"
# 検査の仕組み（Theorems.lean、Solution.lean、Solution/）は本物を写し、定理と命題だけを小さいものにする
match="$work/match"
mkdir -p "$match/CmVerify" "$match/Challenge" "$match/Solution"
cp "$root/lean/lean-toolchain" "$root/lean/Solution.lean" "$match/"
cp "$root/lean/CmVerify/Theorems.lean" "$match/CmVerify/"
cp "$root/lean/Solution/Restate.lean" "$root/lean/Solution/Test.lean" "$match/Solution/"
printf 'name = "gate"\nversion = "0.1.0"\ndefaultTargets = ["CmVerify"]\n\n[[lean_lib]]\nname = "CmVerify"\n\n[[lean_lib]]\nname = "Challenge"\n\n[[lean_lib]]\nname = "Solution"\n' > "$match/lakefile.toml"
printf 'import CmVerify.Theorems\nimport CmVerify.A\nimport CmVerify.B\n' > "$match/CmVerify.lean"
printf 'namespace CmVerify.A\n\ntheorem covered : 1 + 1 = 2 := rfl\n\nend CmVerify.A\n' > "$match/CmVerify/A.lean"
printf 'namespace CmVerify.B\n\ntheorem missing : 2 + 2 = 4 := rfl\n\nend CmVerify.B\n' > "$match/CmVerify/B.lean"
printf 'import CmVerify.A\n\nnamespace CmVerify.A\n\ntheorem covered.stmt : 1 + 1 = 2 := sorry\n\nend CmVerify.A\n' > "$match/Challenge/A.lean"
# compare <説明> <出力に含まれるはずの文字列...>: 小さいプロジェクトで突き合わせを動かし、不合格になって、理由が出ることを確かめる
compare() {
    local what="$1" out code ok=0 want
    shift
    out="$("$root/scripts/lean/gate/compare.sh" "$match" 2>&1)"
    code=$?
    [ "$code" -eq 1 ] || ok=1
    for want in "$@"; do
        grep -qF -- "$want" <<< "$out" || ok=1
    done
    report "${what}（終了コード ${code}）" "$ok"
    if [ "$ok" -ne 0 ]; then
        tail -n 20 <<< "$out"
    fi
}
compare "命題のファイルが取り込まないモジュールの定理を、命題が無いとして不合格にする" '1 個が合わない' 'CmVerify.B.missing: 命題（CmVerify.B.missing.stmt）が無い'
rm -rf "$match/Challenge"
compare "命題のディレクトリが無いときは、不合格にする" '命題のディレクトリ（Challenge/）がありません'

# ---------- LEAN_GATE ----------
echo "LEAN_GATE: 動かせない検査の扱い"
invalid="$(LEAN_GATE=required "$root/scripts/lean/gate/check.sh" 2>&1)"
code=$?
[ "$code" -ne 0 ] && grep -q 'LEAN_GATE の値が正しくありません' <<< "$invalid"
report "auto と require 以外の値を、エラーにする（終了コード ${code}）" $?

# ---------- GATE-05 と GATE-06 ----------
blocker="$(gate_blocker)"
if [ -n "$blocker" ]; then
    if [ "$failed" -ne 0 ]; then
        echo "❌ 失敗するはずの入力の確認: ${failed} 件が期待と違う"
        exit 1
    fi
    echo "✅ 失敗するはずの入力の確認: ${passed} 件が期待どおり（どのOSでも動く分）"
    gate_skip "GATE-05 と GATE-06 の確認" "$blocker"
fi

# project <名前> <証明の側のソース>: 命題が「加算は交換できる」だけの、小さいプロジェクトを作る
project() {
    local dir="$work/$1"
    mkdir -p "$dir"
    cp "$root/lean/lean-toolchain" "$dir/"
    printf 'name = "gate"\nversion = "0.1.0"\ndefaultTargets = ["Solution"]\n\n[[lean_lib]]\nname = "Challenge"\n\n[[lean_lib]]\nname = "Solution"\n' > "$dir/lakefile.toml"
    printf 'theorem comm (a b : Nat) : a + b = b + a := sorry\n' > "$dir/Challenge.lean"
    printf '%s\n' "$2" > "$dir/Solution.lean"
    printf '{\n  "challenge_module": "Challenge",\n  "solution_module": "Solution",\n  "theorem_names": ["comm"],\n  "permitted_axioms": ["propext", "Quot.sound", "Classical.choice"]\n}\n' > "$dir/comparator.json"
    # lake check は、隔離した中からプロジェクトに書けないので、先にビルドして lake-manifest.json を作っておく
    if ! gate_run "$work/$1.build.log" "$dir" lake build Challenge Solution; then
        gate_log "$work/$1.build.log"
        echo "❌ 確認用のプロジェクト（$1）をビルドできない"
        exit 1
    fi
}
project accepted 'theorem comm (a b : Nat) : a + b = b + a := Nat.add_comm a b'
project axiom 'axiom cheat : False
theorem comm (a b : Nat) : a + b = b + a := cheat.elim'
project weakened 'theorem comm (a b : Nat) : a + b = b + a ∨ True := Or.inr trivial'

# expect <説明> <期待する終了コード> <プロジェクト> <コマンド...>: 小さいプロジェクトでコマンドを動かし、終了コードを期待と比べる
expect() {
    local what="$1" want="$2" name="$3"
    shift 3
    # 終了コード 2（検査を始められなかった）は、期待と違う結果として数える（動かせる環境であることは、先に確かめてある）
    gate_run "$work/$name.log" "$work/$name" "$@"
    local code=$?
    [ "$code" -eq "$want" ]
    local ok=$?
    report "${what}（終了コード ${code}）" "$ok"
    if [ "$ok" -ne 0 ]; then
        gate_log "$work/$name.log"
    else
        # 不合格の理由（合格なら、使った公理）を出す
        grep -E '^error: |^Uses axioms:|^Your solution is okay' "$work/$name.log" | cut -c1-200 | sed 's/^/     /' || true
    fi
}
echo "GATE-05: lake check"
expect "正しい証明を、合格にする" 0 accepted lake check
expect "許可していない公理を使った証明を、不合格にする" 1 axiom lake check
echo "GATE-06: lake comparator"
expect "命題どおりの証明を、合格にする" 0 accepted lake comparator
expect "弱めた命題の証明を、不合格にする" 1 weakened lake comparator
expect "許可していない公理を使った証明を、不合格にする" 1 axiom lake comparator

if [ "$failed" -ne 0 ]; then
    echo "❌ 失敗するはずの入力の確認: ${failed} 件が期待と違う"
    exit 1
fi
echo "✅ 失敗するはずの入力の確認: ${passed} 件が期待どおり"
