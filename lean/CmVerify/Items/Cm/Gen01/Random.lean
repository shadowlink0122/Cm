import CmVerify.Items.Cm.Gen01.Shapes

/-!
# CM-GEN-01 の、擬似乱数で作るジェネリック関数の呼び出しの検査

検査ごとに、前の関数を呼ぶジェネリック関数を4つ作る。

- 型パラメータは2つか3つで、名前の順序は関数ごとに違う（同じ名前が、呼び出し元と呼び出し先で違う型を指す）
- 本体は、複製、条件つきの代入、入れ替え、ポインタ、スライス、`Box`、`Pair` を通した受け渡しと、前の関数の呼び出し（型引数の推論と明示、`Box` に包んだ値の受け渡し）を並べる
- ジェネリック関数は値の中身を見ないので、関数の結果は、実引数のどれか1つである。どれになるかは、値の代わりに実引数の番号を渡して本体を実行する `eval` で求める

`main` は、最後の関数を、2通りの型引数で呼び、結果を出力する。
-/

namespace CmVerify.Items.Cm.Gen01

open CmVerify.Gen
open CmVerify.Gen.Generic

namespace Random

/-! ## 関数の形 -/

/-- 本体の1つの文（変数は番号で表す。同じ文の変数は、`viaPair` の `other` のほかは、同じ型を持つ） -/
inductive Step where
  | copy (dst src : Nat)
  /-- `n` が `limit` より大きいときだけ代入する -/
  | when (limit : Int) (dst src : Nat)
  | swap (a b : Nat)
  | viaPointer (dst src : Nat)
  /-- 2つの値を入れたスライスの、2つ目を読む -/
  | viaSlice (dst first second : Nat)
  | viaBox (dst src : Nat)
  /-- 型の違う値と組にして、2つ目のフィールドを読む -/
  | viaPair (dst other src : Nat)
  /-- 前の関数を呼ぶ（`tys` は、呼び出し先の型パラメータに当てはめる、呼び出し元の型パラメータ） -/
  | call (dst callee : Nat) (tys args : List Nat) (explicit boxed : Bool) (shift : Int)
  deriving Repr, Inhabited

/-- 関数（型パラメータは番号で表す） -/
structure Func where
  /-- 型パラメータの名前（宣言の順） -/
  names : List String
  /-- 仮引数の型 -/
  formals : List Nat
  /-- 仮引数の後に作るローカル変数の型（初めの値は、同じ型の最初の仮引数） -/
  locals : List Nat
  steps : List Step
  /-- 返す変数 -/
  result : Nat
  deriving Repr, Inhabited

namespace Func

/-- 変数の型（仮引数の後に、ローカル変数が続く） -/
def types (f : Func) : List Nat := f.formals ++ f.locals

/-- 戻り値の型 -/
def ret (f : Func) : Nat := f.types.getD f.result 0

/-- ローカル変数の初めの値になる仮引数 -/
def initOf (f : Func) (ty : Nat) : Nat := (f.formals.findIdx? (· == ty)).getD 0

end Func

/-! ## 意味論 -/

/-- 関数 `i` に値の並びと `n` を渡したときの結果（`fuel` は、呼び出しの深さの上限） -/
def eval (fs : List Func) : (fuel : Nat) → (i : Nat) → (args : List Nat) → (n : Int) → Option Nat
  | 0, _, _, _ => none
  | fuel + 1, i, args, n => do
    let f ← fs[i]?
    let start := args ++ f.locals.map fun t => args.getD (f.initOf t) 0
    let final ← f.steps.foldlM (fun (env : List Nat) (s : Step) => do
      match s with
      | .copy d a | .viaPointer d a | .viaBox d a | .viaSlice d _ a | .viaPair d _ a => pure (env.set d (← env[a]?))
      | .when limit d a => if n > limit then pure (env.set d (← env[a]?)) else pure env
      | .swap a b =>
        let x ← env[a]?
        let y ← env[b]?
        pure ((env.set a y).set b x)
      | .call d g _ as _ _ shift => do
        let vs ← as.mapM (env[·]?)
        pure (env.set d (← eval fs fuel g vs (n + shift)))) start
    final[f.result]?

/-! ## ソース -/

/-- 変数の名前 -/
def v (i : Nat) : String := s!"v{i}"

/-- `i` 番目の関数の宣言（関数の名前は、`head` に番号を続けたもの） -/
def Func.source (head : String) (i : Nat) (f : Func) : String :=
  let name := fun t => f.names.getD t "?"
  let ty := fun x => name (f.types.getD x 0)
  let shift := fun (k : Int) => if k < 0 then s!"n - {k.natAbs}" else s!"n + {k}"
  let steps := f.steps.zipIdx.flatMap fun (s, k) => match s with
    | .copy d a => [s!"{v d} = {v a};"]
    | .when limit d a => [s!"if (n > {limit}) \{ {v d} = {v a}; }"]
    -- `&` で渡した変数へは後で代入できないので、写しを渡す
    | .swap a b => [s!"{ty a} x{k} = {v a};", s!"{ty b} y{k} = {v b};", s!"swap_at(&x{k}, &y{k});", s!"{v a} = x{k};", s!"{v b} = y{k};"]
    | .viaPointer d a => [s!"{ty a} w{k} = {v a};", s!"{v d} = get(&w{k});"]
    | .viaSlice d a b => [s!"{ty a}[] s{k};", s!"s{k}.push({v a});", s!"s{k}.push({v b});", s!"{v d} = at(s{k}, 1);"]
    | .viaBox d a => [s!"Box<{ty a}> b{k} = wrap({v a});", s!"{v d} = b{k}.v;"]
    | .viaPair d a b => [s!"Duo<{ty a}, {ty b}> d{k} = make_duo({v a}, {v b});", s!"{v d} = d{k}.right;"]
    | .call d g tys as given boxed by_ =>
      let wrapTy := fun (t : String) => if boxed then s!"Box<{t}>" else t
      let types := if given then "<" ++ ", ".intercalate (tys.map fun t => wrapTy (name t)) ++ ">" else ""
      let args := as.map fun a => if boxed then s!"wrap({v a})" else v a
      let call := s!"{head}{g}{types}({", ".intercalate (args ++ [shift by_])})"
      if boxed then [s!"{wrapTy (ty d)} c{k} = {call};", s!"{v d} = c{k}.v;"] else [s!"{v d} = {call};"]
  let formals := f.formals.zipIdx.map fun (t, j) => s!"{name t} {v j}"
  let locals := f.locals.zipIdx.map fun (t, j) => s!"{name t} {v (f.formals.length + j)} = {v (f.initOf t)};"
  fn s!"<{", ".intercalate f.names}> {name f.ret} {head}{i}({", ".intercalate (formals ++ ["int n"])})" (locals ++ steps ++ [s!"return {v f.result};"])

/-! ## 乱数での作り方 -/

abbrev Gen := StateM Nat

/-- `0` 以上 `n` 未満の乱数 -/
def below (n : Nat) : Gen Nat := do
  let s := lcgNext (← get)
  set s
  pure (s / 2 ^ 16 % n)

def pick [Inhabited α] (xs : List α) : Gen α := do pure (xs.getD (← below xs.length) default)

/-- 並びを混ぜる -/
def shuffle [Inhabited α] (xs : List α) : Gen (List α) := do
  let mut rest := xs
  let mut out := []
  for _ in xs do
    let i ← below rest.length
    out := out ++ [rest.getD i default]
    rest := rest.eraseIdx i
  pure out

/-- 型 `t` の変数を1つ選ぶ -/
def someVar (types : List Nat) (t : Nat) : Gen Nat :=
  pick ((List.range types.length).filter fun i => types.getD i 0 == t)

/-- 文を1つ作る（`earlier` は、呼べる関数） -/
def step (types : List Nat) (count : Nat) (earlier : List Func) : Gen Step := do
  let d ← below types.length
  let t := types.getD d 0
  let a ← someVar types t
  let kind ← below (if earlier.isEmpty then 8 else 14)
  match kind with
  | 0 => pure (.copy d a)
  | 1 => pure (.when ((← below 9 : Nat) - 4) d a)
  | 2 | 3 => pure (.swap d a)
  | 4 => pure (.viaPointer d a)
  | 5 => pure (.viaSlice d (← someVar types t) a)
  | 6 => pure (.viaBox d a)
  | 7 => pure (.viaPair d (← below types.length) a)
  | _ => do
    let g ← below earlier.length
    let f := earlier.getD g default
    -- 結果の型が、代入先の型になるように、呼び出し先の型パラメータへ、呼び出し元の型パラメータを当てはめる
    let mut tys : List Nat := []
    for p in List.range f.names.length do
      let other ← below count
      tys := tys ++ [if p == f.ret then t else other]
    let mut args : List Nat := []
    for q in f.formals do
      args := args ++ [← someVar types (tys.getD q 0)]
    let explicit ← below 2
    let boxed ← below 4
    pure (.call d g tys args (explicit == 0) (boxed == 0) (((← below 5 : Nat) : Int) - 2))

/-- 関数を1つ作る -/
def func (earlier : List Func) : Gen Func := do
  let count := 2 + (← below 2)
  let names ← shuffle ["A", "B", "C"]
  -- どの型パラメータにも、仮引数を少なくとも1つ持たせる
  let formals ← shuffle (List.range count ++ [← below count, ← below count])
  let locals := [← below count, ← below count]
  let types := formals ++ locals
  let mut steps : List Step := []
  for _ in List.range (4 + (← below 4)) do
    steps := steps ++ [← step types count earlier]
  -- 前の関数があれば、最後に必ず1回呼ぶ
  if !earlier.isEmpty then
    let mut last ← step types count earlier
    for _ in List.range 40 do
      match last with
      | .call .. => break
      | _ => last ← step types count earlier
    steps := steps ++ [last]
  let result := match steps.getLast? with
    | some (.call d ..) => d
    | _ => 0
  pure { names := names.take count, formals, locals, steps, result }

/-- 型引数にする型 -/
def pool : List Kind := [
  tiny, int, long, double, text, record "li" [long, int], record "l3" [long, ulong, long], slice "ints" int, tone, shape, box "box_long" long, pair "pair_tl" tiny long ]

def helperDecls : List String := [swapDecl, getDecl, atDecl, boxDecl, duoDecl, makeDuoDecl, "<T> Box<T> wrap(T v) { return Box<T>{v: v}; }"]

/-- 検査を1つ作る -/
def case (id : Nat) : Gen ExecCase := do
  let mut fs : List Func := []
  for _ in List.range 4 do
    fs := fs ++ [← func fs]
  let last := fs.getD 3 default
  let name := s!"r{id}_f"
  let mut decls : List String := []
  let mut body : List String := []
  let mut expect : List String := []
  for turn in List.range 2 do
    let kinds := (← shuffle pool).take last.names.length
    let n : Int := ((← below 9 : Nat) : Int) - 4
    let kindOf := fun t => kinds.getD t int
    let args := last.formals.zipIdx.map fun (t, j) => (kindOf t).run (5 + j)
    let k := kindOf last.ret
    let result := (eval fs 8 3 ((List.range last.formals.length).map (5 + ·)) n).getD 999
    decls := decls ++ kinds.flatMap (fun k => k.uses ++ [wide k])
    body := body ++ [s!"{k.ty} r{turn} = {name}3({", ".intercalate (args ++ [toString n])});", say (k.view s!"r{turn}")]
    expect := expect ++ [k.shown result]
  pure { name := s!"random_{id}", decls := dedup decls ++ helperDecls ++ fs.zipIdx.map fun (f, i) => f.source name i, body, expect := lines expect }
where
  /-- 番号 `5` から `9` の値を作る関数 -/
  wide (k : Kind) : String :=
    fn s!"{k.ty} gen_{k.tag}(int k)" ([s!"if (k > 999) \{ return gen_{k.tag}(k - 1000); }"] ++
      [5, 6, 7, 8].map (fun i => s!"if (k == {i}) \{ return {k.lit i}; }") ++ [s!"return {k.lit 9};"])

/-- `count` 個の検査 -/
def cases (seed count : Nat) : List ExecCase :=
  ((List.range count).foldl (fun (acc, s) i => let (c, s) := (case i).run s; (acc ++ [c], s)) ([], lcgNext (seed + 77))).1

-- 番号 `5` から `9` の値は、型ごとに、どの2つも違う（どの実引数が届いたかを見分けられる）
#guard pool.all fun k => (dedup ([5, 6, 7, 8, 9].map k.shown)).length == 5

end Random

end CmVerify.Items.Cm.Gen01
