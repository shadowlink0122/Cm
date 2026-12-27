import CmVerify.Items.Cm.Builtin05.Exprs

/-!
# CM-BUILTIN-05 の、コンパイルエラーになるプログラムの検査

- `reject_`: 整形できない型の値を渡す呼び出し、引数の数や型が違う呼び出し、範囲の外の変数を渡す呼び出し
- `accept_`: 同じ宣言と変数を使う正しいプログラム（拒否の理由が、確かめたい1行だけであることを確かめる）

診断の文面は、文書に書かれたもの（`cannot format a value of type …` と、`eprintln` の `Argument type mismatch …`）だけを照合し、そのほかは、型検査がエラーを出したことだけを確かめる。
-/

namespace CmVerify.Items.Cm.Builtin05

open CmVerify.Gen
open CmVerify.Spec

def rejectDecls : List String := argDecls ++ ["struct Cell<T> { T v; }", "interface Named { int id(); }", "impl Spot for Named {\n    int id() { return self.x; }\n}", "void act() {\n    total = total + 1;\n}", "enum Shape { Circle(int), Dot }"]
def rejectScope : List String := argScope ++ ["int[3][2] grid = [[1, 2, 3], [4, 5, 6]];", "Spot[2] ends = [p, p];", "Cell<int> cell;", "cell.v = 1;", "Named named = p;"]
def rejectImports : List String := ["std::io", "std::io::eprint", "std::io::eprintln"]

/-- 型検査の診断（ソースの位置の行を含むので、リンクエラーやコード生成の失敗とは一致しない） -/
def typeError : List String := ["error: ", " --> "]
/-- 整形できない型の診断 -/
def unprintable (ty : String) : List String := typeError ++ [s!"cannot format a value of type '{ty}'"]
/-- `string` でない引数の診断 -/
def notText (fn ty : String) : List String := typeError ++ [s!"Argument type mismatch in call to '{fn}': expected string, got {ty}"]

/-- `println` と `print` の両方が拒否する値（名前、式、診断に含まれる文字列） -/
def rejectedValues : List (String × String × List String) := [
  ("array", "xs", unprintable "int[3]"), ("slice", "ys", unprintable "int[]"), ("struct", "p", unprintable "Spot"), ("array_text", "words", unprintable "string[]"), ("array_two", "grid", typeError), ("row", "grid[0]", unprintable "int[3]"), ("array_struct", "ends", unprintable "Spot[2]"), ("element", "ends[0]", unprintable "Spot"),
  ("field", "bag.items", unprintable "int[]"), ("generic", "cell", typeError), ("literal_struct", "Spot{x: 1, y: 2}", unprintable "Spot"), ("literal_array", "[1, 2]", typeError), ("call", "flip(p)", unprintable "Spot"), ("mapped", "ys.map((int v) => v + 1)", unprintable "int[]"), ("scope", "nope", typeError), ("no_function", "nope(1)", typeError), ("no_field", "p.nope", typeError), ("mismatch", "n + p", typeError) ]

/-- 拒否される文（名前、文、診断に含まれる文字列） -/
def rejected : List (String × String × List String) := [
  ("two", "println(n, s);", typeError), ("two_print", "print(n, s);", typeError), ("three", "println(\"a\", \"b\", \"c\");", typeError), ("result", "int k = println(n);", typeError),
  ("eprintln_int", "eprintln(n);", notText "eprintln" "int"), ("eprint_int", "eprint(n);", notText "eprint" "int"), ("eprintln_literal", "eprintln(42);", notText "eprintln" "int"), ("eprintln_bool", "eprintln(ok);", notText "eprintln" "bool"), ("eprintln_struct", "eprintln(p);", notText "eprintln" "Spot"), ("eprintln_two", "eprintln(s, s);", typeError),
  ("qualified_int", "io::println(42);", typeError), ("qualified_print", "io::print(ok);", typeError), ("qualified_eprintln", "io::eprintln(n);", typeError) ]

/-- 整形できる型の一覧に無い型の値（今の `cm` は、診断を出さない） -/
def rejectedKnown : List (String × String × List String) := [
  ("void", "println(act());", typeError), ("function", "println(twice);", typeError), ("interface", "println(named);", typeError) ]

/-- 受け付ける文（名前、文、出力） -/
def accepted : List (String × List String × List String) := [
  ("values", ["println(xs[0]);", "println(ys[1]);", "println(p.x);", "print(words[1]);", "print(grid[0][2]);", "println(ends[0].y);", "println(bag.items[0]);", "println(flip(p).y);", "println(cell.v);", "println(named.id());", "println(ys.map((int v) => v + 1)[0]);", "act();", "println(twice(n));", "println(*r);"], ["7", "2", "3", "qr3-4000000000", "21", "3", "1", "3", "2", "8", "11"]),
  ("qualified", ["io::println(\"a{n}\");", "io::print(s);", "io::print(\"\");", "io::println(\"!\");", "io::eprintln(\"e\");", "io::eprint(s);"], ["a4", "ab!"]),
  ("stderr", ["eprintln(\"n={n}\");", "eprint(s);", "eprintln();", "println(\"done\");"], ["done"]) ]

def reject (name stmt : String) (diag : List String) : ExecCase := { written s!"reject_{name}" rejectDecls (rejectScope ++ [stmt]) [] rejectImports with ending := .reject diag }

def rejectCases : List ExecCase :=
  (rejectedValues.flatMap fun (n, e, d) => [reject n s!"println({e});" d, reject s!"{n}_print" s!"print({e});" d]) ++ (rejected ++ rejectedKnown).map fun (n, s, d) => reject n s d

def rejectBatches : List Batch := [
  { name := "reject", cases := rejectCases },
  { name := "accept", cases := accepted.map fun (tag, body, expect) => written s!"accept_{tag}" rejectDecls (rejectScope ++ body) expect rejectImports } ]

end CmVerify.Items.Cm.Builtin05
