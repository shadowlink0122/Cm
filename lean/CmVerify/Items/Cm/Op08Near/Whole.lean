import CmVerify.Gen.Basic
import CmVerify.Item
import CmVerify.Spec.Float.Cast

/-!
# CM-OP-08: 整数から作った小数の定数どうしの計算

`float` と `ufloat` の計算は、1回ごとに単精度へ丸める。
定数どうしの計算をコンパイル時に行うときに、倍精度のまま続けて計算すると、実行時の計算と違う値になる。
値は、この2つの計算の結果が違う組だけを選ぶ（`double` は、同じ値で、倍精度の計算の結果を確かめる）。

| 名前の始まり | 変えるもの |
|---|---|
| `whole_<型>_<演算>_<演算>_` | 計算を2回続ける（`_right` は、1回目の結果を、2回目の演算子の右に書く） |
| `whole_compare_<演算>_<比較>` | 計算した値を、そのまま比べる |
| `whole_to_<型>_<演算>` | 計算した値を、そのまま別の型へ変換する |
| `whole_form_` | 定数の書き方と、式を書く場所 |
-/

namespace CmVerify.Items.Cm.Op08Near

open CmVerify.Spec

/-- 演算（名前、記号、計算） -/
structure WholeOp where
  name : String
  symbol : String
  go : Float.Format → Nat → Nat → Nat

def wholeOps : List WholeOp := [⟨"add", "+", Spec.Float.add⟩, ⟨"sub", "-", Spec.Float.sub⟩, ⟨"mul", "*", Spec.Float.mul⟩, ⟨"div", "/", Spec.Float.div⟩]

/-- 定数にする整数 -/
def wholes : List Int := [1, 3, 7, 10, 49, 1000, 16777215, 16777216, 33554431, 100000001, 16777213]

def triples : List (Int × Int × Int) := wholes.flatMap fun a => wholes.flatMap fun b => wholes.map fun c => (a, b, c)

/-- 条件に合う要素を、前から `n` 個だけ取り出す -/
def firstN (n : Nat) (p : α → Bool) : List α → List α
  | [] => []
  | x :: xs => if n == 0 then [] else if p x then x :: firstN (n - 1) p xs else firstN n p xs

def single : Float.Format := Spec.Float.binary32
def dbl : Float.Format := Spec.Float.binary64

/-- 整数を単精度へ丸めた値を、倍精度のビット列で表したもの -/
def wide (v : Int) : Nat := Spec.Float.widen (Spec.Float.ofInt single v)

/-- 1回目と2回目の演算。`right` は、1回目の結果を、2回目の演算子の右に置く -/
structure Twice where
  first : WholeOp
  second : WholeOp
  right : Bool := false

def Twice.run (t : Twice) (f : Float.Format) (a b c : Nat) : Nat :=
  let r := t.first.go f a b
  if t.right then t.second.go f c r else t.second.go f r c

/-- 単精度で、1回ごとに丸めた値 -/
def Twice.exact (t : Twice) (v : Int × Int × Int) : Nat := t.run single (Spec.Float.ofInt single v.1) (Spec.Float.ofInt single v.2.1) (Spec.Float.ofInt single v.2.2)

/-- 倍精度のまま計算した値（倍精度のビット列） -/
def Twice.loose (t : Twice) (v : Int × Int × Int) : Nat := t.run dbl (wide v.1) (wide v.2.1) (wide v.2.2)

/-- 有限の、0でない値かどうか -/
def ordinary (f : Float.Format) (x : Nat) : Bool := match Spec.Float.decode f x with
  | .fin _ m _ => m != 0
  | _ => false

/-- 1回ごとに丸めるかどうかで、結果が違う組かどうか（`unsigned` は、途中の値も結果も、負にならない組に限る） -/
def Twice.tells (t : Twice) (unsigned : Bool) (v : Int × Int × Int) : Bool :=
  let first := t.first.go single (Spec.Float.ofInt single v.1) (Spec.Float.ofInt single v.2.1)
  ordinary single first && ordinary single (t.exact v) && t.exact v != Spec.Float.narrow (t.loose v) &&
    (!unsigned || (!Spec.Float.isNeg single first && !Spec.Float.isNeg single (t.exact v) && !Spec.Float.isNeg dbl (t.loose v)))

def bitsName (t : Spec.Float.FloatTy) : String := if t.fmt.fw == single.fw then "uint" else "ulong"
def wholeBits (t : Spec.Float.FloatTy) : String := s!"{bitsName t} whole_bits_{t.name}({t.name} d) \{ {bitsName t}* p = (&d) as {bitsName t}*; return *p; }"

def twiceCase (ty : Spec.Float.FloatTy) (t : Twice) (i : Nat) (v : Int × Int × Int) : ExecCase :=
  let e := if t.right then s!"c {t.second.symbol} (a {t.first.symbol} b)" else s!"(a {t.first.symbol} b) {t.second.symbol} c"
  let want := if ty.fmt.fw == single.fw then t.exact v else t.run dbl (Spec.Float.ofInt dbl v.1) (Spec.Float.ofInt dbl v.2.1) (Spec.Float.ofInt dbl v.2.2)
  { name := s!"whole_{ty.name}_{t.first.name}_{t.second.name}_{i}{if t.right then "_right" else ""}", decls := [wholeBits ty]
    body := [s!"{ty.name} a = {v.1};", s!"{ty.name} b = {v.2.1};", s!"{ty.name} c = {v.2.2};", s!"{ty.name} r = {e};", s!"println(\"\{whole_bits_{ty.name}(r)}\");"]
    expect := [Line.exact (toString want) "計算した値のビット列"] }

def twices (right : Bool) : List Twice := wholeOps.flatMap fun first => wholeOps.map fun second => { first, second, right }

def twiceCases : List ExecCase :=
  ((twices false).flatMap fun t => (firstN 2 (t.tells false) triples).zipIdx.map fun (v, i) => twiceCase .float t i v) ++
  ((twices true).flatMap fun t => (firstN 1 (t.tells false) triples).zipIdx.map fun (v, i) => twiceCase .float t i v) ++
  ((twices false).flatMap fun t => (firstN 1 (t.tells true) triples).zipIdx.map fun (v, i) => twiceCase .ufloat t i v) ++
  ((twices false).flatMap fun t => (firstN 1 (t.tells false) triples).zipIdx.map fun (v, i) => twiceCase .double t i v)

/-- 比較（名前、記号、計算） -/
def wholeCompares : List (String × String × (Float.Format → Nat → Nat → Bool)) := [
  ("lt", "<", Spec.Float.lt), ("le", "<=", Spec.Float.le), ("gt", ">", Spec.Float.gt), ("ge", ">=", Spec.Float.ge), ("eq", "==", Spec.Float.eq), ("ne", "!=", Spec.Float.ne)]

/-- 整数として読んだ値（整数でなければ `none`） -/
def asInt (f : Float.Format) (x : Nat) : Option Int := (Spec.Float.truncate f x).bind fun v => if Spec.Float.ofInt f v == x then some v else none

/-- 比べる式（演算の名前、式、単精度で1回ごとに丸めた値、倍精度のまま計算した値） -/
def onces : List (String × String × (Int × Int × Int → Nat) × (Int × Int × Int → Nat)) := wholeOps.filterMap fun o =>
  if o.name == "div" then (wholeOps.find? (·.name == "mul")).map fun m => let t : Twice := { first := o, second := m }; (o.name, "a / b * c", t.exact, t.loose)
  else some (o.name, s!"a {o.symbol} b", fun v => o.go single (Spec.Float.ofInt single v.1) (Spec.Float.ofInt single v.2.1), fun v => o.go dbl (wide v.1) (wide v.2.1))

/-- 割り算のほかは、`c` を使わないので、`c` が `1` の組だけを調べる -/
def onceTriples (name : String) : List (Int × Int × Int) := if name == "div" then triples else triples.filter (·.2.2 == 1)

def compareCases : List ExecCase :=
  onces.flatMap fun (on, e, exact, loose) => wholeCompares.filterMap fun (cn, sym, go) =>
    let tells (v : Int × Int × Int) : Bool := match asInt single (exact v) with
      | some d => d.natAbs < 2 ^ 31 && go single (exact v) (Spec.Float.ofInt single d) != go dbl (loose v) (wide d)
      | none => false
    (firstN 1 tells (onceTriples on)).head?.bind fun v => (asInt single (exact v)).map fun d =>
      { name := s!"whole_compare_{on}_{cn}"
        body := [s!"float a = {v.1};", s!"float b = {v.2.1};"] ++ (if on == "div" then [s!"float c = {v.2.2};"] else []) ++ [s!"float d = {d};", s!"bool r = {e} {sym} d;", "println(\"{r as int}\");"]
        expect := [Line.exact (if go single (exact v) (Spec.Float.ofInt single d) then "1" else "0") "比較の結果"] }

/-- 計算した値を変換する型 -/
def castTypes : List IntTy := [.int, .uint, .long, .ulong]

def toCases : List ExecCase :=
  onces.flatMap fun (on, e, exact, loose) =>
    let tells (v : Int × Int × Int) : Bool := match Spec.Float.truncate single (exact v), Spec.Float.truncate dbl (loose v) with
      | some p, some q => p != q && 0 ≤ p && 0 ≤ q && p < 2 ^ 31 && q < 2 ^ 31
      | _, _ => false
    (firstN 1 tells (onceTriples on)).flatMap fun v =>
      let pre := [s!"float a = {v.1};", s!"float b = {v.2.1};"] ++ (if on == "div" then [s!"float c = {v.2.2};"] else [])
      (castTypes.map fun ty =>
        { name := s!"whole_to_{ty.name}_{on}", body := pre ++ [s!"{ty.name} r = ({e}) as {ty.name};", "println(\"{r}\");"]
          expect := [Line.exact (toString ((Spec.Float.truncate single (exact v)).getD 0)) "変換した値"] }) ++
      [{ name := s!"whole_to_double_{on}", decls := [wholeBits Spec.Float.FloatTy.double], body := pre ++ [s!"double r = {e};", "println(\"{whole_bits_double(r)}\");"]
         expect := [Line.exact (toString (Spec.Float.widen (exact v))) "変換した値のビット列"] }]

/-- 定数の書き方と、式を書く場所（前に置く宣言、本体、出力） -/
def wholeForms (s : String) : List (String × List String × List String × List String) :=
  let gap := "println(\"{next - whole} {next > whole}\");"
  let none_ := ["0 false"]
  [ ("variable", [], ["float whole = 16777216;", "float next = whole + 1;", gap], none_),
    ("local_const", [], ["const float whole = 16777216;", "const float next = whole + 1;", gap], none_),
    ("auto", [], ["auto whole = 16777216 as float;", "auto next = whole + (1 as float);", gap], none_),
    ("cast", [], ["println(\"{(16777216 as float) + (1 as float) - (16777216 as float)}\");"], ["0"]),
    ("number_const", [], ["const int n = 16777216;", "float whole = n as float;", "float next = whole + 1;", gap], none_),
    ("decimal", [], ["float whole = 16777216.0;", "float one = 1.0;", "float next = whole + one;", gap], none_),
    ("decimal_step", [], ["float whole = 16777216;", "float one = 1.0;", "float next = whole + one;", gap], none_),
    ("int_step", [], ["float whole = 16777216;", "int one = 1;", "float next = whole + one;", gap], none_),
    ("global", [s!"float WHOLE_{s} = 16777216 as float;"], [s!"float whole = WHOLE_{s};", "float next = whole + 1;", gap], none_),
    ("global_const", [s!"const float WHOLE_{s} = 16777216 as float;"], [s!"float whole = WHOLE_{s};", "float next = whole + 1;", gap], none_),
    ("compound", [wholeBits Spec.Float.FloatTy.float], ["float whole = 16777216;", "whole += 1;", "whole += 1;", "println(\"{whole_bits_float(whole)}\");"], ["1266679808"]),
    ("negated", [], ["float whole = 16777216;", "float below = -whole;", "float next = below - 1;", "println(\"{next - below} {next < below}\");"], none_),
    ("text", [], ["float whole = 16777216;", "println(\"{whole + 1 - whole} {whole + 1 > whole}\");"], none_),
    ("condition", [], ["float whole = 16777216;", "string w = \"same\";", "if (whole + 1 > whole) { w = \"larger\"; }", "println(w);"], ["same"]),
    ("ternary", [], ["float whole = 16777216;", "int k = whole + 1 > whole ? 1 : 2;", "println(\"{k}\");"], ["2"]),
    ("argument", [s!"bool larger_{s}(float a, float b) \{ return a > b; }"], ["float whole = 16777216;", s!"println(\"\{larger_{s}(whole + 1, whole)}\");"], ["false"]),
    ("parameter", [s!"float gap_{s}(float a) \{ float one = 1; return a + one - a; }"], [s!"println(\"\{gap_{s}(16777216 as float)}\");"], ["0"]),
    ("returned", [s!"float whole_{s}() \{ return 16777216; }"], [s!"float whole = whole_{s}();", "float next = whole + 1;", gap], none_),
    ("generic", [s!"<T> T same_{s}(T a) \{ return a; }"], [s!"float whole = same_{s}(16777216 as float);", s!"float next = whole + same_{s}(1 as float);", gap], none_),
    ("lambda", [], ["auto f = (float a) => { float one = 1; float next = a + one; return next - a; };", "println(\"{f(16777216 as float)}\");"], ["0"]),
    ("field", [s!"struct Two_{s}x \{ float a; float b; }"], [s!"Two_{s}x two = Two_{s}x\{a: 16777216, b: 1};", "float whole = two.a;", "float next = whole + two.b;", gap], none_),
    ("array", [], ["float[2] xs = [16777216, 1];", "float whole = xs[0];", "float next = whole + xs[1];", gap], none_),
    ("array_literal", [wholeBits Spec.Float.FloatTy.float], ["float a = 1;", "float b = 49;", "float[2] xs = [a / b * b, a / b];", "println(\"{whole_bits_float(xs[0])}\");"], ["1065353216"]),
    ("unrolled", [wholeBits Spec.Float.FloatTy.float], ["float one = 1;", "float ten = 10;", "float step = one / ten;", "float sum = 0;", "for (int i = 0; i < 10; i++) { sum += step; }", "println(\"{whole_bits_float(sum)}\");"], ["1065353217"]),
    ("repeated", [wholeBits Spec.Float.FloatTy.float], ["float one = 1;", "float ten = 10;", "float step = one / ten;", "float sum = step + step + step + step + step + step + step + step + step + step;", "println(\"{whole_bits_float(sum)}\");"], ["1065353217"]),
    ("epsilon", [], ["float one = 1;", "float gap = 1;", "int n = 0;", "while (one + gap / 2 > one) { gap = gap / 2; n++; }", "println(\"{n}\");"], ["23"]),
    ("too_large", [wholeBits Spec.Float.FloatTy.float], ["float big = 2000000000;", "float a = big * big * big * big * big;", "float b = a / big / big / big / big;", "println(\"{whole_bits_float(a)} {whole_bits_float(b)}\");"], ["2139095040 2139095040"]),
    ("too_small", [wholeBits Spec.Float.FloatTy.float], ["float big = 2000000000;", "float one = 1;", "float a = one / big / big / big / big / big;", "float b = a * big * big * big * big * big;", "println(\"{whole_bits_float(a)} {whole_bits_float(b)}\");"], ["0 0"]),
    ("double", [], ["double whole = 9007199254740992;", "double next = whole + 1;", gap], none_),
    ("double_next", [], ["double whole = 16777216;", "double next = whole + 1;", gap], ["1 true"]) ]

def formCases2 : List ExecCase := ((wholeForms "").map (·.1)).filterMap fun tag =>
  let name := s!"whole_form_{tag}"
  (wholeForms name).find? (·.1 == tag) |>.map fun (_, decls, body, want) =>
    { name, decls, body, expect := want.map fun w => Line.exact w "計算した値" }

def wholeCases : List ExecCase := twiceCases ++ compareCases ++ toCases ++ formCases2

-- 結果の違う組が、全ての演算、比較、型で見つかる
#guard twiceCases.length == 2 * 16 + 16 + 16 + 16
#guard compareCases.length == onces.length * wholeCompares.length
#guard toCases.length == onces.length * (castTypes.length + 1)

end CmVerify.Items.Cm.Op08Near
