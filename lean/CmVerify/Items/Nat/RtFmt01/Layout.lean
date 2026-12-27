import CmVerify.Items.Nat.RtFmt01.Values

/-!
# NAT-RT-FMT-01 の、幅、整列、埋める文字の検査

- `width_`: 1から34までの全ての幅を、5通りの整列（指定なし、左、右、中央、ゼロ埋め）と、10進、16進について確かめる
- `wide_`: 大きい幅（2のべき乗の前後と、10万まで）を、長さと検査値で確かめる
- `fill_`: 埋める文字を、ASCIIの印字できる全ての文字と、非ASCIIの文字について確かめる
  - 書式の指定の区切りと重なる `{`、`}`、`:` は除く
  - 負の値を `0` で埋めて右に寄せる形は、符号の位置が文書から決まらないので除く
-/

namespace CmVerify.Items.Nat.RtFmt01

open CmVerify.Gen
open CmVerify.Spec

def aligns : List (String × Option (Char × Format.Align) × Bool) := [
  ("default", none, false), ("left", some (' ', .left), false), ("right", some (' ', .right), false), ("middle", some (' ', .center), false), ("padded", none, true)]

def tyNamed (n : String) : Ty := (Index.IndexTy.all.find? (·.name == n)).getD Index.IndexTy.all.head!

/-- 全ての幅を1行ずつ出力する検査 -/
def widthCase (ty : Ty) (base : String × Option Format.Kind) (a : String × Option (Char × Format.Align) × Bool) : ExecCase :=
  let name := s!"width_{ty.name}_{base.1}_{a.1}"
  let specs : List Format.Spec := (List.range 34).map fun (w : Nat) => { align := a.2.1, zero := a.2.2, width := w + 1, kind := base.2 }
  let vs : List Int := dedup [ty.maxVal, if ty.signed then -73 else 73, 5]
  written name [s!"void {name}({ty.name} v) \{\n" ++ String.join (specs.map fun s => s!"    println(\"[{hole "v" s}]\");\n") ++ "}"]
    (vs.map fun v => s!"{name}({lit ty v});") (vs.flatMap fun v => specs.map fun s => "[" ++ textOf ty s v ++ "]")

def widthCases : List ExecCase :=
  ["int", "uint", "long", "ulong"].flatMap fun n => [("decimal", none), ("hex", some Format.Kind.hex)].flatMap fun b => aligns.map (widthCase (tyNamed n) b)

def wideWidths : List Nat := [63, 64, 65, 127, 128, 129, 255, 256, 257, 511, 512, 513, 1000, 1023, 1024, 1025, 4095, 4096, 4097, 65535, 65536, 100000]

def wideCases : List ExecCase := aligns.map fun a =>
  let name := s!"wide_{a.1}"
  let specs : List Format.Spec := wideWidths.map fun w => { align := a.2.1, zero := a.2.2, width := w }
  let ty := tyNamed "int"
  written name [mixDecl, s!"void {name}(int v) \{\n" ++ String.join (specs.zipIdx.map fun (s, i) => s!"    string s{i} = \"{hole "v" s}\";\n    println(\"\{s{i}.len()} \{mix(7, s{i})}\");\n") ++ "}"]
    [s!"{name}({lit ty (-42)});"] (specs.map fun s => let t := textOf ty s (-42); s!"{Text.len t} {mix 7 t}")

/-- 埋める文字 -/
def fills : List Char := ((List.range 95).map fun (i : Nat) => Char.ofNat (32 + i)).filter (fun c => !['{', '}', ':'].contains c) ++ ['é', 'ß', 'あ', '語', '😀']

def fillCases : List ExecCase := [("left", Format.Align.left), ("right", .right), ("middle", .center)].flatMap fun (tag, a) => [("plus", 42), ("minus", (-42 : Int))].map fun (sign, v) =>
  let name := s!"fill_{tag}_{sign}"
  let ty := tyNamed "int"
  let specs : List Format.Spec := (fills.filter fun c => !(c == '0' && v < 0)).map fun c => { align := some (c, a), width := 8 }
  let quoted (s : Format.Spec) : String := ((hole "v" s).replace "\\" "\\\\").replace "\"" "\\\""
  written name [s!"void {name}(int v) \{\n" ++ String.join (specs.map fun s => s!"    println(\"[{quoted s}]\");\n") ++ "}"] [s!"{name}({lit ty v});"] (specs.map fun s => "[" ++ textOf ty s v ++ "]")

end CmVerify.Items.Nat.RtFmt01
