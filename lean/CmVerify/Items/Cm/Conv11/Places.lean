import CmVerify.Items.Cm.Conv11.Arms

/-!
# CM-CONV-11 の、ユニオンの値を置く場所

ユニオンの値を置く場所ごとに、`is`、`as` での取り出し、`match` の型パターンが、表の検査と同じ結果になることを確かめる。
調べる値は、値を返す関数（`Subject.makerDecl`）で作る。

- 関数の戻り値を、変数へ入れずに調べる
- 構造体のフィールド（前後に、別のフィールドを置く）
- 固定長の配列の要素と、スライスの要素
- グローバル変数
- ポインタの指す先（`(*p)`）と、ポインタ越しのフィールド（`hp->held`）
- 入れ子の構造体のフィールドと、構造体の配列の要素のフィールド
- 別の値を入れた後で、代入し直した変数
- メソッドの中の `self` のフィールド

ローカル変数と、関数の仮引数は、表の検査（`Tables.lean`）で確かめる。
-/

namespace CmVerify.Items.Cm.Conv11

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Union

/-- ユニオンの値をフィールドに持つ構造体の名前 -/
def holdName (sub : Subject) : String := "CvHold_" ++ sub.name

/-- ユニオンの値をフィールドに持つ構造体の宣言（前後のフィールドは、ユニオンの領域の外を読み書きしていないことを見るために置く） -/
def holdDecl (sub : Subject) : String :=
  "struct " ++ holdName sub ++ " { int before; " ++ sub.spell ++ " held; int after; }"

/-- 構造体のリテラル -/
def holdLit (sub : Subject) (before : Nat) (held : String) (after : Nat) : String :=
  holdName sub ++ "{before: " ++ toString before ++ ", held: " ++ held ++ ", after: " ++ toString after ++ "}"

/-- 入れ子にする構造体の名前 -/
def outerName (sub : Subject) : String := "CvOuter_" ++ sub.name

/-- 入れ子にする構造体の宣言 -/
def outerDecl (sub : Subject) : String :=
  "struct " ++ outerName sub ++ " { int pre; " ++ holdName sub ++ " inner; int post; }"

/-- グローバル変数の名前 -/
def globalName (sub : Subject) (s : Sample) : String := "cv_g_" ++ sub.key ++ "_" ++ s.word

/-- ユニオンの値を置く場所 -/
structure Place where
  /-- 名前に使う語 -/
  word : String
  /-- 説明 -/
  what : String
  /-- 要る宣言 -/
  decls : Subject → Sample → List String := fun _ _ => []
  /-- 値を場所へ置く文（`mk` は調べる値を作る式、`other` は別の値を作る式） -/
  setup : Subject → String → String → List String := fun _ _ _ => []
  /-- 場所を指す式（`mk` は、調べる値を作る式） -/
  target : Subject → Sample → String → String

/-- 場所の全て -/
def places : List Place :=
  [ { word := "ret", what := "関数の戻り値"
      target := fun _ _ mk => mk },
    { word := "field", what := "構造体のフィールド"
      decls := fun sub _ => [holdDecl sub]
      setup := fun sub mk _ => [holdName sub ++ " h = " ++ holdLit sub 11 mk 22 ++ ";"]
      target := fun _ _ _ => "h.held" },
    { word := "elem", what := "固定長の配列の要素"
      setup := fun sub mk other => [sub.name ++ "[2] arr = [" ++ other ++ ", " ++ mk ++ "];"]
      target := fun _ _ _ => "arr[1]" },
    { word := "slice", what := "スライスの要素"
      setup := fun sub mk other => [sub.name ++ "[] xs = [" ++ other ++ "];", "xs.push(" ++ mk ++ ");"]
      target := fun _ _ _ => "xs[1]" },
    { word := "global", what := "グローバル変数"
      decls := fun sub s => [sub.name ++ " " ++ globalName sub s ++ " = " ++ sub.makerFn s ++ "();"]
      target := fun sub s _ => globalName sub s },
    { word := "deref", what := "ポインタの指す先"
      setup := fun sub mk _ => [sub.name ++ " loc = " ++ mk ++ ";", sub.name ++ "* p = &loc;"]
      -- 単項の `*` と `as`、`is` の優先順位は文書に定めが無いので、括弧を付ける
      target := fun _ _ _ => "(*p)" },
    { word := "arrow", what := "ポインタ越しのフィールド"
      decls := fun sub _ => [holdDecl sub]
      setup := fun sub mk _ =>
        [holdName sub ++ " h = " ++ holdLit sub 11 mk 22 ++ ";", holdName sub ++ "* hp = &h;"]
      target := fun _ _ _ => "hp->held" },
    { word := "nested", what := "入れ子の構造体のフィールド"
      decls := fun sub _ => [holdDecl sub, outerDecl sub]
      setup := fun sub mk _ =>
        [outerName sub ++ " o = " ++ outerName sub ++ "{pre: 5, inner: " ++ holdLit sub 11 mk 22 ++ ", post: 6};"]
      target := fun _ _ _ => "o.inner.held" },
    { word := "rows", what := "構造体の配列の要素のフィールド"
      decls := fun sub _ => [holdDecl sub]
      setup := fun sub mk other =>
        [holdName sub ++ "[2] hs = [" ++ holdLit sub 1 other 2 ++ ", " ++ holdLit sub 3 mk 4 ++ "];"]
      target := fun _ _ _ => "hs[1].held" },
    { word := "again", what := "別の値を入れた後で、代入し直した変数"
      setup := fun sub mk other => [sub.name ++ " w = " ++ other ++ ";", "w = " ++ mk ++ ";"]
      target := fun _ _ _ => "w" } ]

/-- 場所ごとに確かめる、ユニオンの型と値（`typedef` のユニオンと、値を返す関数へ書ける値だけ） -/
def placeTargets : List (Subject × Sample) :=
  [ (uTri, sText "hello" "hello"), (uTri, sInt .int 42), (uMix, sFloat .double "0p1" "0.1" bitsD01),
    (uPk, sTrio (-1) 2 (-9000000000)), (uNu, sNull), (uAgg, sSlice "three" [7, 8, 9]), (uIl, sInt .long 5) ]

/-- 調べる値とは別の値（同じユニオンの、値を返す関数へ書ける、最初の別の値） -/
def otherOf (sub : Subject) (s : Sample) : Sample :=
  ((sub.movables.find? fun o => o.word != s.word).getD s)

/-- 場所の検査の、宣言と、値を置くまでの文と、場所を指す式 -/
def placeParts (pl : Place) (sub : Subject) (s : Sample) : List String × List String × String :=
  let mk := sub.makerFn s ++ "()"
  let other := otherOf sub s
  let otherMk := sub.makerFn other ++ "()"
  ( sub.decls ++ [sub.makerDecl s, sub.makerDecl other] ++ pl.decls sub s,
    sub.keep ++ pl.setup sub mk otherMk,
    pl.target sub s mk )

/-- 場所に置いた値を、`is` で調べる検査 -/
def placeIsCase (pl : Place) (sub : Subject) (s : Sample) : ExecCase :=
  let (decls, setup, target) := placeParts pl sub s
  { name := "place_" ++ pl.word ++ "_is_" ++ sub.key ++ "_" ++ s.word
    decls
    body := setup ++ ["println(" ++ sub.flagsExpr target ++ ");"]
    expect := [Line.exact (flagsOf sub s) (pl.what ++ "に置いた、" ++ about sub s ++ " の、全ての変種の is")] }

/-- 場所に置いた値から、有効な変種を取り出す検査 -/
def placeAsCase (pl : Place) (sub : Subject) (s : Sample) : ExecCase :=
  let (decls, setup, target) := placeParts pl sub s
  { name := "place_" ++ pl.word ++ "_as_" ++ sub.key ++ "_" ++ s.word
    decls
    body := setup ++ [tyName s.ty ++ " x = " ++ target ++ " as " ++ sub.armName s.ty ++ ";", sayValue s.ty "x"]
    expect := [Line.exact (valueLineOf sub s) (pl.what ++ "に置いた、" ++ about sub s ++ " を取り出した値")] }

/-- 場所に置いた値を、型パターンで調べる検査 -/
def placeMatchCase (pl : Place) (sub : Subject) (s : Sample) : ExecCase :=
  let (decls, setup, target) := placeParts pl sub s
  { name := "place_" ++ pl.word ++ "_match_" ++ sub.key ++ "_" ++ s.word
    decls
    body := setup ++ matchStmt sub target (restArms sub)
    expect :=
      [Line.exact (pickedOf sub s (restArms sub)) (pl.what ++ "に置いた、" ++ about sub s ++ " を、型パターンで調べた結果")] }

/-- 1つの場所の検査（`null` の変種には取り出す値が無いので、取り出しの検査を作らない） -/
def placeCasesOf (pl : Place) : List ExecCase :=
  placeTargets.flatMap fun (sub, s) =>
    [placeIsCase pl sub s] ++ (if s.ty == .null then [] else [placeAsCase pl sub s]) ++ [placeMatchCase pl sub s]

/-- メソッドを持つ構造体の宣言（`self` のフィールドを、`is`、`as`、型パターンで調べるメソッドを持つ） -/
def selfDecl (sub : Subject) : String :=
  "\n".intercalate (
    ["impl " ++ holdName sub ++ " {",
     "    string flags() { return " ++ sub.flagsExpr "self.held" ++ "; }"] ++
    (sub.arms.filter (· != .null)).map (fun t =>
      "    string get_" ++ tyKey t ++ "() { " ++ tyName t ++ " x = self.held as " ++ sub.armName t ++ "; return " ++
        showExpr t "x" ++ "; }") ++
    ["    string pick() {", "        return match (self.held) {"] ++
    (restArms sub).zipIdx.map (fun (b, i) => "            " ++ b.head sub i ++ " => " ++ b.text i ++ ",") ++
    ["        };", "    }", "}"])

/-- メソッドの中の `self` のフィールドを調べる検査 -/
def selfCasesOf (sub : Subject) (s : Sample) : List ExecCase :=
  let decls := sub.decls ++ [sub.makerDecl s, holdDecl sub, selfDecl sub]
  let setup := sub.keep ++ [holdName sub ++ " h = " ++ holdLit sub 11 (sub.makerFn s ++ "()") 22 ++ ";"]
  [ { name := "place_self_is_" ++ sub.key ++ "_" ++ s.word
      decls
      body := setup ++ ["println(h.flags());"]
      expect := [Line.exact (flagsOf sub s) ("メソッドの中の self のフィールドに置いた、" ++ about sub s ++ " の、全ての変種の is")] } ] ++
  (if s.ty == .null then []
   else
    [ { name := "place_self_as_" ++ sub.key ++ "_" ++ s.word
        decls
        body := setup ++ ["println(\"" ++ tyName s.ty ++ "=\" + h.get_" ++ tyKey s.ty ++ "() + \";\");"]
        expect :=
          [Line.exact (valueLineOf sub s) ("メソッドの中の self のフィールドに置いた、" ++ about sub s ++ " を取り出した値")] } ]) ++
  [ { name := "place_self_match_" ++ sub.key ++ "_" ++ s.word
      decls
      body := setup ++ ["println(h.pick());"]
      expect :=
        [Line.exact (pickedOf sub s (restArms sub))
          ("メソッドの中の self のフィールドに置いた、" ++ about sub s ++ " を、型パターンで調べた結果")] } ]

/-- 構造体のフィールドに置いた値の、前後のフィールドが変わらないことを確かめる検査 -/
def aroundCase (sub : Subject) (s : Sample) : ExecCase :=
  { name := "place_around_" ++ sub.key ++ "_" ++ s.word
    decls := sub.decls ++ [sub.makerDecl s, holdDecl sub, sub.showDecl]
    body := sub.keep ++
      [ holdName sub ++ " h = " ++ holdLit sub 11 (sub.makerFn s ++ "()") 22 ++ ";",
        "println(\"{h.before} \" + " ++ sub.showFn ++ "(h.held) + \" {h.after}\");" ]
    expect :=
      [Line.exact ("11 " ++ shownOf sub s ++ " 22") ("構造体のフィールドに置いた、" ++ about sub s ++ " と、前後のフィールド")] }

/-- 場所の検査を、まとまりにする組（動かすプログラムの数を抑えるために、3つの場所を1つのまとまりにする） -/
def placeGroups : List (String × List String) :=
  [ ("ret-field-elem", ["ret", "field", "elem"]), ("slice-global-deref", ["slice", "global", "deref"]),
    ("arrow-nested-rows", ["arrow", "nested", "rows"]), ("again", ["again"]) ]

/-- 場所の検査のまとまり -/
def placeBatches : List Batch :=
  placeGroups.map (fun (word, names) =>
    ({ name := "place-" ++ word, cases := (places.filter fun pl => names.contains pl.word).flatMap placeCasesOf } : Batch)) ++
  [ { name := "place-self-around"
      cases := (placeTargets.flatMap fun (sub, s) => selfCasesOf sub s) ++ placeTargets.map fun (sub, s) => aroundCase sub s } ]

/-- 場所の検査の全て -/
def placeCases : List ExecCase := placeBatches.flatMap (·.cases)

-- 場所ごとに確かめる値は、値を返す関数へ書けて、同じユニオンに、別の値がある
#guard placeTargets.all fun (sub, s) =>
  !sub.inline && s.movable && (sub.samples.any (·.word == s.word)) && (otherOf sub s).word != s.word
-- どの検査の期待値も、意味論から決まっている（誤りの目印が無い）
#guard placeCases.all fun c => c.expect.all fun l => !hasPart l.text missing
-- 場所は、どれも、ちょうど1つの組に入る
#guard (placeGroups.flatMap (·.2)) == places.map (·.word)

#guard (placeCases.find? (·.name == "place_field_is_tri_int_42")).map (·.body) ==
  some ["CvHold_Tri h = CvHold_Tri{before: 11, held: cv_mk_tri_int_42(), after: 22};",
   "println(\"{h.held is string} {h.held is int} {h.held is bool}\");"]
#guard (placeCases.find? (·.name == "place_deref_as_tri_int_42")).map (·.body) ==
  some ["Tri loc = cv_mk_tri_int_42();", "Tri* p = &loc;", "int x = (*p) as int;", "println(\"int=\" + \"{x}\" + \";\");"]
#guard (aroundCase uTri (sInt .int 42)).expect.map (·.text) == ["11 int=42; 22"]

end CmVerify.Items.Cm.Conv11
