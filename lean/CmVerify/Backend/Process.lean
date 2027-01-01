/-!
# 外部のコマンドを動かす

時間と出力の量に上限を付けてコマンドを動かし、標準出力、標準エラー出力、終了コードを返す。
止めたプロセスが終わらなくても、残った子プロセスが出力を閉じなくても、上限と少しの余裕の後に必ず返る。
-/

namespace CmVerify.Backend

/-- コマンドの終わりまでの結果を得られなかった理由 -/
inductive Halt where
  /-- 時間の上限を超えたので止めた -/
  | time
  /-- 出力の量の上限（バイト）を超えたので止めた -/
  | output (limit : Nat)
  /-- 終わった後も、残った子プロセスが出力を閉じない -/
  | pipe
  deriving Repr, BEq, Inhabited

/-- 出力の量の表記 -/
def byteSize (n : Nat) : String := if n < 1024 * 1024 then s!"{n}バイト" else s!"{n / (1024 * 1024)}MiB"

/-- 「実行が」などに続ける表記 -/
def Halt.text : Halt → String
  | .time => "時間切れ"
  | .output limit => s!"出力の上限（{byteSize limit}）を超えた"
  | .pipe => "時間切れ（終わった後も、残った子プロセスが出力を閉じない）"

/-- コマンドの結果 -/
structure ProcOut where
  /-- 終了コード（終わりまでの結果を得られなければ `none`） -/
  code : Option UInt32
  /-- 標準出力（`code` が `none` なら、そこまでに読めた分） -/
  stdout : String
  stderr : String
  /-- `code` が `none` のときの理由 -/
  halt : Halt := .time
  deriving Inhabited

/-- 終わりまでの結果を得られなかったかどうか（出力の量の上限を超えた場合も含む） -/
def ProcOut.halted (o : ProcOut) : Bool := o.code.isNone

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
`check` が値を返すまで、`stepMs` ミリ秒おきに調べる（待った時間が `budgetMs` ミリ秒を超えたら `none`）。

時計が一度に大きく進んだ分は、待った時間に数えない。
機械がスリープすると、起きたときに時計だけが進み、子プロセスは動いていないのに時間切れになってしまうためである。
-/
partial def poll (budgetMs stepMs : Nat) (check : IO (Option α)) : IO (Option α) := do
  loop 0 (← IO.monoMsNow)
where
  loop (used last : Nat) : IO (Option α) := do
    if let some r ← check then return some r
    let now ← IO.monoMsNow
    -- 1回の待ちは短いので、1秒を超えて進んだ分はスリープとみなして切り捨てる
    let used := used + min (now - last) 1000
    if used > budgetMs then return none
    IO.sleep (UInt32.ofNat stepMs)
    loop used now

/-- 読み取りの途中の出力 -/
structure Received where
  /-- 読み終わった固まり（新しいものが先） -/
  chunks : List ByteArray := []
  /-- まだ固まりにしていないバイト（新しいものが先） -/
  tail : List UInt8 := []
  /-- 量の上限を超えたので、読むのをやめたかどうか -/
  full : Bool := false

/-- 読んだ分をつなぐ -/
def Received.bytes (r : Received) : ByteArray :=
  r.tail.foldr (fun b out => out.push b) (r.chunks.foldr (fun c out => out ++ c) .empty)

/-- 1つの固まりのバイト数 -/
def chunkBytes : Nat := 4096

/--
`h` を終わりまで読み、読んだ分をそのつど `got` に入れる（`limit` バイトを超えたら、そこでやめる）。

1バイトずつ読むのは、`read` が、頼んだ数がそろうか出力が閉じられるまで返らず、途中でやめると、届いていた出力が失われるためである。
スレッドの間で共有した配列は、足すたびに全体が写されるので、スレッドの中で固まりにしてから渡す。
-/
partial def receive (h : IO.FS.Handle) (limit : Nat) (got : IO.Ref Received) : IO Unit := loop 0 .empty
where
  loop (size : Nat) (chunk : ByteArray) : IO Unit := do
    let some b := (← h.read 1)[0]? | return
    if size ≥ limit then
      got.modify ({ · with full := true })
      return
    let chunk := chunk.push b
    if chunk.size ≥ chunkBytes then
      got.modify fun r => { r with chunks := chunk :: r.chunks, tail := [] }
      loop (size + 1) .empty
    else
      got.modify fun r => { r with tail := b :: r.tail }
      loop (size + 1) chunk

/-- 出力の1つの流れを読むスレッド -/
structure Reader where
  got : IO.Ref Received
  task : Task (Except IO.Error Unit)

/-- 読み始める -/
def Reader.start (h : IO.FS.Handle) (limit : Nat) : IO Reader := do
  let got ← IO.mkRef {}
  pure { got, task := ← IO.asTask (prio := .dedicated) (receive h limit got) }

/-- コマンドの上限 -/
structure Limits where
  /-- 動かす時間（ミリ秒） -/
  timeoutMs : Nat
  /-- 止めたプロセスの終わりと、終わった後の出力の読み取りを、それぞれ待つ時間（ミリ秒） -/
  graceMs : Nat
  /-- 標準出力と標準エラー出力の、それぞれの量（バイト） -/
  outputBytes : Nat

/--
動いている子プロセスを、終わるまで見守る（上限を超えたら `kill` で止める）。

`notice` には、普通に終わらなかったことの見出しと説明を、起きたときに渡す。
-/
def supervise (tryWait : IO (Option UInt32)) (kill : IO Unit) (out err : Reader) (limits : Limits)
    (notice : String → String → IO Unit) : IO ProcOut := do
  let full : IO Bool := do pure ((← out.got.get).full || (← err.got.get).full)
  let tooMuch := notice "出力が多すぎる" s!"上限 {byteSize limits.outputBytes}"
  let first ← poll limits.timeoutMs 10 do
    if ← full then pure (some none) else pure ((← tryWait).map some)
  let code := first.join
  let mut ended := code.isSome
  if !ended then
    kill
    if first.isSome then tooMuch else notice "時間切れ" s!"{limits.timeoutMs / 1000}秒"
    ended := (← poll limits.graceMs 10 tryWait).isSome
    if !ended then notice "止めても終わらない" s!"{limits.graceMs / 1000}秒待ったので、先へ進む"
  let mut closed := false
  -- 終わらないプロセスは出力も閉じないので、読み取りは待たない
  if ended then
    closed := (← poll limits.graceMs 1 do
      if (← IO.hasFinished out.task) && (← IO.hasFinished err.task) then pure (some ()) else pure none).isSome
    if !closed then
      notice "出力が閉じられない" s!"終わった後に{limits.graceMs / 1000}秒待ったので、先へ進む。残った子プロセスが出力を持っている"
  for r in [out, err] do
    if ← IO.hasFinished r.task then IO.ofExcept r.task.get
  let over ← full
  if over && code.isSome then tooMuch
  pure {
    code := if closed && !over then code else none
    stdout := decodeLossy (← out.got.get).bytes
    stderr := decodeLossy (← err.got.get).bytes
    halt := if over then .output limits.outputBytes else if code.isSome then .pipe else .time }

/--
コマンドを動かす（普通に終わらなかったことは、起きたときに `notice` へ渡す）。

- `outputLimit` は、普段の一番大きい出力（証明の対象のIRの約2MB）より十分に大きくする
- `Ctrl-C` で子プロセスも止まるように、プロセスのグループは分けない（このため、止めるのは直接の子だけで、孫は残ることがある）
- 孫も止めるコマンドには、`beforeKill` に `killChildren` を渡す（`beforeKill` は、上限を超えて止める直前に、子のプロセス番号を渡して呼ぶ）
-/
def run (cmd : String) (args : Array String) (cwd : Option System.FilePath := none)
    (timeoutMs : Nat := 60000) (env : Array (String × Option String) := #[])
    (notice : String → String → IO Unit := fun _ _ => pure ())
    (graceMs : Nat := 10000) (outputLimit : Nat := 16 * 1024 * 1024)
    (beforeKill : UInt32 → IO Unit := fun _ => pure ()) : IO ProcOut := do
  let child ← IO.Process.spawn {
    cmd, args, cwd, env
    stdin := .null, stdout := .piped, stderr := .piped }
  let out ← Reader.start child.stdout outputLimit
  let err ← Reader.start child.stderr outputLimit
  let kill := do
    -- 終わったプロセスの番号は、別のプロセスに使われることがある
    if (← child.tryWait).isNone then beforeKill child.pid
    child.kill
  supervise child.tryWait kill out err { timeoutMs, graceMs, outputBytes := outputLimit } notice

/--
プロセス `pid` の直接の子を止める（できなくても、例外にしない）。
調べてから止めるまでの間に新しい子を作らないように、先に `pid` を一時停止するので、この後に `pid` も止める。
-/
def killChildren (pid : UInt32) : IO Unit := do
  let script := "kill -STOP \"$1\" && pkill -KILL -P \"$1\""
  let _ ← (run "/bin/sh" #["-c", script, "sh", toString pid] (timeoutMs := 5000) (graceMs := 1000)).toBaseIO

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
