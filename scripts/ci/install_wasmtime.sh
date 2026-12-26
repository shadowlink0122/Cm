#!/usr/bin/env bash
# wasmtimeのインストールと検証（CI/ローカル共用）
#
# インストールはOSごとに信頼性の高い経路を使う。
# - macOS: brewで入れ、失敗したときは固定したバージョンのリリースを直接取得する
# - Linux: 固定したバージョンのリリースを直接取得する
#
# 公式のinstall.shは最新版のバージョンをGitHub APIへ問い合わせるため、共有ランナーではレート制限に当たってバージョンを読み違え、取得に失敗することがある。
# リリースのファイルの直接取得はAPIのレート制限の対象外なので、バージョンを固定して直接取得し、一時的な失敗は再試行する。
#
# 検証: インストール後にwasmtimeが見つからない場合、nodeがあれば警告を出して継続する。
# テストランナーはnodeのWASIラッパーへフォールバックし、欠落時はSKIPではなくFAILになるため、無検証の緑にはならない。
# nodeも無ければ失敗する。
set -euo pipefail

# 固定するwasmtimeのバージョン（v48は長期サポート版の系列）
WASMTIME_VERSION="${WASMTIME_VERSION:-v48.0.11}"
GH_PATH="${GITHUB_PATH:-/dev/null}"

# 固定したバージョンのリリースを取得して ~/.wasmtime/bin へ置く
install_pinned() {
    local os arch asset url tmp dest="$HOME/.wasmtime/bin"
    case "$(uname -s)" in
        Darwin) os=macos ;;
        Linux) os=linux ;;
        *) return 1 ;;
    esac
    case "$(uname -m)" in
        x86_64 | amd64) arch=x86_64 ;;
        arm64 | aarch64) arch=aarch64 ;;
        *) return 1 ;;
    esac
    asset="wasmtime-${WASMTIME_VERSION}-${arch}-${os}"
    url="https://github.com/bytecodealliance/wasmtime/releases/download/${WASMTIME_VERSION}/${asset}.tar.xz"
    tmp="$(mktemp -d)"
    # 条件の中で呼ばれると set -e が効かないため、各段の失敗を明示的に返す
    if ! curl -fsSL --retry 5 --retry-delay 5 --retry-all-errors -o "$tmp/${asset}.tar.xz" "$url" ||
        ! tar -xJf "$tmp/${asset}.tar.xz" -C "$tmp" ||
        ! mkdir -p "$dest" ||
        ! install -m 755 "$tmp/${asset}/wasmtime" "$dest/wasmtime"; then
        rm -rf "$tmp"
        return 1
    fi
    rm -rf "$tmp"
    echo "$dest" >> "$GH_PATH"
    export PATH="$dest:$PATH"
}

if ! command -v wasmtime >/dev/null 2>&1; then
    case "$(uname -s)" in
        Darwin)
            brew install wasmtime || {
                echo "::warning::brew install wasmtime に失敗。wasmtime ${WASMTIME_VERSION} のリリースを直接取得します"
                install_pinned || echo "::warning::wasmtime ${WASMTIME_VERSION} のリリースを取得できませんでした"
            }
            ;;
        *)
            install_pinned || echo "::warning::wasmtime ${WASMTIME_VERSION} のリリースを取得できませんでした"
            ;;
    esac
fi

# 検証（インストール失敗の静かな素通りを防ぐ）
if command -v wasmtime >/dev/null 2>&1; then
    wasmtime --version
    echo "✅ wasmtime インストール・検証完了"
elif command -v node >/dev/null 2>&1; then
    echo "::warning::wasmtimeをインストールできませんでした。テストはnodeのWASIラッパーで実行されます"
    node --version
else
    echo "::error::wasmtimeもnodeも利用できません（WASMテストを実行できません）"
    exit 1
fi
