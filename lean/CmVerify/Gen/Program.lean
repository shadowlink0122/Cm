import CmVerify.Gen.Case
import CmVerify.Gen.Basic
import CmVerify.Item

/-!
# 演算の表から、検証項目の検査を作る

- 値は境界の値（`0`、`1`、`-1`、最大値、最小値、型の幅など）と、種から作る疑似乱数の値を使う
- 演算ごとに1つの検査を作り、引数の組ごとに1行ずつ結果を出す
- 実行時エラーで止まる検査（ゼロ除算）は、別の検査にして単独のプログラムで動かす
- 全ての入力についての証明の対象も、同じ演算の表から作る
-/

namespace CmVerify.Gen

open CmVerify.Spec

/-- 型の値の候補 -/
def values (t : VTy) (level : Level) (seed : Nat) : List Val :=
  match t with
  | .bool => [Val.mk' .bool 0, Val.mk' .bool 1]
  | .int it =>
    let w : Int := it.width
    let quick : List Int := [0, 1, 2, -1, 7, -7, w, it.maxVal, it.minVal]
    let more : List Int :=
      [3, w - 1, w + 1, 2 * w, -w, it.maxVal - 1, it.minVal + 1, 100, -100,
        2 ^ (it.width / 2), -(2 ^ (it.width / 2)),
        -- 0x55... と 0xAA... の並び
        (2 ^ it.width - 1) / 3, 2 * ((2 ^ it.width - 1) / 3)]
    let rnd : List Int := (randoms (seed * 31 + it.width) 6).map Int.ofNat
    let all := match level with
      | .quick => quick
      | .full => quick ++ more ++ rnd
    dedup (all.map (Val.mk' t))

/-- 期待する結果 -/
inductive Expect where
  /-- この表記で出力する -/
  | val (s : String)
  /-- 値を規定しない（この型の値であればよい） -/
  | unspec (t : VTy)
  /-- 実行時エラーで止まる -/
  | panic
  deriving Repr, BEq, Inhabited

/-- 期待値を求める -/
def expectOf (op : Op) (args : List Val) : Expect :=
  let r := op.eval args
  if r.panic then .panic else if r.unspec then .unspec op.ret else .val r.val.format

/-- 規定しない値として受け付けるか（その型の値の表記であればよい） -/
def acceptsUnspec (t : VTy) (s : String) : Bool :=
  match t with
  | .bool => s == "true" || s == "false"
  | .int it =>
    match s.toInt? with
    | some v => it.minVal ≤ v && v ≤ it.maxVal
    | none => false

/-- 引数の組の全て -/
def argTuples (op : Op) (level : Level) (seed : Nat) : List (List Val) :=
  match op.params with
  | [a] => (values a level seed).map fun x => [x]
  | [a, b] => (values a level seed).flatMap fun x => (values b level seed).map fun y => [x, y]
  | _ => []

/-- 変数の名前 -/
def varName (x : Val) (i : Nat) : String := s!"{x.ty.name}_{i}"

/-- 結果の出し方（`char` は数として出す） -/
def callExpr (op : Op) (vars : List String) : String :=
  let call := s!"{op.fname}({", ".intercalate vars})"
  match op.ret with
  | .int .char => s!"{call} as int"
  | _ => call

/-- 値の宣言を作り、値から変数の名前を引く表を返す -/
def declare (vals : List Val) : List String × List (Val × String) :=
  let vs := dedup vals
  let named := vs.zipIdx.map fun (x, i) => (x, varName x i)
  (named.map fun (x, n) => s!"{x.ty.name} {n} = {x.literal};", named)

/-- 引数の組の説明（`div_int(-2147483648, -1)` の形） -/
def describeCall (op : Op) (args : List Val) : String :=
  s!"{op.fname}({", ".intercalate (args.map (·.format))})"

/-- 引数の組ごとに1行ずつ結果を出す検査 -/
def opCase (name : String) (op : Op) (tuples : List (List Val)) : ExecCase :=
  let (decls, table) := declare tuples.flatten
  let lookup := fun (x : Val) => ((table.find? (·.1 == x)).map (·.2)).getD "?"
  let prints := tuples.map fun args => s!"println(\"\{{callExpr op (args.map lookup)}}\");"
  let panics := tuples.any fun args => expectOf op args == .panic
  let expect := tuples.map fun args =>
    let what := describeCall op args
    match expectOf op args with
    | .val s => Line.exact s what
    | .unspec t => Line.unspec s!"{t.name} の値" (acceptsUnspec t) what
    | .panic => Line.exact Spec.divZeroMsg what
  { name, decls := [op.source], body := decls ++ prints, expect
    ending := if panics then .stop 1 else .normal }

/-- 1つの演算の検査（実行時エラーにならない引数の組の全てと、実行時エラーになる組を1つ） -/
def Op.execCases (op : Op) (level : Level) (seed : Nat) : List ExecCase :=
  let all := argTuples op level seed
  let normal := all.filter fun args => expectOf op args != .panic
  let panic := (all.find? fun args => expectOf op args == .panic).toList
  (if normal.isEmpty then [] else [opCase op.fname op normal]) ++
  panic.map fun args => opCase s!"{op.fname}/zero" op [args]

/-- 反例の割り当て（`x0 = 31#8`、`b0 = true` の形）を、関数の引数の値にする -/
def counterArgs (op : Op) (assign : List (String × String)) : Option (List Val) :=
  op.params.zipIdx.mapM fun (t, i) =>
    match t with
    | .bool =>
      (assign.lookup s!"b{i}").bind fun v =>
        if v == "true" then some (Val.mk' .bool 1) else if v == "false" then some (Val.mk' .bool 0) else none
    | _ => (counterNat assign s!"x{i}").map fun n => ofBits t (BitVec.ofNat t.width n)

-- 反例の値は、型の範囲に収めた数として読む（`128#8` は `tiny` では `-128`、`utiny` では `128`）
#guard counterArgs (.bin .add .tiny) [("x0", "128#8"), ("x1", "100#8")] ==
  some [Val.mk' (.int .tiny) (-128), Val.mk' (.int .tiny) 100]
#guard counterArgs (.cmp .lt .utiny) [("x0", "128#8"), ("x1", "0x10#8")] ==
  some [Val.mk' (.int .utiny) 128, Val.mk' (.int .utiny) 16]
#guard counterArgs (.cmpBool false) [("b0", "true"), ("b1", "false")] ==
  some [Val.mk' .bool 1, Val.mk' .bool 0]
#guard counterArgs (.bin .add .int) [("x0", "7#32")] == none

/-- 全ての入力についての証明の対象にする -/
def Op.proofCase (op : Op) : ProofCase :=
  let sample := fun (t : VTy) (i : Nat) => match t with
    | .bool => "true"
    | .int .char => s!"{3 + i} as char"
    | .int _ => toString (3 + i)
  -- 引数を変数に入れずに渡す（`as` の付いたリテラルは関数の中へ畳み込まれない）
  let args := op.params.zipIdx.map fun (t, i) => s!"({sample t i})"
  let (panic, unspec, val) := op.specTerms
  { name := op.fname
    decls := [op.source]
    call := s!"println(\"\{{callExpr op args}}\");"
    binders := op.binders
    irArgs := op.irArgs
    panic, unspec, val
    confirm := fun assign => (counterArgs op assign).map fun args => opCase op.fname op [args] }

/-- 演算の並びを、最初の仮引数の型ごとのまとまりにする -/
def opBatches (ops : List Op) (level : Level) (seed : Nat) : List Batch :=
  let key := fun (op : Op) => (op.params.headD .bool).name
  (dedup (ops.map key)).filterMap fun k =>
    let cases := (ops.filter (key · == k)).flatMap (·.execCases level seed)
    if cases.isEmpty then none else some { name := k, cases }

/-- 演算の表のうち、検証項目に当たる演算から項目を作る -/
def opItem (id : String) (minCases : Nat) : Item :=
  let ops := allOps.filter (·.item == id)
  { id, minCases
    proof := ops.map Op.proofCase
    exec := opBatches ops }

end CmVerify.Gen
