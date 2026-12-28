#!/usr/bin/env bash
# GATE-09: 既にある命題（lean/Challenge/）を変えたか消した変更に、人の確認を求める警告を出す
#
# 使い方: scripts/lean/gate/changed.sh <比べる元のコミット> [比べる先のコミット（既定は HEAD）]
#
# - 命題ごとに、注釈を除いた文面を比べる（行を足すだけで前提を足す変更も、命題の変更として見つける）
# - 命題の外の行（variable、open、namespace など）が変わったときも、警告を出す（既にある命題の意味を変えうるため）
# - 命題を足すだけの変更、注釈だけの変更、空白だけの変更では、警告を出さない
# - 警告を出しても、終了コードは0である（命題を変えてよいかどうかは、人が決める）
# - 調べるリポジトリは、GATE_REPO で変えられる（確認用。既定はこのリポジトリ）
set -euo pipefail

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
    echo "使い方: $0 <比べる元のコミット> [比べる先のコミット]" >&2
    exit 2
fi
base="$1"
head="${2:-HEAD}"
repo="${GATE_REPO:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)}"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# normalize: Leanのソースを読み、注釈を除いて、命題（S、名前、文面）と、命題の外の行（O、文面）に分ける
# - 命題の始まる行の番号も出す（L、名前、行の番号。比べるときには使わず、注釈を付ける位置に使う）
# - 文字列の中の `--` と `/-` は、注釈にしない
# - 命題は、行の先頭の `theorem` から、次の字下げしていない行の前まで（空白の並びは1つにまとめる）
# - 名前には、外側の `namespace` を付ける（別の名前空間へ移した命題を、同じ命題として扱わない）
normalize() {
    LC_ALL=C awk '
        function put() {
            if (key != "") print "S\t" key "\t" chunk
            key = ""; chunk = ""
        }
        function scope(   k, out) {
            out = ""
            for (k = 1; k <= depth; k++) if (stack[k] != "") out = out stack[k] "."
            return out
        }
        { text = text $0 "\n" }
        END {
            n = length(text); count = 0; line = ""; nested = 0; instr = 0; inline = 0; i = 1; row = 1; first = 1
            while (i <= n) {
                c = substr(text, i, 1); d = substr(text, i + 1, 1)
                if (c == "\n") row++
                if (c == "\n" && !instr) { lines[++count] = line; rows[count] = first; first = row; line = ""; inline = 0; i++; continue }
                if (inline) { i++; continue }
                if (nested > 0) {
                    if (c == "-" && d == "/") { nested--; i += 2; continue }
                    if (c == "/" && d == "-") { nested++; i += 2; continue }
                    i++; continue
                }
                if (instr) {
                    if (c == "\\") { if (d == "\n") row++; line = line c d; i += 2; continue }
                    if (c == "\"") instr = 0
                    line = line c; i++; continue
                }
                if (c == "-" && d == "-") { inline = 1; i += 2; continue }
                if (c == "/" && d == "-") { nested = 1; i += 2; continue }
                if (c == "\047" && d == "\\" && substr(text, i + 3, 1) == "\047") { line = line substr(text, i, 4); i += 4; continue }
                if (c == "\047" && d != "\n" && substr(text, i + 2, 1) == "\047") { line = line substr(text, i, 3); i += 3; continue }
                if (c == "\"") instr = 1
                line = line c; i++
            }
            lines[++count] = line; rows[count] = first
            depth = 0; key = ""; chunk = ""
            for (j = 1; j <= count; j++) {
                raw = lines[j]
                indented = (raw ~ /^[ \t]/)
                t = raw; gsub(/[ \t\r\n]+/, " ", t); sub(/^ /, "", t); sub(/ $/, "", t)
                if (t == "") continue
                if (!indented && t ~ /^theorem /) {
                    put()
                    split(t, word, " ")
                    key = scope() word[2]; chunk = t
                    print "L\t" key "\t" rows[j]
                    continue
                }
                if (indented && key != "") { chunk = chunk " " t; continue }
                put()
                print "O\t" (indented ? "  " : "") t
                if (!indented) {
                    if (t ~ /^namespace /) { split(t, word, " "); stack[++depth] = word[2] }
                    else if (t ~ /^section( |$)/) { stack[++depth] = "" }
                    else if (t ~ /^end( |$)/ && depth > 0) { depth-- }
                }
            }
            put()
        }
    '
}

# note <ファイル> <行の番号> <説明>: GitHubで注釈を付ける位置を書き留める
note() {
    printf '%s\t%s\t%s\n' "$1" "$2" "$3" >> "$work/notes.txt"
}

# reasons <ファイル>: 既にある命題が変わっていれば、その説明を出す（変わっていなければ、何も出さない）
reasons() {
    local file="$1"
    if ! git -C "$repo" cat-file -e "$base:$file" 2> /dev/null; then
        return 0
    fi
    if ! git -C "$repo" cat-file -e "$head:$file" 2> /dev/null; then
        echo "命題のファイルが消えた"
        return 0
    fi
    git -C "$repo" show "$base:$file" | normalize > "$work/old.txt"
    git -C "$repo" show "$head:$file" | normalize > "$work/new.txt"
    grep '^S' "$work/old.txt" | LC_ALL=C sort > "$work/old.s" || true
    grep '^S' "$work/new.txt" | LC_ALL=C sort > "$work/new.s" || true
    local name before after line
    while IFS=$'\t' read -r _ name before; do
        after="$(awk -F '\t' -v name="$name" '$2 == name { print $3 }' "$work/new.s")"
        if [ -z "$after" ]; then
            echo "命題が消えた（名前か名前空間が変わった場合を含む）: ${name}"
            echo "  元: ${before}" | cut -c1-300
            note "$file" 1 "既にある命題（${name}）が消えています。名前を変えただけかどうかを確かめてください"
        else
            echo "命題が変わった: ${name}"
            echo "  元: ${before}" | cut -c1-300
            echo "  先: ${after}" | cut -c1-300
            line="$(awk -F '\t' -v name="$name" '$1 == "L" && $2 == name { print $3; exit }' "$work/new.txt")"
            note "$file" "${line:-1}" "既にある命題（${name}）が変わっています。命題を弱めていないかを確かめてください"
        fi
    done < <(LC_ALL=C comm -23 "$work/old.s" "$work/new.s")
    grep '^O' "$work/old.txt" | cut -f2- > "$work/old.o" || true
    grep '^O' "$work/new.txt" | cut -f2- > "$work/new.o" || true
    if ! cmp -s "$work/old.o" "$work/new.o"; then
        echo "命題の外の行が変わった（variable、open、namespace などは、既にある命題の意味を変えうる）"
        diff "$work/old.o" "$work/new.o" | grep '^[<>]' | sed -e 's/^</  元:/' -e 's/^>/  先:/' | cut -c1-300 | head -n 20 || true
        note "$file" 1 "命題の外の行が変わっています。既にある命題の意味を変えていないかを確かめてください"
    fi
}

changed=()
details=""
: > "$work/notes.txt"
while IFS= read -r file; do
    [ -n "$file" ] || continue
    reason="$(reasons "$file")"
    if [ -n "$reason" ]; then
        changed+=("$file")
        details="${details}--- ${file}"$'\n'"${reason}"$'\n'
    fi
done < <(git -C "$repo" diff --no-renames --name-only "$base" "$head" -- lean/Challenge)

if [ "${#changed[@]}" -eq 0 ]; then
    echo "✅ 既にある命題（lean/Challenge/）は変わっていない"
    exit 0
fi

message="既にある命題が変わっています。命題を弱めていないかを、人が確かめてください（${#changed[@]} 個のファイル）"
if [ -n "${GITHUB_ACTIONS:-}" ]; then
    echo "::warning title=Leanの命題の変更::${message}"
else
    echo "⚠️  ${message}"
fi
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    { echo "### ⚠️ ${message}"; echo; printf '%s\n' "${changed[@]}" | sed 's/^/- `/; s/$/`/'; } >> "$GITHUB_STEP_SUMMARY"
fi
printf '%s' "$details"
# GitHubでは、変わった命題の始まる行に注釈を付ける（消えた命題と、命題の外の行は、ファイルの先頭に付ける。消えたファイルには付けられない）
if [ -n "${GITHUB_ACTIONS:-}" ]; then
    while IFS=$'\t' read -r file line text; do
        echo "::warning file=${file},line=${line},title=Leanの命題の変更::${text}"
    done < "$work/notes.txt"
fi
