#!/usr/bin/env bash
# LLVMツールチェーンのインストール（CI/ローカル共用）
# 使用法: install_llvm.sh [バージョン]
set -euo pipefail

VERSION="${1:-17}"
INSTALL="$(dirname "${BASH_SOURCE[0]}")/install_packages.sh"

# GitHub Actions外でも動くように環境ファイルは/dev/nullへフォールバック
GH_PATH="${GITHUB_PATH:-/dev/null}"
GH_ENV="${GITHUB_ENV:-/dev/null}"

case "$(uname -s)" in
    Linux)
        if [ ! -d "/usr/lib/llvm-${VERSION}" ]; then
            curl -fsSL --retry 5 --retry-delay 5 --retry-all-errors -o llvm.sh https://apt.llvm.org/llvm.sh
            sudo bash llvm.sh "${VERSION}"
        fi
        "$INSTALL" "llvm-${VERSION}-dev" "clang-${VERSION}" libssl-dev
        echo "/usr/lib/llvm-${VERSION}/bin" >> "$GH_PATH"
        echo "LLVM_DIR=/usr/lib/llvm-${VERSION}/lib/cmake/llvm" >> "$GH_ENV"
        ;;
    Darwin)
        "$INSTALL" "llvm@${VERSION}" openssl@3
        LLVM_PREFIX="$(brew --prefix "llvm@${VERSION}")"
        echo "${LLVM_PREFIX}/bin" >> "$GH_PATH"
        echo "LDFLAGS=-L${LLVM_PREFIX}/lib" >> "$GH_ENV"
        echo "CPPFLAGS=-I${LLVM_PREFIX}/include" >> "$GH_ENV"
        echo "LLVM_DIR=${LLVM_PREFIX}/lib/cmake/llvm" >> "$GH_ENV"
        echo "OPENSSL_ROOT_DIR=$(brew --prefix openssl@3)" >> "$GH_ENV"
        ;;
    *)
        echo "Error: 未対応のOSです: $(uname -s)" >&2
        exit 1
        ;;
esac
echo "✅ LLVM ${VERSION} インストール完了"
