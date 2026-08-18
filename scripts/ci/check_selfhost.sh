#!/usr/bin/env bash
# セルフホストコンパイラ（selfhost/src）の検証:
# nativeビルドしたselfhostコンパイラで selfhost/tests.list の既存テストを実行し、既存の .expect と突き合わせる。
# jitでも1件スポット実行し、--emit=mir/--emit=lir のダンプが出ることも確認する
set -euo pipefail

BIN=/tmp/selfhost_cm_ci
./cm compile selfhost/src/main.cm -o "$BIN"

fail=0
count=0
while IFS= read -r t; do
    [ -z "$t" ] && continue
    case "$t" in \#*) continue ;; esac
    exp="${t%.cm}.expect"
    # テスト側の終了コード（return 42等）は出力比較に影響させない
    out=$("$BIN" "$t" || true)
    if [ "$out" != "$(cat "$exp")" ]; then
        echo "::error file=${t}::selfhost output mismatch: ${t}"
        fail=1
    fi
    count=$((count + 1))
done < selfhost/tests.list

# エラー診断の煙テスト（未対応構文は位置付き診断と終了コード1で拒否される）
err_rc=0
err_out=$("$BIN" tests/common/generics/numeric/interface_bound_method_return.cm 2>&1) || err_rc=$?
if [ "$err_rc" -eq 0 ]; then
    echo "::error::selfhost should reject unsupported syntax with a nonzero exit code"
    exit 1
fi
case "$err_out" in
    *"unsupported"*) ;;
    *) echo "::error::selfhost unsupported-syntax diagnostic missing"; exit 1 ;;
esac

# jitスポット実行（selfhostコンパイラ自体がjitでも動くこと）
./cm run selfhost/src/main.cm -- tests/common/basic/misc/hello_world.cm >/dev/null

# IRダンプの煙テスト（MIR/LIRレイヤーの出力が生きていること）
mir_dump=$("$BIN" tests/common/basic/misc/arithmetic.cm --emit=mir)
case "$mir_dump" in
    *"func main"*) ;;
    *) echo "::error::selfhost --emit=mir produced no output"; exit 1 ;;
esac
lir_dump=$("$BIN" tests/common/basic/misc/arithmetic.cm --emit=lir)
case "$lir_dump" in
    *"func main"*) ;;
    *) echo "::error::selfhost --emit=lir produced no output"; exit 1 ;;
esac

if [ "$fail" -eq 0 ]; then
    echo "✅ selfhost compiler passed (${count} tests from tests.list / jit spot / mir+lir dump)"
fi
exit "$fail"
