#!/usr/bin/env bash
# GATE-09: 既にある命題（lean/Challenge/）を書き換えたか消した変更に、人の確認を求める警告を出す
#
# 使い方: scripts/lean/gate/changed.sh <比べる元のコミット> [比べる先のコミット（既定は HEAD）]
#
# - 命題を足すだけの変更では、警告を出さない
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

# 行が消えたファイル（命題の書き換えと削除）を数える。ファイル名の変更は、削除と追加として扱う
files="$(git -C "$repo" diff --no-renames --numstat "$base" "$head" -- lean/Challenge | awk '$2 != "0" { print $3 }')"
if [ -z "$files" ]; then
    echo "✅ 既にある命題（lean/Challenge/）は変わっていない"
    exit 0
fi

count="$(echo "$files" | wc -l | tr -d ' ')"
message="既にある命題が変わっています。命題を弱めていないかを、人が確かめてください（${count} 個のファイル）"
if [ -n "${GITHUB_ACTIONS:-}" ]; then
    echo "::warning title=Leanの命題の変更::${message}"
else
    echo "⚠️  ${message}"
fi
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    { echo "### ⚠️ ${message}"; echo; echo "$files" | sed 's/^/- `/; s/$/`/'; } >> "$GITHUB_STEP_SUMMARY"
fi
# 変わる前の行（消えた行）を、ファイルごとに出す
for file in $files; do
    echo "--- ${file}"
    patch="$(git -C "$repo" diff --no-renames --unified=0 "$base" "$head" -- "$file")"
    grep '^-[^-]' <<< "$patch" | cut -c1-300 | head -n 20 || true
    # GitHubでは、変わった行に注釈を付ける（消えたファイルには付けられない）
    line="$(grep -m 1 '^@@' <<< "$patch" | sed -E 's/^@@ -[0-9,]+ \+([0-9]+).*/\1/' || true)"
    if [ -n "${GITHUB_ACTIONS:-}" ] && [ -n "$line" ] && [ "$line" != 0 ]; then
        echo "::warning file=${file},line=${line},title=Leanの命題の変更::既にある命題が変わっています。命題を弱めていないかを確かめてください"
    fi
done
