import CmVerify.Items.Nat.RtFmt02.Sweep

/-!
# NAT-RT-FMT-02 の、擬似乱数の検査

型、書式の指定、値の組を、種から作る。
1つの検査は、1つの型について、最大8個の書式で、8個の値を出力する（文書から表記が決まらない値のある書式は、使わない）。
-/

namespace CmVerify.Items.Nat.RtFmt02

open CmVerify.Gen
open CmVerify.Spec

abbrev Roll := StateM Nat

/-- `0` 以上 `n` 未満の数 -/
def roll (n : Nat) : Roll Nat := modifyGet fun s => let s := lcgNext s; (s / 65536 % n, s)

def choose [Inhabited α] (xs : List α) : Roll α := do let i ← roll xs.length; return xs[i]!

def rollSpec : Roll Format.Spec := do
  let kind ← choose [none, none, some Format.Kind.scientific]
  let p ← roll 24
  let some' ← roll 4
  let prec := if some' == 0 then none else some p
  let width ← roll 50
  let shape ← roll 4
  if shape == 0 then return { kind, prec }
  if shape == 1 then return { kind, prec, width }
  if shape == 2 then return { kind, prec, width := width + 1, zero := true }
  let fill ← choose [' ', '*', '.', '_', '=', 'x', '8', 'é', '語']
  let side ← choose [Format.Align.left, .right, .center]
  return { kind, prec, width := width + 1, align := some (fill, side) }

/-- 値（全ての指数、-40から60の指数、短い10進数、端の値） -/
def rollValue (t : Ty) : Roll Nat := do
  let i ← roll 1000000
  let way ← roll 4
  let digits ← roll 100000
  let scale ← roll 12
  let sign ← roll 2
  let named ← choose t.named
  let b := match way with
    | 0 => (anyBits t).bits i
    | 1 => (nearBits t).bits i
    | 2 => t.near (if sign == 0 then digits else 0 - (digits : Int)) (10 ^ scale)
    | _ => named.2
  return if t.signed then b else b % 2 ^ (t.format.ew + t.format.fw)

def randomCase (seed i : Nat) : ExecCase :=
  let gen : Roll (Ty × List Format.Spec × List Nat) := do
    let t ← choose tys
    let mut specs := []
    let mut vs := []
    for _ in [0:8] do
      specs := specs ++ [← rollSpec]
      vs := vs ++ [← rollValue t]
    return (t, { width := 40, align := some ('-', .center), prec := some 1, kind := some .scientific } :: specs, vs.filter fun b => !(Float.isNeg t.format b && b % 2 ^ (t.format.ew + t.format.fw) == 0))
  let (t, specs, vs) := (gen.run (seed * 1000003 + i * 7919 + 13)).1
  let used := specs.filter fun s => vs.all fun b => (t.textOf s b).isSome
  let name := s!"random_{i}"
  written name [t.ofBits, s!"void {name}({t.name} v) \{\n" ++ String.join (used.zipIdx.map fun (s, k) =>
      if k % 2 == 0 then s!"    println(\"[{hole "v" s}]\");\n" else s!"    string s{k} = \"[{hole "v" s}]\";\n    println(s{k});\n") ++ "}"]
    (vs.map fun b => s!"{name}({t.lit b});") (vs.flatMap fun b => used.map fun s => "[" ++ (t.textOf s b).getD "?" ++ "]")

def randomCases (level : Level) (seed : Nat) : List ExecCase := (List.range (match level with | .quick => 60 | .full => 400)).map (randomCase seed)

end CmVerify.Items.Nat.RtFmt02
