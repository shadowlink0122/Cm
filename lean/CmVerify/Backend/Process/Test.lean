import CmVerify.Backend.Process

/-!
# コマンドを動かす関数と、同時に動かす関数の確認

ビルドのときに、次のことを確かめる。

- `run` が、止めたプロセスや残った子プロセスを待ち続けずに返ること、読んだ分の出力を返すこと、出力の量の上限
- `parMap` の結果の順、同時に動く数、待たせ方、例外の扱い
-/

namespace CmVerify.Backend.Process.Test

open CmVerify.Backend

/-- `n` 個の数を2乗する（同時に動いた数が `max jobs 1` 以下だったかどうかと、結果を返す） -/
def squares (jobs n : Nat) : IO (Bool × List Nat) := do
  let running ← IO.mkRef 0
  let peak ← IO.mkRef 0
  let out ← parMap jobs (List.range n) fun k => do
    let now ← running.modifyGet fun r => (r + 1, r + 1)
    peak.modify (max now)
    -- 終わる順が、始める順と違うようにする
    IO.sleep (UInt32.ofNat (3 * ((n - k) % 3)))
    running.modify (· - 1)
    pure (k * k)
  pure ((← peak.get) ≤ max jobs 1, out)

/-- info: (true, [0, 1, 4, 9, 16, 25, 36, 49]) -/
#guard_msgs in #eval squares 3 8
-- 動かすものより多い数、`0`、動かすものが無い場合
/-- info: (true, [0, 1, 4]) -/
#guard_msgs in #eval squares 8 3
/-- info: (true, [0, 1, 4]) -/
#guard_msgs in #eval squares 0 3
/-- info: (true, []) -/
#guard_msgs in #eval squares 3 0

/-- 先頭のものが、残りの全てが終わるのを待つ（残りのものが待たされると、時間切れで `false` になる） -/
def slowHead (jobs n : Nat) : IO (List Bool) := do
  let done ← IO.mkRef 0
  parMap jobs (List.range (n + 1)) fun k => do
    if k != 0 then
      done.modify (· + 1)
      return true
    for _ in [0:2000] do
      if (← done.get) == n then return true
      IO.sleep 5
    return false

/-- info: [true, true, true, true, true, true] -/
#guard_msgs in #eval slowHead 2 5

/-- `stop` で例外を出す（例外の内容と、始めたものを返す） -/
def failing (jobs n stop : Nat) : IO (String × List Nat) := do
  let started ← IO.mkRef []
  try
    let _ ← parMap jobs (List.range n) fun k => do
      started.modify (· ++ [k])
      if k == stop then throw (IO.userError s!"{k} で止める")
    pure ("例外が無い", ← started.get)
  catch e => pure (toString e, ← started.get)

/-- info: ("2 で止める", [0, 1, 2]) -/
#guard_msgs in #eval failing 1 6 2
/-- info: "4 で止める" -/
#guard_msgs in #eval do pure (← failing 3 5 4).1

/-! ## 上限を超えたコマンド -/

#guard byteSize 1000 == "1000バイト"
#guard byteSize (16 * 1024 * 1024) == "16MiB"

/-- 動かした結果の、終了コード、理由、標準出力、知らせの見出しと、8秒より早く返ったかどうか -/
def observe (act : (String → String → IO Unit) → IO ProcOut) :
    IO (Option UInt32 × Option Halt × String × List String × Bool) := do
  let seen ← IO.mkRef #[]
  let start ← IO.monoMsNow
  let r ← act fun label _ => seen.modify (·.push label)
  let quick := (← IO.monoMsNow) - start < 8000
  pure (r.code, if r.halted then some r.halt else none, r.stdout, (← seen.get).toList, quick)

/-- `sh` で `script` を動かす（残す `sleep` は、早く返ったかどうかを決める8秒より長くする） -/
def shell (script : String) (timeoutMs graceMs : Nat) (outputLimit : Nat := 100000) :
    IO (Option UInt32 × Option Halt × String × List String × Bool) :=
  observe fun notice => run "/bin/sh" #["-c", script] (timeoutMs := timeoutMs) (notice := notice) (graceMs := graceMs) (outputLimit := outputLimit)

/-- info: (some 3, none, "hi\n", [], true) -/
#guard_msgs in #eval shell "echo hi; exit 3" 20000 10000
-- 止めた後に、残った `sleep` が出力を持ち続ける
/-- info: (none, some (CmVerify.Backend.Halt.time), "hi\n", ["時間切れ", "出力が閉じられない"], true) -/
#guard_msgs in #eval shell "echo hi; sleep 10; echo x" 2000 300
-- 普通に終わった後に、残った `sleep` が出力を持ち続ける
/-- info: (none, some (CmVerify.Backend.Halt.pipe), "hi", ["出力が閉じられない"], true) -/
#guard_msgs in #eval shell "sleep 10 & printf hi" 20000 300
-- 止める直前に子も止めれば、残るものが無いので、出力はすぐに閉じられる
/-- info: (none, some (CmVerify.Backend.Halt.time), ["時間切れ"], true) -/
#guard_msgs in #eval do
  let (code, halt, _, seen, quick) ← observe fun notice =>
    run "/bin/sh" #["-c", "sleep 10; echo x"] (timeoutMs := 500) (notice := notice) (beforeKill := killChildren)
  pure (code, halt, seen, quick)
-- 出力し続けるものは、量の上限で止め、溜めるのも上限までにする
/-- info: (none, some (CmVerify.Backend.Halt.output 9000), 9000, ["出力が多すぎる"], true) -/
#guard_msgs in #eval do
  let (code, halt, out, seen, quick) ← shell "exec yes" 20000 10000 9000
  pure (code, halt, out.utf8ByteSize, seen, quick)
-- 上限と同じ量なら、全てを順に読む
/-- info: (some 0, none, true, [], true) -/
#guard_msgs in #eval do
  let (code, halt, out, seen, quick) ← shell "i=1000; while [ $i -lt 3000 ]; do echo $i; i=$((i+1)); done" 20000 10000 10000
  pure (code, halt, out == String.join ((List.range 2000).map fun i => s!"{i + 1000}\n"), seen, quick)

-- 止めても終わらないプロセスは実際には作れないので、終わらないものとして見守らせる
/-- info: (none, some (CmVerify.Backend.Halt.time), "hi\n", ["時間切れ", "止めても終わらない"], true) -/
#guard_msgs in #eval observe fun notice => do
  let child ← IO.Process.spawn { cmd := "/bin/sh", args := #["-c", "echo hi; exec sleep 10"], stdin := .null, stdout := .piped, stderr := .piped }
  let limits := { timeoutMs := 2000, graceMs := 300, outputBytes := 1000 }
  supervise (pure none) (pure ()) (← Reader.start child.stdout 1000) (← Reader.start child.stderr 1000) limits notice

end CmVerify.Backend.Process.Test
