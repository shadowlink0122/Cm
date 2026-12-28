import CmVerify.Spec.Enum
import CmVerify.Witness

/-!
# `Spec/Enum.lean` の定義の確認

`Spec/Enum.lean` の定義を、ビルドのときに次の方法で確かめる。

- チュートリアル（`docs/tutorials/ja/types/enums.md`）と仕様書（`docs/design/CANONICAL_SPEC.md` の6.2節）に書かれた例
- 規則から手で決まる例（値を省いたバリアント、負の値、`int` の範囲の両端、狭い型と広い型への変換）
- 8ビットの全ての値について、バリアントの値かどうかの判定が、数として比べた結果と同じであること
- 全ての値について成り立つ性質（`int` との変換がビット列を変えないこと、バリアントの値からの変換が必ず規定されること）の定理
-/

namespace CmVerify.Spec.Enum.Test

open CmVerify.Spec

/-- 値を規定していて、符号付きの数として読んだ値が `v` である -/
def gives (r : Res (BitVec w)) (v : Int) : Bool := !r.panic && !r.unspec && r.val.toInt == v

/-- 値を規定していて、符号なしの数として読んだ値が `v` である -/
def givesNat (r : Res (BitVec w)) (v : Nat) : Bool := !r.panic && !r.unspec && r.val.toNat == v

/-- 値を規定しない（実行時エラーにはしない） -/
def unspecified (r : Res (BitVec w)) : Bool := !r.panic && r.unspec

/-- `int` の値のビット列 -/
def i (v : Int) : BitVec 32 := BitVec.ofInt 32 v

/-- チュートリアルの `Direction { North, East, South = 10, West }` の値 -/
def direction : List Int := assign [none, none, some 10, none]

/-- `Level { Low = -5, Mid, High = 100 }` の値 -/
def level : List Int := assign [some (-5), none, some 100]

/-- `int` の範囲の両端と、狭い型の境目の値を持つenumの値 -/
def edge : List Int :=
  assign [some (-2147483648), none, some (-1), none, none, some 255, none, some 32768, some 65536, some 2147483647]

-- チュートリアルの「Enum型の定義」: 値を全て省いた `Status { Ok, Error, Pending }` は、`0` から順に割り当てられる
#guard assign [none, none, none] == [0, 1, 2]
-- チュートリアルの「値の指定とオートインクリメント」: `Color { Red = 1, Green = 2, Blue = 4 }`
#guard assign [some 1, some 2, some 4] == [1, 2, 4]
-- 同じ節: `Direction` の注釈は、`North` が `0`、`East` が `1`、`West` が `11 (10 + 1)`
#guard direction == [0, 1, 10, 11]
-- チュートリアルの「ネスト型宣言」と仕様書の6.2節: `Category { A = 5, B }` は `5` と `6`、`Sub { MEM = 10, REG }` は `10` と `11`
#guard assign [some 5, none] == [5, 6]
#guard assign [some 10, none] == [10, 11]
-- 仕様書の6.2節: `Mode { FAST, SLOW }` は、値を全て省いている
#guard assign [none, none] == [0, 1]

-- バリアントが無ければ、値も無い
#guard assign [] == []
-- 値を書いたバリアントの次は、その値に `1` を足した値になる（負の値からも同じ）
#guard level == [-5, -4, 100]
#guard assign [some (-1), none, none] == [-1, 0, 1]
-- 省いた値は、それまでの最大の値ではなく、前の値から決まる
#guard assign [some 30, some 20, some 10, none] == [30, 20, 10, 11]
-- 値を書いたバリアントは、前のバリアントの値に左右されない
#guard assign [none, some 7, none, some 3, none] == [0, 7, 8, 3, 4]
-- 最後だけ書いた宣言と、最初だけ書いた宣言
#guard assign [none, none, some 7] == [0, 1, 7]
#guard assign [some 3, none, none] == [3, 4, 5]
-- `int` の範囲の両端
#guard edge == [-2147483648, -2147483647, -1, 0, 1, 255, 256, 32768, 65536, 2147483647]

-- `int` に収まる値
#guard fits (-2147483648) && fits 2147483647 && fits 0
#guard !fits (-2147483649) && !fits 2147483648
#guard edge.all fits

-- ビット列
#guard bits level == [4294967291#32, 4294967292#32, 100#32]
#guard width == 32

-- チュートリアル: `Direction::North as int` は `0`、`Direction::South as int` は `10`
#guard gives (toInt (bits direction) 32 (i 0)) 0
#guard gives (toInt (bits direction) 32 (i 10)) 10
-- チュートリアル: `Category::A as int` は `5`、`Category::Sub::MEM as int` は `10`
#guard gives (toInt (bits (assign [some 5, none])) 32 (i 5)) 5
#guard gives (toInt (bits (assign [some 10, none])) 32 (i 10)) 10

-- `int` への変換は、値をそのまま返す
#guard level.all fun v => gives (toInt (bits level) 32 (i v)) v
#guard edge.all fun v => gives (toInt (bits edge) 32 (i v)) v
-- `long` への変換は、符号を保って広げる
#guard level.all fun v => gives (toInt (bits level) 64 (i v)) v
#guard edge.all fun v => gives (toInt (bits edge) 64 (i v)) v
-- 符号なしの型への変換は、`int` の値を2の補数で読み替える（10.3節の「2の補数ラップ」）
#guard givesNat (toInt (bits level) 32 (i (-5))) 4294967291
#guard givesNat (toInt (bits level) 64 (i (-5))) 18446744073709551611
#guard givesNat (toInt (bits level) 8 (i (-5))) 251
#guard givesNat (toInt (bits level) 16 (i (-5))) 65531
-- 狭い型への変換は、下位のビットだけを残す
#guard gives (toInt (bits edge) 8 (i 255)) (-1)
#guard givesNat (toInt (bits edge) 8 (i 255)) 255
#guard gives (toInt (bits edge) 8 (i 256)) 0
#guard gives (toInt (bits edge) 16 (i 32768)) (-32768)
#guard givesNat (toInt (bits edge) 16 (i 32768)) 32768
#guard gives (toInt (bits edge) 16 (i 65536)) 0
#guard gives (toInt (bits edge) 8 (i 2147483647)) (-1)
#guard gives (toInt (bits edge) 16 (i (-2147483648))) 0
#guard givesNat (toInt (bits edge) 32 (i (-2147483648))) 2147483648
-- どのバリアントの値でもないビット列からの変換は、規定しない
#guard unspecified (toInt (bits level) 32 (i 99))
#guard unspecified (toInt (bits direction) 64 (i 2))
#guard unspecified (toInt (bits []) 32 (i 0))

-- バリアントの値と同じ `int` の値は、そのバリアントになる
#guard level.all fun v => gives (ofInt (bits level) true (i v)) v
#guard edge.all fun v => gives (ofInt (bits edge) true (i v)) v
-- どのバリアントの値でもない整数からの変換は、規定しない
#guard unspecified (ofInt (bits level) true (i 99))
#guard unspecified (ofInt (bits level) true (i (-6)))
#guard unspecified (ofInt (bits direction) true (i 2))
-- 狭い型の値は、その型の数としての値で比べる
#guard gives (ofInt (bits level) true (BitVec.ofInt 8 (-5))) (-5)
#guard gives (ofInt (bits level) false (BitVec.ofNat 8 100)) 100
-- `utiny` の `251` は、`tiny` の `-5` と同じビット列だが、値が `-5` のバリアントではない
#guard unspecified (ofInt (bits level) false (BitVec.ofNat 8 251))
-- `utiny` の `255` は、値が `255` のバリアントになる（`-1` のバリアントではない）
#guard gives (ofInt (bits edge) false (BitVec.ofNat 8 255)) 255
#guard gives (ofInt (bits edge) true (BitVec.ofInt 8 (-1))) (-1)
#guard gives (ofInt (bits edge) false (BitVec.ofNat 16 32768)) 32768
#guard unspecified (ofInt (bits edge) true (BitVec.ofInt 16 (-32768)))
-- `uint` の `4294967291` は、値が `-5` のバリアントではない
#guard unspecified (ofInt (bits level) false (BitVec.ofNat 32 4294967291))
#guard gives (ofInt (bits level) false (BitVec.ofNat 32 100)) 100
-- `uint` の `2147483648` は、`int` の最小値のバリアントではない
#guard unspecified (ofInt (bits edge) false (BitVec.ofNat 32 2147483648))
#guard gives (ofInt (bits edge) false (BitVec.ofNat 32 2147483647)) 2147483647
-- 広い型の値は、`int` に収まり、バリアントの値と同じときだけ規定する
#guard gives (ofInt (bits level) true (BitVec.ofInt 64 (-5))) (-5)
#guard gives (ofInt (bits edge) true (BitVec.ofInt 64 (-2147483648))) (-2147483648)
#guard unspecified (ofInt (bits level) true (BitVec.ofInt 64 4294967396))
#guard unspecified (ofInt (bits level) true (BitVec.ofInt 64 4294967291))
#guard unspecified (ofInt (bits edge) true (BitVec.ofInt 64 2147483648))
#guard gives (ofInt (bits level) false (BitVec.ofNat 64 100)) 100
#guard unspecified (ofInt (bits level) false (BitVec.ofNat 64 18446744073709551611))

-- 8ビットの全ての値について、バリアントの値かどうかは、数として比べた結果と同じである
#guard [level, edge, direction].all fun vals => (List.range 256).all fun n =>
  known true (bits vals) (BitVec.ofNat 8 n) == vals.contains (BitVec.ofNat 8 n).toInt &&
  known false (bits vals) (BitVec.ofNat 8 n) == vals.contains (Int.ofNat n)
-- 16ビットの境目の近くでも同じである
#guard [32766, 32767, 32768, 32769, 65534, 65535, 0, 1, 255, 256].all fun n =>
  known true (bits edge) (BitVec.ofNat 16 n) == edge.contains (BitVec.ofNat 16 n).toInt &&
  known false (bits edge) (BitVec.ofNat 16 n) == edge.contains (Int.ofNat n)
-- `int` の値は、ビット列が同じときだけ等しい
#guard [-2147483648, -5, -4, -1, 0, 1, 99, 100, 2147483647].all fun (v : Int) =>
  known true (bits level) (i v) == level.contains v && known true (bits edge) (i v) == edge.contains v

-- バリアントの番号
#guard index level (-4) == some 1
#guard index level 100 == some 2
#guard index level 99 == none
#guard index direction 11 == some 3

/-- `int` への変換は、enumの値のビット列をそのまま返す -/
theorem toInt_int (vals : List (BitVec 32)) (x : BitVec 32) : (toInt vals 32 x).val = x := by
  simp [toInt, Spec.Int.cast]

/-- `int` からの変換は、値のビット列をそのまま持つ -/
theorem ofInt_int (vals : List (BitVec 32)) (x : BitVec 32) : (ofInt vals true x).val = x := by
  simp [ofInt, Spec.Int.cast]

/-- enumの値を `int` へ変換してenumへ戻すと、元の値になり、規定するかどうかも変わらない -/
theorem round_enum (vals : List (BitVec 32)) (x : BitVec 32) :
    (ofInt vals true (toInt vals 32 x).val).val = x ∧
    (ofInt vals true (toInt vals 32 x).val).unspec = (toInt vals 32 x).unspec := by
  simp [toInt, ofInt, Spec.Int.cast]

/-- 変換は、実行時エラーにならない -/
theorem no_panic (vals : List (BitVec 32)) (wd : Nat) (x : BitVec 32) (s : Bool) (a : BitVec ws) :
    (toInt vals wd x).panic = false ∧ (ofInt vals s a).panic = false := by
  simp [toInt, ofInt]

/-- `int` の同じビット列は、数として等しい -/
theorem same_refl (x : BitVec 32) : same true x x = true := by
  simp [same]

/-- バリアントの値は、どれも、バリアントの値として判定される -/
theorem known_of_mem (vals : List (BitVec 32)) (x : BitVec 32) (h : x ∈ vals) : known true vals x = true := by
  induction vals with
  | nil => cases h
  | cons v rest ih =>
    cases h with
    | head => simp [known, same_refl]
    | tail _ h' => simp [known, ih h']

witness known_of_mem [1#32] 1#32 (.head _)

/-- バリアントの値からの変換は、どの幅の型へも、必ず規定される -/
theorem toInt_specified (vals : List (BitVec 32)) (wd : Nat) (x : BitVec 32) (h : x ∈ vals) :
    (toInt vals wd x).unspec = false := by
  simp [toInt, known_of_mem vals x h]

witness toInt_specified [1#32] 32 1#32 (.head _)

end CmVerify.Spec.Enum.Test
