#!/usr/bin/env bash
# ビルドした cm から、リリースと同じ手順で配布物を作り、リポジトリの外で使えることを確かめる（CI/ローカル共用）
# リリースのワークフローは手で始めるので、手順が壊れたことに、リリースの前に気づけるようにする
set -euo pipefail

version="$(tr -d '[:space:]' < VERSION)"
arch="$(uname -m)"
scripts/ci/package_vscode_extension.sh
scripts/ci/build_dist.sh "$version" "$arch"
scripts/ci/check_dist.sh "dist/cm-v${version}-$(uname -s | tr 'A-Z' 'a-z')-${arch}.tar.gz"
