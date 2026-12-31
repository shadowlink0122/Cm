import CmVerify.Spec.BitSlice

/-!
# `Spec/BitSlice.lean` の定義の確認

文書に書かれた例と、規則から手で決まる例を、定義で計算して確かめる。
小さい幅では、全ての値、範囲、書く値の組について、数としての割り算と余りで求めた値と同じになることも確かめる。
-/

namespace CmVerify.Spec.BitSlice.Test

/-- `x[hi:lo]` を、幅 `r` の型で受け取った値 -/
def range (hi lo r : Nat) (x : BitVec n) : BitVec r := read (hi - lo + 1) r x (BitVec.ofNat 32 lo)

/-- `x[hi:lo] = v;` の後の値（`v` は符号なし） -/
def assign (hi lo : Nat) (x : BitVec n) (v : BitVec m) : BitVec n := write (hi - lo + 1) false x (BitVec.ofNat 32 lo) v

-- `docs/tutorials/ja/basics/operators.md` の例
#guard range 15 8 32 0xABCD#32 == 0xAB#32
#guard assign 3 0 0xABCD#32 0#32 == 0xABC0#32

-- `docs/tutorials/ja/compiler/sv/data.md` の例
#guard range 15 8 8 0xABCD#16 == 0xAB#8
#guard assign 11 4 0xABCD#16 0xFF#8 == 0xAFFD#16
#guard read 4 4 0xABCD#16 (4#32) == 0xC#4
#guard read 4 4 0xABCD#16 (downLow 4 7#32) == 0xC#4

-- 読んだ値は、もとの変数が符号付きでも、符号なしの数として広げる
#guard range 31 0 64 (-1#32) == 4294967295#64
#guard range 7 0 32 (-1#8) == 255#32
-- 狭い型で受け取ると、折り返す
#guard range 8 0 8 0x1FF#32 == 0xFF#8

-- 書く値は、もとの型の符号で、選んだ幅へ広げる
#guard write 16 true 0#32 8#32 (-1#8) == 0xFFFF00#32
#guard write 16 false 0#32 8#32 (0xFF#8) == 0xFF00#32
-- 選んだ幅より上のビットは捨てる
#guard write 4 false 0#32 4#32 0x105#64 == 0x50#32

-- 範囲が収まるかどうか（負の基点は収まらない）
#guard upInside 32 4 (28#32) && !upInside 32 4 (29#32) && !upInside 32 4 (-1#32)
#guard upInside 64 64 (0#8) && !upInside 64 64 (1#8)
#guard downInside 32 4 (31#32) && downInside 32 4 (3#32) && !downInside 32 4 (2#32) && !downInside 32 4 (32#32) && !downInside 32 4 (-1#8)

/-- 幅 `n` の値の、収まる範囲（位置と幅）の全て -/
def places (n : Nat) : List (Nat × Nat) :=
  (List.range n).flatMap fun lo => (List.range (n - lo)).map fun w => (lo, w + 1)

-- 5ビットの値の、全ての値と範囲で、数として割って余りを取った値になる
#guard (List.range 32).all fun x => (places 5).all fun (lo, w) =>
  (read w 8 (BitVec.ofNat 5 x) (BitVec.ofNat 3 lo)).toNat == x / 2 ^ lo % 2 ^ w

-- 4ビットの値の、全ての値、範囲、書く値で、選んだ範囲の数だけが入れ替わる
#guard (List.range 16).all fun x => (places 4).all fun (lo, w) => (List.range 16).all fun v =>
  (write w false (BitVec.ofNat 4 x) (BitVec.ofNat 3 lo) (BitVec.ofNat 4 v)).toNat + x / 2 ^ lo % 2 ^ w * 2 ^ lo
    == x + v % 2 ^ w * 2 ^ lo

end CmVerify.Spec.BitSlice.Test
