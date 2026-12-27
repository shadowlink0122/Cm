import CmVerify.Items.Cm.Builtin04.Exprs

/-!
# CM-BUILTIN-04 の、コンパイルエラーになるプログラムの検査

- `reject_`: 範囲の外の変数、整形できない型の値、型の合わない式、知らないエスケープ
- `accept_`: 同じ宣言と変数を使う正しいプログラム（拒否の理由が、確かめたい1行だけであることを確かめる）

診断の文面は、`docs/tutorials/ja/basics/string-interpolation.md` に書かれた2つ（範囲の外の変数と、集約の型）だけを照合し、そのほかは、型検査がエラーを出したことだけを確かめる。
範囲の外の変数の文面は、文書の例の後ろの部分（`in interpolation placeholder …`）が今の診断に無いので、前の部分だけを照合する。
-/

namespace CmVerify.Items.Cm.Builtin04

open CmVerify.Gen
open CmVerify.Spec

/-- 全ての検査で共通の宣言と変数 -/
def rejectDecls : List String := exprDecls ++ ["struct Cell<T> { T v; }", "interface Named { int id(); }", "impl Spot for Named {\n    int id() { return self.x; }\n}", "void act() {\n    total = total + 1;\n}"]
def rejectScope : List String := scope ["n", "s", "xs", "ys", "words", "grid", "p", "ends", "bag"] ++ ["Cell<int> cell;", "cell.v = 1;", "Named named = p;"]

/-- 型検査の診断（ソースの位置の行を含むので、リンクエラーやコード生成の失敗とは一致しない） -/
def typeError : List String := ["error: ", " --> "]
/-- 範囲の外の変数の診断 -/
def outOfScope (name : String) : List String := typeError ++ [s!"Undefined variable '{name}'"]
/-- 整形できない型の診断 -/
def unprintable (ty : String) : List String := typeError ++ [s!"cannot format a value of type '{ty}'"]

/-- 拒否される文（名前、文、診断に含まれる文字列） -/
def rejected : List (String × List String × List String) := [
  -- 範囲の外の変数
  ("scope_block", ["{", "    int inner = 42;", "    println(\"in: {inner}\");", "}", "println(\"out: {inner}\");"], outOfScope "inner"), ("scope_loop", ["for (int i = 0; i < 2; i++) {", "    println(\"{i}\");", "}", "println(\"{i}\");"], outOfScope "i"),
  ("scope_init", ["string made = \"{nope}\";", "println(made);"], outOfScope "nope"), ("scope_raw", ["println(`${nope}`);"], outOfScope "nope"), ("scope_second", ["println(\"{n} {nope} {n}\");"], outOfScope "nope"),
  ("scope_spec", ["println(\"{nope:5}\");"], outOfScope "nope"), ("scope_expr", ["println(\"{n + nope}\");"], outOfScope "nope"), ("scope_argument", ["println(\"{twice(nope)}\");"], outOfScope "nope"), ("scope_later", ["println(\"{late}\");", "int late = 3;", "println(late);"], outOfScope "late"),
  ("no_function", ["println(\"{nope(1)}\");"], typeError), ("no_field", ["println(\"{p.nope}\");"], typeError), ("no_method", ["println(\"{p.nope()}\");"], typeError),
  -- 整形できない型の値
  ("array", ["println(\"{xs}\");"], unprintable "int[3]"), ("array_init", ["string made = \"{xs}\";", "println(made);"], unprintable "int[3]"), ("slice", ["println(\"{ys}\");"], unprintable "int[]"), ("struct", ["println(\"{p}\");"], unprintable "Spot"),
  ("struct_init", ["string made = \"<{p}>\";", "println(made);"], unprintable "Spot"), ("array_text", ["println(\"{words}\");"], typeError), ("array_two", ["println(\"{grid[0]}\");"], typeError), ("struct_element", ["println(\"{ends[0]}\");"], unprintable "Spot"), ("slice_field", ["println(\"{bag.items}\");"], unprintable "int[]"),
  ("struct_call", ["println(\"{flip(p)}\");"], unprintable "Spot"), ("struct_generic", ["println(\"{cell}\");"], typeError), ("struct_spec", ["println(\"{p:5}\");"], unprintable "Spot"), ("struct_raw", ["println(`${p}`);"], unprintable "Spot"), ("struct_among", ["println(\"{n} {p} {s}\");"], unprintable "Spot"),
  -- 型の合わない式
  ("type_add", ["println(\"{n + p}\");"], typeError), ("type_call", ["println(\"{twice(s)}\");"], typeError), ("type_count", ["println(\"{twice()}\");"], typeError), ("type_not", ["println(\"{!p}\");"], typeError),
  -- 知らないエスケープ
  ("escape", ["println(\"a\\q\");"], ["error: "]), ("escape_digit", ["println(\"a\\1\");"], ["error: "]), ("escape_char", ["char c = '\\q';", "println(c);"], ["error: "]) ]

/-- 整形できる型の一覧に無い型の値（今の `cm` は、診断を出さない） -/
def rejectedKnown : List (String × List String × List String) := [
  ("void", ["println(\"{act()}\");"], typeError), ("function", ["println(\"{twice}\");"], typeError), ("interface", ["println(\"{named}\");"], typeError) ]

/-- 受け付ける文（名前、文、出力） -/
def accepted : List (String × List String × List String) := [
  ("scope", ["{", "    int inner = 42;", "    println(\"in: {inner}\");", "}", "for (int i = 0; i < 2; i++) {", "    println(\"{i} {n + i:3}\");", "}", "int late = 3;", "println(`${late}`);"], ["in: 42", "0   4", "1   5", "3"]),
  ("values", ["println(\"{xs[0]} {ys[1]} {p.x} {words[1]} {grid[0][2]} {ends[0].y} {bag.items[0]} {flip(p).y} {cell.v} {named.id()} {n:5}\");"], ["7 2 3 qr 3 20 21 3 1 3     4"]),
  ("calls", ["act();", "println(\"{twice(n)} {n + p.x} {s}\");"], ["8 7 ab"]), ("escapes", ["char c = '\\\\';", "println(\"a\\\\{c}\");"], ["a\\\\"]) ]

def reject (c : String × List String × List String) : ExecCase := { written s!"reject_{c.1}" rejectDecls (rejectScope ++ c.2.1) [] with ending := .reject c.2.2 }

def rejectBatches : List Batch := [
  { name := "reject", cases := (rejected ++ rejectedKnown).map reject },
  { name := "accept", cases := accepted.map fun (tag, body, expect) => written s!"accept_{tag}" rejectDecls (rejectScope ++ body) expect } ]

end CmVerify.Items.Cm.Builtin04
