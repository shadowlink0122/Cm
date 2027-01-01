import CmVerify.Items.Cm.Gen07.Exprs

/-!
# CM-GEN-07 の、疑似乱数で作るマクロの連なり

前に宣言したマクロと値から、次のマクロを作り、全てのマクロの値と、マクロと変数の式と、関数マクロの呼び出しを表示する。
期待値は、同じ並びを `CmVerify/Spec/Constant.lean` と `CmVerify/Spec/Macro.lean` の定義で計算して求める。

- `random_<番号>`: 8個の定数マクロ、2個の関数マクロ、4個の式

`int` の外の型の値は、`as` を付けて書く（リテラルだけの初期化子で値が誤る形は、`Values.lean` と `Exprs.lean` で確かめる）。
値を規定しない式と、実行時エラーになる式は、作り直す。
-/

namespace CmVerify.Items.Cm.Gen07.Random

open CmVerify.Gen
open CmVerify.Gen.Constant
open CmVerify.Spec
open CmVerify.Spec.Constant

abbrev G := StateM Nat

/-- `0` 以上 `n` 未満の数 -/
def below (n : Nat) : G Nat := do
  let s := lcgNext (← get)
  set s
  pure (s / 2 ^ 20 % n)

/-- 並びから1つ選ぶ -/
def pick [Inhabited α] (xs : List α) : G α := do pure (xs.getD (← below xs.length) default)

/-- 名前と型 -/
abbrev Known := List (String × IntTy)

/-- 型の値（小さい値と、両端に近い値） -/
def value (t : IntTy) : G Expr := do
  let k : Int := (← below 100)
  let v ← pick (if t.signed then [k, -k, k, t.maxVal - k, t.minVal + k] else [k, k, k, t.maxVal / 2 - k])
  pure (.num t (max t.minVal (min t.maxVal v)))

/-- 型 `t` の式（`fuel` は深さの上限） -/
def expr (known : Known) (t : IntTy) : Nat → G Expr
  | 0 => leaf
  | fuel + 1 => do
    let sub := expr known t fuel
    match ← below 10 with
    | 0 | 1 => leaf
    | 2 => pure (.un (← pick [.neg, .bnot]) (← sub))
    | 3 => do
      let c := Expr.cmp (← pick [.eq, .ne, .lt, .le, .gt, .ge]) (← sub) (← sub)
      pure (.cond c (← sub) (← sub))
    | 4 | 5 => do pure (.bin (← pick [.shl, .shr]) (← sub) (.num .int (← below t.width)))
    | _ => do pure (.bin (← pick [.add, .sub, .mul, .div, .mod, .band, .bor, .bxor]) (← sub) (← sub))
where
  /-- 名前の参照か値（別の型の名前は、`as` で変換する） -/
  leaf : G Expr := do
    if known.isEmpty || (← below 3) == 0 then value t
    else
      let (n, s) ← pick known
      pure (if s == t then .ref n else .cast (.int t) (.ref n))

/-- 値の決まる式を作る（決まらなければ、作り直す） -/
def settled (known : Known) (env : Env) (t : IntTy) : Nat → G Expr
  | 0 => value t
  | tries + 1 => do
    let e ← expr known t 2
    match (eval env e).bind (store (.int t)) with
    | .val _ => pure e
    | _ => settled known env t tries

/-- 1つの検査 -/
def program (i : Nat) : G ExecCase := do
  let name := fun (s : String) (k : Nat) => s!"{s}{i}_{k}"
  let mut known : Known := []
  let mut env : Env := []
  let mut decls : List String := []
  let mut body : List String := []
  let mut out : List Line := []
  for k in List.range 8 do
    let t ← pick intTypes
    let e ← settled known env t 20
    let n := name "M" k
    decls := decls ++ [s!"macro {t.name} {n} = {renderTop litLeaf e};"]
    match (eval env e).bind (store (.int t)) with
    | .val v => env := (n, v) :: env
    | _ => pure ()
    known := known ++ [(n, t)]
    body := body ++ [s!"println(\"\{{n}}\");"]
    out := out ++ [lineOf (.int t) n (eval env (.ref n))]
  for k in List.range 2 do
    -- 仮引数の1つと、宣言したマクロを使う関数マクロ（`isize` と `usize` は、仮引数の1つ目に書けないので除く。`Functions.lean` で確かめる）
    let t ← pick (intTypes.filter fun t => !IntTy.sized.contains t)
    let a ← value t
    let av := match eval [] a with | .val v => [("p", v)] | _ => []
    let e ← settled ([("p", t), ("p", t)] ++ known) (av ++ env) t 20
    let n := name "f" k
    decls := decls ++ [s!"macro {t.name}*({t.name}) {n} = ({t.name} p) => {renderTop litLeaf e};"]
    body := body ++ [s!"{t.name} r{k} = {n}({litLeaf a});", s!"println(\"\{r{k}}\");"]
    out := out ++ [lineOf (.int t) n (Macro.call env ⟨[("p", .int t)], .int t, e⟩ (av.map (·.2)))]
  for k in List.range 4 do
    -- 変数とマクロの式
    let t ← pick intTypes
    let x ← value t
    let xv := match eval [] x with | .val v => [(s!"x{k}", v)] | _ => []
    let e ← settled ([(s!"x{k}", t), (s!"x{k}", t)] ++ known) (xv ++ env) t 20
    body := body ++ [s!"{t.name} x{k} = {litLeaf x};", s!"{t.name} y{k} = {renderTop litLeaf e};", s!"println(\"\{y{k}}\");"]
    out := out ++ [lineOf (.int t) (renderTop litLeaf e) ((eval (xv ++ env) e).bind (store (.int t)))]
  pure { name := s!"random_{i}", decls, body, expect := out }

def cases (level : Level) (seed : Nat) : List ExecCase :=
  let n := match level with | .quick => 60 | .full => 400
  ((List.range n).foldl (init := (([] : List ExecCase), seed * 7919 + 13)) fun (acc, s) i => let (c, s') := (program i).run s; (acc ++ [c], s')).1

#guard (cases .quick 1).all fun c => c.expect.length == 14 && c.expect.all fun l => !l.isUnspec

end CmVerify.Items.Cm.Gen07.Random
