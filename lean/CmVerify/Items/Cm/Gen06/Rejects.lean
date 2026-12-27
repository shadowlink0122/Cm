import CmVerify.Items.Cm.Gen06.Fields

/-!
# CM-GEN-06 の、コンパイルエラーになるプログラムの検査

- `reject_<インターフェース>_<型>`: 「フィールド型の対応範囲」の表で ❌ の組み合わせ（`Spec/Derive.lean` の `derivable` が偽の、全ての組）
- `reject_generic_`: 型引数を代入した後のフィールドの型が、表で ❌ になる特殊化
- `reject_usage_`: 誤った指定（未知の名前、自動実装できないインターフェース、重複、名前の無い指定、enumへの指定）
- `reject_missing_`: 自動実装していないインターフェースの演算子かメソッドを使う
- `accept_`: 同じ宣言を使う正しいプログラム（拒否の理由が、確かめたい組み合わせだけであることを確かめる）

診断の文面は、`docs/tutorials/ja/advanced/with-keyword.md` と `docs/design/CANONICAL_SPEC.md` の10.7節にあるものを確かめ、無いものは、エラーが出たことだけを確かめる。
-/

namespace CmVerify.Items.Cm.Gen06

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec.Derive (Trait FieldTy derivable)

/-- 確かめるフィールドの型（検査の語、型、表の行、宣言） -/
def rejectTypes : List (String × String × FieldTy × List String) := [
  ("float", "float", .real, []), ("double", "double", .real, []), ("string", "string", .text, []),
  ("ints", "int[3]", .array false .integral, []), ("texts", "string[2]", .array false .text, []), ("reals", "double[2]", .array false .real, []),
  ("levels", "Level[2]", .array false .names, [levelDecl]), ("inners", "Inner[2]", .array false .record, [innerDecl]),
  ("named", "int[LENGTH]", .array true .integral, ["const int LENGTH = 3;"]),
  ("union", "int | string", .union, []), ("slice", "int[]", .slice, []), ("grid", "int[2][3]", .grid, []),
  ("enum", "Choice", .tagged, ["enum Choice { Nothing, Some(int) }"]), ("option", "Option<int>", .tagged, []), ("result", "Result<int, string>", .tagged, []) ]

/-- 自動実装できない組み合わせの診断（理由まで文書にあるのは、ペイロード付きenumだけである） -/
def refusal (t : Trait) (struct field : String) (row : FieldTy) : String :=
  s!"Cannot derive '{t.name}' for struct '{struct}': field '{field}' (" ++ (if row == .tagged then "tagged enum fields are not supported)" else "")

private def rejected (name : String) (decls body text : List String) : ExecCase := { name := s!"reject_{name}", decls, body, expect := [], ending := .reject text }

private def pairs : List (Trait × String × String × FieldTy × List String) :=
  Trait.all.flatMap fun t => (rejectTypes.filter fun (_, _, row, _) => !derivable t row).map fun r => (t, r)

/-- 特殊化で確かめる組（表の行ごとに、1つか2つ） -/
private def genericPairs : List (String × String) := [("Hash", "double"), ("Hash", "string"), ("Hash", "texts"), ("Hash", "slice"), ("Hash", "option"), ("Ord", "ints"), ("Ord", "slice"), ("Ord", "enum"), ("Eq", "grid"), ("Eq", "option"),
  ("Debug", "ints"), ("Debug", "enum"), ("Display", "slice"), ("Display", "grid")]

/-- インターフェースの演算子かメソッドを1つ使う式 -/
private def usage (t : Trait) : String × String :=
  match t with
  | .eq => ("bool", "x == y") | .ord => ("bool", "x < y") | .hash => ("int", "x.hash()") | .debug => ("string", "x.debug()") | .display => ("string", "x.toString()") | .clone => ("Holder", "x.clone()")

def rejectCases : List ExecCase :=
  (pairs.map fun (t, tag, ty, row, uses) => rejected s!"{t.name.toLower}_{tag}" (uses ++ [derived [t] ++ s!"struct Holder \{ int n; {ty} v; }"]) [] [refusal t "Holder" "v" row]) ++
  ((pairs.filter fun (t, tag, _) => genericPairs.contains (t.name, tag)).map fun (t, tag, ty, row, uses) =>
    let (r, e) := usage t
    rejected s!"generic_{t.name.toLower}_{tag}" (uses ++ [derived [t] ++ "struct Holder<T> { int n; T v; }"]) [s!"Holder<{if ty.endsWith ">" then ty ++ " " else ty}> x;", s!"Holder<{if ty.endsWith ">" then ty ++ " " else ty}> y;", s!"{r} r = {e};"]
      [s!"Cannot derive '{t.name}' for struct 'Holder<", s!"': field 'v' (" ++ (if row == .tagged then "tagged enum fields are not supported)" else "")]) ++
  [ rejected "ord_alias_union" ["typedef Either = int | string;", "#[derive(Ord)]\nstruct Holder { int n; Either v; }"] [] ["error: ", " --> "],
    rejected "hash_alias_union" ["typedef Either = int | string;", "#[derive(Hash)]\nstruct Holder { int n; Either v; }"] [] ["error: ", " --> "],
    rejected "debug_alias_union" ["typedef Either = int | string;", "#[derive(Debug)]\nstruct Holder { int n; Either v; }"] [] ["error: ", " --> "],
    rejected "eq_interface" ["interface Shape { int area(); }", "#[derive(Eq)]\nstruct Holder { int n; Shape v; }"] [] ["Cannot derive 'Eq' for struct 'Holder'"],
    rejected "usage_unknown" ["#[derive(Foo)]\nstruct Holder { int x; }"] [] ["error: ", " --> "],
    rejected "usage_unknown_with" ["struct Holder with Foo { int x; }"] [] ["error: ", " --> "],
    rejected "usage_own" ["interface Greet { void hi(); }", "#[derive(Greet)]\nstruct Holder { int x; }"] [] ["error: ", " --> "],
    rejected "usage_own_with" ["interface Greet { void hi(); }", "struct Holder with Greet { int x; }"] [] ["error: ", " --> "],
    rejected "usage_twice" ["#[derive(Eq, Eq)]\nstruct Holder { int x; }"] [] ["error: ", " --> "],
    rejected "usage_twice_lines" ["#[derive(Eq)]\n#[derive(Clone, Eq)]\nstruct Holder { int x; }"] [] ["error: ", " --> "],
    rejected "usage_twice_with" ["#[derive(Eq)]\nstruct Holder with Clone, Eq { int x; }"] [] ["error: ", " --> "],
    rejected "usage_empty" ["#[derive]\nstruct Holder { int x; }"] [] ["error: "],
    rejected "usage_enum" ["#[derive(Eq)]\nenum Color { Red }"] [] ["error: "],
    rejected "missing_eq" ["#[derive(Ord, Clone, Hash, Debug, Display)]\nstruct Holder { int n; }"] ["Holder x = {n: 1};", "Holder y = {n: 1};", "bool r = x == y;"] ["Cannot compare values of struct type 'Holder' with '==' / '!=': implement Eq (with Eq) for 'Holder'"] ] ++
  [Trait.clone, .hash, .debug, .display].map fun t =>
    let (r, e) := usage t
    rejected s!"missing_{t.name.toLower}" [derived (Trait.all.filter (· != t)) ++ "struct Holder { int n; }"] ["Holder x = {n: 1};", s!"{r} r = {e};"] ["error: ", " --> "]

/-- 拒否の検査と同じ宣言と型を使う、正しいプログラム（対応する全てのインターフェースを自動実装する。`Eq` と `Clone` のほかは、使わない） -/
def acceptCases : List ExecCase :=
  (rejectTypes.map fun (tag, ty, row, uses) =>
    -- 構造体と値だけのenumの配列の `Eq` は、別の検査で確かめる
    let ts := Trait.all.filter fun t => derivable t row && !(t == .eq && ["levels", "inners"].contains tag)
    let given := if ty.endsWith ">" then ty ++ " " else ty
    written s!"accept_{tag}" (uses ++ [derived ts ++ s!"struct Plain_{tag} \{ int n; {ty} v; }", derived [.clone] ++ "struct AnyOf<T> { int n; T v; }"])
      [s!"Plain_{tag} x;", "x.n = 5;", s!"Plain_{tag} y = x.clone();", "y.n = 6;", s!"AnyOf<{given}> p;", "p.n = 7;", s!"AnyOf<{given}> q = p.clone();", "q.n = 8;", say "{x.n} {y.n} {p.n} {q.n}"] ["5 6 7 8"]) ++
  [ written "accept_usage" ["interface Greet { int hi(); }", "#[derive(Eq)]\n#[derive(Clone)]\nstruct Greeter with Ord { int x; }", "impl Greeter for Greet { int hi() { return self.x + 1; } }", "enum Color { Red }"]
      ["Greeter a = {x: 1};", "Greeter b = a.clone();", "b.x = 2;", say "{a.hi()} {b.hi()} {a == b} {a < b} {Color::Red}"] ["2 3 false true 0"] ]

end CmVerify.Items.Cm.Gen06
