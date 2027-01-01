import CmVerify.Gen.Basic
import CmVerify.Gen.Zero

/-!
# 型の一覧を使う検査の、ソースの部品

`CmVerify/Gen/Zero.lean` の型の一覧から、宣言や値の検査を作るときに、いくつかの検証項目で共通に使うもの。
-/

namespace CmVerify.Gen.Zero

/-- スタックを `0` でない値で埋める関数（ゼロにし忘れた変数で、`0` でない値が読まれるようにする） -/
def dirty : String := fn "long dirty(int n)" [
  "long[80] room;",
  "for (int i = 0; i < 80; i++) {",
  "    room[i] = -6510615555426900571 + n;",
  "}",
  "long s = 0;",
  "for (int i = 0; i < 80; i++) {",
  "    s = s + room[(i * 7 + n) % 80];",
  "}",
  "return s;" ]

/-- 字下げを1段足す -/
def inner (ls : List String) : List String := ls.map ("    " ++ ·)

namespace Kind

/-- 型に別名を付けて、別名で書く（`Point*[3] a;` のように、直接書くと構文エラーになる宣言で使う） -/
def byName (k : Kind) (name : String) : Kind := { k with type := name, decls := k.decls ++ [s!"typedef {name} = {k.type};"] }

/-- スライスの型の、ゼロ値と違う値の要素 -/
def elements (k : Kind) : List String :=
  if k.tag.endsWith "bigs" then [bigSource] else if k.tag.endsWith "strings" then ["\"a\"", "\"bc\""] else ["-70001", "12"]

/-- 変数 `v` へ、ゼロ値と違う値を入れる文（スライスは、空のスライスへ要素を足す） -/
def put (k : Kind) (v : String := "v") : List String :=
  if k.family == .slice then k.elements.map fun e => s!"{v}.push({e});" else [s!"{v} = {k.source};"]

end Kind

/-- 場所や書き方を変えるときに使う、代表の型 -/
def mainKinds : List Kind :=
  ["utiny", "int", "long", "bool", "double", "string", "pointer", "color", "point", "deep", "num", "shape", "crate", "trio", "points", "ints", "strings"].map kind

/-- スライスでない型 -/
def noSlices (ks : List Kind) : List Kind := ks.filter (·.family != .slice)

/-- 本体と、期待する行を、そのまま書いた検査 -/
def written (name : String) (body expect : List String) (decls : List String := []) : ExecCase :=
  { name, decls, body, expect := expect.map fun t => .exact t }

/-- 検査の並びを、`n` 件ずつのまとまりにする -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i + 1}", cases := (cs.drop (i * n)).take n }

-- スライスの要素の並びは、`source` のリテラルと同じである
#guard (kinds.filter (·.family == .slice)).all fun k => s!"[{", ".intercalate k.elements}]" == k.source
-- 代表の型は、どれも、一覧にある
#guard mainKinds.all fun k => k.tag != "" && kinds.any (·.tag == k.tag)

end CmVerify.Gen.Zero
