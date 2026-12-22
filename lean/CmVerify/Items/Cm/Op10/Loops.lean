import CmVerify.Items.Cm.Op10.Constants

/-!
# CM-OP-10 の、`for` の更新式に書いた `++` と `--`

`for (T i = 初め; 条件; 更新式) { ... }` の更新式に `i++`、`++i`、`i--`、`--i` を書き、本体が見る値の並びを確かめる。

- `for_<前置か後置>_<向き>_<型>`: 初めの値と終わりの値を、実行時の値（配列から読んで実引数で渡した値）にする
- `forlit_<前置か後置>_<向き>_<型>`: 初めの値と終わりの値を、リテラルで書く

条件は、`++` では `i < 終わり`、`--` では `i > 終わり` にする。
範囲は、更新式があふれず、決まった回数で終わるものだけを使う（並びは `Spec.Step.forValues` で求める）。
範囲ごとに、並びの後に `end` を出力する（本体を1回も実行しない範囲も確かめる）。
-/

namespace CmVerify.Items.Cm.Op10

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Step (Dir Fix)

/-- 条件の演算子（`++` は `<`、`--` は `>`） -/
def condSymbol : Dir → String
  | .inc => "<"
  | .dec => ">"

/-- 1つの範囲（初めの値と終わりの値と、リテラルでの表記） -/
structure Range where
  start : Lit
  stop : Lit
  deriving Inhabited

/--
整数の型の範囲。

- 型の最大値の手前で終わる範囲と、最小値の手前で終わる範囲（最後の更新式が、最大値か最小値を作る）
- 型の幅の半分で桁上がりと桁借りが起きる範囲
- ゼロをまたぐ範囲（符号付きの型）と、ゼロで終わる範囲（符号なしの型）
- 条件が初めから偽の範囲（本体を実行しない）
-/
def intRanges (d : Dir) (t : IntTy) : List Range :=
  let h : Int := 2 ^ (t.width / 2)
  let pairs : List (Int × Int) :=
    match d with
    | .inc =>
      [(t.maxVal - 3, t.maxVal), (h - 2, h + 2), (5, 5), (7, 5)] ++
      (if t.signed then [(-2, 2), (t.minVal, t.minVal + 3)] else [(0, 3)])
    | .dec =>
      [(t.minVal + 3, t.minVal), (h + 1, h - 3), (5, 5), (5, 7), (t.maxVal, t.maxVal - 3)] ++
      (if t.signed then [(2, -2)] else [])
  pairs.map fun (a, b) => { start := intLitOf t a, stop := intLitOf t b }

/--
浮動小数の型の、ビット列で渡す範囲。
`big` は、これ以上の大きさでは整数が1つおきにしか表せない値である。

- `0.5` から `3.0` の手前まで、`3.5` から `1.0` の手前まで
- `big - 2` から `big` の手前まで、`big` から `big - 3` の手前まで（`big` を超える範囲は、`1.0` を足しても値が変わらず、終わらないので使わない）
- 最小の非正規化数から `2.0` の手前まで（`1.0` を足すと `1.0` になる）
- 条件が初めから偽の範囲
- 負の値を通る範囲と、`-0.0` から始まる範囲（負の値を入れない型では使わない）
-/
def floatRanges (d : Dir) (t : FTy) : List Range :=
  let q := fun (num : Int) (den : Nat) => floatLitOf t "" num den
  let big : Int := 2 ^ (t.fmt.fw + 1)
  let bits := fun (b : Nat) => ({ text := "", value := .flt t b } : Lit)
  let pairs : List (Lit × Lit) :=
    match d with
    | .inc =>
      [(q 1 2, q 3 1), (q (big - 2) 1, q big 1), (bits 1, q 2 1), (q 1 1, q 1 1)] ++
      (if t.nonNeg then [] else [(q (-3) 2, q 1 1), (bits (Spec.Float.signBit t.fmt true), q 2 1)])
    | .dec =>
      [(q 7 2, q 1 1), (q big 1, q (big - 3) 1), (q 1 1, q 1 1)] ++
      (if t.nonNeg then [] else [(q 3 2, q (-2) 1), (q 5 2, q 0 1)])
  pairs.map fun (a, b) => { start := a, stop := b }

/-- 浮動小数の型の、リテラルで書く範囲（表記は、変数の型で正確に表せる10進だけを使う） -/
def floatLitRanges (d : Dir) (t : FTy) : List Range :=
  let pairs : List (Lit × Lit) :=
    match d with
    | .inc =>
      [(floatLitOf t "0.5" 1 2, floatLitOf t "3.0" 3 1), (floatLitOf t "1.0" 1 1, floatLitOf t "1.0" 1 1)] ++
      (if t.nonNeg then [] else [(floatLitOf t "-1.5" (-3) 2, floatLitOf t "1.0" 1 1)])
    | .dec =>
      [(floatLitOf t "3.5" 7 2, floatLitOf t "1.0" 1 1), (floatLitOf t "1.0" 1 1, floatLitOf t "1.0" 1 1)] ++
      (if t.nonNeg then [] else [(floatLitOf t "1.5" 3 2, floatLitOf t "-2.0" (-2) 1)])
  pairs.map fun (a, b) => { start := a, stop := b }

/-- 実行時の値で確かめる範囲 -/
def rangesOf (d : Dir) (t : NumTy) : List Range :=
  match t with
  | .int it => intRanges d it
  | .flt ft => floatRanges d ft

/-- リテラルで確かめる範囲 -/
def litRangesOf (d : Dir) (t : NumTy) : List Range :=
  match t with
  | .int it => intRanges d it
  | .flt ft => floatLitRanges d ft

/-- 条件を調べる回数の上限（どの範囲も、本体を4回までしか実行しない） -/
def forFuel : Nat := 16

/-- 本体が見る値の並びを、意味論の定義で求める（決まらなければ `none`） -/
def forSeq (d : Dir) (start stop : Operand) : Option (List Operand) :=
  match start, stop with
  | .int t a, .int _ b =>
    let lim := BitVec.ofInt t.width b
    let cond := fun (i : BitVec t.width) => Spec.Int.cmp (if d == .inc then .lt else .gt) t.signed i lim
    (Step.forValues cond (Step.intStored d t.signed) forFuel (BitVec.ofInt t.width a)).map
      (·.map fun i => Operand.int t (Step.valueOf t.signed i))
  | .flt t a, .flt _ b =>
    let cond := fun (x : Nat) => if d == .inc then Spec.Float.lt t.fmt x b else Spec.Float.gt t.fmt x b
    (Step.forValues cond (Step.floatStored d t.fmt t.nonNeg) forFuel a).map (·.map (Operand.flt t))
  | _, _ => none

/-- 1つの範囲について期待する行（並びと、その後の `end`） -/
def rangeLines (f : Fix) (d : Dir) (r : Range) : List Line :=
  let what := s!"{r.start.value.describe} から {r.stop.value.describe} の手前まで、更新式は {Step.expr f d "i"}"
  match forSeq d r.start.value r.stop.value with
  | some vs =>
    vs.map (fun v => lineOf what { panic := false, unspec := false, val := v }) ++ [Line.exact "end" s!"{what}（終わり）"]
  | none => [Line.exact "（この範囲は、並びが決まらない）" what]

/-- 更新式に `++` か `--` を書いた `for` を1つだけ持つ関数の名前 -/
def forFn (f : Fix) (d : Dir) (t : NumTy) : String := s!"for_{f.name}_{d.name}_{t.name}_run"

/-- 更新式に `++` か `--` を書いた `for` を1つだけ持つ関数（初めの値と終わりの値を引数で受け、本体が見る値を出力する） -/
def forSource (f : Fix) (d : Dir) (t : NumTy) : String :=
  let st := t.storeTy
  match t with
  | .int _ =>
    s!"void {forFn f d t}({st} start, {st} stop) \{ for ({st} i = start; i {condSymbol d} stop; {Step.expr f d "i"}) \{ println(\"\{i}\"); } }"
  | .flt ft =>
    s!"void {forFn f d t}({st} start, {st} stop) \{ {ft.name} lim = {t.load "stop"}; for ({ft.name} x = {t.load "start"}; x {condSymbol d} lim; {Step.expr f d "x"}) \{ println(\"\{{t.shown "x"}}\"); } }"

/-- 初めの値と終わりの値を、配列から読んで実引数で渡す検査 -/
def forCase (f : Fix) (d : Dir) (t : NumTy) : ExecCase :=
  let rs := rangesOf d t
  let n := rs.length
  { name := s!"for_{f.name}_{d.name}_{t.name}"
    decls := t.helpers ++ [forSource f d t]
    body := [
      s!"{t.storeTy}[{n}] starts = [{", ".intercalate (rs.map (·.start.value.store))}];",
      s!"{t.storeTy}[{n}] stops = [{", ".intercalate (rs.map (·.stop.value.store))}];",
      s!"for (int k = 0; k < {n}; k++) \{",
      s!"    {forFn f d t}(starts[k], stops[k]);",
      "    println(\"end\");",
      "}" ]
    expect := rs.flatMap (rangeLines f d) }

/-- 初めの値と終わりの値を、リテラルで書く検査 -/
def forLitCase (f : Fix) (d : Dir) (t : NumTy) : ExecCase :=
  let rs := litRangesOf d t
  let stmts := rs.zipIdx.flatMap fun (r, k) =>
    let i := s!"i{k}"
    [ s!"for ({t.name} {i} = {r.start.text}; {i} {condSymbol d} {r.stop.text}; {Step.expr f d i}) \{",
      s!"    println(\"\{{t.shown i}}\");",
      "}",
      "println(\"end\");" ]
  { name := s!"forlit_{f.name}_{d.name}_{t.name}"
    decls := t.helpers
    body := stmts
    expect := rs.flatMap (rangeLines f d) }

/-- 型 `t` の、`for` の更新式の検査（前置と後置、2つの向き、実行時の値とリテラル） -/
def forCases (t : NumTy) : List ExecCase :=
  Fix.all.flatMap fun f => Dir.all.flatMap fun d => [forCase f d t, forLitCase f d t]

-- どの範囲も、並びが決まる（更新式があふれず、上限までに終わる）
#guard NumTy.ints.all fun t => Dir.all.all fun d => (rangesOf d t).all fun r => (forSeq d r.start.value r.stop.value).isSome
#guard NumTy.floats.all fun t => Dir.all.all fun d =>
  ((rangesOf d t) ++ (litRangesOf d t)).all fun r => (forSeq d r.start.value r.stop.value).isSome
-- 並びの例
#guard (forSeq .inc (.int .tiny 124) (.int .tiny 127)) == some [.int .tiny 124, .int .tiny 125, .int .tiny 126]
#guard (forSeq .dec (.int .utiny 3) (.int .utiny 0)) == some [.int .utiny 3, .int .utiny 2, .int .utiny 1]
#guard (forSeq .inc (.int .int 5) (.int .int 5)) == some []
#guard (forSeq .inc (.int .ulong 4294967294) (.int .ulong 4294967298)) ==
  some [.int .ulong 4294967294, .int .ulong 4294967295, .int .ulong 4294967296, .int .ulong 4294967297]
-- 最小の非正規化数に `1.0` を足すと `1.0` になり、次の `2.0` で終わる
#guard (forSeq .inc (.flt .double 1) (.flt .double 0x4000000000000000)) ==
  some [.flt .double 1, .flt .double 0x3FF0000000000000]
-- 型の最大値まで回る範囲は、最後の更新式があふれるので、並びが決まらない
#guard (forSeq .inc (.int .tiny 125) (.int .tiny 127)).isSome
#guard (Step.forValues (fun (i : BitVec 8) => Spec.Int.cmp .le true i 127#8) (Step.intStored .inc true) forFuel 125#8).isNone
-- 関数の形
#guard forSource .post .inc (.int .tiny) ==
  "void for_post_inc_tiny_run(tiny start, tiny stop) { for (tiny i = start; i < stop; i++) { println(\"{i}\"); } }"
#guard forSource .pre .dec (.flt .float) ==
  "void for_pre_dec_float_run(uint start, uint stop) { float lim = float_of_bits(stop); for (float x = float_of_bits(start); x > lim; --x) { println(\"{bits_of_float(x)}\"); } }"

end CmVerify.Items.Cm.Op10
