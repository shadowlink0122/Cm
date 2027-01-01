#!/usr/bin/env bash
# GATE-08: 前提の付いた全ての定理に、前提を満たす具体例があることを確かめる
#
# 使い方: scripts/lean/gate/witness.sh
#
# 具体例は、定理の直後に witness で書く（lean/CmVerify/Witness.lean）。
# 前提が互いに矛盾している定理は、どんな結論でも証明できるので、前提を同時に満たす値があることを確かめる（どのOSでも動く）。
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
cd "$root/lean" || exit 1

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

printf 'import CmVerify\n#witness_check CmVerify\n' > "$work/Check.lean"
if ! lake env lean "$work/Check.lean"; then
    echo "❌ 前提の付いた定理に、前提を満たす具体例の無いものがあります"
    exit 1
fi
