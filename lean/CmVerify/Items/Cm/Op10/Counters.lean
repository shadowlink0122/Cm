import CmVerify.Items.Cm.Op10.Cases

/-!
# CM-OP-10 の、他の関数が値を入れたグローバル変数を対象にする検査

カウンタのように使うグローバル変数を対象にする。
値を入れる関数、演算を行う関数、値を読む関数を分け、演算を行う関数の中では、対象への書き込みが `++` か `--` だけになるようにする。

- `counter_<前置か後置>_<向き>_<型>`: 文として書いた演算の後の、変数の値
- `counter_<前置か後置>_<向き>_value_<型>`: 式として使った演算の、式の値と、その後の変数の値

`CmVerify/Items/Cm/Op10/Places.lean` のグローバル変数の形は、同じ関数の中で値を入れてから演算する。
この検査は、演算の前の値が、関数の外で入れられた値である場合を確かめる。
対象は整数の型だけにする。
-/

namespace CmVerify.Items.Cm.Op10

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Step (Dir Fix)

/-- 対象のグローバル変数の名前 -/
def counterName (f : Fix) (d : Dir) (t : IntTy) : String := s!"gc_{f.name}_{d.name}_{t.name}"

/-- グローバル変数と、値を入れる関数、演算を文として行う関数、演算を式として使う関数、値を読む関数 -/
def counterDecls (f : Fix) (d : Dir) (t : IntTy) : List String :=
  let g := counterName f d t
  let ty := t.name
  let e := Step.expr f d g
  let r := resultVar f
  [ s!"{ty} {g} = 0;",
    s!"void {g}_set({ty} a) \{ {g} = a; }",
    s!"void {g}_step() \{ {e}; }",
    s!"{ty} {g}_take() \{ {ty} {r} = {e}; return {r}; }",
    s!"{ty} {g}_read() \{ return {g}; }" ]

/-- 文として書いた演算の後の、グローバル変数の値を確かめる検査 -/
def counterStmtCase (f : Fix) (d : Dir) (t : IntTy) : ExecCase :=
  let g := counterName f d t
  let xs := placeValues (.int t)
  let n := xs.length
  let e := Step.expr f d g
  { name := s!"counter_{f.name}_{d.name}_{t.name}"
    decls := counterDecls f d t
    body := [
      s!"{t.name}[{n}] xs = [{", ".intercalate (xs.map (·.store))}];",
      s!"for (int i = 0; i < {n}; i++) \{",
      s!"    {g}_set(xs[i]);",
      s!"    {g}_step();",
      s!"    println(\"\{{g}_read()}\");",
      "}" ]
    expect := xs.map fun x => lineOf s!"{t.name} のグローバル変数（値は {x.describe}）への {e}; の後の値" (stored d x) }

/-- 式として使った演算の、式の値と、その後のグローバル変数の値を確かめる検査 -/
def counterValueCase (f : Fix) (d : Dir) (t : IntTy) : ExecCase :=
  let g := counterName f d t
  let xs := placeValues (.int t)
  let n := xs.length
  let e := Step.expr f d g
  { name := s!"counter_{f.name}_{d.name}_value_{t.name}"
    decls := counterDecls f d t
    body := [
      s!"{t.name}[{n}] xs = [{", ".intercalate (xs.map (·.store))}];",
      s!"for (int i = 0; i < {n}; i++) \{",
      s!"    {g}_set(xs[i]);",
      s!"    println(\"\{{g}_take()}\");",
      s!"    println(\"\{{g}_read()}\");",
      "}" ]
    expect := xs.flatMap fun x => [
      lineOf s!"{t.name} のグローバル変数（値は {x.describe}）への {e} の式の値" (valued f d x),
      lineOf s!"{t.name} のグローバル変数（値は {x.describe}）への {e} の後の値" (stored d x) ] }

/-- 検査の全て（整数の型10種 × 前置と後置 × 2つの向き × 文と式） -/
def counterCases : List ExecCase :=
  NumTy.intTypes.flatMap fun t =>
    Fix.all.flatMap fun f => Dir.all.flatMap fun d => [counterStmtCase f d t, counterValueCase f d t]

-- 関数の形（演算を行う関数の中では、対象への書き込みが演算だけになる）
#guard counterDecls .post .inc .int == [
  "int gc_post_inc_int = 0;",
  "void gc_post_inc_int_set(int a) { gc_post_inc_int = a; }",
  "void gc_post_inc_int_step() { gc_post_inc_int++; }",
  "int gc_post_inc_int_take() { int old = gc_post_inc_int++; return old; }",
  "int gc_post_inc_int_read() { return gc_post_inc_int; }" ]
#guard counterCases.length == 80

end CmVerify.Items.Cm.Op10
