#!/usr/bin/env bash
# リリースPR（feature/vX.Y.Z → main）のマージ可否を関連issueの解決状況で判定する（rulesetの必須チェック「関連issueの解決チェック」の実処理）
# 判定の対象はPR本文の「## 関連Issue」節に記載したissue（そのリリースで解決するissue）だけで、1件でもopenなら失敗し、未解決のままmainへマージされるのを防ぐ
#   - 優先度ラベルとマイルストーンは判定に使わない（記載していないissueは、優先度が高くてもopenのままこのリリースを止めない）
#   - PRへの参照と、コードブロック・インラインコード・HTMLコメント内の番号は対象外
#   - 本文から対象を確定できない場合（「## 関連Issue」節が無い、記載した番号のissueが存在しない）も失敗する
#   - 誤判定に気づけるよう、合格と判定したissueも1件ずつ出力し、完了以外の理由（対応しない、重複）でクローズしたissueは合格のまま警告する
# ローカル実行: PR_NUMBER=83 scripts/ci/release-gate.sh（gh auth login済みであること）
set -euo pipefail

: "${PR_NUMBER:?PR_NUMBER（判定対象のPR番号）を指定してください}"
REPO="${GITHUB_REPOSITORY:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)}"
SUMMARY="${GITHUB_STEP_SUMMARY:-/dev/null}"
CLOSE_WAIT_SECONDS="${CLOSE_WAIT_SECONDS:-300}"

pr_json=$(gh api "repos/$REPO/pulls/$PR_NUMBER")
head_ref=$(jq -r '.head.ref' <<<"$pr_json")
if ! [[ "$head_ref" =~ ^feature/v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    msg="リリースブランチ（feature/vX.Y.Z）からのPRではないため判定対象外です（head: ${head_ref}）"
    echo "$msg"
    echo "$msg" >>"$SUMMARY"
    exit 0
fi
version="${head_ref#feature/}"

# 修正PRのマージ直後はissue自動クローズ（close-linked-issues.yml）と本判定が同時に起動するため、未完了の自動クローズを待ってから判定する
deadline=$((SECONDS + CLOSE_WAIT_SECONDS))
while :; do
    if ! pending=$(gh api "repos/$REPO/actions/workflows/close-linked-issues.yml/runs?per_page=20" \
        --jq '[.workflow_runs[] | select(.status != "completed")] | length' 2>/dev/null); then
        echo "::warning::issue自動クローズの実行状況を取得できないため、待たずに判定します"
        break
    fi
    if [ "$pending" = "0" ]; then
        break
    fi
    if [ "$SECONDS" -ge "$deadline" ]; then
        echo "::warning::issue自動クローズの完了待ちが${CLOSE_WAIT_SECONDS}秒を超えたため、現時点の状態で判定します"
        break
    fi
    echo "issue自動クローズのワークフローが${pending}件実行中のため完了を待ちます"
    sleep 10
done

# 本文の「## 関連Issue」節（次のレベル1〜2の見出しまで）にある #番号 を集め、節が見つかったかどうかと合わせて返す
# コードフェンス（```と~~~）の中は見出しも番号も読まないため、コード例の中の見出しで節が途切れることもない
section_json=$(jq -c '
    def fence_open:
        [capture("^ {0,3}(?<mark>`{3,}|~{3,})(?<info>.*)$")] | first
        | if . != null and (.mark | startswith("`")) and (.info | contains("`")) then null else . end;
    def fence_close($fence):
        test("^ {0,3}" + $fence.mark[0:1] + "{" + ($fence.mark | length | tostring) + ",}[ \t]*$");
    def heading:
        [capture("^ {0,3}(?<marks>#{1,6})(?:[ \t]+(?<text>.*?))?[ \t]*$")] | first
        | if . == null then null
          else {level: (.marks | length), text: ((.text // "") | sub("(^|[ \t]+)#+$"; ""))} end;
    def strip_inline_code: gsub("``.*?``"; "") | gsub("`[^`]*`"; "");
    (.body // "")
    | gsub("\r"; "")
    | gsub("<!--[\\s\\S]*?-->"; "")
    | split("\n")
    | reduce .[] as $line ({fence: null, in_section: false, found: false, numbers: []};
        . as $state
        | if $state.fence != null then
              (if ($line | fence_close($state.fence)) then .fence = null else . end)
          else
              ($line | fence_open) as $opened
              | if $opened != null then .fence = $opened
                else
                    ($line | heading) as $h
                    | if $h != null and $h.level <= 2 then
                          (.in_section = ($h.level == 2 and ($h.text | test("^関連\\s*[Ii]ssue"))))
                          | .found = (.found or .in_section)
                      elif $state.in_section then
                          .numbers += [$line | strip_inline_code | scan("(?:^|[^A-Za-z0-9_/&#])#([0-9]+)") | .[0] | tonumber]
                      else . end
                end
          end)
    | {found, numbers: (.numbers | unique)}' <<<"$pr_json")

# issue一覧は件数に比例して大きくなるため、コマンドライン引数の長さ上限に触れないよう標準入力でjqへ渡す
issues_json=$(gh api --paginate "repos/$REPO/issues?state=all&per_page=100" \
    --jq '.[] | {number, state, state_reason, title, closed_at, is_pr: (.pull_request != null)}' |
    jq -cs '.')

# クローズ理由が記録されていないissue（state_reasonがnull）は、GitHubの既定と同じく完了としてクローズしたものとみなす
result=$(jq \
    --argjson section "$section_json" \
    --arg version "$version" '
    (map({key: (.number | tostring), value: .}) | from_entries) as $by_number
    | [$section.numbers[] | . as $n | ($by_number[$n | tostring] // {number: $n, missing: true})] as $refs
    | [$refs[] | select((.missing // false) | not)] as $existing
    | [$existing[] | select(.is_pr | not)] as $issues
    | [$issues[] | select(.state != "open")] as $closed
    | {
        version: $version,
        section_found: $section.found,
        listed_count: ($section.numbers | length),
        issue_count: ($issues | length),
        open: [$issues[] | select(.state == "open")],
        resolved: [$closed[] | select((.state_reason // "completed") == "completed")],
        closed_other: [$closed[] | select((.state_reason // "completed") != "completed")],
        pulls: [$existing[] | select(.is_pr)],
        missing: [$refs[] | select(.missing // false) | .number]
      }
    | .reasons = [
        (if .section_found then empty else "「## 関連Issue」節がない" end),
        (if (.open | length) > 0 then "未解決のissue \(.open | length)件" else empty end),
        (if (.missing | length) > 0 then "存在しない番号 \(.missing | length)件" else empty end)
      ]
    | .verdict = (
        if (.reasons | length) > 0 then "不合格（\(.reasons | join("、"))。解消するまでマージできません）"
        elif .issue_count == 0 then "合格（「## 関連Issue」節に記載したissueはありません）"
        else "合格（「## 関連Issue」節に記載したissue \(.issue_count)件は全てクローズ済み）" end)' <<<"$issues_json")

report=$(jq -r '
    def strip_prio: sub("^\\[P[0-9]+\\]\\s*"; "");
    def item: "- #\(.number) \(.title | strip_prio)";
    def closed_on: (.closed_at // "") | .[0:10];
    def reason_label: ({"not_planned": "対応しない", "duplicate": "重複"}[.state_reason // ""]) // (.state_reason // "理由なし");
    "## 関連issueの解決チェック（\(.version)）",
    "",
    "- 判定: \(.verdict)",
    (if .section_found then
        "- 「## 関連Issue」節から読み取った番号: \(.listed_count)件",
        "  - 解決済み（完了としてクローズ）: \(.resolved | length)件",
        "  - 完了以外の理由でクローズ: \(.closed_other | length)件",
        "  - 未解決（open）: \(.open | length)件",
        "  - 存在しない番号: \(.missing | length)件",
        "  - PRへの参照（判定の対象外）: \(.pulls | length)件"
     else empty end),
    "- 判定の対象はPR本文の「## 関連Issue」節に記載したissue（このリリースで解決するissue）だけで、優先度ラベルとマイルストーンは使わない",
    "- 記載したissueのクローズや再オープン、issue自動クローズの完了時は、mainの再判定ワークフローがこのチェックを再実行する（手動で再実行しても判定を更新できる）",
    (if .section_found then empty else
        "", "### 「## 関連Issue」節が見つからない（不合格）",
        "- PR本文に「## 関連Issue」節を設け、このリリースで解決するissueを1件ずつ記載する（解決するissueが無いリリースは節だけを置く）"
     end),
    (if (.open | length) > 0 then
        "", "### 未解決のissue（不合格）", (.open[] | item)
     else empty end),
    (if (.missing | length) > 0 then
        "", "### 本文に記載されているが存在しない番号（不合格）",
        (.missing[] | "- #\(.)")
     else empty end),
    (if (.closed_other | length) > 0 then
        "", "### 完了以外の理由でクローズしたissue（合格、このリリースで解決したかを要確認）",
        (.closed_other[] | "\(item)（\(closed_on)に「\(reason_label)」としてクローズ）")
     else empty end),
    (if (.resolved | length) > 0 then
        "", "### 解決済みのissue（合格）",
        (.resolved[] | "\(item)（\(closed_on)にクローズ）")
     else empty end),
    (if (.pulls | length) > 0 then
        "", "### PRへの参照（判定の対象外）", (.pulls[] | item)
     else empty end)
    ' <<<"$result")

echo "$report"
echo "$report" >>"$SUMMARY"

if [ "$(jq -r '.section_found and .issue_count == 0' <<<"$result")" = "true" ]; then
    echo "::warning::PR本文の「関連Issue」節に記載したissueがありません（このリリースで解決するissueは1件ずつ記載してください）"
fi
closed_other=$(jq -r '[.closed_other[] | "#\(.number)"] | join("、")' <<<"$result")
if [ -n "$closed_other" ]; then
    echo "::warning::完了以外の理由でクローズしたissueがあります（${closed_other}）。このリリースで解決したissueかを確認してください"
fi
verdict=$(jq -r '.verdict' <<<"$result")
if [ "$(jq '.reasons | length' <<<"$result")" -gt 0 ]; then
    echo "::error::関連issueの解決チェックの判定: ${verdict}"
    exit 1
fi
echo "::notice::関連issueの解決チェックの判定: ${verdict}"
