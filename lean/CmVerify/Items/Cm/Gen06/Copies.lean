import CmVerify.Gen.Generic.Build
import CmVerify.Gen.Generic.Keep

/-!
# CM-GEN-06 の、`Clone` の検査

`clone()` の結果の全てのフィールドが元と等しく、複製した後の書き換えが、もう片方へ及ばないことを確かめる。

- `clone_`、`clone_generic_`: `struct Copy_<型> { tiny a; <型> f; long b; }` と、ジェネリック構造体（`struct CopyBox<T>`）の特殊化
- `clone_rows_`: スライスのフィールドだけの構造体（要素の書き換え、追加、取り出し）
- `clone_mixed_`、`clone_named`、`clone_alias_slice`、`clone_generic_slice`、`clone_generic_named`、`clone_nested_slice`: スライスとほかのフィールドを混ぜた構造体や、要素数を名前付き定数で書いた配列など、今の `cm` で失敗する形
- `clone_two_rows`、`clone_empty_rows`: スライスのフィールドが2つの構造体と、空のスライス

壊れたときの値が実行のたびに変わる検査は、値でなく、期待する値と同じかどうかを出力する。
-/

namespace CmVerify.Items.Cm.Gen06

open CmVerify.Gen
open CmVerify.Gen.Generic

/-- 検査に使う型（スライスと、スライスを含む構造体と、関数ポインタを除く） -/
def copyKinds : List Kind := kinds.filter fun k => !isSlice k && k.tag != "slc"

/-- 全体の複製と、両側の書き換えの独立（`ty` は構造体の型、`decl` はその宣言。フィールド `f` は、変数へ写してから読む） -/
def copyCase (name ty decl : String) (k : Kind) : ExecCase :=
  let (m, n) := k.picks
  let row := fun (x : String) => "{ " ++ s!"{k.ty} v = {x}.f; " ++ say (hole s!"{x}.a" ++ " " ++ k.view "v" ++ " " ++ hole s!"{x}.b") ++ " }"
  let shown := fun (a : Int) (v : Nat) (b : Int) => s!"{a} {k.shown v} {b}"
  written name (k.decls ++ [decl])
    [ s!"{ty} s;", "s.a = -3 as tiny;", s!"s.f = {k.run m};", "s.b = 5000000001;",
      s!"{ty} c = s.clone();", row "c",
      "c.a = 4 as tiny;", s!"c.f = {k.run n};", "c.b = 6;", row "c", row "s",
      s!"{ty} d = s.clone();", "s.a = 5 as tiny;", s!"s.f = {k.run n};", "s.b = 7;", row "d", row "s" ]
    [shown (-3) m 5000000001, shown 4 n 6, shown (-3) m 5000000001, shown (-3) m 5000000001, shown 5 n 7]

def plainCopy (k : Kind) : ExecCase :=
  copyCase s!"clone_{k.tag}" s!"Copy_{k.tag}" s!"#[derive(Clone)]\nstruct Copy_{k.tag} \{ tiny a; {k.ty} f; long b; }" k

def genericCopy (k : Kind) : ExecCase :=
  copyCase s!"clone_generic_{k.tag}" (applied "CopyBox" [plain k]) "#[derive(Clone)]\nstruct CopyBox<T> { tiny a; T f; long b; }" k

/-! ## スライスのフィールド -/

/-- スライスの要素の型 -/
def elements : List Kind := [int, tiny, long, bool, char, double, text, tone, record "li" [long, int], record "txt" [text, int, text], shape, either, box "box_int" int]

/-- スライスのフィールドだけの構造体（要素の番号は、4つの違う値にする） -/
def rowsCase (e : Kind) : ExecCase :=
  let ty := s!"Rows_{e.tag}"
  let all := fun (x : String) (n : Nat) => [say (hole s!"{x}.f.len()"), s!"for (int i = 0; i < {n}; i++) \{ {e.ty} v = {x}.f[i]; {say (e.view "v")} }"]
  let shown := fun (ns : List Nat) => toString ns.length :: ns.map e.shown
  let v := fun (n : Nat) => kept e n
  written s!"clone_rows_{e.tag}" (e.uses ++ [keepDecl e, s!"#[derive(Clone)]\nstruct {ty} \{ {e.ty}[] f; }"])
    ([s!"{ty} s;", s!"s.f = [{v 0}, {v 1}];", s!"{ty} c = s.clone();"] ++ all "c" 2 ++
      [s!"c.f[0] = {v 2};", s!"c.f.push({v 3});"] ++ all "c" 3 ++ all "s" 2 ++
      [s!"s.f[1] = {v 3};", "s.f.pop();", s!"s.f.push({v 2});", s!"s.f.push({v 0});"] ++ all "s" 3 ++ all "c" 3)
    (shown [0, 1] ++ shown [2, 1, 3] ++ shown [0, 1] ++ shown [0, 2, 0] ++ shown [2, 1, 3])

/-- 値を期待するものと比べて、`true` か `false` を出力する（`parts` は、条件の式） -/
def agree (parts : List String) : String × String := (say (" ".intercalate (parts.map hole)), " ".intercalate (parts.map fun _ => "true"))

/-- スライスのフィールドを持つ、そのほかの形 -/
def sliceCases : List ExecCase :=
  let made := fun (name : String) (decls : List String) (ls : List (String × Option String)) => written name decls (ls.map (·.1)) (ls.filterMap (·.2))
  let run := fun (s : String) => (s, (none : Option String))
  let show_ := fun (ps : List String) => let (a, b) := agree ps; (a, some b)
  [ made "clone_mixed_before" ["#[derive(Clone)]\nstruct Mixed { int id; long key; int[] xs; }"]
      [run "Mixed s = {id: 7, key: 5000000001, xs: [1, 2, 3]};", run "Mixed c = s.clone();", show_ ["c.id == 7", "c.key == 5000000001", "c.xs.len() == 3", "c.xs[0] == 1", "c.xs[2] == 3"]],
    made "clone_mixed_after" ["#[derive(Clone)]\nstruct Mixed { string[] xs; string name; double r; }"]
      [run "Mixed s = {xs: [\"a\", \"b\"], name: \"n\", r: 2.5};", run "Mixed c = s.clone();", show_ ["c.xs.len() == 2", "c.r == 2.5"]],
    made "clone_two_rows" ["#[derive(Clone)]\nstruct Two { int[] xs; string[] ys; }"]
      [run "Two s = {xs: [1, 2], ys: [\"a\", \"b\", \"c\"]};", run "Two c = s.clone();", run "c.xs[1] = 9;", run "c.ys[2] = \"z\";", run "c.ys.push(\"w\");", run "s.xs.push(5);",
        (say "{c.xs.len()} {c.xs[0]} {c.xs[1]} {c.ys.len()} {c.ys[0]} {c.ys[2]} {c.ys[3]}", some "2 1 9 4 a z w"), (say "{s.xs.len()} {s.xs[1]} {s.xs[2]} {s.ys.len()} {s.ys[2]}", some "3 2 5 3 c")],
    made "clone_empty_rows" ["#[derive(Clone)]\nstruct Rows { int[] xs; }"]
      [run "Rows s;", run "Rows c = s.clone();", run "c.xs.push(4);", run "s.xs.push(5);", run "s.xs.push(6);", (say "{c.xs.len()} {c.xs[0]} {s.xs.len()} {s.xs[0]} {s.xs[1]}", some "1 4 2 5 6")],
    made "clone_named" ["const int LENGTH = 3;", "#[derive(Clone)]\nstruct Named { int[LENGTH] f; }"]
      [run "Named s = {f: [1, 2, 3]};", run "Named c = s.clone();", show_ ["c.f[0] == 1", "c.f[1] == 2", "c.f[2] == 3"]],
    made "clone_alias_slice" ["typedef Ints = int[];", "#[derive(Clone)]\nstruct Alias { Ints f; }"]
      [run "Alias s = {f: [1, 2, 3]};", run "Alias c = s.clone();", run "c.f[0] = 9;", (say "{c.f[0]} {s.f[0]} {s.f[2]}", some "9 1 3")],
    made "clone_generic_slice" ["#[derive(Clone)]\nstruct Box<T> { T f; }"]
      [run "Box<int[]> s = {f: [1, 2, 3]};", run "Box<int[]> c = s.clone();", run "c.f[0] = 9;", (say "{c.f[0]} {s.f[0]} {s.f[2]}", some "9 1 3")],
    made "clone_generic_rows" ["#[derive(Clone)]\nstruct Box<T> { T[] f; }"]
      [run "Box<int> s = {f: [1, 2, 3]};", run "Box<int> c = s.clone();", run "c.f[0] = 9;", run "c.f.push(8);", (say "{c.f[0]} {c.f.len()} {s.f[0]} {s.f[2]} {s.f.len()}", some "9 4 1 3 3")],
    made "clone_generic_named" ["const int LENGTH = 3;", "#[derive(Clone)]\nstruct Box<T> { T f; }"]
      [run "Box<int[LENGTH]> s = {f: [1, 2, 3]};", run "Box<int[LENGTH]> c = s.clone();", run "c.f[0] = 9;", (say "{c.f[0]} {s.f[0]} {s.f[2]}", some "9 1 3")],
    made "clone_nested_slice" ["#[derive(Clone)]\nstruct Inside { int[] f; }", "#[derive(Clone)]\nstruct Outside { int n; Inside i; }"]
      [run "Outside s = {n: 4, i: Inside{f: [1, 2, 3]}};", run "Outside c = s.clone();", run "c.i.f[0] = 9;", (say "{c.n} {c.i.f[0]} {s.i.f[0]} {s.i.f[2]}", some "4 9 1 3")] ]

/-- `Clone` の検査の全て -/
def copyCases : List ExecCase := copyKinds.map plainCopy ++ copyKinds.map genericCopy ++ elements.map rowsCase ++ sliceCases

end CmVerify.Items.Cm.Gen06
