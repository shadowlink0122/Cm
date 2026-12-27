import CmVerify.Gen.Foreign

/-!
# Cと受け渡しする構造体

構造体の形を、フィールドの並び（入れ子の構造体と固定長配列を含む）で表し、Cmの宣言と値、Cの宣言と値を、同じ表から作る。
フィールドの型と、記録の仕方は `CmVerify/Gen/Foreign.lean` にある。
-/

namespace CmVerify.Items.Nat.Abi02

open CmVerify.Gen.Generic (Kind record slot)
open CmVerify.Gen.Foreign

/-- 構造体のフィールド -/
inductive Part where
  | leaf (l : Leaf)
  | struct (tag : String) (ps : List Part)
  | array (tag : String) (p : Part) (n : Nat)
  deriving Inhabited

namespace Part

/-- Cmの側の表（`CmVerify/Gen/Generic.lean`） -/
partial def kind : Part → Kind
  | leaf l => l.kind
  | struct tag ps => record tag (ps.map kind)
  | array tag p n => Gen.Generic.array tag p.kind n

/-- 番号 `k` の値の、中にある全ての値（式の後ろに付ける場所、型、番号） -/
partial def leaves (path : String) (k : Nat) : Part → List (String × Leaf × Nat)
  | leaf l => [(path, l, k)]
  | struct _ ps => ps.zipIdx.flatMap fun (p, j) => leaves s!"{path}.m{j}" (slot k j) p
  | array _ p n => (List.range n).flatMap fun i => leaves s!"{path}[{i}]" (slot k i) p

/-- Cの型の名前と、名前の後ろに書く要素数 -/
def cType : Part → String × String
  | leaf l => (l.c, "")
  | struct tag _ => (s!"St_{tag}", "")
  | array _ (leaf l) n => (l.c, s!"[{n}]")
  | array _ (struct tag _) n => (s!"St_{tag}", s!"[{n}]")
  | array _ (array _ _ _) _ => ("", "")

/-- Cの構造体の宣言（中の構造体を先に宣言する） -/
partial def cDecls : Part → List String
  | leaf _ => []
  | array _ p _ => cDecls p
  | struct tag ps => ps.flatMap cDecls ++ [s!"typedef struct \{ {" ".intercalate (ps.zipIdx.map fun (p, j) => s!"{p.cType.1} m{j}{p.cType.2};")} } St_{tag};"]

end Part

/-- 1つの構造体の形 -/
structure Shape where
  tag : String
  fields : List Part
  deriving Inhabited

namespace Shape

def part (s : Shape) : Part := .struct s.tag s.fields
def kind (s : Shape) : Kind := s.part.kind
def cName (s : Shape) : String := s!"St_{s.tag}"

/-- `x` の全ての値を記録するCの文 -/
def notes (s : Shape) (x : String) : String := " ".intercalate ((s.part.leaves x 0).map fun (e, l, _) => s!"note({l.note e});")

/-- 番号 `k` の値を記録した行 -/
def codes (s : Shape) (k : Nat) : List String := (s.part.leaves "" k).map fun (_, l, n) => toString (l.code n)

/-- 変数 `x` へ、番号 `k` の値を入れるCの文 -/
def fill (s : Shape) (x : String) (k : Nat) : String := " ".intercalate ((s.part.leaves x k).map fun (e, l, n) => s!"{e} = {l.make n};")

end Shape

def flat (tag : String) (ls : List Leaf) : Shape := { tag, fields := ls.map .leaf }

/-- 構造体の形（フィールドの型の並びと、全体の大きさ） -/
def shapes : List Shape := [
  flat "i8" [tiny], flat "i8x2" [tiny, utiny], flat "i8x3" [tiny, utiny, tiny], flat "i8x8" (List.replicate 8 tiny), flat "i8x9" (List.replicate 9 utiny),
  flat "i16x2" [ushort, short], flat "i16x4" [short, ushort, short, ushort], flat "i16i32" [short, int], flat "bool_char" [bool, char], flat "bool_i32" [bool, int],
  flat "i32" [int], flat "i32x2" [int, uint], flat "i32x3" [int, uint, int], flat "i32x4" [int, uint, int, uint], flat "i32x5" [int, uint, int, uint, int],
  flat "i64" [long], flat "i64x2" [long, ulong], flat "i64x3" [long, ulong, long], flat "i8i64" [tiny, long], flat "i64i32" [long, int], flat "i32i64" [int, long],
  flat "f32" [float], flat "f32x2" [float, float], flat "f32x3" [float, float, float], flat "f32x4" (List.replicate 4 float), flat "f32x5" (List.replicate 5 float),
  flat "f64" [double], flat "f64x2" [double, double], flat "f64x3" (List.replicate 3 double), flat "f64x4" (List.replicate 4 double), flat "f32f64" [float, double],
  flat "i32f64" [int, double], flat "f64i32" [double, int], flat "i32f32" [int, float], flat "f32i32" [float, int], flat "i64f64" [long, double], flat "f64i64" [double, long],
  flat "i32x2f32" [int, uint, float], flat "f32x2i32" [float, float, int], flat "i32f32x2" [int, float, float],
  { tag := "in_i64x2", fields := [.struct "two" [.leaf long, .leaf long]] }, { tag := "in_i32x2", fields := [.struct "pair" [.leaf int, .leaf int], .leaf long] },
  { tag := "in_f64x2", fields := [.struct "xy" [.leaf double, .leaf double]] }, { tag := "in_f64x4", fields := [.struct "xy" [.leaf double, .leaf double], .struct "xy" [.leaf double, .leaf double]] },
  { tag := "arr_i64x2", fields := [.array "a_i64x2" (.leaf long) 2] }, { tag := "arr_i64x4", fields := [.array "a_i64x4" (.leaf long) 4] }, { tag := "arr_i32x4", fields := [.array "a_i32x4" (.leaf int) 4] },
  { tag := "arr_f32x2", fields := [.array "a_f32x2" (.leaf float) 2] }, flat "text_i64" [text, long], flat "ref_i64" [ref, long]]

#guard (Gen.dedup (shapes.map (·.tag))).length == shapes.length
-- 記録する整数は、フィールドごとに違う（入れ替わりを見つけられる）
#guard shapes.all fun s => let cs := s.codes 0; s.tag == "bool_char" || (Gen.dedup cs).length == cs.length

end CmVerify.Items.Nat.Abi02
