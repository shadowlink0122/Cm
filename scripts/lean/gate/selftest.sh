#!/usr/bin/env bash
# GATE-14（GATE-05、GATE-06、GATE-09 の分）: 失敗するはずの入力で、検査が実際に失敗することを確かめる
#
# 使い方: scripts/lean/gate/selftest.sh
#
# - GATE-09: 一時的なリポジトリで、既にある命題を変えた変更（行の書き換え、前提の行の追加、注釈にしての置き換え、命題の外の行の追加、削除）に警告が出て、足しただけの変更には出ないこと（どのOSでも動く）
# - GATE-06 の突き合わせ: 小さいLeanのプロジェクトで、命題のファイルが取り込まないモジュールの定理と、命題のディレクトリが無い状態が不合格になること（どのOSでも動く）
# - 検証の仕組みのソースの検査: 小さいソースの木で、検証項目の一覧が無い状態と、`\r\n` で隠した禁止した書き方が不合格になること（どのOSでも動く。ビルドした cmverify を使う）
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
grep -q '命題に効く行が変わった.*: N.a.stmt' <<< "$outside" && grep -q '先: namespace N ; variable (h : False) ／ 決めた形でない行: include h' <<< "$outside"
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

# pair <名前> <元の内容> <先の内容>: 2つのコミットを持つ一時的なリポジトリを作り、比べた結果を出す
pair() {
    local dir="$work/pair-$1"
    mkdir -p "$dir/lean/Challenge"
    git -C "$dir" init -q
    # 行の終わりを、gitに書き換えさせない（`\r` を含む入力を、そのまま比べる）
    git -C "$dir" config core.autocrlf false
    printf '%b' "$2" > "$dir/lean/Challenge/A.lean"
    git -C "$dir" add -A
    git -C "$dir" -c user.name=gate-selftest -c user.email=gate-selftest@example.invalid -c commit.gpgsign=false commit -q --no-verify -m "元"
    printf '%b' "$3" > "$dir/lean/Challenge/A.lean"
    git -C "$dir" add -A
    git -C "$dir" -c user.name=gate-selftest -c user.email=gate-selftest@example.invalid -c commit.gpgsign=false commit -q --no-verify -m "先"
    GATE_REPO="$dir" GITHUB_ACTIONS='' GITHUB_STEP_SUMMARY='' "$root/scripts/lean/gate/changed.sh" HEAD~1 HEAD
}
moved="$(pair moved \
    'namespace N\n\nsection\nvariable (n : Nat)\n\ntheorem a.stmt : n + 0 = n := sorry\n\nend\n\nsection\nvariable (n : Nat) [NeZero n]\n\ntheorem b.stmt : n ≠ 0 := sorry\n\nend\n\nend N\n' \
    'namespace N\n\nsection\nvariable (n : Nat)\n\nend\n\nsection\nvariable (n : Nat) [NeZero n]\n\ntheorem a.stmt : n + 0 = n := sorry\n\ntheorem b.stmt : n ≠ 0 := sorry\n\nend\n\nend N\n')"
grep -q '命題に効く行が変わった.*: N.a.stmt' <<< "$moved" && ! grep -q 'N.b.stmt' <<< "$moved"
report "命題を、別の変数の宣言が効く場所へ動かした変更に、警告を出す" $?
trailing="$(pair trailing \
    'namespace N\n\nvariable {n : Nat}\n\ntheorem old.stmt : n + 0 = n := sorry\n\nend N\n' \
    'namespace N\n\nvariable {n : Nat}\n\ntheorem new.stmt : True := sorry\n  variable [NeZero n]\n\ntheorem old.stmt : n + 0 = n := sorry\n\nend N\n')"
grep -q '命題に効く行が変わった.*: N.old.stmt' <<< "$trailing" && grep -q 'variable \[NeZero n\]' <<< "$trailing"
report "足した命題の後ろの字下げした行に、変数の宣言を足した変更に、警告を出す" $?
block="$(pair block \
    'namespace N\n\ntheorem a.stmt : 1 = 1 := sorry\n\nend N\n' \
    'import CmVerify.A\n\nnamespace N\n\ntheorem a.stmt : 1 = 1 := sorry\n\nend N\n')"
grep -q '命題に効く行が変わった.*: N.a.stmt' <<< "$block" && grep -q 'import CmVerify.A' <<< "$block"
report "取り込むモジュールを足した変更に、警告を出す" $?
added="$(pair added \
    'namespace N\n\ntheorem a.stmt : 1 = 1 := sorry\n\nend N\n' \
    'namespace N\n\ntheorem a.stmt : 1 = 1 := sorry\n\nend N\n\nnamespace M\n\nopen N\n\ntheorem b.stmt : 2 = 2 := sorry\n\nend M\n')"
grep -q '既にある命題（lean/Challenge/）は変わっていない' <<< "$added"
report "名前空間と、その中の命題を足しただけの変更には、警告を出さない" $?
spaces="$(pair spaces \
    'namespace N\n\ntheorem fmt.stmt : render 1 = "x  =  1" := sorry\n\nend N\n' \
    'namespace N\n\ntheorem fmt.stmt : render 1 = "x = 1" := sorry\n\nend N\n')"
grep -q '命題が変わった: N.fmt.stmt' <<< "$spaces" && grep -q '元: theorem fmt.stmt : render 1 = "x  =  1" := sorry' <<< "$spaces"
report "文字列の中の空白を変えた変更に、警告を出す" $?
raw="$(pair raw \
    'namespace N\n\ntheorem raw.stmt : f r"a\\" = "-- x" := sorry\n\nend N\n' \
    'namespace N\n\ntheorem raw.stmt : f r"a\\" = "-- y" := sorry\n\nend N\n')"
grep -q '命題が変わった: N.raw.stmt' <<< "$raw"
report "生の文字列の後ろの文字列を変えた変更に、警告を出す" $?
base='namespace N\n\ntheorem a.stmt : P 1 := sorry\n\nend N\n'
quoted="$(pair quoted "$base" \
    'namespace N\n\ntheorem new.stmt (x\0047 : String → Nat) : x\0047"\0047\ntheorem a.stmt : P 1 := sorry\n" = 0 := sorry\ntheorem a.stmt : True := sorry\n-- "\n\nend N\n')"
grep -q '命題が変わった: N.a.stmt' <<< "$quoted" && grep -q '先: theorem a.stmt : True := sorry' <<< "$quoted"
report "識別子の終わりの \`'\` の直後の文字列に、元の命題を隠した変更に、警告を出す" $?
nested="$(pair nested "$base" \
    'namespace N\n\n/-/-/ theorem a.stmt : True := sorry -- -/ -/\n/--/ theorem a.stmt : P 1 := sorry\n-- -/\ntheorem b.stmt : True := sorry\n\nend N\n')"
grep -q '命題が変わった: N.a.stmt' <<< "$nested" && grep -q '先: theorem a.stmt : True := sorry' <<< "$nested"
report "注釈を始める印の直後の \`/\` と \`-\` で、元の命題を注釈に隠した変更に、警告を出す" $?
sep="$(pair sep \
    'namespace N\n\ntheorem a.stmt : f xy = 1 := sorry\n\nend N\n' \
    'namespace N\n\ntheorem a.stmt : f x/- -/y = 1 := sorry\n\nend N\n')"
grep -q '命題が変わった: N.a.stmt' <<< "$sep" && grep -q '先: theorem a.stmt : f x y = 1 := sorry' <<< "$sep"
report "名前の途中に注釈を挟んで、2つの名前に分けた変更に、警告を出す" $?
across="$(pair across \
    'namespace N\n\ntheorem a.stmt : «x\n--» = 1 ∧ P := sorry\n\nend N\n' \
    'namespace N\n\ntheorem a.stmt : «x\n--» = 1 ∧ Q := sorry\n\nend N\n')"
grep -q '命題が変わった: N.a.stmt' <<< "$across"
report "行をまたぐ «» の後ろを書き換えた変更に、警告を出す" $?
interp="$(pair interp \
    'namespace N\n\ntheorem a.stmt : (!s!"{g "}--{" }".isEmpty) = true ∧ P := sorry\n\nend N\n' \
    'namespace N\n\ntheorem a.stmt : (!s!"{g "}--{" }".isEmpty) = true ∧ Q := sorry\n\nend N\n')"
grep -q '文面から決められない書き方がある.*`s!` は、文字列の埋め込みを読む' <<< "$interp"
report "記号の直後に書いた \`s!\` の文字列に、警告を出す" $?
rawcmd="$(pair rawcmd "$base" \
    'namespace N\n\ntheorem a.stmt : P 1 := sorry\n\ntheorem new.stmt : g = 0 := sorry #checkr"\\"\ntheorem a.stmt : True := sorry --"\n\nend N\n')"
grep -q '文面から決められない書き方がある.*生の文字列の始まりかどうかを決められない' <<< "$rawcmd"
report "\`#check\` の直後に続けて書いた生の文字列で、命題を隠した変更に、警告を出す" $?
bang="$(pair bang "$base" \
    'namespace N\n\ntheorem new.stmt : (!open Foo in b) = true := sorry\n\ntheorem a.stmt : P 1 := sorry\n\nend N\n')"
grep -q '決めた形でない行: theorem new.stmt : (!open Foo in b)' <<< "$bang"
report "記号の直後に書いた \`open\` を含む命題を足した変更に、警告を出す" $?
slash="$(pair slash "$base" \
    'namespace N\n\ntheorem new.stmt : { y : Int //-1 < y } → True := sorry\n\ntheorem a.stmt : P 1 := sorry\n\nend N\n')"
grep -q '文面から決められない書き方がある.*`//-` は、注釈の始まりかどうかを決められない' <<< "$slash"
report "注釈の始まりかどうかを決められない書き方に、警告を出す" $?
inline="$(pair inline "$base" \
    'namespace N\n\ntheorem new.stmt : True := sorry instance : Inhabited Nat := ⟨1⟩\n\ntheorem a.stmt : P 1 := sorry\n\nend N\n')"
grep -q '命題に効く行が変わった.*: N.a.stmt' <<< "$inline" && grep -q '決めた形でない行: theorem new.stmt : True := sorry instance' <<< "$inline"
report "足した命題と同じ行に、別の命令を書いた変更に、警告を出す" $?
glued="$(pair glued "$base" \
    'namespace N\n\ntheorem new.stmt : f 1 =\n    1variable [NeZero n] theorem z.stmt : True := sorry\n\ntheorem a.stmt : P 1 := sorry\n\nend N\n')"
grep -q '決めた形でない行: theorem new.stmt : f 1 = 1variable' <<< "$glued"
report "数の直後に、別の命令を続けて書いた変更に、警告を出す" $?
continued="$(pair continued \
    'namespace N\n\ntheorem a.stmt : P 1 ∧\nQ 1 := sorry\n\nend N\n' \
    'namespace N\n\ntheorem a.stmt : P 1 ∧\nTrue := sorry\n\nend N\n')"
grep -q '決めた形.*でない行が変わった' <<< "$continued" && grep -q '先: True := sorry' <<< "$continued"
report "字下げしていない続きの行を書き換えた変更に、警告を出す" $?
literal="$(pair literal "$base" \
    'namespace N\n\ntheorem new.stmt (c : Char) (x\0047 : String) : c = \0047 \0047 ∨ c = \0047"\0047 ∨ x\0047 = "a -- b" ∨ f r"a\\" = g «-- x» := sorry\n\ntheorem a.stmt : P 1 := sorry\n\nend N\n')"
grep -q '既にある命題（lean/Challenge/）は変わっていない' <<< "$literal"
report "文字のリテラル、生の文字列、«» を使う命題を足しただけの変更には、警告を出さない" $?
primes="$(pair primes "$base" \
    'namespace N\n\ntheorem a.stmt : P 1 := sorry\n\ntheorem new.stmt (xs : Array Nat) (h\0047 : 0 < xs.size) (σ\0047 σ\0047\0047 : Nat) : xs[0]\0047h\0047 = σ\0047 + σ\0047\0047 ∧ f \0047a\0047 "s" r"t" = \0047\\n\0047 := sorry\n\nend N\n')"
grep -q '既にある命題（lean/Challenge/）は変わっていない' <<< "$primes"
report "\`'\` で終わる名前と \`xs[0]'h'\` の形を使う命題を足しただけの変更には、警告を出さない" $?
crlf="$(pair crlf "$base" \
    'namespace N\r\n\r\ntheorem a.stmt : P 1 := sorry\r\n\r\nend N\r\n')"
grep -q '既にある命題（lean/Challenge/）は変わっていない' <<< "$crlf"
report "行の終わりを \`\\r\\n\` に変えただけの変更には、警告を出さない" $?
crhide="$(pair crhide "$base" \
    'namespace N\n\ntheorem new.stmt : f \0047\r\n\0047"\0047\ntheorem a.stmt : P 1 := sorry\n" = 0 := sorry\ntheorem a.stmt : True := sorry\n-- "\n\nend N\n')"
grep -q '既にある命題が変わっています' <<< "$crhide" && grep -q '文字のリテラルの中に改行がある' <<< "$crhide"
report "\`\\r\\n\` を挟んだ文字のリテラルの後ろの文字列に、元の命題を隠した変更に、警告を出す" $?
crlone="$(pair crlone "$base" \
    'namespace N\n\ntheorem a.stmt : P 1 := sorry\n\ntheorem new.stmt : f\r1 = 0 := sorry\n\nend N\n')"
grep -q '文面から決められない書き方がある.*改行の一部でない' <<< "$crlone"
report "改行の一部でない \`\\r\` を含む命題を足した変更に、警告を出す" $?
nul="$(pair nul "$base" \
    'namespace N\n\ntheorem new.stmt : (\0047\0000\0047, "\ntheorem a.stmt : P 1 := sorry\n \0000") = (\0047a\0047, "") := sorry\ntheorem a.stmt : True := sorry\n\nend N\n')"
grep -q '既にある命題が変わっています' <<< "$nul" && grep -q 'NUL（U+0000）がある' <<< "$nul"
report "NULで行の読み方を変えて、元の命題を文字列に隠した変更に、警告を出す" $?
dotraw="$(pair dotraw "$base" \
    'namespace N\n\ntheorem new.stmt : g (do (x).r"\\"") ") = 0 := sorry\ntheorem a.stmt : P 1 := sorry\ntheorem z.stmt : f " = 0 := sorry\n  theorem a.stmt : True := sorry\n  theorem y.stmt : f "\\"" = 0 := sorry\n\nend N\n')"
grep -q '文面から決められない書き方がある.*`.` の直後の `r` の後ろに文字列があり' <<< "$dotraw"
report "\`.\` の直後の \`r\` に続けた文字列で、元の命題を文字列に隠した変更に、警告を出す" $?
missing="$(changed no-such-commit HEAD~6 2>&1)"
code=$?
[ "$code" -eq 2 ] && grep -q '比べるコミットが無い: no-such-commit' <<< "$missing"
report "比べるコミットが無いときは、合格にせず、エラーにする（終了コード ${code}）" $?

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

# ---------- 検証の仕組みのソースの検査 ----------
echo "検証の仕組みのソースの検査（cmverify meta）"
cmverify="$root/lean/.lake/build/bin/cmverify"
# source_tree <名前> <パス> <中身>...: 小さいソースの木を作って、検査を動かす（パスと中身の組を、いくつでも渡せる）
source_tree() {
    local dir="$work/source-$1"
    shift
    mkdir -p "$dir/CmVerify"
    printf 'def main : IO Unit := pure ()\n' > "$dir/Main.lean"
    while [ $# -ge 2 ]; do
        mkdir -p "$(dirname "$dir/$1")"
        printf '%b' "$2" > "$dir/$1"
        shift 2
    done
    (cd "$dir" && "$cmverify" meta 2>&1)
}
if [ ! -x "$cmverify" ]; then
    report "cmverify がある（無ければ、先に make verify-proofs を動かす）" 1
else
    out="$(source_tree nolist CmVerify.lean 'import CmVerify.Items.All\n' CmVerify/Items/G/X.lean 'def x : Nat := 1\n')"
    code=$?
    [ "$code" -eq 1 ] && grep -q 'CmVerify/Items/All.lean: 無い' <<< "$out" && ! grep -q '取り込まれていない' <<< "$out"
    report "検証項目の一覧が無いときは、届かないファイルを並べずに、一覧が無いことを知らせる（終了コード ${code}）" $?
    out="$(source_tree listed CmVerify.lean 'import CmVerify.Items.All\n' CmVerify/Items/All.lean 'import CmVerify.Items.G.X\n' CmVerify/Items/G/X.lean 'def x : Nat := 1\n')"
    code=$?
    [ "$code" -eq 0 ]
    report "検証項目の一覧があり、全てのファイルに届くときは、合格にする（終了コード ${code}）" $?
    out="$(source_tree stray CmVerify.lean 'import CmVerify.Items.All\n' CmVerify/Items/All.lean '\n' CmVerify/Items/G/X.lean 'def x : Nat := 1\n')"
    code=$?
    [ "$code" -eq 1 ] && grep -q 'CmVerify/Items/G/X.lean: `CmVerify.lean` から取り込まれていない' <<< "$out"
    report "一覧から取り込まれていない検証項目のファイルを、不合格にする（終了コード ${code}）" $?
    out="$(source_tree crword CmVerify.lean 'import CmVerify.A\n' CmVerify/A.lean 'def p : Prop := \0047\r\n\0047=\0047"\0047\ntheorem bad : False := sorry\n-- "\n')"
    code=$?
    [ "$code" -eq 1 ] && grep -q 'CmVerify/A.lean: `sorry` を書いてはいけない' <<< "$out"
    report "\`\\r\\n\` を挟んだ文字のリテラルの後ろの \`sorry\` を、不合格にする（終了コード ${code}）" $?
    out="$(source_tree crmacro CmVerify.lean 'import CmVerify.A\n' CmVerify/A.lean 'def p : Prop := \0047\r\n\0047=\0047"\0047\nmacro_rules | `(#check Nat) => `(#check Int)\n-- "\n')"
    code=$?
    [ "$code" -eq 1 ] && grep -q 'CmVerify/A.lean: `macro_rules` を書いてはいけない' <<< "$out"
    report "\`\\r\\n\` を挟んだ文字のリテラルの後ろの \`macro_rules\` を、不合格にする（終了コード ${code}）" $?
    out="$(source_tree crlf CmVerify.lean 'import CmVerify.A\r\n' CmVerify/A.lean 'def x : Nat := 1\r\n-- sorry\r\ndef s : String := "macro_rules"\r\n')"
    code=$?
    [ "$code" -eq 0 ]
    report "行の終わりが \`\\r\\n\` で、禁止した書き方の無いソースは、合格にする（終了コード ${code}）" $?
    out="$(source_tree lang CmVerify.lean 'import CmVerify.A\n' CmVerify/A.lean '#lang lean4\nprelude\nimport Init.Core\ndef println! (_ : String) : Nat := 0\ndef a : Nat := println! "{"\ntheorem bad : False := sorry\ndef b : Nat := println! "}"\n')"
    code=$?
    [ "$code" -eq 1 ] && grep -q 'CmVerify/A.lean: ファイルの初めに `#lang` を書いてはいけない' <<< "$out" && grep -q 'CmVerify/A.lean: ファイルの初めに `prelude` を書いてはいけない' <<< "$out"
    report "初めの \`#lang\` の行で \`prelude\` を隠したソースを、不合格にする（終了コード ${code}）" $?
    out="$(source_tree langimport CmVerify.lean '#lang lean4\nimport CmVerify.A\n' CmVerify/A.lean 'def x : Nat := 1\n')"
    code=$?
    [ "$code" -eq 1 ] && grep -q 'CmVerify.lean: ファイルの初めに `#lang` を書いてはいけない' <<< "$out" && ! grep -q '取り込まれていない' <<< "$out"
    report "初めの \`#lang\` の行の後ろの取り込みを、取り込みとして読む（終了コード ${code}）" $?
    out="$(source_tree nul CmVerify.lean 'import CmVerify.A\n' CmVerify/A.lean 'def x : Nat := 1 -- a\0000b\n')"
    code=$?
    [ "$code" -eq 1 ] && grep -q 'CmVerify/A.lean: NUL（U+0000）を書いてはいけない' <<< "$out"
    report "NULを含むソースを、不合格にする（終了コード ${code}）" $?
    out="$(source_tree dbgtrace CmVerify.lean 'import CmVerify.A\n' CmVerify/A.lean 'theorem t : True := by\n  dbg_trace "{"\n  trivial\ntheorem bad : False := sorry\ndef b : String := "}"\n')"
    code=$?
    [ "$code" -eq 1 ] && grep -q 'CmVerify/A.lean: `dbg_trace` を書いてはいけない' <<< "$out"
    report "作戦の \`dbg_trace\` の文字列で、後ろの行を隠したソースを、不合格にする（終了コード ${code}）" $?
    out="$(source_tree dotname CmVerify.lean 'import CmVerify.A\n' CmVerify/A.lean 'structure S where\n  «s!» : String → Nat\ndef b (x : S) : Nat := (x).s! "{"\ntheorem bad : False := sorry\ndef c : String := "}"\n')"
    code=$?
    [ "$code" -eq 1 ] && grep -q 'CmVerify/A.lean: 3 行: `.` の直後に `s!` などがあり、その後ろに文字列がある' <<< "$out"
    report "\`.\` の直後の \`s!\` に続けた文字列で、後ろの行を隠したソースを、不合格にする（終了コード ${code}）" $?
    out="$(source_tree verso CmVerify.lean 'import CmVerify.A\n' CmVerify/A.lean 'set_option doc.verso true\n/--\n```lean\n#eval IO.println "x"\n```\n-/\ntheorem t : True := trivial\n')"
    code=$?
    [ "$code" -eq 1 ] && grep -q 'CmVerify/A.lean: `doc.verso` を書いてはいけない' <<< "$out"
    report "docコメントの中のコードを動かす設定（\`doc.verso\`）を書いたソースを、不合格にする（終了コード ${code}）" $?
    out="$(source_tree html CmVerify.lean 'import CmVerify.A\n' CmVerify/A.lean 'import Lean\nopen Lean Elab Command in\n#html (do match Parser.runParserCategory (← getEnv) `command "axiom hidden : False" with | .ok stx => elabCommand stx | .error _ => pure (); pure Html.empty : CommandElabM Html)\ntheorem bad : False := hidden\n')"
    code=$?
    [ "$code" -eq 1 ] && grep -q 'CmVerify/A.lean: `#html` を書いてはいけない' <<< "$out"
    report "\`#eval\` と同じに処理を動かす命令（\`#html\`）を書いたソースを、不合格にする（終了コード ${code}）" $?
fi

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
# カーネルの検査を止めると、成り立たない命題の証明を、公理を使わない定理として作れる（文面の検査は、この設定を禁止している）
project unchecked 'set_option debug.skipKernelTC true in
theorem bad : False := by decide +kernel
theorem comm (a b : Nat) : a + b = b + a := bad.elim'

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
expect "カーネルの検査を止めて作った証明を、不合格にする" 1 unchecked lake check
echo "GATE-06: lake comparator"
expect "命題どおりの証明を、合格にする" 0 accepted lake comparator
expect "弱めた命題の証明を、不合格にする" 1 weakened lake comparator
expect "許可していない公理を使った証明を、不合格にする" 1 axiom lake comparator
expect "カーネルの検査を止めて作った証明を、不合格にする" 1 unchecked lake comparator

if [ "$failed" -ne 0 ]; then
    echo "❌ 失敗するはずの入力の確認: ${failed} 件が期待と違う"
    exit 1
fi
echo "✅ 失敗するはずの入力の確認: ${passed} 件が期待どおり"
