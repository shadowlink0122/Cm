import CmVerify.Items.Cm.Call10Rules.Base

/-!
# CM-CALL-10: 1つのモジュールを、2か所から取り込む検査

- `split_modules_`、`split_file_` — 変数を持つモジュールを、2つのモジュールか、1つのファイルの2つの `import` が、別々の書き方で取り込む。片方が設定した値を、もう片方が読む
- `start_` — 変数の初期化子は、取り込みの書き方と数によらず、1回だけ評価される
- `shared_` — メソッドなどのある型を使うモジュールを、2つのモジュールが取り込む

取り込みの書き方は、`styles` の4つと、2つ目の別名（`second`）である。
-/

namespace CmVerify.Items.Cm.Call10Rules

open CmVerify.Gen

def forms (path : String) (names : List String) : List (String × String × String) := styles path names ++ [("second", s!"{path} as another", "another::")]

/-- 並びの中の、順序を問わない組（同じ物どうしを含む） -/
def unordered {α : Type} (xs : List α) : List (α × α) := (xs.zipIdx 0).flatMap fun (a, i) => (xs.drop i).map fun b => (a, b)

/-! ## 変数 -/

def config : String × List String := ("config", ["int level = 0;", "export void set_level(int n) { level = n; }", "export int get_level() { return level; }"])

def splitCases : List Probe := (forms "./config" ["set_level"]).flatMap fun (a, left, pre) => (forms "./config" ["get_level"]).flatMap fun (b, right, post) =>
  { name := s!"split_modules_{a}_{b}"
    files := [config, ("setup", [s!"import {left};", s!"export void prepare() \{ {pre}set_level(3); }"]), ("report", [s!"import {right};", s!"export int current() \{ return {post}get_level(); }"])]
    imports := ["./setup::{prepare}", "./report::{current}"], body := ["int before = current();", "prepare();", say "{before} {current()}"], expect := ["0 3"] } ::
  (if a == b then [] else [
    { name := s!"split_file_{a}_{b}", files := [config], imports := [left, right], body := [s!"{pre}set_level(3);", say ("{" ++ post ++ "get_level()}")], expect := ["3"] }])

/-- 初期化子を評価した回数を数えるモジュールと、初期化子のある変数を持つモジュール -/
def tally : String × List String := ("tally", ["int count = 0;", "export int tick() { count = count + 1; return count; }", "export int ticks() { return count; }"])
def started : String × List String := ("started", ["import ./tally::{tick};", "int level = tick() + 69;", "export int get_level() { return level; }"])

def startCases : List Probe :=
  ((styles "./started" ["get_level"]).map fun (a, imp, pre) =>
    { name := s!"start_one_{a}", files := [tally, started], imports := [imp, "./tally::{ticks}"], body := [s!"int v = {pre}get_level();", say "{v} {ticks()}"], expect := ["70 1"] }) ++
  (unordered (forms "./started" ["get_level"])).map fun ((a, left, pre), (b, right, post)) =>
    { name := s!"start_two_{a}_{b}", files := [tally, started, ("first_user", [s!"import {left};", s!"export int one() \{ return {pre}get_level(); }"]), ("second_user", [s!"import {right};", s!"export int two() \{ return {post}get_level() + 1; }"])]
      imports := ["./first_user::{one}", "./second_user::{two}", "./tally::{ticks}"], body := ["int a = one();", "int b = two();", say "{a} {b} {ticks()}"], expect := ["70 71 1"] }

/-! ## メソッドなどのある型 -/

/-- 型と、それを使う関数 `area_of`（名前、宣言、関数の本体、`area_of(3)` と `area_of(4)` を呼んだときの出力） -/
def kinds : List (String × List String × String × List String × List String) :=
  let tile := "struct Tile { int n; }"
  [ ("method", [tile, "impl Tile { int area() { return self.n * self.n; } }"], "Tile t = Tile{n: n}; return t.area();", [], ["9 16"]),
    ("static_method", [tile, "impl Tile { static int area(int n) { return n * n; } }"], "return Tile::area(n);", [], ["9 16"]),
    ("constructor", [tile, "impl Tile { self(int n) { self.n = n * n; } }"], "Tile t(n); return t.n;", [], ["9 16"]),
    ("destructor", [tile, "impl Tile { ~self() { println(\"close {self.n}\"); } }"], "Tile t = Tile{n: n}; return t.n * n;", ["close 3", "close 4"], ["9 16"]),
    ("operator", [tile, "impl Tile { operator Tile *(Tile o) { return Tile{n: self.n * o.n}; } }"], "Tile t = Tile{n: n}; Tile u = t * t; return u.n;", [], ["9 16"]),
    ("interface", [tile, "interface Sized { int area(); }", "impl Tile for Sized { int area() { return self.n * self.n; } }"], "Tile t = Tile{n: n}; Sized s = t; return s.area();", [], ["9 16"]),
    ("generic", ["struct Cell<T> { T v; }", "impl<T> Cell<T> { T get() { return self.v; } }"], "Cell<int> c = Cell<int>{v: n * n}; return c.get();", [], ["9 16"]) ]

def sharedCases : List Probe := kinds.flatMap fun (kind, decls, inner, before, after) =>
  let shop : String × List String := ("shop", ["import std::io::println;"] ++ decls ++ ["export int area_of(int n) { " ++ inner ++ " }"])
  let body := ["int a = one();", "int b = two();", say "{a} {b}"]
  ((styles "./shop" ["area_of"]).map fun (a, imp, pre) =>
    { name := s!"shared_{kind}_one_{a}", files := [shop], imports := [imp], body := [s!"int a = {pre}area_of(3);", s!"int b = {pre}area_of(4);", say "{a} {b}"], expect := before ++ after }) ++
  (unordered (forms "./shop" ["area_of"])).map fun ((a, left, pre), (b, right, post)) =>
    { name := s!"shared_{kind}_two_{a}_{b}", files := [shop, ("first_user", [s!"import {left};", s!"export int one() \{ return {pre}area_of(3); }"]), ("second_user", [s!"import {right};", s!"export int two() \{ return {post}area_of(4); }"])]
      imports := ["./first_user::{one}", "./second_user::{two}"], body, expect := before ++ after }

def shareCases : List Probe := splitCases ++ startCases ++ sharedCases

end CmVerify.Items.Cm.Call10Rules
