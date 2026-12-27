import CmVerify.Gen.Child
import CmVerify.Spec.Stop.Test

/-!
# NAT-PANIC-01 の、止まる原因と、検査の作り方

止まる原因を、`int` の値の式で表す。
式は変数を1つ使い、変数が `0` なら止まり、`0` でなければ値になる。
同じ式を、止まらない値と止まる値で続けて動かして、止まるときだけ止まることを確かめる。

動作の並び（`Spec/Stop.lean` の `Act`）から、期待する結果を求める。
検査は、次の2つの動かし方をする。

- `script`: 1つのプログラムで1回だけ止まる
- `forked`: 止まる部分を子プロセスで動かし、1つのプログラムに何個も置く（`Gen/Child.lean`）

`panic` の系統の終了コードは、`0` でないことを確かめる。
値は、原因ごとに1件の `code_` の検査だけで確かめる。
-/

namespace CmVerify.Items.Nat.Panic01

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Stop (Act Cause)

/-- 行を並べて、1つの文字列にする -/
def text (ls : List String) : String := "\n".intercalate ls

/-- 宣言（`head` は、本体の前まで） -/
def fnOf (head : String) (body : List String) : String := text ([head ++ " {"] ++ body.map ("    " ++ ·) ++ ["}"])

/-- 出力 `out` に文面が続いたときの行（改行していない出力には、文面が続く。`pre` は、行の始まりに付く文字列） -/
def withText (pre out : String) (c : Cause) : List Line :=
  let ls := (out ++ c.text.1).splitOn "\n"
  let last := pre ++ ls.getLastD ""
  ls.dropLast.map (fun l => Line.exact (pre ++ l)) ++ [if c.text.2 then Line.exact last "実行時エラーの文面" else Line.unspec s!"`{last}` で始まる行" (·.startsWith last) "実行時エラーの文面"]

/-- 動作の並びから求めた、標準出力の行 -/
def expected (acts : List Act) : List Line :=
  match Stop.run acts with
  | (out, some c) => if c.toStderr then (Stop.rows out).map (Line.exact ·) else withText "" out c
  | (out, none) => (Stop.rows out).map (Line.exact ·)

/-- 動作の並びから求めた、終わり方（`strict` なら、`panic` の系統でも、終了コードの値を確かめる） -/
def ending (acts : List Act) (strict : Bool := false) : Ending :=
  match (Stop.run acts).2 with
  | some c => if !c.toStderr then .stop Stop.exitCode else if strict then .stop Stop.exitCode [c.text.1] else .abort [c.text.1]
  | none => .normal

/-- 検査を作る -/
def script (name : String) (imports decls body : List String) (acts : List Act) (strict : Bool := false) : ExecCase :=
  { name, imports := "std::io::print" :: imports, decls, body, expect := expected acts, ending := ending acts strict }

/-- 子プロセスの結果の行（`merged` なら、標準エラー出力も、標準出力と同じ出力先になる） -/
def childLines (acts : List Act) (merged : Bool) : List Line :=
  match Stop.run acts with
  | (out, none) => Line.exact "code 0" "終了コード" :: (Child.rows "out" out).map (Line.exact ·)
  | (out, some c) =>
    (if c.toStderr then Line.unspec "`0` でない終了コード" (fun l => l.startsWith "code " && l != "code 0") "終了コード" else Line.exact s!"code {Stop.exitCode}" "終了コード") ::
      (if c.toStderr && !merged then (Child.rows "out" out).map (Line.exact ·) ++ withText "err|" "" c else withText "out|" out c)

/-- 止まる部分を子プロセスで動かす検査を作る -/
def forked (name : String) (imports decls body : List String) (acts : List Act) (merged : Bool := false) : ExecCase :=
  { name, imports := "std::io::print" :: imports, decls := Child.decls ++ decls ++ [fnOf s!"void {name}_body()" body], body := Child.call s!"{name}_body" merged, expect := childLines acts merged }

/-- 出力の並びを、動作の並びにする -/
def outs (ls : List String) : List Act := ls.map Act.out

/-- 止まる原因と、それを表す式 -/
structure Kind where
  tag : String
  imports : List String := []
  decls : List String := []
  /-- 変数の名前から作る式（変数が `0` なら止まる） -/
  expr : String → String
  /-- 変数が `0` でないときの値（`0` 以上の変数では、`0` 以上になる） -/
  value : Int → Int
  cause : Cause
  /-- 関数を呼ばない式かどうか（ラムダの中では、トップレベルの関数を呼ぶと、今はコンパイルできない） -/
  plain : Bool := false
  deriving Inhabited

/-- `expect` に渡す文面（文字列リテラルは、文字列の補間の中に書けないので、関数で返す） -/
def needDecl : String := "string need() { return \"need a value\"; }"
def optionDecl : String := fnOf "Option<int> find_it(int k)" ["if (k == 0) {", "    return Option::None;", "}", "return Option::Some(k + 40);"]
def resultDecl : String := fnOf "Result<int, string> parse_it(int k)" ["if (k == 0) {", "    return Result::Err(\"zero\");", "}", "return Result::Ok(k * 3);"]
def settleDecl : String := fnOf "Result<string, int> settle(int k)" ["if (k == 0) {", "    return Result::Ok(\"fine\");", "}", "return Result::Err(k + 7);"]
def unionDecls : List String := ["typedef Num = int | string;", fnOf "Num pick_num(int k)" ["if (k == 0) {", "    string s = \"zero\";", "    return s as Num;", "}", "return (k + 2) as Num;"]]
/-- `0` のときに `panic` を呼ぶ関数（文面には、変数の値を埋め込む） -/
def needItDecl : String := fnOf "int need_it(int k)" ["if (k == 0) {", "    panic(\"need_it {k}!\");", "}", "return k * 5;"]

/-- 止まる原因の一覧 -/
def kinds : List Kind := [
  { tag := "div", expr := fun k => s!"(84 / {k})", value := fun k => (84 : Int).tdiv k, cause := .divZero, plain := true },
  { tag := "mod", expr := fun k => s!"(85 % {k})", value := fun k => (85 : Int).tmod k, cause := .divZero, plain := true },
  { tag := "none", decls := [optionDecl], expr := fun k => s!"find_it({k}).unwrap()", value := (· + 40), cause := .unwrapNone },
  { tag := "expect_none", decls := [optionDecl, needDecl], expr := fun k => s!"find_it({k}).expect(need())", value := (· + 40), cause := .expect "need a value" },
  { tag := "err", decls := [resultDecl], expr := fun k => s!"parse_it({k}).unwrap()", value := (· * 3), cause := .unwrapErr },
  { tag := "expect_err", decls := [resultDecl, needDecl], expr := fun k => s!"parse_it({k}).expect(need())", value := (· * 3), cause := .expect "need a value" },
  { tag := "unwrap_err", decls := [settleDecl], expr := fun k => s!"settle({k}).unwrap_err()", value := (· + 7), cause := .unwrapOk },
  { tag := "union", decls := unionDecls, expr := fun k => s!"(pick_num({k}) as int)", value := (· + 2), cause := .unionCast },
  { tag := "panic", imports := ["std::debug::panic"], decls := [needItDecl], expr := fun k => s!"need_it({k})", value := (· * 5), cause := .panic "need_it 0!" },
  { tag := "core", imports := ["std::core::panic"], decls := [needItDecl], expr := fun k => s!"need_it({k})", value := (· * 5), cause := .panic "need_it 0!" },
  { tag := "assert", imports := ["std::debug::assert"], decls := [fnOf "int sure(int k)" ["assert(k != 0, \"k is {k}\");", "return k * 6;"]], expr := fun k => s!"sure({k})", value := (· * 6), cause := .assertion "k is 0" } ]

/-- 原因ごとの検査の宣言、本体、動作（止まらない値の行、改行していない出力、止まる値の順に動かす） -/
def Kind.parts (k : Kind) (name : String) : List String × List String × List Act :=
  (k.decls ++ [fnOf s!"void {name}(int k)" [s!"int v = {k.expr "k"};", "println(\"v {v}\");"]], [s!"{name}(3);", "print(\"tail \");", s!"{name}(0);", "println(\"after\");"], [.out s!"v {k.value 3}\n", .out "tail ", .stop k.cause, .out "after\n"])

def Kind.case (k : Kind) (name : String) (strict : Bool := false) : ExecCase :=
  let (decls, body, acts) := k.parts name
  script name k.imports decls body acts strict

def Kind.child (k : Kind) (name : String) (merged : Bool := false) : ExecCase :=
  let (decls, body, acts) := k.parts name
  forked name k.imports decls body acts merged

def kindCases : List ExecCase := kinds.map fun k => k.case s!"kind_{k.tag}"

/-- `panic` の系統の、終了コードの値の検査 -/
def codeCases : List ExecCase := (kinds.filter (·.cause.toStderr)).map fun k => k.case s!"code_{k.tag}" true

#guard (expected [.out "a\n", .out "b", .stop .divZero, .out "c\n"]).map (·.text) == ["a", "binteger division by zero"]
#guard (expected [.out "b", .stop (.panic "m")]).map (·.text) == ["b"] && ending [.stop (.panic "m")] == .abort ["panic: m"] && ending [.stop (.panic "m")] true == .stop 1 ["panic: m"]
#guard (childLines [.out "a\n", .out "b", .stop .divZero] false).map (·.text) == ["code 1", "out|a", "out|binteger division by zero"]
#guard ((childLines [.out "a\nb", .stop (.panic "m")] false).drop 1).map (·.text) == ["out|a", "out|b\\", "err|panic: m"] && ((childLines [.out "b", .stop (.panic "m")] true).drop 1).map (·.text) == ["out|bpanic: m"]
#guard ending [.stop .unionCast] == .stop 1 && ending [.out "a"] == .normal
#guard kinds.all fun k => [1, 2, 3, 4, 5].all fun (x : Nat) => k.value x ≥ 0

end CmVerify.Items.Nat.Panic01
