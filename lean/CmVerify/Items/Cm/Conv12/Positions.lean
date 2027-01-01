import CmVerify.Items.Cm.Conv12.Places

/-!
# CM-CONV-12 の、式の形のコンストラクタの呼び出しを、宣言の初期化子の外に書く検査

式の形の `Res(8)` を、宣言の初期化子の外の位置に書き、どの位置でも、コンストラクタで作った値になることを確かめる。

根拠は、`docs/tutorials/ja/types/ownership.md` の「コンストラクタ呼び出しやメソッドの戻り値など、コピー元が残らない一時値の代入は診断されません。」である（コンストラクタの呼び出しを、値の式として代入の右辺へ書けることが前提になっている）。

- `position_assign`: 宣言済みの変数への代入の右辺
- `position_field_assign`: フィールドへの代入の右辺
- `position_arg`: 関数の実引数
- `position_method_arg`: メソッドの実引数
- `position_ctor_arg`: 他のコンストラクタの実引数
- `position_return`: `return` の値
- `position_slice_elem`: スライスを初期化する配列リテラルの要素
- `position_array_elem`: 固定長の配列を初期化する配列リテラルの要素
- `position_field`: 構造体リテラルのフィールド
- `position_push`: `push` の実引数

今の `cm` では、これらの位置の式が、定義されていない関数の呼び出しになって、リンクできない。
リンクできない検査は、同じプログラムの他の検査を巻き込むので、検査ごとに別のまとまり（別のプログラム）にする。

宣言の初期化子に書く形（`Res a = Res(7);`、`auto r = Res(8);`）は、他の検査（`shape_`、`kind_`、`expr_`）が確かめる。
-/

namespace CmVerify.Items.Cm.Conv12

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Construct

/-- 構造体 `Res` と、コンストラクタの宣言 -/
def resDecls : List String := [
  "struct Res { int id; }",
  "impl Res { self(int a0) { self.id = a0; } }" ]

/-- `Res` のコンストラクタの一覧 -/
def resCtors : Ctors := [[.int .int]]

/-- `Res(v)` で作った値の `id`（意味論の定義が選んだコンストラクタの本体が入れる値） -/
def resId (v : Int) : Option Int :=
  match Construct.call resCtors [.int .int] with
  | some (.calls 0) => some v
  | _ => none

/-- `Res(v)` で作った値の `id` を文字列にする -/
def resText (v : Int) : String :=
  match resId v with
  | some x => toString x
  | none => "規定しない"

/-- `Res` をフィールドに持つ構造体 -/
def holderDecl : String := "struct Holder { Res r; int n; }"

/-- 宣言の初期化子の外の位置の検査 -/
def positionCases : List ExecCase := [
  { name := "position_assign"
    decls := resDecls
    body := [
      "Res z(1);",
      "println(\"{z.id}\");",
      "z = Res(8);",
      "println(\"{z.id}\");" ]
    expect := [
      Line.exact (resText 1) "Res z(1); の id",
      Line.exact (resText 8) "z = Res(8); の後の id" ] },
  { name := "position_field_assign"
    decls := resDecls ++ [holderDecl]
    body := [
      "Holder h;",
      "h.n = 6;",
      "h.r = Res(2);",
      "println(\"{h.r.id} {h.n}\");" ]
    expect := [Line.exact s!"{resText 2} 6" "h.r = Res(2); の後の h.r.id と h.n"] },
  { name := "position_arg"
    decls := resDecls ++ ["int pos_show(Res r) { return r.id; }"]
    body := ["int got = pos_show(Res(8));", "println(\"{got}\");"]
    expect := [Line.exact (resText 8) "pos_show(Res(8))"] },
  { name := "position_method_arg"
    decls := resDecls ++ [
      "struct Sink { int total; }",
      "impl Sink { self() { self.total = 100; } void take(Res r) { self.total = self.total + r.id; } }" ]
    body := ["Sink k;", "k.take(Res(8));", "println(\"{k.total}\");"]
    expect := [Line.exact (match resId 8 with
      | some v => toString (100 + v)
      | none => "規定しない") "k.take(Res(8)); の後の total"] },
  { name := "position_ctor_arg"
    decls := resDecls ++ [
      "struct Wrap { Res inner; int n; }",
      "impl Wrap { self(Res a0, int a1) { self.inner = a0; self.n = a1; } }" ]
    body := ["Wrap w(Res(3), 4);", "println(\"{w.inner.id} {w.n}\");"]
    expect := [Line.exact s!"{resText 3} 4" "Wrap w(Res(3), 4); の inner.id と n"] },
  { name := "position_return"
    decls := resDecls ++ ["Res pos_make() { return Res(9); }"]
    body := ["Res m = pos_make();", "println(\"{m.id}\");"]
    expect := [Line.exact (resText 9) "return Res(9); で返した値の id"] },
  { name := "position_slice_elem"
    decls := resDecls
    body := ["Res[] rs = [Res(1), Res(2)];", "println(\"{rs.len()} {rs[0].id} {rs[1].id}\");"]
    expect := [Line.exact s!"2 {resText 1} {resText 2}" "[Res(1), Res(2)] の長さと、要素の id"] },
  { name := "position_array_elem"
    decls := resDecls
    body := ["Res[2] rs = [Res(3), Res(4)];", "println(\"{rs[0].id} {rs[1].id}\");"]
    expect := [Line.exact s!"{resText 3} {resText 4}" "[Res(3), Res(4)] の要素の id"] },
  { name := "position_field"
    decls := resDecls ++ [holderDecl]
    body := ["Holder h = Holder{r: Res(5), n: 6};", "println(\"{h.r.id} {h.n}\");"]
    expect := [Line.exact s!"{resText 5} 6" "Holder{r: Res(5), n: 6} の r.id と n"] },
  { name := "position_push"
    decls := resDecls
    body := ["Res[] rs = [];", "rs.push(Res(7));", "println(\"{rs.len()} {rs[0].id}\");"]
    expect := [Line.exact s!"1 {resText 7}" "rs.push(Res(7)); の後の長さと、要素の id"] } ]

-- `Res(v)` は、意味論の定義で、ただ1つのコンストラクタを呼ぶ
#guard resId 8 == some 8
#guard positionCases.length == 10
-- 期待する行の例
#guard (positionCases.map fun c => c.expect.map (·.text)) == [
  ["1", "8"], ["2 6"], ["8"], ["108"], ["3 4"], ["9"], ["2 1 2"], ["3 4"], ["5 6"], ["1 7"] ]
-- どの検査も、構造体とコンストラクタの宣言のほかに、式の形の呼び出しを書いている
#guard positionCases.all fun c => (c.decls.drop resDecls.length ++ c.body).any (hasText · "Res(")

end CmVerify.Items.Cm.Conv12
