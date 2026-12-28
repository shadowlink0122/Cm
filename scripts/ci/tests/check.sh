#!/usr/bin/env bash
# テストのジョブの一覧に、list.txt の全てのテストが1つずつ入っていることを確かめる（CI/ローカル共用）
#
# 使い方: scripts/ci/tests/check.sh '<JSON>'（例: '[{"name": "テスト JIT", "run": ["jit-o0", "jit-o3"]}]'）
#
# 一覧から抜けたテストは、そのOSでは動かないまま、CIの全てのジョブが成功してしまう。
set -euo pipefail

list="$(dirname "${BASH_SOURCE[0]}")/list.txt"
jobs="${1:?テストのジョブの一覧（JSON）を指定してください}"
want="$(awk '!/^#/ && NF { print $1 }' "$list" | sort)"
have="$(jq -r '.[].run[]' <<< "$jobs" | sort)"

if [ "$have" != "$want" ]; then
    echo "::error::テストのジョブの一覧（ci.yml の tests）が、${list} のテストとそろっていません" >&2
    diff <(echo "$want") <(echo "$have") | sed -n 's/^< /  抜けている: /p; s/^> /  余分か、2回入っている: /p' >&2
    exit 1
fi
echo "$(wc -l <<< "$want" | tr -d ' ') 個のテストが、$(jq length <<< "$jobs") 個のジョブに1つずつ入っている"
jq -r '.[] | "  \(.name): \(.run | join(" "))"' <<< "$jobs"
