#!/usr/bin/env bash
# バックエンドテストスイートの実行（CI/ローカル共用）
# make <target> を実行し、FAIL行と概要をGitHub Annotationとして出力する。
# ログは test_output.log に保存される
# 使用法: run_backend_tests.sh <make_target>
set -uo pipefail

TARGET="${1:?makeターゲット（tjp0等）を指定してください}"
GH_OUTPUT="${GITHUB_OUTPUT:-/dev/null}"

make "$TARGET" 2>&1 | tee test_output.log
TEST_EXIT_CODE=${PIPESTATUS[0]}
echo "test_exit_code=${TEST_EXIT_CODE}" >> "$GH_OUTPUT"

# FAIL行と詳細（Expected/Got/Diff/Output）をAnnotationに出力
failures="$(awk '
# 集めている途中の失敗を出す（続けて失敗したときは次のFAIL行で、最後の失敗は終わりで出す）
function flush() {
    if (collecting) {
        print "::error::" fail_line detail
    }
    collecting = 0
}
/\[FAIL\]/ {
    flush()
    fail_line = $0
    gsub(/\033\[[0-9;]*m/, "", fail_line)
    detail = ""
    collecting = 1
    next
}
collecting && /^  (Expected|Got|Diff|Output)/ {
    line = $0
    gsub(/\033\[[0-9;]*m/, "", line)
    detail = detail " | " line
    next
}
!/^  / {
    flush()
}
END {
    flush()
}
' test_output.log)"
if [ -n "$failures" ]; then
    echo "$failures"
    # Annotationは1つのステップで10件までしか表示されないので、全ての失敗をジョブのサマリーにも出す
    {
        echo "失敗したテスト（${TARGET}）"
        echo
        sed -E 's/^::error::(\[FAIL\] )?/- /' <<< "$failures"
        echo
    } >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
fi

# 件数は、1つのnoticeにまとめる（1つのステップで表示されるのは10件までなので、続けて動かしたスイートの分があふれないようにする）
counts="$(grep -E "^(Total|Passed|Failed|Skipped|Status):" test_output.log | tr -s ' ' | paste -sd ',' - | sed 's/,/, /g')"
if [ -n "$counts" ]; then
    echo "::notice::${TARGET}: ${counts}"
fi

exit "${TEST_EXIT_CODE}"
