import CmVerify.Item

/-!
# CM-OP-09 への追加: 演算を定義していない型の複合代入

`docs/tutorials/ja/basics/operators.md` は、複合代入 `a op= b` を、`a = a op b` と同じ計算として説明している。
`a op b` が型エラーになる型では、複合代入も型エラーになる。

- `reject_type_`: 演算を定義していない型の複合代入が、位置を示した診断でコンパイルエラーになること
- `accept_type_places`: 同じ型の変数への、正しい代入と複合代入（`string` の `+=`）が受理されて、値が正しいこと

元の `CM-OP-09` は、数値の型だけを確かめている。
-/

namespace CmVerify.Items.Cm.Op09Types

/-- 値の型（名前、変数の宣言、文書と実装で受理する演算） -/
structure Kind where
  name : String
  setup : List String
  allowed : List String := []

def kinds : List Kind := [
  { name := "string", setup := ["string a = \"ab\";", "string b = \"b\";"], allowed := ["add"] },
  { name := "cstring", setup := ["cstring a = \"ab\";", "cstring b = \"b\";"] },
  { name := "array", setup := ["int[2] a = [1, 2];", "int[2] b = [3, 4];"] },
  { name := "pointer", setup := ["int x = 1;", "int y = 2;", "int* a = &x;", "int* b = &y;"] },
  { name := "function", setup := ["int*(int) a = one_more;", "int*(int) b = one_more;"] },
  { name := "bool", setup := ["bool a = true;", "bool b = true;"], allowed := ["and"] },
  { name := "char", setup := ["char a = 'a';", "char b = 'b';"] } ]

/-- 演算（名前と記号） -/
def ops : List (String × String) := [("add", "+"), ("sub", "-"), ("mul", "*"), ("and", "&"), ("shl", "<<")]

/-- 型エラーになる複合代入 -/
def rejectCases : List ExecCase :=
  kinds.flatMap fun k => (ops.filter fun o => !k.allowed.contains o.1).map fun (n, s) =>
    { name := s!"reject_type_{n}_{k.name}"
      decls := if k.name == "function" then ["int one_more(int v) { return v + 1; }"] else []
      body := k.setup ++ [s!"a {s}= b;"]
      expect := [], ending := .reject ["error: ", " --> "] }

/-- 同じ型の変数への、正しい代入 -/
def acceptCase : ExecCase :=
  { name := "accept_type_places"
    decls := ["int one_more(int v) { return v + 1; }", "int two_more(int v) { return v + 2; }"]
    body := ["string s = \"ab\";", "s += \"b\";", "println(\"{s}\");", "int[2] xs = [1, 2];", "int[2] ys = [3, 4];", "xs = ys;", "xs[0] += ys[1];", "println(\"{xs[0]} {xs[1]}\");",
      "int x = 1;", "int y = 2;", "int* p = &x;", "p = &y;", "*p += 5;", "println(\"{*p}\");", "int*(int) f = one_more;", "f = two_more;", "println(\"{f(1)}\");",
      "bool on = true;", "on = !on;", "println(\"{on}\");", "char c = 'a';", "c = 'b';", "println(\"{c}\");"]
    expect := [.exact "abb" "string の +=", .exact "7 4" "配列の代入と、要素の複合代入", .exact "7" "ポインタの代入と、指す先の複合代入", .exact "3" "関数ポインタの代入",
      .exact "false" "bool の代入", .exact "b" "char の代入"] }

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [
  { name := "type-accept", cases := [acceptCase] },
  { name := "type-reject", cases := rejectCases } ]

def item : Item := { id := "CM-OP-09", minCases := 34, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Op09Types
