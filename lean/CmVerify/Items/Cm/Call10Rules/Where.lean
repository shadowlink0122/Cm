import CmVerify.Items.Cm.Call10Rules.Base

/-!
# CM-CALL-10: 取り込みのあるプログラムの、診断の位置の検査

取り込みはソースの文字列を展開するので、行の番号がずれやすい。

- `where_module_` — 取り込んだモジュールの中の誤りは、そのファイルと行を指す
- `where_own_` — 取り込みの後に書いた自分の誤りは、自分のファイルと行を指す
- `where_cycle_` — 循環する取り込みの診断は、取り込みの道筋のファイルを全て示す

`--> ` の後の、ファイルの名前と行だけを照合する（列と文面は、文書が定めていない）。
-/

namespace CmVerify.Items.Cm.Call10Rules

open CmVerify.Gen

/-- 誤りのある宣言（名前、行、誤りのある行の番号（1から数える）、使う式） -/
def faults : List (String × List String × Nat × String) := [
  ("type", ["export int broken() {", "    int n = \"text\";", "    return n;", "}"], 2, "broken()"),
  ("undefined", ["export int broken() {", "    int n = 3;", "    return n + missing;", "}"], 3, "broken()"),
  ("call", ["int inner(int n) { return n; }", "export int broken() {", "    int n = inner(1, 2);", "    return n;", "}"], 3, "broken()"),
  ("return", ["export int broken() {", "    int n = 3;", "", "    return \"text\";", "}"], 4, "broken()"),
  ("syntax", ["export int broken() {", "    int n = ;", "    return n;", "}"], 2, "broken()") ]

/-- 誤りの前に置く行 -/
def ahead : List (String × List String) := [
  ("comments", ["// 1行目", "/* 2行目", "   3行目 */", "export int price() { return 7; }", ""]),
  ("branches", ["#ifdef NOTHING", "export int price() { return 7; }", "export int other() { return 8; }", "#else", "export int price() { return 9; }", "#end", ""]),
  ("import", ["import std::math::gcd;", "import ./base::*;", "", "export int price() { return gcd(12, 18) + two(); }"]),
  ("text", ["export string price() {", "    return `1行目", "    2行目", "    3行目`;", "}"]) ]

def base : String × List String := ("base", [gives "two" 2, "// 後ろの行", ""])

def moduleCases : List Probe :=
  (faults.flatMap fun (n, ls, line, use) => ahead.flatMap fun (a, before) =>
    ((styles "./shop" ["price", "broken"]).filter fun (tag, _, _) => a == "comments" || tag == "select").map fun (tag, imp, pre) =>
      { name := s!"where_module_{n}_{a}_{tag}", files := [base, ("shop", before ++ ls)], imports := [imp], body := [say ("{" ++ pre ++ use ++ "}")], ending := .reject [s!"shop.cm:{before.length + line}:"] }) ++
  -- 2つのモジュールの後のほうと、モジュールが取り込むモジュール
  (faults.flatMap fun (n, ls, line, use) => [
    { name := s!"where_module_{n}_second", files := [base, ("shop", ["// 1行目", ""] ++ ls)], imports := ["./base::{two}", "./shop::{broken}"], body := [say ("{two()} {" ++ use ++ "}")], ending := .reject [s!"shop.cm:{2 + line}:"] },
    { name := s!"where_module_{n}_inner", files := [("shop", ["// 1行目", ""] ++ ls), ("user", ["// 1行目", "import ./shop::{broken};", "export int used() { return broken(); }"])], imports := ["./user::{used}"], body := [say "{used()}"], ending := .reject [s!"shop.cm:{2 + line}:"] },
    { name := s!"where_module_{n}_folder", files := [("lib/mod", ["// 1行目", ""] ++ ls)], imports := ["./lib::{broken}"], body := [say ("{" ++ use ++ "}")], ending := .reject [s!"lib/mod.cm:{2 + line}:"] } ]) ++ [
  { name := "where_module_method", files := [("shop", ["export struct Row { int n; }", "", "impl Row {", "    int good() { return self.n; }", "    int bad() { return self.missing; }", "}"])], imports := ["./shop::{Row}"], body := ["Row r = Row{n: 1};", say "{r.bad()}"], ending := .reject ["shop.cm:5:"] },
  { name := "where_module_struct", files := [("shop", ["// 1行目", "export struct Row {", "    int n;", "    Missing m;", "}"])], imports := ["./shop::{Row}"], body := ["Row r;", say "{r.n}"], ending := .reject ["shop.cm:4:"] } ]

/-- 取り込む側の、誤りの前に置く行 -/
def ownAhead : List (String × List String) := [
  ("single", ["import ./shop::price;"]), ("select", ["import ./shop::{price};"]), ("lines", ["import ./shop::{", "    price,", "    other", "};"]), ("star", ["import ./shop::*;"]), ("whole", ["import ./shop;"]), ("alias", ["import ./shop as s;"]),
  ("two", ["import ./shop::{price};", "import ./base::*;"]), ("inner", ["import ./user::{used};", "import ./base;"]), ("std", ["import std::math::gcd;", "import std::collections::Vector;"]),
  ("branches", ["#ifdef NOTHING", "import ./base::*;", "#else", "import ./shop::{price};", "#end"]) ]

/-- 自分のファイルの中の誤りの検査（1件だけで動かすプログラムのファイルの名前は、検査の名前で終わる） -/
def ownCases : List Probe :=
  let shop : String × List String := ("shop", ["// 1行目", "", "export int price() {", "    return 7;", "}", "", "export int other() { return 8; }", "int hidden() { return 9; }"])
  let user : String × List String := ("user", ["import ./shop::*;", "", "export int used() { return price() + 1; }"])
  ownAhead.flatMap fun (a, before) => faults.map fun (n, ls, line, use) =>
    let ls := ls.map fun l => if l.startsWith "export " then (l.drop 7).toString else l
    let top := ["import std::io::println;"] ++ before ++ [""]
    { name := s!"where_own_{n}_{a}", files := [shop, user, base], whole := top ++ ls ++ ["", "int main() {", "    " ++ say ("{" ++ use ++ "}"), "    return 0;", "}"]
      ending := .reject [s!"where_own_{n}_{a}.cm:{top.length + line}:"] }

def cycleCases : List Probe := [
  { name := "where_cycle_two", files := [("one", ["import ./two;", "export int first() { return 1; }"]), ("two", ["import ./one;", "export int second() { return 2; }"])], imports := ["./one"], body := [say "{one::first()}"], ending := .reject ["one.cm", "two.cm"] },
  { name := "where_cycle_three", files := [("one", ["import ./two;", "export int first() { return 1; }"]), ("two", ["import ./three;", "export int second() { return 2; }"]), ("three", ["import ./one;", "export int third() { return 3; }"])]
    imports := ["./one"], body := [say "{one::first()}"], ending := .reject ["one.cm", "two.cm", "three.cm"] } ]

def whereCases : List Probe := moduleCases ++ ownCases ++ cycleCases

end CmVerify.Items.Cm.Call10Rules
