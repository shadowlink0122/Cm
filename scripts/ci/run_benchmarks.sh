#!/usr/bin/env bash
# JITベンチマークの実行（タイムアウト付き。失敗があれば非0終了）
# かかった時間も出す（遅くなったことに気づけるように、ジョブのサマリーにも一覧を出す）
set -euo pipefail

echo "=== Running Cm JIT Benchmarks ==="

# timeoutコマンド（macOSはgtimeout）
TIMEOUT_CMD="timeout"
command -v timeout >/dev/null || TIMEOUT_CMD="gtimeout"
# time が出すのは、かかった時間（秒）だけにする
TIMEFORMAT=%R

PASS=0
FAIL=0
rows=()

for bench in 06_prime_sieve 07_fibonacci_memoized 04_array_sort 05_matrix_multiply; do
    echo ""
    echo "--- $bench ---"

    # 名前を変えたベンチマークが、動かないまま成功しないように、無ければ失敗にする
    if [ ! -f "tests/benchmarks/cm/${bench}.cm" ]; then
        echo "❌ $bench: FAIL (file not found)"
        FAIL=$((FAIL + 1))
        continue
    fi
    echo "Running tests/benchmarks/cm/${bench}.cm..."
    if seconds="$({ time "$TIMEOUT_CMD" 120 ./cm run "tests/benchmarks/cm/${bench}.cm" > /dev/null 2>&1; } 2>&1)"; then
        echo "✅ $bench: PASS (${seconds}s)"
        PASS=$((PASS + 1))
        rows+=("| ${bench} | ${seconds} |")
    else
        echo "❌ $bench: FAIL (${seconds}s)"
        FAIL=$((FAIL + 1))
        rows+=("| ${bench} | ${seconds}（失敗） |")
    fi
done

echo ""
echo "=== Benchmark Results ==="
echo "Passed: $PASS"
echo "Failed: $FAIL"
{
    echo "| ベンチマーク | 時間（秒） |"
    echo "|---|---|"
    printf '%s\n' "${rows[@]:-}"
} >> "${GITHUB_STEP_SUMMARY:-/dev/null}"

if [ $FAIL -gt 0 ]; then
    echo "❌ Some benchmarks failed"
    exit 1
fi
echo "✅ All benchmarks passed!"
