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

/-- 16進の2桁 -/
def hex2 (b : UInt8) : String :=
  let digit := fun (n : Nat) => "0123456789abcdef".toList[n]!
  String.ofList [digit (b.toNat / 16), digit (b.toNat % 16)]

/--
バイトの並びを文字列にする。
UTF-8として読めないバイトは `\xHH` の形にする（`char` の `0x80` 以上の値を出力するプログラムの結果も比べられるようにするため）。
-/
def decodeLossy (b : ByteArray) : String :=
  match String.fromUTF8? b with
  | some s => s
  | none => go b.size 0 ""
where
  go : Nat → Nat → String → String
    | 0, _, out => out
    | fuel + 1, i, out =>
      if i ≥ b.size then out
      else
        let c := b[i]!
        let n := if c < 0x80 then 1 else if c &&& 0xE0 == 0xC0 then 2 else if c &&& 0xF0 == 0xE0 then 3
          else if c &&& 0xF8 == 0xF0 then 4 else 0
        let piece := if n ≥ 1 && i + n ≤ b.size then String.fromUTF8? (b.extract i (i + n)) else none
        match piece with
        | some s => go fuel (i + n) (out ++ s)
        | none => go fuel (i + 1) (out ++ "\\x" ++ hex2 c)

#guard decodeLossy (ByteArray.mk #[0x61, 0xE3, 0x81, 0x82, 0x62]) == "aあb"
#guard decodeLossy (ByteArray.mk #[0x61, 0xE3, 0x81, 0x82, 0x80, 0x62]) == "aあ\\x80b"
#guard decodeLossy (ByteArray.mk #[0xC8, 0x0A, 0xE3, 0x81]) == "\\xc8\n\\xe3\\x81"
#guard decodeLossy (ByteArray.mk #[]) == ""

/--
子プロセスの終了を待ち、動いていた時間が `budgetMs` ミリ秒を超えたら止める（止めた直後に `onTimeout` を動かす）。

時計が一度に大きく進んだ分は、経過に数えない。
機械がスリープすると、起きたときに時計だけが進み、子プロセスは動いていないのに時間切れになってしまうためである。
-/
partial def waitWithBudget (child : IO.Process.Child { stdin := .null, stdout := .piped, stderr := .piped })
    (budgetMs : Nat) (onTimeout : IO Unit := pure ()) : IO (Option UInt32) := do
  loop 0 (← IO.monoMsNow)
where
  loop (used last : Nat) : IO (Option UInt32) := do
    match ← child.tryWait with
    | some c => pure (some c)
    | none =>
      let now ← IO.monoMsNow
      -- 1回の待ちは10ミリ秒なので、1秒を超えて進んだ分はスリープとみなして切り捨てる
      let used := used + min (now - last) 1000
      if used > budgetMs then
        child.kill
        onTimeout
        let _ ← child.wait
        pure none
      else
        IO.sleep 10
        loop used now

/-- コマンドを動かす（時間切れで止めたら、その直後に `onTimeout` を動かす） -/
def run (cmd : String) (args : Array String) (cwd : Option System.FilePath := none)
    (timeoutMs : Nat := 60000) (env : Array (String × Option String) := #[])
    (onTimeout : IO Unit := pure ()) : IO ProcOut := do
  let child ← IO.Process.spawn {
    cmd, args, cwd, env
    stdin := .null, stdout := .piped, stderr := .piped }
  let outT ← IO.asTask (prio := .dedicated) child.stdout.readBinToEnd
  let errT ← IO.asTask (prio := .dedicated) child.stderr.readBinToEnd
  let code ← waitWithBudget child timeoutMs onTimeout
  let out ← IO.ofExcept (← IO.wait outT)
  let err ← IO.ofExcept (← IO.wait errT)
  pure { code, stdout := decodeLossy out, stderr := decodeLossy err }

/-- `n` 個ずつに分ける -/
def chunks (n : Nat) (xs : List α) : List (List α) :=
  if n == 0 then [xs]
  else (List.range ((xs.length + n - 1) / n)).map fun i => (xs.drop (i * n)).take n

/--
同時に `jobs` 個まで動かして、全ての結果を順に返す。

- 1つ終わるたびに、次のものを始める（時間のかかるものがあっても、他のものを待たせない）
- どれかが例外で終わったら、まだ始めていないものは動かさずに、その例外を返す
-/
def parMap (jobs : Nat) (xs : List α) (f : α → IO β) : IO (List β) := do
  let items := xs.toArray
  let next ← IO.mkRef 0
  let results ← IO.mkRef (Array.replicate items.size (none : Option β))
  let worker : IO Unit := do
    repeat
      let i ← next.modifyGet fun i => (i, i + 1)
      let some x := items[i]? | break
      try
        let y ← f x
        results.modify (·.setIfInBounds i (some y))
      catch e =>
        next.set items.size
        throw e
  let tasks ← (List.range (min (max jobs 1) items.size)).mapM fun _ => IO.asTask (prio := .dedicated) worker
  -- 例外が出ても、動いているものが全て終わるのを待ってから返す
  let ends ← tasks.mapM fun t => IO.wait t
  ends.forM fun r => IO.ofExcept r
  (← results.get).toList.mapM fun r =>
    match r with
    | some y => pure y
    | none => throw (IO.userError "同時に動かしたものの一部の結果が無い")

end CmVerify.Backend
