import CmVerify.Item

/-!
# CM-MEM-07 への追加: ポインタの大小の比較

`docs/architecture/strings/representation.md` は、大小の比較が内容の比較になるのは `string` と `cstring` だけで、ポインタどうしの比較は、指す先の内容を読まないと定めている。
同じ配列の要素を指すポインタでは、添字の大小と同じ結果になることを、要素の値の大小が、添字の大小と逆になる配列で確かめる。

| 名前の始まり | 形 |
|---|---|
| `order_all_` | 全ての要素の組と、6つの比較 |
| `order_loop_` | 最後の要素を指すポインタとの比較で終わるループ |
| `order_field_` | 構造体のフィールドを指すポインタ |
| `order_text` | 文字列の比較は、内容の比較のままである |
-/

namespace CmVerify.Items.Cm.Mem07Order

/-- 指す先の型（名前、型、宣言、大きいものから小さいものへ並べた4つの値） -/
def elems : List (String × String × List String × List String) := [
  ("utiny", "utiny", [], ["200", "150", "7", "1"]), ("char", "char", [], ["'d'", "'c'", "'b'", "'a'"]), ("bool", "bool", [], ["true", "true", "false", "false"]),
  ("short", "short", [], ["300", "20", "-5", "-32768"]), ("int", "int", [], ["1684234849", "1633771873", "9", "-1"]), ("uint", "uint", [], ["4294967295", "1633771873", "9", "0"]),
  ("long", "long", [], ["8319683848551211631", "7016996765293437281", "3", "-4"]), ("float", "float", [], ["8.5", "1.5", "0.25", "-2.0"]), ("double", "double", [], ["8.5", "1.5", "0.25", "-2.0"]),
  ("string", "string", [], ["\"dd\"", "\"cc\"", "\"bb\"", "\"aa\""]), ("struct", "Spot", ["struct Spot { int a; long b; }"], ["Spot{a: 9, b: 1}", "Spot{a: 7, b: 1}", "Spot{a: 5, b: 1}", "Spot{a: 3, b: 1}"]),
  ("pointer", "int*", [], ["&base[3]", "&base[2]", "&base[1]", "&base[0]"]) ]

def tf (b : Bool) : String := if b then "true" else "false"

def relations (i j : Nat) : String := " ".intercalate [tf (i < j), tf (i ≤ j), tf (i > j), tf (i ≥ j), tf (i == j), tf (i != j)]

def pairs : List (Nat × Nat) := (List.range 4).flatMap fun i => (List.range 4).map fun j => (i, j)

def setup (ty : String) (vs : List String) : List String := (if ty == "int*" then ["int[4] base = [1, 2, 3, 4];"] else []) ++ [s!"{ty}[4] xs = [{", ".intercalate vs}];"]

/-- 比較する関数（ポインタを仮引数で受け取り、`if` の条件と値の両方で使う） -/
def compare (n ty : String) : String :=
  s!"string order_{n}({ty}* p, {ty}* q) \{ bool less = p < q; bool most = p <= q; string more = p > q ? \"true\" : \"false\"; string least = \"false\"; if (p >= q) \{ least = \"true\"; } return \"\{less} \{most} \{more} \{least} \{p == q} \{p != q}\"; }"

def allCase (e : String × String × List String × List String) : ExecCase :=
  let (n, ty, ds, vs) := e
  { name := s!"order_all_{n}", decls := ds ++ [compare n ty], body := setup ty vs ++ pairs.map fun (i, j) => s!"println(order_{n}(&xs[{i}], &xs[{j}]));"
    expect := pairs.map fun (i, j) => .exact (relations i j) s!"{i} 番目と {j} 番目を指すポインタの比較（`<`、`<=`、`>`、`>=`、`==`、`!=`）" }

/-- 進めるときに、ほかの配列の要素を比べる値に使わないように、回数だけを数える -/
def loopCase (e : String × String × List String × List String) : ExecCase :=
  let (n, ty, ds, vs) := e
  { name := s!"order_loop_{n}", decls := ds
    body := setup ty vs ++ [s!"{ty}* first = &xs[0];", s!"{ty}* last = &xs[3];", "int up = 0;", s!"for ({ty}* p = first; p <= last; p = p + 1) \{ up = up + 1; }", "int down = 0;", s!"{ty}* q = last;", "while (q > first) { down = down + 1; q = q - 1; }",
      "int inner = 0;", s!"for ({ty}* p = first; p < last; p = p + 1) \{ inner = inner + 1; }", "println(\"{up} {down} {inner}\");"]
    expect := [.exact "4 3 3" "最後の要素まで進めた回数、先頭まで戻した回数、最後の手前まで進めた回数"] }

/-- 同じ型のフィールドを2つ持つ構造体 -/
def fieldCases : List ExecCase := [("int", "1684234849", "9"), ("long", "7016996765293437281", "3"), ("double", "8.5", "0.25")].map fun (ty, a, b) =>
  { name := s!"order_field_{ty}", decls := [s!"struct Wing{ty} \{ {ty} left; {ty} right; }", compare s!"field_{ty}" ty]
    body := [s!"Wing{ty} w = Wing{ty}\{left: {a}, right: {b}};", s!"Wing{ty}[2] ws = [w, w];", s!"println(order_field_{ty}(&w.left, &w.right));", s!"println(order_field_{ty}(&ws[1].left, &ws[0].right));"]
    expect := [.exact (relations 0 1) "前のフィールドと後ろのフィールド", .exact (relations 1 0) "後ろの要素のフィールドと、前の要素のフィールド"] }

def textCase : ExecCase :=
  { name := "order_text", decls := ["string order_texts(string p, string q) { return \"{p < q} {p <= q} {p > q} {p >= q} {p == q} {p != q}\"; }"]
    body := ["string[3] xs = [\"bb\", \"aa\", \"bb\"];", "println(order_texts(xs[0], xs[1]));", "println(order_texts(xs[1], xs[2]));", "println(order_texts(xs[0], xs[2]));", "println(order_texts(\"{xs[1]}x\", xs[0]));"]
    expect := [.exact (relations 1 0) "`bb` と `aa`", .exact (relations 0 1) "`aa` と `bb`", .exact (relations 0 0) "別の要素にある、同じ内容", .exact (relations 0 1) "`aax` と `bb`"] }

def cases : List ExecCase := elems.map allCase ++ elems.map loopCase ++ fieldCases ++ [textCase]

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [{ name := "order", cases }]

def item : Item := { id := "CM-MEM-07", minCases := 28, exec := batches }

#guard item.minCases == cases.length

end CmVerify.Items.Cm.Mem07Order
