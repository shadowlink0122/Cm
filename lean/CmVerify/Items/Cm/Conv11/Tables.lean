import CmVerify.Items.Cm.Conv11.Kinds

/-!
# CM-CONV-11 の、`is` と `as` の表

ユニオンの型と、入れておく値の組の全てについて、次のことを確かめる。

- 全ての変種の型についての `is` の結果（有効な変種だけが真になる）
- 有効な変種を `as` で取り出した値（入れた値と同じになる）

ユニオンの値を調べる経路は、次の3つである。

- 検査の本体のローカル変数を、直接調べる（値が、コンパイル時に見える）
- 関数の仮引数で受け取って調べる
- 番号で値を選ぶ関数が返した値を、配列へ入れて、ループの中で調べる
-/

namespace CmVerify.Items.Cm.Conv11

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Union

/-- 説明に使う、ユニオンの型と値の表記 -/
def about (sub : Subject) (s : Sample) : String := sub.spell ++ " に入れた " ++ s.word

/-- 全ての変種を `is` で調べ、真になった変種を `as` で取り出して並べた行（`Subject.showDecl` の関数が作る行） -/
def shownText (sub : Subject) (x : Value) : String :=
  String.join (sub.arms.map fun t =>
    match holds sub.ty x t with
    | some true =>
      match take sub.ty x t with
      | some (.value v) => lineOf v
      | _ => missing
    | some false => ""
    | none => missing)

/-- 値 `s` を入れたユニオンの、`shownText` の行（入れられない値は、誤りの目印） -/
def shownOf (sub : Subject) (s : Sample) : String := ((sub.put s).map (shownText sub)).getD missing

#guard shownOf uTri (sInt .int 42) == "int=42;" && shownOf uNu sNull == "null=;"
#guard shownOf uAgg (sSlice "three" [7, 8, 9]) == "int[]=3: 7 8 9;"

/-- `is` の表: 検査の本体のローカル変数を、直接調べる -/
def isLocalCase (sub : Subject) (s : Sample) : ExecCase :=
  { name := "is_local_" ++ sub.key ++ "_" ++ s.word
    decls := sub.decls
    body := sub.enter s ++ ["println(" ++ sub.flagsExpr "u" ++ ");"]
    expect := [Line.exact (flagsOf sub s) (about sub s ++ " の、全ての変種の is")] }

/-- `is` の表: 関数の仮引数で受け取って調べる -/
def isParamCase (sub : Subject) (s : Sample) : ExecCase :=
  { name := "is_param_" ++ sub.key ++ "_" ++ s.word
    decls := sub.decls ++ [sub.isDecl]
    body := sub.enter s ++ ["println(" ++ sub.isFn ++ "(u));"]
    expect := [Line.exact (flagsOf sub s) (about sub s ++ " を仮引数で受け取った、全ての変種の is")] }

/-- `as` の表: 検査の本体のローカル変数から、有効な変種を取り出す -/
def asLocalCase (sub : Subject) (s : Sample) : ExecCase :=
  { name := "as_local_" ++ sub.key ++ "_" ++ s.word
    decls := sub.decls
    body := sub.enter s ++ [tyName s.ty ++ " x = u as " ++ sub.armName s.ty ++ ";", sayValue s.ty "x"]
    expect := [Line.exact (valueLineOf sub s) (about sub s ++ " を " ++ tyName s.ty ++ " で取り出した値")] }

/-- `as` の表: 関数の仮引数で受け取って、有効な変種を取り出す -/
def asParamCase (sub : Subject) (s : Sample) : ExecCase :=
  { name := "as_param_" ++ sub.key ++ "_" ++ s.word
    decls := sub.decls ++ [sub.getDecl s.ty]
    body := sub.enter s ++ ["println(\"" ++ tyName s.ty ++ "=\" + " ++ sub.getFn s.ty ++ "(u) + \";\");"]
    expect := [Line.exact (valueLineOf sub s) (about sub s ++ " を仮引数で受け取って " ++ tyName s.ty ++ " で取り出した値")] }

/-- 1つのユニオンの型の、表の検査（`null` の変種には取り出す値が無いので、`is` だけを確かめる） -/
def tableCasesOf (sub : Subject) : List ExecCase :=
  sub.samples.flatMap fun s =>
    [isLocalCase sub s, isParamCase sub s] ++ (if s.ty == .null then [] else [asLocalCase sub s, asParamCase sub s])

/--
番号で値を選ぶ関数が返した値を、順に調べる文。
`typedef` のユニオンは、値を配列へ入れてから、ループの中で要素を調べる。
インラインのユニオンは、ループの中で、関数が返した値をそのまま調べる。
`call` は、ユニオンの値の式から、出力する文字列の式を作る。
-/
def loopLines (sub : Subject) (call : String → String) : List String :=
  let n := sub.movables.length
  let head := "for (int k = 0; k < " ++ toString n ++ "; k++) {"
  if sub.inline then [head, "    println(" ++ call (sub.pickFn ++ "(k)") ++ ");", "}"]
  else
    [ sub.name ++ "[" ++ toString n ++ "] arr = [" ++
        ", ".intercalate ((List.range n).map fun i => sub.pickFn ++ "(" ++ toString i ++ ")") ++ "];",
      head, "    println(" ++ call "arr[k]" ++ ");", "}" ]

/-- `is` の表: 配列とループで調べる -/
def isLoopCase (sub : Subject) : ExecCase :=
  { name := "is_loop_" ++ sub.key
    decls := sub.decls ++ [sub.isDecl, sub.pickDecl]
    body := sub.keep ++ loopLines sub fun e => sub.isFn ++ "(" ++ e ++ ")"
    expect := sub.movables.map fun s => Line.exact (flagsOf sub s) (about sub s ++ " の、全ての変種の is") }

/-- `is` で調べてから `as` で取り出す形を、配列とループで確かめる -/
def showLoopCase (sub : Subject) : ExecCase :=
  { name := "show_loop_" ++ sub.key
    decls := sub.decls ++ [sub.showDecl, sub.pickDecl]
    body := sub.keep ++ loopLines sub fun e => sub.showFn ++ "(" ++ e ++ ")"
    expect := sub.movables.map fun s =>
      Line.exact (shownOf sub s) (about sub s ++ " を、is で調べてから取り出した値") }

/-- `is` で調べてから `as` で取り出す形を、検査の本体の値で確かめる -/
def showCase (sub : Subject) (s : Sample) : ExecCase :=
  { name := "show_" ++ sub.key ++ "_" ++ s.word
    decls := sub.decls ++ [sub.showDecl]
    body := sub.enter s ++ ["println(" ++ sub.showFn ++ "(u));"]
    expect := [Line.exact (shownOf sub s) (about sub s ++ " を、is で調べてから取り出した値")] }

/-- 1つのユニオンの型の、配列とループの検査 -/
def loopCasesOf (sub : Subject) : List ExecCase := [isLoopCase sub, showLoopCase sub]

/-- 値を返す関数へ書けない値（ローカル変数を指すポインタと、インターフェース値）の、`is` で調べてから取り出す検査 -/
def showCasesOf (sub : Subject) : List ExecCase := (sub.samples.filter (!·.movable)).map (showCase sub)

/--
まとまりを作る、ユニオンの型の組（名前に使う語と、ユニオンの型）。
動かすプログラムの数を抑えるために、変種の少ないユニオンの型は、いくつかを1つのまとまりにする。
-/
def groups : List (String × List Subject) :=
  [ ("tri-vi", [uTri, uVi]), ("num", [uNum]), ("mix-uf", [uMix, uUf]), ("agg", [uAgg]),
    ("nu-il-iu", [uNu, uIl, uIu]), ("ni-av-st-pk", [uNi, uAv, uSt, uPk]), ("all", [uAll]),
    ("inline", [uInN, uInT, uInH]) ]

/-- ユニオンの型の組ごとの、表の検査のまとまり -/
def tableBatches : List Batch :=
  groups.map fun (word, subs) =>
    { name := "table-" ++ word, cases := subs.flatMap fun sub => tableCasesOf sub ++ loopCasesOf sub ++ showCasesOf sub }

/-- 表の検査の全て -/
def tableCases : List ExecCase := tableBatches.flatMap (·.cases)

-- どの検査の期待値も、意味論から決まっている（誤りの目印が無い）
#guard tableCases.all fun c => c.expect.all fun l => !hasPart l.text missing
-- ユニオンの型は、どれも、ちょうど1つの組に入る
#guard (groups.flatMap fun (_, subs) => subs.map (·.name)) == subjects.map (·.name)
-- どのユニオンの型にも、値を返す関数へ書ける値が2つ以上ある（配列とループの検査が、2つ以上の値を調べる）
#guard subjects.all fun sub => sub.movables.length ≥ 2
-- `is` の行は、有効な変種だけが真になる（真は1つだけで、その位置は、入れた値の型の変種の位置である）
#guard allPairs.all fun (sub, s) =>
  let flags := (flagsOf sub s).splitOn " "
  flags.length == sub.arms.length && (flags.filter (· == "true")).length == 1 &&
    (sub.arms.zip flags).all fun (t, f) => (f == "true") == (t == s.ty)
-- 取り出した値の行は、入れた値の行と同じである
#guard allPairs.all fun (sub, s) => valueLineOf sub s == lineOf s.val && shownOf sub s == lineOf s.val

#guard (isLocalCase uTri (sInt .int 42)).body ==
  ["int s = 42;", "Tri u = s as Tri;", "println(\"{u is string} {u is int} {u is bool}\");"]
#guard (asLocalCase uTri (sInt .int 42)).body ==
  ["int s = 42;", "Tri u = s as Tri;", "int x = u as int;", "println(\"int=\" + \"{x}\" + \";\");"]
#guard (asParamCase uTri (sInt .int 42)).body ==
  ["int s = 42;", "Tri u = s as Tri;", "println(\"int=\" + cv_get_Tri_int(u) + \";\");"]
#guard (isLoopCase uNu).body ==
  ["Nu[3] arr = [cv_pick_Nu(0), cv_pick_Nu(1), cv_pick_Nu(2)];", "for (int k = 0; k < 3; k++) {",
   "    println(cv_is_Nu(arr[k]));", "}"]
#guard (isLoopCase uInN).body == ["for (int k = 0; k < 2; k++) {", "    println(cv_is_InIn(cv_pick_InIn(k)));", "}"]

end CmVerify.Items.Cm.Conv11
