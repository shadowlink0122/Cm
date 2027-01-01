#!/usr/bin/env bash
# パッケージのインストール（Linux=apt / macOS=brew。CI/ローカル共用）
# 使用法: install_packages.sh <パッケージ>...
# 一時的な失敗（通信の失敗や、aptの一覧が古くて取得元に無い版を取ろうとしたとき）は、2回まで再試行する
set -euo pipefail

if [ "$#" -eq 0 ]; then
    echo "Error: パッケージを指定してください" >&2
    exit 1
fi

OS="$(uname -s)"
for attempt in 1 2 3; do
    case "$OS" in
        Linux) sudo apt-get install -y "$@" && exit 0 ;;
        Darwin) brew install "$@" && exit 0 ;;
        *)
            echo "Error: 未対応のOSです: ${OS}" >&2
            exit 1
            ;;
    esac
    if [ "$attempt" -lt 3 ]; then
        echo "::warning::$* のインストールに失敗したので、再試行します（${attempt}回目）"
        sleep "${RETRY_SECONDS:-10}"
        if [ "$OS" = "Linux" ]; then
            sudo apt-get update || true
        fi
    fi
done
echo "::error::$* をインストールできませんでした"
exit 1
