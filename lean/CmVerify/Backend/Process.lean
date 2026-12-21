/-!
# 外部のコマンドを動かす

時間の上限を付けてコマンドを動かし、標準出力、標準エラー出力、終了コードを返す。
-/

namespace CmVerify.Backend

/-- コマンドの結果 -/
structure ProcOut where
  /-- 終了コード（時間切れなら `none`） -/
  code : Option UInt32
  stdout : String
  stderr : String
  deriving Inhabited

/-- 時間切れになったかどうか -/
def ProcOut.timedOut (o : ProcOut) : Bool := o.code.isNone

/-- 終了するまで待つ（上限を過ぎたら止める） -/
partial def waitWithDeadline (child : IO.Process.Child { stdin := .null, stdout := .piped, stderr := .piped })
    (deadline : Nat) : IO (Option UInt32) := do
  match ← child.tryWait with
  | some c => pure (some c)
  | none =>
    if (← IO.monoMsNow) > deadline then
      child.kill
      let _ ← child.wait
      pure none
    else
      IO.sleep 10
      waitWithDeadline child deadline

/-- コマンドを動かす -/
def run (cmd : String) (args : Array String) (cwd : Option System.FilePath := none)
    (timeoutMs : Nat := 60000) (env : Array (String × Option String) := #[]) : IO ProcOut := do
  let child ← IO.Process.spawn {
    cmd, args, cwd, env
    stdin := .null, stdout := .piped, stderr := .piped }
  let outT ← IO.asTask (prio := .dedicated) child.stdout.readToEnd
  let errT ← IO.asTask (prio := .dedicated) child.stderr.readToEnd
  let code ← waitWithDeadline child ((← IO.monoMsNow) + timeoutMs)
  let out ← IO.ofExcept (← IO.wait outT)
  let err ← IO.ofExcept (← IO.wait errT)
  pure { code, stdout := out, stderr := err }

/-- `n` 個ずつに分ける -/
def chunks (n : Nat) (xs : List α) : List (List α) :=
  if n == 0 then [xs]
  else (List.range ((xs.length + n - 1) / n)).map fun i => (xs.drop (i * n)).take n

/-- 同時に `jobs` 個まで動かして、全ての結果を順に返す -/
def parMap (jobs : Nat) (xs : List α) (f : α → IO β) : IO (List β) := do
  let mut out := #[]
  for c in chunks (max jobs 1) xs do
    let ts ← c.mapM fun x => IO.asTask (prio := .dedicated) (f x)
    for t in ts do
      out := out.push (← IO.ofExcept (← IO.wait t))
  pure out.toList

end CmVerify.Backend
