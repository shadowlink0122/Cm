#!/usr/bin/env bash
# platform.yml の lean-verify の shard が、1 から組の数（shards）まで順にそろっていることを確かめる（CI/ローカル共用）
#
# 使い方: scripts/ci/lean/shards.sh [ワークフローのファイル]
#
# shard の並びが組の数に足りないと、残りの組の項目を検証するジョブが無いまま、CIの全てのジョブが成功してしまう。
set -euo pipefail

workflow="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)/.github/workflows/platform.yml}"
shard="$(sed -n 's/^ *shard: *\[\([^]]*\)\].*/\1/p' "$workflow" | tr -d ' ')"
count="$(sed -n 's/^ *shards: *\[\([^]]*\)\].*/\1/p' "$workflow" | tr -d ' ')"

if ! [[ "$count" =~ ^[1-9][0-9]*$ ]]; then
    echo "::error::${workflow} から、組の数（shards: [数]）を1つだけ読み取れません: ${count}" >&2
    exit 1
fi
expected="$(seq 1 "$count" | paste -sd, -)"
if [ "$shard" != "$expected" ]; then
    echo "::error::${workflow} の shard の並びが、1 から組の数（${count}）までそろっていません: [${shard}]（正しい並び: [${expected}]）" >&2
    exit 1
fi
echo "組の並びは、1 から ${count} までそろっている"
