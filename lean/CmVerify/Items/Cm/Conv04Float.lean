import CmVerify.Items.Cm.Conv02.Types

/-!
# CM-CONV-04 への追加: `char` と浮動小数の間の `as`

`docs/architecture/codegen-native/numeric-and-casts.md` は、浮動小数から整数への変換を、次のように定めている。

- 小数部を切り捨て、範囲の外の値は、近い方の端の値になり、NaNは `0` になる
- `char` への変換も、符号なしの整数と同じ命令（`fptoui_sat`）を使う（`char` は符号なし8ビットなので、`0` から `255` に収まる）

`char` から浮動小数への変換は、符号なしの8ビットの値になる（`docs/design/CANONICAL_SPEC.md` の10.8節の `char` の値を、10.2節のとおりに変換する）。

元の `CM-CONV-04` は、整数との間だけを確かめている。

| 名前の始まり | 形 |
|---|---|
| `char_run_` | 浮動小数の値の配列をループで回し、`char` へ変換する |
| `char_const_` | リテラル、`const`、グローバル変数の初期化子の中で、`char` へ変換する |
| `char_to_` | `0x80` より小さいリテラルと、整数から作った `char` を、浮動小数へ変換する |
| `char_high_` | `0x80` 以上の `char` のリテラルを、浮動小数へ変換する |
-/

namespace CmVerify.Items.Cm.Conv04Float

open CmVerify.Gen
open CmVerify.Spec.Float
open CmVerify.Items.Cm.Conv02

/-- 浮動小数を `char` へ変換した値 -/
def toChar (t : FloatTy) (bits : Nat) : Int :=
  match truncate t.fmt bits with
  | some v => max 0 (min 255 v)
  | none => if isNaN t.fmt bits || isNeg t.fmt bits then 0 else 255

#guard toChar .double 0x4050733333333333 == 65
#guard toChar .double 0x4072C00000000000 == 255
#guard toChar .double 0xBFF0000000000000 == 0
#guard toChar .double 0x7FF0000000000000 == 255

/-- 変換する値（`127` と `255` の前後、範囲の外、無限大、NaN） -/
def values (t : FloatTy) : List Nat :=
  let f := t.fmt
  let of := fun (x : Int × Nat) => ofRat f x.1 x.2 false
  let half := [(0, 1), (1, 2), (1, 1), (659, 10), (127, 1), (255, 2), (128, 1), (200, 1), (511, 2), (255, 1), (256, 1), (300, 1), (65601, 1), (2 ^ 40, 1)].map of ++
    [infBits f false - 1, infBits f false, nanBits f]
  if t.nonNeg then half else half ++ half.map (signBit f true + ·)

def num (t : FloatTy) : NumTy := .flt t

/-- 値の配列をループで回す検査 -/
def runCase (t : FloatTy) : ExecCase :=
  let vs := values t
  { name := s!"char_run_{t.name}"
    decls := (num t).loadDecls ++ [s!"char letter_{t.name}({t.name} d) \{ return d as char; }"]
    body := [s!"{(num t).storeTy}[{vs.length}] xs = [{", ".intercalate (vs.map fun (v : Nat) => intText v)}];", s!"for (int i = 0; i < {vs.length}; i++) \{",
      s!"    println(\"\{letter_{t.name}({(num t).load "xs[i]"}) as int}\");", "}"]
    expect := vs.map fun v => Line.exact (toString (toChar t v)) s!"{hex t.fmt v} as char" }

/-- リテラルで書ける値（表記と、変換した値） -/
def written : List (String × Nat) := [("65.9", 65), ("0.5", 0), ("127.0", 127), ("128.0", 128), ("255.5", 255), ("300.0", 255), ("-1.0", 0), ("-0.5", 0)]

/-- リテラル、`const`、グローバル変数の初期化子の中の変換 -/
def constCase (t : FloatTy) : ExecCase :=
  let ws := (written.filter fun (s, _) => !(t.nonNeg && s.startsWith "-")).zipIdx
  let atom := fun (s : String) => if t == .double then (if s.startsWith "-" then s!"({s})" else s) else s!"({s} as {t.name})"
  { name := s!"char_const_{t.name}"
    decls := ws.map fun ((s, _), i) => s!"char g_{t.name}_{i} = {atom s} as char;"
    body := ws.flatMap fun ((s, _), i) => [s!"println(\"\{({atom s} as char) as int}\");", s!"const {t.name} c{i} = {s};", s!"println(\"\{(c{i} as char) as int}\");", s!"println(\"\{g_{t.name}_{i} as int}\");"]
    expect := ws.flatMap fun ((s, v), _) => ["リテラル", "const", "グローバル変数"].map fun w => Line.exact (toString v) s!"{w}の {s} as char（{t.name}）" }

/-- `0x80` より小さい値のリテラルと、整数から作った値 -/
def low : List (String × Nat) := [("'A'", 65), ("'\\0'", 0), ("'\\x7f'", 127), ("(128 as char)", 128), ("(255 as char)", 255)]

/-- `0x80` 以上の値のリテラル -/
def high : List (String × Nat) := [("'\\x80'", 128), ("'\\xc8'", 200), ("'\\xff'", 255)]

/-- `char` から浮動小数への変換 -/
def fromCase (stem : String) (cs : List (String × Nat)) (t : FloatTy) : ExecCase :=
  let name := s!"char_{stem}_{t.name}"
  { name
    decls := (num t).showDecls ++ [s!"{t.name} {name}(char c) \{ return c as {t.name}; }"]
    body := cs.zipIdx.flatMap fun ((s, _), i) => [s!"println(\"\{{(num t).shown s!"{name}({s})"}}\");", s!"char c{i} = {s};", s!"println(\"\{{(num t).shown s!"c{i} as {t.name}"}}\");"]
    expect := cs.flatMap fun (s, v) => ["仮引数", "ローカル変数"].map fun w => Line.exact (toString (ofRat t.fmt v 1 false)) s!"{w}の {s} as {t.name}" }

def batches (_ : Level) (_ : Nat) : List Batch :=
  FloatTy.all.map fun t => { name := s!"char-{t.name}", cases := [runCase t, constCase t, fromCase "to" low t, fromCase "high" high t] }

def item : Item := { id := "CM-CONV-04", minCases := 16, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Conv04Float
