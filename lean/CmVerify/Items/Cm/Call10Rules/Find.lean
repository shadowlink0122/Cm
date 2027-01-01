import CmVerify.Items.Cm.Call10Rules.Base

/-!
# CM-CALL-10: 名前だけの `import` が、どのファイルを取り込むかの検査

- `find_file_`、`find_folder_` — `import foo::bar;` が、`foo/bar.cm` か `foo/bar/mod.cm` を取り込む
- `find_both_`、`find_deep_`、`find_entry_` — 候補のファイルが2つ以上あるときに、文書の順で選ぶ
- `find_near_` — 取り込む側のフォルダから `CM_MODULE_PATH` のフォルダまで、文書の順に探す
- `find_once_` — 1つのファイルを、相対パスと名前の両方で取り込んでも、モジュールは1つである
- `reject_find_`、`accept_find_` — 無いファイルの取り込みは、コンパイルエラーになる
-/

namespace CmVerify.Items.Cm.Call10Rules

open CmVerify.Gen

def one : String := gives "one" 1
def two : String := gives "two" 2
/-- 自分の場所を返す関数 -/
def which (n : Int) : List String := [gives "which" n]

/-- `cm.toml` を置いたフォルダが、プロジェクトのルートになる -/
def toml : String × String := ("cm.toml", "[package]\nname = \"probe\"\n")

/-- 取り込みの書き方ごとの検査（`path` を取り込んで、関数 `f` を呼ぶ） -/
def each (name path f : String) (files : List (String × List String)) (n : Int) : List Probe :=
  (styles path [f]).map fun (tag, imp, pre) => { name := s!"{name}_{tag}", files, imports := [imp], body := [say ("{" ++ pre ++ f ++ "()}")], expect := [s!"{n}"] }

/-- `decl` を取り込む検査（`files` は、`decl` の中のファイル） -/
def entry (name : String) (n : Int) (files : List (String × List String)) : List Probe :=
  [("path", "./decl"), ("name", "decl")].map fun (tag, imp) => { name := s!"find_entry_{name}_{tag}", files := files.map fun (p, ls) => ("decl/" ++ p, ls), imports := [imp], body := [say "{decl::which()}"], expect := [s!"{n}"] }

/-- `k` 行のコメントの後に `module` の行がある、`decl` の入口の候補 -/
def lateEntry (k : Nat) : String × List String := ("main_part", (List.range k).map (s!"// {· + 1}行目") ++ ["module decl;"] ++ which 1)

/-- `pick.cm` を探すフォルダ（文書の順。プロジェクトのルートは `cm.toml` のある `home` で、`home/work` で `cm` を動かす） -/
def nearPlaces : List (String × String) := [("own", ""), ("root", "home/"), ("work", "home/work/"), ("std_path", "stdp/"), ("libs", "home/libs/"), ("module_path", "extra/"), ("module_path_second", "later/")]

/-- `places` のフォルダに置いた `pick.cm` のうち、最初のものを取り込む検査 -/
def near (places : List (String × String)) : Probe :=
  { name := "find_near_" ++ (places.headD default).1, files := (places.zipIdx 1).map fun ((_, p), k) => (p ++ "pick", which k), others := [("home/" ++ toml.1, toml.2)], start := some "home/work"
    env := [("CM_STD_PATH", "../../stdp"), ("CM_MODULE_PATH", "../../extra:../../later")], imports := ["pick::{which}"], body := [say "{which()}"], expect := ["1"] }

/-- 呼んだ回数を返すモジュール -/
def counter : List String := ["int calls = 0;", "export int bump() { calls = calls + 1; return calls; }"]

/-- `foo/count.cm` を、2通りの書き方で取り込む検査 -/
def once (name : String) (first second : String × String) : Probe :=
  { name := s!"find_once_{name}", files := [("foo/count", counter)], others := [toml], start := some ".", imports := [first.1, second.1]
    body := [s!"int a = {first.2}bump();", s!"int b = {second.2}bump();", s!"int c = {first.2}bump();", say "{a} {b} {c}"], expect := ["1 2 3"] }

/-- 拒否される取り込みと、同じファイルを正しく取り込むプログラムの対 -/
def missing (name bad good call : String) (files : List (String × List String)) (n : Int) : List Probe := [
  { name := s!"reject_find_{name}", files, imports := [bad], body := [say "1"], ending := .reject ["error: "] },
  { name := s!"accept_find_{name}", files, imports := [good], body := [say ("{" ++ call ++ "}")], expect := [s!"{n}"] } ]

def findCases : List Probe :=
  each "find_file" "foo::bar" "one" [("foo/bar", [one])] 1 ++
  each "find_folder" "foo::inner" "two" [("foo/inner/mod", [two])] 2 ++
  each "find_both" "foo::bar" "which" [("foo/bar", which 1), ("foo/bar/mod", which 2)] 1 ++
  each "find_deep_file" "foo::bar::baz" "one" [("foo/bar/baz", [one])] 1 ++
  each "find_deep_folder" "foo::bar::baz" "one" [("foo/bar/baz/mod", [one])] 1 ++
  each "find_deep_folder_parent" "foo::bar::baz" "one" [("foo/bar/mod", [two]), ("foo/bar/baz/mod", [one])] 1 ++
  each "find_deep_folder_beside" "foo::bar::baz" "one" [("foo/bar", [two]), ("foo/bar/baz/mod", [one])] 1 ++
  each "find_folder_root" "foo::inner" "two" [("foo/mod", [one]), ("foo/inner/mod", [two])] 2 ++
  each "find_folder_beside" "foo::inner" "two" [("foo", [one]), ("foo/inner/mod", [two])] 2 ++ [
  -- 最後の名前は、ファイルが無ければ、関数か変数の名前である
  { name := "find_deep_name", files := [("foo/deep", [one, two])], imports := ["foo::deep::two"], body := [say "{two()}"], expect := ["2"] },
  { name := "find_deep_variable", files := [("foo/deep", ["export int level = 7;"])], imports := ["foo::deep::level"], body := ["level += 1;", say "{level}"], expect := ["8"] },
  { name := "find_deep_both", files := [("foo/bar", [gives "baz" 4]), ("foo/bar/baz", [gives "three" 3])], imports := ["foo::bar::baz"], body := [say "{baz::three()}"], expect := ["3"] },
  { name := "find_deep_beside", files := [("foo/bar", [gives "qux" 5]), ("foo/bar/baz", [gives "three" 3])], imports := ["foo::bar::qux", "foo::bar::baz"], body := [say "{qux()} {baz::three()}"], expect := ["5 3"] } ] ++
  -- フォルダの入口のファイル
  entry "module" 1 [("main_part", "module decl;" :: which 1), ("decl", which 2), ("mod", which 3)] ++
  entry "same" 2 [("other", which 1), ("decl", which 2), ("mod", which 3)] ++
  entry "mod" 3 [("other", which 1), ("mod", which 3)] ++
  entry "line_10" 1 [lateEntry 9, ("decl", which 2), ("mod", which 3)] ++
  entry "line_11" 2 [lateEntry 10, ("decl", which 2), ("mod", which 3)] ++ [
  -- 探す順序
  -- モジュールの中の `import` は、そのモジュールのフォルダから探す（入口のファイルのフォルダは、探す場所に入らない）
  { name := "find_near_module", files := [("sub/user", ["import pick::{which};", "export int used() { return which() * 10; }"]), ("sub/pick", which 1), ("pick", which 2)], imports := ["./sub/user::{used}"], body := [say "{used()}"], expect := ["10"] },
  { name := "reject_find_near_module", files := [("sub/user", ["import pick::{which};", "export int used() { return which() * 10; }"]), ("pick", which 2)], imports := ["./sub/user::{used}"], body := [say "{used()}"], ending := .reject ["error: ", "pick"] },
  -- 1つのファイルの、2通りの指定
  once "path_name" ("./foo/count as c", "c::") ("foo::count::{bump}", ""),
  once "name_path" ("foo::count as c", "c::") ("./foo/count::{bump}", ""),
  once "two_aliases" ("./foo/count as c", "c::") ("foo::count as d", "d::"),
  once "star" ("./foo/count as c", "c::") ("foo::count::*", ""),
  { name := "find_once_indirect", files := [("foo/count", counter), ("foo/other", ["import foo::count;", "export int again() { return count::bump(); }"])], others := [toml], start := some "."
    imports := ["./foo/count as c", "foo::count::{bump}", "./foo/other::{again}"], body := ["int a = c::bump();", "int b = bump();", "int c = again();", say "{a} {b} {c}"], expect := ["1 2 3"] } ] ++
  (List.range nearPlaces.length).map (fun k => near (nearPlaces.drop k)) ++
  missing "file" "foo::nothing" "foo::bar" "bar::one()" [("foo/bar", [one])] 1 ++
  missing "folder" "nowhere::bar" "foo::bar" "bar::one()" [("foo/bar", [one])] 1 ++
  missing "deep" "foo::nothing::one" "foo::bar::one" "one()" [("foo/bar", [one])] 1 ++
  missing "deep_name" "foo::bar::nothing" "foo::bar::one" "one()" [("foo/bar", [one])] 1 ++
  missing "std" "std::nonexistent" "./bar" "bar::one()" [("bar", [one])] 1 ++
  missing "std_name" "std::nonexistent::thing" "./bar::one" "one()" [("bar", [one])] 1 ++
  missing "std_select" "std::nonexistent::{thing}" "./bar::{one}" "one()" [("bar", [one])] 1 ++
  missing "std_star" "std::nonexistent::*" "./bar::*" "one()" [("bar", [one])] 1 ++
  missing "std_alias" "std::nonexistent as n" "./bar as n" "n::one()" [("bar", [one])] 1 ++
  missing "std_inner" "std::io::nonexistent" "./bar::one" "one()" [("bar", [one])] 1

end CmVerify.Items.Cm.Call10Rules
