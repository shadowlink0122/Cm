#!/usr/bin/env bash
# GATE-06: 証明した定理の命題が、lean/Challenge/ に書いた命題と同じであることを確かめる
#
# 使い方: scripts/lean/gate/compare.sh [Leanのプロジェクトのディレクトリ（既定は lean）]
#
# 1. 命題のモジュールの一覧（lean/Challenge.lean）を作る（gitでは管理しない）
# 2. 定理と命題を突き合わせる（命題の無い定理、定理の無い命題、型の違う命題を、どのOSでも見つける）
# 3. 照合の設定（lean/comparator.json）を作り、lake comparator で照合する（Linuxでしか動かない）
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
# shellcheck source=scripts/lean/gate/common.sh
. "$root/scripts/lean/gate/common.sh"
cd "${1:-$root/lean}" || exit 1

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# 1. 命題のモジュールの一覧（内容が変わらなければ書き直さない）
if [ ! -d Challenge ]; then
    echo "❌ 命題のディレクトリ（Challenge/）がありません"
    exit 1
fi
{
    echo "-- scripts/lean/gate/compare.sh が作ったファイル（手で直さない。gitでは管理しない）"
    find Challenge -name '*.lean' | LC_ALL=C sort | sed -e 's/\.lean$//' -e 's#/#.#g' -e 's/^/import /'
} > "$work/Challenge.lean"
if [ ! -f Challenge.lean ] || ! cmp -s "$work/Challenge.lean" Challenge.lean; then
    cp "$work/Challenge.lean" Challenge.lean
fi

# 2. 定理と命題の突き合わせ（CmVerify の全体を取り込み、命題のファイルの無いモジュールの定理も対象にする）
if ! lake build CmVerify Solution Solution.Test Challenge > "$work/build.log" 2>&1; then
    gate_log "$work/build.log"
    echo "❌ 命題のモジュール（Challenge）か、証明のモジュール（Solution）をビルドできません"
    exit 1
fi
printf 'import CmVerify\nimport Challenge\nimport Solution.Restate\n#stmt_check "%s"\n' "$work/comparator.json" > "$work/Check.lean"
if ! lake env lean "$work/Check.lean"; then
    echo "❌ 命題（lean/Challenge/）と、証明した定理が合いません"
    exit 1
fi
if ! cmp -s "$work/comparator.json" comparator.json; then
    cp "$work/comparator.json" comparator.json
fi

# 3. lake comparator による照合
gate_ready "lake comparator"
gate_run "$work/comparator.log" . lake comparator
code=$?
case "$code" in
    0)
        echo "✅ lake comparator: 証明した定理の命題は、lean/Challenge/ の命題と同じである"
        ;;
    2)
        gate_log "$work/comparator.log"
        echo "❌ lake comparator: ${GATE_BLOCKED}"
        exit 1
        ;;
    *)
        gate_log "$work/comparator.log"
        echo "❌ lake comparator: 不合格（終了コード ${code}）"
        exit 1
        ;;
esac
