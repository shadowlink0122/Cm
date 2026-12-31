import CmVerify.Item
import CmVerify.Spec.Enum

/-!
# CM-CONV-05 の、値enumの宣言と、期待する行の作り方

検査に使う値enumの宣言を、バリアントの名前と、宣言に書いた値の並びで持つ。
バリアントに割り当てられる値は、宣言に書いた値の並びから、`CmVerify/Spec/Enum.lean` の `assign` で求める（検査の側では値を書かない）。

変換の期待値は、同じモジュールの `toInt`（enumの値から整数へ）と `ofInt`（整数からenumの値へ）で求める。
-/

namespace CmVerify.Items.Cm.Conv05

open CmVerify.Gen
open CmVerify.Spec

/-- 値enumの宣言 -/
structure EnumDecl where
  /-- 関数や変数の名前に使う表記（小文字） -/
  tag : String
  /-- Cmのソースでの型の名前（入れ子のenumは `Category::Sub` の形） -/
  ty : String
  /-- バリアントの名前と、宣言に書いた値（省いたものは `none`） -/
  variants : List (String × Option Int)
  /-- 宣言のソース（入れ子のenumは、外側の宣言の全体） -/
  source : String
  deriving Inhabited

/-- バリアント1つの、宣言での書き方 -/
def variantSource (v : String × Option Int) : String :=
  match v.2 with
  | some x => s!"{v.1} = {x}"
  | none => v.1

/-- 入れ子でないenumの宣言を作る（`trailing` が真なら、最後のバリアントの後にカンマを置く） -/
def plain (tag ty : String) (variants : List (String × Option Int)) (trailing : Bool := false) : EnumDecl :=
  let list := ", ".intercalate (variants.map variantSource) ++ (if trailing then "," else "")
  { tag, ty, variants, source := s!"enum {ty} \{ {list} }" }

namespace EnumDecl

/-- バリアントの名前 -/
def names (e : EnumDecl) : List String := e.variants.map (·.1)

/-- バリアントに割り当てられる値（宣言の順） -/
def values (e : EnumDecl) : List Int := Spec.Enum.assign (e.variants.map (·.2))

/-- バリアントの名前と値の組 -/
def members (e : EnumDecl) : List (String × Int) := e.names.zip e.values

/-- バリアントの数 -/
def size (e : EnumDecl) : Nat := e.variants.length

/-- Cmのソースでのバリアントの書き方（`Level::Low` の形） -/
def variant (e : EnumDecl) (name : String) : String := s!"{e.ty}::{name}"

/-- 全てのバリアントを並べた配列リテラル -/
def arrayLiteral (e : EnumDecl) : String := s!"[{", ".intercalate (e.names.map e.variant)}]"

/-- バリアントの値の、`int` としてのビット列 -/
def bits (e : EnumDecl) : List (BitVec 32) := Spec.Enum.bits e.values

/-- 定理に書く、バリアントの値のビット列の並び（`[4294967291#32, 100#32]` の形） -/
def bitsTerm (e : EnumDecl) : String :=
  s!"[{", ".intercalate (e.bits.map fun b => s!"{b.toNat}#32")}]"

/-- 宣言が検査に使えるか（値が全て `int` に収まり、同じ値のバリアントが無い） -/
def valid (e : EnumDecl) : Bool :=
  e.values.all Spec.Enum.fits && (dedup e.values).length == e.values.length && !e.variants.isEmpty

end EnumDecl

/-- 値を全て省いたenum -/
def plainEnum : EnumDecl :=
  plain "plain" "Plain" [("First", none), ("Second", none), ("Third", none), ("Fourth", none)]

/-- 値を全て書いたenum（値は、チュートリアルの `Color` と同じ） -/
def fixedEnum : EnumDecl := plain "fixed" "Fixed" [("Red", some 1), ("Green", some 2), ("Blue", some 4)]

/-- 途中だけ値を書いたenum（チュートリアルの `Direction` と同じ） -/
def directionEnum : EnumDecl :=
  plain "direction" "Direction" [("North", none), ("East", none), ("South", some 10), ("West", none)]

/-- 負の値から始まり、途中で値が飛ぶenum -/
def levelEnum : EnumDecl := plain "level" "Level" [("Low", some (-5)), ("Mid", none), ("High", some 100)]

/-- 負の値から、省いた値で `0` をまたぐenum -/
def crossEnum : EnumDecl := plain "cross" "Cross" [("Below", some (-1)), ("Origin", none), ("Above", none)]

/--
`int` の範囲の両端と、狭い型の範囲の境目の値を持つenum。
`255` と `256` は8ビット、`32768` と `65536` は16ビットの境目である。
-/
def edgeEnum : EnumDecl :=
  plain "edge" "Edge" [
    ("Lowest", some (-2147483648)), ("AfterLowest", none), ("Minus", some (-1)), ("Zero", none), ("One", none),
    ("Byte", some 255), ("ByteNext", none), ("Half", some 32768), ("Big", some 65536), ("Highest", some 2147483647) ]

/-- 値を大きい方から書いたenum（省いた値は、最大の値ではなく、前の値に `1` を足した値になる） -/
def downEnum : EnumDecl :=
  plain "down" "Down" [("Top", some 30), ("Middle", some 20), ("Bottom", some 10), ("After", none)]

/-- 最後のバリアントだけ値を書いたenum -/
def tailEnum : EnumDecl := plain "tail" "Tail" [("Head", none), ("Next", none), ("Last", some 7)]

/-- 最初のバリアントだけ値を書いたenum -/
def leadEnum : EnumDecl := plain "lead" "Lead" [("Start", some 3), ("Follow", none), ("Finish", none)]

/-- バリアントが1つだけのenum -/
def singleEnum : EnumDecl := plain "single" "Single" [("Only", some 42)]

/-- 最後のバリアントの後にカンマを置いたenum（`docs/design/cm_grammar.md` の `enum_decl` は、最後のカンマを許す） -/
def commaEnum : EnumDecl := plain "comma" "Comma" [("Pre", none), ("Set", some 5), ("Post", none)] (trailing := true)

/-- 入れ子のenumを持つenumの宣言（チュートリアルの「ネスト型宣言」と、仕様書の6.2節の例） -/
def categorySource : String := "enum Category { enum Sub { MEM = 10, REG, }, A = 5, B, }"

/-- 入れ子の宣言を持つenum（入れ子の宣言は、値の割り当てに影響しない） -/
def categoryEnum : EnumDecl :=
  { tag := "category", ty := "Category", variants := [("A", some 5), ("B", none)], source := categorySource }

/-- enumの中に宣言したenum -/
def subEnum : EnumDecl :=
  { tag := "sub", ty := "Category::Sub", variants := [("MEM", some 10), ("REG", none)], source := categorySource }

/-- 構造体の中に宣言したenum（仕様書の6.2節の例の `Outer::Mode`） -/
def modeEnum : EnumDecl :=
  { tag := "mode", ty := "Outer::Mode", variants := [("FAST", none), ("SLOW", none)]
    source := "struct Outer { struct Inner { int mem; }; enum Mode { FAST, SLOW, } Inner inner; Mode mode; }" }

/-- 2段の入れ子の中に宣言したenum（仕様書の6.2節は、入れ子の深さを任意とする） -/
def deepEnum : EnumDecl :=
  { tag := "deep", ty := "Shell::Core::Run", variants := [("Idle", some 7), ("Busy", none), ("Halt", some (-1))]
    source := "struct Shell { struct Core { enum Run { Idle = 7, Busy, Halt = -1 } int load; }; int rank; }" }

/--
バリアントの間に、入れ子のenumと構造体の宣言を置いたenumの宣言。
`docs/design/cm_grammar.md` の `enum_body_item` は、バリアントと入れ子の型の宣言を、どの順にも並べられる。
-/
def mixedSource : String :=
  "enum Mixed { Zero, enum Inner { P = 3, Q, }, One, Two = 7, struct Extra { int n; }, Eight }"

/-- 入れ子の宣言の次に、値を省いたバリアントを置いたenum（入れ子の宣言が値を消費しないなら、`One` は `1`、`Eight` は `8` である） -/
def mixedEnum : EnumDecl :=
  { tag := "mixed", ty := "Mixed", variants := [("Zero", none), ("One", none), ("Two", some 7), ("Eight", none)]
    source := mixedSource }

/-- バリアントの間に宣言したenum -/
def innerEnum : EnumDecl :=
  { tag := "inner", ty := "Mixed::Inner", variants := [("P", some 3), ("Q", none)], source := mixedSource }

/-- 最初のバリアントの前に、入れ子のenumの宣言を置いたenumの宣言 -/
def frontSource : String := "enum Front { enum Tag { T = 9, U, }, Head, Next }"

/-- 入れ子の宣言の次の、最初のバリアントの値を省いたenum（入れ子の宣言が値を消費しないなら、`Head` は `0` である） -/
def frontEnum : EnumDecl :=
  { tag := "front", ty := "Front", variants := [("Head", none), ("Next", none)], source := frontSource }

/-- 最初のバリアントの前に宣言したenum -/
def tagEnum : EnumDecl :=
  { tag := "tag", ty := "Front::Tag", variants := [("T", some 9), ("U", none)], source := frontSource }

/--
値を、10進でない整数リテラルと、桁区切りのある整数リテラルで書いたenum（`docs/design/cm_grammar.md` の `integer_literal`）。
バリアントの値は、同じ表記をLeanのリテラルとして書いたものである。
-/
def radixEnum : EnumDecl :=
  { tag := "radix", ty := "Radix"
    variants := [("Hex", some 0x10), ("Bin", some 0b101), ("Oct", some 0o17), ("Sep", some 1000), ("After", none),
      ("Top", some 0x7FFFFFFF)]
    source := "enum Radix { Hex = 0x10, Bin = 0b101, Oct = 0o17, Sep = 1_000, After, Top = 0x7FFF_FFFF }" }

/-- 値の割り当てを確かめるenumの全て -/
def valueEnums : List EnumDecl := [
  plainEnum, fixedEnum, directionEnum, levelEnum, crossEnum, edgeEnum, downEnum, tailEnum, leadEnum, singleEnum,
  commaEnum, categoryEnum, subEnum, modeEnum, deepEnum, mixedEnum, innerEnum, frontEnum, tagEnum, radixEnum ]

/-- `as` で変換する整数の型の全て -/
def intTypes : List IntTy := IntTy.arith ++ IntTy.sized

/-- `as` を書かずに変換する先の型（10.3節で、`int` からの変換が診断なしで受理される、符号付きの型） -/
def implicitTypes : List IntTy := [.int, .long, .isize]

/-- 変換を、型と経路の全ての組で確かめるenum -/
def convEnums : List EnumDecl := [levelEnum, edgeEnum]

/-- 値が型の範囲に収まるか -/
def inType (t : IntTy) (v : Int) : Bool := t.minVal ≤ v && v ≤ t.maxVal

/-- 型の値の表記として読めるか（値を規定しない行の受け付け方） -/
def acceptsInt (t : IntTy) (s : String) : Bool :=
  match s.toInt? with
  | some v => inType t v
  | none => false

/-- 値を規定しない整数の行 -/
def unspecLine (t : IntTy) (what : String) : Line := Line.unspec s!"{t.name} の値" (acceptsInt t) what

/-- 意味論の結果を、型 `t` の値の行にする -/
def lineOf (t : IntTy) (r : Res (BitVec w)) (what : String) : Line :=
  if r.panic || r.unspec then unspecLine t what else Line.exact (Spec.Int.format t.signed r.val) what

/-- 真偽の結果の行（`println` は `true` か `false` を出す） -/
def boolLine (unspec : Bool) (b : Bool) (what : String) : Line :=
  if unspec then Line.unspec "bool の値" (fun s => s == "true" || s == "false") what
  else Line.exact (if b then "true" else "false") what

/-- enumの値（値が `v` のバリアント）から、型 `t` への変換の結果 -/
def toRes (e : EnumDecl) (t : IntTy) (v : Int) : Res (BitVec t.width) :=
  Spec.Enum.toInt e.bits t.width (BitVec.ofInt 32 v)

/-- enumの値（値が `v` のバリアント）の、`int` としての値 -/
def asInt (e : EnumDecl) (v : Int) : Res (BitVec 32) := Spec.Enum.toInt e.bits 32 (BitVec.ofInt 32 v)

/-- 型 `t` の値 `n` から、enumへの変換の結果 -/
def ofRes (e : EnumDecl) (t : IntTy) (n : Int) : Res (BitVec 32) :=
  Spec.Enum.ofInt e.bits t.signed (BitVec.ofInt t.width n)

/-- 2つの結果のどちらかが規定しないなら、規定しない結果にする（値は後の結果のもの） -/
def after (first : Res α) (second : Res β) : Res β :=
  { panic := first.panic || second.panic, unspec := first.unspec || second.unspec, val := second.val }

/-- 型 `src` の値 `n` をenumへ変換し、その結果を型 `dst` へ変換した結果 -/
def roundRes (e : EnumDecl) (src dst : IntTy) (n : Int) : Res (BitVec dst.width) :=
  let a := ofRes e src n
  after a (Spec.Enum.toInt e.bits dst.width a.val)

/-- enumの値（値が `v` のバリアント）を型 `t` へ変換した結果の行 -/
def toLine (e : EnumDecl) (t : IntTy) (m : String × Int) : Line :=
  lineOf t (toRes e t m.2) s!"{e.variant m.1} から {t.name} へ"

/-- 型 `src` の値 `n` をenumへ変換し、`int` へ戻した結果の行 -/
def ofLine (e : EnumDecl) (src : IntTy) (n : Int) : Line :=
  lineOf .int (roundRes e src .int n) s!"{src.name} の {n} から {e.ty} へ変換して、int へ戻す"

/-- Cmのソースでの整数の書き方（負の値は括弧で囲む） -/
def lit (v : Int) : String := if v < 0 then s!"({v})" else toString v

/-- 型 `t` の範囲に収まる、バリアントの名前と値の組 -/
def membersIn (e : EnumDecl) (t : IntTy) : List (String × Int) := e.members.filter fun m => inType t m.2

-- 宣言は、どれも検査に使える
#guard valueEnums.all (·.valid)
-- 名前に使う表記と、型の名前は重ならない
#guard (dedup (valueEnums.map (·.tag))).length == valueEnums.length
#guard (dedup (valueEnums.map (·.ty))).length == valueEnums.length
-- 宣言のソース
#guard directionEnum.source == "enum Direction { North, East, South = 10, West }"
#guard levelEnum.source == "enum Level { Low = -5, Mid, High = 100 }"
#guard commaEnum.source == "enum Comma { Pre, Set = 5, Post, }"
-- 割り当てられる値
#guard directionEnum.values == [0, 1, 10, 11]
#guard levelEnum.values == [-5, -4, 100]
#guard edgeEnum.values == [-2147483648, -2147483647, -1, 0, 1, 255, 256, 32768, 65536, 2147483647]
#guard downEnum.values == [30, 20, 10, 11]
#guard categoryEnum.values == [5, 6] && subEnum.values == [10, 11]
-- 入れ子の宣言は、値を消費しない
#guard mixedEnum.values == [0, 1, 7, 8] && innerEnum.values == [3, 4]
#guard frontEnum.values == [0, 1] && tagEnum.values == [9, 10]
-- 10進でない整数リテラルの値
#guard radixEnum.values == [16, 5, 15, 1000, 1001, 2147483647]
-- 定理に書くビット列
#guard levelEnum.bitsTerm == "[4294967291#32, 4294967292#32, 100#32]"
-- 期待する行
#guard (toLine levelEnum .utiny ("Low", -5)).text == "251"
#guard (toLine levelEnum .long ("Low", -5)).text == "-5"
#guard (toLine edgeEnum .short ("Half", 32768)).text == "-32768"
#guard (ofLine levelEnum .int (-4)).text == "-4"
#guard (ofLine levelEnum .int 99).isUnspec
-- `uint` の `4294967291` は、値が `-5` のバリアントと、数として等しくない
#guard (ofLine levelEnum .uint 4294967291).isUnspec
#guard membersIn edgeEnum .utiny == [("Zero", 0), ("One", 1), ("Byte", 255)]
#guard lit (-5) == "(-5)" && lit 7 == "7"

end CmVerify.Items.Cm.Conv05
