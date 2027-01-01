import CmVerify.Items.Cm.Conv06.Cases

/-!
# CM-CONV-06 の証明の対象

整数どうしの暗黙の変換を1つだけ行う関数について、`cm` が出したIRの戻り値が、意味論の定義（`Spec.Implicit.intBits`）と、全ての入力で一致することを証明する。

- `prove_init_<変換元>_<変換先>`: 宣言の初期化（`D r = x; return r;`）
- `prove_return_<変換元>_<変換先>`: `return` の値（`return x;`）
- `prove_arg_<変換元>_<変換先>`: 関数の実引数（`return prove_takes_<変換先>(x);`）
- `prove_assign_<変換元>_<変換先>`: 代入（`D r = 0; r = x; return r;`）

浮動小数が絡む変換は、証明の仕組みが浮動小数のIRを扱えないので、実行の照合だけで確かめる。
-/

namespace CmVerify.Items.Cm.Conv06

open CmVerify.Spec

/-- 証明の対象にする形 -/
inductive ProofShape where
  | init
  | ret
  | arg
  | assign
  deriving Repr, BEq, Inhabited

namespace ProofShape

/-- 全ての形 -/
def all : List ProofShape := [.init, .ret, .arg, .assign]

/-- 関数の名前に入れる語 -/
def tag : ProofShape → String
  | .init => "init"
  | .ret => "return"
  | .arg => "arg"
  | .assign => "assign"

end ProofShape

/-- 証明の対象の関数の名前 -/
def proofName (k : ProofShape) (s d : IntTy) : String := s!"prove_{k.tag}_{s.name}_{d.name}"

/-- 証明の対象の関数と、それが使う宣言 -/
def proofDecls (k : ProofShape) (s d : IntTy) : List String :=
  let name := proofName k s d
  match k with
  | .init => [s!"{d.name} {name}({s.name} x) \{ {d.name} r = x; return r; }"]
  | .ret => [s!"{d.name} {name}({s.name} x) \{ return x; }"]
  | .arg =>
    [s!"{d.name} prove_takes_{d.name}({d.name} v) \{ return v; }",
      s!"{d.name} {name}({s.name} x) \{ return prove_takes_{d.name}(x); }"]
  | .assign => [s!"{d.name} {name}({s.name} x) \{ {d.name} r = 0; r = x; return r; }"]

/-- 反例の値で関数を呼び、意味論の定義の値と比べる検査 -/
def confirmCase (k : ProofShape) (s d : IntTy) (v : Int) : ExecCase :=
  let name := proofName k s d
  let x := Num.int s v
  { name
    decls := proofDecls k s d
    body := [s!"println(\"\{{name}({x.atom})}\");"]
    expect := [lineOfCells [cellOf (.int d) (convert x (.int d))] s!"{name}({v})"] }

/-- 全ての入力についての証明の対象（暗黙の変換1つだけの関数） -/
def proofCase (k : ProofShape) (s d : IntTy) : ProofCase :=
  let name := proofName k s d
  { name
    decls := proofDecls k s d
    -- 引数を変数に入れずに渡す
    call := s!"println(\"\{{name}((3))}\");"
    binders := [("x0", s!"BitVec {s.width}")]
    irArgs := ["x0"]
    val := s!"(Spec.Implicit.intBits {s.signed} {d.width} x0)"
    imports := ["CmVerify.Spec.Implicit"]
    confirm := fun assign => (counterNat assign "x0").map fun n => confirmCase k s d (wrap s (Int.ofNat n)) }

/-- 証明の対象の全て（型の違う整数の組56個と、`isize` か `usize` を含む15個 × 形4つ） -/
def proofs : List ProofCase :=
  ProofShape.all.flatMap fun k =>
    (IntTy.arith.flatMap fun s => (IntTy.arith.filter (· != s)).map fun d => proofCase k s d) ++
    sizedIntPairs.map fun (s, d) => proofCase k s d

#guard proofs.length == 284

end CmVerify.Items.Cm.Conv06
