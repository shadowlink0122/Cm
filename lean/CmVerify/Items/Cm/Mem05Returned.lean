import CmVerify.Item

/-!
# CM-MEM-05 への追加: 一時的なスライスを変えるメソッド

`docs/architecture/slices/chain-receiver.md` は、場所を持たない値（関数の戻り値など）をレシーバにして、スライスを変えるメソッドを呼ぶと、変更を黙って捨てずに、コンパイルエラーにすると定めている。
読み出すだけのメソッドは、同じレシーバで呼べる。

| 名前の始まり | 形 |
|---|---|
| `reject_returned_<レシーバ>_<メソッド>` | `push`、`pop`、`clear`、`remove`、`delete` |
| `returned_<レシーバ>` | 読み出すだけのメソッド（`len`、`contains`、`indexOf`、`first`、`reverse`、`map`）と、変わらない元のスライス |
-/

namespace CmVerify.Items.Cm.Mem05Returned

def decls : List String := [
  "struct Crate { int[] items; }",
  "impl Crate { int[] all() { return self.items; } static int[] few() { int[] e = [1, 2, 3]; return e; } Crate same() { return self; } }",
  "int[] made() { int[] xs = [1, 2, 3]; return xs; }",
  "<T> int[] made_for(T x) { int[] xs = [1, 2, 3]; return xs; }" ]

/-- レシーバ（名前と式。値は全て `[1, 2, 3]` である） -/
def receivers : List (String × String) := [
  ("call", "made()"), ("parens", "(made())"), ("method", "c.all()"), ("static", "Crate::few()"), ("chain", "c.same().all()"), ("generic", "made_for<int>(4)"), ("pointer_call", "f()"), ("lambda", "g(3)"),
  ("field_of_call", "c.same().items"), ("sliced", "c.items[0:3]"), ("sliced_call", "made()[0:3]"), ("ternary", "(c.items.len() > 0 ? made() : c.items)"), ("mapped", "made().map((int x) => x)"), ("literal_field", "Crate{items: [1, 2, 3]}.items") ]

def changes : List (String × String) := [("push", "push(4)"), ("pop", "pop()"), ("clear", "clear()"), ("remove", "remove(0)"), ("delete", "delete(0)")]

/-- 元のスライスと、レシーバの式が使う変数 -/
def setupFor (r : String) : List String :=
  ["int[] start = [1, 2, 3];", "Crate c = Crate{items: start};"] ++ (if r == "f()" then ["auto f = &made;"] else []) ++ (if r == "g(3)" then ["auto g = (int n) => { int[] xs = [1, 2, n]; return xs; };"] else [])

def rejects : List ExecCase :=
  receivers.flatMap fun (n, r) => changes.map fun (m, call) =>
    { name := s!"reject_returned_{n}_{m}", decls, body := setupFor r ++ [s!"{r}.{call};", "println(\"{c.items.len()}\");"], expect := [], ending := .reject ["error: "] }

def reads : List ExecCase :=
  receivers.map fun (n, r) =>
    { name := s!"returned_{n}", decls
      body := setupFor r ++ [s!"println(\"\{{r}.len()} \{{r}.contains(2)} \{{r}.indexOf(3)}\");", s!"int[] back = {r}.reverse();", s!"int[] twice = {r}.map((int x) => x * 2);", "println(\"{back[0]} {back[2]} {twice[0]} {twice[2]}\");", "println(\"{c.items.len()} {c.items[0]}\");"]
      expect := [.exact "3 true 2" "長さ、`contains`、`indexOf`", .exact "3 1 2 6" "逆順にした値と、2倍にした値", .exact "3 1" "元のスライス"] }

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [{ name := "returned", cases := reads }, { name := "returned-change", cases := rejects }]

def item : Item := { id := "CM-MEM-05", minCases := 84, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Mem05Returned
