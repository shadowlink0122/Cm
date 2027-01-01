import CmVerify.Item

/-!
# CM-CONV-11 への追加: `is` で確かめた後のユニオンの変数の型

`docs/architecture/types/union-types.md` は、`is` による自動的な型の絞り込みを行わず、取り出しには明示の `as` が必要だと定めている。
`is` で変種を確かめた分岐の中でも、変数の型はユニオンのままなので、`as` を書かずに変種の型の値として使うと、コンパイルエラーになる。

- `reject_narrow_<使う場所>_<変種>`: `if (v is T)` の中で、`v` を `T` の値として使う形
- `reject_narrow_arm_<変種>`: 型パターンのアームの中で、束縛した変数でなく、元の変数を使う形
- `accept_narrow_<変種>`: 同じ場所に `v as T` を書いた形

元の `CM-CONV-11` は、`as` を書いた取り出しだけを確かめている。
-/

namespace CmVerify.Items.Cm.Conv11Narrow

/-- 変種（名前、型の表記、ユニオンの型、入れる値、ほかの値、値を出力する式） -/
structure Kind where
  name : String
  ty : String
  union : String
  value : String
  other : String
  shown : String → String := id
  text : String

def kinds : List Kind := [
  { name := "int", ty := "int", union := "Num", value := "5", other := "0", text := "5" },
  { name := "string", ty := "string", union := "Num", value := "\"ab\"", other := "\"\"", text := "ab" },
  { name := "double", ty := "double", union := "Part", value := "1.5", other := "0.0", text := "1.5" },
  { name := "bool", ty := "bool", union := "Part", value := "true", other := "false", text := "true" },
  { name := "struct", ty := "Pair", union := "Part", value := "Pair{n: 1, m: 2}", other := "Pair{n: 0, m: 0}", shown := fun e => e ++ ".m", text := "2" } ]

def decls : List String := ["struct Pair { int n; int m; }", "typedef Num = int | string;", "typedef Part = double | Pair | bool;"]

/-- どの変種にも使う場所（名前、トップレベルの宣言、分岐の中の文。`@T` は変種の型、`@V` は使う値、`@O` はほかの値、`@P` は値を出力する文） -/
def places : List (String × List String × List String) := [
  ("declare", [], ["@T r = @V;", "@P"]),
  ("assign", [], ["@T r = @O;", "r = @V;", "@P"]),
  ("argument", ["@T same_@N(@T x) { return x; }"], ["@T r = same_@N(@V);", "@P"]),
  ("method", ["struct Tool { int k; }", "impl Tool { @T same(@T x) { return x; } }"], ["Tool tool = Tool{k: 1};", "@T r = tool.same(@V);", "@P"]),
  ("element", [], ["@T[2] xs = [@V, @O];", "@T r = xs[0];", "@P"]),
  ("element_slice", [], ["@T[] xs = [@O, @V];", "@T r = xs[1];", "@P"]),
  ("push", [], ["@T[] xs = [@O];", "xs.push(@V);", "@T r = xs[1];", "@P"]),
  ("field", ["struct Hold { @T x; int k; }"], ["Hold h = Hold{x: @V, k: 1};", "@T r = h.x;", "@P"]),
  ("field_assign", ["struct Hold { @T x; int k; }"], ["Hold h = Hold{x: @O, k: 1};", "h.x = @V;", "@T r = h.x;", "@P"]),
  ("payload", [], ["Option<@T> o = Option::Some(@V);", "@T r = o.unwrap();", "@P"]),
  ("lambda", [], ["auto f = (@T x) => x;", "@T r = f(@V);", "@P"]) ]

/-- 目印を置き換える（`v` は使う値の式） -/
def fill (k : Kind) (v s : String) : String :=
  ((((s.replace "@T" k.ty).replace "@V" v).replace "@O" k.other).replace "@N" k.name).replace "@P" s!"println(\"\{{k.shown "r"}}\");"

def setup (k : Kind) : List String := [s!"{k.union} v = {k.value};"]

def narrowed (k : Kind) (lines : List String) : List String := setup k ++ [s!"if (v is {k.ty}) \{"] ++ lines.map ("    " ++ ·) ++ ["}"]

def placeCases : List ExecCase := places.flatMap fun (p, ds, b) => kinds.map fun k =>
  { name := s!"reject_narrow_{p}_{k.name}"
    decls := decls ++ ds.map (fill k "v")
    body := narrowed k (b.map (fill k "v"))
    expect := [], ending := .reject ["error: ", " --> "] }

/-- 戻り値にする形 -/
def returnCases : List ExecCase := kinds.map fun k =>
  { name := s!"reject_narrow_return_{k.name}"
    decls := decls ++ [s!"{k.ty} out_of({k.union} v) \{\n    if (v is {k.ty}) \{ return v; }\n    return {k.other};\n}"]
    body := setup k ++ [s!"{k.ty} r = out_of(v);", fill k "v" "@P"]
    expect := [], ending := .reject ["error: ", " --> "] }

/-- 変種の型ごとの演算（変種の名前、形の名前、分岐の中の文） -/
def operations : List (String × String × List String) := [
  ("int", "add", ["int r = v + 1;", "println(\"{r}\");"]),
  ("int", "negate", ["int r = -v;", "println(\"{r}\");"]),
  ("int", "shift", ["int r = v << 1;", "println(\"{r}\");"]),
  ("int", "increment", ["v++;", "println(\"x\");"]),
  ("int", "compound", ["v += 1;", "println(\"x\");"]),
  ("int", "subscript", ["int[8] a = [0, 1, 2, 3, 4, 5, 6, 7];", "println(\"{a[v]}\");"]),
  ("string", "builtin", ["println(\"{v.len()}\");"]),
  ("string", "subscript", ["println(\"{v[0]}\");"]),
  ("double", "multiply", ["double r = v * 2.0;", "println(\"{r}\");"]),
  ("bool", "if", ["if (v) { println(\"x\"); }"]),
  ("bool", "not", ["bool r = !v;", "println(\"{r}\");"]),
  ("bool", "and", ["bool r = v && true;", "println(\"{r}\");"]),
  ("struct", "member", ["println(\"{v.m}\");"]) ]

def operationCases : List ExecCase := operations.filterMap fun (kn, n, b) => (kinds.find? (·.name == kn)).map fun k =>
  { name := s!"reject_narrow_{n}_{kn}"
    decls := decls
    body := narrowed k b
    expect := [], ending := .reject ["error: ", " --> "] }

/-- 型パターンのアームの中でも、元の変数の型はユニオンのままである -/
def armCases : List ExecCase := kinds.map fun k =>
  { name := s!"reject_narrow_arm_{k.name}"
    decls := decls
    body := setup k ++ ["match (v) {", s!"    {k.ty} x => \{ {k.ty} r = v; {fill k "v" "@P"} }", "    _ => { println(\"other\"); }", "}"]
    expect := [], ending := .reject ["error: ", " --> "] }

/-- 同じ場所に `as` を書いた形（ユニオンのペイロードと、構造体のフィールドに書いた形を含む） -/
def acceptCases : List ExecCase := kinds.map fun k =>
  let used := places.filter fun p => !["method", "field", "field_assign"].contains p.1
  { name := s!"accept_narrow_{k.name}"
    decls := decls ++ used.flatMap fun (_, ds, _) => ds.map (fill k "")
    body := setup k ++ used.flatMap fun (_, _, b) => [s!"if (v is {k.ty}) \{"] ++ (b.map (fill k s!"(v as {k.ty})")).map ("    " ++ ·) ++ ["}"]
    expect := used.map fun p => .exact k.text s!"{p.1} に書いた v as {k.ty}" }

def refused : List ExecCase := placeCases ++ returnCases ++ operationCases ++ armCases

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  (acceptCases.map fun c => { name := c.name.replace "_" "-", cases := [c] }) ++ [{ name := "narrow-reject", cases := refused }]

def item : Item := { id := "CM-CONV-11", minCases := 83, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0
#guard (refused.map (·.name)).eraseDups.length == refused.length

end CmVerify.Items.Cm.Conv11Narrow
