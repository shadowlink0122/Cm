#!/usr/bin/env bash
# GATE-05 の公理の検査（どのOSでも動く分）: ビルドした全ての宣言が、標準の3つの公理だけを使い、実装を差し替えていないことを確かめる
#
# 使い方: scripts/lean/gate/axioms.sh
#
# `sorry` と書かなくても、公理に頼る証明は書ける（`sorryAx` を直接書く、`stop` で証明を打ち切る、命令で公理を宣言する、など）。
# Linuxでは lake check（check.sh）も同じことを確かめるが、この検査はどのOSでも動く（lean/CmVerify/Axioms.lean）。
# 動かすときの実装を、証明に使う定義と別のものにする宣言（extern、implemented_by、unsafe）も、ここで見つける。
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
cd "$root/lean" || exit 1

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

printf 'import CmVerify\n#axiom_check\n' > "$work/Check.lean"
if ! lake env lean "$work/Check.lean"; then
    echo "❌ 標準の3つの公理以外を使う宣言か、実装を差し替えた宣言があります"
    exit 1
fi
