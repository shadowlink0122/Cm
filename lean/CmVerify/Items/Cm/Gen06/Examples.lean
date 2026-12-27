import CmVerify.Gen.Generic.Build

/-!
# CM-GEN-06 の、文書の例をそのまま動かす検査

`docs/tutorials/ja/advanced/with-keyword.md` と `docs/architecture/codegen/interfaces/derive-with.md` の例の宣言と文を使い、書かれている結果を出力する。
例の `println` の文面（`Equal pairs!` など）は、そのまま使う。
-/

namespace CmVerify.Items.Cm.Gen06

open CmVerify.Gen
open CmVerify.Gen.Generic

def exampleCases : List ExecCase := [
  written "example_eq" ["#[derive(Eq)]\nstruct Point_eq { int x; int y; }"]
    ["Point_eq a;", "a.x = 1;", "a.y = 2;", "Point_eq b;", "b.x = 1;", "b.y = 2;", "bool same = (a == b);", "bool different = (a != b);", say "{same} {different}"] ["true false"],
  written "example_bag" ["const int N = 3;", "#[derive(Eq)]\nstruct Bag { int[] items; int[N] fixed; }"]
    ["Bag a;", "a.items = [1, 2, 3];", "a.fixed = [7, 8, 9];", "Bag b;", "b.items = [1, 2, 3];", "b.fixed = [7, 8, 9];", say "{a == b}", "b.items.push(4);", say "{a == b}"] ["true", "false"],
  written "example_ord" ["#[derive(Ord)]\nstruct Person { int age; string name; }"]
    ["Person a = {age: 30, name: \"b\"};", "Person b = {age: 30, name: \"a\"};", "Person c = {age: 29, name: \"z\"};", say "{a < b} {b < a} {c < b} {a > b} {a <= b} {a >= b}"] ["false true true true false true"],
  written "example_clone" ["#[derive(Clone)]\nstruct Shape { int center_x; int center_y; int radius; }"]
    ["Shape s1;", "s1.radius = 10;", "Shape s2 = s1.clone();", "s2.radius = 30;", say "{s1.radius} {s2.radius} {s2.center_x} {s2.center_y}"] ["10 30 0 0"],
  written "example_text" ["#[derive(Debug, Display)]\nstruct User { int id; string name; }"]
    ["User u;", "u.id = 7;", "u.name = \"cm\";", "println(u.debug());", "println(u.toString());"] ["User { id: 7, name: cm }", "(7, cm)"],
  written "example_many" ["#[derive(Eq, Ord, Clone)]\nstruct Point_many { int x; int y; }", "#[derive(Eq)]\n#[derive(Clone, Hash)]\nstruct Entry { int key; int value; }", "#[derive(Ord)]\nstruct Item with Eq { int priority; }"]
    ["Point_many p = {x: 1, y: 2};", "Point_many q = p.clone();", "q.y = 3;", "Entry e = {key: 1, value: 2};", "Entry f = e.clone();", "Item i = {priority: 1};", "Item j = {priority: 2};",
      say "{p == q} {p < q} {e == f} {e.hash() == f.hash()} {i == j} {i < j}"] ["false true true true false true"],
  written "example_pair" ["#[derive(Eq)]\nstruct Pair<T, U> { T first; U second; }"]
    ["Pair<int, string> p1;", "p1.first = 1;", "p1.second = \"one\";", "Pair<int, string> p2;", "p2.first = 1;", "p2.second = \"one\";", "if (p1 == p2) { println(\"Equal pairs!\"); }", "p2.second = \"two\";", "if (p1 == p2) { println(\"Equal pairs!\"); } else { println(\"Different pairs!\"); }"]
    ["Equal pairs!", "Different pairs!"],
  written "example_box" ["typedef IU = int | string;", "#[derive(Eq)]\nstruct Box<T> { T v; }"]
    ["Box<IU> a = { v: 1 };", "Box<IU> b = { v: 1 };", "Box<IU> s = { v: \"x\" };", say "{a == b}", say "{a == s}", "Box<int[]> p = { v: [1, 2, 3] };", "Box<int[]> q = { v: [1, 2, 3] };", say "{p == q}"] ["true", "false", "true"],
  written "example_codegen" ["struct Core with Debug { int v; }", "struct Spot with Eq, Ord, Debug { int x; int y; }", "struct Wrap with Debug { Core core; int tag; }"]
    ["Spot a = Spot{x: 1, y: 2};", "Spot b = Spot{x: 1, y: 3};", "if (a == b) { println(\"eq\"); } else { println(\"ne\"); }", "if (a < b) { println(\"lt\"); }", "Wrap w = Wrap{core: Core{v: 9}, tag: 4};", say "{w.debug()}"]
    ["ne", "lt", "Wrap { core: Core { v: 9 }, tag: 4 }"] ]

end CmVerify.Items.Cm.Gen06
