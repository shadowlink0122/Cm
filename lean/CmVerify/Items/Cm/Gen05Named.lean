import CmVerify.Item

/-!
# CM-GEN-05 の、組み込みの境界と同じ名前のインターフェース

`Neg` と `BitNot` は、単項の `-` と `~` を使うための組み込みの境界で、利用者が同じ名前のインターフェースを宣言すると、その宣言が優先される（`docs/architecture/generics/instantiation-diagnostics.md`）。

- `named_<名前>_<形>`: 利用者の宣言のメソッドを、境界を通して呼び出す
- `reject_named_<名前>_<形>`: 利用者の宣言を実装していない型は、その境界を満たさず、演算子も使えない

1つのプログラムの中で、組み込みの境界と利用者の宣言は混ぜられないので、検査ごとに別のプログラムにする。
-/

namespace CmVerify.Items.Cm.Gen05Named

def say (s : String) : String := s!"println(\"{s}\");"

/-- 組み込みの境界の名前、演算子、利用者のメソッドの名前 -/
def bounds : List (String × String × String) := [("Neg", "-", "flip"), ("BitNot", "~", "turn")]

/-- 宣言と、`main` の中の文と、出力 -/
structure Form where
  tag : String
  decls : List String
  body : List String
  out : List String
  deriving Inhabited

def forms (i m : String) : List Form := [
  { tag := "struct", decls := [s!"interface {i} \{ int {m}(); }", "struct V { int x; }", s!"impl V for {i} \{ int {m}() \{ return self.x * 3; } }", s!"<T: {i}> int call(T a) \{ return a.{m}(); }"], body := ["V v = V{x: 5};", say "{call(v)}"], out := ["15"] },
  { tag := "explicit", decls := [s!"interface {i} \{ int {m}(); }", "struct V { int x; }", s!"impl V for {i} \{ int {m}() \{ return self.x * 3; } }", s!"<T: {i}> int call(T a) \{ return a.{m}(); }"], body := ["V v = V{x: 5};", say "{call<V>(v)}"], out := ["15"] },
  { tag := "primitive", decls := [s!"interface {i} \{ int {m}(); }", s!"impl int for {i} \{ int {m}() \{ return self + 100; } }", s!"<T: {i}> int call(T a) \{ return a.{m}(); }"], body := ["int v = 5;", say "{call(v)}"], out := ["105"] },
  { tag := "argument", decls := [s!"interface {i} \{ int {m}(int by); }", "struct V { int x; }", s!"impl V for {i} \{ int {m}(int by) \{ return self.x * by; } }", s!"<T: {i}> int call(T a, int n) \{ return a.{m}(n) + a.{m}(1); }"], body := ["V v = V{x: 5};", say "{call(v, 4)}"], out := ["25"] },
  { tag := "two_types", decls := [s!"interface {i} \{ int {m}(); }", "struct V { int x; }", "struct W { string s; }", s!"impl V for {i} \{ int {m}() \{ return self.x; } }", s!"impl W for {i} \{ int {m}() \{ return self.s.len() as int; } }", s!"<T: {i}> int call(T a) \{ return a.{m}(); }"], body := ["V v = V{x: 5};", "W w = W{s: \"abc\"};", say "{call(v)} {call(w)}"], out := ["5 3"] },
  { tag := "second_bound", decls := [s!"interface {i} \{ int {m}(); }", "interface Show { int id(); }", "struct V { int x; }", s!"impl V for {i} \{ int {m}() \{ return self.x; } }", "impl V for Show { int id() { return self.x + 1; } }", s!"<T: {i} + Show> int call(T a) \{ return a.{m}() * 10 + a.id(); }"], body := ["V v = V{x: 5};", say "{call(v)}"], out := ["56"] },
  { tag := "inner_call", decls := [s!"interface {i} \{ int {m}(); }", "struct V { int x; }", s!"impl V for {i} \{ int {m}() \{ return self.x; } }", s!"<T: {i}> int call(T a) \{ return a.{m}(); }", s!"<T: {i}> int twice(T a) \{ return call(a) + call(a); }"], body := ["V v = V{x: 5};", say "{twice(v)}"], out := ["10"] },
  { tag := "value", decls := [s!"interface {i} \{ int {m}(); }", "struct V { int x; }", s!"impl V for {i} \{ int {m}() \{ return self.x; } }", s!"int call({i} a) \{ return a.{m}(); }"], body := ["V v = V{x: 5};", s!"{i} i = v;", s!"int n = i.{m}();", say "{call(v)} {n}"], out := ["5 5"] },
  { tag := "generic_struct", decls := [s!"interface {i} \{ int {m}(); }", "struct V { int x; }", "struct Cell<T> { T v; }", s!"impl V for {i} \{ int {m}() \{ return self.x; } }", s!"<T: {i}> int call(Cell<T> c) \{ T t = c.v; return t.{m}(); }"], body := ["V v = V{x: 5};", "Cell<V> c = Cell<V>{v: v};", say "{call(c)}"], out := ["5"] },
  { tag := "operator_outside", decls := [s!"interface {i} \{ int {m}(); }", "struct V { int x; }", s!"impl V for {i} \{ int {m}() \{ return -self.x + ~self.x; } }", s!"<T: {i}> int call(T a) \{ return a.{m}(); }"], body := ["V v = V{x: 5};", "int n = 9;", say "{call(v)} {-n} {~n}"], out := ["-11 -9 -10"] } ]

def rejects (i o m : String) : List (String × List String × List String) := [
  ("int", [s!"interface {i} \{ int {m}(); }", s!"<T: {i}> int call(T a) \{ return a.{m}(); }"], ["int v = 5;", say "{call(v)}"]),
  ("struct", [s!"interface {i} \{ int {m}(); }", "struct W { int x; }", s!"<T: {i}> int call(T a) \{ return a.{m}(); }"], ["W v = W{x: 5};", say "{call(v)}"]),
  ("operator", [s!"interface {i} \{ int {m}(); }", "struct V { int x; }", s!"impl V for {i} \{ int {m}() \{ return self.x; } }", s!"<T: {i}> T call(T a) \{ return {o}a; }"], ["V v = V{x: 5};", "V r = call(v);", say "{r.x}"]),
  ("operator_int", [s!"interface {i} \{ int {m}(); }", s!"impl int for {i} \{ int {m}() \{ return self; } }", s!"<T: {i}> T call(T a) \{ return {o}a; }"], ["int v = 5;", say "{call(v)}"]) ]

def acceptBatches : List Batch := bounds.flatMap fun (i, _, m) => (forms i m).map fun f =>
  { name := s!"named-{i}-{f.tag}", cases := [{ name := s!"named_{i}_{f.tag}", decls := f.decls, body := f.body, expect := f.out.map fun l => .exact l s!"利用者が宣言した `{i}` のメソッドを、境界を通して呼び出す" }] }

def rejectCases : List ExecCase := bounds.flatMap fun (i, o, m) => (rejects i o m).map fun (tag, decls, body) =>
  { name := s!"reject_named_{i}_{tag}", decls, body, expect := [], ending := .reject ["error: ", " --> "] }

def batches (_ : Gen.Level) (_ : Nat) : List Batch := acceptBatches ++ [{ name := "named-reject", cases := rejectCases }]

def item : Item := { id := "CM-GEN-05", minCases := 28, exec := batches }

private def all : List ExecCase := (batches .quick 1).flatMap (·.cases)

#guard item.minCases == all.length
#guard (all.map (·.name)).eraseDups.length == all.length

end CmVerify.Items.Cm.Gen05Named
