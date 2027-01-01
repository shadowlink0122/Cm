#!/usr/bin/env bash
# Leanのビルドの結果のうち、検証の実行（make verify-native-run、make verify-bnf-programs、make verify-bnf-output）に要るファイルを1つにまとめる（CI/ローカル共用）
#
# 使い方: scripts/ci/lean/pack.sh <出力する .tar.gz>
#
# まとめるのは、cmverify と cmbnf の実行ファイルと、証明の定理のファイルが取り込むモジュールの .olean である。
# 検証項目のモジュール（Items）は、定理のファイルが取り込まず、ビルドの結果の大半を占めるので除く。
# アーティファクトは実行の権限を残さないので、tar にまとめて渡す。
set -euo pipefail

if [ $# -ne 1 ]; then
    echo "使い方: $0 <出力する .tar.gz>" >&2
    exit 2
fi
out="$1"
build="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)/lean/.lake/build"

if [ ! -x "$build/bin/cmverify" ] || [ ! -d "$build/lib/lean/CmVerify" ]; then
    echo "::error::Leanのビルドの結果がありません。先に make verify-proofs を実行してください" >&2
    exit 1
fi
if [ ! -x "$build/bin/cmbnf" ]; then
    echo "::error::cmbnf がありません。先に make verify-bnf を実行してください" >&2
    exit 1
fi

list="$(mktemp)"
trap 'rm -f "$list"' EXIT
(
    cd "$build"
    echo bin/cmverify
    echo bin/cmbnf
    find lib/lean/CmVerify -path lib/lean/CmVerify/Items -prune -o -type f -name '*.olean' -print | LC_ALL=C sort
) >"$list"

tar -czf "$out" -C "$build" -T "$list"
echo "まとめた: ${out}（$(wc -l <"$list" | tr -d ' ') 個のファイル、$(du -h "$out" | cut -f1 | tr -d ' ')）"
