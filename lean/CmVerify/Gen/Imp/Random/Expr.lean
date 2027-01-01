import CmVerify.Gen.Imp.Random.State

/-!
# 疑似乱数で式を作る
-/

namespace CmVerify.Gen.Imp

open CmVerify.Spec
open CmVerify.Spec.Imp

def rollTy : R IntTy := weighted [(5, .int), (2, .uint), (2, .long), (1, .ulong), (1, .short), (1, .ushort), (1, .tiny), (1, .utiny)]
def rollFloat : R Float.FloatTy := weighted [(2, .double), (1, .float)]

def rollLit (t : IntTy) : R Expr := do
  let k ← pick 12
  let v : Int ←
    if k < 7 then pure (Int.ofNat (← pick 10))
    else if k == 7 then do let v ← pick 9; pure (if t.signed then -(Int.ofNat v + 1) else 1)
    else if k == 8 then pure t.maxVal
    else if k == 9 then pure (if t.signed then t.minVal + 1 else t.maxVal - 1)
    else if k == 10 then pure (2 ^ (← pick (t.width - 1)))
    else pure (Int.ofNat (← pick 1000003) % (t.maxVal + 1))
  return .lit t v

def rollFloatLit (t : Float.FloatTy) : R Expr := do return .flit t (Int.ofNat (← pick 48) - 8)

def rollWord : R String := do
  let n ← pick 4
  return String.ofList (← (List.range n).mapM fun _ => oneOf ['a', 'b', 'k', 'x', 'z', 'Q'])

/-- 整数と `bool` の型をそろえる -/
def castTo (dst : IntTy) (src : Ty) (e : Expr) : Expr := match src with
  | .num t => if t == dst then e else .cast t dst e
  | .real t => if dst == .long then .ftoi t .long e else .cast .long dst (.ftoi t .long e)
  | _ => .ofBool dst e

/-- 場所の値を、整数として読む（文字列は長さを、小数は4倍した値を読む） -/
def readAs (dst : IntTy) (p : Place) : Ty → Expr
  | .str => castTo dst (.num .int) (.len p)
  | .real t => castTo dst (.real t) (.fbin .mul t (.get p) (.flit t 16))
  | t => castTo dst t (.get p)

/-- 出力する式にする（`bool` は数に直す。今のコンパイラは、構造体から読んだ `bool` を、別の値に出力することがある） -/
def showable (p : Place) (t : Ty) : Expr := match t with
  | .bool => .ofBool .int (.get p)
  | .num _ | .str => .get p
  | _ => readAs .long p t

mutual
  partial def rollExpr (c : Ctx) (t : IntTy) (d : Nat) : R Expr := do
    if d == 0 then rollAtom c t
    else match ← weighted [(3, 0), (6, 1), (1, 2), (1, 3), (1, 4), (1, 5), (1, 6), (whenever (!c.pures.isEmpty) 2, 7), (1, 8)] with
      | 0 => rollAtom c t
      | 1 => do
        let o ← weighted [(4, BinOp.add), (3, .sub), (2, .mul), (1, .div), (1, .mod), (1, .band), (1, .bor), (2, .bxor), (1, .shl), (1, .shr)]
        let a ← rollExpr c t (d - 1)
        let b ← match o with
          | .div | .mod => if ← chance 1 2 then pure (.lit t (Int.ofNat (← pick 9) + 1)) else pure (.bin .add t (.bin .band t (← rollExpr c t (d - 1)) (.lit t 7)) (.lit t 1))
          | .shl | .shr => if ← chance 2 3 then pure (.lit t (← pick t.width)) else pure (.bin .band t (← rollExpr c t (d - 1)) (.lit t (t.width - 1)))
          | _ => rollExpr c t (d - 1)
        return .bin o t a b
      | 2 => return .un (← oneOf [.neg, .bnot]) t (← rollExpr c t (d - 1))
      | 3 => return .cond (← rollCond c (d - 1)) (← rollExpr c t (d - 1)) (← rollExpr c t (d - 1))
      | 4 => do let s ← rollTy; return castTo t (.num s) (← rollExpr c s (d - 1))
      | 5 => return .ofBool t (← rollCond c (d - 1))
      | 6 => do
        -- スライスの要素は、長さを確かめてから読む
        let xs := sliceVars c
        if xs.isEmpty then return ← rollAtom c t
        let v ← oneOf xs
        let .slice e := v.ty | rollAtom c t
        if ← chance 1 2 then return castTo t (.num .int) (.len v.place)
        let k ← pick 4
        let some (p, u) ← descend c isScalar (.idx v.place (intLit k)) e | rollAtom c t
        return .cond (.cmp .gt .int (.len v.place) (intLit k)) (readAs t p u) (← rollLit t)
      | 7 => do
        match ← rollPure c fun r => isNum r || r == .bool with
        | some (e, r) => return castTo t r e
        | none => rollAtom c t
      | _ => do
        let vs := (taggedVars c).filter fun v => match v.place, v.ty with | .var _, .tagged "Option<int>" => true | _, _ => false
        if vs.isEmpty then return ← rollAtom c t
        return castTo t (.num .int) (.orElse (← oneOf vs).place (← rollLit .int))
  partial def rollAtom (c : Ctx) (t : IntTy) : R Expr := do
    if ← chance 1 4 then rollLit t
    else match ← find c (readable c) isScalar with
      | some (p, s) => return readAs t p s
      | none => rollLit t
  /-- 小数の式 -/
  partial def rollReal (c : Ctx) (t : Float.FloatTy) (d : Nat) : R Expr := do
    match ← weighted [(2, 0), (3, 1), (whenever (d > 0) 5, 2), (1, 3), (whenever (d > 0) 1, 4), (whenever (!c.pures.isEmpty) 1, 5)] with
    | 1 => do
      match ← find c (readable c) (fun u => match u with | .real _ => true | _ => false) with
      | some (p, .real s) => return if s == t then .get p else .ftof s t (.get p)
      | _ => rollFloatLit t
    | 2 => do
      let o ← weighted [(3, BinOp.add), (3, .sub), (2, .mul), (1, .div)]
      let b ← match o with
        | .div => do pure (Expr.flit t (Int.ofNat (← pick 12) + 1))
        | _ => rollReal c t (d - 1)
      return .fbin o t (← rollReal c t (d - 1)) b
    | 3 => do
      let s ← rollTy
      return .itof s t (← rollAtom c s)
    | 4 => return .cond (← rollCond c 0) (← rollReal c t (d - 1)) (← rollReal c t (d - 1))
    | 5 => do
      match ← rollPure c (· == .real t) with
      | some (e, _) => return e
      | none => rollFloatLit t
    | _ => rollFloatLit t
  partial def rollCond (c : Ctx) (d : Nat) : R Expr := do
    match ← weighted [(3, 0), (1, 1), (1, 2), (1, 3), (1, 4), (1, 5), (whenever (!c.pures.isEmpty) 1, 6), (1, 7), (5, 8), (1, 9)] with
    | 1 => return .and (← rollCond c (d - 1)) (← rollCond c (d - 1))
    | 2 => return .or (← rollCond c (d - 1)) (← rollCond c (d - 1))
    | 3 => return .not (← rollCond c (d - 1))
    | 4 => do
      match ← find c (readable c) (· == .bool) with
      | some (p, _) => return .get p
      | none => rollCompare c
    | 5 => return .scmp (← oneOf [.eq, .ne, .lt, .le, .gt, .ge]) (← rollStr c 0) (← rollStr c 0)
    | 6 => do
      match ← rollPure c (· == .bool) with
      | some (e, _) => return e
      | none => rollCompare c
    | 7 => do
      -- ジェネリックenumのバリアントの名前は、`==` の右に書けないので、変数どうしを比べる
      let some (p, t) ← find c c.vars (comparable c) | return ← rollCompare c
      -- 同じ変数どうしは、いつも等しいので、別の変数と比べる
      let others := { c with vars := c.vars.filter fun v => v.root != rootOf p }
      if let .tagged e := t then
        if isOption e then
          match ← find others others.vars (· == t) with
          | some (q, _) => return .same (.get p) (.get q)
          | none => return ← rollCompare c
      return .same (.get p) (← rollSame others t 0)
    | 9 => do
      let vs := (taggedVars c).filter fun v => match v.place, v.ty with | .var _, .tagged e => isOption e | _, _ => false
      if vs.isEmpty then return ← rollCompare c
      return .isSome (← oneOf vs).place
    | 8 => rollCompare c
    | _ => do
      let t ← rollTy
      return .cmp (← oneOf [.eq, .ne, .lt, .le, .gt, .ge]) t (← rollExpr c t (d - 1)) (← rollExpr c t (d - 1))
  /-- 変数と、小さい数か別の変数を比べる -/
  partial def rollCompare (c : Ctx) : R Expr := do
    let o ← weighted [(1, CmpOp.eq), (2, .ne), (3, .lt), (2, .le), (3, .gt), (2, .ge)]
    match ← find c (readable c) (fun t => isNum t || (match t with | .real _ => true | _ => false)) with
    | some (p, .num t) => return .cmp o t (.get p) (← if ← chance 1 2 then pure (.lit t (← pick 12)) else rollAtom c t)
    | some (p, .real t) => return .fcmp o t (.get p) (← rollReal c t 0)
    | _ => return .tf (← chance 1 2)
  partial def rollStr (c : Ctx) (d : Nat) : R Expr := do
    match ← weighted [(2, 0), (4, 1), (2, 2), (whenever (d > 0) 3, 3), (whenever (!c.pures.isEmpty) 1, 4), (whenever (d > 0) 1, 5)] with
    | 1 => do
      match ← find c (readable c) (· == .str) with
      | some (p, _) => return .get p
      | none => return .str (← rollWord)
    | 2 => do
      match ← find { c with vars := [] } (readable c) (fun t => isNum t || t == .str) with
      | some (p, _) => return .embed (← rollWord) p (← rollWord)
      | none => return .str (← rollWord)
    | 3 => return .cat (← rollStr c (d - 1)) (← rollStr c 0)
    | 4 => do
      match ← rollPure c (· == .str) with
      | some (e, _) => return e
      | none => return .str (← rollWord)
    | 5 => return .cond (← rollCond c 0) (← rollStr c 0) (← rollStr c 0)
    | _ => return .str (← rollWord)
  /-- 型の値を作る式 -/
  partial def rollValue (c : Ctx) (t : Ty) (d : Nat) : R Expr := do
    match t with
    | .num s => rollExpr c s d
    | .real s => rollReal c s d
    | .bool => rollCond c d
    | .str => rollStr c d
    | .arr n e => return .agg t (← (List.range n).mapM fun _ => rollValue c e 0)
    | .obj s => do
      let fs := (c.ss.lookup s).getD []
      return .agg t (← fs.mapM fun f => rollValue c f.2 0)
    | .tagged e => do
      let (v, u) ← oneOf ((c.es.lookup e).getD [])
      match u with
      | none => return .mk e v []
      | some u => return .mk e v [← rollSame c u 0]
    | .iface _ | .slice _ => rollSame c t d
    | _ => return .agg t []
  /-- 同じ型の値（変数か、その一部を読む。見つからなければ、値を作る） -/
  partial def rollSame (c : Ctx) (t : Ty) (d : Nat) : R Expr := do
    if isScalar t then return ← rollValue c t d
    -- メソッドの中の self の全体は、値として写さない（今のコンパイラは、レシーバのアドレスを使う）
    let vars := c.vars.filter fun v => v.root != "self" || v.ty != t
    let same (u : Ty) : Bool := u == t
    match t with
    | .iface i => do
      if ← chance 1 3 then
        if let some (p, _) ← find c vars same then return .get p
      let s ← oneOf ((c.is.lookup i).getD [])
      return .wrap i s (← rollSame c (.obj s) 0)
    | .slice e => do
      -- 固定長配列は、スライスの仮引数にも渡す
      if ← chance 3 4 then
        if let some (p, _) ← find c vars (fun u => same u || (match u with | .arr _ e' => e == e' | _ => false)) then return .get p
      return .agg t (← (List.range ((← pick 3) + 1)).mapM fun _ => rollSame c e 0)
    | _ => do
      -- ジェネリック関数には、固定長配列を渡さない（今のコンパイラは、ポインタとして扱う）
      let general := c.generics && d > 0 && (match t with | .arr _ _ => false | _ => true)
      match ← weighted [(6, 0), (2, 1), (whenever general 2, 2), (whenever (!c.pures.isEmpty) 1, 3), (whenever (d > 0) 1, 4)] with
      | 1 => rollValue c t 0
      | 2 => do
        let some (p, _) ← find c vars same | rollValue c t 0
        let some (q, _) ← find c vars same | rollValue c t 0
        if ← chance 1 3 then return .call s!"keep{c.tag}" ["x"] (.get (.var "x")) [.get p]
        return .call s!"choose{c.tag}" ["b", "x", "y"] (.cond (.get (.var "b")) (.get (.var "x")) (.get (.var "y"))) [← rollCond c 1, .get p, .get q]
      | 3 => do
        match ← rollPure c same with
        | some (e, _) => return e
        | none => rollValue c t 0
      | 4 => do
        let some (p, _) ← find c vars same | rollValue c t 0
        let some (q, _) ← find c vars same | rollValue c t 0
        return .cond (← rollCond c 0) (.get p) (.get q)
      | _ => do
        match ← find c vars same with
        | some (p, _) => return .get p
        | none => rollValue c t 0
  /-- 条件に合う型を返す関数の呼び出し -/
  partial def rollPure (c : Ctx) (want : Ty → Bool) : R (Option (Expr × Ty)) := do
    let ps := c.pures.filter fun p => want p.ret
    if ps.isEmpty then return none
    let p ← oneOf ps
    let on ← match p.self, p.iface with | some s, _ => find c c.vars (· == .obj s) | _, some i => find c c.vars (· == .iface i) | _, _ => pure none
    if (p.self.isSome || p.iface.isSome) && on.isNone then return none
    let c := { c with pures := [] }
    let args ← p.params.mapM fun (_, t) => rollSame c t 0
    let names := p.params.map (·.1)
    let e : Expr := match on with
      | some (q, _) => if p.iface.isSome then .dyn q p.name names (p.table.map (·.1)) (p.table.map (·.2)) args else .meth q p.name names p.body args
      | none => if p.closure then .clos p.name names p.body args else .call p.name names p.body args
    return some (e, p.ret)
  /-- 長さ `n` の配列の添字 -/
  partial def rollIndex (c : Ctx) (n : Nat) : R Expr := do
    let counters := c.vars.filter fun v => v.below > 0 && v.below ≤ n
    if !counters.isEmpty && (← chance 3 4) then
      let v ← oneOf counters
      return castTo .int v.ty (.get v.place)
    if c.vars.isEmpty || (← chance 1 2) then return intLit (← pick n)
    let e ← rollAtom c .int
    return if [2, 4, 8, 16].contains n then .bin .band .int e (intLit (n - 1)) else .bin .mod .int (.bin .band .int e (intLit 63)) (intLit n)
  /-- 条件に合う型の場所を、変数の中から探す -/
  partial def find (c : Ctx) (vs : List Var) (want : Ty → Bool) : R (Option (Place × Ty)) := do
    for _ in List.range 10 do
      if vs.isEmpty then return none
      let v ← oneOf vs
      if let some r ← descend c want v.place v.ty then return some r
    return none
  partial def descend (c : Ctx) (want : Ty → Bool) (p : Place) (t : Ty) : R (Option (Place × Ty)) := do
    if want t then return some (p, t)
    match t with
    | .arr n e => descend c want (.idx p (← rollIndex c n)) e
    | .obj s => do
      let (f, u) ← oneOf ((c.ss.lookup s).getD [])
      descend c want (.fld p f) u
    | _ => return none
end

/-- 変数の中の、固定長配列、構造体、値を持つenumの場所（途中で止まる） -/
partial def rollPart (c : Ctx) (v : Var) : R (Place × Ty) := go v.place v.ty
where
  go (p : Place) (t : Ty) : R (Place × Ty) := do
    if ← chance 1 2 then return (p, t)
    match t with
    | .arr n e => if isScalar e then return (p, t) else go (.idx p (← rollIndex c n)) e
    | .obj s => do
      match (((c.ss.lookup s).getD []).filter fun f => !isScalar f.2) with
      | [] => return (p, t)
      | fs => let (f, u) ← oneOf fs; go (.fld p f) u
    | _ => return (p, t)

end CmVerify.Gen.Imp
