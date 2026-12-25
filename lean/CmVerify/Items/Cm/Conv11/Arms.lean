import CmVerify.Items.Cm.Conv11.Uses

/-!
# CM-CONV-11 の、`match` の型パターン

`match` の型パターン（`型名 束縛名`）が、有効な変種のアームを選び、束縛が、その変種を取り出した値になることを確かめる。
選ばれるアームと束縛の値は、`CmVerify/Spec/Union/Extract.lean` の `choose` で求める。

- 全ての変種のアームを、宣言の順と、逆の順に並べた形（文の形と、式の形）
- 1つの変種のアームと、`_` のアームだけの形（アームに無い変種は、`_` のアームを選ぶ）
- `_` のアームを先頭に置いた形（後ろのアームには到達しない）
- ガードの付いたアーム（ガードが偽なら、次のアームへ進む）
- 仮引数で受け取った値と、配列の要素を、ループの中で調べる形

`_` のアームが無く、有効な変種のアームも無い `match` の動作は、規定が無いので、検査にしない。
-/

namespace CmVerify.Items.Cm.Conv11

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Union

/--
今のコンパイラで、型パターンに書ける型かどうか。
`null`、スライス、固定長の配列の変種は、型パターンに書くとコンパイルできないので、別の検査に分ける。
-/
def patternable : Ty → Bool
  | .null => false
  | .slice _ => false
  | .array _ _ => false
  | _ => true

/-- ガードの式（束縛の名前から作る）と、その意味 -/
abbrev Guard := (String → String) × (Option Val → Bool)

/-- `match` の1つのアーム -/
structure Branch where
  /-- パターン -/
  pat : Pat
  /-- アームを区別する語（出力する行の先頭に付ける） -/
  mark : String := ""
  /-- ガード -/
  guard : Option Guard := none
  /-- 型パターンの型を、別名で書くときの表記 -/
  spell : Option String := none

namespace Branch

/-- 意味論のアーム -/
def arm (b : Branch) : Arm := { pat := b.pat, guard := b.guard.map (·.2) }

/-- 束縛の名前（アームの番号を付けて、1つの関数の中で重ならないようにする） -/
def binder (i : Nat) : String := "b" ++ toString i

/-- パターンと、ガードの表記 -/
def head (sub : Subject) (b : Branch) (i : Nat) : String :=
  (match b.pat with
   | .ty .null => "null"
   | .ty t => b.spell.getD (sub.armName t) ++ " " ++ binder i
   | .wild => "_") ++
  (match b.guard with
   | some (g, _) => " if " ++ g (binder i)
   | none => "")

/-- アームが出力する文字列の式（型パターンのアームは、束縛の値の行。`_` のアームは `other`） -/
def text (b : Branch) (i : Nat) : String :=
  match b.pat with
  | .ty t => "\"" ++ b.mark ++ tyName t ++ "=\" + " ++ showExpr t (binder i) ++ " + \";\""
  | .wild => "\"" ++ b.mark ++ "other\""

end Branch

/-- 文の形の `match`（`first` は、束縛の名前に付ける最初の番号） -/
def matchStmt (sub : Subject) (target : String) (bs : List Branch) (first : Nat := 0) : List String :=
  ["match (" ++ target ++ ") {"] ++
  bs.zipIdx.map (fun (b, i) =>
    "    " ++ b.head sub (first + i) ++ " => { println(" ++ b.text (first + i) ++ "); },") ++ ["}"]

/-- 式の形の `match` を、文字列の変数の初期化子に書いて、出力する文 -/
def matchExpr (sub : Subject) (target : String) (bs : List Branch) : List String :=
  ["string r = match (" ++ target ++ ") {"] ++
  bs.zipIdx.map (fun (b, i) => "    " ++ b.head sub i ++ " => " ++ b.text i ++ ",") ++ ["};", "println(r);"]

/-- ユニオンの値 `x` について、アームの並びから選ばれたアームが出力する行（選ばれるアームが決まらなければ、誤りの目印） -/
def pickedText (sub : Subject) (x : Value) (bs : List Branch) : String :=
  match choose sub.ty x (bs.map (·.arm)) with
  | .arm i bound =>
    match bs[i]?, bound with
    | some b, some v =>
      match b.pat with
      | .ty _ => b.mark ++ lineOf v
      | .wild => missing
    | some b, none =>
      match b.pat with
      | .wild => b.mark ++ "other"
      | .ty _ => missing
    | none, _ => missing
  | .unmatched => missing
  | .rejected => missing

/-- 値 `s` を入れたユニオンについて、選ばれたアームが出力する行 -/
def pickedOf (sub : Subject) (s : Sample) (bs : List Branch) : String :=
  ((sub.put s).map fun x => pickedText sub x bs).getD missing

/-- 全ての変種の型パターンを、宣言の順に並べたアーム -/
def allArms (sub : Subject) : List Branch := sub.arms.map fun t => { pat := .ty t }

/-- 型パターンに書ける変種のアームと、最後の `_` のアーム -/
def restArms (sub : Subject) : List Branch :=
  (sub.arms.filter patternable).map (fun t => ({ pat := .ty t } : Branch)) ++ [{ pat := .wild }]

/-- 全ての変種を、型パターンに書けるユニオンの型 -/
def patSubjects : List Subject := subjects.filter fun sub => sub.arms.all patternable

/-- 型パターンに書けない変種を持つユニオンの型 -/
def restSubjects : List Subject := subjects.filter fun sub => !sub.arms.all patternable

/-- 型パターンの検査（`form` は、アームの並びから検査の文を作る） -/
def armCase (kind what : String) (sub : Subject) (s : Sample) (bs : List Branch)
    (form : Subject → String → List Branch → List String) : ExecCase :=
  { name := "match_" ++ kind ++ "_" ++ sub.key ++ "_" ++ s.word
    decls := sub.decls
    body := sub.enter s ++ form sub "u" bs
    expect := [Line.exact (pickedOf sub s bs) (about sub s ++ " を、" ++ what ++ " で調べた結果")] }

/-- 文の形 -/
def stmtForm (sub : Subject) (target : String) (bs : List Branch) : List String := matchStmt sub target bs

/-- 全ての変種の型パターンの検査（文の形、式の形、逆の順） -/
def fullCasesOf (sub : Subject) : List ExecCase :=
  sub.samples.flatMap fun s =>
    [ armCase "stmt" "全ての変種の型パターンを並べた、文の形の match" sub s (allArms sub) stmtForm,
      armCase "expr" "全ての変種の型パターンを並べた、式の形の match" sub s (allArms sub) matchExpr,
      armCase "rev" "全ての変種の型パターンを逆の順に並べた、文の形の match" sub s (allArms sub).reverse stmtForm ]

/-- 1つの変種のアームと `_` のアームだけの検査と、`_` のアームを先頭に置いた検査 -/
def wildCasesOf (sub : Subject) : List ExecCase :=
  let firstArm : List Branch := (sub.arms.head?.toList.map fun t => ({ pat := .ty t } : Branch)) ++ [{ pat := .wild }]
  let lastArm : List Branch := (sub.arms.getLast?.toList.map fun t => ({ pat := .ty t } : Branch)) ++ [{ pat := .wild }]
  let lead : List Branch := [({ pat := .wild } : Branch)] ++ allArms sub
  (sub.samples.flatMap fun s =>
    [ armCase "one" "先頭の変種の型パターンと _ だけの、式の形の match" sub s firstArm matchExpr,
      armCase "tail" "最後の変種の型パターンと _ だけの、文の形の match" sub s lastArm stmtForm ]) ++
  (sub.samples.take 2).map fun s =>
    armCase "lead" "_ のアームを先頭に置いた、文の形の match" sub s lead stmtForm

/-- 型パターンで調べて、行を返す関数の名前 -/
def patFn (sub : Subject) : String := "cv_pat_" ++ sub.name

/-- 型パターンで調べて、行を返す関数の宣言（ユニオンの値を仮引数で受け取り、式の形の `match` を `return` に書く） -/
def patDecl (sub : Subject) (bs : List Branch) : String :=
  "\n".intercalate (
    ["string " ++ patFn sub ++ "(" ++ sub.spell ++ " v) {", "    return match (v) {"] ++
    bs.zipIdx.map (fun (b, i) => "        " ++ b.head sub i ++ " => " ++ b.text i ++ ",") ++ ["    };", "}"])

/-- 仮引数で受け取った値を、型パターンで調べる検査 -/
def patParamCase (sub : Subject) (bs : List Branch) (s : Sample) : ExecCase :=
  { name := "match_param_" ++ sub.key ++ "_" ++ s.word
    decls := sub.decls ++ [patDecl sub bs]
    body := sub.enter s ++ ["println(" ++ patFn sub ++ "(u));"]
    expect := [Line.exact (pickedOf sub s bs) (about sub s ++ " を仮引数で受け取って、型パターンで調べた結果")] }

/-- 配列とループで、型パターンを調べる検査 -/
def patLoopCase (sub : Subject) (bs : List Branch) : ExecCase :=
  { name := "match_loop_" ++ sub.key
    decls := sub.decls ++ [patDecl sub bs, sub.pickDecl]
    body := sub.keep ++ loopLines sub fun e => patFn sub ++ "(" ++ e ++ ")"
    expect := sub.movables.map fun s =>
      Line.exact (pickedOf sub s bs) (about sub s ++ " を、型パターンで調べた結果") }

/-- 全ての変種を型パターンに書けるユニオンの型の検査 -/
def patCasesOf (sub : Subject) : List ExecCase :=
  fullCasesOf sub ++ wildCasesOf sub ++ sub.samples.map (patParamCase sub (allArms sub)) ++ [patLoopCase sub (allArms sub)]

/-- 型パターンに書けない変種を持つユニオンの型の検査（書ける変種のアームと、`_` のアーム） -/
def restCasesOf (sub : Subject) : List ExecCase :=
  (sub.samples.flatMap fun s =>
    [ armCase "rest" "型パターンに書ける変種のアームと _ を並べた、式の形の match" sub s (restArms sub) matchExpr,
      armCase "reststmt" "型パターンに書ける変種のアームと _ を並べた、文の形の match" sub s (restArms sub) stmtForm ]) ++
  sub.samples.map (patParamCase sub (restArms sub)) ++ [patLoopCase sub (restArms sub)]

/-- 整数の束縛が `n` より大きい、というガード -/
def above (n : Int) : Guard :=
  (fun b => b ++ " > " ++ toString n,
   fun
    | some (.int _ v) => decide (v > n)
    | _ => false)

/-- ポインタの束縛の指す先が `n` より大きい、というガード（指す先の値は、指す先の番号と同じにしてある） -/
def pointsAbove (n : Nat) : Guard :=
  (fun b => "*" ++ b ++ " > " ++ toString n,
   fun
    | some (.pointer _ cell) => decide (cell > n)
    | _ => false)

/-- ガードの付いたアームの検査（名前の語、ユニオンの型、値、アームの並び） -/
def guardTargets : List (String × Subject × Sample × List Branch) :=
  let twoInt : List Branch :=
    [ { pat := .ty (.int .int), mark := "big:", guard := some (above 10) },
      { pat := .ty (.int .int), mark := "small:" },
      { pat := .wild } ]
  let onlyBig : List Branch :=
    [ { pat := .ty (.int .int), mark := "big:", guard := some (above 10) }, { pat := .wild } ]
  let ptr : List Branch :=
    [ { pat := .ty (.pointer (.int .int)), mark := "big:", guard := some (pointsAbove 100) },
      { pat := .ty (.pointer (.int .int)), mark := "mid:", guard := some (pointsAbove 30) },
      { pat := .wild } ]
  let wide : List Branch :=
    [ { pat := .ty (.int .long), mark := "huge:", guard := some (above 100) },
      { pat := .ty (.int .int), mark := "int:" },
      { pat := .ty (.int .long), mark := "long:" } ]
  [ ("two", uTri, sInt .int 42, twoInt), ("two", uTri, sInt .int (-1), twoInt),
    ("two", uTri, sText "hello" "hello", twoInt), ("two", uTri, sBool true, twoInt),
    ("only", uTri, sInt .int 42, onlyBig), ("only", uTri, sInt .int (-1), onlyBig),
    ("ptr", uPk, sPointer .int 41, ptr), ("ptr", uPk, sInt .int 9, ptr),
    ("wide", uIl, sInt .long 9000000000, wide), ("wide", uIl, sInt .long 5, wide), ("wide", uIl, sInt .int 5, wide) ]

/-- ガードの付いたアームの検査（文の形と、式の形） -/
def guardCases : List ExecCase :=
  guardTargets.flatMap fun (word, sub, s, bs) =>
    [ armCase ("guard_" ++ word) "ガードの付いたアームを持つ、文の形の match" sub s bs stmtForm,
      armCase ("guardexpr_" ++ word) "ガードの付いたアームを持つ、式の形の match" sub s bs matchExpr ]

/-- 1つのユニオンの型の、型パターンの検査 -/
def armCasesOf (sub : Subject) : List ExecCase :=
  if sub.arms.all patternable then patCasesOf sub else restCasesOf sub

/-- 型パターンの検査のまとまり（ユニオンの型の組ごとのまとまりと、ガードの検査のまとまり） -/
def armBatches : List Batch :=
  groups.map (fun (word, subs) => ({ name := "match-" ++ word, cases := subs.flatMap armCasesOf } : Batch)) ++
  [{ name := "match-guard", cases := guardCases }]

/-- 型パターンの検査の全て -/
def armCases : List ExecCase := armBatches.flatMap (·.cases)

-- どの検査も、選ばれるアームが意味論で決まる（誤りの目印が無い）
#guard armCases.all fun c => c.expect.all fun l => !hasPart l.text missing
-- 全ての変種の型パターンを並べた `match` は、アームの順によらず、入れた値の行を出力する
#guard patSubjects.all fun sub => sub.samples.all fun s =>
  pickedOf sub s (allArms sub) == lineOf s.val && pickedOf sub s (allArms sub).reverse == lineOf s.val
-- `_` のアームを先頭に置くと、どの値でも `_` のアームが選ばれる
#guard patSubjects.all fun sub => sub.samples.all fun s =>
  pickedOf sub s ([({ pat := .wild } : Branch)] ++ allArms sub) == "other"
-- 型パターンに書けない変種の値は、`_` のアームを選ぶ
#guard restSubjects.all fun sub => sub.samples.all fun s =>
  pickedOf sub s (restArms sub) == (if patternable s.ty then lineOf s.val else "other")
-- ガードの検査は、ガードが真で選ばれる組、ガードが偽で次のアームへ進む組、パターンが一致しない組を含む
#guard (guardTargets.map fun (_, sub, s, bs) => pickedOf sub s bs) ==
  ["big:int=42;", "small:int=-1;", "other", "other", "big:int=42;", "other", "mid:int*=41;", "other",
   "huge:long=9000000000;", "long:long=5;", "int:int=5;"]
-- ユニオンの型は、どちらかの組に入る
#guard patSubjects.length + restSubjects.length == subjects.length && !patSubjects.isEmpty && !restSubjects.isEmpty

#guard matchStmt uVi "u" (allArms uVi) ==
  ["match (u) {", "    int b0 => { println(\"int=\" + \"{b0}\" + \";\"); },",
   "    string b1 => { println(\"string=\" + \"[{b1}]\" + \";\"); },", "}"]
#guard matchExpr uNu "u" (restArms uNu) ==
  ["string r = match (u) {", "    int b0 => \"int=\" + \"{b0}\" + \";\",", "    _ => \"other\",", "};", "println(r);"]
#guard patDecl uVi (allArms uVi) ==
  "string cv_pat_Vi(Vi v) {\n    return match (v) {\n        int b0 => \"int=\" + \"{b0}\" + \";\",\n        string b1 => \"string=\" + \"[{b1}]\" + \";\",\n    };\n}"

end CmVerify.Items.Cm.Conv11
