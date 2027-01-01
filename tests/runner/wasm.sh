#!/bin/bash
# unified_test_runner.sh から source されるWASM実行補助モジュール。
# wasmtimeが無い環境向けにWASM実行用の共有nodeラッパー生成（setup_wasm_node_wrapper）を提供する。

# WASM実行用の共有nodeラッパーを生成する（wasmtimeが無い環境のフォールバック。
# 並列ワーカーからも参照するため起動時に一度だけ書き出す）
WASM_NODE_WRAPPER=""
setup_wasm_node_wrapper() {
    WASM_NODE_WRAPPER="$TEMP_DIR/wasm_node_wrapper.js"
    mkdir -p "$TEMP_DIR"
    cat > "$WASM_NODE_WRAPPER" << 'EOWRAP'
const fs = require('fs');
const wasmBuffer = fs.readFileSync(process.argv[2]);
let result;
// wasmtimeと同じく、書き込みのたびに対応するfdへ同期的に書き出す（標準出力と標準エラーを一つのファイルへまとめても、プログラムが書いた順序を保つ）
function writeAll(fd, bytes) {
    let off = 0;
    while (off < bytes.length) {
        try {
            off += fs.writeSync(fd, bytes, off, bytes.length - off);
        } catch (e) {
            // 非ブロッキングのパイプが一杯のときは書き込めるまで繰り返す
            if (e.code !== 'EAGAIN') throw e;
        }
    }
}
WebAssembly.instantiate(wasmBuffer, {
    wasi_snapshot_preview1: {
        proc_exit: (code) => process.exit(code),
        fd_write: (fd, iovs_ptr, iovs_len, nwritten_ptr) => {
            // 標準出力と標準エラー以外のfdは扱わない（WASIのEBADF）
            if (fd !== 1 && fd !== 2) return 8;
            const memory = result.instance.exports.memory;
            const dataView = new DataView(memory.buffer);
            let totalWritten = 0;
            for (let i = 0; i < iovs_len; i++) {
                const iov_offset = iovs_ptr + (i * 8);
                const buf_ptr = dataView.getUint32(iov_offset, true);
                const buf_len = dataView.getUint32(iov_offset + 4, true);
                writeAll(fd, new Uint8Array(memory.buffer, buf_ptr, buf_len));
                totalWritten += buf_len;
            }
            dataView.setUint32(nwritten_ptr, totalWritten, true);
            return 0;
        },
        fd_close: () => 0, fd_seek: () => 0, fd_read: () => 0,
        environ_sizes_get: () => 0, environ_get: () => 0,
        args_sizes_get: () => 0, args_get: () => 0,
        random_get: () => 0, clock_time_get: () => 0, proc_raise: () => 0
    }
}).then(res => {
    result = res;
    if (result.instance.exports._start) {
        result.instance.exports._start();
    } else if (result.instance.exports.main) {
        process.exit(result.instance.exports.main());
    }
}).catch(err => {
    console.error('WASM Error:', err);
    process.exit(1);
});
EOWRAP
}
