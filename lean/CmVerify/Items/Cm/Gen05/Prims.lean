import CmVerify.Gen.Generic.Build
import CmVerify.Spec.Text

/-!
# CM-GEN-05 の、組み込みの境界とプリミティブ型の検査

- `compare_`: 境界 `Eq` と `Ord` の関数で、値の全ての組の比較を行う（6つの演算子の結果を、2進の6桁にまとめる）
- `negate_`、`invert_`: 境界 `Neg` と `BitNot` の関数（型の幅で折り返す）
- `magnitude_`: 境界を2つ持つ関数（`Ord + Neg`）
- `core_`: `std::core` の `min`、`max`、`clamp`、`abs`

整数の値は、最小値、最大値、`-1`（符号なしの型は、最大値の1つ前）、`0`、`1`、幅の全体を使う値である。
浮動小数の値は、`-0.0`、`0.0`、無限大、非数（NaN）を含む。
演算の結果がNaNのときは、符号とペイロードが決まっていないので、NaNであることだけを確かめる。
-/

namespace CmVerify.Items.Cm.Gen05

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec (BinOp CmpOp UnOp IntTy)
open CmVerify.Spec.Float (Format binary32 binary64)

private def ops : List CmpOp := [.eq, .ne, .lt, .le, .gt, .ge]

/-- プリミティブ型の値の表 -/
structure Prim where
  ty : String
  uses : List String := []
  /-- 値の式 -/
  lits : List String
  /-- 値を出力する補間 -/
  view : String → String := hole
  /-- `i` 番目と `j` 番目の値の比較 -/
  cmp : CmpOp → Nat → Nat → Bool
  /-- `i` 番目の値の表記 -/
  shown : Nat → String
  /-- `i` 番目の値の符号を反転した値の表記（数値の型だけ） -/
  neg : Option (Nat → String) := none
  /-- `i` 番目の値の全てのビットを反転した値の表記（整数の型だけ） -/
  bnot : Option (Nat → String) := none
  /-- 境界 `Ord` を満たすと決めている型かどうか -/
  ordered : Bool := true
  /-- `i` 番目の値がNaNかどうか -/
  isNaN : Nat → Bool := fun _ => false

/-- 整数の型 -/
def intPrim (n : Num) : Prim :=
  let t := n.ty
  let values := (List.range 7).map n.value
  let bits := fun (i : Nat) => BitVec.ofInt t.width (values.getD i 0)
  let shownBits := fun (b : BitVec t.width) => toString (if t.signed then b.toInt else (b.toNat : Int))
  { ty := n.name, lits := values.map (intSource n.name), cmp := fun op i j => Spec.Int.cmp op t.signed (bits i) (bits j), shown := fun i => shownBits (bits i)
    neg := some fun i => shownBits (Spec.Int.unop .neg (bits i)), bnot := some fun i => shownBits (Spec.Int.unop .bnot (bits i)) }

/-- 浮動小数の型（値は、式とビット列） -/
def floatPrim (name : String) (f : Format) (k : Kind) : Prim :=
  let cast := fun (e : String) => if name == "double" then e else s!"(({e}) as {name})"
  let exact := fun (num : Int) (den : Nat) => Spec.Float.ofRat f num den false
  let inf := Spec.Float.div f (exact 1 1) (Spec.Float.zeroBits f false)
  let values : List (String × Nat) := [("0.0", Spec.Float.zeroBits f false), ("-0.0", Spec.Float.zeroBits f true), ("1.5", exact 3 2), ("-2.25", exact (-9) 4), ("0.0009765625", exact 1 1024), ("1048577.0", exact 1048577 1)]
  let special : List (String × Nat) := [(s!"{name}_inf()", inf), (s!"{name}_nan()", Spec.Float.nanBits f)]
  let bits := fun (i : Nat) => ((values ++ special).map (·.2)).getD i 0
  { ty := name, uses := k.uses ++ [s!"{name} {name}_zero = {cast "0.0"};", s!"{name} {name}_one = {cast "1.0"};", s!"{name} {name}_inf() \{ return {name}_one / {name}_zero; }", s!"{name} {name}_nan() \{ return {name}_zero / {name}_zero; }"]
    lits := values.map (cast ·.1) ++ special.map (·.1), view := k.view
    cmp := fun op i j =>
      let (a, b) := (bits i, bits j)
      match op with
      | .eq => Spec.Float.eq f a b | .ne => Spec.Float.ne f a b | .lt => Spec.Float.lt f a b | .le => Spec.Float.le f a b | .gt => Spec.Float.gt f a b | .ge => Spec.Float.ge f a b
    shown := fun i => toString (bits i), neg := some fun i => toString (Spec.Float.neg f (bits i)), isNaN := fun i => Spec.Float.isNaN f (bits i) }

def charPrim : Prim :=
  let cs := ['a', 'z', 'A', '0', '~', ' ']
  let code := fun (i : Nat) => BitVec.ofNat 8 (cs.getD i 'a').toNat
  { ty := "char", lits := cs.map fun c => s!"'{c}'", view := fun p => hole s!"{p} as int", cmp := fun op i j => Spec.Int.cmp op false (code i) (code j), shown := fun i => toString (code i).toNat }

def boolPrim : Prim := { ty := "bool", lits := ["false", "true"], cmp := fun op i j => Spec.Int.cmp op false (BitVec.ofNat 1 i) (BitVec.ofNat 1 j), shown := fun i => toString (i == 1), ordered := false }

def textPrim : Prim :=
  let ws := ["", "a", "ab", "b", "あ", "aあ", "B"]
  { ty := "string", lits := ws.map fun w => "\"" ++ w ++ "\"", view := fun p => "[" ++ hole p ++ "]", cmp := fun op i j => Spec.Text.cmp op (ws.getD i "") (ws.getD j ""), shown := fun i => "[" ++ ws.getD i "" ++ "]" }

def intPrims : List Prim := (nums.take 8).map intPrim
def floatPrims : List Prim := [floatPrim "float" binary32 Generic.float, floatPrim "double" binary64 Generic.double]
def prims : List Prim := intPrims ++ floatPrims ++ [charPrim, boolPrim, textPrim]

namespace Prim

/-- 値を入れた変数の宣言 -/
def vars (p : Prim) : List String := p.lits.zipIdx.map fun (l, i) => s!"{p.ty} v{i} = {l};"

/-- 値ごとに、演算の結果を1行で出力する文と、その行（NaNは、自分自身と等しくないことを確かめる） -/
def rows (p : Prim) (show' : Nat → String) (want : Nat → String) : List String × List String :=
  let is := List.range p.lits.length
  (is.flatMap fun i => [s!"{p.ty} r{i} = {show' i};", say (if p.isNaN i then hole s!"r{i} == r{i}" else p.view s!"r{i}")], is.map fun i => if p.isNaN i then "false" else want i)

/-- 比較の結果をまとめる関数（結果の `i` 番目の桁が、`i` 番目の演算子の結果） -/
def comparer (name bound : String) (cs : List CmpOp) : String :=
  fn s!"<T: {bound}> int {name}(T x, T y)" (["int r = 0;"] ++ cs.zipIdx.map (fun (op, i) => s!"if (x {op.symbol} y) \{ r = r + {2 ^ i}; }") ++ ["return r;"])

def compareCase (p : Prim) (name bound : String) (cs : List CmpOp) : ExecCase :=
  let is := List.range p.lits.length
  let code := fun (i j : Nat) => (cs.zipIdx.map fun (op, k) => if p.cmp op i j then 2 ^ k else 0).foldl (· + ·) 0
  written s!"compare_{name}_{p.ty}" (p.uses ++ [comparer s!"run_{name}" bound cs])
    (p.vars ++ is.flatMap fun i => is.map (fun j => s!"int r{i}_{j} = run_{name}(v{i}, v{j});") ++ [say (" ".intercalate (is.map fun j => hole s!"r{i}_{j}"))])
    (is.map fun i => " ".intercalate (is.map fun j => toString (code i j)))

def cases (p : Prim) : List ExecCase :=
  let unary := fun (name op bound : String) (f : Nat → String) =>
    let (body, expect) := p.rows (fun i => s!"run_{name}(v{i})") f
    written s!"{name}_{p.ty}" (p.uses ++ [s!"<T: {bound}> T run_{name}(T x) \{ return {op}x; }"]) (p.vars ++ body) expect
  [p.compareCase "same" "Eq" [.eq, .ne]] ++ (if p.ordered then [p.compareCase "order" "Ord" [.lt, .le, .gt, .ge], p.compareCase "all" "Ord + Eq" ops] else []) ++
    (p.neg.map (unary "negate" "-" "Neg")).toList ++ (p.bnot.map (unary "invert" "~" "BitNot")).toList

end Prim

/-- 大きさの等しい、符号だけが違う値の片方を選ぶ関数（`Ord + Neg`） -/
def magnitudeCase (p : Prim) (is : List Nat) : ExecCase :=
  let zero := p.lits.getD (if p.ty == "float" || p.ty == "double" then 0 else 3) "0"
  let zeroAt := if p.ty == "float" || p.ty == "double" then 0 else 3
  written s!"magnitude_{p.ty}" (p.uses ++ [fn "<T: Ord + Neg> T run_magnitude(T x, T zero)" ["if (x < zero) { return -x; }", "return x;"]])
    (p.vars ++ [s!"{p.ty} zero = {zero};"] ++ is.flatMap fun i => [s!"{p.ty} r{i} = run_magnitude(v{i}, zero);", say (p.view s!"r{i}")])
    (is.map fun i => if p.cmp .lt i zeroAt then (p.neg.getD p.shown) i else p.shown i)

/-- `std::core` の関数（どちらの値も同じ大きさのときは、値だけを照合できる組を選ぶ） -/
def coreCases (p : Prim) (is : List Nat) : List ExecCase :=
  let pairs := is.flatMap fun i => is.map fun j => (i, j)
  let two := fun (name : String) (pick : Nat → Nat → Nat) =>
    { written s!"core_{name}_{p.ty}" p.uses (p.vars ++ pairs.flatMap fun (i, j) => [s!"{p.ty} r{i}_{j} = {name}(v{i}, v{j});", say (p.view s!"r{i}_{j}")]) (pairs.map fun (i, j) => p.shown (pick i j)) with imports := ["std::core::{min, max, clamp, abs}"] }
  let less := fun (i j : Nat) => p.cmp .lt i j
  let clampAt := fun (v lo hi : Nat) => if less v lo then lo else if less hi v then hi else v
  let triples := is.filterMap fun i => match is with | lo :: rest => (rest.find? (less lo ·)).map fun hi => (i, lo, hi) | [] => none
  [two "min" fun i j => if less i j then i else j, two "max" fun i j => if less j i then i else j,
    { written s!"core_clamp_{p.ty}" p.uses (p.vars ++ triples.flatMap fun (v, lo, hi) => [s!"{p.ty} r{v} = clamp(v{v}, v{lo}, v{hi});", say (p.view s!"r{v}")]) (triples.map fun (v, lo, hi) => p.shown (clampAt v lo hi)) with
      imports := ["std::core::{min, max, clamp, abs}"] }]

/-- チュートリアルの例のうち、`std::core` と同じ名前の関数を宣言するもの（`clamp` を取り込む検査とは、別のプログラムにする） -/
def clampExample : ExecCase :=
  written "example_clamp" ["<T: Eq + Ord> T clamp(T value, T min_val, T max_val) {\n    if (value < min_val) { return min_val; }\n    if (value > max_val) { return max_val; }\n    return value;\n}"]
    ["println(\"{clamp(15, 0, 10)} {clamp(-3, 0, 10)} {clamp(7, 0, 10)}\");"] ["10 0 7"]

/-- チュートリアルの例 -/
def exampleCases : List ExecCase := [
  written "example_unary" ["<T: Neg> T negate(T x) {\n    return -x;\n}", "<T: BitNot> T invert(T x) {\n    return ~x;\n}"]
    ["println(\"{negate(5)} {negate(2.5)}\");", "println(\"{invert(5)}\");", "int imin = -2147483648;", "uint five = 5;", "println(\"{negate(imin)}\");", "println(\"{negate(five)} {invert(five)}\");"]
    ["-5 -2.5", "-6", "-2147483648", "4294967291 4294967290"],
  written "example_max_if_equal" ["<T: Eq + Ord> T max_if_equal(T a, T b) {\n    if (a == b) { return a; }\n    return a > b ? a : b;\n}"] ["println(\"{max_if_equal(3, 9)} {max_if_equal(8, 2)} {max_if_equal(4, 4)}\");"] ["9 8 4"],
  { written "example_core" [] ["int a = min(3, 7);", "int b = max(3, 7);", "int c = clamp(15, 0, 10);", "int d = abs(-42);", "println(\"{a} {b} {c} {d}\");"] ["3 7 10 42"] with imports := ["std::core::{min, max, clamp, abs}"] } ]

def primCases : List ExecCase :=
  prims.flatMap Prim.cases ++ intPrims.map (magnitudeCase · (List.range 7)) ++ floatPrims.map (magnitudeCase · [2, 3, 4, 5, 6]) ++
    intPrims.flatMap (coreCases · [6, 2, 5, 0, 1]) ++ floatPrims.flatMap (coreCases · [3, 2, 4, 5]) ++ [textPrim].flatMap (coreCases · [2, 1, 4]) ++ exampleCases

end CmVerify.Items.Cm.Gen05
