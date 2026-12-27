#!/usr/bin/env bash
# scripts/ci/lean/pack.sh でまとめたファイルを、Leanのビルドの場所に広げる（CI/ローカル共用）
#
# 使い方: scripts/ci/lean/unpack.sh <まとめた .tar.gz>
#
# 検証: 広げた後に cmverify を実行できる形で置けていなければ失敗する。
set -euo pipefail

if [ $# -ne 1 ]; then
    echo "使い方: $0 <まとめた .tar.gz>" >&2
    exit 2
fi
build="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)/lean/.lake/build"

mkdir -p "$build"
tar -xzf "$1" -C "$build"
if [ ! -x "$build/bin/cmverify" ]; then
    echo "::error::$1 に、実行できる cmverify がありません" >&2
    exit 1
fi
echo "広げた: ${build}"
