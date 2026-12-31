import CmVerify.Items.Cm.Op17.Places

/-!
# CM-OP-17 の、読んだ部分ビットの使い方

読んだ部分ビットを、変数へ入れる以外の位置にも書く。

- `use_<使い方>_<型>`: 変数の値は、どの型でも下位8ビットが `0x4B` である（`x[7:4]` は `4`、`x[3:0]` は `11`、`x[6:3]` は `9` になる）
- `wide_<使い方>_<型>`: 幅が40ビットの部分ビットを使う（64ビットの型だけ）
- `signed_<使い方>_<型>`: 符号付きの、値が `-1` の変数の、全てのビットを選ぶ（部分ビットの型 `bit[w]` は符号なしなので、負の値にならない）
- `object_<式>`、`base_<式>`、`written_<式>`: 対象、基点、書く値に、変数でない式を書く
-/

namespace CmVerify.Items.Cm.Op17

open CmVerify.Gen
open CmVerify.Spec

/-- 使い方の1行（`@` は変数の型の名前に置き換える） -/
structure Use where
  name : String
  decls : List String := []
  body : List String
  expect : List String
  deriving Inhabited

/-- 値の行にする -/
def lines (xs : List String) : List Line := xs.map (.exact ·)

/-- `@` を型の名前に置き換える -/
def put (t : String) (s : String) : String := s.replace "@" t

/-- 1行と型から、検査を作る -/
def Use.case (u : Use) (tag : String) (t : IntTy) : ExecCase :=
  { name := s!"{tag}_{u.name}_{t.name}", decls := u.decls.map (put t.name)
    body := s!"{t.name} x = {(placeValues t).1};" :: u.body.map (put t.name), expect := lines u.expect }

/-- 4ビットの部分ビットの使い方（`x` の下位8ビットは `0x4B`） -/
def useRows : List Use := [
  { name := "compare", body := ["println(\"{x[7:4] == 4} {x[7:4] != 4} {x[7:4] < 5} {x[7:4] <= 3} {x[7:4] > 3} {x[7:4] >= 5}\");"]
    expect := ["true false true false true false"] },
  { name := "compare_variable", body := ["@ k = 4;", "bool a = x[7:4] == k;", "bool b = k < x[3:0];", "println(\"{a} {b}\");"], expect := ["true true"] },
  { name := "compare_two", body := ["println(\"{x[3:0] > x[7:4]} {x[3:0] == x[3:0]} {x[7:4] == x[3:0]}\");"], expect := ["true true false"] },
  { name := "logical", body := ["println(\"{x[7:4] == 4 && x[3:0] == 11} {x[7:4] == 5 || x[3:0] == 1} {!(x[7:4] == 4)}\");"], expect := ["true false false"] },
  { name := "condition", body := ["if (x[3:0] == 11) { println(\"then\"); } else { println(\"else\"); }", "if (x[3:0] < 11) { println(\"then\"); } else { println(\"else\"); }"]
    expect := ["then", "else"] },
  { name := "while_condition", body := ["int i = 0;", "while (x[i +: 1] == 1) { i++; }", "println(\"{i}\");"], expect := ["2"] },
  { name := "for_condition", body := ["int n = 0;", "for (int i = 7; x[i -: 1] == 0 || i > 5; i--) { n++; }", "println(\"{n}\");"], expect := ["4"] },
  { name := "ternary_condition", body := ["int r = x[2:2] == 0 ? 10 : 20;", "println(\"{r}\");"], expect := ["10"] },
  { name := "switch", body := ["switch (x[7:4]) {", "    case (3) { println(\"three\"); }", "    case (4) { println(\"four\"); }", "    else { println(\"other\"); }", "}"], expect := ["four"] },
  { name := "switch_range", body := ["switch (x[3:0]) {", "    case (0...10) { println(\"low\"); }", "    case (11...15) { println(\"high\"); }", "    else { println(\"other\"); }", "}"], expect := ["high"] },
  { name := "match", body := ["int r = match (x[7:4]) { 3 => 30, 4 => 40, _ => 50, };", "println(\"{r}\");"], expect := ["40"] },
  { name := "match_guard", body := ["int r = match (x[7:4]) { n if n > 4 => 1, n if n > 3 => 2, _ => 3, };", "println(\"{r}\");"], expect := ["2"] },
  { name := "match_value", body := ["int k = 1;", "int r = match (k) { 1 => x[7:4], _ => x[3:0], };", "println(\"{r}\");"], expect := ["4"] },
  { name := "argument", decls := ["@ same_@(@ v) { return v; }", "int as_int_@(int v) { return v; }", "ulong as_ulong_@(ulong v) { return v; }"]
    body := ["println(\"{same_@(x[7:4])} {as_int_@(x[3:0])} {as_ulong_@(x[6:3])}\");"], expect := ["4 11 9"] },
  { name := "method_argument", decls := ["struct Sum_@ { int total; }", "impl Sum_@ { self() { self.total = 0; } overload self(int v) { self.total = v; } void add(@ v) { self.total = self.total + (v as int); } static int twice(int v) { return v * 2; } }"]
    body := ["Sum_@ s(x[3:0]);", "s.add(x[7:4]);", "println(\"{s.total} {Sum_@::twice(x[6:3])}\");"], expect := ["15 18"] },
  { name := "assign", body := ["@ a = 0;", "int b = 0;", "ulong c = 0;", "tiny d = 0;", "a = x[7:4];", "b = x[3:0];", "c = x[6:3];", "d = x[7:0];", "println(\"{a} {b} {c} {d}\");"], expect := ["4 11 9 75"] },
  { name := "assign_places", decls := ["struct Three_@ { @ a; @ b; @ c; }", "@ first_@ = 17;", "@ second_@ = 0;", "@ third_@ = 23;"]
    body := ["Three_@ p = Three_@{a: 17, b: 0, c: 23};", "@[3] q = [17, 0, 23];", "@[] s = [17, 0, 23];", "p.b = x[7:4];", "q[1] = x[3:0];", "s[1] = x[6:3];", "second_@ = x[7:4];",
      "println(\"{p.a} {p.b} {p.c}\");", "println(\"{q[0]} {q[1]} {q[2]}\");", "println(\"{s[0]} {s[1]} {s[2]}\");", "println(\"{first_@} {second_@} {third_@}\");"]
    expect := ["17 4 23", "17 11 23", "17 9 23", "17 4 23"] },
  { name := "assign_pointer", body := ["@ a = 17;", "@ b = 0;", "@ c = 23;", "@* q = &b;", "*q = x[7:4];", "println(\"{a} {b} {c}\");"], expect := ["17 4 23"] },
  { name := "initializers", decls := ["struct Pair_@ { @ a; int b; }"]
    body := ["Pair_@ p = Pair_@{a: x[7:4], b: x[3:0]};", "int[3] q = [x[3:0], x[7:4], 7];", "println(\"{p.a} {p.b} {q[0]} {q[1]} {q[2]}\");"], expect := ["4 11 11 4 7"] },
  { name := "push", body := ["@[] s = [1];", "s.push(x[7:4]);", "s.push(x[3:0]);", "println(\"{s.len()} {s[0]} {s[1]} {s[2]}\");"], expect := ["3 1 4 11"] },
  { name := "constant", body := ["const @ k = 75;", "const int h = k[7:4];", "println(\"{h} {k[3:0]}\");"], expect := ["4 11"] },
  { name := "global_initializer", decls := ["const @ whole_@ = 75;", "const int upper_@ = whole_@[7:4];", "int lower_@ = whole_@[3:0];"], body := ["println(\"{upper_@} {lower_@}\");"], expect := ["4 11"] },
  { name := "index", body := ["int[12] a = [0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100, 110];", "int i = x[7:4];", "int j = x[3:0];", "println(\"{a[i]} {a[j]}\");"], expect := ["40 110"] },
  { name := "interpolation", body := ["println(\"[{x[7:4]}] [{x[3:0]:x}] [{x[6:3]:04}] [{x[3 -: 2]}]\");"], expect := ["[4] [b] [0009] [2]"] },
  { name := "print", body := ["println(x[7:4]);", "println(x[3:0]);"], expect := ["4", "11"] },
  { name := "cast", body := ["int a = (x[7:4]) as int + 100;", "ulong b = (x[3:0]) as ulong + 100;", "double c = (x[6:3]) as double + 0.5;", "bool d = (x[2:2]) as bool;", "bool e = (x[1:1]) as bool;", "println(\"{a} {b} {c} {d} {e}\");"]
    expect := ["104 111 9.5 false true"] },
  { name := "cast_bare", body := ["int a = x[7:4] as int;", "long b = x[3:0] as long;", "println(\"{a} {b}\");"], expect := ["4 11"] },
  { name := "lambda", decls := ["typedef Low_@ = int*(int, @);"], body := ["Low_@ f = (int at, @ v) => { int r = v[at +: 4]; return r; };", "println(\"{f(4, x)} {f(0, x)}\");"], expect := ["4 11"] },
  { name := "loop_up", body := ["int sum = 0;", "for (int i = 0; i < 4; i++) {", "    int part = x[i * 2 +: 2];", "    sum = sum * 10 + part;", "}", "println(\"{sum}\");"], expect := ["3201"] },
  { name := "loop_down", body := ["int sum = 0;", "for (int i = 7; i > 0; i -= 2) {", "    int part = x[i -: 2];", "    sum = sum * 10 + part;", "}", "println(\"{sum}\");"], expect := ["1023"] } ]

/-- 40ビットの部分ビットの使い方（`x[47:8]` は `648272617005`、下位32ビットだけでは `4027522605`） -/
def wideRows : List Use := [
  { name := "compare", body := ["println(\"{x[47:8] == 648272617005} {x[47:8] == 4027522605} {x[47:8] < 4294967296} {x[47:8] > 4294967296}\");"], expect := ["true false false true"] },
  { name := "compare_two", body := ["println(\"{x[47:8] == x[55:16]} {x[47:8] == x[47 -: 40]}\");"], expect := ["false true"] },
  { name := "switch", body := ["switch (x[47:8]) {", "    case (4027522605) { println(\"low\"); }", "    case (648272617005) { println(\"wide\"); }", "    else { println(\"other\"); }", "}"], expect := ["wide"] },
  { name := "match", body := ["int r = match (x[47:8]) { 4027522605 => 1, 648272617005 => 2, _ => 3, };", "println(\"{r}\");"], expect := ["2"] },
  { name := "match_range", body := ["int r = match (x[47:8]) { 0...4294967295 => 1, _ => 2, };", "println(\"{r}\");"], expect := ["2"] },
  { name := "argument", decls := ["long as_long_@(long v) { return v; }", "ulong as_ulong_@(ulong v) { return v; }"], body := ["println(\"{as_long_@(x[47:8])} {as_ulong_@(x[8 +: 40])}\");"], expect := ["648272617005 648272617005"] },
  { name := "print", body := ["println(x[47:8]);", "println(\"{x[47:8]} {x[63:32]} {x[47:8]:x}\");"], expect := ["648272617005", "648272617005 2781058800 96f00f1e2d"] },
  { name := "cast", body := ["long a = (x[47:8]) as long + 1;", "double b = (x[47:8]) as double;", "int c = (x[47:8]) as int;", "println(\"{a} {b} {c}\");"], expect := ["648272617006 648272617005 -267444691"] },
  { name := "initializers", decls := ["struct Wide_@ { @ a; @ b; @ c; }"]
    body := ["Wide_@ p = Wide_@{a: 1, b: x[47:8], c: 3};", "@[2] q = [x[47:8], x[63:32]];", "println(\"{p.a} {p.b} {p.c} {q[0]} {q[1]}\");"], expect := ["1 648272617005 3 648272617005 2781058800"] },
  { name := "push", body := ["@[] s = [1];", "s.push(x[47:8]);", "println(\"{s.len()} {s[0]} {s[1]}\");"], expect := ["2 1 648272617005"] } ]

/-- 符号付きの型の、全てのビットを選ぶ部分ビットの使い方（`#` は一番上のビットの位置、`%` は最大の値に置き換える） -/
def signedRows : List Use := [
  { name := "print", body := ["println(\"{x[#:0]}\");"], expect := ["%"] },
  { name := "compare", body := ["println(\"{x[#:0] > 5} {x[0 +: @w] > 5} {x[# -: @w] > 5}\");"], expect := ["true true true"] },
  { name := "equal", body := ["println(\"{x[#:0] == %}\");"], expect := ["true"] },
  { name := "compare_two", body := ["@ z = 5;", "println(\"{x[#:0] > z[#:0]}\");"], expect := ["true"] },
  { name := "condition", body := ["if (x[#:0] > 5) { println(\"then\"); } else { println(\"else\"); }"], expect := ["then"] },
  { name := "cast_ulong", body := ["ulong y = (x[#:0]) as ulong;", "println(\"{y}\");"], expect := ["%"] },
  { name := "cast_double", body := ["double y = (x[#:0]) as double;", "println(\"{y > 0.0}\");"], expect := ["true"] } ]

/-- 符号付きの型の、全てのビットを選ぶ検査 -/
def signedCase (u : Use) (t : IntTy) : ExecCase :=
  let fill := fun (s : String) => (((s.replace "@w" (toString t.width)).replace "@" t.name).replace "#" (toString (t.width - 1))).replace "%" (toString (2 ^ t.width - 1))
  { name := s!"signed_{u.name}_{t.name}", body := s!"{t.name} x = -1;" :: u.body.map fill, expect := lines (u.expect.map fill) }

/-- 対象、基点、書く値に、変数でない式を書く検査（`x` は `0xABCD` の `uint` で、部分ビットは `12`、書いた後の値は `43837` になる） -/
def exprRows : List (String × List String × String × String) := [
  ("object_call", ["uint made() { return 0xABCD; }"], "uint y = made()[7:4];", "12"),
  ("object_literal", [], "uint y = 0xABCD[7:4];", "12"),
  ("object_paren", [], "uint k = 2;\n    uint y = (x - k + 2)[7:4];", "12"),
  ("object_cast", [], "uint y = (x as ulong)[7:4];", "12"),
  ("object_cast_narrow", [], "int y = (x as utiny)[7:4];", "12"),
  ("object_ternary", [], "bool w = true;\n    uint z = 0;\n    uint y = (w ? x : z)[7:4];", "12"),
  ("object_compound", [], "uint z = 0xAB00;\n    uint y = (z | 0xCD)[7:4];", "12"),
  ("base_sum", [], "int i = 1;\n    uint y = x[i * 3 + 1 +: 4];", "12"),
  ("base_down_sum", [], "int i = 2;\n    uint y = x[i * 4 - 1 -: 4];", "12"),
  ("base_call", ["int at() { return 4; }"], "uint y = x[at() +: 4];", "12"),
  ("base_field", ["struct Where { int id; int low; }"], "Where p = Where{id: 1, low: 4};\n    uint y = x[p.low +: 4];", "12"),
  ("base_element", [], "int[3] at = [0, 4, 8];\n    uint y = x[at[1] +: 4];", "12"),
  ("base_ternary", [], "bool w = true;\n    uint y = x[(w ? 4 : 0) +: 4];", "12"),
  ("base_cast", [], "long k = 4;\n    uint y = x[(k as int) +: 4];", "12"),
  ("base_literal", [], "uint y = x[4 +: 4];", "12"),
  ("base_down_literal", [], "uint y = x[7 -: 4];", "12"),
  ("base_constant", [], "const int LOW = 4;\n    uint y = x[LOW +: 4];", "12"),
  ("written_literal", [], "x[7:4] = 3;\n    uint y = x;", "43837"),
  ("written_wide_literal", [], "x[7:4] = 0xFFF3;\n    uint y = x;", "43837"),
  ("written_negative_literal", [], "x[7:4] = -13;\n    uint y = x;", "43837"),
  ("written_sum", [], "int k = 1;\n    x[7:4] = k * 5 - 2;\n    uint y = x;", "43837"),
  ("written_call", ["int three() { return 3; }"], "x[7:4] = three();\n    uint y = x;", "43837"),
  ("written_field", ["struct Value { int id; tiny v; }"], "Value p = Value{id: 1, v: 3};\n    x[7:4] = p.v;\n    uint y = x;", "43837"),
  ("written_element", [], "short[3] v = [1, 3, 5];\n    x[7:4] = v[1];\n    uint y = x;", "43837"),
  ("written_cast", [], "double d = 3.75;\n    x[7:4] = d as int;\n    uint y = x;", "43837"),
  ("written_ternary", [], "bool w = false;\n    x[7:4] = w ? 9 : 3;\n    uint y = x;", "43837"),
  ("written_self", [], "x[7:4] = x - 0xABCA;\n    uint y = x;", "43837"),
  ("written_slice_variable", [], "uint part = 0x35[7:4];\n    x[7:4] = part;\n    uint y = x;", "43837") ]

/-- 使い方の検査の全て（まとまりの名前と検査） -/
def useCases : List (String × List ExecCase) :=
  useRows.map (fun u => (s!"use-{u.name.replace "_" "-"}", types.map (u.case "use"))) ++
  wideRows.map (fun u => (s!"wide-{u.name.replace "_" "-"}", (types.filter (·.width == 64)).map (u.case "wide"))) ++
  signedRows.map (fun u => (s!"signed-{u.name.replace "_" "-"}", (types.filter (·.signed)).map (signedCase u))) ++
  [("expressions", exprRows.map fun (name, decls, text, value) =>
    { name, decls, body := ["uint x = 0xABCD;"] ++ (text.splitOn "\n    ") ++ ["println(\"{y}\");"], expect := lines [value] })]

-- どの型でも、変数の下位8ビットは同じである
#guard types.all fun t => (placeValues t).1 % 256 == 0x4B
#guard (0xA5C396F00F1E2D4B : Nat) / 256 % 2 ^ 40 == 648272617005 && (648272617005 : Nat) % 2 ^ 32 == 4027522605 && (4027522605 : Int) - 2 ^ 32 == -267444691

end CmVerify.Items.Cm.Op17
