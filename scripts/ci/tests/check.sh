#!/usr/bin/env bash
# テストのジョブの一覧に、list.txt のうちそのOSで動かす全てのテストが、1つずつ入っていることを確かめる（CI/ローカル共用）
#
# 使い方: scripts/ci/tests/check.sh <OS> '<JSON>'（例: ubuntu-24.04 '[{"name": "テスト JIT", "run": ["jit-o0", "jit-o3"]}]'）
#
# 一覧から抜けたテストは、そのOSでは動かないまま、CIの全てのジョブが成功してしまう。
set -euo pipefail

list="$(dirname "${BASH_SOURCE[0]}")/list.txt"
os="${1:?OS（ubuntu-24.04 など）を指定してください}"
jobs="${2:?テストのジョブの一覧（JSON）を指定してください}"

# OSを書き忘れた行のテストは、どのOSでも動かす対象にならないので、ここで見つける
wrong="$(awk '!/^#/ && NF && $2 != "all" && $2 != "ubuntu"' "$list")"
if [ -n "$wrong" ]; then
    echo "::error::${list} に、OSが all でも ubuntu でもない行があります" >&2
    echo "$wrong" >&2
    exit 1
fi
want="$(awk -v os="${os%%-*}" '!/^#/ && NF && ($2 == "all" || $2 == os) { print $1 }' "$list" | sort)"
have="$(jq -r '.[].run[]' <<< "$jobs" | sort)"

if [ "$have" != "$want" ]; then
    echo "::error::${os} のテストのジョブの一覧（ci.yml の tests）が、${list} のテストとそろっていません" >&2
    diff <(echo "$want") <(echo "$have") | sed -n 's/^< /  抜けている: /p; s/^> /  余分か、2回入っている: /p' >&2
    exit 1
fi
echo "$(wc -l <<< "$want" | tr -d ' ') 個のテストが、$(jq length <<< "$jobs") 個のジョブに1つずつ入っている"
jq -r '.[] | "  \(.name): \(.run | join(" "))"' <<< "$jobs"
