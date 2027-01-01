import CmVerify.Item

/-!
# CM-CALL-05 への追加: ブロックの本体のラムダの、戻り値の型

`docs/architecture/types/inference.md` は、本体がブロックのラムダの戻り値の型を、最初の `return` 文の値の型と定めている。
後の `return` の値は、関数の `return` と同じ規則で、その型へ変換される（`docs/design/CANONICAL_SPEC.md` の10.3節）。

- `return_<形>_<最初の型>_<後の型>`: 2つの `return` の値の型が違うラムダの、戻り値の値と大きさ
- `reject_return_type_`: 後の `return` の値が、最初の型へ変換できない形
- `return_nested`: 内側のラムダの `return` は、外側のラムダの戻り値の型を決めない

元の `CM-CALL-05` は、`return` の値の型が1つのラムダだけを確かめている。
-/

namespace CmVerify.Items.Cm.Call05Return

/-- 型の組（最初の `return` の型と値、後の `return` の型と値、それぞれの結果の表記、戻り値の型の大きさ） -/
structure Pair where
  first : String
  second : String
  x : String
  y : String
  wantX : String
  wantY : String
  size : Nat

def pairs : List Pair := [
  ⟨"int", "long", "-5", "5000000000", "-5", "705032704", 4⟩,
  ⟨"long", "int", "5000000000", "-5", "5000000000", "-5", 8⟩,
  ⟨"int", "uint", "-5", "4000000000", "-5", "-294967296", 4⟩,
  ⟨"uint", "int", "4000000000", "-5", "4000000000", "4294967291", 4⟩,
  ⟨"tiny", "int", "-5", "300", "-5", "44", 1⟩,
  ⟨"int", "tiny", "70000", "-5", "70000", "-5", 4⟩,
  ⟨"utiny", "tiny", "200", "-5", "200", "251", 1⟩,
  ⟨"ulong", "long", "7", "-5", "7", "18446744073709551611", 8⟩,
  ⟨"int", "double", "7", "2.75", "7", "2", 4⟩,
  ⟨"double", "int", "2.75", "7", "2.75", "7", 8⟩,
  ⟨"long", "float", "-9000000000", "-1.5", "-9000000000", "-1", 8⟩,
  ⟨"float", "long", "0.5", "-3", "0.5", "-3", 4⟩,
  ⟨"double", "float", "2.75", "0.5", "2.75", "0.5", 8⟩,
  ⟨"float", "double", "0.5", "2.75", "0.5", "2.75", 4⟩ ]

/-- 2つの `return` を書く形（名前と、本体。`c` が真なら最初の `return` を通る） -/
def shapes : List (String × List String) := [
  ("if", ["    if (c) { return x; }", "    return y;"]),
  ("else", ["    if (c) {", "        return x;", "    } else {", "        return y;", "    }"]),
  ("loop", ["    while (c) { return x; }", "    return y;"]),
  ("for", ["    for (int i = 0; i < 3; i++) {", "        if (i == 1 && c) { return x; }", "    }", "    return y;"]),
  ("match", ["    match (c) {", "        true => { return x; }", "        _ => { return y; }", "    }"]),
  ("switch", ["    int k = c ? 1 : 2;", "    switch (k) {", "        case (1) { return x; }", "        else { return y; }", "    }", "    return y;"]) ]

def returnCase (s : String × List String) (p : Pair) : ExecCase :=
  { name := s!"return_{s.1}_{p.first}_{p.second}"
    body := [s!"auto f = (bool c, {p.first} x, {p.second} y) => \{"] ++ s.2 ++ ["};", s!"auto a = f(true, {p.x}, {p.y});", s!"auto b = f(false, {p.x}, {p.y});", "println(\"{a} {sizeof(a)}\");", "println(\"{b} {sizeof(b)}\");"]
    expect := [.exact s!"{p.wantX} {p.size}" s!"最初の return（{p.first}）の値と、型の大きさ", .exact s!"{p.wantY} {p.size}" s!"後の return（{p.second}）の値を {p.first} へ変換した値"] }

def nestedCase : ExecCase :=
  { name := "return_nested"
    body := ["auto f = (int k) => {", "    auto g = (int j) => { return 1.5; };", "    double d = g(k);", "    if (d > 1.0) { return k; }", "    return 9;", "};", "auto r = f(7);", "println(\"{r} {sizeof(r)} {r / 2}\");"]
    expect := [.exact "7 4 3" "外側のラムダの戻り値の型は int"] }

def spots : List String := ["struct Spot { int x; int y; }", "struct Other { int x; int y; }", "Spot make_spot() { return Spot{x: 1, y: 2}; }", "Other make_other() { return Other{x: 1, y: 2}; }"]

/-- 後の `return` の値が、最初の型へ変換できない組（名前、宣言、最初の値、後の値） -/
def mismatched : List (String × List String × String × String) := [
  ("int_string", [], "1", "\"a\""), ("string_int", [], "\"a\"", "1"), ("int_bool", [], "1", "true"), ("bool_int", [], "true", "1"), ("int_char", [], "1", "'a'"), ("char_int", [], "'a'", "1"),
  ("double_string", [], "1.5", "\"a\""), ("struct_int", ["struct Spot { int x; int y; }"], "Spot{x: 1, y: 2}", "1"), ("int_struct", ["struct Spot { int x; int y; }"], "1", "Spot{x: 1, y: 2}"),
  ("struct_literal", spots, "Spot{x: 1, y: 2}", "Other{x: 1, y: 2}"), ("struct_call", spots, "make_spot()", "make_other()") ]

def refused : List ExecCase := mismatched.map fun (n, ds, a, b) =>
  { name := s!"reject_return_type_{n}"
    decls := ds
    body := ["auto f = (bool c) => {", s!"    if (c) \{ return {a}; }", s!"    return {b};", "};", "f(true);", "println(\"x\");"]
    expect := [], ending := .reject ["error: ", " --> "] }

def accepted : List ExecCase := shapes.flatMap (fun s => pairs.map (returnCase s)) ++ [nestedCase]

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [
  { name := "return-type", cases := accepted },
  { name := "return-type-reject", cases := refused } ]

def item : Item := { id := "CM-CALL-05", minCases := 96, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Call05Return
