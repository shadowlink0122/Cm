import CmVerify.Items.Cm.Mem02.Places

/-!
# CM-MEM-02 の、配列リテラルで初期化する検査

配列リテラルで初期化した配列の、全ての要素を読む。

- `literal_`: 全ての要素を書いた（入れ子の）リテラルが、書いた位置に入る
- `partial_`: 要素の数の少ないリテラルは、書いた要素が先頭から入り、残りの要素がゼロ値になる
- `literal_alias_`: 固定長配列の型の別名で宣言した変数も、元の型で宣言した変数と同じ値になる

期待値は、リテラルを値の並び（1次元から3次元の入れ子）で表して、`Spec.Grid.literal1`、`literal2`、`literal3` から求める。

リテラルの省き方は、次の3つである。

- `outer<m>`: いちばん外側の要素を、先頭の `m` 個だけ書く（1次元なら、先頭の `m` 個の要素。多次元なら、先頭の `m` 個の部分配列）
- `inner<m>`: いちばん内側のリテラルを、どれも先頭の `m` 個だけ書く（2次元以上）
- `empty`: 要素を1つも書かない（`[]`）
-/

namespace CmVerify.Items.Cm.Mem02

open CmVerify.Gen
open CmVerify.Spec

/-- 配列リテラル（要素は、値の番号） -/
inductive Lit where
  /-- 1次元のリテラル -/
  | one (xs : List Nat)
  /-- 2段の入れ子のリテラル -/
  | two (xss : List (List Nat))
  /-- 3段の入れ子のリテラル -/
  | three (xsss : List (List (List Nat)))
  deriving Repr, BEq, Inhabited

/-- 値の並びを、Cmの配列リテラルにする -/
def bracket (items : List String) : String := "[" ++ ", ".intercalate items ++ "]"

namespace Lit

/-- Cmのソースでの表記 -/
def text (e : Elem) : Lit → String
  | .one xs => bracket (xs.map e.lit)
  | .two xss => bracket (xss.map fun xs => bracket (xs.map e.lit))
  | .three xsss => bracket (xsss.map fun xss => bracket (xss.map fun xs => bracket (xs.map e.lit)))

/-- このリテラルで初期化した、形 `sh` の配列（`Spec.Grid` の規則9） -/
def grid (sh : Shape) : Lit → Option (Grid (Option Nat))
  | .one xs =>
    match sh.nums with
    | [n] => Grid.literal1 none n (xs.map some)
    | _ => none
  | .two xss =>
    match sh.nums with
    | [inner, outer] => Grid.literal2 none inner outer (xss.map (·.map some))
    | _ => none
  | .three xsss =>
    match sh.nums with
    | [inner, middle, outer] => Grid.literal3 none inner middle outer (xsss.map (·.map (·.map some)))
    | _ => none

/-- いちばん外側の要素を、先頭の `m` 個だけにする -/
def takeOuter (m : Nat) : Lit → Lit
  | .one xs => .one (xs.take m)
  | .two xss => .two (xss.take m)
  | .three xsss => .three (xsss.take m)

/-- いちばん内側のリテラルを、どれも先頭の `m` 個だけにする -/
def takeInner (m : Nat) : Lit → Lit
  | .one xs => .one (xs.take m)
  | .two xss => .two (xss.map (·.take m))
  | .three xsss => .three (xsss.map (·.map (·.take m)))

/-- 要素を1つも書かないリテラル -/
def empty : Lit → Lit
  | .one _ => .one []
  | .two _ => .two []
  | .three _ => .three []

end Lit

/-- 全ての要素を書いたリテラル（要素は、位置から決まる番号の値） -/
def fullLit (e : Elem) (sh : Shape) (shift : Nat := 0) : Lit :=
  let codes := (List.range sh.count).map fun p => codeAt e p shift
  match sh.nums with
  | [_] => .one codes
  | [inner, _] => .two (Grid.chunks inner codes)
  | [inner, middle, _] => .three (Grid.chunks middle (Grid.chunks inner codes))
  | _ => .one []

/-- リテラルの省き方 -/
inductive Cut where
  | outer (m : Nat)
  | inner (m : Nat)
  | empty
  deriving Repr, BEq, Inhabited

namespace Cut

/-- 検査の名前に使う名前 -/
def tag : Cut → String
  | .outer m => s!"outer{m}"
  | .inner m => s!"inner{m}"
  | .empty => "empty"

/-- リテラルを省く -/
def apply (c : Cut) (l : Lit) : Lit :=
  match c with
  | .outer m => l.takeOuter m
  | .inner m => l.takeInner m
  | .empty => l.empty

end Cut

/-- リテラル `l` で初期化した配列を、場所 `spot` に宣言して、全ての要素を読む検査（`spot` は、ローカル変数、`static` 変数、グローバル変数） -/
def initCase (name : String) (spot : Spot) (e : Elem) (sh : Shape) (l : Lit) (what : String) : ExecCase :=
  let g := (l.grid sh).getD (zeroed sh)
  let ty := arrayTy e sh
  let (decls, setup, path, guards) :=
    match spot with
    | .global => ([s!"{ty} g_{name} = {l.text e};"], [], s!"g_{name}", false)
    | .static => ([], [s!"static {ty} a = {l.text e};"], "a", false)
    | _ =>
      ([], [s!"long before = {beforeValue} as long;", s!"{ty} a = {l.text e};", s!"long after = {afterValue} as long;"],
       "a", true)
  { name
    imports := ["std::io::print"]
    decls := e.decls ++ sh.decls ++ decls
    body := setup ++ dumpLoop "r" e sh path ++ (if guards then [printAll ["before", "after"]] else [])
    expect := dumpLines e g what ++ (if guards then [guardLine] else []) }

/-- 全ての要素を書いたリテラルで初期化する検査 -/
def literalCase (spot : Spot) (e : Elem) (sh : Shape) : ExecCase :=
  initCase s!"literal_{caseTail spot e sh}" spot e sh (fullLit e sh) "全ての要素を書いたリテラルで初期化した配列"

/-- 要素の数の少ないリテラルで初期化する検査 -/
def partialCase (spot : Spot) (cut : Cut) (e : Elem) (sh : Shape) : ExecCase :=
  initCase s!"partial_{cut.tag}_{caseTail spot e sh}" spot e sh (cut.apply (fullLit e sh))
    "要素の数の少ないリテラルで初期化した配列"

-- リテラルの表記の例
#guard (fullLit .int (Shape.plain [2, 3])).text .utiny == "[[3, 5], [7, 9], [11, 13]]"
#guard ((Cut.outer 1).apply (fullLit .int (Shape.plain [2, 3]))).text .utiny == "[[3, 5]]"
#guard ((Cut.inner 1).apply (fullLit .int (Shape.plain [2, 3]))).text .utiny == "[[3], [7], [11]]"
#guard (Cut.empty.apply (fullLit .int (Shape.plain [2, 3]))).text .utiny == "[]"
#guard (fullLit .int (Shape.plain [2, 1, 2])).text .utiny == "[[[3, 5]], [[7, 9]]]"
-- 全ての要素を書いたリテラルで初期化した配列は、全ての要素へ同じ番号の値を書いた配列と同じである
#guard ([[1], [5], [4, 3], [3, 4], [2, 3, 5], [4, 1, 2]].map Shape.plain).all fun sh =>
  (fullLit .int sh).grid sh == some (filled .int sh)
-- 省いたリテラルで初期化した配列は、書いた要素が先頭から入り、残りがゼロ値になる
#guard (((Cut.outer 2).apply (fullLit .int (Shape.plain [5]))).grid (Shape.plain [5])).map (·.cells)
  == some [some 1, some 2, none, none, none]
#guard (((Cut.outer 1).apply (fullLit .int (Shape.plain [2, 3]))).grid (Shape.plain [2, 3])).map (·.cells)
  == some [some 1, some 2, none, none, none, none]
#guard (((Cut.inner 1).apply (fullLit .int (Shape.plain [2, 3]))).grid (Shape.plain [2, 3])).map (·.cells)
  == some [some 1, none, some 3, none, some 5, none]
#guard ((Cut.empty.apply (fullLit .int (Shape.plain [2, 3]))).grid (Shape.plain [2, 3])).map (·.cells)
  == some [none, none, none, none, none, none]
#guard (((Cut.outer 2).apply (fullLit .int (Shape.plain [2, 3, 5]))).grid (Shape.plain [2, 3, 5])).map (·.cells)
  == some ((List.range 12).map (fun p => some (p + 1)) ++ List.replicate 18 none)

/-! ## 型の別名 -/

/-- 固定長配列の型の別名で宣言した変数を、配列リテラルで初期化する検査 -/
def aliasLiteral (name : String) (decls : List String) (ty literal shown expect : String) : ExecCase :=
  { name := s!"literal_alias_{name}", decls, body := [s!"{ty} a = {literal};", s!"println(\"{shown}\");"], expect := [.exact expect] }

/-- リテラルの要素の型と、別名の要素の型が同じ形 -/
def aliasLiteralSame : ExecCase := aliasLiteral "int" ["typedef Ints = int[3];"] "Ints" "[1, -2, 3]" "{a[0]} {a[1]} {a[2]}" "1 -2 3"

/-- リテラルの要素を、別名の要素の型へ合わせる形 -/
def aliasLiteralBroken : List ExecCase := [
  aliasLiteral "long" ["typedef Longs = long[3];"] "Longs" "[1, -2, 3]" "{a[0]} {a[1]} {a[2]}" "1 -2 3",
  aliasLiteral "float" ["typedef Floats = float[2];"] "Floats" "[1.5, 2.5]" "{a[0]} {a[1]}" "1.5 2.5",
  aliasLiteral "struct" ["struct Spot { int x; int y; }", "typedef Spots = Spot[2];"] "Spots" "[{ x: 1, y: 2 }, { x: 3, y: 4 }]" "{a[0].x} {a[1].y}" "1 4" ]

end CmVerify.Items.Cm.Mem02
