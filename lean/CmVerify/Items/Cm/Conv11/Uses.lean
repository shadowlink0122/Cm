import CmVerify.Items.Cm.Conv11.Tables

/-!
# CM-CONV-11 の、`is` と `as` を書く式の位置

`is` の式と、`as` で取り出す式を、式のいろいろな位置へ書いたときに、表の検査と同じ結果になることを確かめる。

- `is` の式: `if` の条件、`bool` の変数の初期化子、`!`、`&&`、`||`、関数の実引数、`return` の式、`while` の条件、三項演算子の条件、`==` の左辺
- `as` で取り出す式: 関数の実引数、`return` の式、構造体リテラルのフィールド、代入の右辺、配列の要素への代入の右辺、文字列の補間、`if` の条件、フィールドの参照、添字、`*` の対象
- 全ての変種を、`if` と `else if` で順に調べる形
-/

namespace CmVerify.Items.Cm.Conv11

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Union

/-- 真偽の表記 -/
def boolText (b : Bool) : String := if b then "true" else "false"

/-- `yes` と `no` の表記 -/
def yesNo (b : Bool) : String := if b then "yes" else "no"

/-- `bool` の値を、`yes` か `no` にする関数の宣言 -/
def flagDecl : String := "string cv_flag(bool b) { if (b) { return \"yes\"; } return \"no\"; }"

/-- `is` の式を書く位置 -/
structure IsUse where
  /-- 名前に使う語 -/
  word : String
  /-- 説明 -/
  what : String
  /-- 要る宣言（ユニオンの型と、調べる変種の型から作る） -/
  decls : Subject → Ty → List String := fun _ _ => []
  /-- 検査の文（`e` は、`u is T` の式） -/
  body : Subject → Ty → String → List String
  /-- 判別の結果から決まる、出力される行 -/
  lines : Bool → List String

/-- `is` の結果を返す関数の名前 -/
def retIsFn (sub : Subject) (t : Ty) : String := "cv_ret_is_" ++ sub.name ++ "_" ++ tyKey t

/-- `is` の式を書く位置の全て -/
def isUses : List IsUse :=
  [ { word := "if", what := "if の条件"
      body := fun _ _ e => ["if (" ++ e ++ ") { println(\"yes\"); } else { println(\"no\"); }"]
      lines := fun b => [yesNo b] },
    { word := "var", what := "bool の変数の初期化子"
      body := fun _ _ e => ["bool f = " ++ e ++ ";", "println(\"{f}\");"]
      lines := fun b => [boolText b] },
    { word := "not", what := "! の対象"
      body := fun _ _ e => ["bool f = !(" ++ e ++ ");", "println(\"{f}\");"]
      lines := fun b => [boolText (!b)] },
    { word := "and", what := "&& の左辺"
      body := fun _ _ e => ["bool on = true;", "bool f = " ++ e ++ " && on;", "println(\"{f}\");"]
      lines := fun b => [boolText (b && true)] },
    { word := "or", what := "|| の左辺"
      body := fun _ _ e => ["bool off = false;", "bool f = " ++ e ++ " || off;", "println(\"{f}\");"]
      lines := fun b => [boolText (b || false)] },
    { word := "arg", what := "関数の実引数"
      decls := fun _ _ => [flagDecl]
      body := fun _ _ e => ["println(cv_flag(" ++ e ++ "));"]
      lines := fun b => [yesNo b] },
    { word := "ret", what := "return の式"
      decls := fun sub t =>
        ["bool " ++ retIsFn sub t ++ "(" ++ sub.spell ++ " v) { return v is " ++ sub.armName t ++ "; }"]
      body := fun sub t _ => ["bool f = " ++ retIsFn sub t ++ "(u);", "println(\"{f}\");"]
      lines := fun b => [boolText b] },
    { word := "while", what := "while の条件"
      body := fun _ _ e => ["int n = 0;", "while (" ++ e ++ " && n < 2) { n = n + 1; }", "println(\"{n}\");"]
      lines := fun b => [if b then "2" else "0"] },
    { word := "cond", what := "三項演算子の条件"
      body := fun _ _ e => ["string r = " ++ e ++ " ? \"yes\" : \"no\";", "println(r);"]
      lines := fun b => [yesNo b] },
    { word := "eq", what := "== の左辺"
      body := fun _ _ e => ["bool f = (" ++ e ++ ") == true;", "println(\"{f}\");"]
      lines := fun b => [boolText (b == true)] } ]

/-- `is` の式の位置を確かめる、ユニオンの型と値と、調べる変種の型 -/
def isUseTargets : List (Subject × Sample × Ty) :=
  [ (uTri, sInt .int 42, .text), (uTri, sInt .int 42, .int .int), (uTri, sInt .int 42, .bool),
    (uAgg, sSlice "three" [7, 8, 9], .record "Pt"), (uAgg, sSlice "three" [7, 8, 9], .slice (.int .int)),
    (uAgg, sSlice "three" [7, 8, 9], .null),
    (uNu, sNull, .int .int), (uNu, sNull, .null),
    (uMix, sChar 122 (some "'z'"), .bool), (uMix, sChar 122 (some "'z'"), .int .char),
    (uInT, sText "inl" "inl", .text), (uInT, sText "inl" "inl", .null) ]

/-- 値 `s` を入れたユニオンの、型 `t` についての `is` の結果（入れられない値と、変種に無い型は `none`） -/
def holdsOf (sub : Subject) (s : Sample) (t : Ty) : Option Bool := (sub.put s).bind fun x => holds sub.ty x t

/-- `is` の式の位置の検査 -/
def isUseCase (use : IsUse) (sub : Subject) (s : Sample) (t : Ty) : ExecCase :=
  { name := "is_" ++ use.word ++ "_" ++ sub.key ++ "_" ++ s.word ++ "_" ++ tyKey t
    decls := sub.decls ++ use.decls sub t
    body := sub.enter s ++ use.body sub t ("u is " ++ sub.armName t)
    expect :=
      match holdsOf sub s t with
      | some b => (use.lines b).map fun l =>
          Line.exact l (about sub s ++ " の is " ++ tyName t ++ " を、" ++ use.what ++ "に書いた結果")
      | none => [Line.exact missing] }

/-- `is` の式の位置の検査の全て -/
def isUseCases : List ExecCase :=
  isUses.flatMap fun use => isUseTargets.map fun (sub, s, t) => isUseCase use sub s t

/-- 全ての変種を、`if` と `else if` で順に調べる文（真になった変種の名前を出力する） -/
def chainLines (sub : Subject) : List String :=
  (sub.arms.zipIdx.map fun (t, i) =>
    (if i == 0 then "if" else "} else if") ++ " (u is " ++ sub.armName t ++ ") {\n    println(\"" ++ tyName t ++ "\");") ++
    ["} else {", "    println(\"none\");", "}"]

/-- 全ての変種を、`if` と `else if` で順に調べる検査 -/
def chainCase (sub : Subject) (s : Sample) : ExecCase :=
  { name := "is_chain_" ++ sub.key ++ "_" ++ s.word
    decls := sub.decls
    body := sub.enter s ++ chainLines sub
    expect :=
      -- 宣言の順に調べて、最初に真になった変種の名前が出力される
      [ Line.exact
          (((sub.arms.find? fun t => holdsOf sub s t == some true).map tyName).getD "none")
          (about sub s ++ " を、if と else if で順に調べた結果") ] }

/-- `if` と `else if` で順に調べる検査の全て -/
def chainCases : List ExecCase :=
  [uTri, uAgg, uAll, uInT].flatMap fun sub => sub.samples.map (chainCase sub)

/-- 型 `t` の変数の、取り出す前の値の式（取り出した値と違う値にする） -/
def blankExpr : Ty → Option String
  | .int .char => some "'q'"
  | .int .int => some "0"
  | .int .long => some "0"
  | .int t => some ("0 as " ++ t.name)
  | .bool => some "false"
  | .float .double => some "0.0"
  | .float f => some ("0.0 as " ++ f.name)
  | .text => some "\"blank\""
  | .record n => some (n ++ "{" ++ ", ".intercalate ((recordFields n).map fun (f, _) => f ++ ": 0") ++ "}")
  | _ => none

/-- 取り出した値を受け取って、値の表記を返す関数の名前 -/
def echoFn (t : Ty) : String := "cv_echo_" ++ tyKey t

/-- 取り出した値を返す関数の名前 -/
def outFn (sub : Subject) (t : Ty) : String := "cv_out_" ++ sub.name ++ "_" ++ tyKey t

/-- 取り出した値を置くフィールドを持つ構造体の名前 -/
def boxName (t : Ty) : String := "CvBox_" ++ tyKey t

/-- `as` で取り出す式を書く位置 -/
structure AsUse where
  /-- 名前に使う語 -/
  word : String
  /-- 説明 -/
  what : String
  /-- この位置に書ける型かどうか -/
  fits : Ty → Bool := fun _ => true
  /-- 要る宣言 -/
  decls : Subject → Ty → List String := fun _ _ => []
  /-- 検査の文（`e` は、`u as T` の式。取り出した値の行を出力する） -/
  body : Subject → Ty → String → List String

/-- `as` で取り出す式を書く位置の全て -/
def asUses : List AsUse :=
  [ { word := "arg", what := "関数の実引数"
      decls := fun _ t => ["string " ++ echoFn t ++ "(" ++ tyName t ++ " x) { return " ++ showExpr t "x" ++ "; }"]
      body := fun _ t e => ["println(\"" ++ tyName t ++ "=\" + " ++ echoFn t ++ "(" ++ e ++ ") + \";\");"] },
    { word := "ret", what := "return の式"
      decls := fun sub t =>
        [tyName t ++ " " ++ outFn sub t ++ "(" ++ sub.spell ++ " v) { return v as " ++ sub.armName t ++ "; }"]
      body := fun sub t _ => [tyName t ++ " x = " ++ outFn sub t ++ "(u);", sayValue t "x"] },
    { word := "field", what := "構造体リテラルのフィールド"
      decls := fun _ t => ["struct " ++ boxName t ++ " { int before; " ++ tyName t ++ " held; int after; }"]
      body := fun _ t e =>
        [ boxName t ++ " b = " ++ boxName t ++ "{before: 1, held: " ++ e ++ ", after: 2};", sayValue t "b.held" ] },
    { word := "assign", what := "代入の右辺"
      fits := fun t => (blankExpr t).isSome
      body := fun _ t e =>
        [tyName t ++ " x = " ++ (blankExpr t).getD missing ++ ";", "x = " ++ e ++ ";", sayValue t "x"] },
    { word := "elem", what := "配列の要素への代入の右辺"
      fits := fun t => (blankExpr t).isSome
      body := fun _ t e =>
        [ tyName t ++ "[2] box = [" ++ (blankExpr t).getD missing ++ ", " ++ (blankExpr t).getD missing ++ "];",
          "box[1] = " ++ e ++ ";", sayValue t "box[1]" ] },
    { word := "interp", what := "文字列の補間"
      -- 補間へそのまま書いて、値の表記になる型だけで確かめる
      fits := fun t =>
        match t with
        | .int .char => false
        | .int _ => true
        | .bool => true
        | _ => false
      body := fun _ t e => ["println(\"" ++ tyName t ++ "={" ++ e ++ "};\");"] } ]

/-- `as` で取り出す式の位置を確かめる、ユニオンの型と値 -/
def asUseTargets : List (Subject × Sample) :=
  [ (uTri, sText "hello" "hello"), (uTri, sInt .int 42), (uTri, sBool true),
    (uMix, sChar 122 (some "'z'")), (uMix, sFloat .float "1p5" "1.5" bitsF15), (uMix, sFloat .double "0p1" "0.1" bitsD01),
    (uAgg, sPt 3 (-4)), (uAgg, sTrio 1 (-2) 9000000000), (uAgg, sSlice "three" [7, 8, 9]), (uAgg, sPointer .int 31),
    (uNum, sInt .long (-9223372036854775808)), (uNum, sInt .ulong 18446744073709551615),
    (uNi, sNamed 77), (uInT, sText "inl" "inl") ]

/-- `as` で取り出す式の位置の検査 -/
def asUseCase (use : AsUse) (sub : Subject) (s : Sample) : ExecCase :=
  { name := "as_" ++ use.word ++ "_" ++ sub.key ++ "_" ++ s.word
    decls := sub.decls ++ use.decls sub s.ty
    body := sub.enter s ++ use.body sub s.ty ("u as " ++ sub.armName s.ty)
    expect :=
      [ Line.exact (valueLineOf sub s)
          (about sub s ++ " を取り出す式を、" ++ use.what ++ "に書いた結果") ] }

/-- 取り出した値の、一部を使う式の検査（式と、意味論の値から求めた、出力される行） -/
structure PartUse where
  /-- 名前 -/
  name : String
  /-- 説明 -/
  what : String
  sub : Subject
  s : Sample
  /-- 検査の文 -/
  lines : List String
  /-- 取り出した値から決まる、出力される行 -/
  expect : Val → Option String

/-- 構造体の値の、番号 `i` のフィールドの値 -/
def fieldAt (v : Val) (i : Nat) : Option Val :=
  match v with
  | .record _ fields => fields[i]?
  | _ => none

/-- スライスの値の、番号 `i` の要素の値 -/
def itemAt (v : Val) (i : Nat) : Option Val :=
  match v with
  | .slice _ items => items[i]?
  | _ => none

/-- 取り出した値の、一部を使う式の全て -/
def partUses : List PartUse :=
  [ { name := "as_cond_tri_bool_true", what := "if の条件", sub := uTri, s := sBool true
      lines := ["if (u as bool) { println(\"yes\"); } else { println(\"no\"); }"]
      expect := fun
        | .bool b => some (yesNo b)
        | _ => none },
    { name := "as_cond_tri_bool_false", what := "if の条件", sub := uTri, s := sBool false
      lines := ["if (u as bool) { println(\"yes\"); } else { println(\"no\"); }"]
      expect := fun
        | .bool b => some (yesNo b)
        | _ => none },
    { name := "as_member_agg_pt", what := "フィールドの参照の対象", sub := uAgg, s := sPt 3 (-4)
      lines := ["int m = (u as Pt).y;", "println(\"{m}\");"]
      expect := fun v => (fieldAt v 1).map valText },
    { name := "as_member_agg_trio", what := "フィールドの参照の対象", sub := uAgg, s := sTrio 1 (-2) 9000000000
      lines := ["long m = (u as Trio).c;", "println(\"{m}\");"]
      expect := fun v => (fieldAt v 2).map valText },
    { name := "as_index_agg_slice", what := "添字の対象", sub := uAgg, s := sSlice "three" [7, 8, 9]
      lines := ["int m = (u as int[])[1];", "println(\"{m}\");"]
      expect := fun v => (itemAt v 1).map valText },
    { name := "as_deref_agg_ptr", what := "* の対象", sub := uAgg, s := sPointer .int 31
      lines := ["int m = *(u as int*);", "println(\"{m}\");"]
      expect := fun
        | .pointer _ cell => some (toString cell)
        | _ => none } ]

/-- 取り出した値の、一部を使う式の検査 -/
def partUseCase (p : PartUse) : ExecCase :=
  { name := p.name
    decls := p.sub.decls
    body := p.sub.enter p.s ++ p.lines
    expect :=
      [ Line.exact
          (match takenOf p.sub p.s p.s.ty with
           | some (.value v) => (p.expect v).getD missing
           | _ => missing)
          (about p.sub p.s ++ " を取り出す式を、" ++ p.what ++ "に書いた結果") ] }

/-- `as` で取り出す式の位置の検査の全て -/
def asUseCases : List ExecCase :=
  (asUses.flatMap fun use =>
    (asUseTargets.filter fun (_, s) => use.fits s.ty).map fun (sub, s) => asUseCase use sub s) ++
  partUses.map partUseCase

-- 位置を確かめる組は、どれも、意味論で結果が決まる
#guard isUseTargets.all fun (sub, s, t) => (holdsOf sub s t).isSome
-- `is` の式の位置は、結果が真になる組と、偽になる組の両方で確かめる
#guard isUseTargets.any (fun (sub, s, t) => holdsOf sub s t == some true) &&
  isUseTargets.any fun (sub, s, t) => holdsOf sub s t == some false
-- どの検査の期待値も、意味論から決まっている（誤りの目印が無い）
#guard (isUseCases ++ chainCases ++ asUseCases).all fun c =>
  c.expect.all (fun l => !hasPart l.text missing) && c.body.all fun l => !hasPart l missing
-- どの位置にも、検査が1つ以上ある
#guard asUses.all fun use => asUseTargets.any fun (_, s) => use.fits s.ty

#guard (isUseCases.find? (·.name == "is_if_tri_int_42_int")).map (·.body) ==
  some ["int s = 42;", "Tri u = s as Tri;", "if (u is int) { println(\"yes\"); } else { println(\"no\"); }"]
#guard (chainCase uNu sNull).body ==
  ["Nu u = null as Nu;", "if (u is int) {\n    println(\"int\");", "} else if (u is null) {\n    println(\"null\");",
   "} else {", "    println(\"none\");", "}"]
#guard (chainCase uNu sNull).expect.map (·.text) == ["null"]
#guard (partUses.map fun p => (partUseCase p).expect.map (·.text)) == [["yes"], ["no"], ["-4"], ["9000000000"], ["8"], ["31"]]

end CmVerify.Items.Cm.Conv11
