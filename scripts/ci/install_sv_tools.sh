#!/usr/bin/env bash
# SVシミュレーションツール（iverilog）のインストール（CI/ローカル共用）
# 無いままだと、SVのテストは生成したSVを検査せず、cm test のSVの部分は飛ばされるので、入れられなければ失敗にする
set -euo pipefail

case "$(uname -s)" in
    Darwin) package=icarus-verilog ;;
    *) package=iverilog ;;
esac
"$(dirname "${BASH_SOURCE[0]}")/install_packages.sh" "$package"
command -v vvp
# OSによって版が違うので、ログに残す（-V は版と著作権の表示を出す）
iverilog -V | sed -n 1p
