#!/usr/bin/env bash
# オープン中のリリースPR（feature/vX.Y.Z → main）について、「関連issueの解決チェック」の最新の実行を再実行し、issueの現状で判定し直す
# 再実行は元のpull_requestイベントのまま走るため、rulesetの必須チェックとして数えられる（workflow_dispatchで起動したチェックは数えられない）
# ローカル実行: scripts/ci/release-gate-refresh.sh（gh auth login済みであること。DEBOUNCE_SECONDS=0 で待ちを省ける）
set -euo pipefail

REPO="${GITHUB_REPOSITORY:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)}"
DEBOUNCE_SECONDS="${DEBOUNCE_SECONDS:-30}"
RUN_WAIT_SECONDS="${RUN_WAIT_SECONDS:-300}"

# 連続したissue操作を1回の再実行にまとめるため少し待つ（後続のイベントによる実行がこの実行を打ち切る）
sleep "$DEBOUNCE_SECONDS"

prs=$(gh api "repos/$REPO/pulls?state=open&base=main&per_page=100" \
    --jq '.[] | select(.head.ref | test("^feature/v[0-9]+\\.[0-9]+\\.[0-9]+$")) | "\(.number) \(.head.sha)"')
if [ -z "$prs" ]; then
    echo "オープン中のリリースPRがないため、再実行する解決チェックはありません"
    exit 0
fi

while read -r pr sha; do
    # 実行中の解決チェックはissue変更前の状態を読んだ可能性があるため、完了を待ってから再実行する
    deadline=$((SECONDS + RUN_WAIT_SECONDS))
    while :; do
        run=$(gh api "repos/$REPO/actions/workflows/release-gate.yml/runs?event=pull_request&head_sha=$sha&per_page=1" \
            --jq '.workflow_runs[0] // empty | "\(.id) \(.status)"')
        if [ -z "$run" ]; then
            echo "::warning::PR #${pr} の先頭コミット ${sha} に解決チェックの実行がないため再実行できません"
            break
        fi
        read -r run_id status <<<"$run"
        if [ "$status" = "completed" ]; then
            if gh run rerun "$run_id" --repo "$REPO"; then
                echo "PR #${pr} の解決チェック（run ${run_id}）を再実行しました"
            else
                echo "::warning::PR #${pr} の解決チェック（run ${run_id}）を再実行できませんでした（30日を超えた実行は再実行できないため、その場合はPRを更新して判定し直してください）"
            fi
            break
        fi
        if [ "$SECONDS" -ge "$deadline" ]; then
            echo "::warning::PR #${pr} の解決チェック（run ${run_id}）が${RUN_WAIT_SECONDS}秒以内に完了しないため再実行を見送ります"
            break
        fi
        sleep 15
    done
done <<<"$prs"
