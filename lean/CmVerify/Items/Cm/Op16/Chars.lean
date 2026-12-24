import CmVerify.Items.Cm.Op16.Places

/-!
# CM-OP-16 の、文字リテラルを書いた式

`char` の値を、文字リテラル（`'a'`）で書いた式を、整数の式と同じ場所に書いて確かめる。
他のまとまりでは、`char` の値を整数からの `as`（`97 as char`）で書いている。

- 文字リテラルだけの初期化子と、文字リテラルを含む式（`as`、比較、三項演算子）を、別の検査にする
- 期待値は、文字の番号を `char` の値として、`Spec.Constant` の定義で求める
-/

namespace CmVerify.Items.Cm.Op16

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Constant

/-- 葉を書く（`char` の値は文字リテラルで、他の葉はリテラルで書く） -/
def charLeaf : Expr → String
  | .num .char v => if v == 10 then "'\\n'" else s!"'{Char.ofNat v.toNat}'"
  | e => litLeaf e

/-- 文字リテラルだけの初期化子（`'a'`、`'Z'`、`'0'`、`'\n'`） -/
def charDirectGroup : Group := groupOf "direct" (.int .char) [n .char 97, n .char 90, n .char 48, n .char 10]

/-- 文字リテラルを含む式 -/
def charOpsGroup : Group :=
  { name := "ops"
    entries := [
      { ty := .int .int, expr := .cast (.int .int) (n .char 102) },
      { ty := .int .char, expr := .cast (.int .char) (n .int 103) },
      { ty := .bool, expr := .cmp .lt (n .char 97) (n .char 98) },
      { ty := .bool, expr := .cmp .eq (n .char 120) (n .char 120) },
      { ty := .bool, expr := .cmp .ne (n .char 120) (n .char 121) },
      { ty := .bool, expr := .cmp .ge (n .char 65) (n .char 97) },
      { ty := .int .char, expr := .cond (.bool true) (n .char 104) (n .char 105) },
      { ty := .int .char, expr := .cond (.cmp .gt (n .char 104) (n .char 105)) (n .char 104) (n .char 105) },
      { ty := .int .int, expr := .bin .add (.cast (.int .int) (n .char 97)) (n .int 1) },
      { ty := .int .char, expr := .cast (.int .char) (.bin .add (.cast (.int .int) (n .char 97)) (n .int 1)) } ] }

/-- 文字リテラルを書く場所 -/
def charPlaces : List Route :=
  [{ place := .gconst }, { place := .gvar }, { place := .gelem }, { place := .gfield },
   { place := .lconst }, { place := .localVar }, { place := .param }]

/-- まとまりを、文字リテラルで書いて、1つの検査にする -/
def charCase (r : Route) (g : Group) : ExecCase :=
  let stem := s!"charlit_{r.tag}_{g.name}"
  let label := s!"{r.label}（文字リテラルで書く）"
  let parts := g.entries.zipIdx.map fun (e, i) =>
    partsAt r.place label charLeaf (fun _ => []) (renderTop charLeaf) stem e i
  { name := stem
    decls := dedup (parts.flatMap (·.1))
    body := parts.flatMap (·.2.1)
    expect := parts.flatMap (·.2.2) }

/-- 文字リテラルの検査 -/
def charCases : List ExecCase :=
  charPlaces.flatMap fun r => [charCase r charDirectGroup, charCase r charOpsGroup]

-- 文字リテラルの書き方
#guard charLeaf (n .char 97) == "'a'" && charLeaf (n .char 10) == "'\\n'" && charLeaf (n .int 103) == "103"
-- 全ての式は、値が決まる
#guard [charDirectGroup, charOpsGroup].all fun g => g.entries.all fun e => e.usable && !e.isUnspec
-- 文字リテラルだけの初期化子の値は、文字の番号である
#guard (charCase { place := .gvar } charDirectGroup).expect.map (·.text) == ["97", "90", "48", "10"]
#guard (charCase { place := .gvar } charDirectGroup).decls == [
  "char charlit_gvar_direct_0 = 'a';", "char charlit_gvar_direct_1 = 'Z';", "char charlit_gvar_direct_2 = '0';",
  "char charlit_gvar_direct_3 = '\\n';" ]
#guard (charCase { place := .gvar } charDirectGroup).body.take 1 == ["println(\"{charlit_gvar_direct_0 as int}\");"]
-- 文字リテラルを含む式の値
#guard (charCase { place := .gconst } charOpsGroup).expect.map (·.text) ==
  ["102", "103", "true", "true", "true", "false", "104", "105", "98", "98"]
#guard (charCase { place := .gconst } charOpsGroup).decls.take 3 == [
  "const int charlit_gconst_ops_0 = 'f' as int;", "const char charlit_gconst_ops_1 = 103 as char;",
  "const bool charlit_gconst_ops_2 = 'a' < 'b';" ]
-- 配列の要素、構造体のフィールド、仮引数で計算する関数に書く形
#guard (charCase { place := .gelem } charDirectGroup).decls.take 1 == ["char[2] charlit_gelem_direct_0 = ['a', 'a'];"]
#guard (charCase { place := .gfield } charDirectGroup).decls.take 2 ==
  ["struct Box_char { char v; long tail; }", "Box_char charlit_gfield_direct_0 = Box_char { v: 'a', tail: 77 };"]
#guard
  let c := charCase { place := .param } charDirectGroup
  c.decls.take 1 == ["char charlit_param_direct_0(char p0) { return p0; }"] &&
  c.body.take 2 == ["char r0 = charlit_param_direct_0('a');", "println(\"{r0 as int}\");"]
#guard charCases.length == 14

end CmVerify.Items.Cm.Op16
