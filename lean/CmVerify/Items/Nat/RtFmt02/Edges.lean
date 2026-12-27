import CmVerify.Items.Nat.RtFmt02.Values

/-!
# NAT-RT-FMT-02 の、丸めの境目、表記の境目、幅の検査

- `tie_`: 小数点以下 `p` 桁に丸めると、ちょうど中間になる値（偶数のほうへ丸める）。科学記法は `tie_sci_`
- `switch_`: 10進の表記と指数の表記が切り替わる値と、整数の桁数の境目の値と、その前後2個ずつ
- `power_two_`、`power_ten_`: 表せる範囲の、全ての2のべき乗と10のべき乗
- `digits_`: 小数点以下の桁数を、0から40まで変える
- `long_`: 40桁を超える桁数（10進の表記は330桁まで、科学記法は60桁まで）。`over_` は、それより大きい桁数
- `width_`: 1から30までの全ての幅
-/

namespace CmVerify.Items.Nat.RtFmt02

open CmVerify.Gen
open CmVerify.Spec

/-- 並びを `n` 個ずつに分ける -/
def rows (n : Nat) (xs : List α) : List (List α) := (List.range ((xs.length + n - 1) / n)).map fun i => (xs.drop (i * n)).take n

/-- 1行に、値ごとの表記を空白で区切って出力する検査（値は、ビットの並びの配列で渡す。表記が決まらない値の行は、決まる表記だけを確かめる） -/
def listed (name : String) (t : Ty) (specs : List Format.Spec) (vs : List Nat) : ExecCase :=
  { name, imports := []
    decls := [t.ofBits, s!"void {name}({t.carrier}[] bits) \{\n    for (int i = 0; i < bits.len() as int; i++) \{\n        {t.name} v = {t.name}_of(bits[i]);\n        println(\"{" ".intercalate (specs.map (hole "v"))}\");\n    }\n}"]
    body := [s!"{t.carrier}[] bits = ["] ++ ((rows 6 vs).zipIdx.map fun (r, i) => (if i == 0 then "    " else "    , ") ++ ", ".intercalate (r.map fun b => s!"({b}) as {t.carrier}")) ++ ["];", s!"{name}(bits);"]
    expect := vs.map fun b =>
      let texts := specs.map (t.textOf · b)
      if texts.all (·.isSome) then Line.exact (" ".intercalate (texts.map (·.getD "?")))
      else Line.unspec (" ".intercalate (texts.map (·.getD "（決めない）"))) fun actual =>
        let parts := actual.splitOn " "
        parts.length == texts.length && (texts.zip parts).all fun (e, a) => e.isNone || e == some a }

def tieCases : List ExecCase := [double, float].flatMap fun t => (List.range 7).flatMap fun (p : Nat) =>
  let odd := (List.range 48).map fun (n : Nat) => ((2 * n + 1 : Nat) : Int)
  [listed s!"tie_{t.name}_{p}" t [fixed p] ((odd ++ odd.map (0 - ·)).map fun n => t.near n (2 ^ (p + 1)))] ++
  if p < 3 then [listed s!"tie_sci_{t.name}_{p}" t [sci p] ((List.range 90).map fun (q : Nat) => t.near (((10 ^ p + q * 10 ^ p / 10 : Nat) : Int) * 10 + 5))] else []

/-- 前後の値 -/
def around2 (b : Nat) : List Nat := [b - 2, b - 1, b, b + 1, b + 2]

def switchCases : List ExecCase := [double, float].flatMap fun t => [
  listed s!"switch_large_{t.name}" t [{}, sci 3] ([15, 16, 17, 20, 21, 22].flatMap fun k => around2 (t.near (10 ^ k))),
  listed s!"switch_small_{t.name}" t [{}, sci 3] ([4, 5, 6, 7, 8].flatMap fun k => around2 (t.near 1 (10 ^ k))),
  listed s!"switch_digits_{t.name}" t [{}, fixed 0, fixed 1] ((List.range 6).flatMap fun k => around2 (t.near (10 ^ (k + 1)))),
  listed s!"switch_mantissa_{t.name}" t [{ width := 2 }, fixed 0] ([t.format.fw, t.format.fw + 1, t.format.fw + 2].flatMap fun k => around2 (t.near (2 ^ k)))]

/-- 表せる範囲の、全ての2のべき乗 -/
def powersOfTwo (t : Ty) : List Nat := (List.range t.format.fw).map (2 ^ ·) ++ (List.range (t.format.expAll - 1)).map fun e => (e + 1) * 2 ^ t.format.fw

def powersOfTen (t : Ty) : List Nat :=
  let (lo, hi) := if t.format.fw < 30 then (45, 38) else (323, 308)
  (List.range lo).map (fun k => t.near 1 (10 ^ (lo - k))) ++ (List.range (hi + 1)).map fun k => t.near (10 ^ k)

def powerCases : List ExecCase := [double, float].flatMap fun t => [
  listed s!"power_two_{t.name}" t [{}, sci 5] (powersOfTwo t), listed s!"power_ten_{t.name}" t [{}, sci 0] (powersOfTen t)]

/-- 値ごとに、書式の指定を変えて、1行ずつ出力する検査 -/
def specCase (name : String) (t : Ty) (specs : List Format.Spec) (vs : List Nat) : ExecCase :=
  written name [t.ofBits, s!"void {name}({t.name} v) \{\n" ++ String.join (specs.map fun s => s!"    println(\"{hole "v" s}\");\n") ++ "}"] (vs.map fun b => s!"{name}({t.lit b});") (vs.flatMap fun b => specs.map fun s => (t.textOf s b).getD "?")

/-- 桁数を0から40まで変える検査 -/
def digitCase (t : Ty) (tag : String) (bits : Nat) : ExecCase := specCase s!"digits_{t.name}_{tag}" t ((List.range 41).flatMap fun p => [fixed p, sci p]) [bits]

def digitCases : List ExecCase := [double, float].flatMap fun t => [("pi", t.near 314159265358979323846 (10 ^ 20)), ("two_thirds", t.near (-2) 3), ("small", t.near 1 (10 ^ 12)), ("large", t.near (10 ^ 25)), ("nines", t.near 999999999 1000000000), ("exact", t.near (-12345) 1024)].map fun (tag, b) => digitCase t tag b

/-- 40桁を超える桁数の検査（値は、有効桁の多い値、最小の非正規化数、最大の値） -/
def longCases : List ExecCase :=
  let vs (t : Ty) : List Nat := [t.near (-1) 3, 1, t.format.expAll * 2 ^ t.format.fw - 1]
  ([double, float].flatMap fun t => [specCase s!"long_fixed_{t.name}" t ([41, 60, 61, 99, 128, 200, 256, 329, 330].map fixed) (vs t), specCase s!"long_sci_{t.name}" t ([41, 45, 50, 55, 59, 60].map sci) (vs t)]) ++
    [specCase "over_fixed" double ([331, 400].map fixed) (vs double), specCase "over_sci" double ([61, 80].map sci) (vs double)]

/-- 幅を1から30まで変えて、1行ずつ出力する検査 -/
def widthCases : List ExecCase := [double, float].flatMap fun t => ([("default", none, false), ("left", some (' ', .left), false), ("right", some ('.', .right), false), ("middle", some ('~', .center), false), ("padded", none, true)] : List (String × Option (Char × Format.Align) × Bool)).map fun (tag, align, zero) =>
  let name := s!"width_{t.name}_{tag}"
  let specs : List Format.Spec := (List.range 30).flatMap fun w => [{ align, zero, width := w + 1, prec := some 2 }, { align, zero, width := w + 1, prec := some 1, kind := some .scientific }]
  let vs := [t.near (-31415) 1000, t.near 995 10]
  written name [t.ofBits, s!"void {name}({t.name} v) \{\n" ++ String.join (specs.map fun s => s!"    println(\"[{hole "v" s}]\");\n") ++ "}"] (vs.map fun b => s!"{name}({t.lit b});") (vs.flatMap fun b => specs.map fun s => "[" ++ (t.textOf s b).getD "?" ++ "]")

end CmVerify.Items.Nat.RtFmt02
