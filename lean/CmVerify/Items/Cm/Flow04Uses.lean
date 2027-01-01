import CmVerify.Gen.Batches

/-!
# CM-FLOW-04 への追加: `match` のパターンで束縛した名前を、いろいろな式の中で使う

`docs/design/CANONICAL_SPEC.md` の10.15節は、束縛した名前を、ガードとアームの本体の両方から使えるとしている。
値の形の `match` のアームとガードでは、束縛した名前が変数にならず、ペイロードを読む式に置き換わるので、変数の名前を要る式（呼び出す関数、`++`、`&`、添字など）が、正しく扱われないことがある。

- 検査の名前は `used_<場所>_<使い方>` である
- 場所は、値の形のアーム、文の形のアームの式とブロック、2つの形のガードの5つである
- ガードには、式が正しい値のときだけ真になる条件を書く
- ポインタの先を書き換える式では、書き換えた後の変数の値も確かめる
- 束縛した名前そのもの（`n++`、`c.n++`）を書き換える形は、規則を定めた文書が無いので、使わない
-/

namespace CmVerify.Items.Cm.Flow04Uses

open CmVerify.Gen

/-- 束縛した名前の使い方の1つ -/
structure Use where
  tag : String
  /-- 判別する変数 `o` の宣言 -/
  subject : String
  pattern : String
  type : String := "int"
  expr : String
  /-- 一致しないアームの値 -/
  other : String := "0"
  /-- 値 `r` を出力する文字列 -/
  print : String := "{r}"
  /-- ガードに書く条件（`#` は式） -/
  cond : String
  want : String
  /-- 後で読む変数の式と、その値 -/
  after : Option (String × String) := none
  deriving Inhabited

def decls : List String := [
  "struct Cell { int n; int[3] cells; string tag; int last; }",
  "impl Cell {\n    int total() { return self.n + self.cells[0] + self.cells[1] + self.cells[2]; }\n    int bump() { self.n = self.n + 1; return self.n; }\n    static Cell make(int n) { return Cell{n: n, cells: [n, n, n], tag: \"m\", last: 9}; }\n}",
  "interface Say { string say(int k); }",
  "impl Cell for Say { string say(int k) { return \"{self.tag}{self.n + k}\"; } }",
  "struct Pair { int a; int b; }",
  "typedef Act = int*(int);", "typedef Row = int[3];", "typedef Rows = int[];",
  "enum Box { Cells(Cell), Fn(Act), Arr(Row), List(Rows), Text(string), Ptr(int*), At(Cell*), Real(double), Small(short), Big(long), Letter(char), Flag(bool), Nil }",
  "const int BASE = 100;",
  "int twice(int x) { return x * 2; }",
  "int plus(int a, int b) { return a * 10 + b; }",
  "int apply(Act f, int x) { return f(x); }",
  "int read(int* p) { return *p; }",
  "int put(int* p, int k) { int old = *p; *p = k; return old; }",
  "int read_cell(Cell* p) { return p->n * 10 + p->last; }",
  "int joined(int[] xs) { int s = 0; for (int i = 0; i < xs.len(); i++) { s = s * 100 + xs[i]; } return s; }",
  "<T> T same(T x) { return x; }",
  "<T> T[] both(T a, T b) { T[] xs = [a, b]; return xs; }",
  "Cell cell() { return Cell{n: 4, cells: [1, 2, 3], tag: \"t\", last: 7}; }" ]

def ints (tag expr want : String) : Use := { tag, subject := "Option<int> o = Option::Some(5);", pattern := "Option::Some(n)", expr, cond := s!"(#) == {want}", want }
def cells (tag expr want : String) : Use := { tag, subject := "Box o = Box::Cells(cell());", pattern := "Box::Cells(c)", expr, cond := s!"(#) == {want}", want }
def texts (tag expr want : String) : Use := { tag, subject := "Box o = Box::Text(\"abcd\");", pattern := "Box::Text(s)", type := "string", other := "\"none\"", expr, cond := s!"(#) == \"{want}\"", want }
def longs (tag expr want : String) : Use := { tag, subject := "Box o = Box::Big(5000000000);", pattern := "Box::Big(k)", type := "long", other := "0 as long", expr, cond := s!"(#) == {want}", want }
def lists (tag subject expr want : String) : Use :=
  { tag, subject := s!"Box o = {subject};", pattern := (if subject.startsWith "Box::Arr" then "Box::Arr(a)" else "Box::List(a)"), type := "int[]", other := "ys", print := "{joined(r)}", expr, cond := s!"joined(#) == {want}", want }
def truth (u : Use) (cond want : String) : Use := { u with type := "bool", other := "false", print := "{r as int}", cond, want }

/-- `int` を束縛する -/
def intUses : List Use := [
  ints "int" "n" "5", ints "int_calc" "n * 3 - 1" "14", ints "int_bits" "(n & 4) | 1" "5", ints "int_negative" "-n" "-5",
  ints "int_argument" "twice(n)" "10", ints "int_arguments" "plus(n, n + 1)" "56", ints "int_generic" "same(n)" "5", ints "int_address" "read(&n)" "5",
  ints "int_index" "w[n - 4]" "31", ints "int_outer" "n + v" "47", ints "int_global" "n + BASE" "105", ints "int_ternary" "(n > 3 ? n : v)" "5",
  ints "int_match" "match (n) { 5 => 50, _ => 1 }" "50", ints "int_match_range" "match (n) { 1...4 => 1, 5...9 => 2, _ => 3 }" "2",
  ints "int_match_both" "match (q) { Option::Some(m) => m * 10 + n, _ => n }" "85", ints "int_match_guard" "match (q) { Option::Some(m) if (m > n) => m, _ => n }" "8",
  ints "int_static" "Cell::make(n).total()" "20", ints "int_struct_field" "(Pair{a: n, b: 3}).a" "5",
  truth (ints "int_logic" "n > 3 && n < 9" "") "#" "1",
  { ints "int_text" "\"{n} {n + 1} {n:x} {n:04}\"" "" with type := "string", other := "\"none\"", cond := "(#) == \"5 6 5 0005\"", want := "5 6 5 0005" },
  { ints "int_double" "n as double" "" with type := "double", other := "0.0", cond := "(#) == 5.0", want := "5" },
  { ints "int_struct" "Pair{a: n, b: n + 2}" "" with type := "Pair", other := "Pair{a: 0, b: 0}", print := "{r.a} {r.b}", cond := "(#).b == 7", want := "5 7" },
  { ints "int_option" "Option::Some(n + 1)" "" with type := "Option<int>", other := "Option::None", print := "{r.unwrap_or(0)}", cond := "opened(#) == 6", want := "6" },
  { ints "int_list" "both(n, n + 1)" "" with type := "int[]", other := "ys", print := "{joined(r)}", cond := "joined(#) == 506", want := "506" } ]

/-- 構造体、文字列、数を束縛する -/
def valueUses : List Use := [
  cells "struct_field" "c.last" "7", cells "struct_element" "c.cells[2]" "3", cells "struct_method" "c.total()" "10", cells "struct_change" "c.bump()" "5",
  cells "struct_address" "read_cell(&c)" "47", cells "struct_field_address" "read(&c.last)" "7", cells "struct_element_address" "read(&c.cells[1])" "2",
  { cells "struct_copy" "c" "" with type := "Cell", other := "Cell::make(0)", print := "{r.n}{r.cells[2]}{r.tag}{r.last}", cond := "(#).last == 7", want := "43t7" },
  { cells "struct_say" "c.say(5)" "" with type := "string", other := "\"none\"", cond := "(#) == \"t9\"", want := "t9" },
  { cells "struct_upcast" "(c as Say).say(6)" "" with type := "string", other := "\"none\"", cond := "(#) == \"t10\"", want := "t10" },
  texts "string" "s" "abcd", texts "string_concat" "s + \"!\"" "abcd!", texts "string_text" "\"<{s}>\"" "<abcd>", texts "string_upper" "s.toUpperCase()" "ABCD", texts "string_part" "s[1:3]" "bc",
  { texts "string_len" "s.len() as int" "" with type := "int", other := "0", cond := "(#) == 4", want := "4" },
  { texts "string_index" "s[2]" "" with type := "char", other := "'?'", cond := "(#) == 'c'", want := "c" },
  truth (texts "string_equal" "s == \"abcd\"" "") "#" "1",
  longs "long" "k" "5000000000", longs "long_shift" "k >> 1" "2500000000", longs "long_ternary" "(k > 7 ? k : 7 as long)" "5000000000", longs "long_generic" "same(k)" "5000000000", longs "long_element" "both(k, k + 1)[1]" "5000000001", longs "long_address" "*(&k)" "5000000000",
  { longs "long_size" "sizeof(k) as int" "" with type := "int", other := "0", cond := "(#) == 8", want := "8" },
  { ints "double_cast" "d as int" "2" with subject := "Box o = Box::Real(2.75);", pattern := "Box::Real(d)" },
  { ints "double_calc" "d * 2.0" "5.5" with subject := "Box o = Box::Real(2.75);", pattern := "Box::Real(d)", type := "double", other := "0.0" },
  { ints "short_calc" "k * 100000" "-700000" with subject := "Box o = Box::Small(-7 as short);", pattern := "Box::Small(k)" },
  { ints "short_cast" "(k as ushort) as int" "65529" with subject := "Box o = Box::Small(-7 as short);", pattern := "Box::Small(k)" },
  { ints "char_cast" "c as int" "97" with subject := "Box o = Box::Letter('a');", pattern := "Box::Letter(c)" },
  truth { ints "char_equal" "c == 'a'" "" with subject := "Box o = Box::Letter('a');", pattern := "Box::Letter(c)" } "#" "1",
  { ints "bool_ternary" "(b ? 3 : 4)" "3" with subject := "Box o = Box::Flag(true);", pattern := "Box::Flag(b)" },
  truth { ints "bool_not" "!b" "" with subject := "Box o = Box::Flag(false);", pattern := "Box::Flag(b)" } "#" "1" ]

def rowSubject : String := "Box::Arr([4, 5, 6])"
def listSubject : String := "Box::List(ys)"

/-- 固定長配列とスライスを束縛する（固定長配列の `map` の結果は、値の形のアームで型が合わなくなるので、使わない） -/
def arrayUses : List Use := [
  lists "array_part" rowSubject "a[1:3]" "506",
  { lists "array_element" rowSubject "a[1]" "5" with type := "int", other := "0", print := "{r}", cond := "(#) == 5" },
  { lists "array_len" rowSubject "a.len() as int" "3" with type := "int", other := "0", print := "{r}", cond := "(#) == 3" },
  { lists "array_pointer" rowSubject "read(a)" "4" with type := "int", other := "0", print := "{r}", cond := "(#) == 4" },
  { lists "array_address" rowSubject "read(&a[2])" "6" with type := "int", other := "0", print := "{r}", cond := "(#) == 6" },
  truth (lists "array_equal" rowSubject "a == row" "") "#" "1",
  lists "slice" listSubject "a" "70809", lists "slice_part" listSubject "a[1:3]" "809", lists "slice_map" listSubject "a.map((int x) => x + 1)" "80910",
  { lists "slice_element" listSubject "a[1]" "8" with type := "int", other := "0", print := "{r}", cond := "(#) == 8" },
  { lists "slice_len" listSubject "a.len() as int" "3" with type := "int", other := "0", print := "{r}", cond := "(#) == 3" },
  { lists "slice_argument" listSubject "joined(a)" "70809" with type := "int", other := "0", print := "{r}", cond := "(#) == 70809" },
  { lists "slice_address" listSubject "read(&a[2])" "9" with type := "int", other := "0", print := "{r}", cond := "(#) == 9" } ]

def ptrs (tag expr want after : String) : Use := { ints tag expr want with subject := "Box o = Box::Ptr(&v);", pattern := "Box::Ptr(p)", after := some ("v", after) }
def ats (tag expr want : String) (after : String × String) : Use := { ints tag expr want with subject := "Box o = Box::At(&z);", pattern := "Box::At(p)", after := some after }

/-- ポインタと関数ポインタを束縛する -/
def pointerUses : List Use := [
  ptrs "pointer" "*p" "42" "42", ptrs "pointer_calc" "*p + 1" "43" "42", ptrs "pointer_argument" "read(p)" "42" "42", ptrs "pointer_put" "put(p, 9)" "42" "9",
  ptrs "pointer_post" "(*p)++" "42" "43", ptrs "pointer_pre" "(++(*p))" "43" "43", ptrs "pointer_post_down" "(*p)--" "42" "41",
  ats "field" "p->last" "7" ("z.last", "7"), ats "field_method" "p->bump()" "5" ("z.n", "5"), ats "field_post" "p->n++" "4" ("z.n", "5"), ats "field_pre_down" "(--p->n)" "3" ("z.n", "3"),
  ats "field_element_post" "p->cells[1]++" "2" ("z.cells[1]", "3"), ats "field_put" "put(&p->n, 9)" "4" ("z.n", "9"), ats "field_element_put" "put(&p->cells[2], 9)" "3" ("z.cells[2]", "9"),
  { ints "call" "f(3)" "6" with subject := "Box o = Box::Fn(twice);", pattern := "Box::Fn(f)" }, { ints "call_calc" "f(3) + 1" "7" with subject := "Box o = Box::Fn(twice);", pattern := "Box::Fn(f)" },
  { ints "call_argument" "apply(f, 4)" "8" with subject := "Box o = Box::Fn(twice);", pattern := "Box::Fn(f)" } ]

def uses : List Use := intUses ++ valueUses ++ arrayUses ++ pointerUses

/-- 使い方を書く場所の1つ（結果を出力する文の並びを作る） -/
structure Place where
  tag : String
  body : Use → List String

def Use.show (u : Use) : String := "println(\"" ++ u.print ++ "\");"

def places : List Place := [
  { tag := "value", body := fun u => [s!"{u.type} r = match (o) \{ {u.pattern} => {u.expr}, _ => {u.other} };", u.show] },
  { tag := "stmt", body := fun u => [s!"{u.type} r = {u.other};", "match (o) {", s!"    {u.pattern} => r = {u.expr},", s!"    _ => r = {u.other}", "}", u.show] },
  { tag := "block", body := fun u => [s!"{u.type} r = {u.other};", "match (o) {", s!"    {u.pattern} => \{ r = {u.expr}; }", "    _ => { println(\"other\"); }", "}", u.show] },
  { tag := "guard_value", body := fun u => [s!"int r = match (o) \{ {u.pattern} if ({u.cond.replace "#" u.expr}) => 1, _ => 2 };", "println(\"{r}\");"] },
  { tag := "guard_stmt", body := fun u => ["match (o) {", s!"    {u.pattern} if ({u.cond.replace "#" u.expr}) => \{ println(\"1\"); }", "    _ => { println(\"2\"); }", "}"] } ]

def usedCase (p : Place) (u : Use) : ExecCase :=
  { name := s!"used_{p.tag}_{u.tag}"
    decls := decls ++ ["int opened(Option<int> o) { return o.unwrap_or(0); }"]
    body := ["int v = 42;", "Cell z = cell();", "int[3] row = [4, 5, 6];", "int[3] w = [30, 31, 32];", "int[] ys = [7, 8, 9];", "Option<int> q = Option::Some(8);", u.subject] ++ p.body u
      ++ (match u.after with | some (e, _) => ["println(\"{" ++ e ++ "}\");"] | none => [])
    expect := .exact (if p.tag.startsWith "guard" then "1" else u.want) s!"束縛した名前を使う式（`{u.expr}`）の結果" :: (match u.after with | some (e, a) => [.exact a s!"式を評価した後の `{e}`"] | none => []) }

def cases : List ExecCase := places.flatMap fun p => uses.map (usedCase p)

def batches (_ : Level) (_ : Nat) : List Batch := Gen.batched "used" 84 cases

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-FLOW-04", minCases := 435, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases
-- 一致しないアームの値は、正しい値と違う
#guard uses.all fun u => u.want != "0" && u.want != "none"

end CmVerify.Items.Cm.Flow04Uses
