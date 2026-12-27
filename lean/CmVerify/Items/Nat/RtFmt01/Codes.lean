import CmVerify.Items.Nat.RtFmt01.Values

/-!
# NAT-RT-FMT-01 の、文字コードの検査

`:c` は、`int`、`uint`、`long`、`ulong` の値を、その番号の文字にする。

- `code_char_`: UTF-8のバイト数の境目の文字を、そのまま出力する
- `code_every_`: Unicodeの全ての文字（サロゲートを除く）を、4096個ずつの検査値にする
  - NUL（`0`）は、文字列の途中の `'\0'` の扱いの検査（`CM-OP-12` など）と重なるので除く
-/

namespace CmVerify.Items.Nat.RtFmt01

open CmVerify.Gen
open CmVerify.Spec

def codeTys : List Ty := ["int", "uint", "long", "ulong"].map tyByName
where tyByName (n : String) : Ty := (Index.IndexTy.all.find? (·.name == n)).getD Index.IndexTy.all.head!

def codeSpec : Format.Spec := { kind := some .char }

/-- そのまま出力する文字の番号 -/
def points : List Nat := [33, 48, 65, 97, 126, 0xa1, 0xe9, 0x3b1, 0x7ff, 0x800, 0x3042, 0x65e5, 0xd7a3, 0xf900, 0xfffd, 0x10000, 0x1f600, 0x20bb7, 0x2fa1d]

def charCase (ty : Ty) : ExecCase :=
  written s!"code_char_{ty.name}" [s!"void code_char_{ty.name}({ty.name} v) \{\n    println(\"[{hole "v" codeSpec}]\");\n    string s = \"{hole "v" codeSpec}\";\n    println(\"\{s.len()} \{s.byte_len()}\");\n}"]
    (points.map fun (p : Nat) => s!"code_char_{ty.name}({lit ty (p : Int)});")
    (points.flatMap fun (p : Nat) => let t := textOf ty codeSpec (p : Int); [s!"[{t}]", s!"{Text.len t} {Text.byteLen t}"])

/-- 1つのまとまり（4096個）の番号 -/
def block (b stride : Nat) : List Nat := ((List.range (4096 / stride)).map (b * 4096 + · * stride)).filter fun p => p != 0 && !(0xd800 ≤ p && p ≤ 0xdfff)

/-- 全ての文字の検査値（`stride` 個おき） -/
def everyCode (blocks stride : Nat) (ty : Ty) : ExecCase :=
  let name := s!"code_every_{ty.name}"
  written name
    [mixDecl, s!"void {name}() \{\n    for (int b = 0; b < {blocks}; b++) \{\n        uint h = 7;\n        for (int k = 0; k < 4096; k = k + {stride}) \{\n            int p = b * 4096 + k;\n            if (p == 0 || (p >= 55296 && p <= 57343)) \{\n                continue;\n            }\n            {ty.name} v = p as {ty.name};\n            string s = \"{hole "v" codeSpec}\";\n            h = mix(h, s);\n        }\n        println(\"\{b} \{h}\");\n    }\n}"]
    [s!"{name}();"]
    ((List.range blocks).map fun (b : Nat) => s!"{b} {(block b stride).foldl (fun h (p : Nat) => mix h (textOf ty codeSpec (p : Int))) (7 : UInt32)}")

def codeCases (blocks : Nat) : List ExecCase := codeTys.map charCase ++ codeTys.zipIdx.map fun (ty, i) => everyCode blocks (if i == 0 then 1 else 8) ty

end CmVerify.Items.Nat.RtFmt01
