import CmVerify.Spec.Step

/-!
# `Spec/Step.lean` の定義の確認

`Spec/Step.lean` の定義を、ビルドのときに次の方法で確かめる。

- チュートリアル（`docs/tutorials/ja/basics/operators.md` の「インクリメント/デクリメント」）に書かれた例
- 規則から手で決まる例（型の境界の値、桁上がり、丸め、ゼロの符号、無限大、NaN、`ufloat` と `udouble`）
- 4ビットと6ビットの幅での、全ての値についての確認
- Leanを動かしている機械の浮動小数の演算との比較（定義の書き間違いを見つけるためのもので、定義の根拠にはしない）
  - `float` は、単精度で演算した値と、倍精度で演算してから単精度へ丸めた値の両方と比べる
-/

namespace CmVerify.Spec.Step.Test

open CmVerify.Spec
open CmVerify.Spec.Float (binary32 binary64 ofRat)

/-- 値を規定していて、その値が `v` である -/
def gives [BEq α] (r : Res α) (v : α) : Bool := !r.panic && !r.unspec && r.val == v

/-- 値を規定しない（実行時エラーにはしない） -/
def unspecified (r : Res α) : Bool := !r.panic && r.unspec

/-- 倍精度のビット列（分子と分母で値を渡す） -/
def d (num : Int) (den : Nat := 1) : Nat := ofRat binary64 num den false

/-- 単精度のビット列 -/
def f (num : Int) (den : Nat := 1) : Nat := ofRat binary32 num den false

-- 演算子の表記と式の形
#guard Dir.all.map Dir.symbol == ["++", "--"]
#guard expr .pre .inc "x" == "++x"
#guard expr .pre .dec "x" == "--x"
#guard expr .post .inc "x" == "x++"
#guard expr .post .dec "x" == "x--"
#guard expr .post .inc "(*p)" == "(*p)++"
#guard expr .pre .dec "c.v" == "--c.v"

-- チュートリアルの後置の例: `int i = 5; int a = i++;` は `a = 5, i = 6`、続く `int b = i--;` は `b = 6, i = 5`
#guard gives (intValueOf .post .inc .int 5) 5
#guard gives (intStoredOf .inc .int 5) 6
#guard gives (intValueOf .post .dec .int 6) 6
#guard gives (intStoredOf .dec .int 6) 5

-- チュートリアルの前置の例: `int i = 5; int a = ++i;` は `a = 6, i = 6`、続く `int b = --i;` は `b = 5, i = 5`
#guard gives (intValueOf .pre .inc .int 5) 6
#guard gives (intStoredOf .inc .int 5) 6
#guard gives (intValueOf .pre .dec .int 6) 5
#guard gives (intStoredOf .dec .int 6) 5

-- 全ての整数の型で、`1` を足し、`1` を引く
#guard IntTy.arith.all fun t => gives (intStoredOf .inc t 41) 42 && gives (intStoredOf .dec t 41) 40
#guard IntTy.arith.all fun t => gives (intValueOf .pre .inc t 41) 42 && gives (intValueOf .pre .dec t 41) 40
#guard IntTy.arith.all fun t => gives (intValueOf .post .inc t 41) 41 && gives (intValueOf .post .dec t 41) 41

-- ゼロをまたぐ（符号付きの型）
#guard gives (intStoredOf .inc .tiny (-1)) 0
#guard gives (intStoredOf .dec .tiny 0) (-1)
#guard gives (intStoredOf .dec .long 0) (-1)
#guard gives (intStoredOf .inc .long (-1)) 0

-- 桁上がりと桁借りが、型の幅の全体に届く
#guard gives (intStoredOf .inc .ushort 255) 256
#guard gives (intStoredOf .dec .ushort 256) 255
#guard gives (intStoredOf .inc .long 4294967295) 4294967296
#guard gives (intStoredOf .dec .long 4294967296) 4294967295
#guard gives (intStoredOf .dec .long (-4294967296)) (-4294967297)
#guard gives (intStoredOf .inc .ulong 9223372036854775807) 9223372036854775808
#guard gives (intStoredOf .dec .ulong 9223372036854775808) 9223372036854775807
#guard gives (intStoredOf .inc .uint 2147483647) 2147483648
#guard gives (intStoredOf .inc .utiny 127) 128

-- 型の最大値のすぐ下と、最小値のすぐ上は、値を規定する
#guard IntTy.arith.all fun t => gives (intStoredOf .inc t (t.maxVal - 1)) t.maxVal
#guard IntTy.arith.all fun t => gives (intStoredOf .dec t (t.minVal + 1)) t.minVal
#guard IntTy.arith.all fun t => gives (intStoredOf .dec t t.maxVal) (t.maxVal - 1)
#guard IntTy.arith.all fun t => gives (intStoredOf .inc t t.minVal) (t.minVal + 1)

-- 型の最大値への `++` と、最小値への `--` は、`+` と `-` のあふれと同じく規定しない
#guard IntTy.arith.all fun t => unspecified (intStoredOf .inc t t.maxVal)
#guard IntTy.arith.all fun t => unspecified (intStoredOf .dec t t.minVal)
#guard IntTy.arith.all fun t => unspecified (intValueOf .pre .inc t t.maxVal)
#guard IntTy.arith.all fun t => unspecified (intValueOf .pre .dec t t.minVal)

-- 後置の式の値は、演算があふれる場合でも、演算の前の値に決まる
#guard IntTy.arith.all fun t => gives (intValueOf .post .inc t t.maxVal) t.maxVal
#guard IntTy.arith.all fun t => gives (intValueOf .post .dec t t.minVal) t.minVal

/-- 幅 `w` の全てのビット列 -/
def allBits (w : Nat) : List (BitVec w) := (List.range (2 ^ w)).map (BitVec.ofNat w)

/-- 数としての値（符号付きは2の補数で読む） -/
def num (s : Bool) (a : BitVec w) : Int := valueOf s a

/-- 幅 `w` の型の範囲に収まるかどうか -/
def fits (s : Bool) (w : Nat) (x : Int) : Bool :=
  if s then -(2 ^ (w - 1) : Int) ≤ x && x < (2 ^ (w - 1) : Int) else 0 ≤ x && x < (2 ^ w : Int)

/--
幅 `w` の全ての値について、次のことを確かめる。

- 対象に入る値は、`Spec.Int.binop` の、同じ型の `1` との `+` と `-` と同じである
- 数として `1` を足した値（引いた値）が型の範囲に収まれば、その値に決まり、収まらなければ規定しない
- 規定しない場合に入れてある値は、2の補数で折り返した値である
- 前置の式の値は対象に入る値と同じで、後置の式の値は演算の前の値である
- 実行時エラーにはならない
-/
def exhaustive (w : Nat) : Bool :=
  [true, false].all fun s => (allBits w).all fun a =>
    Dir.all.all fun dir =>
      let r := intStored dir s a
      let delta : Int := if dir == .inc then 1 else -1
      let want := num s a + delta
      let viaBinop := Int.binop (if dir == .inc then .add else .sub) s a 1#w
      r.panic == false &&
      r.unspec == viaBinop.unspec && r.val == viaBinop.val &&
      r.unspec == !fits s w want &&
      r.val == BitVec.ofInt w want &&
      (intValue .pre dir s a).unspec == r.unspec && (intValue .pre dir s a).val == r.val &&
      gives (intValue .post dir s a) a

#guard exhaustive 4
#guard exhaustive 6

-- `++` の後に `--` を行うと、あふれない限り元の値に戻る
#guard [true, false].all fun s => (allBits 6).all fun a =>
  let up := intStored .inc s a
  up.unspec || gives (intStored .dec s up.val) a

-- 浮動小数: `1.0` を足し、`1.0` を引く
#guard floatOne binary64 == 0x3FF0000000000000
#guard floatOne binary32 == 0x3F800000
#guard gives (floatStored .inc binary64 false (d 3 2)) (d 5 2)          -- 1.5 は 2.5 へ
#guard gives (floatStored .dec binary64 false (d 3 2)) (d 1 2)          -- 1.5 は 0.5 へ
#guard gives (floatStored .inc binary32 false (f 3 2)) (f 5 2)
#guard gives (floatStored .dec binary32 false (f (-1) 2)) (f (-3) 2)    -- -0.5 は -1.5 へ
#guard gives (floatValue .pre .inc binary64 false (d 3 2)) (d 5 2)
#guard gives (floatValue .post .inc binary64 false (d 3 2)) (d 3 2)
#guard gives (floatValue .post .dec binary32 false (f 3 2)) (f 3 2)

-- ゼロの符号（`-0.0` に足すと `1.0`、ちょうどゼロになる差は `+0.0`）
#guard gives (floatStored .inc binary64 false 0x8000000000000000) (d 1)
#guard gives (floatStored .dec binary64 false 0x8000000000000000) (d (-1))
#guard gives (floatStored .inc binary64 false (d (-1))) 0x0
#guard gives (floatStored .dec binary64 false (d 1)) 0x0
#guard gives (floatStored .inc binary32 false 0x80000000) (f 1)
#guard gives (floatStored .dec binary32 false (f 1)) 0x0

-- 丸め（最も近い値、同じ近さなら偶数）
#guard gives (floatStored .inc binary64 false (d (2 ^ 53))) (d (2 ^ 53))             -- 2^53 + 1 は 2^53 へ（値が変わらない）
#guard gives (floatStored .inc binary64 false (d (2 ^ 53 + 2))) (d (2 ^ 53 + 4))     -- 2^53 + 3 は 2^53 + 4 へ
#guard gives (floatStored .dec binary64 false (d (2 ^ 53))) (d (2 ^ 53 - 1))         -- 2^53 - 1 は正確に表せる
#guard gives (floatStored .dec binary64 false (d (2 ^ 53 + 2))) (d (2 ^ 53))         -- 2^53 + 1 は 2^53 へ
#guard gives (floatStored .inc binary64 false (d (2 ^ 54))) (d (2 ^ 54))
#guard gives (floatStored .dec binary64 false (d (2 ^ 54))) (d (2 ^ 54))
#guard gives (floatStored .inc binary32 false (f (2 ^ 24))) (f (2 ^ 24))             -- 単精度では 2^24 + 1 が 2^24 へ
#guard gives (floatStored .inc binary32 false (f (2 ^ 24 + 2))) (f (2 ^ 24 + 4))
#guard gives (floatStored .dec binary32 false (f (2 ^ 24))) (f (2 ^ 24 - 1))
#guard gives (floatStored .inc binary32 false (f (2 ^ 23))) (f (2 ^ 23 + 1))
#guard gives (floatStored .inc binary64 false (d 1 10)) 0x3FF199999999999A           -- 0.1 + 1 は 1.1 に最も近い値へ
#guard gives (floatStored .inc binary64 false 0x3FEFFFFFFFFFFFFF) (d 2)              -- 1 のすぐ下の値 + 1 は 2 へ
#guard gives (floatStored .inc binary64 false 0x3FF0000000000001) (d 2)              -- 1 のすぐ上の値 + 1 は 2 へ

-- 非正規化数と、最大の有限の値
#guard gives (floatStored .inc binary64 false 0x1) (d 1)
#guard gives (floatStored .dec binary64 false 0x1) (d (-1))
#guard gives (floatStored .inc binary64 false 0x8000000000000001) (d 1)
#guard gives (floatStored .inc binary32 false 0x007FFFFF) (f 1)
#guard gives (floatStored .inc binary64 false 0x7FEFFFFFFFFFFFFF) 0x7FEFFFFFFFFFFFFF  -- 最大の有限の値は変わらない
#guard gives (floatStored .dec binary64 false 0xFFEFFFFFFFFFFFFF) 0xFFEFFFFFFFFFFFFF
#guard gives (floatStored .inc binary32 false 0x7F7FFFFF) 0x7F7FFFFF

-- 無限大は変わらず、NaNはNaNのままである
#guard gives (floatStored .inc binary64 false 0x7FF0000000000000) 0x7FF0000000000000
#guard gives (floatStored .dec binary64 false 0x7FF0000000000000) 0x7FF0000000000000
#guard gives (floatStored .inc binary64 false 0xFFF0000000000000) 0xFFF0000000000000
#guard gives (floatStored .dec binary32 false 0xFF800000) 0xFF800000
#guard Float.isNaN binary64 (floatStored .inc binary64 false 0x7FF8000000000000).val
#guard Float.isNaN binary64 (floatStored .dec binary64 false 0xFFF8000000000001).val
#guard Float.isNaN binary32 (floatStored .inc binary32 false 0x7FC00000).val
#guard Float.isNaN binary64 (floatValue .post .inc binary64 false 0x7FF8000000000000).val

-- `ufloat` と `udouble`: 負でない値は同じ形式の値として演算し、結果が負になる場合は規定しない
#guard gives (floatStored .inc binary64 true (d 3 2)) (d 5 2)
#guard gives (floatStored .dec binary64 true (d 3 2)) (d 1 2)
#guard gives (floatStored .dec binary64 true (d 1)) 0x0
#guard gives (floatStored .inc binary32 true 0x0) (f 1)
#guard unspecified (floatStored .dec binary64 true (d 1 2))             -- 0.5 - 1 は負になる
#guard unspecified (floatStored .dec binary32 true 0x0)                 -- 0 - 1 は負になる
#guard unspecified (floatStored .dec binary64 true 0x1)
#guard unspecified (floatStored .inc binary64 true (d (-1)))            -- 演算の前の値が負
#guard unspecified (floatValue .pre .dec binary32 true (f 1 2))
#guard gives (floatValue .post .dec binary32 true (f 1 2)) (f 1 2)      -- 後置の式の値は、演算の前の値
#guard unspecified (floatValue .post .inc binary64 true (d (-1)))
-- `float` と `double` は、負の値も規定する
#guard gives (floatStored .dec binary64 false (d 1 2)) (d (-1) 2)

/-- 比較に使う疑似乱数（64ビットの線形合同法） -/
def next (s : Nat) : Nat := (s * 6364136223846793005 + 1442695040888963407) % 2 ^ 64

/-- 定義の結果が、機械の結果と同じかどうか（NaNは、NaNであることだけを比べる） -/
def same64 (x : Nat) (y : Float) : Bool :=
  if y.isNaN then Float.isNaN binary64 x else x == y.toBits.toNat

/-- 定義の結果が、機械の結果と同じかどうか（`float`） -/
def same32 (x : Nat) (y : Float32) : Bool :=
  if y.isNaN then Float.isNaN binary32 x else x == y.toBits.toNat

/-- 疑似乱数のビット列（4回に1回は、`1.0` を足すと丸めが起きる大きさの値にする） -/
def sample (s width fw bias : Nat) : Nat :=
  let raw := (s / 2 ^ 8) % 2 ^ width
  if s % 4 == 0 then (raw / 2 ^ (width - 1)) * 2 ^ (width - 1) + (bias + fw - 2 + (s / 4) % 5) * 2 ^ fw + raw % 2 ^ fw
  else raw

/-- `double` の `++` と `--` が、機械の `x + 1.0` と `x - 1.0` と違った数 -/
def mismatches64 (n seed : Nat) : Nat := Id.run do
  let mut s := seed
  let mut bad := 0
  for _ in [0:n] do
    s := next s
    let a := sample s 64 52 1023
    let fa := Float.ofBits a.toUInt64
    if !same64 (floatStored .inc binary64 false a).val (fa + 1.0) then bad := bad + 1
    if !same64 (floatStored .dec binary64 false a).val (fa - 1.0) then bad := bad + 1
  return bad

/-- `float` の `++` と `--` が、機械の `x + 1.0` と `x - 1.0` と違った数 -/
def mismatches32 (n seed : Nat) : Nat := Id.run do
  let mut s := seed
  let mut bad := 0
  for _ in [0:n] do
    s := next s
    let a := sample s 32 23 127
    let fa := Float32.ofBits a.toUInt32
    if !same32 (floatStored .inc binary32 false a).val (fa + 1.0) then bad := bad + 1
    if !same32 (floatStored .dec binary32 false a).val (fa - 1.0) then bad := bad + 1
  return bad

#guard mismatches64 3000 5 == 0
#guard mismatches32 3000 7 == 0

/--
`float` の `++` と `--` が、倍精度で `1.0` を足し引きしてから単精度へ丸めた値と違った数。
定義は単精度の `1.0` との演算にしているが、倍精度を経由する読み方でも同じ値になることを確かめる。
-/
def mismatches32ViaDouble (n seed : Nat) : Nat := Id.run do
  let mut s := seed
  let mut bad := 0
  for _ in [0:n] do
    s := next s
    let a := sample s 32 23 127
    let wide := (Float32.ofBits a.toUInt32).toFloat
    if !same32 (floatStored .inc binary32 false a).val (wide + 1.0).toFloat32 then bad := bad + 1
    if !same32 (floatStored .dec binary32 false a).val (wide - 1.0).toFloat32 then bad := bad + 1
  return bad

#guard mismatches32ViaDouble 3000 11 == 0

/-- `int` の `for (int i = start; i < stop; i++)` で、本体が見る値の並び -/
def intUp (start stop : Int) : Option (List Int) :=
  (forValues (fun (i : BitVec 32) => Int.cmp .lt true i (BitVec.ofInt 32 stop)) (intStored .inc true) 20
    (BitVec.ofInt 32 start)).map (·.map BitVec.toInt)

/-- `int` の `for (int i = start; i > stop; i--)` で、本体が見る値の並び -/
def intDown (start stop : Int) : Option (List Int) :=
  (forValues (fun (i : BitVec 32) => Int.cmp .gt true i (BitVec.ofInt 32 stop)) (intStored .dec true) 20
    (BitVec.ofInt 32 start)).map (·.map BitVec.toInt)

-- チュートリアルの `for (int i = 0; i < 5; i++)` は、本体を `0` から `4` で実行する
#guard intUp 0 5 == some [0, 1, 2, 3, 4]
#guard intDown 2 (-2) == some [2, 1, 0, -1]
-- 条件が最初から偽なら、本体を実行しない
#guard intUp 5 5 == some []
#guard intUp 7 5 == some []
-- 型の最大値の手前で終わる範囲は、あふれない
#guard intUp 2147483645 2147483647 == some [2147483645, 2147483646]
-- 上限までに終わらない範囲は、並びが決まらない
#guard intUp 0 100 == none
-- 更新式があふれる範囲は、並びが決まらない
#guard (forValues (fun (i : BitVec 8) => Int.cmp .le true i 127#8) (intStored .inc true) 20 125#8) == none

-- 浮動小数の `for (double x = 0.5; x < 3.0; x++)` は、本体を `0.5`、`1.5`、`2.5` で実行する
#guard forValues (fun x => Float.lt binary64 x (d 3)) (floatStored .inc binary64 false) 20 (d 1 2) ==
  some [d 1 2, d 3 2, d 5 2]
-- `1.0` を足しても値が変わらない大きさでは、上限までに終わらない
#guard forValues (fun x => Float.lt binary64 x (d (2 ^ 54))) (floatStored .inc binary64 false) 20 (d (2 ^ 53)) == none

end CmVerify.Spec.Step.Test
