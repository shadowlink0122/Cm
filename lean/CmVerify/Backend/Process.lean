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
子プロセスの終了を待ち、動いていた時間が `budgetMs` ミリ秒を超えたら止める。

時計が一度に大きく進んだ分は、経過に数えない。
機械がスリープすると、起きたときに時計だけが進み、子プロセスは動いていないのに時間切れになってしまうためである。
-/
partial def waitWithBudget (child : IO.Process.Child { stdin := .null, stdout := .piped, stderr := .piped })
    (budgetMs : Nat) : IO (Option UInt32) := do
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
        let _ ← child.wait
        pure none
      else
        IO.sleep 10
        loop used now

/-- コマンドを動かす -/
def run (cmd : String) (args : Array String) (cwd : Option System.FilePath := none)
    (timeoutMs : Nat := 60000) (env : Array (String × Option String) := #[]) : IO ProcOut := do
  let child ← IO.Process.spawn {
    cmd, args, cwd, env
    stdin := .null, stdout := .piped, stderr := .piped }
  let outT ← IO.asTask (prio := .dedicated) child.stdout.readBinToEnd
  let errT ← IO.asTask (prio := .dedicated) child.stderr.readBinToEnd
  let code ← waitWithBudget child timeoutMs
  let out ← IO.ofExcept (← IO.wait outT)
  let err ← IO.ofExcept (← IO.wait errT)
  pure { code, stdout := decodeLossy out, stderr := decodeLossy err }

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
