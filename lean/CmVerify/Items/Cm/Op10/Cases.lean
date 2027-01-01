import CmVerify.Items.Cm.Op10.Values

/-!
# CM-OP-10 の、演算1つだけの関数

`++` か `--` を1つだけ行う関数を、型、前置か後置、演算の向き、返す値の種類ごとに作り、実行時の値で確かめる。

- `<前置か後置>_<向き>_<型>`: 文として書いた演算の後の、変数の値（`++a; return a;`）
- `<前置か後置>_<向き>_value_<型>`: 式として使った演算の、式の値（`int now = ++a; return now;`）
- `<前置か後置>_<向き>_after_<型>`: 式として使った演算の後の、変数の値（`int now = ++a; return a;`）

検査は、値の配列をループで回して、全ての値を実行時に計算する。
整数の型の関数は、同じ関数を、全ての入力についての証明の対象にもする。
浮動小数のIRは証明の仕組みが扱えないので、浮動小数の型は実行の照合だけで確かめる。
-/

namespace CmVerify.Items.Cm.Op10

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Step (Dir Fix)

/-- 値の配列をループで回して、全ての値を実行時に計算する検査 -/
def loopCase (pl : Place) (f : Fix) (d : Dir) (sh : Shape) (t : NumTy) (xs : List Operand) : ExecCase :=
  let n := xs.length
  { name := fname pl f d sh t
    decls := decls pl f d sh t
    body := [
      s!"{t.storeTy}[{n}] xs = [{", ".intercalate (xs.map (·.store))}];",
      s!"for (int i = 0; i < {n}; i++) \{",
      s!"    println(\"\{{callExpr pl f d sh t "xs[i]"}}\");",
      "}" ]
    expect := xs.map fun x => lineFn pl f d sh x }

/-- 値を変数に入れて、1回ずつ呼ぶ検査（証明の反例を、実行で確かめるときに使う） -/
def callCase (name : String) (f : Fix) (d : Dir) (sh : Shape) (t : NumTy) (args : List Operand) : ExecCase :=
  let stmts := args.zipIdx.flatMap fun (x, i) =>
    [s!"{t.storeTy} x{i} = {x.store};", s!"println(\"\{{callExpr .var f d sh t s!"x{i}"}}\");"]
  { name, decls := decls .var f d sh t, body := stmts
    expect := args.map fun x => lineFn .var f d sh x }

/-- 型 `t` の、演算1つだけの関数の検査（前置と後置、2つの向き、3種類の値） -/
def loopCases (t : NumTy) (level : Level) (seed : Nat) : List ExecCase :=
  let xs := valuesOf t level seed
  Fix.all.flatMap fun f => Dir.all.flatMap fun d => Shape.all.map fun sh => loopCase .var f d sh t xs

/-- 反例の割り当てから、型の値を読む（型の範囲に収める） -/
def counterValue (t : IntTy) (assign : List (String × String)) (name : String) : Option Int :=
  (counterNat assign name).map fun x => wrap t (Int.ofNat x)

-- 反例の値は、型の範囲に収めて読む
#guard counterValue .tiny [("x0", "128#8")] "x0" == some (-128)
#guard counterValue .utiny [("x0", "0xff#8")] "x0" == some 255
#guard counterValue .long [("x0", "9223372036854775808#64")] "x0" == some (-9223372036854775808)
#guard counterValue .int [("x0", "12#32")] "x1" == none

/-- 定理に書く、意味論の定義の式（文の形と、演算の後の変数の値は、対象に入る値。式の値は、前置か後置で変わる） -/
def specTerm (f : Fix) (d : Dir) (sh : Shape) (t : IntTy) : String :=
  match sh with
  | .value => s!"(Spec.Step.intValue .{f.name} .{d.name} {t.signed} x0)"
  | .stmt | .after => s!"(Spec.Step.intStored .{d.name} {t.signed} x0)"

/-- 全ての入力についての証明の対象（整数の型の、演算1つだけの関数） -/
def proofCase (f : Fix) (d : Dir) (sh : Shape) (t : IntTy) : ProofCase :=
  let nt := NumTy.int t
  let name := fname .var f d sh nt
  let term := specTerm f d sh t
  { name
    decls := decls .var f d sh nt
    -- 引数を変数に入れずに渡す
    call := s!"println(\"\{{name}((3))}\");"
    binders := [("x0", s!"BitVec {t.width}")]
    irArgs := ["x0"]
    panic := s!"{term}.panic"
    unspec := s!"{term}.unspec"
    val := s!"{term}.val"
    imports := ["CmVerify.Spec.Step"]
    confirm := fun assign =>
      (counterValue t assign "x0").map fun x => callCase name f d sh nt [.int t x] }

/-- 証明の対象の全て（整数の型10種 × 前置と後置 × 2つの向き × 3種類の値） -/
def proofs : List ProofCase :=
  NumTy.intTypes.flatMap fun t =>
    Fix.all.flatMap fun f => Dir.all.flatMap fun d => Shape.all.map fun sh => proofCase f d sh t

-- 定理に書く式は、意味論の定義の名前と引数の並びに合わせる
#guard specTerm .pre .inc .stmt .int == "(Spec.Step.intStored .inc true x0)"
#guard specTerm .post .dec .value .utiny == "(Spec.Step.intValue .post .dec false x0)"
#guard specTerm .post .dec .after .utiny == "(Spec.Step.intStored .dec false x0)"
#guard proofs.length == 120

end CmVerify.Items.Cm.Op10
