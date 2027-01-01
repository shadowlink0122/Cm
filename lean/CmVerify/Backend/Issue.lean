import Lean.Data.Json
import CmVerify.Backend.Native

/-!
# issueの状態の問い合わせ

`gh issue list` を1回だけ動かして、全てのissueの状態を調べる。
CIのトークンで問い合わせられる回数には1時間ごとの上限があるので、issueごとには問い合わせない。
-/

namespace CmVerify.Backend.Issue

open Lean CmVerify.Backend.Native

/-- 1回のコマンドで取るissueの数の上限 -/
def fetchLimit : Nat := 5000

/-- issueの番号から、閉じているかどうかを引く表 -/
abbrev States := Std.HashMap Nat Bool

/-- `gh issue list --json number,state` の出力を読む（`limit` 件に届いていたら、取り切れていない可能性があるので失敗にする） -/
def parseStates (text : String) (limit : Nat) : Except String States := do
  let found ← (← Json.parse text).getArr?
  if found.size ≥ limit then
    throw s!"issueの数が、1回で取る上限の {limit} 件に届いた（取り切れていない可能性がある）"
  found.foldlM (init := {}) fun states j => do
    pure (states.insert (← j.getObjValAs? Nat "number") ((← j.getObjValAs? String "state") == "CLOSED"))

/-- 全てのissueの状態を、1回だけ問い合わせる（できなければ理由を返す） -/
def fetchOnce (track : Option Track) (limit : Nat) : IO (Except String States) := do
  let args := #["issue", "list", "--state", "all", "--limit", toString limit, "--json", "number,state"]
  match ← (runTracked track "`gh issue list` の実行" "gh" args (timeoutMs := 120000)).toBaseIO with
  | .error e => pure (.error s!"`gh` を動かせない: {e}")
  | .ok r =>
    if r.halted then pure (.error s!"`gh issue list` が{r.halt.text}")
    else if r.code != some 0 then
      pure (.error s!"`gh issue list` が失敗した（終了コード {r.code.getD 0}）: {firstLines r.stderr}")
    else pure ((parseStates r.stdout limit).mapError fun e => s!"`gh issue list` の出力を使えない: {e}")

/-- 全てのissueの状態を調べる。
通信の一時的な失敗で、済んだ検証まで失敗にしないように、間を置いて `retries` 回まで再試行する（それでもできなければ、最後の理由を返す） -/
def fetchStates (track : Option Track := none) (limit : Nat := fetchLimit) (retries : Nat := 2) : IO (Except String States) := do
  match ← fetchOnce track limit, retries with
  | .error _, n + 1 =>
    IO.sleep 10000
    fetchStates track limit n
  | result, _ => pure result

end CmVerify.Backend.Issue
