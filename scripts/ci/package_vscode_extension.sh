#!/usr/bin/env bash
# VSCode拡張のビルドと.vsixパッケージング（CI/ローカル共用）
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
"$root/scripts/ci/install_extension_deps.sh"

# バージョンと文法の検査と、dist/ へのバンドル（.vsixに入れる本体）は、package.json の prepackage が先に行う
cd "$root/vscode-extension"
npx -y pnpm@10 run package
echo "✅ VSCode extension packaged"
