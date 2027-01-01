import CmVerify.Items.Cm.Op13.Runs

/-!
# CM-OP-13 の、定数の経路の検査

配列とスライスの値を、リテラルと定数で書いて比べる検査を置く。

- ローカル変数を、配列リテラルで初期化する
- ローカルの `const` を、配列リテラルで初期化する
- グローバルの `const` の配列を、配列リテラルで初期化する
- グローバル変数の配列とスライスを、配列リテラルで初期化する
- 比較の結果は、補間に直接書く形、`bool` の変数の初期化に書く形、`if` の条件に書く形で使う

比べる組は、実行時の値での検査と同じく、同じ内容の組と、それ以外の組に分ける。
`string` の要素では、同じ内容の組の左右が、別の場所に書いた同じ内容のリテラルになる。
-/

namespace CmVerify.Items.Cm.Op13

open CmVerify.Gen
open CmVerify.Spec

/-- 定数の経路で使う並び（要素の番号） -/
def constBase : List Nat := [0, 1, 2]
/-- 基準と、末尾だけが違う並び -/
def constLast : List Nat := [0, 1, 3]
/-- 基準と、先頭だけが違う並び -/
def constFirst : List Nat := [3, 1, 2]
/-- 基準の先頭の部分 -/
def constShort : List Nat := [0, 1]

/-- 要素の番号の並びを、配列リテラルにする -/
def arrayLit (e : Elem) (idx : List Nat) : String :=
  "[" ++ ", ".intercalate (idx.map fun i => e.lit (e.atom i)) ++ "]"

#guard arrayLit (.int .short) constBase == "[0, 1, 32767]" && arrayLit .bool constLast == "[false, true, true]"
#guard arrayLit .text constBase == "[\"ab\", \"cd\", \"\"]" && arrayLit (.float .double) constFirst == "[-2.5, 1.5, 2.5]"
#guard arrayLit (.int .int) [] == "[]"

/-- 文の並びと、それが出力するはずの行 -/
structure Shown where
  stmts : List String := []
  lines : List Line := []
  deriving Inhabited

instance : Append Shown := ⟨fun a b => { stmts := a.stmts ++ b.stmts, lines := a.lines ++ b.lines }⟩

/-- 出力しない文 -/
def plainStmt (s : String) : Shown := { stmts := [s] }

/-- 比較を補間に直接書いて出力する（`xs` と `ys` は、左右の値の要素の番号） -/
def showDirect (e : Elem) (rel : Rel) (l r : String) (xs ys : List Nat) : Shown :=
  { stmts := ["println(\"{" ++ s!"{l} {rel.symbol} {r}" ++ "}\");"]
    lines := [resultLine (rel.eval e (e.values xs) (e.values ys)) 1 (explain e rel (e.values xs) (e.values ys))] }

/-- 比較を `bool` の変数の初期化に書いてから出力する -/
def showVar (e : Elem) (rel : Rel) (name l r : String) (xs ys : List Nat) : Shown :=
  { stmts := [s!"bool {name} = {l} {rel.symbol} {r};", "println(\"{" ++ name ++ "}\");"]
    lines := [resultLine (rel.eval e (e.values xs) (e.values ys)) 1 (explain e rel (e.values xs) (e.values ys) ++ "（変数の初期化）")] }

/-- 比較を `if` の条件に書いて、選ばれた枝を出力する -/
def showIf (e : Elem) (rel : Rel) (l r : String) (xs ys : List Nat) : Shown :=
  let res := rel.eval e (e.values xs) (e.values ys)
  let what := explain e rel (e.values xs) (e.values ys) ++ "（if の条件）"
  { stmts := [s!"if ({l} {rel.symbol} {r}) \{ println(\"yes\"); } else \{ println(\"no\"); }"]
    lines := [
      if res.unspec then Line.unspec "yes か no" (fun s => s == "yes" || s == "no") what
      else Line.exact (if res.val then "yes" else "no") what ] }

/-- グローバルの宣言の名前（要素の型の名前を後ろに付ける） -/
def globalName (stem : String) (e : Elem) : String := s!"{stem}_{e.name}"

/-- グローバルの `const` の配列 -/
def globalConst (stem : String) (e : Elem) (idx : List Nat) : String :=
  s!"const {e.name}[{idx.length}] {globalName stem e} = {arrayLit e idx};"

/-- グローバル変数の配列 -/
def globalArray (stem : String) (e : Elem) (idx : List Nat) : String :=
  s!"{e.name}[{idx.length}] {globalName stem e} = {arrayLit e idx};"

/-- グローバル変数のスライス -/
def globalSlice (stem : String) (e : Elem) (idx : List Nat) : String :=
  s!"{e.name}[] {globalName stem e} = {arrayLit e idx};"

/-- ローカルの配列の宣言 -/
def localArray (e : Elem) (name : String) (idx : List Nat) (isConst : Bool := false) : Shown :=
  plainStmt s!"{if isConst then "const " else ""}{e.name}[{idx.length}] {name} = {arrayLit e idx};"

/-- ローカルのスライスの宣言 -/
def localSlice (e : Elem) (name : String) (idx : List Nat) (isConst : Bool := false) : Shown :=
  plainStmt s!"{if isConst then "const " else ""}{e.name}[] {name} = {arrayLit e idx};"

/-- 検査にまとめる -/
def constCase (name : String) (decls : List String) (parts : List Shown) : ExecCase :=
  { name
    decls
    body := parts.flatMap (·.stmts)
    expect := parts.flatMap (·.lines) }

/-- 同じ内容の、固定長の配列どうしを比べる検査 -/
def constArraySame (e : Elem) (rel : Rel) : ExecCase :=
  let ka := globalName "KA" e
  let kb := globalName "KB" e
  let ga := globalName "ga" e
  let gb := globalName "gb" e
  constCase s!"const_array_{rel.name}_{e.name}_same"
    [globalConst "KA" e constBase, globalConst "KB" e constBase, globalArray "ga" e constBase, globalArray "gb" e constBase] [
    localArray e "va" constBase,
    localArray e "vb" constBase,
    showDirect e rel "va" "vb" constBase constBase,
    localArray e "ca" constBase true,
    localArray e "cb" constBase true,
    showDirect e rel "ca" "cb" constBase constBase,
    showDirect e rel ka kb constBase constBase,
    showDirect e rel ga gb constBase constBase,
    showDirect e rel "va" ka constBase constBase,
    showDirect e rel "ca" ga constBase constBase,
    showVar e rel "res" "va" "vb" constBase constBase,
    showIf e rel "ca" "cb" constBase constBase ]

/-- 内容の違う、固定長の配列どうしを比べる検査 -/
def constArrayOther (e : Elem) (rel : Rel) : ExecCase :=
  let ka := globalName "KA" e
  let kc := globalName "KC" e
  let ga := globalName "ga" e
  let gc := globalName "gc" e
  constCase s!"const_array_{rel.name}_{e.name}_other"
    [globalConst "KA" e constBase, globalConst "KC" e constLast, globalArray "ga" e constBase, globalArray "gc" e constFirst] [
    localArray e "va" constBase,
    localArray e "vc" constLast,
    localArray e "vd" constFirst,
    showDirect e rel "va" "vc" constBase constLast,
    showDirect e rel "va" "vd" constBase constFirst,
    showDirect e rel "vc" "vd" constLast constFirst,
    localArray e "ca" constBase true,
    localArray e "cc" constLast true,
    showDirect e rel "ca" "cc" constBase constLast,
    showDirect e rel ka kc constBase constLast,
    showDirect e rel ga gc constBase constFirst,
    showDirect e rel "va" kc constBase constLast,
    showDirect e rel "ca" gc constBase constFirst,
    showVar e rel "res" "va" "vc" constBase constLast,
    showIf e rel "ca" "cc" constBase constLast ]

/-- 同じ内容の、スライスどうしを比べる検査 -/
def constSliceSame (e : Elem) (rel : Rel) : ExecCase :=
  let gsa := globalName "gsa" e
  let gsb := globalName "gsb" e
  constCase s!"const_slice_{rel.name}_{e.name}_same"
    [globalSlice "gsa" e constBase, globalSlice "gsb" e constBase] [
    localSlice e "sa" constBase,
    localSlice e "sb" constBase,
    showDirect e rel "sa" "sb" constBase constBase,
    localSlice e "csa" constBase true,
    localSlice e "csb" constBase true,
    showDirect e rel "csa" "csb" constBase constBase,
    showDirect e rel gsa gsb constBase constBase,
    showDirect e rel "sa" gsa constBase constBase,
    showVar e rel "res" "sa" "sb" constBase constBase,
    showIf e rel "csa" "csb" constBase constBase ]

/-- 内容や長さの違うスライスどうしと、空のスライスどうしを比べる検査 -/
def constSliceOther (e : Elem) (rel : Rel) : ExecCase :=
  let gsa := globalName "gsa" e
  let gsc := globalName "gsc" e
  constCase s!"const_slice_{rel.name}_{e.name}_other"
    [globalSlice "gsa" e constBase, globalSlice "gsc" e constShort] [
    localSlice e "sa" constBase,
    localSlice e "sc" constShort,
    localSlice e "sd" constLast,
    localSlice e "ea" [],
    localSlice e "eb" [],
    showDirect e rel "sa" "sc" constBase constShort,
    showDirect e rel "sc" "sa" constShort constBase,
    showDirect e rel "sa" "sd" constBase constLast,
    showDirect e rel "ea" "eb" [] [],
    showDirect e rel "sa" "ea" constBase [],
    showDirect e rel "ea" "sa" [] constBase,
    showDirect e rel gsa gsc constBase constShort,
    showDirect e rel "sd" gsa constLast constBase,
    localSlice e "csa" constBase true,
    localSlice e "csc" constFirst true,
    showDirect e rel "csa" "csc" constBase constFirst,
    showVar e rel "res" "sa" "sc" constBase constShort,
    showIf e rel "csa" "csc" constBase constFirst ]

/-- 定数の経路の検査（構造体の要素は、定数の経路では確かめない） -/
def constCases (e : Elem) : List ExecCase :=
  Rel.all.flatMap fun rel =>
    (if e.arraySame then [constArraySame e rel] else []) ++
    [constArrayOther e rel, constSliceSame e rel, constSliceOther e rel]

-- 検査の形
#guard (constArraySame (.int .int) .eq).decls == [
  "const int[3] KA_int = [0, 1, 2147483647];",
  "const int[3] KB_int = [0, 1, 2147483647];",
  "int[3] ga_int = [0, 1, 2147483647];",
  "int[3] gb_int = [0, 1, 2147483647];" ]
#guard (constArraySame (.int .int) .eq).body == [
  "int[3] va = [0, 1, 2147483647];",
  "int[3] vb = [0, 1, 2147483647];",
  "println(\"{va == vb}\");",
  "const int[3] ca = [0, 1, 2147483647];",
  "const int[3] cb = [0, 1, 2147483647];",
  "println(\"{ca == cb}\");",
  "println(\"{KA_int == KB_int}\");",
  "println(\"{ga_int == gb_int}\");",
  "println(\"{va == KA_int}\");",
  "println(\"{ca == ga_int}\");",
  "bool res = va == vb;",
  "println(\"{res}\");",
  "if (ca == cb) { println(\"yes\"); } else { println(\"no\"); }" ]
#guard (constArraySame (.int .int) .eq).expect.map (·.text) == ["true", "true", "true", "true", "true", "true", "true", "yes"]
#guard (constArraySame (.int .int) .ne).expect.map (·.text) == ["false", "false", "false", "false", "false", "false", "false", "no"]
#guard (constArrayOther .text .eq).expect.map (·.text) ==
  ["false", "false", "false", "false", "false", "false", "false", "false", "false", "no"]
#guard (constSliceOther .text .eq).expect.map (·.text) ==
  ["false", "false", "false", "true", "false", "false", "false", "false", "false", "false", "no"]
#guard (constSliceOther (.float .double) .ne).expect.map (·.text) ==
  ["true", "true", "true", "false", "true", "true", "true", "true", "true", "true", "yes"]
#guard (constSliceSame .bool .eq).expect.all fun l => l.text == "true" || l.text == "yes"
-- 検査の数
#guard (constCases (.int .int)).length == 8 && (constCases .text).length == 8 && (constCases (.float .ufloat)).length == 6

end CmVerify.Items.Cm.Op13
