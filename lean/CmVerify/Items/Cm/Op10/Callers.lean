import CmVerify.Items.Cm.Op10.Cases

/-!
# CM-OP-10 の、関数の呼び出しをまたぐ対象

`docs/tutorials/ja/basics/functions.md` が `++` を使って示している3つの例を、型と演算の向きを変えて確かめる。

- `caller_param_<前置か後置>_<向き>_<型>`: 仮引数への演算は、呼び出し元の変数を変えない（「値渡し」の `n++;` は「コピーを変更（元の値には影響なし）」）
- `caller_ptr_<前置か後置>_<向き>_<型>`: ポインタの仮引数を通した演算は、呼び出し元の変数を変える（「ポインタ渡し」の `(*n)++;` は「ポインタの参照先を変更」）
- `caller_self_<前置か後置>_<向き>_<型>`: メソッドの中の `self.value++;` は、呼び出し元の構造体のフィールドを変える（「メソッド呼び出し」）

対象は整数の型だけにする（浮動小数の型は、仮引数とポインタ越しの形を `CmVerify/Items/Cm/Op10/Places.lean` で確かめる）。
-/

namespace CmVerify.Items.Cm.Op10

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Step (Dir Fix)

/-- 仮引数への演算が、呼び出し元の変数を変えないことを確かめる検査 -/
def callerParamCase (f : Fix) (d : Dir) (t : IntTy) : ExecCase :=
  let fn := s!"bump_param_{f.name}_{d.name}_{t.name}"
  { name := s!"caller_param_{f.name}_{d.name}_{t.name}"
    decls := [s!"void {fn}({t.name} n) \{ {Step.expr f d "n"}; }"]
    body := [s!"{t.name} x = 10;", s!"{fn}(x);", "println(\"{x}\");"]
    expect := [Line.exact "10" s!"仮引数への {Step.expr f d "n"} の後の、呼び出し元の {t.name} の変数（初めの値は 10）"] }

/-- ポインタの仮引数を通した演算が、式の値を返し、呼び出し元の変数を変えることを確かめる検査 -/
def callerPtrCase (f : Fix) (d : Dir) (t : IntTy) : ExecCase :=
  let fn := s!"bump_ptr_{f.name}_{d.name}_{t.name}"
  let ty := t.name
  let r := resultVar f
  let xs := placeValues (.int t)
  let n := xs.length
  let e := Step.expr f d "(*n)"
  { name := s!"caller_ptr_{f.name}_{d.name}_{t.name}"
    decls := [s!"{ty} {fn}({ty}* n) \{ {ty} {r} = {e}; return {r}; }"]
    body := [
      s!"{ty}[{n}] xs = [{", ".intercalate (xs.map (·.store))}];",
      s!"for (int i = 0; i < {n}; i++) \{",
      s!"    {ty} x = xs[i];",
      s!"    {ty} y = {fn}(&x);",
      "    println(\"{y}\");",
      "    println(\"{x}\");",
      "}" ]
    expect := xs.flatMap fun x => [
      lineOf s!"{ty} の {x.describe} を指すポインタの仮引数への {e} の式の値" (valued f d x),
      lineOf s!"{ty} の {x.describe} を指すポインタの仮引数への {e} の後の、呼び出し元の変数" (stored d x) ] }

/-- メソッドの中の `self` のフィールドへの演算が、呼び出し元の構造体を変えることを確かめる検査（2回呼ぶ） -/
def callerSelfCase (f : Fix) (d : Dir) (t : IntTy) (start : Int) : ExecCase :=
  let st := s!"StepCounter_{f.name}_{d.name}_{t.name}"
  let e := Step.expr f d "self.value"
  let once := stored d (.int t start)
  let twice := stored d once.val
  { name := s!"caller_self_{f.name}_{d.name}_{t.name}"
    decls := [s!"struct {st} \{ {t.name} value; }", s!"impl {st} \{ void step() \{ {e}; } }"]
    body := [s!"{st} c = {st} \{ value: {start} };", "c.step();", "c.step();", "println(\"{c.value}\");"]
    expect := [
      lineOf s!"{t.name} のフィールド（初めの値は {start}）へ、メソッドの中の {e} を2回行った後の値"
        { twice with unspec := once.unspec || twice.unspec } ] }

/--
呼び出しをまたぐ対象の検査の全て。

- 仮引数は、前置と後置、2つの向きを、型を変えて4個
- ポインタの仮引数は、整数の型10種を、前置と後置、2つの向きを順に変えて10個
- `self` のフィールドは、型の幅の半分で桁上がりと桁借りが起きる値を含めて4個
-/
def callerCases : List ExecCase :=
  let forms : List (Fix × Dir) := [(.post, .inc), (.pre, .dec), (.post, .dec), (.pre, .inc)]
  let form := fun (i : Nat) => (forms.drop (i % forms.length)).headD (.post, .inc)
  [ callerParamCase .post .inc .int, callerParamCase .pre .dec .tiny,
    callerParamCase .post .dec .ulong, callerParamCase .pre .inc .short ] ++
  (NumTy.intTypes.zipIdx.map fun (t, i) => callerPtrCase (form i).1 (form i).2 t) ++
  [ callerSelfCase .post .inc .int 10, callerSelfCase .pre .dec .long 4294967297,
    callerSelfCase .pre .inc .utiny 15, callerSelfCase .post .dec .ushort 256 ]

-- 関数の形
#guard (callerParamCase .post .inc .int).decls == ["void bump_param_post_inc_int(int n) { n++; }"]
#guard (callerPtrCase .pre .dec .tiny).decls ==
  ["tiny bump_ptr_pre_dec_tiny(tiny* n) { tiny now = --(*n); return now; }"]
#guard (callerSelfCase .post .inc .int 10).decls ==
  ["struct StepCounter_post_inc_int { int value; }", "impl StepCounter_post_inc_int { void step() { self.value++; } }"]
-- チュートリアルの例（`value` が `0` の構造体でメソッドを1回呼ぶと `1`）と同じ規則で、2回呼ぶと `2` 進む
#guard ((callerSelfCase .post .inc .int 10).expect.map (·.text)) == ["12"]
#guard ((callerSelfCase .pre .dec .long 4294967297).expect.map (·.text)) == ["4294967295"]
#guard callerCases.length == 18

end CmVerify.Items.Cm.Op10
