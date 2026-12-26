import CmVerify.Backend.Process

/-!
# 同時に動かす関数の確認

ビルドのときに、`parMap` の結果の順、同時に動く数、待たせ方、例外の扱いを確かめる。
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

end CmVerify.Backend.Process.Test
