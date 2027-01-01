#!/usr/bin/env bash
# ビルド成果物の検証（cm が動き、実行時ライブラリがあり、HTTPSが有効なこと。欠けていれば失敗）
set -euo pipefail

# TLSの握手を呼び出しているか（HTTPSが有効なときだけ、SSL_connect への参照が入る）
# grep -c は入力を最後まで読むので、nm が途中で止められることは無い
has_tls() {
    local count
    count="$({ nm "$1" 2> /dev/null || true; nm -D "$1" 2> /dev/null || true; } | grep -c 'SSL_connect' || true)"
    [ "$count" -gt 0 ]
}

echo "=== Build Verification ==="
./cm --version
echo "=== Runtime Libraries ==="
ls -la build/lib/
for lib in cm_runtime.o cm_runtime_wasm.o; do
    if [ ! -s "build/lib/${lib}" ]; then
        echo "::error::build/lib/${lib} がありません"
        exit 1
    fi
done
# OpenSSLが見つからなくても、ビルドは警告だけで続き、HTTPSが使えない cm ができる
# CIとリリースのビルドはOpenSSLを入れているので、HTTPSが無効なら失敗にする（jitが使う cm と、nativeが使う実行時ライブラリの両方を見る）
for target in ./cm build/lib/cm_http_runtime.o; do
    if ! has_tls "$target"; then
        echo "::error::${target} で、HTTPSが無効になっています（ビルドのときに、OpenSSLが見つかっていません）"
        exit 1
    fi
done
echo "✅ HTTPSが有効（cm と build/lib/cm_http_runtime.o）"
echo "✅ Build verification complete"
