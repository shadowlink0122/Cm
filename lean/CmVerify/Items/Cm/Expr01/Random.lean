import CmVerify.Gen.Flow.Random
import CmVerify.Items.Cm.Expr01.Pairs

/-!
# CM-EXPR-01 の、いくつもの演算と型が混ざった式

整数の8つの型と `bool` の変数、`int` のリテラルから、演算、変換、三項演算子を組み合わせた木を疑似乱数で作り、要る括弧だけを付けて書く。

- 演算の2つの被演算子は、同じ型か、片方が狭い型である（幅が同じで符号の有無だけが違う組は、結果の型の符号が決まらないので作らない）
- 実引数は、あふれ、ゼロ除算、負のシフト量などを含まず、値が決まる組だけを使う
- `as` の型の直後が `*` になる式は作らない（`undecided_` の検査で確かめる）
-/

namespace CmVerify.Items.Cm.Expr01

open CmVerify.Gen
open CmVerify.Gen.Flow (R pick chance oneOf)
open CmVerify.Spec
open CmVerify.Spec.Constant
open CmVerify.Spec.Precedence

/-- 使う整数の型 -/
def randomTys : List IntTy := [.tiny, .utiny, .short, .ushort, .int, .uint, .long, .ulong]

/-- 作っている式の変数の型を覚えながら、疑似乱数を使う計算 -/
abbrev G := StateT (List Ty) R

/-- 葉（変数か、`int` のリテラル。変数が増えすぎたら、ある変数かリテラルを使う） -/
def leafOf (t : Ty) : G Expr := do
  let vars ← get
  let same := (List.range vars.length).filter fun j => vars.getD j .bool == t
  if t == .int .int && (← chance 1 4) then return .num .int (← oneOf [1, 2, 3, 5, 8, 15, 31, 100])
  if !same.isEmpty && (vars.length ≥ varNames.length || (← chance 1 4)) then return .ref (varName (← oneOf same))
  if vars.length ≥ varNames.length then
    let yes ← chance 1 2
    let v ← oneOf [1, 2, 3, 5, 8]
    return if t == .bool then .bool yes else .cast t (.num .int v)
  set (vars ++ [t])
  return .ref (varName vars.length)

/-- 比べる2つの値の型（片方だけ広いか、同じ型） -/
def pairTys : G (IntTy × IntTy) := do
  let s ← oneOf randomTys
  let t ← oneOf (s :: s :: randomTys.filter (·.width != s.width))
  return (s, t)

/-- 型 `t` の木を、深さ `depth` まで作る（`ops` は、使う算術の演算子） -/
def treeOf (ops : List BinOp) : Nat → Ty → G Expr
  | 0, t => leafOf t
  | depth + 1, t => do
    if ← chance 1 9 then leafOf t
    else
      match t, ← pick 20 with
      | .int k, 0 | .int k, 1 | .int k, 2 => return .un (← oneOf [.neg, .bnot]) (← treeOf ops depth (.int k))
      | .int k, 3 | .int k, 4 | .int k, 5 => return .cast (.int k) (← treeOf ops depth (← oneOf (Ty.bool :: randomTys.map .int)))
      | t, 6 | t, 7 => return .cond (← treeOf ops depth .bool) (← treeOf ops depth t) (← treeOf ops depth t)
      | .int k, _ => do
        let other ← oneOf (k :: k :: k :: randomTys.filter (·.width < k.width))
        let (s, u) := if ← chance 1 2 then (k, other) else (other, k)
        return .bin (← oneOf ops) (← treeOf ops depth (.int s)) (← treeOf ops depth (.int u))
      | _, 0 | _, 1 => return .lnot (← treeOf ops depth .bool)
      | _, 2 => return .cast .bool (← treeOf ops depth (.int (← oneOf randomTys)))
      | _, 3 | _, 4 => return .cmp (← oneOf [.eq, .ne]) (← treeOf ops depth .bool) (← treeOf ops depth .bool)
      | _, 5 | _, 8 | _, 9 => return .land (← treeOf ops depth .bool) (← treeOf ops depth .bool)
      | _, 10 | _, 11 => return .lor (← treeOf ops depth .bool) (← treeOf ops depth .bool)
      | _, _ => do
        let (s, u) ← pairTys
        return .cmp (← oneOf [.lt, .le, .gt, .ge, .eq, .ne]) (← treeOf ops depth (.int s)) (← treeOf ops depth (.int u))

/-- 変数に入れる値（小さい値と、型の範囲の端） -/
def valueFor : Ty → R Expr
  | .int t => do
    let small ← oneOf [0, 1, 2, 3, 5, 7, 40, 100]
    let v ← oneOf [small, small, small, t.minVal, t.maxVal, if t.signed then -small else t.maxVal - small]
    return .num t v
  | _ => return .bool (← chance 1 2)

/-- `as` の型の直後が `*` になる所があるかどうか -/
def castStar : List Tok → Bool
  | .asTy _ :: .sym "*" :: _ => true
  | _ :: rest => castStar rest
  | [] => false

/-- 葉の書き方（変数は名前、リテラルは値） -/
def leafText : Expr → String
  | .ref s => s
  | e => Gen.Constant.litLeaf e

/-- 値の決まる実引数の組が2つ以上ある式を1つ作る（作れなければ、無い） -/
def randomForm (name : String) (ops : List BinOp) (depth seed : Nat) : Option Form :=
  let make : R (Option Form) := do
    let ret ← oneOf (Ty.bool :: randomTys.map .int)
    let (tree, vars) ← (treeOf ops depth ret).run []
    let toks := write leafText condLevel tree
    let mut given := []
    for _ in List.range 24 do
      let args ← vars.mapM valueFor
      match Form.valueOf (some tree) args with
      | .val _ => if !given.contains args then given := given ++ [args]
      | _ => pure ()
    if castStar toks || toks.length < 6 || toks.length > 60 || given.length < 2 then return none
    return some { name, kinds := vars.map fun t => { ty := t, letter := "", pool := [] }, toks, given := given.take 4 }
  (List.range 80).findSome? fun k => (make.run { seed := seed * 1000 + k }).1

/-- 演算子の全て -/
def allOps : List BinOp := [.add, .sub, .mul, .div, .mod, .band, .bor, .bxor, .shl, .shr]

/-- 式を作れなかったときの代わりの式 -/
def plainForm (name : String) : Form := { name, kinds := [int, int], toks := [var "a", .sym "-", var "b"] }

/-- 式の数 -/
def randomCount : Level → Nat
  | .quick => 60
  | .full => 600

/-- 疑似乱数で作った式の検査（深さは、3と4を交互に使う） -/
def randomForms (level : Level) (seed : Nat) : List Form :=
  (List.range (randomCount level)).map fun n =>
    let name := s!"mixed_{n}"
    (randomForm name allOps (3 + n % 2) (seed * 7919 + n)).getD (plainForm name)

def randomCases (level : Level) (seed : Nat) : List ExecCase := (randomForms level seed).map fun f => formCase s!"random_{f.name}" [f]

-- 作った木を字句の並びにして、文書の優先順位で読み直すと、同じ木になる
#guard (List.range 60).all fun k =>
  let (tree, _) := (((treeOf allOps 4 (.int .long)).run []).run { seed := k }).1
  parse (write leafText condLevel tree) == some tree
-- 作った式は、どれも値の決まる実引数の組を持つ
#guard (randomForms .quick 1).all fun f => f.ty.isSome && f.args.length ≥ 2
-- 種が変われば、式が変わる
#guard ((randomForms .quick 1).take 3).map (fun f => text f.toks) != ((randomForms .quick 2).take 3).map (fun f => text f.toks)

end CmVerify.Items.Cm.Expr01
