import CmVerify.Items.Cm.Call10.Base

/-!
# CM-CALL-10: ファイルの置き場所、状態、再エクスポートの検査

- `place_` — 取り込むファイルの置き場所（親と子のフォルダ、フォルダの一括の取り込み、同じ名前のファイル）
- `state_` — モジュールの変数が、取り込み方と取り込んだ回数によらず、1つだけであること
- `export_` — 名前を並べた `export` と、再エクスポート
- `name_` — 2つのモジュールの同じ名前の関数と定数を、別名か修飾で区別する形
- `default_` — 取り込んだ関数の、デフォルト引数の値の中の名前
-/

namespace CmVerify.Items.Cm.Call10

open CmVerify.Gen

/-- 値を返すだけの関数 -/
def gives (name : String) (n : Int) : String := s!"export int {name}() \{ return {n}; }"

/-! ## 置き場所 -/

def two : String := gives "two" 2

/-- 同じ名前のファイル（`util`）を、2つのフォルダに置く -/
def twins (left right : List String) : List (String × List String) := [("a/util", left), ("b/util", right)]
def area (factor : Nat) : String := s!"export int area(int n) \{ return n * {factor}; }"

def placeCases : List Program := [
  { name := "place_parent", files := [("base", [two]), ("sub/calc", ["import ../base::{two};", "export int calc() { return two() + 7; }"])], imports := ["./sub/calc::{calc}"], body := [say "{calc()}"], expect := ["9"] },
  { name := "place_parent_twice", files := [("base", [two]), ("sub/deep/calc", ["import ../../base::{two};", "export int calc() { return two() + 7; }"])], imports := ["./sub/deep/calc::{calc}"], body := [say "{calc()}"], expect := ["9"] },
  { name := "place_cousin", files := [("shared/base", [two]), ("sub/calc", ["import ../shared/base;", "export int calc() { return base::two() + 7; }"])], imports := ["./sub/calc::*"], body := [say "{calc()}"], expect := ["9"] },
  { name := "place_sibling", files := [("sub/base", [two]), ("sub/calc", ["import ./base as b;", "export int calc() { return b::two() + 7; }"])], imports := ["./sub/calc"], body := [say "{calc::calc()}"], expect := ["9"] },
  -- フォルダの中の全てのファイル
  { name := "place_folder", files := [("lib/first", [gives "one" 11]), ("lib/second", [gives "two" 27])], imports := ["./lib/*"], body := [say "{first::one()} {second::two()} {one()}"], expect := ["11 27 11"] },
  { name := "place_folder_select", files := [("lib/first", [gives "one" 11]), ("lib/second", [gives "two" 27])], imports := ["./lib/*::{first, second}"], body := [say "{one()} {two()}"], expect := ["11 27"] },
  { name := "place_folder_entry", files := [("lib/mod", [gives "one" 11])], imports := ["./lib::*"], body := [say "{one()}"], expect := ["11"] },
  -- `module` の行を書いたファイル
  { name := "place_module_line", files := [("shop", ["module shop;", gives "one" 11])], imports := ["./shop"], body := [say "{shop::one()} {one()}"], expect := ["11 11"] },
  -- 別々のフォルダの、同じ名前のファイル
  { name := "place_twin_alias", files := twins [area 2] [area 3], imports := ["./a/util as x", "./b/util as y"], body := [say "{x::area(5)} {y::area(5)}"], expect := ["10 15"] },
  { name := "place_twin_select", files := twins [area 2, gives "left" 1] [area 3, gives "right" 2], imports := ["./a/util::{left}", "./b/util::{right, area}"], body := [say "{left()} {right()} {area(5)}"], expect := ["1 2 15"] },
  { name := "place_twin_whole", files := twins [gives "left" 1] [gives "right" 2], imports := ["./a/util", "./b/util"], body := [say "{util::left()} {util::right()}"], expect := ["1 2"] },
  { name := "place_twin_hidden", files := twins ["int hidden() { return 10; }", "export int left() { return hidden() + 1; }"] ["int hidden() { return 20; }", "export int right() { return hidden() + 2; }"]
    imports := ["./a/util::{left}", "./b/util::{right}"], body := [say "{left()} {right()}"], expect := ["11 22"] } ]

/-! ## 状態 -/

/-- 呼んだ回数を返すモジュール -/
def counter : String × List String := ("count", ["int calls = 0;", "export int bump() { calls = calls + 1; return calls; }"])
/-- `count` を使う2つのモジュールと、取り込む側 -/
def diamond (tag : String) (left right : String × String) : Program :=
  { name := "state_diamond_" ++ tag, files := [counter, ("left", [s!"import {left.1};", s!"export int from_left() \{ return {left.2}bump(); }"]), ("right", [s!"import {right.1};", s!"export int from_right() \{ return {right.2}bump(); }"])]
    imports := ["./left::*", "./right::*"], body := ["int a = from_left();", "int b = from_right();", "int c = from_left();", say "{a} {b} {c}"], expect := ["1 2 3"] }

def star : String × String := ("./count::*", "")
def pick : String × String := ("./count::{bump}", "")
def bare : String × String := ("./count", "count::")
def named : String × String := ("./count as c", "c::")

/-- 1つのモジュールを、2回取り込む -/
def twice (tag : String) (first second : String × String) : Program :=
  { name := "state_twice_" ++ tag, files := [counter], imports := [first.1, second.1], body := [s!"int a = {first.2}bump();", s!"int b = {second.2}bump();", s!"int c = {first.2}bump();", say "{a} {b} {c}"], expect := ["1 2 3"] }

/-- 公開した変数を、1つのモジュールが書き、別のモジュールが読む -/
def acrossFiles (tag : String) (left right : String × String) : Program :=
  { name := "state_exported_" ++ tag, files := [("conf", ["export int mode = 1;"]), ("left", [s!"import {left.1};", s!"export void put(int n) \{ {left.2}mode = n; }"]), ("right", [s!"import {right.1};", s!"export int got() \{ return {right.2}mode; }"])]
    imports := ["./left::{put}", "./right::{got}"], body := ["int a = got();", "put(5);", "int b = got();", say "{a} {b}"], expect := ["1 5"] }

/-- 公開した変数の書き方（`conf` を取り込む `import` の右側と、修飾） -/
def confStar : String × String := ("./conf::*", "")
def confPick : String × String := ("./conf::{mode}", "")
def confBare : String × String := ("./conf", "conf::")
def confPlain : String × String := ("./conf", "")
def confNamed : String × String := ("./conf as c", "c::")

/-- 初期化子の関数の呼び出しは、最初の呼び出しより前に、1回だけ評価される -/
def initializer (tag imp pre : String) : Program :=
  { name := "state_initializer_" ++ tag, files := [("count", ["int seeds = 0;", "int seed() { seeds = seeds + 1; return seeds * 7; }", "export int start = seed() + 1;", "export int start_now() { return start; }", "export int set_start(int n) { start = n; return seeds; }"])]
    imports := [imp], body := [s!"int a = {pre}start;", s!"int b = {pre}start_now();", s!"int c = {pre}set_start(80);", s!"int d = {pre}start;", say "{a} {b} {c} {d}"], expect := ["8 8 1 80"] }

def stateCases : List Program := [
  diamond "star" star star, diamond "select" pick pick, diamond "whole" bare bare, diamond "alias" named named, diamond "whole_select" bare pick, diamond "alias_star" named star,
  twice "whole_select" bare pick, twice "alias_select" named pick, twice "alias_star" named star, twice "two_aliases" named ("./count as d", "d::"),
  { name := "state_indirect", files := [counter, ("again", ["import ./count::{bump};", "export int again() { return bump(); }"])], imports := ["./count as c", "./again::{again}"]
    body := ["int a = c::bump();", "int b = again();", "int c = c::bump();", say "{a} {b} {c}"], expect := ["1 2 3"] },
  { name := "state_static", files := [("count", ["export int next() { static int n = 0; n++; return n; }"])], imports := ["./count::*"], body := ["int a = next();", "int b = next();", "int c = next();", say "{a} {b} {c}"], expect := ["1 2 3"] },
  acrossFiles "star" confStar confStar, acrossFiles "select" confPick confPick, acrossFiles "whole" confBare confBare, acrossFiles "plain" confPlain confPlain, acrossFiles "alias" confNamed confNamed, acrossFiles "select_alias" confPick confNamed, acrossFiles "whole_plain" confBare confPlain,
  initializer "select" "./count::{start, start_now, set_start}" "", initializer "star" "./count::*" "", initializer "whole" "./count" "count::", initializer "plain" "./count" "", initializer "alias" "./count as c" "c::",
  -- 公開していない変数の初期化子
  { name := "state_initializer", files := [("count", ["int seeds = 0;", "int seed() { seeds = seeds + 1; return seeds * 7; }", "int start = seed() + 1;", "export int start_now() { return start; }", "export int set_start(int n) { start = n; return seeds; }"])]
    imports := ["./count::*"], body := ["int a = start_now();", "int b = set_start(80);", say "{a} {b} {start_now()}"], expect := ["8 1 80"] },
  -- 取り込まれるモジュールの初期化が、取り込む側の初期化より先になる
  { name := "state_order", files := [("log", ["string trail = \"\";", "export int tell(string s) { trail = trail + s; return 1; }", "export string trail_now() { return trail; }"]),
      ("first", ["import ./log::{tell};", "int started = tell(\"first,\");", "export int one() { return started; }"]),
      ("second", ["import ./log::{tell};", "import ./first::{one};", "int started_second = tell(\"second,\");", "export int both() { return started_second + one(); }"])]
    imports := ["./log::{trail_now}", "./second::{both}"], body := ["int n = both();", say "{n} {trail_now()}"], expect := ["2 first,second,"] } ]

/-! ## 公開 -/

def exportCases : List Program := [
  { name := "export_list", files := [("shop", ["int add(int a, int b) { return a + b; }", "int mul(int a, int b) { return a * b; }", "export { add, mul };"])], imports := ["./shop::{add, mul}"], body := [say "{add(1, 2)} {mul(3, 4)}"], expect := ["3 12"] },
  { name := "export_list_star", files := [("shop", ["int add(int a, int b) { return a + b; }", "int mul(int a, int b) { return a * b; }", "export {", "    add,", "    mul", "};"])], imports := ["./shop::*"], body := [say "{add(1, 2)} {mul(3, 4)}"], expect := ["3 12"] },
  -- 再エクスポート
  { name := "export_again", files := [("utils", [gives "one" 11]), ("models", [gives "two" 27]), ("lib", ["import ./utils;", "import ./models;", "export { utils, models };"])], imports := ["./lib"], body := [say "{one()} {two()}"], expect := ["11 27"] },
  { name := "export_again_star", files := [("utils", [gives "one" 11]), ("models", [gives "two" 27]), ("lib", ["import ./utils;", "import ./models;", "export { utils, models };"])], imports := ["./lib::*"], body := [say "{one()} {two()}"], expect := ["11 27"] },
  { name := "export_again_import", files := [("utils", [gives "one" 11]), ("lib", ["export import ./utils;", gives "two" 27])], imports := ["./lib"], body := [say "{one()} {two()}"], expect := ["11 27"] } ]

/-! ## 同じ名前の関数と定数 -/

/-- `compute` と、それを使う関数を公開するモジュール -/
def computes (path : String) (n : Int) : String × List String := (path, [gives "compute" n, s!"export int {path}_total() \{ return compute() + 7; }"])
def limits (path : String) (n : Int) : String × List String := (path, [s!"export const int LIMIT = {n};", s!"export int {path}_limit() \{ return LIMIT + 1; }"])

def nameCases : List Program := [
  { name := "name_renamed", files := [computes "x" 100, computes "y" 200], imports := ["./x::{compute}", "./y::{compute as compute_y}"], body := [say "{compute()} {compute_y()}"], expect := ["100 200"] },
  { name := "name_renamed_used", files := [computes "x" 100], imports := ["./x::{compute as compute_x, x_total as sum}"], body := [say "{compute_x()} {sum()}"], expect := ["100 107"] },
  { name := "name_renamed_own", files := [computes "x" 100], imports := ["./x::{compute as compute_x}"], decls := ["int compute() { return 5; }"], body := [say "{compute_x()} {compute()}"], expect := ["100 5"] },
  { name := "name_alias", files := [computes "x" 100, computes "y" 200], imports := ["./x as m", "./y as n"], body := [say "{m::compute()} {n::compute()} {m::x_total()} {n::y_total()}"], expect := ["100 200 107 207"] },
  { name := "name_alias_own", files := [computes "x" 100], imports := ["./x as m"], decls := ["int compute() { return 5; }"], body := [say "{m::compute()} {compute()}"], expect := ["100 5"] },
  { name := "name_whole", files := [computes "x" 100, computes "y" 200], imports := ["./x", "./y"], body := [say "{x::compute()} {y::compute()}"], expect := ["100 200"] },
  { name := "name_whole_own", files := [computes "x" 100], imports := ["./x"], decls := ["int compute() { return 5; }"], body := [say "{x::compute()} {compute()}"], expect := ["100 5"] },
  { name := "name_unselected", files := [("x", [gives "compute" 100, gives "other" 7])], imports := ["./x::{other}"], decls := ["int compute() { return 5; }"], body := [say "{other()} {compute()}"], expect := ["7 5"] },
  { name := "name_unselected_used", files := [computes "x" 100], imports := ["./x::{x_total}"], decls := ["int compute() { return 5; }"], body := [say "{x_total()} {compute()}"], expect := ["107 5"] },
  { name := "name_constant_alias", files := [limits "x" 10, limits "y" 20], imports := ["./x as m", "./y as n"], body := [say "{m::LIMIT} {n::LIMIT} {m::x_limit()} {n::y_limit()}"], expect := ["10 20 11 21"] },
  { name := "name_constant_whole", files := [limits "x" 10, limits "y" 20], imports := ["./x", "./y"], body := [say "{x::LIMIT} {y::LIMIT}"], expect := ["10 20"] },
  { name := "name_constant_used", files := [limits "x" 10, limits "y" 20], imports := ["./x::{x_limit}", "./y::{y_limit}"], body := [say "{x_limit()} {y_limit()}"], expect := ["11 21"] } ]

/-! ## デフォルト引数の値 -/

/-- デフォルト引数の値に、公開していない変数、定数、関数を書いたモジュール -/
def defaults : String × List String := ("shop", ["int base = 70007;", "const int BASE = 80008;", "int made() { return 90009; }",
  "export int by_variable(int v, int w = base) { return v * 1000000 + w; }", "export int by_constant(int v, int w = BASE) { return v * 1000000 + w; }", "export int by_function(int v, int w = made()) { return v * 1000000 + w; }"])

def defaultCases : List Program :=
  [("select", "./shop::{by_variable, by_constant, by_function}", ""), ("star", "./shop::*", ""), ("whole", "./shop", "shop::"), ("alias", "./shop as s", "s::")].flatMap fun (tag, imp, pre) =>
    let body := [s!"int a = {pre}by_variable(1);", s!"int b = {pre}by_constant(2);", s!"int c = {pre}by_function(3);", say "{a} {b} {c}"]
    [ { name := "default_" ++ tag, files := [defaults], imports := [imp], body, expect := ["1070007 2080008 3090009"] },
      -- 呼び出した側に、同じ名前の変数がある
      { name := s!"default_{tag}_own_variable", files := [defaults], imports := [imp], body := ["int base = 5;", s!"int a = {pre}by_variable(1);", say "{a} {base}"], expect := ["1070007 5"] },
      -- 取り込む側に、同じ名前の関数がある
      { name := s!"default_{tag}_own_function", files := [defaults], imports := [imp], decls := ["int made() { return 5; }"], body := [s!"int a = {pre}by_function(1);", say "{a} {made()}"], expect := ["1090009 5"] } ]

end CmVerify.Items.Cm.Call10
