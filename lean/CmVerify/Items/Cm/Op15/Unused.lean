import CmVerify.Items.Cm.Op15.Kinds

/-!
# CM-OP-15 の、使っていない領域の内容に結果が左右されないことの検査

大きさの違う変種が混ざるユニオン（`Mix = tiny | long | string | Trio`）で、小さい変種どうしの比較が、小さい変種が使わない領域の内容に左右されないことを確かめる。

- 大きい変種の値（全てのビットが1の `Trio`、全てのビットが1の `long`、16文字の `string`）を置いた場所へ、`tiny` の値を書いてから比べる
- 書く経路
  - 変数への代入
  - 配列の要素への代入
  - 仮引数への代入（関数の中で書き換えて返す）
  - ポインタを通した代入
  - 構造体のフィールドへの代入
  - 関数の中で、ローカル変数へ代入してからの戻り値
- 比べる相手は、新しく作った同じ値の `tiny` と、違う値の `tiny` である
- 値を書くのは、代入だけである（ポインタを通して、値のバイトを直接書き換えることはしない）
- `tiny` の値は、関数の中の表からループで渡す

`CmVerify/Spec/Variant.lean` の規則では、比較の結果は、アクティブな変種の番号と中身だけで決まる。
-/

namespace CmVerify.Items.Cm.Op15

open CmVerify.Gen
open CmVerify.Spec

/-- 先に置く、大きい変種の値 -/
inductive Big where
  /-- 全てのビットが1の `Trio`（24バイト） -/
  | trio
  /-- 全てのビットが1の `long`（8バイト） -/
  | wide
  /-- 16文字の `string` -/
  | text
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Big

/-- 名前（生成する関数と、検査の名前に使う） -/
def name : Big → String
  | .trio => "Trio"
  | .wide => "long"
  | .text => "string"

/-- 値を作る関数の名前 -/
def fn (b : Big) : String := s!"big_{b.name}"

/-- 値を作る関数 -/
def decl : Big → String
  | .trio => "Mix big_Trio() { Trio b = Trio{a: -1, b: -1, c: -1}; return b as Mix; }"
  | .wide => "Mix big_long() { long b = -1; return b as Mix; }"
  | .text => "Mix big_string() { string b = \"zzzzzzzzzzzzzzzz\"; return b as Mix; }"

/-- 全ての大きい変種 -/
def all : List Big := [.trio, .wide, .text]

end Big

/-- `tiny` の値を、ユニオンへ変換して返す関数 -/
def smallDecl : String := "Mix small(tiny t) { return t as Mix; }"

/-- 値を書く経路 -/
inductive Route where
  | assign
  | element
  | param
  | pointer
  | field
  | ret
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Route

/-- 名前（検査の名前に使う） -/
def name : Route → String
  | .assign => "assign"
  | .element => "element"
  | .param => "param"
  | .pointer => "pointer"
  | .field => "field"
  | .ret => "return"

/-- 説明 -/
def note : Route → String
  | .assign => "変数への代入"
  | .element => "配列の要素への代入"
  | .param => "仮引数への代入"
  | .pointer => "ポインタを通した代入"
  | .field => "構造体のフィールドへの代入"
  | .ret => "関数の中のローカル変数への代入と、その戻り値"

/-- 全ての経路 -/
def all : List Route := [.assign, .element, .param, .pointer, .field, .ret]

/-- 経路が使う宣言 -/
def decls (r : Route) (b : Big) : List String :=
  match r with
  | .param => ["Mix over_param(Mix m, tiny t) { m = small(t); return m; }"]
  | .pointer => ["void over_ptr(Mix* m, tiny t) { *m = small(t); }"]
  | .field => ["struct Keep { Mix m; int id; }"]
  | .ret => [s!"Mix remade_{b.name}(tiny t) \{ Mix r = {b.fn}(); r = small(t); return r; }"]
  | _ => []

/-- 大きい変種の値を置いた場所へ、`tiny` の値 `t` を書く文と、書いた後の値を表す式 -/
def write (r : Route) (b : Big) : List String × String :=
  match r with
  | .assign => ([s!"Mix x = {b.fn}();", "x = small(t);"], "x")
  | .element => ([s!"Mix[2] cells = [{b.fn}(), {b.fn}()];", "cells[1] = small(t);"], "cells[1]")
  | .param => ([s!"Mix x = over_param({b.fn}(), t);"], "x")
  | .pointer => ([s!"Mix x = {b.fn}();", "over_ptr(&x, t);"], "x")
  | .field => ([s!"Keep h = Keep\{m: {b.fn}(), id: 1};", "h.m = small(t);"], "h.m")
  | .ret => ([s!"Mix x = remade_{b.name}(t);"], "x")

end Route

/-- 書く `tiny` の値（順に、次の値を「違う値」として比べる） -/
def smallVals : List Int := [5, -1, 0]

/-- `tiny` の値を持つ `Mix` の値 -/
def smallValue (v : Int) : Variant.Value := { tag := 0, payload := .int 8 v }

/-- 大きい変種 `b` の値を置いた場所へ、経路 `r` で `tiny` の値を書いてから比べる検査 -/
def unusedCase (r : Route) (b : Big) : ExecCase :=
  let s := mixSubject
  let n := smallVals.length
  let (stmts, x) := r.write b
  { name := s!"unused_{r.name}_{b.name}"
    decls := s.decls ++ [b.decl, smallDecl] ++ r.decls b
    body := [
      table "tiny" "ts" (smallVals.map toString),
      s!"for (int p = 0; p < {n}; p++) \{",
      "    tiny t = ts[p];",
      s!"    tiny u = ts[(p + 1) % {n}];",
      "    Mix same = small(t);",
      "    Mix differ = small(u);" ] ++
      indented stmts ++ [
      "    " ++ printExprs [
        s!"{x} == same", s!"{x} != same", s!"{x} == differ", s!"{x} != differ",
        s!"{s.cmpName .eq}({x}, same)", s!"{s.cmpName .ne}({x}, differ)" ],
      "}" ]
    expect := (List.range n).map fun p =>
      let t := smallValue (smallVals.getD p 0)
      let u := smallValue (smallVals.getD ((p + 1) % n) 0)
      lineOf [Variant.eq t t, Variant.ne t t, Variant.eq t u, Variant.ne t u, Variant.eq t t, Variant.ne t u]
        s!"{b.name} の値を置いた場所へ tiny の {smallVals.getD p 0} を書いた値（{r.note}）と、新しく作った同じ値、違う値 {smallVals.getD ((p + 1) % n) 0} との == と !=" }

/-- 使っていない領域の検査 -/
def unusedCases : List ExecCase := Route.all.flatMap fun r => Big.all.map (unusedCase r)

-- どの検査も、同じ値とは等しく、違う値とは等しくない
#guard unusedCases.all fun c => c.expect.length == 3 && c.expect.all (·.text == "true false false true true true")
-- 大きい変種は、`tiny` より大きい型である（`Mix` の変種の番号 `1` から `3`）
#guard mixSubject.arms.map (·.ty) == ["tiny", "long", "string", "Trio"]
#guard (unusedCase .assign .trio).body == [
  "tiny[3] ts = [5, -1, 0];",
  "for (int p = 0; p < 3; p++) {",
  "    tiny t = ts[p];",
  "    tiny u = ts[(p + 1) % 3];",
  "    Mix same = small(t);",
  "    Mix differ = small(u);",
  "    Mix x = big_Trio();",
  "    x = small(t);",
  "    println(\"{x == same} {x != same} {x == differ} {x != differ} {eq_Mix(x, same)} {ne_Mix(x, differ)}\");",
  "}" ]
#guard (unusedCase .field .text).body.drop 6 == [
  "    Keep h = Keep{m: big_string(), id: 1};",
  "    h.m = small(t);",
  "    println(\"{h.m == same} {h.m != same} {h.m == differ} {h.m != differ} {eq_Mix(h.m, same)} {ne_Mix(h.m, differ)}\");",
  "}" ]
#guard Route.ret.decls .wide == ["Mix remade_long(tiny t) { Mix r = big_long(); r = small(t); return r; }"]

end CmVerify.Items.Cm.Op15
