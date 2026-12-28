#!/usr/bin/env bash
# テストを、渡した順に1つずつ動かす（CI/ローカル共用）
#
# 使い方: scripts/ci/tests/run.sh <テストの名前>...（リポジトリの直下で動かす。名前は、同じ場所の list.txt にある）
#
# 1つが失敗しても残りを動かし、最後に全ての結果を一覧にする。1つでも失敗していれば、終了コードを1にする。
# 1つが止まっても残りを動かせるように、テストごとに時間の上限を付ける（TEST_LIMIT_MINUTES、既定は15分。一番長いテストは、CIのmacOSで5分ほどかかる）。
# 道具（wasmtime など）が無くて検査を飛ばしたテストも、失敗にする（要る道具はワークフローで入れるので、入れ忘れや、動かない道具に気づけるようにする）。
# テストごとの出力は、.tmp/ci-tests/<テストの名前>.log にも残す。
set -uo pipefail

here="$(dirname "${BASH_SOURCE[0]}")"
list="$here/list.txt"
logs=".tmp/ci-tests"
limit="${TEST_LIMIT_MINUTES:-15}"

# 名前に対応するコマンドを出す（無ければ、何も出さない）
command_of() {
    awk -v name="$1" '$1 == name { sub(/^[^ ]+ +[^ ]+ +/, ""); print; exit }' "$list"
}

# ログから、色の指定を除く
plain() {
    sed $'s/\x1b\\[[0-9;]*m//g' "$1"
}

# 道具が無くて飛ばした検査の行を取り出す
missing_of() {
    plain "$1" | grep -E '^\[SKIP\].*(not found|not installed|not available|unhealthy)'
}

# ログから件数の行を取り出し、1行にまとめる（書き方がテストのスクリプトごとに違うので、書かれたまま使う）
counts_of() {
    plain "$1" | grep -E '^(Total|Passed|Failed|Skipped):|PASS=[0-9]|^実行したテスト:' | tail -4 | tr -s ' ' | paste -sd ',' - | sed 's/,/, /g'
}

if [ "$#" -eq 0 ]; then
    echo "::error::動かすテストの名前が渡されていません" >&2
    exit 1
fi
# 名前を間違えたテストだけが動かないまま成功しないように、動かす前に全ての名前を確かめる
for name in "$@"; do
    if [ -z "$(command_of "$name")" ]; then
        echo "::error::${name} というテストはありません（名前の一覧: ${list}）" >&2
        exit 1
    fi
done

mkdir -p "$logs"
rows=()
failed=0
number=0
for name in "$@"; do
    number=$((number + 1))
    command="$(command_of "$name")"
    echo "=== [${number}/$#] ${name} を始める（${command}）"
    begin=$SECONDS
    python3 "$here/limit.py" "$((limit * 60))" bash -c "$command" 2>&1 | tee "$logs/$name.log"
    code=${PIPESTATUS[0]}
    elapsed=$((SECONDS - begin))
    minutes="$(printf '%d分%02d秒' $((elapsed / 60)) $((elapsed % 60)))"
    missing="$(missing_of "$logs/$name.log")"
    result="失敗"
    if [ "$code" -eq 124 ]; then
        echo "::error::${name} が${limit}分で終わらなかったので止めました"
    elif [ "$code" -ne 0 ]; then
        echo "::error::${name} が失敗しました（終了コード ${code}）"
    elif [ -n "$missing" ]; then
        echo "::error::${name} に、道具が無くて飛ばした検査があります: $(head -3 <<< "$missing" | paste -sd ' ' -)"
    else
        result="成功"
    fi
    if [ "$result" = "失敗" ]; then
        failed=$((failed + 1))
    fi
    echo "=== [${number}/$#] ${name}: ${result}（${minutes}）"
    counts="$(counts_of "$logs/$name.log")"
    rows+=("| \`${name}\` | ${result} | ${minutes} | ${counts:-件数の行が無い} |")
done

echo "=== 結果: $# 個のうち、失敗は ${failed} 個"
{
    echo "| テスト | 結果 | 時間 | 件数 |"
    echo "|---|---|---|---|"
    printf '%s\n' "${rows[@]}"
} | tee "$logs/summary.md"
# 1つだけのときは、ジョブの名前と成否で分かるので、サマリーには出さない
if [ "$#" -gt 1 ]; then
    cat "$logs/summary.md" >> "${GITHUB_STEP_SUMMARY:-/dev/null}"
fi
[ "$failed" -eq 0 ]
