import CmVerify.Items.Cm.Conv11.Stops

/-!
# CM-CONV-11 の、コンパイラが拒否する `is`、`as`、型パターン

次の形が、コンパイルエラーになることを確かめる。

- ユニオンの変種に無い型を対象にした `is`
- ユニオンでない値への `is`
- ユニオンの変種に無い型を対象にした、ユニオンからの `as`
- ユニオンの変種に無い型の型パターンと、ユニオンでない値への型パターン

診断の文面を定めた仕様の文は無いので、`error: ` と、今の文面の一部だけを照合する。
-/

namespace CmVerify.Items.Cm.Conv11

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Union

/-- 変種に無い型を対象にしたときの診断のうち、照合する部分 -/
def lacksDiag : List String := ["error: ", "is not a variant of the union"]

/-- ユニオンでない値に使ったときの診断のうち、照合する部分 -/
def nonUnionDiag : List String := ["error: ", "union"]

/-- 変種に無い型を対象にする組（ユニオンの型、入れておく値、対象の型） -/
def lacksTargets : List (Subject × Sample × Ty) :=
  [ (uTri, sInt .int 42, .int .long), (uTri, sInt .int 42, .null), (uTri, sInt .int 42, .record "Pt"),
    (uNu, sInt .int 31337, .text), (uIl, sInt .int 5, .int .uint),
    (uAgg, sSlice "three" [7, 8, 9], .slice .text), (uAgg, sPointer .int 31, .pointer (.int .long)),
    (uMix, sFloat .float "1p5" "1.5" bitsF15, .float .ufloat) ]

/-- 変種に無い型を対象にした `is` が、コンパイルエラーになる検査 -/
def rejectIsCase (sub : Subject) (s : Sample) (t : Ty) : ExecCase :=
  { name := "reject_is_" ++ sub.key ++ "_" ++ tyKey t
    decls := dedup (sub.decls ++ tyDecls t)
    body := sub.enter s ++ ["bool f = u is " ++ tyName t ++ ";", "println(\"{f}\");"]
    expect := []
    ending := .reject lacksDiag }

/-- 変種に無い型を対象にした `as` が、コンパイルエラーになる検査（`null` は、取り出す型に書かない） -/
def rejectAsCase (sub : Subject) (s : Sample) (t : Ty) : ExecCase :=
  { name := "reject_as_" ++ sub.key ++ "_" ++ tyKey t
    decls := dedup (sub.decls ++ tyDecls t)
    body := sub.enter s ++ [tyName t ++ " x = u as " ++ tyName t ++ ";", sayValue t "x"]
    expect := []
    ending := .reject lacksDiag }

/-- ユニオンでない値（型の表記、値の式、`is` の対象の型） -/
def plainTargets : List (String × String × List String × String × String) :=
  [ ("int", "int", [], "5", "int"), ("string", "string", [], "\"plain\"", "string"),
    ("pt", "Pt", tyDecls (.record "Pt"), "Pt{x: 1, y: 2}", "Pt"), ("int_long", "int", [], "5", "long") ]

/-- ユニオンでない値への `is` が、コンパイルエラーになる検査 -/
def rejectPlainCase (word ty : String) (decls : List String) (expr target : String) : ExecCase :=
  { name := "reject_is_plain_" ++ word
    decls
    body := [ty ++ " v = " ++ expr ++ ";", "bool f = v is " ++ target ++ ";", "println(\"{f}\");"]
    expect := []
    ending := .reject nonUnionDiag }

/-- 変種に無い型の型パターンが、コンパイルエラーになる検査 -/
def rejectPatternCase (sub : Subject) (s : Sample) (t : Ty) (form : Subject → String → List Branch → List String)
    (word : String) : ExecCase :=
  { name := "reject_match_" ++ word ++ "_" ++ sub.key ++ "_" ++ tyKey t
    decls := dedup (sub.decls ++ tyDecls t)
    body := sub.enter s ++ form sub "u" [{ pat := .ty t }, { pat := .wild }]
    expect := []
    ending := .reject lacksDiag }

/-- ユニオンでない値への型パターンが、コンパイルエラーになる検査 -/
def rejectPlainPatternCase : ExecCase :=
  { name := "reject_match_plain_int"
    body :=
      [ "int v = 5;", "match (v) {", "    int b0 => { println(\"int=\" + \"{b0}\" + \";\"); },",
        "    _ => { println(\"other\"); },", "}" ]
    expect := []
    ending := .reject nonUnionDiag }

/-- コンパイラが拒否する検査の全て -/
def rejectCases : List ExecCase :=
  lacksTargets.map (fun (sub, s, t) => rejectIsCase sub s t) ++
  (lacksTargets.filter fun (_, _, t) => t != .null).map (fun (sub, s, t) => rejectAsCase sub s t) ++
  plainTargets.map (fun (word, ty, decls, expr, target) => rejectPlainCase word ty decls expr target) ++
  [ rejectPatternCase uTri (sInt .int 42) (.int .long) stmtForm "stmt",
    rejectPatternCase uTri (sInt .int 42) (.int .long) matchExpr "expr",
    rejectPatternCase uNu (sInt .int 31337) .text stmtForm "stmt",
    rejectPlainPatternCase ]

-- 変種に無い型を対象にする組は、どれも、意味論の定義で、対象の型が変種に無い（`is` の結果が決まらない）
#guard lacksTargets.all fun (sub, s, t) => sub.ty.lacks t && holdsOf sub s t == none && takenOf sub s t == none
-- 変種に無い型の型パターンは、意味論の定義で、拒否される
#guard [(uTri, sInt .int 42, Ty.int .long), (uNu, sInt .int 31337, Ty.text)].all fun (sub, s, t) =>
  ((sub.put s).map fun x => choose sub.ty x [{ pat := .ty t }, { pat := .wild }]) == some .rejected
-- どの検査も、コンパイラが拒否することを期待し、照合する診断の部分を持つ
#guard rejectCases.all fun c =>
  c.expect.isEmpty &&
    match c.ending with
    | .reject diags => diags.length ≥ 2
    | _ => false
-- 照合する部分は、今の診断の文面に含まれる
#guard lacksDiag.all (hasPart "error: the target type 'long' is not a variant of the union") &&
  lacksDiag.all (hasPart "error: type pattern 'long' is not a variant of the union") &&
  nonUnionDiag.all (hasPart "error: 'is' can only be used on union-typed values (left-hand type: int)") &&
  nonUnionDiag.all (hasPart "error: type patterns can only be used in match on union types (target type: int)")

#guard (rejectIsCase uTri (sInt .int 42) (.int .long)).body ==
  ["int s = 42;", "Tri u = s as Tri;", "bool f = u is long;", "println(\"{f}\");"]

end CmVerify.Items.Cm.Conv11
