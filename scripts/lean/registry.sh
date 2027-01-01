#!/usr/bin/env bash
# 検証項目のモジュールの一覧（lean/CmVerify/Items/All.lean）を作る
#
# lean/CmVerify/Items/<グループ>/<項目>.lean を全て取り込み、それぞれの `item` を並べる。
# 項目を足すPRどうしが同じファイルを変えずに済むように、一覧はgitで管理せず、ビルドの前に毎回作る。
# 内容が変わらなければ書き直さない（Leanの再ビルドを避けるため）。
set -euo pipefail

root="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$root/lean"

out="CmVerify/Items/All.lean"
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

modules="$(find CmVerify/Items -mindepth 2 -maxdepth 2 -name '*.lean' | LC_ALL=C sort | sed -e 's/\.lean$//' -e 's#/#.#g')"

{
    echo "-- scripts/lean/registry.sh が作ったファイル（手で直さない。gitでは管理しない）"
    for m in $modules; do
        echo "import $m"
    done
    echo ""
    echo "namespace CmVerify.Items"
    echo ""
    echo "/-- 実装した全ての検証項目 -/"
    echo "def all : List Item := ["
    first=1
    for m in $modules; do
        if [ "$first" = 1 ]; then
            first=0
        else
            echo ","
        fi
        printf '  %s.item' "${m#CmVerify.Items.}"
    done
    echo ""
    echo "]"
    echo ""
    echo "end CmVerify.Items"
} > "$tmp"

if [ ! -f "$out" ] || ! cmp -s "$tmp" "$out"; then
    cp "$tmp" "$out"
    echo "検証項目の一覧を作った: lean/$out"
fi
