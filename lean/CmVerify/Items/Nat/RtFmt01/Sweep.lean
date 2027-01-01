import CmVerify.Items.Nat.RtFmt01.Values

/-!
# NAT-RT-FMT-01 の、値の範囲の全体の検査

- `every_`: 8ビットの型の全ての値を、そのまま出力する。16ビットの型の全ての値は、2048個ずつの検査値にする
- `sweep_`: 32ビットと64ビットの型の値を、`pick` の順に16384個（`full` では65536個）整形し、1024個ずつの検査値にする
- `edge_`: 端の値を、10進、16進（小文字と大文字）、8進、2進で出力する

検査値は、整形した文字列の全てのバイトから計算する（`mix`）。
1つの値の1文字だけが違っても、その組の検査値が変わる。
-/

namespace CmVerify.Items.Nat.RtFmt01

open CmVerify.Gen
open CmVerify.Spec

/-- 8ビットの型の全ての値を、16個ずつ1行に出力する検査 -/
def everyByte (ty : Ty) (tag : String) (s : Format.Spec) : ExecCase :=
  written s!"every_{ty.name}_{tag}"
    [s!"void every_{ty.name}_{tag}() \{\n    for (int row = 0; row < 16; row++) \{\n        for (int k = 0; k < 16; k++) \{\n            {ty.name} v = (row * 16 + k + ({ty.minVal})) as {ty.name};\n            print(\"{hole "v" s} \");\n        }\n        println(\"|\");\n    }\n}"]
    [s!"every_{ty.name}_{tag}();"]
    ((List.range 16).map fun (r : Nat) => String.join ((List.range 16).map fun (k : Nat) => textOf ty s (((r * 16 + k : Nat) : Int) + ty.minVal) ++ " ") ++ "|")

/-- 値を順に整形して、`size` 個ずつの検査値を `blocks` 行に出力する検査（`value` は `i` 番目の値の式） -/
def hashed (name : String) (ty : Ty) (s : Format.Spec) (decls : List String) (value : String) (at' : Nat → Int) (blocks size : Nat) : ExecCase :=
  written name
    (mixDecl :: decls ++ [s!"void {name}() \{\n    for (int b = 0; b < {blocks}; b++) \{\n        uint h = 7;\n        for (int k = 0; k < {size}; k++) \{\n            int i = b * {size} + k;\n            {ty.name} v = {value};\n            string s = \"{hole "v" s}\";\n            h = mix(h, s);\n        }\n        println(\"\{b} \{h}\");\n    }\n}"])
    [s!"{name}();"]
    ((List.range blocks).map fun (b : Nat) => s!"{b} {(List.range size).foldl (fun h (k : Nat) => mix h (textOf ty s (at' (b * size + k)))) (7 : UInt32)}")

def tysOf (w : Nat) : List Ty := Index.IndexTy.all.filter (·.width == w)

def everyCases (blocks : Nat) : List ExecCase :=
  (tysOf 8).flatMap (fun ty => forms.map fun (tag, s) => everyByte ty tag s) ++
  (tysOf 16).flatMap fun ty => forms.map fun (tag, s) => hashed s!"every_{ty.name}_{tag}" ty s [] s!"(i + ({ty.minVal})) as {ty.name}" (fun i => (i : Int) + ty.minVal) blocks 2048

def sweepCases (blocks : Nat) : List ExecCase :=
  (Index.IndexTy.all.filter (·.width ≥ 32)).flatMap fun ty => forms.map fun (tag, s) => hashed s!"sweep_{ty.name}_{tag}" ty s [pickDecl ty] s!"pick_{ty.name}(i)" (pick ty) blocks 1024

/-- 端の値を、5通りの表記で1行ずつ出力する検査 -/
def edgeCase (ty : Ty) : ExecCase :=
  let vs := edges ty
  let used := (forms.take 5).map (·.2)
  written s!"edge_{ty.name}"
    [s!"void edge_{ty.name}({ty.name}[] vs) \{\n    for (int i = 0; i < vs.len() as int; i++) \{\n        {ty.name} v = vs[i];\n        println(\"{" ".intercalate (used.map (hole "v"))}\");\n    }\n}"]
    ([s!"{ty.name}[] vs = ["] ++ ((rows 8 vs).zipIdx.map fun (r, i) => (if i == 0 then "    " else "    , ") ++ ", ".intercalate (r.map (lit ty))) ++ ["];", s!"edge_{ty.name}(vs);"])
    (vs.map fun v => " ".intercalate (used.map fun s => textOf ty s v))

def edgeCases : List ExecCase := Index.IndexTy.all.map edgeCase

end CmVerify.Items.Nat.RtFmt01
