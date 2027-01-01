import CmVerify.Items.Cm.Op13.Elems

/-!
# CM-OP-13 の、コンパイラが拒否する比較の検査

インターフェース値を要素に持つ配列とスライスの `==` と `!=` が、型検査のコンパイルエラーになることを確かめる。

根拠は、`docs/design/CANONICAL_SPEC.md` の10.7節である。

- 「組込みの比較がインターフェース値へ到達する値の `==` / `!=` も、同じく型検査のコンパイルエラーになる」
- 診断は `Cannot compare values of type '<型名>' with '==': the comparison reaches a value of interface type '<インターフェース名>', which has no built-in equality` である
- 到達する値の例に「インターフェース値を要素に持つ配列とスライス」が挙がっている

`docs/tutorials/ja/types/interfaces.md` の「インターフェース値の比較」にも、「インターフェース値を含む値（配列、スライス、`Option`など）の`==`・`!=`も同じくエラーです」とある。

10.7節の診断の文面は `==` の形で書かれているので、`!=` の検査では、演算子より前の部分と、後ろの部分を別々に探す。
インターフェースと構造体は、チュートリアルの「インターフェース値」の節の `Counter` と `Tally` と同じ形にする。
-/

namespace CmVerify.Items.Cm.Op13

open CmVerify.Gen

/-- インターフェースと、それを実装する構造体 -/
def counterDecls : List String := [
  "interface Counter { void inc(); int get(); }",
  "struct Tally { int n; }",
  "impl Tally for Counter { void inc() { self.n = self.n + 1; } int get() { return self.n; } }" ]

/-- 診断のうち、型の名前までの部分（`ty` は、比べた値の型） -/
def diagHead (ty : String) : String := s!"Cannot compare values of type '{ty}' with"

/-- 診断のうち、演算子より後ろの部分 -/
def diagTail : String := "the comparison reaches a value of interface type 'Counter', which has no built-in equality"

/-- 診断に含まれるはずの文字列（`==` は、10.7節の文面どおりに演算子まで続けて探す） -/
def diags (ty : String) (rel : Rel) : List String :=
  match rel with
  | .eq => [s!"{diagHead ty} '=='", diagTail]
  | .ne => [diagHead ty, diagTail]

/-- インターフェース値を2つ作る文 -/
def counterValues : List String := ["Tally t = Tally{n: 3};", "Counter a = t;", "Counter b = t;"]

/-- インターフェース値を要素に持つスライスどうしを、補間の中で比べる -/
def rejectSlice (rel : Rel) : ExecCase :=
  { name := s!"reject_slice_{rel.name}"
    decls := counterDecls
    body := counterValues ++ [
      "Counter[] xs = [a];",
      "Counter[] ys = [b];",
      "println(\"{" ++ s!"xs {rel.symbol} ys" ++ "}\");" ]
    expect := []
    ending := .reject (diags "Counter[]" rel) }

/-- インターフェース値を要素に持つ固定長の配列どうしを、`if` の条件で比べる -/
def rejectArray (rel : Rel) : ExecCase :=
  { name := s!"reject_array_{rel.name}"
    decls := counterDecls
    body := counterValues ++ [
      "Counter[1] xs = [a];",
      "Counter[1] ys = [b];",
      s!"if (xs {rel.symbol} ys) \{ println(\"yes\"); }" ]
    expect := []
    ending := .reject (diags "Counter[1]" rel) }

/-- インターフェース値を要素に持つスライスを仮引数で受け取り、関数の中で比べる（値を1つも作らなくても拒否される） -/
def rejectParam (rel : Rel) : ExecCase :=
  { name := s!"reject_param_{rel.name}"
    decls := counterDecls ++ [s!"bool compare_counters(Counter[] xs, Counter[] ys) \{ return xs {rel.symbol} ys; }"]
    body := ["println(\"unreachable\");"]
    expect := []
    ending := .reject (diags "Counter[]" rel) }

/-- コンパイラが拒否する比較の検査 -/
def rejectCases : List ExecCase := Rel.all.flatMap fun rel => [rejectSlice rel, rejectArray rel, rejectParam rel]

#guard diags "Counter[]" .eq == [
  "Cannot compare values of type 'Counter[]' with '=='",
  "the comparison reaches a value of interface type 'Counter', which has no built-in equality" ]
#guard diags "Counter[1]" .ne == [
  "Cannot compare values of type 'Counter[1]' with",
  "the comparison reaches a value of interface type 'Counter', which has no built-in equality" ]
#guard (rejectSlice .eq).body.getLast? == some "println(\"{xs == ys}\");"
#guard (rejectArray .ne).body.getLast? == some "if (xs != ys) { println(\"yes\"); }"
#guard rejectCases.length == 6 && rejectCases.all (·.alone)

end CmVerify.Items.Cm.Op13
