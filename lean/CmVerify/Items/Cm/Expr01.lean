import CmVerify.Items.Cm.Expr01.Proofs
import CmVerify.Items.Cm.Expr01.Shapes

/-!
# CM-EXPR-01 括弧なしで書いた式が、文書の優先順位のとおりに計算される

意味論の定義は `CmVerify/Spec/Precedence.lean`（字句の並びから木を読む規則）と `CmVerify/Spec/Constant.lean`（木の値）にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-expr-01.md` にある。

| 検査の名前 | 式 | ファイル |
|---|---|---|
| `pair_`、`front_`、`back_`、`stack_`、`cast_`、`if_` | 2つの演算子を並べた式 | `Pairs.lean` |
| `reject_` | 文書の優先順位で読むと、型の合わない式 | `Pairs.lean` |
| `near_`、`first_`、`set_`、`write_`、`plus_` | 後置の式、三項演算子の真の枝、代入、増減、`is`、単項の `+` | `Shapes.lean` |
| `random_` | 疑似乱数で作った、いくつもの演算と型が混ざった式 | `Random.lean` |
| `prove_` | 上の式のうち、全ての入力について証明するもの | `Proofs.lean` |
| `undecided_` | 受理するかどうかを、文書が決めていない式 | このファイル |
-/

namespace CmVerify.Items.Cm.Expr01

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Constant
open CmVerify.Spec.Precedence

/--
`as` の型の直後に `*` を書いた式と、`typedef` の名前の直後に `&` と `<` を書いた式。
今の実装は、その記号を型の続きとして読んで構文エラーにする（`docs/bnf/common/limits.md`）。
受理するなら、`as` が先に結び付いた値になる。
-/
def undecidedCases : List ExecCase :=
  [ ("mul", "a as long * b", "21"), ("name_mul", "a as Wide * b", "21"), ("name_and", "a as Wide & b", "3"), ("name_lt", "a as Wide < b", "false") ].map fun (n, src, want) =>
    { name := s!"undecided_cast_{n}", decls := ["typedef Wide = long;"], body := ["int a = 7;", "int b = 3;", s!"auto r = {src};", "println(\"{r}\");"]
      expect := [.exact want s!"`{src}`"], ending := .rejectOr ["syntax error: "] }

/-- `n` 個ずつのまとまりにする -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun k => { name := s!"{name}-{k + 1}", cases := (cs.drop (k * n)).take n }

def batches (level : Level) (seed : Nat) : List Batch :=
  let (right, wrong) := pairAllCases.partition (·.ending == .normal)
  grouped "pair" 100 right ++ [{ name := "pair-refused", cases := wrong }] ++
  grouped "near" 9 nearCases ++ [{ name := "set", cases := setCases }, { name := "write", cases := writtenCases }] ++
  lonelyCases.map (fun c => { name := s!"single-{c.name}", cases := [c] }) ++
  grouped "random" 60 (randomCases level seed) ++ [{ name := "undecided", cases := undecidedCases }]

def item : Item :=
  { id := "CM-EXPR-01"
    minCases := 1353
    proof := proofs
    exec := batches }

-- 最低の組み合わせの数は、`quick` の検査の数（証明と実行の合計）と同じである
#guard proofs.length + ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == item.minCases
-- 検査の名前は重ならない
#guard
  let names := proofs.map (·.name) ++ (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length
-- 文書の優先順位と違う読み方をしても値が変わらない組は、結合則が成り立つ演算の組だけである
#guard (pairStems.flatMap fun (_, fs) => (fs.filter fun f => f.ty.isSome && f.otherTyped && !f.distinct).map (·.name)) ==
  ["pair_mul_mul_iii", "pair_mul_shl_iii", "pair_add_add_iii", "pair_add_sub_iii", "pair_and_and_iii", "pair_xor_xor_iii", "pair_or_or_iii",
   "pair_eq_eq_bbb", "pair_eq_ne_bbb", "pair_ne_eq_bbb", "pair_ne_ne_bbb", "pair_land_land_bbb", "pair_lor_lor_bbb"]
-- 二項演算子の全ての組に、値の検査か、拒否の検査がある
#guard
  let names := pairAllCases.map (·.name)
  pairStems.length == 18 * 18 && pairStems.all fun (stem, _) => names.any fun n => n == stem || n.startsWith s!"reject_{stem}_"

end CmVerify.Items.Cm.Expr01
