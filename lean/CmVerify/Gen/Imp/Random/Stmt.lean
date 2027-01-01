import CmVerify.Gen.Imp.Random.Expr

/-!
# 疑似乱数で文を作る
-/

namespace CmVerify.Gen.Imp

open CmVerify.Spec
open CmVerify.Spec.Imp

/-! ## 値の出力 -/

/-- 全ての数、`bool`、文字列の場所（添字は定数。長い配列は除く） -/
def leaves (ss : Structs) : Nat → Place → Ty → List (Place × Ty)
  | 0, _, _ => []
  | fuel + 1, p, .arr n e => if n > 8 then [] else (List.range n).flatMap fun (i : Nat) => leaves ss fuel (.idx p (intLit i)) e
  | fuel + 1, p, .obj s => ((ss.lookup s).getD []).flatMap fun f => leaves ss fuel (.fld p f.1) f.2
  | _, p, t => if isScalar t then [(p, t)] else []

/-- 値を6個ずつ出力する文 -/
def printAll (es : List Expr) : List Stmt := (List.range ((es.length + 5) / 6)).map fun i => .print ((es.drop (i * 6)).take 6)

def showAll (ps : List (Place × Ty)) : List Expr := ps.map fun (p, t) => showable p t

def shown (t : Ty) (e : Expr) : Expr := match t with | .bool => .ofBool .int e | _ => e

/-- 数の並びを、1つの数にまとめて出力する文 -/
def digest (p : Place) (len : Expr) (e : Ty) : R (List Stmt) := do
  let h ← fresh "h"
  let i ← fresh "i"
  return [.decl h (.num .uint) (some (.lit .uint 7)),
    .loop i .int (intLit 0) .lt len none 1 [.set (.var h) (.bin .add .uint (.bin .mul .uint (.get (.var h)) (.lit .uint 31)) (readAs .uint (.idx p (.get (.var i))) e))],
    .print [len, .get (.var h)]]

/-- 見えている変数の値を出力する文 -/
def dump (c : Ctx) : R (List Stmt) := do
  let flat := printAll ((readable c).flatMap fun v => showAll (leaves c.ss 8 v.place v.ty))
  let long ← (c.vars.filter fun v => isLong v.ty).mapM fun v => do
    let .arr n e := v.ty | return []
    digest v.place (intLit n) e
  let tags ← (taggedVars c).mapM fun v => do
    let .tagged e := v.ty | return []
    let cases ← ((c.es.lookup e).getD []).zipIdx.mapM fun ((name, u), k) => do
      match u with
      | none => return (name, none, [Stmt.print [intLit k]])
      | some u => do
        let x ← fresh "w"
        return (name, some x, printAll (intLit k :: showAll (leaves c.ss 8 (.var x) u)))
    return [Stmt.arms (.get v.place) e cases none]
  let lists ← (sliceVars c).mapM fun v => do
    let .slice e := v.ty | return []
    if isNum e then return ← digest v.place (.len v.place) e
    let i ← fresh "i"
    return [Stmt.print [.len v.place], .loop i .int (intLit 0) .lt (.len v.place) none 1 (printAll (showAll (leaves c.ss 8 (.idx v.place (.get (.var i))) e)))]
  let calls ← c.vars.mapM fun v => do
    let .iface i := v.ty | return []
    let each ← (c.pures.filter (·.iface == some i)).mapM fun p => do
      -- 補間の中には文字列のリテラルを書けないので、引数は変数に入れてから渡す
      let args ← p.params.mapM fun (_, t) => do return (← fresh "z", t, ← rollValue { c with vars := [], pures := [] } t 0)
      return args.map (fun (x, t, e) => Stmt.decl x t (some e)) ++
        [Stmt.print [shown p.ret (.dyn v.place p.name (p.params.map (·.1)) (p.table.map (·.1)) (p.table.map (·.2)) (args.map fun (x, _, _) => .get (.var x)))]]
    return each.flatten
  return flat ++ long.flatten ++ tags.flatten ++ lists.flatten ++ calls.flatten

/-- 通った場所の番号と、見えている変数の値を、検査用のグローバル変数に混ぜる文 -/
def note (c : Ctx) : R (List Stmt) := do
  let k ← modifyGet fun g => (g.next, { g with next := g.next + 1 })
  let mix : Place := .var s!"mix{c.tag}"
  let mut e : Expr := .bin .add .uint (.bin .mul .uint (.get mix) (.lit .uint 31)) (.lit .uint k)
  for _ in List.range (← pick 3) do
    if let some (p, t) ← find c (readable c) isScalar then e := .bin (← oneOf [.add, .bxor]) .uint e (readAs .uint p t)
  return [.set mix e]

/-- `static` の変数の宣言と、書き換えと、その値の記録（初期化が1回だけであることが、呼び出しの回数の分だけ結果に表れる） -/
def rollKept (c : Ctx) : R (List Stmt) := do
  let x ← fresh "c"
  let s ← rollTy
  let mix : Place := .var s!"mix{c.tag}"
  return [.static x (.num s) (← rollLit s), .step (.var x) s (← chance 1 2),
    .set mix (.bin .add .uint (.bin .mul .uint (.get mix) (.lit .uint 31)) (readAs .uint (.var x) (.num s)))]

/-! ## 型 -/

/-- 仮引数と戻り値の型 -/
def rollParamTy (c : Ctx) : R Ty := do
  match ← weighted [(6, 0), (1, 1), (1, 2), (whenever (!c.ss.isEmpty) 2, 3), (1, 4), (whenever (!c.es.isEmpty) 1, 5), (whenever (!c.is.isEmpty) 2, 6), (1, 7)] with
  | 1 => return .bool
  | 2 => return .str
  | 3 => return .obj (← oneOf c.ss).1
  | 4 => return .arr (← oneOf [2, 3, 4]) (.num (← rollTy))
  | 5 => return .tagged (← oneOf c.es).1
  | 6 => return .iface (← oneOf c.is).1
  | 7 => return .real (← rollFloat)
  | _ => return .num (← rollTy)

def rollItemTy (c : Ctx) : R Ty := do
  match ← weighted [(4, 0), (1, 1), (whenever (!(plainStructs c).isEmpty) 3, 2)] with
  | 1 => return .str
  | 2 => return .obj (← oneOf (plainStructs c))
  | _ => return .num (← rollTy)

/-- 関数の仮引数の型（スライスは、読むだけの仮引数にする） -/
def rollInput (c : Ctx) : R Ty := do if ← chance 1 7 then return .slice (← rollItemTy c) else rollParamTy c

/-- 固定長配列の型 -/
def rollArray (c : Ctx) : R Ty := do
  let n ← oneOf [2, 3, 4, 5, 8]
  -- 反復の中の初期化子の無い宣言は、今のコンパイラではゼロ値に戻らないので、長い配列はループの外だけで使う
  match ← weighted [(6, 0), (1, 1), (2, 2), (whenever (!(plainStructs c).isEmpty) 2, 3), (1, 4), (whenever (!c.inLoop) 2, 5)] with
  | 1 => return .arr (← oneOf [2, 3]) .str
  | 2 => return .arr (← oneOf [2, 3]) (.arr (← oneOf [2, 3, 4]) (.num (← rollTy)))
  | 3 => return .arr (← oneOf [2, 3]) (.obj (← oneOf (plainStructs c)))
  | 4 => return .arr (← oneOf [2, 3, 4]) (.real (← rollFloat))
  | 5 => return .arr (← oneOf [16, 20, 33]) (.num (← rollTy))
  | _ => return .arr n (.num (← rollTy))

/-- `0` から `5` までの数を、重ならないように分けた、2つから4つの `case` の値 -/
def rollLabels : R (List (List Int)) := do
  let mut rest : List Int := [0, 1, 2, 3, 4, 5]
  let mut cases : List (List Int) := []
  for _ in List.range ((← pick 3) + 2) do
    let mut vs : List Int := []
    for _ in List.range (← weighted [(3, 1), (2, 2), (1, 3)]) do
      if !rest.isEmpty then
        let v ← oneOf rest
        vs := vs ++ [v]
        rest := rest.filter (· != v)
    if !vs.isEmpty then cases := cases ++ [vs]
  return cases

/-! ## ループの条件

今のコンパイラは、条件で読む変数を、ループの中でポインタ越しにだけ書き換えると、条件を初めの値のまま使う。
条件には、アドレスを取った変数を使わず、条件に使った変数のアドレスは、そのループの中では取らない。
-/

/-- アドレスを取った変数を除く -/
def steady (c : Ctx) : R Ctx := do
  let aliased := (← get).aliased
  return { c with vars := c.vars.filter fun v => !aliased.contains v.root }

/-- 条件の式に現れる変数を、アドレスを取らないものにする -/
def pinned (c : Ctx) (es : List Expr) : List Var :=
  let used := es.flatMap fun e => (exprText c.ss e).splitToList fun ch => !(ch.isAlphanum || ch == '_')
  c.vars.map fun v => if used.contains v.root then { v with lend := false } else v

/-! ## 文 -/

mutual
  /-- `n` 個ほどの文と、そこで宣言した変数とラムダを加えた場所 -/
  partial def rollStmts (c : Ctx) : Nat → R (List Stmt × Ctx)
    | 0 => return ([], c)
    | n + 1 => do
      let (ss, c) ← rollStmt c
      let (rest, c) ← rollStmts c n
      return (ss ++ rest, c)
  /-- 内側のブロック -/
  partial def rollBody (c : Ctx) (n : Nat) : R (List Stmt) := do
    let (ss, c) ← rollStmts { c with depth := c.depth - 1 } n
    return ss ++ (← if ← chance 2 3 then note c else pure [])
  partial def rollStmt (c : Ctx) : R (List Stmt × Ctx) := do
    let nested (w : Nat) : Nat := whenever (c.depth > 0) w
    let out ← writable c
    if (out.filter fun v => leafy v.ty).isEmpty then declare c
    else match ← weighted [(5, 0), (9, 1), (nested 3, 2), (nested 3, 3), (nested 1, 4), (nested 1, 5), (whenever c.inLoop 1, 6), (whenever c.ret.isSome 1, 7), (whenever (!c.fns.isEmpty) 3, 8),
        (2, 9), (1, 10), (nested 2, 11), (1, 12), (whenever (!(taggedVars c).isEmpty) (nested 2), 13), (1, 14), (1, 15), (whenever c.generics 1, 16), (nested 1, 17), (1, 18), (1, 19), (whenever (!c.is.isEmpty) 1, 20)] with
      | 0 => declare c
      | 1 => only (← rollSimple c)
      | 2 => do
        -- 書く順に作る（アドレスを取った変数を、後の枝で使わないようにする）
        let go ← rollCond c 2
        let body ← rollBody c 3
        let other ← if ← chance 1 2 then rollBody c 2 else pure []
        only [.ite go body other]
      | 3 => rollLoop c
      | 4 => do
        let w ← fresh "w"
        let less ← oneOf [Stmt.upd (.var w) .sub .int (intLit 1), .upd (.var w) .shr .int (intLit 1), .step (.var w) .int false]
        let start := Expr.bin .band .int (← rollExpr c .int 1) (intLit 7)
        let go := Expr.cmp .gt .int (.get (.var w)) (intLit 0)
        let go ← if ← chance 1 4 then pure (.and go (← rollCond (← steady c) 1)) else pure go
        let c' := { c with vars := local_ w (.num .int) false :: pinned c [go], inLoop := true }
        return ([.decl w (.num .int) (some start), .wh go (less :: (← rollBody c' 3))], { c with vars := local_ w (.num .int) false :: c.vars })
      | 5 => do
        let c' := { c with inLoop := false }
        let e := Expr.bin .mod .int (.bin .band .int (← rollExpr c .int 1) (intLit 31)) (intLit 6)
        let cases ← (← rollLabels).mapM fun (vs : List Int) => do return (vs, ← rollBody c' 2)
        only [.switch .int e cases (← rollBody c' 1)]
      | 6 => only [.ite (← rollCond c 1) [← oneOf [.brk, .cont]] []]
      | 7 => do
        let e ← match c.ret with | some (some t) => some <$> rollSame c t 1 | _ => pure none
        only [.ite (← rollCond c 1) [.ret e] []]
      | 8 => rollCall c (← oneOf c.fns)
      | 9 => rollList c
      | 10 => do
        -- ポインタの宣言（この後、元の変数へは直接代入しない）
        let out := (← lendable c).filter fun v => leafy v.ty
        if out.isEmpty then return ← declare c
        let v ← oneOf out
        let found ← if isScalar v.ty || (← chance 1 2) then find c [v] isScalar else some <$> rollPart c v
        let some (p, t) := found | declare c
        if isCell t || (match t with | .arr _ _ | .tagged _ => true | _ => false) then return ← declare c
        let q ← fresh "p"
        hold p
        return ([.decl q (.ptr t) (some (.addr p))], { c with vars := { place := .deref (.var q), root := q, ty := t } :: c.vars })
      | 11 => do
        let aliased := (← get).aliased
        let vs := c.vars.filter fun v => v.near && v.root != "self" && !aliased.contains v.root && (match v.place, v.ty with | .var _, .arr _ _ | .var _, .slice _ => true | _, _ => false)
        if vs.isEmpty then return ← only (← rollSimple c)
        let v ← oneOf vs
        let e := match v.ty with | .arr _ e | .slice e => e | t => t
        let x ← fresh "e"
        let fixed := c.vars.map fun (u : Var) => if u.root == v.root then { u with free := false } else u
        let item := match e with | .arr _ _ => [] | _ => [local_ x e]
        only [.forIn x e v.place (← rollBody { c with vars := item ++ fixed, inLoop := true } 3)]
      | 12 => do
        let [st] ← rollSimple c | only []
        only [.defer st]
      | 13 => do
        let v ← oneOf (taggedVars c)
        let .tagged e := v.ty | only []
        let vs := (c.es.lookup e).getD []
        let whole ← chance 1 2
        let vs := if whole then vs else vs.take (vs.length - 1)
        let cases ← vs.mapM fun (name, u) => do
          match u with
          | none => return (name, none, ← rollBody c 2)
          | some u => do
            let x ← fresh "w"
            return (name, some x, ← rollBody { c with vars := local_ x u false :: c.vars } 2)
        let other ← if whole then pure none else some <$> rollBody c 1
        only [.arms (.get v.place) e cases other]
      | 14 => do
        let f ← fresh "l"
        -- 配列の仮引数は、ラムダには書けない（構文エラーになる）
        let params ← (List.range ((← pick 2) + 1)).mapM fun _ => do
          let t ← rollParamTy c
          return (← fresh "a", match t with | .arr _ e | .slice e => e | t => t)
        let ret ← weighted [(4, Ty.num .int), (1, .num .long), (1, .bool), (1, .str), (1, .real .double)]
        let seen := c.vars.filter fun v => v.root != "self"
        let body ← rollValue { c with vars := params.map (fun (x, t) => local_ x t false) ++ seen, pures := [], generics := false } ret 2
        return ([.lambda f params body], { c with pures := { name := f, closure := true, params, ret, body } :: c.pures })
      | 15 => do
        let some (p, t) ← find c (readable c) isPlain | only []
        let some (q, u) ← find c (readable c) isPlain | only []
        only [.print [showable p t, showable q u]]
      | 16 => do
        let out := (← lendable c).filter fun v => !isScalar v.ty && leafy v.ty
        if out.isEmpty then return ← only (← rollSimple c)
        let (p, t) ← rollPart c (← oneOf out)
        let some (q, _) ← find c out (· == t) | only []
        if (match t with | .arr _ _ | .tagged _ => true | _ => false) then return ← only (← rollSimple c)
        hold p
        hold q
        only [.call .drop s!"swap{c.tag}" [.addr p, .addr q]]
      | 18 => do
        let x ← fresh "c"
        let t ← weighted [(6, Ty.num (← rollTy)), (1, .bool), (1, .str), (1, .real (← rollFloat))]
        let e ← match t with | .num s => rollLit s | .bool => do pure (.tf (← chance 1 2)) | .real s => rollFloatLit s | _ => do pure (.str (← rollWord))
        -- 前の呼び出しの値が残ることが結果に表れるように、通るたびに書き換える
        let next ← match t with
          | .num s => do if ← chance 1 2 then pure [Stmt.step (.var x) s (← chance 1 2)] else pure [.upd (.var x) (← oneOf [.add, .sub, .bxor]) s (.lit s (Int.ofNat (← pick 9) + 1))]
          | .real s => do pure [.updf (.var x) .add s (.flit s (Int.ofNat (← pick 7) + 1))]
          | .bool => pure [.set (.var x) (.not (.get (.var x)))]
          | _ => pure []
        return (.static x t e :: next, { c with vars := local_ x t :: c.vars })
      | 19 => do
        let some (p, _) ← find c out (· == .str) | declare c
        spend c p
        only [.append p (← rollStr c 0)]
      | 20 => do
        let (i, _) ← oneOf c.is
        let x ← fresh "n"
        return ([.decl x (.iface i) (some (← rollSame c (.iface i) 0))], { c with vars := local_ x (.iface i) false :: c.vars })
      | _ => only [.block (← rollBody c 3)]
  where
    only (ss : List Stmt) : R (List Stmt × Ctx) := return (ss, c)
  /-- スライスの宣言、`push`、`pop`、要素への代入 -/
  partial def rollList (c : Ctx) : R (List Stmt × Ctx) := do
    let xs := (sliceVars c).filter (·.free)
    if xs.isEmpty || (← chance 1 4) then
      let x ← fresh "xs"
      let t ← rollItemTy c
      let items ← (List.range (← pick 4)).mapM fun _ => rollSame c t 0
      return ([.decl x (.slice t) (some (.agg (.slice t) items))], { c with vars := local_ x (.slice t) :: c.vars })
    let v ← oneOf xs
    let .slice t := v.ty | return ([], c)
    match ← pick 4 with
    | 0 => return ([.ite (.cmp .gt .int (.len v.place) (intLit 1)) [.pop v.place] []], c)
    | 1 => do
      let k ← pick 3
      let some (p, u) ← descend c (fun u => isScalar u || u == t) (.idx v.place (intLit k)) t | return ([], c)
      return ([.ite (.cmp .gt .int (.len v.place) (intLit k)) [.set p (← rollSame c u 1)] []], c)
    | _ => return ([.push v.place (← rollSame c t 1)], c)
  /-- 代入、複合代入、`++`（入れ子の無い文） -/
  partial def rollSimple (c : Ctx) : R (List Stmt) := do
    let out ← writable c
    let some (p, t) ← find c out isScalar | return []
    spend c p
    let set : R (List Stmt) := do return [.set p (← rollValue c t 2)]
    match ← weighted [(6, 0), (4, 1), (2, 2), (2, 3)], t with
    | 1, .num s => do
      let o ← weighted [(4, BinOp.add), (3, .sub), (2, .mul), (2, .bxor), (1, .band), (1, .bor), (1, .shl), (1, .shr), (1, .div), (1, .mod)]
      let e ← match o with
        | .div | .mod => pure (.lit s (Int.ofNat (← pick 9) + 1))
        | .shl | .shr => pure (.lit s (← pick s.width))
        | _ => rollExpr c s 1
      return [.upd p o s e]
    | 1, .real s => do
      let o ← weighted [(3, BinOp.add), (3, .sub), (1, .mul), (1, .div)]
      let e ← match o with
        | .mul | .div => do pure (Expr.flit s (Int.ofNat (← pick 7) + 1))
        | _ => rollReal c s 1
      return [.updf p o s e]
    | 2, .num s => do
      -- ジェネリック構造体のフィールドの先への `++` は、今のコンパイラが捨てるので、`+= 1` にする
      let inside := (match p with | .fld (.var _) _ => false | _ => true) && out.any fun v => v.root == rootOf p && isCell v.ty
      if inside then return [.upd p .add s (.lit s 1)]
      return [.step p s (← chance 1 2)]
    | 3, _ => do
      let vs := out.filter fun v => !isScalar v.ty
      if vs.isEmpty then return ← set
      let (p, t) ← rollPart c (← oneOf vs)
      -- self の全体への代入は書かない（今のコンパイラは、診断なしに捨てる）
      if let .var "self" := p then set else return [.set p (← rollSame c t 1)]
    | _, _ => set
  /-- 変数の宣言 -/
  partial def declare (c : Ctx) : R (List Stmt × Ctx) := do
    let blank ← chance 1 4
    let (stem, t) ← kind
    let x ← fresh stem
    let e ← match ← pick 6, t with
      | 0, .num s => rollSelect s
      | _, _ => rollSame c t 2
    return ([.decl x t (if isLong t || (!c.inLoop && blank && !isScalar t && blankable c.ss 8 t) then none else some e)], { c with vars := local_ x t :: c.vars })
  where
    kind : R (String × Ty) := do
      match ← weighted [(6, 0), (1, 1), (2, 2), (3, 3), (whenever (!c.ss.isEmpty) 2, 4), (whenever (!c.es.isEmpty) 2, 5), (2, 6)] with
      | 1 => return ("b", .bool)
      | 2 => return ("t", .str)
      | 3 => return ("a", ← rollArray c)
      | 4 => return ("s", .obj (← oneOf c.ss).1)
      | 5 => return ("o", .tagged (← oneOf c.es).1)
      | 6 => return ("d", .real (← rollFloat))
      | _ => return ("v", .num (← rollTy))
    /-- 式の形の `match` -/
    rollSelect (s : IntTy) : R Expr := do
      let vs := (taggedVars c).filter fun v => match v.place with | .var _ => true | _ => false
      if vs.isEmpty then return ← rollExpr c s 2
      let v ← oneOf vs
      let .tagged e := v.ty | rollExpr c s 2
      let cases ← ((c.es.lookup e).getD []).mapM fun (name, u) => do
        match u with
        | none => return ((name, ""), ← rollExpr { c with pures := [] } s 1)
        | some u => do
          let x ← fresh "w"
          return ((name, x), ← rollExpr { c with pures := [], vars := local_ x u false :: c.vars } s 1)
      return .pick v.place e (cases.map (·.1)) (cases.map (·.2))
  partial def rollLoop (c : Ctx) : R (List Stmt × Ctx) := do
    let i ← fresh "i"
    let t ← weighted [(6, IntTy.int), (1, .uint), (1, .long), (1, .utiny), (1, .short)]
    -- 配列の全ての要素を回るループも作る
    let sizes := c.vars.filterMap fun v => match v.ty with | .arr n _ => if n ≥ 4 then some n else none | _ => none
    let n ← if !sizes.isEmpty && (← chance 1 3) then oneOf sizes else do pure ((← pick 8) + 1)
    let up ← chance 3 4
    let by_ ← oneOf [1, 1, 1, 2, 3]
    let exact := n > 8 || (← chance 2 3)
    let bound ← if exact then pure (Expr.lit t n) else pure (.bin .band t (← rollExpr (← steady c) t 1) (.lit t 7))
    let counter := local_ i (.num t) false (if up then (if exact then n else 7) else 0)
    let also ← if ← chance 1 5 then some <$> rollCond { c with vars := counter :: (← steady c).vars } 1 else pure none
    let body ← rollBody { c with vars := counter :: pinned c (bound :: also.toList), inLoop := true } 3
    return ([if up then .loop i t (.lit t 0) .lt bound also by_ body else .loop i t bound .gt (.lit t 0) also (if t.signed then -by_ else -1) body], c)
  /-- 関数かメソッドの呼び出し -/
  partial def rollCall (c : Ctx) (f : Fn) : R (List Stmt × Ctx) := do
    let out ← lendable c
    let mut args : List Expr := []
    let mut held : List Place := []
    for (x, t) in f.params do
      match t with
      | .ptr u => do
        let some (p, _) ← find c out (· == u) | return ([], c)
        args := args ++ [.addr p]
        held := p :: held
      | .num s => args := args ++ [← if x == "rest" then do pure (Expr.bin .band s (← rollExpr c s 1) (.lit s 7)) else rollExpr c s 1]
      | _ => args := args ++ [← rollSame c t 1]
    let mut make : Dst → Stmt := fun d => .call d f.name args
    if let some s := f.self then
      let some (p, _) ← find c (out.filter fun v => !held.any fun p => rootOf p == v.root) (· == .obj s) | return ([], c)
      make := fun d => .invoke d p f.name args
    for p in held do hold p
    match f.ret with
    | none => return ([make .drop], c)
    | some t => do
      let r ← fresh "r"
      -- `Option` を返す関数の中では、`?` で中の値を取り出す
      if let some (some (.tagged e)) := c.ret then
        if t == .tagged e && isOption e && f.self.isNone && (← chance 1 2) then
          if let some (_, some u) := ((c.es.lookup e).getD []).head? then
            return ([.try_ r u f.name args], { c with vars := local_ r u :: c.vars })
      return ([make (.decl r t)], { c with vars := local_ r t :: c.vars })
end

end CmVerify.Gen.Imp
