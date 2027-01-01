import CmVerify.Gen.Imp.Random.Stmt

/-!
# 疑似乱数で宣言とプログラムを作る
-/

namespace CmVerify.Gen.Imp

open CmVerify.Spec
open CmVerify.Spec.Imp

/-! ## 型の宣言 -/

/-- 構造体の宣言（前に宣言した構造体、固定長配列、値を持つenumも、フィールドに使う） -/
def rollStruct (tag : String) (k : Nat) (before : Structs) (es : Enums) : R (String × List (String × Ty)) := do
  let n ← pick 3
  -- 同じ型の小数だけの構造体は、引数と戻り値の渡し方が違うので、別に作る
  let same ← if ← chance 1 6 then some <$> rollFloat else pure none
  let fs ← (List.range (n + 2)).mapM fun i => do
    let t ← match ← weighted [(6, 0), (1, 1), (1, 2), (2, 3), (whenever (!before.isEmpty) 2, 4), (whenever (!es.isEmpty) 1, 5), (1, 6)] with
      | 1 => pure Ty.bool
      | 2 => pure .str
      | 3 => pure (.arr (← oneOf [2, 3, 4]) (.num (← rollTy)))
      | 4 => pure (.obj (← oneOf before).1)
      | 5 => pure (.tagged (← oneOf es).1)
      | 6 => pure (.real (← rollFloat))
      | _ => pure (.num (← rollTy))
    let t := match same with | some f => Ty.real f | none => t
    return (s!"{letter ["p", "q", "u", "z"] k}{i}", if i == 0 && isTagged t then .num .int else t)
  return (s!"S{tag}{letter ["a", "b", "c", "d"] k}", fs)

/-- 値を持つenumの宣言（少なくとも1つのバリアントが値を持つ） -/
def rollEnum (tag : String) (k : Nat) (ss : Structs) : R (String × List (String × Option Ty)) := do
  let n ← pick 3
  let vs ← (List.range (n + 2)).mapM fun i => do
    let t ← match ← weighted [(4, 0), (whenever (i > 0) 3, 1), (1, 2), (1, 3), (whenever (!ss.isEmpty) 2, 4), (1, 5)] with
      | 1 => pure none
      | 2 => pure (some Ty.bool)
      | 3 => pure (some .str)
      | 4 => pure (some (.obj (← oneOf ss).1))
      | 5 => pure (some (.real (← rollFloat)))
      | _ => pure (some (.num (← rollTy)))
    return (letter ["First", "Second", "Third", "Fourth"] i, t)
  return (s!"E{tag}{letter ["a", "b", "c", "d"] k}", vs)

/-- `#[derive(Eq)]` を付けられる構造体 -/
def derivable (ss : Structs) : Nat → Ty → Bool
  | 0, _ => false
  | n + 1, .obj s => ((ss.lookup s).getD []).all fun f => derivable ss n f.2
  | _, t => isPlain t

/-- ジェネリック構造体のソース（`getN` は中の値、`putN` は値の書き換え、`sumN` は書き換えた回数） -/
def cellText (tag : String) : String := "\n".intercalate
  [s!"struct C{tag}<T> \{ T t0; int t1; }",
   s!"impl<T> C{tag}<T> \{",
   s!"    T get{tag}() \{ return self.t0; }",
   s!"    int sum{tag}(int x) \{ return self.t1 + x; }",
   s!"    void put{tag}(T x) \{",
   "        self.t0 = x;",
   "        self.t1++;",
   "    }",
   "}"]

/-- ジェネリック構造体の、型引数ごとの宣言と、式の中で呼べるメソッドと、文で呼ぶメソッド -/
def cells (tag : String) (ts : List Ty) : Structs × List Pure × List Fn :=
  let self (f : String) : Place := .fld (.var "self") f
  let name (t : Ty) : String := s!"C{tag}<{tyText t}>"
  (ts.map fun t => (name t, [("t0", t), ("t1", .num .int)]),
   ts.flatMap fun t => [{ name := s!"get{tag}", self := some (name t), params := [], ret := t, body := .get (self "t0") },
     { name := s!"sum{tag}", self := some (name t), params := [("x", .num .int)], ret := .num .int, body := .bin .add .int (.get (self "t1")) (.get (.var "x")) }],
   ts.map fun t => { name := s!"put{tag}", self := some (name t), params := [("x", t)], hidden := true, body := [.set (self "t0") (.get (.var "x")), .step (self "t1") .int true] })

def rollGlobal (c : Ctx) (k : Nat) : R (String × Ty × Expr) := do
  let t ← match ← weighted [(6, 0), (3, 1), (1, 2), (whenever (!(plainStructs c).isEmpty) 1, 3), (1, 4)] with
    | 1 => pure (Ty.arr (← oneOf [2, 3, 4, 8]) (.num (← rollTy)))
    | 2 => pure .str
    | 3 => pure (.obj (← oneOf (plainStructs c)))
    | 4 => pure (.real (← rollFloat))
    | _ => pure (.num (← rollTy))
  let e ← match t with
    | .num s => rollLit s
    | .real s => rollFloatLit s
    | .arr n (.num s) => do pure (.agg t (← (List.range n).mapM fun _ => rollLit s))
    | .str => do pure (.str (← rollWord))
    | t => rollValue { c with vars := [], pures := [] } t 0
  return (s!"g{c.tag}{letter ["a", "b", "c", "d"] k}", t, e)

/-! ## 関数 -/

/-- 型引数の付いた構造体を使わない場所（メソッドの実引数に、そのリテラルを書けないため） -/
def plain (c : Ctx) : Ctx := { c with ss := c.ss.filter own }

/-- 本体が1つの式の関数かメソッド -/
def rollPureFn (c : Ctx) (name : String) : R (Pure × Fn) := do
  let self ← if !(plainStructs c).isEmpty && (← chance 1 2) then some <$> oneOf (plainStructs c) else pure none
  let params ← (List.range ((← pick 2) + 1)).mapM fun i => do return (letter ["x", "y", "k"] i, ← rollInput (if self.isSome then plain c else c))
  let ret ← rollParamTy c
  let vars := params.map (fun (x, t) => local_ x t) ++ (match self with | some s => [local_ "self" (.obj s)] | none => [])
  let body ← rollSame { c with vars := vars ++ c.vars } ret 2
  return ({ name, self, params, ret, body }, { name, self, params, ret := some ret, body := [.ret (some body)] })

/-- インターフェースの宣言と、構造体ごとの実装（引数は数と `bool` と文字列だけにする） -/
def rollIface (c : Ctx) (k : Nat) : R ((String × List (String × List (String × Ty) × Ty)) × List Pure × List Fn) := do
  let name := s!"I{c.tag}{letter ["a", "b", "c"] k}"
  let owners ← (plainStructs c).filterMapM fun s => do return if ← chance 2 3 then some s else none
  let owners := if owners.isEmpty then (plainStructs c).take 1 else owners
  let simple : R Ty := do weighted [(4, Ty.num (← rollTy)), (1, .bool), (1, .str), (1, .real (← rollFloat))]
  let ms ← (List.range ((← pick 2) + 1)).mapM fun j => do
    let params ← (List.range (← pick 3)).mapM fun i => do return (letter ["x", "y"] i, ← simple)
    let ret ← simple
    let table ← owners.mapM fun s => do
      return (s, ← rollValue { c with vars := local_ "self" (.obj s) :: params.map (fun (x, t) => local_ x t) ++ c.vars, pures := [] } ret 2)
    return (s!"{letter ["m", "n"] j}{c.tag}{letter ["a", "b", "c"] k}", params, ret, table)
  return ((name, ms.map fun (f, ps, t, _) => (f, ps, t)),
    ms.map fun (f, params, ret, table) => { name := f, iface := some name, table, params, ret, body := .tf false },
    ms.flatMap fun (f, params, ret, table) => table.map fun (s, e) => { name := f, self := some s, iface := some name, params, ret := some ret, body := [.ret (some e)] })

/-- 関数かメソッド（`base` は、グローバル変数と、前に作った関数だけが見える場所） -/
def rollFn (base : Ctx) (name : String) : R Fn := do
  release
  let self ← if !(plainStructs base).isEmpty && (← chance 1 3) then some <$> oneOf (plainStructs base) else pure none
  let loops ← if self.isNone then chance 1 4 else pure false
  let count ← pick 3
  let params ← (List.range (count + 1)).mapM fun i => do
    let t ← match ← weighted [(5, 0), (2, 1), (whenever (!(plainStructs base).isEmpty) 1, 2)] with
      | 1 => pure (.ptr (.num (← rollTy)))
      | 2 => pure (.ptr (.obj (← oneOf (plainStructs base))))
      | _ => rollInput (if self.isSome then plain base else base)
    return (letter ["x", "y", "k"] i, t)
  let params := if loops then ("rest", Ty.num .int) :: params else params
  let option := (base.es.map (·.1)).find? isOption
  let ret ← if let some o := option then
      if ← chance 1 2 then pure (some (Ty.tagged o)) else some <$> rollParamTy base
    else if ← chance 1 4 then pure none else some <$> rollParamTy base
  let vars := params.map (fun (x, t) => match t with
    | .ptr u => { place := .deref (.var x), root := x, ty := u : Var }
    | .slice _ => local_ x t false
    | _ => local_ x t (x != "rest")) ++ (match self with | some s => [local_ "self" (.obj s)] | none => [])
  let c : Ctx := { base with vars := vars ++ base.vars, depth := 2, ret := some ret }
  let (front, c) ← rollStmts c ((← pick 3) + 1)
  let me : Fn := { name, self, params, ret, body := [] }
  let (again, c) ← if loops then do
      -- 1つ目の引数を1つ減らして、自分を呼ぶ
      let (call, c) ← rollCall c me
      pure (call.map lower, c)
    else pure ([], c)
  let (back, c) ← rollStmts c ((← pick 3) + 1)
  let seen ← note c
  let last ← match ret with | some t => do pure [Stmt.ret (some (← rollSame c t 1))] | none => pure []
  let stop ← if loops then do
      let e ← match ret with | some t => some <$> rollSame { base with vars := vars ++ base.vars } t 1 | none => pure none
      pure [Stmt.ite (.cmp .le .int (.get (.var "rest")) (intLit 0)) [.ret e] []]
    else pure []
  let kept ← if ← chance 1 2 then rollKept base else pure []
  return { me with body := kept ++ stop ++ front ++ again ++ back ++ seen ++ last }
where
  lower : Stmt → Stmt
    | .call d f (_ :: args) => .call d f (.bin .sub .int (.get (.var "rest")) (intLit 1) :: args)
    | .try_ x t f (_ :: args) => .try_ x t f (.bin .sub .int (.get (.var "rest")) (intLit 1) :: args)
    | st => st

/-- ジェネリック関数 -/
def library (tag : String) : List Fn :=
  let t := Ty.param "T"
  let get (x : String) : Expr := .get (.var x)
  [{ name := s!"keep{tag}", tparams := ["T"], params := [("x", t)], ret := some t, body := [.ret (some (get "x"))] },
   { name := s!"choose{tag}", tparams := ["T"], params := [("b", .bool), ("x", t), ("y", t)], ret := some t, body := [.ite (get "b") [.ret (some (get "x"))] [], .ret (some (get "y"))] },
   { name := s!"swap{tag}", tparams := ["T"], params := [("x", .ptr t), ("y", .ptr t)], body := [.decl "t" t (some (.get (.deref (.var "x")))), .set (.deref (.var "x")) (.get (.deref (.var "y"))), .set (.deref (.var "y")) (get "t")] }]

/-! ## プログラム -/

/-- 関数かメソッドの呼び出し（ポインタで渡す変数と、メソッドのレシーバは、新しく宣言する） -/
def callOnce (c : Ctx) (f : Fn) : R (List Stmt × Ctx) := do
  let mut front : List Stmt := []
  let mut args : List Expr := []
  let mut vars := c.vars
  for (x, t) in f.params do
    match t with
    | .ptr u => do
      let y ← fresh "n"
      front := front ++ [.decl y u (some (← rollSame c u 1))]
      vars := local_ y u :: vars
      args := args ++ [.addr (.var y)]
      hold (.var y)
    | .num s => args := args ++ [← if x == "rest" then do pure (Expr.lit s (Int.ofNat (← pick 5))) else rollExpr c s 1]
    | _ => args := args ++ [← rollSame c t 1]
  let mut make : Dst → Stmt := fun d => .call d f.name args
  if let some s := f.self then
    let y ← fresh "n"
    front := front ++ [.decl y (.obj s) (some (← rollSame c (.obj s) 1))]
    vars := local_ y (.obj s) :: vars
    make := fun d => .invoke d (.var y) s f.name args
  let some t := f.ret | return (front ++ [make .drop], { c with vars })
  let r ← fresh "r"
  return (front ++ [make (.decl r t)], { c with vars := local_ r t :: vars })

/-- ジェネリック構造体のメソッドを、新しく宣言した変数に1回呼ぶ -/
def callCell (c : Ctx) (p : Pure) : R (List Stmt × Ctx) := do
  let some s := p.self | return ([], c)
  let y ← fresh "n"
  let r ← fresh "r"
  let call : Expr := .meth (.var y) p.name (p.params.map (·.1)) p.body (← p.params.mapM fun (_, t) => rollSame c t 0)
  return ([.decl y (.obj s) (some (← rollSame c (.obj s) 1)), .decl r p.ret (some call)], { c with vars := local_ r p.ret :: local_ y (.obj s) :: c.vars })

/-- ジェネリック関数を、1回ずつ呼ぶ -/
def callLibrary (c : Ctx) : R (List Stmt × Ctx) := do
  let t ← match ← weighted [(4, 0), (1, 1), (1, 2), (1, 3), (whenever (!(plainStructs c).isEmpty) 2, 4)] with
    | 1 => pure Ty.bool
    | 2 => pure .str
    | 3 => pure (.real (← rollFloat))
    | 4 => pure (.obj (← oneOf (plainStructs c)))
    | _ => pure (.num (← rollTy))
  let n ← fresh "n"
  let m ← fresh "n"
  let r ← fresh "r"
  let q ← fresh "r"
  let get (x : String) : Expr := .get (.var x)
  let front : List Stmt := [.decl n t (some (← rollSame c t 1)), .decl m t (some (← rollSame c t 1)),
    .decl r t (some (.call s!"keep{c.tag}" ["x"] (get "x") [get n])),
    .decl q t (some (.call s!"choose{c.tag}" ["b", "x", "y"] (.cond (get "b") (get "x") (get "y")) [← rollCond c 1, get n, get m])),
    .call .drop s!"swap{c.tag}" [.addr (.var n), .addr (.var m)]]
  hold (.var n)
  hold (.var m)
  return (front, { c with vars := [q, r, m, n].map (fun x => local_ x t) ++ c.vars })

def rollProg (tag : String) : R Prog := do
  let mut ss : Structs := []
  for k in List.range (← pick 3) do ss := ss ++ [← rollStruct tag k ss []]
  let mut es : Enums := []
  for k in List.range (← pick 3) do es := es ++ [← rollEnum tag k ss]
  -- `Option` は、型引数の大きさがほかの `Option` に影響するので、プログラムに1種類だけ使う
  if ← chance 1 2 then
    let t ← weighted [(3, Ty.num .int), (1, .num (← rollTy)), (1, .str)]
    es := es ++ [(s!"Option<{tyText t}>", [("Some", some t), ("None", none)])]
  if !es.isEmpty && (← chance 1 2) then ss := ss ++ [← rollStruct tag ss.length ss es]
  let eqs ← (ss.filter fun s => derivable ss 8 (.obj s.1)).filterMapM fun s => do return if ← chance 2 3 then some s.1 else none
  -- 入れ子の構造体も比べられるものだけに付ける
  let eqs := eqs.filter fun s => ((ss.lookup s).getD []).all fun f => match f.2 with | .obj u => eqs.contains u | _ => true
  let generics ← chance 1 2
  let cellTys ← if ← chance 1 2 then (List.range ((← pick 2) + 1)).mapM fun _ => rollItemTy { tag, ss } else pure []
  let (css, cps, cfs) := cells tag cellTys.eraseDups
  let all := ss ++ css
  let gs ← (List.range ((← pick 3) + 1)).mapM fun k => rollGlobal { tag, ss := all, es } k
  let mut base : Ctx := { tag, ss := all, es, eqs, generics, vars := gs.map (fun (x, t, _) => { local_ x t with near := false }), pures := cps, fns := cfs }
  let mut fns : List Fn := cfs
  let mut is : List (String × List (String × List (String × Ty) × Ty)) := []
  if !ss.isEmpty then
    for k in List.range (← pick 3) do
      let (i, ps, fs) ← rollIface base k
      is := is ++ [i]
      fns := fns ++ fs
      base := { base with pures := base.pures ++ ps, is := base.is ++ [(i.1, (fs.filterMap (·.self)).eraseDups)] }
  for k in List.range (← pick 3) do
    let (p, f) ← rollPureFn base s!"{letter ["u", "v", "w"] k}{tag}"
    base := { base with pures := base.pures ++ [p] }
    fns := fns ++ [f]
  for k in List.range ((← pick 3) + 1) do
    let f ← rollFn base s!"{letter ["f", "g", "h", "k"] k}{tag}"
    base := { base with fns := base.fns ++ [f] }
    fns := fns ++ [f]
  release
  let (head, c) ← rollStmts { base with depth := 0, fns := [] } 4
  -- どの関数も、1回は呼ぶ（`static` の変数で始まる関数は、2回呼ぶ）
  let twice := base.fns.flatMap fun f => match f.body with | .static _ _ _ :: _ => [f, f] | _ => [f]
  let (calls, c) ← twice.foldlM (init := (([] : List Stmt), { c with depth := 3, fns := base.fns })) fun (before, c) f => do
    let (now, c) ← callOnce c f
    return (before ++ now, c)
  -- 式の中だけで呼ぶ関数とメソッドも、1回は呼ぶ
  let inner := fns.filter fun f => !(base.fns.any fun g => g.name == f.name && g.self == f.self)
  let (calls, c) ← inner.foldlM (init := (calls, c)) fun (before, c) f => do
    let (now, c) ← callOnce c f
    return (before ++ now, c)
  let (calls, c) ← cps.foldlM (init := (calls, c)) fun (before, c) p => do
    let (now, c) ← callCell c p
    return (before ++ now, c)
  let (general, c) ← if generics then callLibrary c else pure ([], c)
  let (main, c) ← rollStmts c 9
  let mix := s!"mix{tag}"
  return {
    raws := if css.isEmpty then [] else [cellText tag]
    eqs, structs := all, enums := es, ifaces := is
    globals := gs ++ [(mix, .num .uint, .lit .uint 1)]
    fns := (if generics then library tag else []) ++ fns
    main := head ++ calls ++ general ++ main ++ (← dump c) ++ [.print [.get (.var mix)]] }

end CmVerify.Gen.Imp
