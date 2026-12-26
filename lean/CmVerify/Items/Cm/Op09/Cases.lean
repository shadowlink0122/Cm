import CmVerify.Items.Cm.Op09.Values
import CmVerify.Gen.Case

/-!
# CM-OP-09 のローカル変数への複合代入

複合代入1つだけの関数を、型の組と演算子ごとに作り、実行時の値で確かめる。

- `<演算>_<左辺の型>_<右辺の型>`: 値の配列を二重のループで回し、全ての組を実行時に計算する
  - 整数どうしの組は、同じ関数を、全ての入力についての証明の対象にもする
- `<演算>_<左辺の型>_<右辺の型>/zero`: 右辺が `0` のときに、ゼロ除算で止まることを確かめる
- `<演算>_<左辺の型>_<右辺の型>/alignzero`: 左辺の型へ変換した右辺が `0` になるときに、ゼロ除算で止まることを確かめる

浮動小数のIRは証明の仕組みが扱えないので、浮動小数を含む組は実行の照合だけで確かめる。
-/

namespace CmVerify.Items.Cm.Op09

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Float (FloatTy)

/-- 値の配列を二重のループで回して、全ての組を実行時に計算する検査 -/
def loopCase (pl : Place) (op : BinOp) (a b : NumTy) (xs ys : List Operand) : ExecCase :=
  -- 止まる組は別の検査で確かめる
  let ys := ys.filter (usableRhs op a)
  let body := [
    s!"{a.storeTy}[{xs.length}] xs = [{", ".intercalate (xs.map (·.store))}];",
    s!"{b.storeTy}[{ys.length}] ys = [{", ".intercalate (ys.map (·.store))}];",
    s!"for (int i = 0; i < {xs.length}; i++) \{",
    s!"    for (int j = 0; j < {ys.length}; j++) \{",
    s!"        println(\"\{{callExpr pl op a b "xs[i]" "ys[j]"}}\");",
    "    }",
    "}" ]
  { name := fname pl op a b, decls := decls pl op a b, body
    expect := xs.flatMap fun x => ys.map fun y => lineFn pl op x y }

/-- 引数の組を変数に入れて、1回ずつ呼ぶ検査（実行時エラーで止まる組があれば、単独のプログラムにする） -/
def callCase (name : String) (pl : Place) (op : BinOp) (a b : NumTy) (args : List (Operand × Operand)) : ExecCase :=
  let stmts := args.zipIdx.flatMap fun ((x, y), i) =>
    [s!"{a.storeTy} x{i} = {x.store};", s!"{b.storeTy} y{i} = {y.store};",
      s!"println(\"\{{callExpr pl op a b s!"x{i}" s!"y{i}"}}\");"]
  { name, decls := decls pl op a b, body := stmts
    expect := args.map fun (x, y) => lineFn pl op x y
    ending := if args.any fun (x, y) => panics op x y then .stop 1 else .normal }

/-- 左辺の型が `a` の、ローカル変数への複合代入の検査（全ての右辺の型、全ての演算子） -/
def loopCases (a : NumTy) (level : Level) (seed : Nat) : List ExecCase :=
  let xs := leftValues a level seed
  NumTy.all.flatMap fun b =>
    let ys := rightValues a b level seed
    (opsOf a b).map fun op => loopCase .var op a b xs ys

/-- 右辺が `0` のときに、ゼロ除算で止まることを確かめる検査 -/
def zeroCase (op : BinOp) (ta tb : IntTy) : ExecCase :=
  callCase s!"{fname .var op (.int ta) (.int tb)}/zero" .var op (.int ta) (.int tb) [(.int ta 7, .int tb 0)]

/--
整数どうしの組の、ゼロ除算の検査。

- 左右の型が同じ組は、`/=` と `%=` の両方
- 左右の型が違う組は、4組に1組の割合で、`/=` と `%=` を交互に確かめる（全ての組の全ての入力は、証明で扱う）
-/
def intZeroCases (ta : IntTy) : List ExecCase :=
  let others := (IntTy.arith.filter (· != ta)).zipIdx
  let start := (IntTy.arith.idxOf ta) % 4
  [zeroCase .div ta ta, zeroCase .mod ta ta] ++
  others.filterMap fun (tb, i) =>
    if i % 4 == start then some (zeroCase (if (IntTy.arith.idxOf ta) % 2 == 0 then .div else .mod) ta tb) else none

/--
左辺の型へ変換した右辺が `0` になるときに、ゼロ除算で止まることを確かめる検査。
右辺は、左辺の型の幅より上のビットだけが立った値（`0` ではない）にする。
-/
def alignZeroCases : List ExecCase :=
  let pick : List (BinOp × IntTy × IntTy) :=
    [(.div, .tiny, .int), (.mod, .int, .long), (.div, .uint, .ulong), (.mod, .short, .uint)]
  pick.map fun (op, ta, tb) =>
    callCase s!"{fname .var op (.int ta) (.int tb)}/alignzero" .var op (.int ta) (.int tb)
      [(.int ta 7, .int tb (2 ^ ta.width))]

/--
左辺が整数で右辺が浮動小数の組の、ゼロ除算の検査。
右辺は、`0.0` と、切り詰めると `0` になる `0.5` を、左辺の型ごとに入れ替えて使う。
-/
def floatZeroCases (ta : IntTy) : List ExecCase :=
  let i := IntTy.arith.idxOf ta
  let tb := (FloatTy.all.drop (i % 4)).headD .double
  let op := if i % 2 == 0 then BinOp.div else BinOp.mod
  let rhs := if (i / 2) % 2 == 0 then 0 else Spec.Float.ofRat tb.fmt 1 2 false
  [callCase s!"{fname .var op (.int ta) (.flt tb)}/zero" .var op (.int ta) (.flt tb) [(.int ta 7, .flt tb rhs)]]

/-- 反例の割り当てから、型の値を読む（型の範囲に収める） -/
def counterValue (t : IntTy) (assign : List (String × String)) (name : String) : Option Int :=
  (counterNat assign name).map fun x => wrap t (Int.ofNat x)

-- 反例の値は、型の範囲に収めて読む
#guard counterValue .tiny [("x0", "128#8"), ("x1", "0#32")] "x0" == some (-128)
#guard counterValue .int [("x0", "128#8"), ("x1", "0#32")] "x1" == some 0
#guard counterValue .uint [("x1", "4294967295#32")] "x1" == some 4294967295
#guard counterValue .long [("x1", "9223372036854775808#64")] "x1" == some (-9223372036854775808)
#guard counterValue .utiny [("x0", "0xff#8")] "x0" == some 255
#guard counterValue .int [("x0", "12#32")] "x1" == none

/-- 全ての入力についての証明の対象（整数どうしの組の、複合代入1つだけの関数） -/
def proofCase (op : BinOp) (ta tb : IntTy) : ProofCase :=
  let a := NumTy.int ta
  let b := NumTy.int tb
  let name := fname .var op a b
  let t := s!"(Spec.Compound.intAssign .{binOpCtor op} {ta.signed} {tb.signed} {Compound.shiftWidth ta tb} x0 x1)"
  { name
    decls := decls .var op a b
    -- 引数を変数に入れずに渡す
    call := s!"println(\"\{{name}((3), (4))}\");"
    binders := [("x0", s!"BitVec {ta.width}"), ("x1", s!"BitVec {tb.width}")]
    irArgs := ["x0", "x1"]
    panic := s!"{t}.panic"
    unspec := s!"{t}.unspec"
    val := s!"{t}.val"
    imports := ["CmVerify.Spec.Compound"]
    confirm := fun assign =>
      match counterValue ta assign "x0", counterValue tb assign "x1" with
      | some x, some y => some (callCase name .var op a b [(.int ta x, .int tb y)])
      | _, _ => none }

/-- 証明の対象の全て（整数の型の全ての組 × 全ての演算子） -/
def proofs : List ProofCase :=
  IntTy.arith.flatMap fun ta => IntTy.arith.flatMap fun tb => allOps.map fun op => proofCase op ta tb

end CmVerify.Items.Cm.Op09
