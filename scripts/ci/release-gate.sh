#!/usr/bin/env bash
# リリースPR（feature/vX.Y.Z → main）のマージ可否を関連issueの解決状況で判定する（rulesetの必須チェック「関連Issueゲート」の実処理）
# 次のissueが1件でもopenなら失敗し、未解決のままmainへマージされるのを防ぐ
#   - 優先度ラベル（既定はP0とP1）が付いたissue（優先度はラベルだけで決め、複数付いていれば最も重いものを使う）
#   - PR本文の「## 関連Issue」節で参照しているissue（PRへの参照と、コードブロック・インラインコード・HTMLコメント内の番号は対象外）
# このリリースより新しいバージョンのマイルストーンを設定したissueは、次版送りとしてどちらからも除外する
# ローカル実行: PR_NUMBER=83 scripts/ci/release-gate.sh（gh auth login済みであること）
set -euo pipefail

: "${PR_NUMBER:?PR_NUMBER（判定対象のPR番号）を指定してください}"
REPO="${GITHUB_REPOSITORY:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)}"
GATE_LABELS="${GATE_LABELS:-P0 P1}"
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

# 本文の「## 関連Issue」節（次のレベル1〜2の見出しまで）にある #番号 を集める
# コードフェンス（```と~~~）の中は見出しも番号も読まないため、コード例の中の見出しで節が途切れることもない
listed_json=$(jq -c '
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
    | reduce .[] as $line ({fence: null, in_section: false, numbers: []};
        . as $state
        | if $state.fence != null then
              (if ($line | fence_close($state.fence)) then .fence = null else . end)
          else
              ($line | fence_open) as $opened
              | if $opened != null then .fence = $opened
                else
                    ($line | heading) as $h
                    | if $h != null and $h.level <= 2 then
                          .in_section = ($h.level == 2 and ($h.text | test("^関連\\s*[Ii]ssue")))
                      elif $state.in_section then
                          .numbers += [$line | strip_inline_code | scan("(?:^|[^A-Za-z0-9_/&#])#([0-9]+)") | .[0] | tonumber]
                      else . end
                end
          end)
    | .numbers | unique' <<<"$pr_json")

# issue一覧は件数に比例して大きくなるため、コマンドライン引数の長さ上限に触れないよう標準入力でjqへ渡す
issues_json=$(gh api --paginate "repos/$REPO/issues?state=all&per_page=100" \
    --jq '.[] | {number, state, title, closed_at, is_pr: (.pull_request != null), labels: [.labels[].name], milestone: (.milestone.title // "")}' |
    jq -cs '.')
read -ra gate_labels <<<"$GATE_LABELS"
labels_json=$(printf '%s\n' "${gate_labels[@]}" | jq -R . | jq -s .)

# 前回リリース（最新のvX.Y.Zタグ）以降にクローズされたP0/P1は本文への記載漏れ確認の対象にする（mainにはリリース外のCI修正も直接入るためmainの先頭は基準にしない）
last_tag=$(gh api "repos/$REPO/git/matching-refs/tags/v" --jq '.[].ref | sub("^refs/tags/"; "")' |
    grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -1 || true)
since=""
if [ -n "$last_tag" ]; then
    since=$(gh api "repos/$REPO/commits/$last_tag" --jq '.commit.committer.date')
fi

result=$(jq \
    --argjson listed "$listed_json" \
    --argjson labels "$labels_json" \
    --arg version "$version" \
    --arg since "$since" '
    def semver: [capture("^v?(?<a>[0-9]+)\\.(?<b>[0-9]+)\\.(?<c>[0-9]+)$") | [.a, .b, .c] | map(tonumber)] | first;
    def priority_labels: [.labels[] | select(test("^P[0-9]+$"))];
    def gate_priority:
        priority_labels | map(select(. as $p | $labels | index($p) != null))
        | sort_by(ltrimstr("P") | tonumber) | first;
    def title_priority: [.title | capture("^\\[(?<p>P[0-9]+)\\]") | .p] | first;
    def is_listed: .number as $n | $listed | index($n) != null;
    def is_deferred: (.milestone | semver) as $m | $m != null and $m > ($version | semver);
    . as $issues
    | [$issues[] | select(.is_pr | not)] as $plain
    | [$plain[] | . + {priority: gate_priority} | select(.priority != null)] as $prio
    | [$plain[] | select(is_listed) | . + {priority: (gate_priority // "本文記載")}] as $listed_issues
    | ([($prio + $listed_issues)[] | select(.state == "open")] | unique_by(.number)) as $open_targets
    | {
        version: $version,
        listed_count: ($listed | length),
        blocking: [$open_targets[] | select(is_deferred | not)],
        deferred: [$open_targets[] | select(is_deferred)],
        unlisted: [$prio[] | select((is_listed | not) and (.state == "open" or ((.closed_at // "") > $since)))
                   | select(.state == "closed" or (is_deferred | not))],
        unlabeled: [$plain[] | select(.state == "open" and (priority_labels | length) == 0)
                    | title_priority as $t | select($t != null and ($labels | index($t)) != null)],
        missing: [$listed[] | select(. as $n | [$issues[].number] | index($n) == null)]
      }' <<<"$issues_json")

report=$(jq -r '
    def strip_prio: sub("^\\[P[0-9]+\\]\\s*"; "");
    def item: "  - #\(.number) \(.title | strip_prio)";
    "## 関連Issueゲート（\(.version)）",
    "",
    (if (.blocking | length) == 0
     then "- 判定: 合格（未解決の関連issueなし。本文記載 \(.listed_count)件）"
     else "- 判定: 不合格（未解決 \(.blocking | length)件。全てクローズされるまでマージできません）" end),
    "- issueの起票やクローズ、issue自動クローズの完了時は、mainの再判定ワークフローがこのジョブを再実行する（手動で再実行しても判定を更新できる）",
    (if (.blocking | length) > 0 then
        "", "### 未解決のissue",
        (.blocking | group_by(.priority)[] | "- \(.[0].priority)（\(length)件）", (.[] | item))
     else empty end),
    (if (.deferred | length) > 0 then
        "", "### 次版送りとして除外したissue（このリリースより新しいバージョンのマイルストーン）",
        (.deferred[] | "- #\(.number) \(.title | strip_prio)（\(.milestone)）")
     else empty end),
    (if (.unlisted | length) > 0 then
        "", "### PR本文の「関連Issue」節に未記載のissue（本文への追記が必要）",
        (.unlisted[] | "- #\(.number) \(.title | strip_prio)")
     else empty end),
    (if (.unlabeled | length) > 0 then
        "", "### 優先度ラベルがなくタイトルだけが対象の優先度のissue（ラベルの付け忘れの可能性。判定には使っていない）",
        (.unlabeled[] | "- #\(.number) \(.title)")
     else empty end),
    (if (.missing | length) > 0 then
        "", "### 本文に記載されているが存在しない番号",
        (.missing[] | "- #\(.)")
     else empty end)
    ' <<<"$result")

echo "$report"
echo "$report" >>"$SUMMARY"

unlisted_count=$(jq '.unlisted | length' <<<"$result")
if [ "$unlisted_count" -gt 0 ]; then
    echo "::warning::PR本文の「関連Issue」節に未記載の優先度ラベル付きissueが${unlisted_count}件あります"
fi
unlabeled_count=$(jq '.unlabeled | length' <<<"$result")
if [ "$unlabeled_count" -gt 0 ]; then
    echo "::warning::優先度ラベルがなくタイトルだけが対象の優先度のissueが${unlabeled_count}件あります（ラベルを付けると判定対象になります）"
fi
blocking_count=$(jq '.blocking | length' <<<"$result")
if [ "$blocking_count" -gt 0 ]; then
    echo "::error::未解決の関連issueが${blocking_count}件あるためマージできません"
    exit 1
fi
