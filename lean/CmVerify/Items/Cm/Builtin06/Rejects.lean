import CmVerify.Items.Cm.Builtin06.Equals

/-!
# CM-BUILTIN-06 の、コンパイルエラーになるプログラムの検査

- `reject_`: 条件が `bool` でない、メッセージが `string` でない、引数の数が違う、`Eq` を満たさない型の値を比べる、取り込んでいない名前を呼ぶ
- `accept_`: 同じ宣言と変数を使う正しい呼び出し

診断の文面は文書に無いので、型検査がソースの位置つきのエラーを出したことだけを確かめる。
-/

namespace CmVerify.Items.Cm.Builtin06

open CmVerify.Gen
open CmVerify.Spec

def rejectDecls : List String := [pointDecl, "struct Plain { int x; }"]
def rejectScope : List String := ["int n = 5;", "string s = \"ab\";", "bool ok = n > 1;", "int* p = &n;", "Point a = Point{x: 1, y: 2};", "Plain q = Plain{x: 1};", "int[] xs = [1, 2];", "int[2] row = [1, 2];"]
def allNames : List String := ["assert", "assert_eq", "assert_ne", "panic"]
def typeError : List String := ["error: ", " --> "]

def rejected : List (String × String) := [
  ("cond_int", "assert(n, \"m\");"), ("cond_literal", "assert(1, \"m\");"), ("cond_text", "assert(s, \"m\");"), ("cond_pointer", "assert(p, \"m\");"), ("cond_struct", "assert(a, \"m\");"), ("no_message", "assert(ok);"), ("no_argument", "assert();"), ("three", "assert(ok, \"a\", \"b\");"), ("swapped", "assert(\"m\", ok);"),
  ("message_int", "assert(ok, n);"), ("message_struct", "assert(ok, a);"), ("panic_none", "panic();"), ("panic_int", "panic(n);"), ("panic_two", "panic(\"a\", \"b\");"), ("panic_struct", "panic(a);"),
  ("eq_one", "assert_eq(n);"), ("eq_three", "assert_eq(n, n, \"m\");"), ("eq_mixed", "assert_eq(n, s);"), ("eq_plain", "assert_eq(q, q);"), ("eq_slice", "assert_eq(xs, xs);"), ("eq_array", "assert_eq(row, row);"), ("ne_one", "assert_ne(s);"), ("ne_mixed", "assert_ne(s, n);"), ("ne_plain", "assert_ne(q, q);"),
  ("result", "bool r = assert(ok, \"m\");"), ("result_panic", "int r = panic(\"m\");"), ("undefined", "assert(missing, \"m\");"), ("scope_message", "assert(ok, \"{missing}\");") ]

def rejectCases : List ExecCase :=
  (rejected.map fun (tag, stmt) => { script s!"reject_{tag}" rejectDecls (rejectScope ++ [stmt]) [] allNames with ending := .reject typeError }) ++
  ([("assert", "assert(ok, \"m\");"), ("assert_eq", "assert_eq(n, n);"), ("panic", "panic(\"m\");")].map fun (tag, stmt) => { script s!"reject_no_import_{tag}" rejectDecls (rejectScope ++ [stmt]) [] (allNames.filter (· != tag)) with ending := .reject typeError })

def acceptCases : List ExecCase := [
  script "accept_calls" rejectDecls (rejectScope ++ ["assert(ok, \"m\");", "assert(ok, s);", "assert(p != null, \"{n}\");", "assert_eq(n, n);", "assert_eq(a, a);", "assert_ne(s, \"abc\");", "assert_eq(xs[0], row[0]);", "assert_eq(q.x, 1);", "if (n > 9) {", "    panic(s);", "}", "println(\"end\");"]) [.assert true "", .out "end\n"] allNames ]

def rejectBatches : List Batch := [{ name := "reject", cases := rejectCases }, { name := "accept", cases := acceptCases }]

end CmVerify.Items.Cm.Builtin06
