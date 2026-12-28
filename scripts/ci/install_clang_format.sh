#!/usr/bin/env bash
# clang-formatのインストール（ローカル開発環境と同じLLVM系バージョンに固定）
# 使用法: install_clang_format.sh [バージョン]
set -euo pipefail

VERSION="${1:-17}"
INSTALL="$(dirname "${BASH_SOURCE[0]}")/install_packages.sh"
sudo apt-get update
"$INSTALL" "clang-format-${VERSION}" || {
    curl -fsSL --retry 5 --retry-delay 5 --retry-all-errors -o llvm.sh https://apt.llvm.org/llvm.sh
    sudo bash llvm.sh "${VERSION}"
    "$INSTALL" "clang-format-${VERSION}"
}
echo "✅ clang-format-${VERSION} インストール完了"
