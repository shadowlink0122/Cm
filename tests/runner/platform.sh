#!/bin/bash
# unified_test_runner.sh から source されるプラットフォーム判定モジュール。
# バックエンドとプラットフォームディレクトリの対応（get_platform_dirs）と //! platform: ディレクティブ判定（check_platform_directive）を提供する。

# バックエンドに応じたプラットフォームディレクトリの解決
# common/ は全バックエンドで実行
# llvm/ は llvm, jit で実行
# wasm/ は llvm-wasm で実行
# js/ は js で実行
# baremetal/ は llvm-baremetal で実行
# uefi/ は llvm-uefi で実行
# jit/ は jit で実行
get_platform_dirs() {
    local backend="$1"
    case "$backend" in
        interpreter)
            echo "common"
            ;;
        jit)
            echo "common llvm jit"
            ;;
        llvm)
            echo "common llvm"
            ;;
        llvm-wasm)
            echo "common wasm"
            ;;
        llvm-uefi)
            echo "uefi"
            ;;
        llvm-baremetal)
            echo "baremetal"
            ;;
        js)
            echo "common js"
            ;;
        sv)
            echo "sv"
            ;;
        *)
            echo "common"
            ;;
    esac
}

# バックエンドがコンパイルするターゲット（--target の正式な名前）
# llvm-baremetal は baremetal-x86 と baremetal-arm の両方でコンパイルする
backend_platform_targets() {
    case "$1" in
        llvm-baremetal)          echo "baremetal-x86 baremetal-arm" ;;
        llvm-uefi)               echo "uefi" ;;
        llvm-wasm)               echo "wasm" ;;
        llvm|interpreter|jit)    echo "native" ;;
        js)                      echo "js" ;;
        *)                       echo "$1" ;;
    esac
}

# //! platform: に書いた名前が、ターゲット（--target の正式な名前）に一致するか。戻り値: 0=一致
# 名前と別名の意味はコンパイラの名前の表（src/internal/base/target/name.hpp）と同じにする
platform_name_matches_target() {
    local name="$1" target="$2"
    case "$name" in
        native|jit)               [ "$target" = "native" ] ;;
        js|ts)                    [ "$target" = "js" ] || [ "$target" = "ts" ] ;;
        sv|verilog|systemverilog) [ "$target" = "sv" ] ;;
        baremetal|bm)             [ "$target" = "baremetal-x86" ] || [ "$target" = "baremetal-arm" ] ;;
        bm-x86)                   [ "$target" = "baremetal-x86" ] ;;
        *)                        [ "$name" = "$target" ] ;;
    esac
}

# //! platform: に書ける名前か。戻り値: 0=書ける
platform_name_is_known() {
    case "$1" in
        native|jit|wasm|js|ts|web|sv|verilog|systemverilog|uefi) return 0 ;;
        baremetal|baremetal-arm|baremetal-x86|bm|bm-x86) return 0 ;;
    esac
    return 1
}

# ディレクティブの中の、書けない名前（空白区切り。無ければ空）
unknown_platform_names() {
    local names name unknown=""
    IFS='|' read -ra names <<< "${1#!}"
    for name in "${names[@]}"; do
        platform_name_is_known "$name" || unknown="$unknown $name"
    done
    echo $unknown
}

# ディレクティブ（"js|web" のOR形式か "!native|jit" のNOT形式）がターゲットで有効か。戻り値: 0=有効
platform_directive_allows() {
    local directive="$1" target="$2"
    local negated=false
    if [[ "$directive" == !* ]]; then
        negated=true
        directive="${directive#!}"
    fi
    local names p matched=false
    IFS='|' read -ra names <<< "$directive"
    for p in "${names[@]}"; do
        if platform_name_matches_target "$p" "$target"; then
            matched=true
            break
        fi
    done
    if $negated; then
        ! $matched
    else
        $matched
    fi
}

# ファイル先頭5行の //! platform: ディレクティブ（空白を除去した値。無ければ空）
read_platform_directive() {
    head -5 "$1" | grep '//! *platform:' | sed 's|.*//! *platform: *||' | head -1 | tr -d '[:space:]'
}

# バックエンドがコンパイルするターゲットのうち、テストファイルのディレクティブが許すもの（空白区切り）
allowed_platform_targets() {
    local test_file="$1" backend="$2"
    local directive target allowed=""
    directive=$(read_platform_directive "$test_file")
    for target in $(backend_platform_targets "$backend"); do
        if [ -z "$directive" ] || platform_directive_allows "$directive" "$target"; then
            allowed="$allowed $target"
        fi
    done
    echo $allowed
}

# プラットフォームディレクティブチェック
# //! platform: js|web  (or形式)
# //! platform: !native (not形式)
# 戻り値: 0=マッチ(実行可), 1=不一致(スキップ), 2=書けない名前がある(失敗)
# 標準出力: マッチしなかった場合のスキップか失敗の理由
check_platform_directive() {
    local test_file="$1"
    local backend="$2"

    local directive
    directive=$(read_platform_directive "$test_file")

    # ディレクティブがなければマッチ扱い
    if [ -z "$directive" ]; then
        return 0
    fi

    # 書けない名前（書き間違いなど）はどのターゲットにも一致しないので、全てのバックエンドで動かないまま成功しないように失敗にする
    local unknown
    unknown=$(unknown_platform_names "$directive")
    if [ -n "$unknown" ]; then
        echo "Unknown platform name in directive: $unknown"
        return 2
    fi

    # バックエンドがコンパイルするターゲットの1つでも有効なら実行する（llvm-baremetalは有効なターゲットだけでコンパイルする）
    if [ -n "$(allowed_platform_targets "$test_file" "$backend")" ]; then
        return 0
    fi

    local targets
    targets=$(backend_platform_targets "$backend")
    if [[ "$directive" == !* ]]; then
        echo "Platform directive excludes $targets"
    else
        echo "Platform directive requires $directive (current: $targets)"
    fi
    return 1
}

# カテゴリ全体の.skipファイルを探す。
# テストファイルのディレクトリから祖先方向へたどり、最初に見つかった.skipのパスを標準出力へ返す（サブフォルダの階層は問わない。見つからなければ何も出力しない）
# 順次実行と並列実行で同じ探索を使うため、ここに1箇所だけ定義する
find_category_skip_file() {
    local dir
    dir="$(dirname "$1")"
    while [ -n "$dir" ] && [ "$dir" != "/" ] && [ "$dir" != "." ]; do
        if [ -f "$dir/.skip" ]; then
            echo "$dir/.skip"
            return
        fi
        case "$dir" in */tests) break;; esac
        dir="$(dirname "$dir")"
    done
}
