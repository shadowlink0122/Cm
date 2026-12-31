import CmVerify.Items.Cm.Conv05.Paths

/-!
# CM-CONV-05 の、`as` を書かないenumから整数への変換

`docs/design/CANONICAL_SPEC.md` の10.16節は、値enumを「`int`と互換」と定めている。
enumの値を、`as` を書かずに `int` の位置へ書いた結果が、`int` へ変換した値になることを確かめる。
`long` と `isize` の位置へ書いた結果は、10.3節の拡大（`int→long` は「暗黙可・無診断」）で、`int` の値を64ビットへ広げた値になる。

enum（`Level` と `Edge`）と、変換先の型（`int`、`long`、`isize`）の組ごとに、次の検査を作る。

- `imp_name_<型>_<enum>`: バリアントの名前でローカル変数を初期化する
- `imp_local_<型>_<enum>`: enumのローカル変数で、ローカル変数を初期化する
- `imp_store_<型>_<enum>`: バリアントの名前を、ローカル変数へ代入する
- `imp_pass_<型>_<enum>`: バリアントの名前を、実引数に書く
- `imp_field_<型>_<enum>`: バリアントの名前を、構造体リテラルのフィールドに書く
- `imp_array_<型>_<enum>`: バリアントの名前を、配列リテラルの要素に書く
- `imp_localconst_<型>_<enum>`: バリアントの名前でローカルの `const` を初期化する
- `imp_globalconst_<型>_<enum>`: バリアントの名前でグローバルの `const` を初期化する
- `imp_globalinit_<型>_<enum>`: バリアントの名前でグローバル変数を初期化する

仮引数で受けた値を変換する形（`return`、初期化、代入、実引数）は、`CmVerify/Items/Cm/Conv05/Functions.lean` の関数が通す。
演算子の被演算子と、配列の添字に書く形は、`CmVerify/Items/Cm/Conv05/Operands.lean` が通す。
-/

namespace CmVerify.Items.Cm.Conv05

open CmVerify.Gen
open CmVerify.Spec

/-- 型 `t` の値を1つ持つ構造体 -/
def cellSource (t : IntTy) : String := s!"struct Cell_{t.name} \{ {t.name} v; }"

/-- 型 `t` の値をそのまま返す関数 -/
def takeSource (t : IntTy) : String := s!"{t.name} take_{t.name}({t.name} n) \{ return n; }"

/-- `as` を書かない変換の経路 -/
def implicitPaths : List Path := [
  { tag := "imp_name"
    decls := fun _ _ => []
    body := fun e t => perVariant e fun v i => [s!"{t.name} x{i} = {v};", printOf s!"x{i}"] },
  { tag := "imp_local"
    decls := fun _ _ => []
    body := fun e t => perVariant e fun v i => [s!"{e.ty} d{i} = {v};", s!"{t.name} x{i} = d{i};", printOf s!"x{i}"] },
  { tag := "imp_store"
    decls := fun _ _ => []
    body := fun e t => s!"{t.name} x = 0;" :: perVariant e fun v _ => [s!"x = {v};", printOf "x"] },
  { tag := "imp_pass"
    decls := fun _ t => [takeSource t]
    body := fun e t => perVariant e fun v _ => [printOf s!"take_{t.name}({v})"] },
  { tag := "imp_field"
    decls := fun _ t => [cellSource t]
    body := fun e t => perVariant e fun v i =>
      [s!"Cell_{t.name} c{i} = Cell_{t.name} \{ v: {v} };", printOf s!"c{i}.v"] },
  { tag := "imp_array"
    decls := fun _ _ => []
    body := fun e t => [
      s!"{t.name}[{e.size}] xs = {e.arrayLiteral};",
      s!"for (int i = 0; i < {e.size}; i++) \{",
      "    " ++ printOf "xs[i]",
      "}" ] },
  { tag := "imp_localconst"
    decls := fun _ _ => []
    body := fun e t => perVariant e fun v i => [s!"const {t.name} k{i} = {v};", printOf s!"k{i}"] },
  { tag := "imp_globalconst"
    decls := fun e t => perVariant e fun v i => [s!"const {t.name} IK_{t.name}_{e.tag}_{i} = {v};"]
    body := fun e t => perVariant e fun _ i => [printOf s!"IK_{t.name}_{e.tag}_{i}"] },
  { tag := "imp_globalinit"
    decls := fun e t => perVariant e fun v i => [s!"{t.name} iv_{t.name}_{e.tag}_{i} = {v};"]
    body := fun e t => perVariant e fun _ i => [printOf s!"iv_{t.name}_{e.tag}_{i}"] } ]

/-- `as` を書かない変換の経路の検査 -/
def implicitPathCases : List ExecCase :=
  implicitPaths.flatMap fun p => convEnums.flatMap fun e => implicitTypes.map (pathCase p e)

-- 経路の名前は、`as` を書く経路と重ならない
#guard (dedup ((paths ++ implicitPaths).map (·.tag))).length == paths.length + implicitPaths.length
-- 検査の本体
#guard ((implicitPaths.find? (·.tag == "imp_store")).map fun p => (pathCase p levelEnum .long).body) == some [
  "long x = 0;",
  "x = Level::Low;", "println(\"{x}\");",
  "x = Level::Mid;", "println(\"{x}\");",
  "x = Level::High;", "println(\"{x}\");" ]
#guard ((implicitPaths.find? (·.tag == "imp_field")).map fun p => (pathCase p levelEnum .long).body.take 2) == some [
  "Cell_long c0 = Cell_long { v: Level::Low };",
  "println(\"{c0.v}\");" ]
-- 期待する行
#guard implicitPaths.all fun p => (pathCase p levelEnum .long).expect.map (·.text) == ["-5", "-4", "100"]

end CmVerify.Items.Cm.Conv05
