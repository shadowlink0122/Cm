#!/usr/bin/env bash
# ビルド成果物の検証（cm が動き、実行時ライブラリがあること。欠けていれば失敗）
set -euo pipefail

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
echo "✅ Build verification complete"
