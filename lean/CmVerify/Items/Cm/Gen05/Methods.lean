import CmVerify.Item

/-!
# CM-GEN-05 の、ジェネリック構造体のメソッドで型パラメータの値を比べる形

境界の無い型パラメータの値を比べるメソッドを持つ構造体を、インターフェース型で特殊化して使うと、コンパイルエラーになることを確かめる。

- `docs/design/CANONICAL_SPEC.md` の10.7節は、インターフェース値は組み込みの等値と順序を持たず、比較はコンパイルエラーになると定めている
- 同じ節は、境界の無い型パラメータの値を比べるジェネリック関数へ、インターフェース型を束縛する呼び出しも、コンパイルエラーになると定めている（関数の形は、`CM-GEN-06` と `CM-OP-14` が扱う）
-/

namespace CmVerify.Items.Cm.Gen05

/-- インターフェースと、それを実装する構造体と、値を比べるメソッドを1つ持つジェネリック構造体 -/
def pairDecls (sx op : String) : List String := [
  "interface Named { long id(); }", "struct Dog { long n; }", "impl Dog for Named { long id() { return self.n; } }",
  s!"struct Pair{sx}<T> \{ T a; T b; }", s!"impl<T> Pair{sx}<T> \{ bool compare() \{ return self.a {op} self.b; } }"]

/-- 比べる演算子 -/
def comparisons : List (String × String) := [("less", "<"), ("greater_equal", ">="), ("same", "=="), ("other", "!=")]

/-- インターフェース型で特殊化した構造体の、値を比べるメソッドを呼ぶ -/
def methodRejects : List ExecCase := comparisons.map fun (word, op) =>
  { name := s!"reject_method_{word}"
    decls := pairDecls s!"_{word}" op
    body := ["Named x = Dog{n: 1};", "Named y = Dog{n: 2};", s!"Pair_{word}<Named> p = Pair_{word}<Named>\{a: x, b: y};", "bool r = p.compare();", "println(\"{r}\");"]
    expect := []
    ending := .reject ["error: ", " --> "] }

/-- 同じ宣言を、`int` で特殊化して使う正しいプログラム -/
def methodAccepts : List ExecCase := (comparisons.zip ["true", "false", "false", "true"]).map fun ((word, op), out) =>
  { name := s!"accept_method_{word}"
    decls := pairDecls s!"_ok_{word}" op
    body := [s!"Pair_ok_{word}<int> p = Pair_ok_{word}<int>\{a: 1, b: 2};", "bool r = p.compare();", "println(\"{r}\");"]
    expect := [.exact out] }

#guard methodRejects.length == 4 && methodAccepts.length == 4

end CmVerify.Items.Cm.Gen05
