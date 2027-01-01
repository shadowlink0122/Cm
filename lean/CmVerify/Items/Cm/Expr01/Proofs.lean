import CmVerify.Gen.Constant.Term
import CmVerify.Items.Cm.Expr01.Random

/-!
# CM-EXPR-01 の、全ての入力についての証明

括弧なしで書いた式を返す関数が、文書の優先順位で読んだ木と同じ値を返すことを、全ての引数の値で証明する。

- `prove_` の後が `pair_`、`front_`、`back_`、`stack_`、`cast_`、`if_` の関数: 2つの演算子を並べた式（乗算を含む式は、証明に時間がかかるので、`int` の代わりに `tiny` の変数で書く）
- `prove_mixed_`: 疑似乱数で作った、いくつもの演算と型が混ざった式（乗算、除算、剰余は使わない）

定理に書く値は、`CmVerify/Gen/Constant/Term.lean` が、演算ごとの定義を組み合わせて作る。
除算と剰余を、`&&`、`||`、三項演算子の中に書いた式は、証明の対象にしない（実行の照合で確かめる）。
-/

namespace CmVerify.Items.Cm.Expr01

open CmVerify.Gen
open CmVerify.Gen.Constant (termOf storeTerm orAll hasWideMul mulLimit counterLeaf printOf lineOf litLeaf)
open CmVerify.Spec
open CmVerify.Spec.Constant
open CmVerify.Spec.Precedence

/-- 変数の目印にする値（リテラルの値と重ならない） -/
def markBase : Int := 1000000

/-- 木の中の変数を、目印の値に置き換える（`bool` の変数は、目印の整数を `bool` に変換した式にする） -/
def marked (kinds : List Kind) : Expr → Expr
  | .ref s =>
    match varNames.findIdx? (· == s) with
    | some j =>
      match (kinds.getD j int).ty with
      | .int t => .num t (markBase + j)
      | _ => .cast .bool (.num .utiny (markBase + j))
    | none => .ref s
  | .un o a => .un o (marked kinds a)
  | .lnot a => .lnot (marked kinds a)
  | .bin o a b => .bin o (marked kinds a) (marked kinds b)
  | .cmp o a b => .cmp o (marked kinds a) (marked kinds b)
  | .land a b => .land (marked kinds a) (marked kinds b)
  | .lor a b => .lor (marked kinds a) (marked kinds b)
  | .cond c x y => .cond (marked kinds c) (marked kinds x) (marked kinds y)
  | .cast t a => .cast t (marked kinds a)
  | e => e

/-- 定理での葉の書き方（整数の変数は `x<番号>`、`bool` の変数は `@b<番号>@`、リテラルはビット列） -/
def markText (kinds : List Kind) : Expr → Option String
  | .num t v =>
    if v ≥ markBase then
      let j := (v - markBase).toNat
      some (if (kinds.getD j int).ty == .bool then s!"@b{j}@" else s!"x{j}")
    else some s!"({bitsOf t.width v}#{t.width})"
  | .bool b => some (toString b)
  | _ => none

/-- 目印の整数を `bool` に変換した式を、`bool` の変数に戻す -/
def unmark (kinds : List Kind) (s : String) : String :=
  (List.range kinds.length).foldl (fun s j => s.replace s!"(Spec.Int.toBool @b{j}@)" s!"b{j}") s

/-- 反例の値で関数を1回呼ぶ検査 -/
def confirmForm (f : Form) (ret : Ty) (assign : List (String × String)) : Option ExecCase :=
  let args := f.kinds.zipIdx.map fun (k, j) => counterLeaf assign (match k.ty with | .int t => .num t 0 | _ => .bool false) j
  let call := s!"{f.name}({", ".intercalate (args.map litLeaf)})"
  let body := [s!"{ret.name} r = {call};", printOf ret "r"]
  match Form.valueOf f.tree args with
  | .invalid => none
  | .panic => some { name := f.name, decls := [f.fn ret], body, expect := [Line.exact divZeroMsg call], ending := .stop 1 }
  | o => some { name := f.name, decls := [f.fn ret], body, expect := [lineOf ret call o] }

/-- 1つの式の証明（値を定理に書けない式と、幅の広い乗算を含む式は、無い） -/
def proofOf (f : Form) : Option ProofCase := do
  let ret ← f.ty
  let tree := marked f.kinds (← f.tree)
  if hasWideMul mulLimit tree then none
  let t ← (termOf (markText f.kinds) tree).bind (storeTerm ret)
  let clean := unmark f.kinds
  some {
    name := f.name, decls := [f.fn ret]
    call := printOf ret s!"{f.name}({", ".intercalate (f.kinds.zipIdx.map fun (k, j) => if k.ty == .bool then "true" else s!"({3 + j} as {k.ty.name})")})"
    binders := f.kinds.zipIdx.map fun (k, j) => match k.ty with | .int t => (s!"x{j}", s!"BitVec {t.width}") | _ => (s!"b{j}", "Bool")
    irArgs := f.kinds.zipIdx.map fun (k, j) => if k.ty == .bool then s!"(Spec.Int.ofBool 8 b{j})" else s!"x{j}"
    panic := orAll (t.panics.map clean), unspec := orAll (t.unspecs.map clean)
    val := if ret == .bool then s!"(Spec.Int.ofBool 8 {clean t.val})" else clean t.val
    imports := ["CmVerify.Spec.Mixed", "CmVerify.Spec.Logic"]
    confirm := confirmForm f ret }

/-- `tiny` の変数（乗算を含む式の証明に使う） -/
def tiny : Kind := { ty := .int .tiny, letter := "t", pool := [7, 2, 3, 12, -5].map (.num .tiny) }

/-- 乗算を含む式は、`int` の変数を `tiny` に替える（`short` でも、除算やシフトと組み合わせると証明が終わらない） -/
def narrowed (f : Form) : Form :=
  match f.tree with
  | some e => if hasWideMul mulLimit (marked f.kinds e) then { f with kinds := f.kinds.map fun k => if k == int then tiny else k } else f
  | none => f

/-- 証明で使う、疑似乱数で作った式の数 -/
def mixedProofs : Nat := 40

def mixedForms : List Form := (List.range mixedProofs).map fun n =>
  let name := s!"prove_mixed_{n}"
  (randomForm name [.add, .sub, .band, .bor, .bxor, .shl, .shr] (3 + n % 2) (4999 + n)).getD (plainForm name)

/-- 2つの演算子を並べた式の、証明の対象 -/
def pairedForms : List Form := allStems.flatMap fun (stem, fs) => fs.map fun f =>
  let g := narrowed f
  { g with name := s!"prove_{stem}_{lettersOf g.kinds}" }

def proofs : List ProofCase := (pairedForms ++ mixedForms).filterMap proofOf

-- 定理の値は、文書の優先順位で読んだ木から作る（乗算を含む式は、`tiny` の変数で書く）
#guard (proofs.find? (·.name == "prove_pair_add_mul_ttt")).map (fun c => (c.decls, c.val)) ==
  some (["tiny prove_pair_add_mul_ttt(tiny a, tiny b, tiny c) { return a + b * c; }"],
    "(Spec.Int.binop .add true x0 (Spec.Int.binop .mul true x1 x2).val).val")
-- `bool` の変数は、定理では `Bool` の変数になる
#guard (proofs.find? (·.name == "prove_pair_lt_land_iib")).map (fun c => (c.binders, c.irArgs, c.val)) ==
  some ([("x0", "BitVec 32"), ("x1", "BitVec 32"), ("b2", "Bool")], ["x0", "x1", "(Spec.Int.ofBool 8 b2)"],
    "(Spec.Int.ofBool 8 (Spec.Logic.land (Spec.Int.cmp .lt true x0 x1) b2))")
-- 定理に、目印は残らない
#guard proofs.all fun c => ([c.val, c.panic, c.unspec] : List String).all fun s => (s.splitOn "@").length == 1 && (s.splitOn "10000").length == 1
-- 証明の対象にしない式は、三項演算子の枝に、除算か剰余か、32ビット以上の乗算を書いた式だけである
#guard ((pairedForms ++ mixedForms).filter fun f => f.ty.isSome && (proofOf f).isNone).map (·.name) ==
  ["prove_cast_back_mul_long_gg", "prove_cast_back_mul_long_gb", "prove_cast_back_mul_utiny_gg", "prove_cast_back_mul_utiny_gb",
   "prove_if_back_div_biii", "prove_if_back_mod_biii"]

end CmVerify.Items.Cm.Expr01
