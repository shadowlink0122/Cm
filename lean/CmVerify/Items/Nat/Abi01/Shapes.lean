import CmVerify.Gen.Generic

/-!
# 渡し方を調べる型

大きさが16バイトの前後になる構造体を、フィールドの型と並びを変えて並べる。
値の書き方と出力の書き方は、ジェネリクスの検査の表（`CmVerify/Gen/Generic.lean` の `Kind`）を使う。
-/

namespace CmVerify.Items.Nat.Abi01

open CmVerify.Gen.Generic

/-- 値で渡す大きさの上限（バイト数。`docs/architecture/memory/aggregate-copy.md` の「概要」の表） -/
def limit : Nat := 16

/-- 1つの構造体（`fields` は、フィールドの読み書きの式と、`k` 番目の値の書き方） -/
structure Shape where
  kind : Kind
  fields : List (String × (Nat → String))
  deriving Inhabited

namespace Shape

def tag (s : Shape) : String := s.kind.tag

/-- 値で渡す大きさか -/
def small (s : Shape) : Bool := s.kind.size ≤ limit

end Shape

/-- フィールドを並べた構造体 -/
def fields (tag : String) (fs : List Kind) : Shape :=
  { kind := record tag fs, fields := fs.zipIdx.map fun (f, j) => (s!"m{j}", fun k => f.lit (slot k j)) }

/-- ジェネリック構造体 `Pair` の具体化 -/
def generic (tag : String) (a b : Kind) : Shape :=
  { kind := pair tag a b, fields := [("first", fun k => a.lit (slot k 0)), ("second", fun k => b.lit (slot k 1))] }

def inner8 : Kind := record "in8" [int, short]
def inner16 : Kind := record "in16" [long, int]

/-- 値で渡す大きさの構造体（1バイトから16バイト） -/
def smallShapes : List Shape := [
  fields "i8" [tiny], fields "i8x2" [tiny, utiny], fields "i8x3" [tiny, utiny, char], fields "i16" [short], fields "i16i8" [short, tiny],
  fields "i32" [int], fields "f32" [float], fields "i32x2" [int, uint], fields "mix8" [bool, char, short, int], fields "i64" [long], fields "f64" [double],
  fields "i32x3" [int, uint, int], fields "i8i64" [tiny, long], fields "i64i8" [long, tiny], fields "i64x2" [long, ulong], fields "f64x2" [double, double],
  fields "f32x4" [float, float, float, float], fields "i64f64" [long, double], fields "text_int" [text, int], fields "bytes16" [array "arr_b16" utiny 16],
  fields "ints4" [array "arr_i4" int 4], fields "nest16" [inner8, long], generic "pair_i8i64" tiny long]

/-- ポインタで渡す大きさの構造体（17バイトから136バイト。128バイト以上は、代入のコピーの方式が変わる） -/
def largeShapes : List Shape := [
  fields "bytes17" [array "arr_b17" utiny 17], fields "i32x5" [int, uint, int, uint, int], fields "ints5" [array "arr_i5" int 5], fields "i64x2i8" [long, long, tiny],
  fields "i64x3" [long, ulong, long], fields "text2" [text, int, text], fields "nest24" [inner16, tiny], fields "f64x4" [double, double, double, double],
  fields "mix40" [tiny, double, short, long, float], fields "i64x8" (List.replicate 8 long), fields "i64x17" [array "arr_l17" long 17], generic "pair_i64in16" long inner16]

def shapes : List Shape := smallShapes ++ largeShapes

#guard smallShapes.all (·.small) && largeShapes.all fun s => !s.small
-- 境目の前後の大きさがある
#guard [1, 2, 4, 8, 12, 16].all fun n => smallShapes.any fun s => s.kind.size == n
#guard [17, 20, 24, 32, 40, 64, 136].all fun n => largeShapes.any fun s => s.kind.size == n
#guard (CmVerify.Gen.dedup (shapes.map (·.tag))).length == shapes.length

end CmVerify.Items.Nat.Abi01
