import CmVerify.Items.Cm.Op14.Kinds

/-!
# CM-OP-14 の、値だけのenumの `==` と `!=` の検査

ペイロードを持つバリアントが1つも無いenum（値だけのenum）どうしの `==` と `!=` を確かめる。

- 値を省略したenum、値を明示したenum、省略と明示の混ざったenumを使う
- バリアントの値は、どのenumでも互いに違う（同じバリアントのときにだけ等しい）
- 値は、バリアントを並べた表を持つ関数が、実行時に作る（違う番号から、同じバリアントの値も作る）
- 値どうしの比較は、全ての値の組を、3つの書き方で求める（`Kinds.lean` の `directCase`）
- バリアントの名前（定数）との比較は、値ごとに、全ての名前との比較を1行に並べる
-/

namespace CmVerify.Items.Cm.Op14

open CmVerify.Gen
open CmVerify.Spec

/-- 値だけのenum -/
structure ValueEnum where
  /-- 型の名前 -/
  name : String
  /-- バリアントの名前と、明示した値（省略したら `none`） -/
  variants : List (String × Option Int)
  deriving Inhabited

namespace ValueEnum

/-- enumの宣言 -/
def decl (e : ValueEnum) : String :=
  let items := e.variants.map fun (n, v) =>
    match v with
    | some x => s!"{n} = {x}"
    | none => n
  s!"enum {e.name} \{ {", ".intercalate items} }"

/-- バリアントの値（省略したバリアントは、先頭なら `0`、それ以外は前の値に `1` を足した値） -/
def values (e : ValueEnum) : List Int :=
  (e.variants.foldl (fun (acc, next) (_, v) => let x := v.getD next; (acc ++ [x], x + 1)) (([] : List Int), (0 : Int))).1

/-- バリアントの名前 -/
def names (e : ValueEnum) : List String := e.variants.map (·.1)

/-- 6つの値（バリアントを順に繰り返す。値のタグは、バリアントの番号） -/
def kind (e : ValueEnum) : Kind :=
  let idx := (List.range 6).map (· % e.variants.length)
  let lits := idx.map fun i => s!"{e.name}::{e.names.getD i "?"}"
  { name := e.name
    ty := e.name
    decls := [e.decl]
    atoms := idx.map fun i => Equal.Value.variant i none
    labels := lits
    src := { tables := [table e.name "atoms" lits], value := fun i => s!"atoms[{i}]" } }

end ValueEnum

/-- 値を省略したenum（`enums.md` の「Enum型の定義」の例） -/
def statusEnum : ValueEnum := { name := "Status", variants := [("Ok", none), ("Error", none), ("Pending", none)] }

/-- 値を明示したenum（`enums.md` の「値の指定とオートインクリメント」の例） -/
def colorEnum : ValueEnum := { name := "Color", variants := [("Red", some 1), ("Green", some 2), ("Blue", some 4)] }

/-- 省略と明示の混ざったenum（`enums.md` の「値の指定とオートインクリメント」の例） -/
def directionEnum : ValueEnum :=
  { name := "Direction", variants := [("North", none), ("East", none), ("South", some 10), ("West", none)] }

/-- 6つのバリアントの全てに値を明示したenum（構造体のフィールドとenumのペイロードの検査で使うものと同じ） -/
def toneEnum : ValueEnum :=
  { name := "Tone", variants := (toneNames.zip [1, 2, 4, 8, 16, 32]).map fun (n, v) => (n, some v) }

/-- 検査する、値だけのenum -/
def valueEnums : List ValueEnum := [statusEnum, colorEnum, directionEnum, toneEnum]

/--
値だけのenumの値と、バリアントの名前（定数）の `==` か `!=` の検査。

値ごとに、全てのバリアントの名前との比較を、1行に並べて出力する。
-/
def valueNameCase (e : ValueEnum) (rel : Rel) : ExecCase :=
  let k := e.kind
  { name := s!"value_enum_name_{rel.name}_{e.name}"
    decls := k.decls ++ [atomMakerDecl k false]
    body := [
      s!"for (int n = 0; n < {k.atoms.length}; n++) \{",
      s!"    {e.name} x = {atomMaker k false}(n);",
      "    println(\"" ++ " ".intercalate (e.names.map fun v => "{" ++ s!"x {rel.symbol} {e.name}::{v}" ++ "}") ++ "\");",
      "}" ]
    expect := (List.range k.atoms.length).map fun i =>
      lineOf ((List.range e.variants.length).map fun tag => rel.evalTag (k.atom i) tag)
        s!"{k.label i} と、全てのバリアントの名前との {rel.symbol}" }

/-- 値だけのenumの検査（値どうしの比較と、バリアントの名前との比較） -/
def valueEnumCases : List ExecCase :=
  valueEnums.flatMap fun e => directCases "value_enum" e.kind ++ Rel.all.map (valueNameCase e)

-- 宣言の形
#guard statusEnum.decl == "enum Status { Ok, Error, Pending }"
#guard colorEnum.decl == "enum Color { Red = 1, Green = 2, Blue = 4 }"
#guard directionEnum.decl == "enum Direction { North, East, South = 10, West }"
#guard toneEnum.decl == toneDecl && toneEnum.kind.src.tables == toneKind.src.tables
-- バリアントの値（`enums.md` の注釈では、`Direction` は `0`、`1`、`10`、`11` である）
#guard statusEnum.values == [0, 1, 2] && colorEnum.values == [1, 2, 4] && directionEnum.values == [0, 1, 10, 11]
-- バリアントの値は、どのenumでも互いに違う（同じバリアントであることと、値が同じであることが一致する）
#guard valueEnums.all fun e => (dedup e.values).length == e.variants.length
-- 値は6つあり、バリアントが6つより少ないenumでは、違う番号から作った同じバリアントの値がある
#guard valueEnums.all fun e => e.kind.atoms.length == 6 && e.kind.labels.length == 6
#guard [statusEnum, colorEnum, directionEnum].all fun e =>
  (allPairs 6).any fun (i, j) => i != j && (Equal.eq (e.kind.atom i) (e.kind.atom j)).val
-- 表と、出力の文の形
#guard directionEnum.kind.src.tables ==
  ["Direction[6] atoms = [Direction::North, Direction::East, Direction::South, Direction::West, Direction::North, Direction::East];"]
#guard (valueNameCase colorEnum .eq).body[2]? == some "    println(\"{x == Color::Red} {x == Color::Green} {x == Color::Blue}\");"
-- 期待する行
#guard ((valueNameCase colorEnum .eq).expect.map (·.text)) == [
  "true false false", "false true false", "false false true", "true false false", "false true false", "false false true" ]
#guard ((valueNameCase colorEnum .ne).expect.map (·.text)) == [
  "false true true", "true false true", "true true false", "false true true", "true false true", "true true false" ]
#guard (((directCase "value_enum" statusEnum.kind .eq false).expect.take 6).map (·.text)) == [
  "true true true", "false false false", "false false false", "true true true", "false false false", "false false false" ]

end CmVerify.Items.Cm.Op14
