import CmVerify.Items.Nat.Panic01.Places

/-!
# NAT-PANIC-01 の、`--sanitize=undefined` を付けたプログラムの検査

- `null_`: nullポインタを通した読み書き（先に、有効なポインタで同じ関数を動かして、値を確かめる）
- `zero_`: 整数の型ごとの `/` と `%`、複合代入
- `checked_`: ほかの原因の止まり方が、オプションを付けても変わらない
- `guard_`: 検査の対象になる式があっても、評価されないか、値が正しければ、止まらない

文書は、「生ポインタ（`T*`）経由の読み書きでポインタがnullの場合」を検出すると定めている。
ポインタの計算だけをする式（`&p->x`）が検出の対象かどうかは、定めていないので、調べない。
-/

namespace CmVerify.Items.Nat.Panic01

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Stop (Act Cause)

def undefinedFlag : List String := ["--sanitize=undefined"]

/-- nullポインタを通す式の形 -/
structure Form where
  tag : String
  decls : List String := []
  /-- 式を書く関数の仮引数 -/
  param : String
  body : List String
  /-- 有効な値の宣言 -/
  init : List String
  /-- 有効なポインタになる実引数 -/
  valid : String := "&a"
  /-- nullポインタになる実引数 -/
  bad : String
  /-- 有効なポインタで動かしたときの行 -/
  lines : List String
  deriving Inhabited

def Form.case (f : Form) : ExecCase :=
  let name := s!"null_{f.tag}"
  forked name [] (f.decls ++ [fnOf s!"void {name}({f.param})" f.body]) (f.init ++ [s!"{name}({f.valid});", "print(\"tail \");", s!"{name}({f.bad});", "println(\"after\");"])
    (outs (f.lines.map (· ++ "\n")) ++ [.out "tail ", .stop .checkedNull, .out "after\n"])

/-- 書き込みの直後に出す行（書き込みが見つからず、後の読み出しで止まったときに、違いが出る） -/
def wrote : String := "println(\"wrote\");"

/-- 型ごとの値（型、値の式、別の値の式、それぞれの表記） -/
def cells : List (String × String × String × String × String) := [
  ("tiny", "-5 as tiny", "6 as tiny", "-5", "6"), ("utiny", "250 as utiny", "7 as utiny", "250", "7"), ("short", "-300 as short", "301 as short", "-300", "301"), ("ushort", "60000 as ushort", "9 as ushort", "60000", "9"),
  ("int", "-70000", "70001", "-70000", "70001"), ("uint", "4000000000 as uint", "11 as uint", "4000000000", "11"), ("long", "-5000000000 as long", "5000000001 as long", "-5000000000", "5000000001"),
  ("ulong", "9000000000000000000 as ulong", "13 as ulong", "9000000000000000000", "13"), ("isize", "-77 as isize", "78 as isize", "-77", "78"), ("usize", "79 as usize", "80 as usize", "79", "80"),
  ("bool", "true", "false", "true", "false"), ("char", "'q'", "'r'", "q", "r"), ("float", "1.5 as float", "-0.25 as float", "1.5", "-0.25"), ("double", "2.25", "-8.5", "2.25", "-8.5"), ("string", "\"text\"", "\"other\"", "text", "other") ]

/-- 型ごとの、読み出しと書き込み -/
def cellForms : List Form := cells.flatMap fun (ty, e, e2, s, s2) => [
  { tag := s!"read_{ty}", param := s!"{ty}* p", body := [s!"{ty} v = *p;", "println(\"v {v}\");"], init := [s!"{ty} a = {e};"], bad := s!"null as {ty}*", lines := [s!"v {s}"] },
  { tag := s!"write_{ty}", param := s!"{ty}* p", body := [s!"*p = {e2};", wrote, "println(\"w {*p}\");"], init := [s!"{ty} a = {e};"], bad := s!"null as {ty}*", lines := ["wrote", s!"w {s2}"] } ]

def pointDecls : List String := ["struct Point { int x; long y; }", fnOf "impl Point" ["int show() { return self.x; }", "int bump(int d) {", "    self.x = self.x + d;", "    return self.x;", "}"]]
def nodeDecl : String := "struct Node { int value; Node* next; int[3] cells; string name; }"
def holderDecl : String := "struct Holder { Point* p; int k; }"
def pointInit : List String := ["Point a = Point{x: 21, y: 22 as long};"]
def nodeInit : List String := ["Node last = Node{value: 5, next: null as Node*, cells: [7, 8, 9], name: \"last\"};", "Node a = Node{value: 4, next: &last, cells: [1, 2, 3], name: \"head\"};"]
def rowInit : List String := ["int[3] a = [31, 32, 33];"]
def pairInit : List String := ["Point[2] a = [Point{x: 1, y: 2 as long}, Point{x: 3, y: 4 as long}];"]
def sliceInit : List String := ["int[] a = [41, 42, 43];"]

/-- ポインタの使い方 -/
def shapes : List Form := [
  { tag := "field", decls := pointDecls, param := "Point* p", body := ["println(\"y {p->y}\");"], init := pointInit, bad := "null as Point*", lines := ["y 22"] },
  { tag := "star_field", decls := pointDecls, param := "Point* p", body := ["println(\"x {(*p).x}\");"], init := pointInit, bad := "null as Point*", lines := ["x 21"] },
  { tag := "copy", decls := pointDecls, param := "Point* p", body := ["Point q = *p;", "println(\"q {q.x} {q.y}\");"], init := pointInit, bad := "null as Point*", lines := ["q 21 22"] },
  { tag := "method", decls := pointDecls, param := "Point* p", body := ["println(\"show {p->show()}\");"], init := pointInit, bad := "null as Point*", lines := ["show 21"] },
  { tag := "index", param := "int* p", body := ["int k = 2;", "println(\"e {p[k]}\");"], init := rowInit, valid := "&a[0]", bad := "null as int*", lines := ["e 33"] },
  { tag := "index_field", decls := pointDecls, param := "Point* p", body := ["println(\"x {p[1].x}\");"], init := pairInit, valid := "&a[0]", bad := "null as Point*", lines := ["x 3"] },
  { tag := "cells", decls := [nodeDecl], param := "Node* p", body := ["int k = 1;", "println(\"c {p->cells[k]}\");"], init := nodeInit, bad := "null as Node*", lines := ["c 2"] },
  { tag := "name", decls := [nodeDecl], param := "Node* p", body := ["println(\"n {p->name} {p->name.len()}\");"], init := nodeInit, bad := "null as Node*", lines := ["n head 4"] },
  { tag := "next", decls := [nodeDecl], param := "Node* p", body := ["println(\"next {p->next->value}\");"], init := nodeInit, bad := "&last", lines := ["next 5"] },
  { tag := "walk", decls := [nodeDecl], param := "Node* p", body := ["Node* q = p;", "for (int i = 0; i < 2; i++) {", "    println(\"at {q->value}\");", "    q = q->next;", "}"], init := nodeInit, bad := "null as Node*", lines := ["at 4", "at 5"] },
  { tag := "pointer_pointer", param := "int** p", body := ["println(\"v {**p}\");"], init := ["int n = 51;", "int* a = &n;", "int* none = null as int*;"], bad := "&none", lines := ["v 51"] },
  { tag := "pointer_array", param := "int k", body := ["int n = 52;", "int*[2] ps = [&n, null as int*];", "println(\"v {*ps[k]}\");"], init := [], valid := "0", bad := "1", lines := ["v 52"] },
  { tag := "holder", decls := pointDecls ++ [holderDecl], param := "Holder h", body := ["println(\"x {h.p->x}\");"], init := pointInit, valid := "Holder{p: &a, k: 1}", bad := "Holder{p: null as Point*, k: 1}", lines := ["x 21"] },
  { tag := "generic", decls := ["<T> T load(T* p) { return *p; }"], param := "long* p", body := ["println(\"v {load(p)}\");"], init := ["long a = 53 as long;"], bad := "null as long*", lines := ["v 53"] },
  { tag := "call_result", decls := ["int kept = 54;", "int* find_cell(int k) { return k == 0 ? null as int* : &kept; }"], param := "int k", body := ["println(\"v {*find_cell(k)}\");"], init := [], valid := "1", bad := "0", lines := ["v 54"] },
  { tag := "slice", param := "int[]* p", body := ["println(\"n {(*p).len()} {(*p)[1]}\");"], init := sliceInit, bad := "null as int[]*", lines := ["n 3 42"] },
  { tag := "for_in", param := "int[]* p", body := ["for (int x in *p) {", "    println(\"x {x}\");", "}"], init := sliceInit, bad := "null as int[]*", lines := ["x 41", "x 42", "x 43"] },
  { tag := "array", param := "int[3]* p", body := ["println(\"e {(*p)[1]}\");"], init := rowInit, bad := "null as int[3]*", lines := ["e 32"] },
  { tag := "union", decls := ["typedef Num = int | string;"], param := "Num* p", body := ["int v = *p as int;", "println(\"u {v}\");"], init := ["Num a = 55 as Num;"], bad := "null as Num*", lines := ["u 55"] },
  { tag := "option", param := "Option<int>* p", body := ["int v = (*p).unwrap();", "println(\"o {v}\");"], init := ["Option<int> a = Option::Some(56);"], bad := "null as Option<int>*", lines := ["o 56"] },
  { tag := "condition", param := "int* p", body := ["if (*p > 0) {", "    println(\"plus\");", "} else {", "    println(\"minus\");", "}"], init := ["int a = -1;"], bad := "null as int*", lines := ["minus"] },
  { tag := "match", param := "int* p", body := ["int v = match (*p) { 1 => 10, _ => 20 };", "println(\"m {v}\");"], init := ["int a = 1;"], bad := "null as int*", lines := ["m 10"] },
  { tag := "argument", decls := ["int twice(int v) { return v * 2; }"], param := "int* p", body := ["println(\"t {twice(*p)}\");"], init := ["int a = 57;"], bad := "null as int*", lines := ["t 114"] },
  { tag := "literal", decls := pointDecls, param := "int* p", body := ["Point q = Point{x: *p, y: 1 as long};", "int[] xs = [*p, 2];", "println(\"l {q.x} {xs[0]}\");"], init := ["int a = 58;"], bad := "null as int*", lines := ["l 58 58"] },
  { tag := "store_add", param := "int* p", body := ["*p += 5;", wrote, "println(\"w {*p}\");"], init := ["int a = 60;"], bad := "null as int*", lines := ["wrote", "w 65"] },
  { tag := "store_increment", param := "int* p", body := ["(*p)++;", wrote, "println(\"w {*p}\");"], init := ["int a = 60;"], bad := "null as int*", lines := ["wrote", "w 61"] },
  { tag := "store_field", decls := pointDecls, param := "Point* p", body := ["p->y = 70 as long;", wrote, "println(\"w {p->x} {p->y}\");"], init := pointInit, bad := "null as Point*", lines := ["wrote", "w 21 70"] },
  { tag := "store_field_add", decls := pointDecls, param := "Point* p", body := ["p->x += 7;", wrote, "println(\"w {p->x} {p->y}\");"], init := pointInit, bad := "null as Point*", lines := ["wrote", "w 28 22"] },
  { tag := "store_cells", decls := [nodeDecl], param := "Node* p", body := ["int k = 2;", "p->cells[k] = 71;", wrote, "println(\"w {p->cells[1]} {p->cells[2]}\");"], init := nodeInit, bad := "null as Node*", lines := ["wrote", "w 2 71"] },
  { tag := "store_struct", decls := pointDecls, param := "Point* p", body := ["Point q = Point{x: 72, y: 73 as long};", "*p = q;", wrote, "println(\"w {p->x} {p->y}\");"], init := pointInit, bad := "null as Point*", lines := ["wrote", "w 72 73"] },
  { tag := "store_index_add", param := "int* p", body := ["int k = 1;", "p[k] += 4;", wrote, "println(\"w {p[0]} {p[1]}\");"], init := rowInit, valid := "&a[0]", bad := "null as int*", lines := ["wrote", "w 31 36"] },
  { tag := "store_method", decls := pointDecls, param := "Point* p", body := ["println(\"w {p->bump(3)}\");"], init := pointInit, bad := "null as Point*", lines := ["w 24"] },
  { tag := "store_push", param := "int[]* p", body := ["(*p).push(44);", wrote, "println(\"w {(*p).len()}\");"], init := sliceInit, bad := "null as int[]*", lines := ["wrote", "w 4"] },
  { tag := "store_array", param := "int[3]* p", body := ["(*p)[1] = 74;", wrote, "println(\"w {(*p)[1]} {(*p)[2]}\");"], init := rowInit, bad := "null as int[3]*", lines := ["wrote", "w 74 33"] } ]

/-- 書き込み先のポインタが、添字の式や、フィールドと別のポインタの中にある形と、別のポインタの中のポインタに添字を付ける形 -/
def missed : List Form := [
  { tag := "index_store", param := "int* p", body := ["int k = 1;", "p[k] = 75;", wrote, "println(\"w {p[0]} {p[1]}\");"], init := rowInit, valid := "&a[0]", bad := "null as int*", lines := ["wrote", "w 31 75"] },
  { tag := "next_store", decls := [nodeDecl], param := "Node* p", body := ["p->next->value = 76;", wrote, "println(\"w {p->next->value}\");"], init := nodeInit, bad := "&last", lines := ["wrote", "w 76"] },
  { tag := "pointer_pointer_store", param := "int** p", body := ["**p = 77;", wrote, "println(\"w {**p}\");"], init := ["int n = 51;", "int* a = &n;", "int* none = null as int*;"], bad := "&none", lines := ["wrote", "w 77"] },
  { tag := "pointer_pointer_index", param := "int** p", body := ["println(\"v {(*p)[1]}\");"], init := ["int[2] n = [51, 52];", "int* a = &n[0];", "int* none = null as int*;"], bad := "&none", lines := ["v 52"] } ]

def nullCases : List ExecCase := (cellForms ++ shapes ++ missed).map (·.case)

/-- 整数の型ごとの、除算、剰余、複合代入 -/
def zeroCases : List ExecCase :=
  ["tiny", "utiny", "short", "ushort", "int", "uint", "long", "ulong", "isize", "usize"].flatMap fun ty =>
    [("div", s!"{ty} r = v / d;", "14", Cause.checkedDiv), ("mod", s!"{ty} r = v % d;", "2", Cause.checkedMod), ("div_assign", s!"{ty} r = v;\n    r /= d;", "14", Cause.checkedDiv), ("mod_assign", s!"{ty} r = v;\n    r %= d;", "2", Cause.checkedMod)].map fun (tag, stmt, value, cause) =>
      let name := s!"zero_{tag}_{ty}"
      forked name [] [fnOf s!"void {name}({ty} v, {ty} d)" [stmt, "println(\"r {r}\");"]]
        [s!"{ty} v = 100 as {ty};", s!"{ty} d = 7 as {ty};", s!"{ty} z = 0 as {ty};", s!"{name}(v, d);", "print(\"tail \");", s!"{name}(v, z);", "println(\"after\");"]
        [.out s!"r {value}\n", .out "tail ", .stop cause, .out "after\n"]

/-- オプションを付けたときの原因 -/
def Kind.sanitized (k : Kind) : Kind := { k with cause := if k.tag == "div" then .checkedDiv else if k.tag == "mod" then .checkedMod else k.cause }

/-- nullポインタを読む式 -/
def nullKinds : List Kind := [
  { tag := "null", decls := ["int kept = 91;", "int* cell_of(int k) { return k == 0 ? null as int* : &kept; }"], expr := fun k => s!"(*cell_of({k}))", value := fun _ => 91, cause := .checkedNull },
  { tag := "null_field", decls := ["struct Cell { int a; int b; }", "Cell shared = Cell{a: 92, b: 93};", "Cell* cell_at(int k) { return k == 0 ? null as Cell* : &shared; }"], expr := fun k => s!"cell_at({k})->b", value := fun _ => 93, cause := .checkedNull } ]

def checkedKinds : List Kind := kinds.map (·.sanitized) ++ nullKinds
def checkedCases (ks : List Kind) : List ExecCase := ks.map fun k => k.child s!"checked_{k.tag}"

/-- 終了コードの値の検査 -/
def checkedCodes : List ExecCase := (checkedKinds.filter fun k => ["div", "mod", "null"].contains k.tag).map fun k => k.case s!"code_checked_{k.tag}" true

/-- 止まらないプログラム -/
def guardCases : List ExecCase :=
  let one (tag : String) (decls body lines : List String) : ExecCase := script s!"guard_{tag}" [] decls body (outs (lines.map (· ++ "\n")))
  [ one "null" ["void guard_null(int* p) {\n    if (p != null && *p > 0) {\n        println(\"plus {*p}\");\n    } else {\n        println(\"skip\");\n    }\n    if (p == null || *p > 0) {\n        println(\"yes\");\n    }\n}"] ["int a = 3;", "guard_null(&a);", "guard_null(null as int*);"] ["plus 3", "yes", "skip", "yes"],
    one "null_value" [] ["int* p = null as int*;", "int* q = p;", "println(\"{p == q} {q == null}\");", "int a = 4;", "q = &a;", "println(\"{p == q} {*q}\");"] ["true true", "false 4"],
    one "zero" ["int guard_zero(int v, int d) { return d == 0 ? -1 : v / d + v % d; }"] ["println(\"{guard_zero(17, 5)} {guard_zero(17, 0)}\");", "int t = 0;", "for (int i = -2; i < 3; i++) {", "    if (i != 0) {", "        t += 100 / i;", "    }", "}", "println(\"{t}\");"] ["5 -1", "0"],
    one "negative" [] ["int m = -1;", "println(\"{7 / m} {7 % m} {0 / m} {0 % m}\");"] ["-7 0 0 0"],
    one "float" ["bool same(double a, double b) { return a == b; }"] ["double z = 0.0;", "double v = 3.0 / z;", "double w = z / z;", "println(\"{v > 1.0} {v == v} {w == w} {same(v, v)}\");"] ["true true false true"],
    one "loop" ["struct Item { int v; Item* next; }", "int total(Item* head) {\n    int t = 0;\n    Item* p = head;\n    while (p != null) {\n        t += p->v;\n        p = p->next;\n    }\n    return t;\n}"] ["Item c = Item{v: 3, next: null as Item*};", "Item b = Item{v: 20, next: &c};", "Item a = Item{v: 100, next: &b};", "println(\"{total(&a)} {total(&c)} {total(null as Item*)}\");"] ["123 3 0"] ]

#guard (shapes ++ missed ++ cellForms).map (·.tag) |> fun ts => (dedup ts).length == ts.length
#guard guardCases.all fun c => c.ending == .normal

end CmVerify.Items.Nat.Panic01
