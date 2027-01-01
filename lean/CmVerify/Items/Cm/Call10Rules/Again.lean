import CmVerify.Items.Cm.Call10Rules.Names

/-!
# CM-CALL-10: 再エクスポートの検査

- `again_form_` — 再エクスポートの書き方（5つ）と、取り込みの書き方と、置き場所（フォルダの `mod.cm` か、1つのファイル）
- `again_thing_` — いろいろな種類の物の再エクスポート（`whole` と `alias` は、直接取り込むと修飾して使える物だけを確かめる）
- `again_chain_` — 再エクスポートしたモジュールを、もう一度再エクスポートする
-/

namespace CmVerify.Items.Cm.Call10Rules

open CmVerify.Gen

/-- `first` の `one` と `second` の `two` を、再エクスポートする書き方 -/
def agains : List (String × List String) := [
  ("list", ["import ./first;", "import ./second;", "export { first, second };"]),
  ("names", ["import ./first::{one};", "import ./second::{two};", "export { one, two };"]),
  ("import", ["export import ./first;", "export import ./second;"]),
  ("select", ["export import ./first::{one};", "export import ./second::{two};"]),
  ("star", ["export import ./first::*;", "export import ./second::*;"]) ]

def formCases : List Probe := agains.flatMap fun (n, ls) => [("folder", "./lib", "lib/mod", "lib/"), ("file", "./pack", "pack", "")].flatMap fun (place, path, file, dir) =>
  let files := [(file, ls ++ [gives "three" 3]), (dir ++ "first", [gives "one" 1]), (dir ++ "second", [gives "two" 2])]
  -- モジュールの名前を並べた `export` では、中の関数を修飾する書き方を、文書が決めていない
  let used := (("plain", path, "") :: styles path ["one", "two", "three"]).filter fun (_, _, pre) => n != "list" || pre == ""
  used.map (fun (tag, imp, pre) =>
    { name := s!"again_form_{n}_{place}_{tag}", files, imports := [imp], body := [say ("{" ++ pre ++ "one()} {" ++ pre ++ "two()} {" ++ pre ++ "three()}")], expect := ["1 2 3"] }) ++
  [{ name := s!"again_form_{n}_{place}_renamed", files, imports := [path ++ "::{one as first_of, three as last_of}"], body := [say "{first_of()} {last_of()}"], expect := ["1 3"] }]

/-- `shop` の物を、`pack` から取り込む -/
def thingCases : List Probe := things.flatMap fun t =>
  let names := t.word :: t.beside
  (styles "./pack" names).filter (·.2.2 == "") |>.flatMap fun (tag, imp, _) =>
    [("select", "./shop::{" ++ ", ".intercalate names ++ "}"), ("star", "./shop::*")].map fun (how, from_) =>
      { name := s!"again_thing_{t.name}_{how}_{tag}", files := [t.file true, ("pack", ["export import " ++ from_ ++ ";", gives "three" 3])], imports := [imp], body := t.body t.word, expect := t.expect }

/-- 自分のモジュールの物なら、`shop::X` と修飾して使える物 -/
def qualified : List String := ["struct", "array_field", "constant", "text_constant", "function", "recursive", "generic", "variable", "array_variable"]

def qualifiedCases : List Probe := (things.filter fun t => qualified.contains t.name).flatMap fun t =>
  (styles "./pack" [t.word]).filter (·.2.2 != "") |>.flatMap fun (tag, imp, pre) =>
    { name := s!"again_own_{t.name}_{tag}", files := [("pack", (t.file true).2)], imports := [imp], body := t.body (pre ++ t.word), expect := t.expect } ::
    [("select", "./shop::{" ++ t.word ++ "}"), ("star", "./shop::*")].map fun (how, from_) =>
      { name := s!"again_thing_{t.name}_{how}_{tag}", files := [t.file true, ("pack", ["export import " ++ from_ ++ ";", gives "three" 3])], imports := [imp], body := t.body (pre ++ t.word), expect := t.expect }

def chainCases : List Probe := (styles "./outer" ["one", "three"]).map fun (tag, imp, pre) =>
  { name := s!"again_chain_{tag}", files := [("first", [gives "one" 1]), ("inner", ["export import ./first::{one};", gives "two" 2]), ("outer", ["export import ./inner::{one, two};", gives "three" 3])]
    imports := [imp], body := [say ("{" ++ pre ++ "one()} {" ++ pre ++ "three()}")], expect := ["1 3"] }

def againCases : List Probe := formCases ++ thingCases ++ qualifiedCases ++ chainCases

end CmVerify.Items.Cm.Call10Rules
