import CmVerify.Item

/-!
# CM-GEN-05 への追加: 型の宣言と `impl` に書いた境界

`docs/design/CANONICAL_SPEC.md` の2.1節は、`T: I` を「`T` はインターフェース `I` を実装している」という要求と定めている。
`docs/architecture/codegen/functions/generic-functions.md` は、`impl` の宣言の `where` 句を、型引数への制約の検査に使うと定めている。

- `reject_bound_`: 境界を満たさない型で、ジェネリックな構造体と `impl` を使うか、宣言の無いインターフェースを境界に書くと、コンパイルエラーになる
- `accept_bound_`: 境界を満たす型なら受理され、値が正しい

元の `CM-GEN-05` は、自由関数の `where` 句と、`struct Held<U: Probe>` の形だけを確かめている。
-/

namespace CmVerify.Items.Cm.Gen05Bound

/-- 境界を満たす型と、満たさない型 -/
def types : List String := [
  "interface Probe { int tell(); }",
  "struct Full { int n; }",
  "impl Full for Probe { int tell() { return self.n + 100; } }",
  "struct Plain { int n; }" ]

/-- 境界を書く場所（名前、宣言、使う文、期待する出力）。`@` は型引数になる -/
def places : List (String × List String × List String × String) := [
  ("struct_colon", ["struct Cell@N<T: Probe> { T v; }"], ["Cell@N<@> c = Cell@N<@>{v: item};", "println(\"{c.v.n}\");"], "7"),
  ("struct_where", ["struct Cell@N<T> where T: Probe { T v; }"], ["Cell@N<@> c = Cell@N<@>{v: item};", "println(\"{c.v.n}\");"], "7"),
  ("impl_colon", ["struct Cell@N<T> { T v; }", "impl<T: Probe> Cell@N<T> { int get() { return self.v.tell(); } }"], ["Cell@N<@> c = Cell@N<@>{v: item};", "println(\"{c.get()}\");"], "107"),
  ("interface_colon", ["interface Reader@N<T> { T get(); }", "struct Cell@N<T> { T v; }", "impl<T: Probe> Cell@N<T> for Reader@N<T> { T get() { return self.v; } }"],
    ["Cell@N<@> c = Cell@N<@>{v: item};", "println(\"{c.get().n}\");"], "7"),
  ("interface_where", ["interface Reader@N<T> { T get(); }", "struct Cell@N<T> { T v; }", "impl<T> Cell@N<T> for Reader@N<T> where T: Probe { T get() { return self.v; } }"],
    ["Cell@N<@> c = Cell@N<@>{v: item};", "println(\"{c.get().n}\");"], "7"),
  ("interface_order", ["interface Reader@N<T> { T get(); }", "struct Cell@N<T> { T v; }", "impl<T> Cell@N<T> for Reader@N<T> where T: Ord { T get() { return self.v; } }"],
    ["Cell@N<@> c = Cell@N<@>{v: item};", "println(\"{c.get().n}\");"], "7") ]

/-- 検査ごとに名前が重ならないように、宣言した型の名前に番号を付ける -/
def fill (i : Nat) (arg s : String) : String := (s.replace "@N" (toString i)).replace "@" arg

def rejectCases : List ExecCase :=
  { name := "reject_bound_unknown", decls := ["struct Cell<T: Missing> { T v; }"], body := ["Cell<int> c = Cell<int>{v: 7};", "println(\"{c.v}\");"], expect := [], ending := .reject ["error: ", " --> "] } ::
  places.zipIdx.map fun ((n, ds, body, _), i) =>
    { name := s!"reject_bound_{n}", decls := types ++ ds.map (fill i "Plain"), body := "Plain item = Plain{n: 7};" :: body.map (fill i "Plain"), expect := [], ending := .reject ["error: ", " --> "] }

/-- `interface_order` の境界 `Ord` は、`with Ord` で満たす -/
def acceptCases : List ExecCase :=
  places.zipIdx.map fun ((n, ds, body, want), i) =>
    let (arg, more) := if n == "interface_order" then ("Ranked", ["struct Ranked with Eq, Ord { int n; }"]) else ("Full", [])
    { name := s!"accept_bound_{n}", decls := types ++ more ++ ds.map (fill i arg), body := s!"{arg} item = {arg}\{n: 7};" :: body.map (fill i arg), expect := [.exact want s!"{n} の境界を満たす型"] }

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  [{ name := "bound-accept", cases := acceptCases }, { name := "bound-reject", cases := rejectCases }]

def item : Item := { id := "CM-GEN-05", minCases := 13, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Gen05Bound
