import CmVerify.Gen.Batches
import CmVerify.Items.Cm.Op08Near.Whole

/-!
# CM-OP-08 への追加: 値の近い2つの定数の式

最適化は、同じ式を2回計算しないように、先の結果を使い回す。
2つの定数が同じかどうかを、桁を減らした文字列で比べると、近い値の定数を取り違える。
検証項目の説明は `docs/design/v0.18.0/lean-items/optimizer-rules.md` にある。

- `near_<型>_<演算>_<組の番号>`: 同じ変数と、近い2つの定数の式を、続けて書く（`_left` は、定数を演算子の左に書く）
- `near_<型>_compare_<組の番号>`: 比較の6つの演算子を、2つの定数について並べる
- `near_form_`: 定数の書き方と、式を書く場所
- `whole_`: 整数から作った小数の定数どうしの計算（`Op08Near/Whole.lean`）

結果は、ビット列で比べる。
2つの定数の結果が同じになる式では、取り違えを見つけられないので、変数の値は、結果が違うものを選ぶ。
-/

namespace CmVerify.Items.Cm.Op08Near

open CmVerify.Spec

/-- 10進のリテラルの値（仮数の整数と、10の指数） -/
structure Dec where
  text : String
  mant : Int
  exp : Int
  deriving Inhabited

/-- リテラルの値のビット列 -/
def Dec.bits (f : Float.Format) (d : Dec) : Nat :=
  let e := d.exp.natAbs
  if d.exp ≥ 0 then Float.ofRat f (d.mant * (10 ^ e : Nat)) 1 (d.text.startsWith "-") else Float.ofRat f d.mant (10 ^ e) (d.text.startsWith "-")

/-- 型（名前、形式、ビット列を入れる整数の型） -/
structure Ty where
  name : String
  fmt : Float.Format
  bits : String

def double : Ty := { name := "double", fmt := Float.binary64, bits := "ulong" }
def float : Ty := { name := "float", fmt := Float.binary32, bits := "uint" }

/-- 近い2つの定数と、変数の値（前から順に試し、2つの結果が違うものを使う） -/
structure Pair where
  a : Dec
  b : Dec
  xs : List Dec
  deriving Inhabited

/-- `double` の組（有効数字6桁まで同じ組と、6桁までに違いがある組） -/
def doublePairs : List Pair := [
  { a := ⟨"3.14159", 314159, -5⟩, b := ⟨"3.14159265359", 314159265359, -11⟩, xs := [⟨"10.0", 10, 0⟩] },
  { a := ⟨"1.0000001", 10000001, -7⟩, b := ⟨"1.0", 1, 0⟩, xs := [⟨"3.0", 3, 0⟩] },
  { a := ⟨"1234567.0", 1234567, 0⟩, b := ⟨"1234568.0", 1234568, 0⟩, xs := [⟨"7.0", 7, 0⟩] },
  { a := ⟨"0.333333", 333333, -6⟩, b := ⟨"0.3333333333", 3333333333, -10⟩, xs := [⟨"9.0", 9, 0⟩] },
  { a := ⟨"6.02214e23", 602214, 18⟩, b := ⟨"6.02214076e23", 602214076, 15⟩, xs := [⟨"2.5", 25, -1⟩] },
  { a := ⟨"0.00000012", 12, -8⟩, b := ⟨"0.00000012000001", 12000001, -14⟩, xs := [⟨"1.5", 15, -1⟩] },
  { a := ⟨"-2.5", -25, -1⟩, b := ⟨"-2.5000000001", -25000000001, -10⟩, xs := [⟨"4.0", 4, 0⟩] },
  { a := ⟨"3.1415", 31415, -4⟩, b := ⟨"3.14159", 314159, -5⟩, xs := [⟨"10.0", 10, 0⟩] },
  { a := ⟨"1.0", 1, 0⟩, b := ⟨"-1.0", -1, 0⟩, xs := [⟨"6.0", 6, 0⟩] },
  { a := ⟨"0.0", 0, 0⟩, b := ⟨"-0.0", 0, 0⟩, xs := [⟨"5.0", 5, 0⟩, ⟨"-0.0", 0, 0⟩, ⟨"0.0", 0, 0⟩] } ]

/-- `float` の組 -/
def floatPairs : List Pair := [
  { a := ⟨"1.000001", 1000001, -6⟩, b := ⟨"1.000002", 1000002, -6⟩, xs := [⟨"3.0", 3, 0⟩] },
  { a := ⟨"16777215.0", 16777215, 0⟩, b := ⟨"16777214.0", 16777214, 0⟩, xs := [⟨"0.5", 5, -1⟩, ⟨"3.0", 3, 0⟩] },
  { a := ⟨"3.14159", 314159, -5⟩, b := ⟨"3.141592", 3141592, -6⟩, xs := [⟨"8.0", 8, 0⟩] },
  { a := ⟨"0.5", 5, -1⟩, b := ⟨"0.25", 25, -2⟩, xs := [⟨"3.0", 3, 0⟩] } ]

/-- 算術の演算（名前、記号、計算） -/
def ops : List (String × String × (Float.Format → Nat → Nat → Nat)) :=
  [("add", "+", Spec.Float.add), ("sub", "-", Spec.Float.sub), ("mul", "*", Spec.Float.mul), ("div", "/", Spec.Float.div)]

/-- 比較の演算（記号、計算） -/
def compares : List (String × (Float.Format → Nat → Nat → Bool)) :=
  [("<", Spec.Float.lt), ("<=", Spec.Float.le), (">", Spec.Float.gt), (">=", Spec.Float.ge), ("==", Spec.Float.eq), ("!=", Spec.Float.ne)]

def bitsDecl (t : Ty) : String := s!"{t.bits} near_bits_{t.name}({t.name} d) \{ {t.bits}* p = (&d) as {t.bits}*; return *p; }"
def getDecl (t : Ty) : String := s!"{t.name} near_get_{t.name}({t.name} d) \{ return d; }"

def arithCase (t : Ty) (i : Nat) (p : Pair) (left : Bool) (op : String × String × (Float.Format → Nat → Nat → Nat)) : Option ExecCase :=
  let (name, sym, go) := op
  let e (d : Dec) : String := if left then s!"({d.text}) {sym} r" else s!"r {sym} ({d.text})"
  let v (x d : Dec) : Nat := if left then go t.fmt (d.bits t.fmt) (x.bits t.fmt) else go t.fmt (x.bits t.fmt) (d.bits t.fmt)
  (p.xs.find? fun x => v x p.a != v x p.b).map fun x =>
  { name := s!"near_{t.name}_{name}_{i}{if left then "_left" else ""}", decls := [bitsDecl t, getDecl t]
    body := [s!"{t.name} r = near_get_{t.name}({x.text});", s!"{t.name} a = {e p.a};", s!"{t.name} b = {e p.b};", s!"println(\"\{near_bits_{t.name}(a)} \{near_bits_{t.name}(b)}\");"]
    expect := [Line.exact s!"{v x p.a} {v x p.b}" "2つの式の値のビット列"] }

/-- 変数の値を2つの定数のそれぞれにして、6つの比較を、2つの定数について並べる（`0.0` と `-0.0` は、比較では区別できないので、除く） -/
def compareCase (t : Ty) (i : Nat) (p : Pair) (first : Bool) : Option ExecCase :=
  let x := if first then p.a else p.b
  if Spec.Float.eq t.fmt (p.a.bits t.fmt) (p.b.bits t.fmt) then none else
  let word (d : Dec) : String := " ".intercalate (compares.map fun (_, go) => if go t.fmt (x.bits t.fmt) (d.bits t.fmt) then "1" else "0")
  let lines := compares.zipIdx.flatMap fun ((sym, _), k) => [s!"bool a{k} = r {sym} ({p.a.text});", s!"bool b{k} = r {sym} ({p.b.text});"]
  let show_ (c : String) : String := "println(\"" ++ " ".intercalate ((List.range compares.length).map fun k => "{" ++ s!"{c}{k} as int" ++ "}") ++ "\");"
  some <|
  { name := s!"near_{t.name}_compare_{i}{if first then "" else "_second"}", decls := [getDecl t]
    body := [s!"{t.name} r = near_get_{t.name}({x.text});"] ++ lines ++ [show_ "a", show_ "b"]
    expect := [Line.exact (word p.a) "1つ目の定数との比較", Line.exact (word p.b) "2つ目の定数との比較"] }

def pairCases : List ExecCase :=
  [(double, doublePairs), (float, floatPairs)].flatMap fun (t, ps) => ps.zipIdx.flatMap fun (p, i) =>
    ((ops.flatMap fun op => [arithCase t i p false op, arithCase t i p true op]) ++ [compareCase t i p true, compareCase t i p false]).filterMap id

/-- 定数の書き方と、式を書く場所（前に置く宣言、本体、出力） -/
def forms (s : String) : List (String × List String × List String × List String) :=
  let one := "1 0"
  [ ("literal", [], ["bool a = r < 1.0000001;", "bool b = r < 1.0;", "println(\"{a as int} {b as int}\");"], [one]),
    ("variables", [], ["double p = 1.0000001;", "double q = 1.0;", "bool a = r < p;", "bool b = r < q;", "println(\"{a as int} {b as int}\");"], [one]),
    ("local_const", [], ["const double p = 1.0000001;", "const double q = 1.0;", "bool a = r < p;", "bool b = r < q;", "println(\"{a as int} {b as int}\");"], [one]),
    ("global_const", [s!"const double UPPER_{s} = 1.0000001;", s!"const double EXACT_{s} = 1.0;"], [s!"bool a = r < UPPER_{s};", s!"bool b = r < EXACT_{s};", "println(\"{a as int} {b as int}\");"], [one]),
    ("one_text", [], ["println(\"{(r < 1.0000001) as int} {(r < 1.0) as int}\");"], [one]),
    ("arguments", [s!"void two_{s}(bool a, bool b) \{ println(\"\{a as int} \{b as int}\"); }"], [s!"two_{s}(r < 1.0000001, r < 1.0);"], [one]),
    ("conditions", [], ["int k = 0;", "if (r < 1.0000001) { k = k + 1; }", "if (r < 1.0) { k = k + 2; }", "println(\"{k}\");"], ["1"]),
    ("else_branch", [], ["string w = \"none\";", "if (r < 1.0) { w = \"below\"; } else if (r < 1.0000001) { w = \"equal\"; }", "println(w);"], ["equal"]),
    ("both_sides", [], ["bool near = r > 0.9999999 && r < 1.0000001;", "bool over = r > 1.0;", "println(\"{near as int} {over as int}\");"], [one]),
    ("call_between", [], ["bool a = r < 1.0000001;", "println(\"{a as int}\");", "bool b = r < 1.0;", "println(\"{b as int}\");"], ["1", "0"]),
    ("one_expression", [], ["double d = (r * 1000.0) * 1234568.0 - (r * 1000.0) * 1234567.0;", "println(\"{d}\");"], ["1000"]),
    ("array_literal", [], ["double[2] xs = [r + 1234567.0, r + 1234568.0];", "println(\"{xs[1] - xs[0]}\");"], ["1"]),
    ("compound", [], ["double a = r;", "a += 1234567.0;", "double b = r;", "b += 1234568.0;", "println(\"{b - a}\");"], ["1"]),
    ("parameter", [s!"void show_{s}(double v) \{ bool a = v < 1.0000001; bool b = v < 1.0; println(\"\{a as int} \{b as int}\"); }"], [s!"show_{s}(r);"], [one]),
    ("field", [s!"struct Spot_{s}x \{ double v; }"], [s!"Spot_{s}x spot = Spot_{s}x\{v: r};", "double m = spot.v;", "bool a = m < 1.0000001;", "bool b = m < 1.0;", "println(\"{a as int} {b as int}\");"], [one]) ]

def formCases : List ExecCase := ((forms "").map (·.1)).filterMap fun tag =>
  (forms s!"near_form_{tag}").find? (·.1 == tag) |>.map fun (_, decls, body, want) =>
    { name := s!"near_form_{tag}", decls := getDecl double :: decls, body := "double r = near_get_double(1.0);" :: body, expect := want.map fun w => Line.exact w "2つの式の値" }

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  Gen.batched "near-pair" 80 pairCases ++ Gen.batched "near-form" 80 formCases ++ Gen.batched "near-whole" 80 wholeCases

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-OP-08", minCases := 307, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases
-- 結果の違う変数の値が、全ての組と演算で見つかる
#guard pairCases.length == (doublePairs.length + floatPairs.length) * (2 * ops.length + 2) - 2

end CmVerify.Items.Cm.Op08Near
