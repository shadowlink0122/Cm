#!/usr/bin/env bash
# VSCode拡張の依存パッケージのインストール（CI/ローカル共用）
# npm install は、pnpm-lock.yaml を読まずにその日の最新の版を入れるので、リポジトリを変えていなくても検査の結果が変わる。ここでは、固定した版を入れる
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../../vscode-extension"
npx -y pnpm@10 install --frozen-lockfile
