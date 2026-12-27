import CmVerify.Items.Nat.RtFmt01.Layout

/-!
# NAT-RT-FMT-01 の、擬似乱数の検査

型、書式の指定（基数、幅、整列、埋める文字、ゼロ埋め）、値の組を、種から作る。
1つの検査は、1つの型について、8個の書式で、8個の値を出力する。
-/

namespace CmVerify.Items.Nat.RtFmt01

open CmVerify.Gen
open CmVerify.Spec

abbrev Roll := StateM Nat

/-- `0` 以上 `n` 未満の数 -/
def roll (n : Nat) : Roll Nat := modifyGet fun s => let s := lcgNext s; (s / 65536 % n, s)

def choose [Inhabited α] (xs : List α) : Roll α := do let i ← roll xs.length; return xs[i]!

/-- 書式の指定（文書から文字列が1つに決まるもの） -/
def rollSpec : Roll Format.Spec := do
  let kind ← choose [none, none, some Format.Kind.hex, some .hexUpper, some .octal, some .binary]
  let width ← roll 45
  let shape ← roll 5
  if shape == 0 then return { kind }
  if shape == 1 then return { kind, width }
  if shape == 2 then return { kind, width := width + 1, zero := true }
  let fill ← choose (' ' :: fills.filter (· != '0'))
  let side ← choose [Format.Align.left, .right, .center]
  return { kind, width := width + 1, align := some (fill, side) }

/-- 型の範囲の値（桁数の違う値、端の値、範囲の全体） -/
def rollValue (ty : Ty) : Roll Int := do
  let i ← roll 100000
  let way ← roll 3
  if way == 0 then choose (edges ty) else return pick ty (if way == 1 then i else i % (4 * ty.width))

def randomCase (seed i : Nat) : ExecCase :=
  let gen : Roll (Ty × List Format.Spec × List Int) := do
    let ty ← choose Index.IndexTy.all
    let mut specs := []
    let mut vs := []
    for _ in [0:8] do
      specs := specs ++ [← rollSpec]
      vs := vs ++ [← rollValue ty]
    return (ty, specs, vs)
  let (ty, specs, vs) := (gen.run (seed * 1000003 + i * 7919 + 11)).1
  let name := s!"random_{i}"
  let quoted (s : Format.Spec) : String := ((hole "v" s).replace "\\" "\\\\").replace "\"" "\\\""
  -- 前の半分は `println` の引数に、後ろの半分は変数の初期化子に書く
  written name [s!"void {name}({ty.name} v) \{\n" ++ String.join ((specs.take 4).map fun s => s!"    println(\"[{quoted s}]\");\n") ++ s!"    string s = \"[{"|".intercalate ((specs.drop 4).map quoted)}]\";\n    println(s);\n}"]
    (vs.map fun v => s!"{name}({lit ty v});")
    (vs.flatMap fun v => ((specs.take 4).map fun s => "[" ++ textOf ty s v ++ "]") ++ ["[" ++ "|".intercalate ((specs.drop 4).map fun s => textOf ty s v) ++ "]"])

def randomCases (level : Level) (seed : Nat) : List ExecCase := (List.range (match level with | .quick => 60 | .full => 400)).map (randomCase seed)

end CmVerify.Items.Nat.RtFmt01
