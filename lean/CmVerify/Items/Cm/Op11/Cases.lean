import CmVerify.Items.Cm.Op11.Shapes

/-!
# CM-OP-11 の、仮引数の値で式を計算する関数

関数の形（`CmVerify/Items/Cm/Op11/Shapes.lean`）を値の型に当てはめて、`&&`、`||`、三項演算子の式を仮引数の値で計算する関数を作る。

- `bool and_bool(bool a, bool b) { return a && b; }`
- `int select_int(bool c, int a, int b) { return c ? a : b; }`
- `bool and_range_int(int x, int lo, int hi) { return x > lo && x < hi; }`
- `int use_index_int(bool c, int a, int b) { int[2] xs = [a, b]; return xs[c ? 0 : 1]; }`

関数は、次の2つの方法で確かめる。

- 実行の照合: 値の配列をループで回して、仮引数の値の全ての組を実行時に計算する（`bool` の仮引数は、真と偽の両方）
- 全ての入力についての証明: 整数、`char`、`bool` の関数を対象にする

浮動小数のIRは証明の仕組みが扱えないので、浮動小数の型の関数は実行の照合だけで確かめる。
浮動小数の値は、ビット列を整数として受け渡す（三項演算子を持つ関数と、ビット列を読み替えて呼ぶ関数に分ける）。
-/

namespace CmVerify.Items.Cm.Op11

open CmVerify.Gen
open CmVerify.Spec

/-- 形を値の型に当てはめたもの -/
structure Inst where
  shape : Shape
  ty : ValTy
  deriving Inhabited

namespace Inst

/-- 関数の名前（`and_bool`、`select_int` の形） -/
def name (i : Inst) : String := s!"{i.shape.stem}_{i.ty.name}"

/-- 種類に当たる型 -/
def tyOf (i : Inst) (k : Kind) : ValTy := if k == .val then i.ty else .bool

/-- 戻り値の型 -/
def retTy (i : Inst) : ValTy := i.tyOf i.shape.ret

/-- 仮引数の型の並び -/
def paramTys (i : Inst) : List ValTy := i.shape.params.map fun (_, k) => i.tyOf k

/-- `bool` でない仮引数の数 -/
def valCount (i : Inst) : Nat := (i.paramTys.filter (!·.isBool)).length

/--
関数の定義。
浮動小数の型では、式を持つ関数（`_core`）と、ビット列を読み替えてそれを呼ぶ関数の2つになる。
-/
def sources (i : Inst) : List String :=
  let sh := i.shape
  let body := sh.body.getD s!"return {sh.src};"
  let params := fun (tyName : ValTy → String) =>
    ", ".intercalate (sh.params.map fun (n, k) => s!"{tyName (i.tyOf k)} {n}")
  match i.ty with
  | .flt _ =>
    let args := ", ".intercalate (sh.params.map fun (n, k) => (i.tyOf k).load n)
    [ s!"{i.retTy.name} {i.name}_core({params ValTy.name}) \{ {body} }",
      s!"{i.retTy.storeTy} {i.name}({params ValTy.storeTy}) \{ return {i.retTy.unload s!"{i.name}_core({args})"}; }" ]
  | _ => [s!"{i.retTy.name} {i.name}({params ValTy.name}) \{ {body} }"]

/-- 関数が使う宣言と、関数そのもの -/
def decls (i : Inst) : List String := i.ty.helpers ++ i.shape.extra ++ i.sources

/-- 引数の値から、戻り値を意味論の定義で求める -/
def result (i : Inst) (args : List V) : V :=
  i.shape.meaning.eval i.ty ((i.shape.params.map (·.1)).zip args)

/-- 実引数の式の並びから、関数を呼んで出力に使う式を作る -/
def callExpr (i : Inst) (args : List String) : String :=
  i.retTy.shown s!"{i.name}({", ".intercalate args})"

/-- 何の結果か -/
def describe (i : Inst) (args : List V) : String :=
  s!"{i.name}({", ".intercalate ((i.paramTys.zip args).map fun (t, v) => t.lit v)})"

/-- 期待する1行 -/
def line (i : Inst) (args : List V) : Line := lineOf i.retTy (i.describe args) (i.result args)

end Inst

-- 関数の形
#guard (Inst.mk (shapes.find? (·.stem == "and")).get! .bool).sources == ["bool and_bool(bool a, bool b) { return a && b; }"]
#guard (Inst.mk (shapes.find? (·.stem == "select")).get! (.int .int)).sources ==
  ["int select_int(bool c, int a, int b) { return c ? a : b; }"]
#guard (Inst.mk (shapes.find? (·.stem == "and_range")).get! (.int .int)).sources ==
  ["bool and_range_int(int x, int lo, int hi) { return x > lo && x < hi; }"]
#guard (Inst.mk (shapes.find? (·.stem == "select")).get! (.flt .double)).sources == [
  "double select_double_core(bool c, double a, double b) { return c ? a : b; }",
  "ulong select_double(bool c, ulong a, ulong b) { return bits_of_double(select_double_core(c, double_of_bits(a), double_of_bits(b))); }" ]
#guard (Inst.mk (shapes.find? (·.stem == "select")).get! (.int .char)).callExpr ["c0", "a0", "b0"] == "select_char(c0, a0, b0) as int"
#guard (Inst.mk (shapeOf "use_index") (.int .int)).decls ==
  ["int use_index_int(bool c, int a, int b) { int[2] xs = [a, b]; return xs[c ? 0 : 1]; }"]
#guard (Inst.mk (shapeOf "and_const_left") .bool).decls ==
  ["const bool K_T = true;", "const bool K_F = false;", "bool and_const_left_bool(bool x) { return K_T && x; }"]

/-- 2つの疑似乱数から、64ビットの値を作る -/
def wide (rs : List Nat) (j : Nat) : Nat := (rs.getD (2 * j) 0 * 2 ^ 32 + rs.getD (2 * j + 1) 0) % 2 ^ 64

/--
整数の型の、境界の値。

- 符号付きの型は、最小値、`-1`、`0`、`1`、最大値
- 符号なしの型は、`0`、`1`、最上位のビットをまたぐ2つの値、最大値
- 値の仮引数が4つ以上の関数では、3つに絞る
-/
def intPool (t : IntTy) (k : Nat) : List Int :=
  let half : Int := 2 ^ (t.width - 1)
  if k ≤ 3 then
    if t.signed then [t.minVal, -1, 0, 1, t.maxVal] else [0, 1, half - 1, half, t.maxVal]
  else
    if t.signed then [t.minVal, -1, t.maxVal] else [0, half, t.maxVal]

/--
浮動小数の型の、ビット列の候補。

- ゼロ、負のゼロ、`1.5`、`-2.5`、正と負の無限大、有限の最大の値、正の最小の値、NaN
- `ufloat` と `udouble` には、符号のビットが立った値を入れない
- 値の仮引数が3つ以上の関数では、4つに絞る
-/
def floatPool (f : FTy) (k : Nat) : List Nat :=
  if k ≤ 2 then
    if f.nonNeg then [0, f.onePointFive, f.twoPointFive, f.inf false, f.maxFinite, f.minPositive, f.nan]
    else [0, f.negZero, f.onePointFive, f.minusTwoPointFive, f.inf false, f.inf true, f.maxFinite, f.minPositive, f.nan]
  else
    if f.nonNeg then [0, f.onePointFive, f.inf false, f.nan] else [f.negZero, f.onePointFive, f.inf true, f.nan]

/-- `full` のときに足す、疑似乱数の値の数 -/
def extraCount (level : Level) (k : Nat) : Nat :=
  match level with
  | .quick => 0
  | .full => if k ≤ 2 then 7 else if k == 3 then 3 else 2

/-- `bool` でない仮引数に渡す値の候補（`salt` は、関数ごとに疑似乱数を変えるための数） -/
def poolOf (i : Inst) (level : Level) (seed salt : Nat) : List V :=
  let k := i.valCount
  let n := extraCount level k
  let rs := randoms (seed * 1000 + salt) (2 * n)
  let extra := (List.range n).map (wide rs)
  match i.ty with
  | .bool => []
  | .int t => dedup ((intPool t k ++ extra.map fun r => wrap t (Int.ofNat r)).map V.n)
  | .flt f =>
    let bound := if f.nonNeg then 2 ^ (f.width - 1) else 2 ^ f.width
    dedup ((floatPool f k ++ extra.map (· % bound)).map fun b => V.n (Int.ofNat b))

/-- 仮引数ごとの値の候補から、全ての組を作る（先頭の仮引数が、いちばん外側のループになる） -/
def product : List (List V) → List (List V)
  | [] => [[]]
  | xs :: rest => xs.flatMap fun x => (product rest).map (x :: ·)

/-- 字下げ -/
def indent (depth : Nat) : String := String.ofList (List.replicate (4 * depth) ' ')

/--
値の配列をループで回して、仮引数の値の全ての組を実行時に計算する検査。
`bool` の仮引数は真と偽の両方を、他の仮引数は `pool` の全ての値を渡す。
-/
def loopCase (i : Inst) (pool : List V) : ExecCase :=
  let flags := i.paramTys.map (·.isBool)
  let cands := flags.map fun isB => if isB then [V.b true, V.b false] else pool
  let arrays :=
    (if flags.any id then ["bool[2] cs = [true, false];"] else []) ++
    (if flags.any (!·) then [s!"{i.ty.storeTy}[{pool.length}] vs = [{", ".intercalate (pool.map i.ty.lit)}];"] else [])
  let n := flags.length
  let opens := flags.zipIdx.map fun (isB, j) =>
    s!"{indent j}for (int i{j} = 0; i{j} < {if isB then 2 else pool.length}; i{j}++) \{"
  let args := flags.zipIdx.map fun (isB, j) => if isB then s!"cs[i{j}]" else s!"vs[i{j}]"
  let closes := (List.range n).reverse.map fun j => s!"{indent j}}"
  { name := i.name, decls := i.decls
    body := arrays ++ opens ++ [s!"{indent n}println(\"\{{i.callExpr args}}\");"] ++ closes
    expect := (product cands).map i.line }

/-- 引数の組を変数に入れて、1回ずつ呼ぶ検査（証明の反例を、実行で確かめるときに使う） -/
def callCase (name : String) (i : Inst) (rows : List (List V)) : ExecCase :=
  let stmts := rows.zipIdx.flatMap fun (row, r) =>
    let vars := i.shape.params.map fun (n, _) => s!"{n}{r}"
    ((i.paramTys.zip row).zip vars).map (fun ((t, v), var) => s!"{t.storeTy} {var} = {t.lit v};") ++
    [s!"println(\"\{{i.callExpr vars}}\");"]
  { name, decls := i.decls, body := stmts, expect := rows.map i.line }

/-- 反例の割り当てから、`j` 番目の仮引数の値を読む（割り当てに無い変数は、偽か `0` とする） -/
def counterArg (t : ValTy) (assign : List (String × String)) (j : Nat) : V :=
  match t with
  | .int it => .n (wrap it (Int.ofNat ((counterNat assign s!"x{j}").getD 0)))
  | _ => .b (assign.lookup s!"b{j}" == some "true")

-- 反例の値は、型の範囲に収めて読む
#guard counterArg (.int .tiny) [("x1", "128#8")] 1 == .n (-128)
#guard counterArg (.int .ulong) [("x0", "18446744073709551615#64")] 0 == .n 18446744073709551615
#guard counterArg (.int .char) [("x2", "0xff#8")] 2 == .n 255
#guard counterArg .bool [("b0", "true"), ("b1", "false")] 0 == .b true
#guard counterArg .bool [("b0", "true"), ("b1", "false")] 1 == .b false
#guard counterArg .bool [("b0", "true")] 3 == .b false

/--
全ての入力についての証明の対象。
`bool` の仮引数は `Bool` で量化して `i8` の `0` か `1` で渡し、整数の仮引数は型の幅の `BitVec` で量化する。
-/
def proofCase (i : Inst) : ProofCase :=
  let ps := i.shape.params.zip i.paramTys |>.zipIdx
  let binder := fun (t : ValTy) (j : Nat) => if t.isBool then s!"b{j}" else s!"x{j}"
  let term := i.shape.meaning.lean i.ty (ps.map fun (((n, _), t), j) => (n, binder t j))
  { name := i.name
    decls := i.decls
    -- 引数を変数に入れずに渡す
    call := s!"println(\"\{{i.callExpr (ps.map fun ((_, t), _) => s!"({t.lit (if t.isBool then .b true else .n 3)})")}}\");"
    binders := ps.map fun ((_, t), j) => (binder t j, if t.isBool then "Bool" else s!"BitVec {t.width}")
    irArgs := ps.map fun ((_, t), j) => if t.isBool then s!"(Spec.Int.ofBool 8 b{j})" else s!"x{j}"
    val := if i.retTy.isBool then s!"(Spec.Int.ofBool 8 {term})" else term
    imports := ["CmVerify.Spec.Logic"]
    confirm := fun assign => some (callCase i.name i [ps.map fun ((_, t), j) => counterArg t assign j]) }

/-- 形の並びを、値の型に当てはめる -/
def instsOf (shs : List Shape) (keep : ValTy → Bool := fun _ => true) : List Inst :=
  shs.flatMap fun sh => (sh.tys.filter keep).map fun ty => ({ shape := sh, ty } : Inst)

/-- 証明の対象にする型（浮動小数の型は、IRを読む部分が扱えないので除く） -/
def proofTysOf (sh : Shape) : List ValTy :=
  if sh.proved then (sh.proofTys.getD sh.tys).filter (!·.isFloat) else []

/-- 証明の対象の全て -/
def proofs : List ProofCase :=
  shapes.flatMap fun sh => (proofTysOf sh).map fun ty => proofCase { shape := sh, ty }

/-- 関数ごとに疑似乱数を変えるための数（関数の名前から作る） -/
def saltOf (name : String) : Nat := name.toList.foldl (fun acc ch => (acc * 31 + ch.toNat) % 100003) 7

/-- 形の並びの、実行時の値の検査 -/
def loopCases (shs : List Shape) (keep : ValTy → Bool) (level : Level) (seed : Nat) : List ExecCase :=
  (instsOf shs keep).map fun i => loopCase i (poolOf i level seed (saltOf i.name))

-- 定理に書く式は、意味論の定義の名前と引数の並びに合わせる
#guard (proofCase ⟨(shapes.find? (·.stem == "and")).get!, .bool⟩).val == "(Spec.Int.ofBool 8 (Spec.Logic.land b0 b1))"
#guard (proofCase ⟨(shapes.find? (·.stem == "select")).get!, .int .int⟩).val == "(Spec.Logic.cond b0 x1 x2)"
#guard (proofCase ⟨(shapes.find? (·.stem == "select")).get!, .bool⟩).val == "(Spec.Int.ofBool 8 (Spec.Logic.cond b0 b1 b2))"
#guard (proofCase ⟨(shapes.find? (·.stem == "and_range")).get!, .int .uint⟩).val ==
  "(Spec.Int.ofBool 8 (Spec.Logic.land (Spec.Int.cmp .gt false x0 x1) (Spec.Int.cmp .lt false x0 x2)))"
#guard (proofCase ⟨(shapes.find? (·.stem == "select")).get!, .int .char⟩).call == "println(\"{select_char((true), (3 as char), (3 as char)) as int}\");"
#guard (proofCase ⟨(shapes.find? (·.stem == "select")).get!, .int .char⟩).irArgs == ["(Spec.Int.ofBool 8 b0)", "x1", "x2"]
-- 実行時の値の検査は、仮引数の値の全ての組を回す
#guard (loopCase ⟨(shapes.find? (·.stem == "and")).get!, .bool⟩ []).expect.map (·.text) == ["true", "false", "false", "false"]
#guard (loopCase ⟨(shapes.find? (·.stem == "select")).get!, .int .int⟩ [.n 7, .n 8]).expect.map (·.text) ==
  ["7", "7", "8", "8", "7", "8", "7", "8"]

end CmVerify.Items.Cm.Op11
