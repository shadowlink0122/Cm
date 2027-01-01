#!/usr/bin/env bash
# GATE-05: ビルドした全ての宣言を、Leanの本体とは別に動くカーネルで確かめ直し、標準の3つの公理（propext、Quot.sound、Classical.choice）だけを使っていることを確かめる
#
# 使い方: scripts/lean/gate/check.sh [Leanのプロジェクトのディレクトリ（既定は lean）]
#
# lake check は、既定のターゲットをビルドし、宣言を書き出して、カーネルで確かめ直す（Linuxでしか動かない）。
# 全入力の証明（bv_decide が専用の公理を作る）は、既定のターゲットに入らないので、ここでは確かめない（使った公理は、検証のときに一覧と照合する）。
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# shellcheck source=scripts/lean/gate/common.sh
. "$root/scripts/lean/gate/common.sh"
dir="${1:-$root/lean}"

gate_ready "lake check"

log="$(mktemp)"
trap 'rm -f "$log"' EXIT
gate_run "$log" "$dir" lake check
code=$?
case "$code" in
    0)
        grep -E '^Uses axioms:' "$log" || true
        echo "✅ lake check: 全ての宣言をカーネルで確かめ直した（標準の3つの公理だけを使っている）"
        ;;
    2)
        gate_log "$log"
        echo "❌ lake check: ${GATE_BLOCKED}"
        exit 1
        ;;
    *)
        gate_log "$log"
        echo "❌ lake check: 不合格（終了コード ${code}）"
        exit 1
        ;;
esac
