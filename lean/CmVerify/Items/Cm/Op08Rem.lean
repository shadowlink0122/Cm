import CmVerify.Items.Cm.Op08

/-!
# CM-OP-08 への追加: 浮動小数の `%`

`docs/design/CANONICAL_SPEC.md` の10.2節は、浮動小数を含む `%` を、`+` などと同じ算術の演算として定めている。
`docs/architecture/codegen/operators/arithmetic.md` は、この演算をLLVMの `frem` へ変換すると定めている。
`frem` は、商をゼロの方向へ切り捨てた余り（Cの `fmod` と同じ値）で、丸めは起きない。

元の `CM-OP-08` は、四則だけを確かめている。
ここでは、次の形で `%` の値を確かめる。

| 名前の始まり | 形 |
|---|---|
| `rem_loop_` | 値の配列を二重のループで回し、全ての組を実行時に計算する |
| `rem_fold_` | 定数の実引数で直接呼ぶ |
| `rem_lit_` | リテラルで初期化したローカル変数と、`const` の計算を、出力する式の中に書く |
| `rem_set_` | 複合代入 `%=` |
| `rem_mix_` | 型の違う数値（整数と浮動小数、`float` と `double`）を混ぜる |
-/

namespace CmVerify.Items.Cm.Op08Rem

open CmVerify.Gen
open CmVerify.Spec.Float
open CmVerify.Items.Cm.Op08

/--
浮動小数の余り。

- 商をゼロの方向へ切り捨てるので、結果の符号は左の値と同じになる（余りが `0` のときも、左の値の符号の付いた `0` になる）
- 左が無限大か、右が `0` のときは、NaNになる
- 右が無限大で、左が有限の値なら、左の値になる
-/
def rem (f : Format) (a b : Nat) : Nat :=
  match decode f a, decode f b with
  | .fin s m e, .fin _ m' e' =>
    if m' == 0 then nanBits f
    else
      let (p, q) := toRat false m e
      let (p', q') := toRat false m' e'
      let n := (p * (q' : Int)) % (p' * (q : Int))
      ofRat f (if s then -n else n) (q * q') s
  | .fin _ _ _, .inf _ => a
  | _, _ => nanBits f

/-- 分母が2のべきの値の、倍精度のビット列 -/
def dbl (num : Int) (den : Nat := 1) : Nat := ofRat binary64 num den false

#guard rem binary64 (dbl 15 2) (dbl 2) == dbl 3 2
#guard rem binary64 (dbl (-15) 2) (dbl 2) == dbl (-3) 2
#guard rem binary64 (dbl 15 2) (dbl (-2)) == dbl 3 2
#guard rem binary64 (dbl (-4)) (dbl 2) == signBit binary64 true
#guard rem binary64 (dbl 5) (infBits binary64 true) == dbl 5
#guard isNaN binary64 (rem binary64 (dbl 5) 0)
#guard isNaN binary64 (rem binary64 (infBits binary64 false) (dbl 5))

/-- `%` を1回だけ計算する関数（引数と戻り値はビット列） -/
def fn (t : FTy) : String := s!"rem_{t.name}"

def source (t : FTy) : String :=
  s!"{t.bitsTy} {fn t}({t.bitsTy} a, {t.bitsTy} b) \{ {t.name} x = {t.name}_of_bits(a); {t.name} y = {t.name}_of_bits(b); return bits_of_{t.name}(x % y); }"

/-- `%=` を1回だけ計算する関数 -/
def setSource (t : FTy) : String :=
  s!"{t.bitsTy} set_{fn t}({t.bitsTy} a, {t.bitsTy} b) \{ {t.name} x = {t.name}_of_bits(a); x %= {t.name}_of_bits(b); return bits_of_{t.name}(x); }"

def lineRem (t : FTy) (a b : Nat) : Line := lineOf t s!"{hex t.fmt a} % {hex t.fmt b}" (.bits (rem t.fmt a b))

/-- 値の配列を二重のループで回す検査 -/
def loopRem (t : FTy) (vals : List Nat) : ExecCase :=
  let n := vals.length
  { name := s!"rem_loop_{t.name}", decls := helpers t ++ [source t]
    body := [s!"{t.bitsTy}[{n}] xs = [{", ".intercalate (vals.map toString)}];", s!"for (int i = 0; i < {n}; i++) \{",
      s!"    for (int j = 0; j < {n}; j++) \{", s!"        println(\"\{{fn t}(xs[i], xs[j])}\");", "    }", "}"]
    expect := vals.flatMap fun a => vals.map (lineRem t a) }

/-- 名前の付いた境界の値の、定数で確かめる組 -/
def named (t : FTy) : List (Nat × Nat) :=
  let get := fun (n : String) => ((specials t.fmt).lookup n).getD 0
  let more := [("three", "two"), ("none", "two"), ("nzero", "one"), ("max", "three"), ("minnorm", "tiny"), ("half", "tenth"), ("one", "tenth"), ("ninf", "one"), ("ntiny", "one")]
  ((curated ++ more).map fun (a, b) => (get a, get b)).filter fun (a, b) => !(t.nonNeg && (isNeg t.fmt a || isNeg t.fmt b))

/-- 定数の実引数で呼ぶ検査 -/
def foldRem (t : FTy) : ExecCase :=
  { name := s!"rem_fold_{t.name}", decls := helpers t ++ [source t]
    body := (named t).map fun (a, b) => s!"println(\"\{{fn t}({a}, {b})}\");"
    expect := (named t).map fun (a, b) => lineRem t a b }

/-- 複合代入の検査 -/
def setRem (t : FTy) : ExecCase :=
  { name := s!"rem_set_{t.name}", decls := helpers t ++ [setSource t]
    body := (named t).map fun (a, b) => s!"println(\"\{set_{fn t}({a}, {b})}\");"
    expect := (named t).map fun (a, b) => lineRem t a b }

/-- 2進で正確に表せるリテラルの値（表記、分子、分母） -/
def nums : List (String × Int × Nat) := [
  ("7.5", 15, 2), ("2.0", 2, 1), ("0.75", 3, 4), ("10.0", 10, 1), ("0.5", 1, 2), ("1024.0", 1024, 1), ("-7.5", -15, 2), ("-0.75", -3, 4)]

/-- リテラルで初期化した変数と、`const` の計算の検査 -/
def litRem (t : FTy) : ExecCase :=
  let vs := (nums.filter fun (_, n, _) => !(t.nonNeg && n < 0)).zipIdx
  let bitsOf := fun (n : Int) (d : Nat) => ofRat t.fmt n d false
  let pairs := vs.flatMap fun (x, i) => vs.map fun (y, j) => (x, i, y, j)
  { name := s!"rem_lit_{t.name}", decls := helpers t
    body := (vs.flatMap fun ((s, _, _), i) => [s!"{t.name} v{i} = {s};", s!"const {t.name} c{i} = {s};"]) ++
      pairs.flatMap fun (_, i, _, j) => [s!"println(\"\{bits_of_{t.name}(v{i} % v{j})}\");", s!"println(\"\{bits_of_{t.name}(c{i} % c{j})}\");"]
    expect := pairs.flatMap fun ((_, n, d), _, (_, n', d'), _) =>
      let l := lineRem t (bitsOf n d) (bitsOf n' d')
      [l, l] }

/--
型の違う数値を混ぜた式（名前、左の型と値、右の型と値、結果の型）。

- 整数は、浮動小数の側の型へ変換してから計算する（10.2節）
- `float` と `double` は、`double` で計算する
- `float` と小数のリテラルは、`float` で計算する
-/
structure Mix where
  name : String
  setup : List String
  expr : String
  result : FTy
  value : Int × Nat
  deriving Inhabited

def ty (n : String) : FTy := (types.find? (·.name == n)).getD default

def mixes : List Mix := [
  { name := "int_double", setup := ["int a = 7;", "double b = 2.5;"], expr := "a % b", result := ty "double", value := (2, 1) },
  { name := "double_int", setup := ["double a = -7.5;", "int b = 2;"], expr := "a % b", result := ty "double", value := (-3, 2) },
  { name := "long_double", setup := ["long a = 9007199254740991;", "double b = 1024.0;"], expr := "a % b", result := ty "double", value := (1023, 1) },
  { name := "utiny_float", setup := ["utiny a = 250;", "float b = 7.5;"], expr := "a % b", result := ty "float", value := (5, 2) },
  { name := "float_long", setup := ["float a = 100.25;", "long b = 8;"], expr := "a % b", result := ty "float", value := (17, 4) },
  { name := "float_double", setup := ["float a = 7.5;", "double b = 2.0;"], expr := "a % b", result := ty "double", value := (3, 2) },
  { name := "double_float", setup := ["double a = 7.5;", "float b = 2.0;"], expr := "a % b", result := ty "double", value := (3, 2) },
  { name := "float_literal", setup := ["float a = 7.5;"], expr := "a % 2.0", result := ty "float", value := (3, 2) },
  { name := "literal_int", setup := ["int b = 4;"], expr := "10.5 % b", result := ty "double", value := (5, 2) },
  { name := "set_double_int", setup := ["double a = 17.25;", "int b = 5;", "a %= b;"], expr := "a", result := ty "double", value := (9, 4) },
  { name := "set_float_int", setup := ["float a = 17.25;", "a %= 5;"], expr := "a", result := ty "float", value := (9, 4) } ]

def mixCase (m : Mix) : ExecCase :=
  { name := s!"rem_mix_{m.name}", decls := helpers m.result
    body := m.setup ++ [s!"println(\"\{bits_of_{m.result.name}({m.expr})}\");"]
    expect := [lineOf m.result m.expr (.bits (ofRat m.result.fmt m.value.1 m.value.2 false))] }

/-- 変数の名前がぶつかるので、混ぜた式は1件ずつ関数に入る -/
def batches (level : Level) (seed : Nat) : List Batch :=
  (types.map fun t => ({ name := s!"rem-{t.name}", cases := [loopRem t (valuesOf t level seed), foldRem t, setRem t, litRem t] } : Batch)) ++
  [{ name := "rem-mix", cases := mixes.map mixCase }]

def item : Item := { id := "CM-OP-08", minCases := 27, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Op08Rem
