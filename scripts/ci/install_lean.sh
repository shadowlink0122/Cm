#!/usr/bin/env bash
# Leanのインストールと検証（CI/ローカル共用）
#
# Leanのバージョン管理ツールのelanを、固定したバージョンのリリースから直接取得して入れ、`lean/lean-toolchain` に書いた版のLeanを入れる。
# 公式のelan-init.shは最新版のelanを取りに行くため、CIの結果が日によって変わらないようバージョンを固定し、一時的な失敗は再試行する。
# 既にelanがある環境（ローカルでbrewなどで入れた場合）は、elanはそのまま使い、Leanの版だけをそろえる。
#
# 検証: インストール後に `lean/` で `lake` と `lean` が動かなければ失敗する。
set -euo pipefail

# 固定するelanのバージョン
ELAN_VERSION="${ELAN_VERSION:-v4.5.0}"
GH_PATH="${GITHUB_PATH:-/dev/null}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
TOOLCHAIN="$(tr -d '[:space:]' <"$ROOT/lean/lean-toolchain")"
ELAN_BIN="${ELAN_HOME:-$HOME/.elan}/bin"

# 固定したバージョンのelanのリリースを取得して入れる
install_elan() {
    local os arch asset url tmp
    case "$(uname -s)" in
        Darwin) os=apple-darwin ;;
        Linux) os=unknown-linux-gnu ;;
        *)
            echo "::error::この環境（$(uname -s)）向けのelanのリリースはありません"
            return 1
            ;;
    esac
    case "$(uname -m)" in
        x86_64 | amd64) arch=x86_64 ;;
        arm64 | aarch64) arch=aarch64 ;;
        *)
            echo "::error::この環境（$(uname -m)）向けのelanのリリースはありません"
            return 1
            ;;
    esac
    asset="elan-${arch}-${os}.tar.gz"
    url="https://github.com/leanprover/elan/releases/download/${ELAN_VERSION}/${asset}"
    tmp="$(mktemp -d)"
    # 条件の中で呼ばれても失敗を返せるよう、各段の失敗を明示的に返す
    if ! curl -fsSL --retry 5 --retry-delay 5 --retry-all-errors -o "$tmp/$asset" "$url" ||
        ! tar -xzf "$tmp/$asset" -C "$tmp" ||
        ! "$tmp/elan-init" -y --no-modify-path --default-toolchain none; then
        rm -rf "$tmp"
        echo "::error::elan ${ELAN_VERSION} を入れられませんでした（${url}）"
        return 1
    fi
    rm -rf "$tmp"
    echo "$ELAN_BIN" >>"$GH_PATH"
    export PATH="$ELAN_BIN:$PATH"
}

installed=0
if ! command -v elan >/dev/null 2>&1; then
    install_elan
    installed=1
fi
elan --version

# lean-toolchain に書いた版のLeanを入れる（取得の一時的な失敗は再試行する）
for attempt in 1 2 3; do
    if elan toolchain install "$TOOLCHAIN"; then
        break
    fi
    if [ "$attempt" -eq 3 ]; then
        echo "::error::Lean（${TOOLCHAIN}）を入れられませんでした"
        exit 1
    fi
    echo "::warning::Lean（${TOOLCHAIN}）の取得に失敗したので再試行します（${attempt}回目）"
    sleep 10
done

# lean/ で、lean-toolchain の版の lake と lean が動くことを確かめる
cd "$ROOT/lean"
lake --version
lean --version
if [ "$installed" -eq 1 ] && [ "$GH_PATH" = "/dev/null" ]; then
    echo "elanを ${ELAN_BIN} に入れました。PATHに ${ELAN_BIN} を足してください"
fi
