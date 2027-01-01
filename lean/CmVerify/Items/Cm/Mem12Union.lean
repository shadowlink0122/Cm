import CmVerify.Gen.Batches

/-!
# CM-MEM-12 への追加: `default` のメンバを持つ構造体を、その構造体を変種に持つユニオンへ入れる

`docs/design/CANONICAL_SPEC.md` の6.1節は、`int x = w;` が `x = w.value` と同じだと定めている。
`default` のメンバを取り出すのは、値を受け取る型がメンバの型のときなので、構造体そのものを変種に持つユニオンへ入れると、構造体の変種になる。

- 検査の名前は `union_<メンバの型>_<ユニオンの形>_<入れ方>` である
- ユニオンの形は、構造体の前か後ろに、メンバと同じ型か、別の型の変種を置いたものである
- 入れ方は、宣言（初期値の書き方ごと）、代入、実引数、`return`、フィールド、要素、`push`、`as`、グローバル変数の初期化子である
- `plain_` は、`default` を付けない同じ構造体の対照である
-/

namespace CmVerify.Items.Cm.Mem12Union

open CmVerify.Gen

/-- `default` のメンバの型の1つ -/
structure Member where
  tag : String
  decls : List String := []
  type : String
  value : String
  /-- 変数 `w` のメンバを出力する補間 -/
  view : String := "{w.value}"
  shown : String
  /-- メンバと別の型の変種 -/
  other : String
  deriving Inhabited

def members : List Member := [
  { tag := "int", type := "int", value := "2", shown := "2", other := "string" },
  { tag := "string", type := "string", value := "\"two\"", shown := "two", other := "int" },
  { tag := "double", type := "double", value := "2.5", shown := "2.5", other := "string" },
  { tag := "struct", decls := ["struct Spot { int x; int y; }"], type := "Spot", value := "Spot{x: 2, y: 5}", view := "{w.value.x}{w.value.y}", shown := "25", other := "string" } ]

/-- ユニオンの形（`W` は構造体、`M` はメンバの型、`O` は別の型） -/
def shapes : List (String × (String → Member → String)) := [
  ("same_first", fun w m => s!"{m.type} | {w}"), ("same_last", fun w m => s!"{w} | {m.type}"), ("other_first", fun w m => s!"{m.other} | {w}"), ("other_last", fun w m => s!"{w} | {m.other}") ]

/-- 入れ方の1つ（`@W` は構造体の型、`@U` はユニオンの型、`@S` は検査ごとに違う名前、`@SHOW` は中身を出力する関数。変数 `w` に、構造体の値を入れておく） -/
structure Way where
  tag : String
  title : String
  decls : List String := []
  body : List String
  /-- 同じ値を、2回出力するか -/
  twice : Bool := false
  deriving Inhabited

def declared : List Way := [
  { tag := "declare_variable", title := "宣言の初期値に書いた変数", body := ["@U a = w;", "@SHOW(a);"] },
  { tag := "declare_const", title := "`const` の変数の初期値", body := ["const @U a = w;", "@SHOW(a);"] },
  { tag := "declare_static", title := "`static` の変数の初期値", decls := ["void keep_@S(@W w) { static @U a = w; @SHOW(a); }"], body := ["keep_@S(w);", "w.before = 9;", "keep_@S(w);"], twice := true },
  { tag := "declare_literal", title := "宣言の初期値に書いた構造体リテラル", body := ["@U a = @W{before: 1, value: @V, after: 3};", "@SHOW(a);"] },
  { tag := "declare_call", title := "宣言の初期値に書いた関数の戻り値", decls := ["@W give_@S(@W w) { return w; }"], body := ["@U a = give_@S(w);", "@SHOW(a);"] },
  { tag := "declare_element", title := "宣言の初期値に書いた配列の要素", body := ["@W[2] xs = [w, w];", "@U a = xs[1];", "@SHOW(a);"] },
  { tag := "declare_slice", title := "宣言の初期値に書いたスライスの要素", body := ["@W[] xs = [w, w];", "@U a = xs[1];", "@SHOW(a);"] },
  { tag := "declare_pointer", title := "宣言の初期値に書いたポインタの先", body := ["@W* p = &w;", "@U a = *p;", "@SHOW(a);"] },
  { tag := "declare_field", title := "宣言の初期値に書いたフィールド", decls := ["struct Hold_@S { int n; @W w; }"], body := ["Hold_@S h = Hold_@S{n: 8, w: w};", "@U a = h.w;", "@SHOW(a);"] },
  { tag := "declare_ternary", title := "宣言の初期値に書いた三項演算子", body := ["bool c = w.before == 1;", "@U a = c ? w : w;", "@SHOW(a);"] },
  { tag := "declare_loop", title := "`for-in` の変数を初期値に書いた宣言", body := ["@W[2] xs = [w, w];", "for (@W v in xs) {", "    @U a = v;", "    @SHOW(a);", "}"], twice := true } ]

def stored : List Way := [
  { tag := "assign", title := "代入", body := ["@U a = @O;", "a = w;", "@SHOW(a);"] },
  { tag := "argument", title := "実引数", body := ["@SHOW(w);"] },
  { tag := "return", title := "`return`", decls := ["@U back_@S(@W w) { return w; }"], body := ["@SHOW(back_@S(w));"] },
  { tag := "field", title := "構造体リテラルのフィールド", decls := ["struct Keep_@S { int n; @U u; }"], body := ["Keep_@S h = Keep_@S{n: 8, u: w};", "@SHOW(h.u);"] },
  { tag := "field_assign", title := "フィールドへの代入", decls := ["struct Keep_@S { int n; @U u; }"], body := ["Keep_@S h = Keep_@S{n: 8, u: @O};", "h.u = w;", "@SHOW(h.u);"] },
  { tag := "element", title := "配列リテラルの要素", body := ["@U[2] us = [@O, w];", "@SHOW(us[1]);"] },
  { tag := "element_assign", title := "要素への代入", body := ["@U[2] us = [@O, @O];", "us[1] = w;", "@SHOW(us[1]);"] },
  { tag := "push", title := "`push`", body := ["@U[] us = [];", "us.push(w);", "@SHOW(us[0]);"] },
  { tag := "cast", title := "`as`", body := ["@U a = w as @U;", "@SHOW(a);"] },
  { tag := "global", title := "グローバル変数の初期化子", decls := ["@U kept_@S = @W{before: 1, value: @V, after: 3};"], body := ["@SHOW(kept_@S);"] } ]

def ways : List Way := declared ++ stored

/-- ユニオンの、構造体でない変種の値 -/
def otherValue (m : Member) (shape : String) : String :=
  let t := if shape.startsWith "same" then m.type else m.other
  let v := if shape.startsWith "same" then m.value else if m.other == "int" then "4" else "\"four\""
  s!"({v} as {t})"

def unionCase (m : Member) (shape : String × (String → Member → String)) (w : Way) (plain : Bool := false) : ExecCase :=
  let kind := s!"{if plain then "plain" else "union"}_{m.tag}_{shape.1}"
  let s := s!"{kind}_{w.tag}"
  let wrap := s!"{if plain then "Plain" else "Wrap"}_{m.tag}"
  let any := s!"Any_{kind}"
  let fill (t : String) : String := [("@SHOW", s!"show_{kind}"), ("@W", wrap), ("@U", any), ("@S", s), ("@V", m.value), ("@O", otherValue m shape.1 ++ s!" as {any}")].foldl (fun t (k, v) => t.replace k v) t
  let line : Line := .exact s!"1 {m.shown} 3" s!"{w.title}から入れた構造体の、3つのフィールド（`{shape.2 wrap m}`）"
  { name := s
    decls := m.decls ++ [s!"struct {wrap} \{ int before; {if plain then "" else "default "}{m.type} value; int after; }", s!"typedef {any} = {shape.2 wrap m};"
      , s!"void show_{kind}({any} u) \{\n    if (u is {wrap}) \{ {wrap} w = u as {wrap}; println(\"\{w.before} {m.view} \{w.after}\"); } else \{ println(\"other\"); }\n}"] ++ w.decls.map fill
    body := (if w.tag == "global" then [] else [s!"{wrap} w = {wrap}\{before: 1, value: {m.value}, after: 3};"]) ++ w.body.map fill
    expect := if w.twice then [line, line] else [line] }

def wayOf (t : String) : Way := (ways.find? (·.tag == t)).getD default

/-- `int` のメンバは全ての入れ方、ほかの型のメンバは主な入れ方、対照は宣言と代入 -/
def cases : List ExecCase :=
  (shapes.flatMap fun s => ways.map (unionCase members.head! s)) ++
  (members.drop 1).flatMap (fun m => shapes.flatMap fun s => ["declare_variable", "declare_literal", "declare_call", "assign", "argument", "return", "element"].map fun t => unionCase m s (wayOf t)) ++
  members.flatMap (fun m => shapes.flatMap fun s => ["declare_variable", "assign"].map fun t => unionCase m s (wayOf t) true)

def batches (_ : Level) (_ : Nat) : List Batch := Gen.batched "union" 100 cases

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-MEM-12", minCases := 200, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Mem12Union
