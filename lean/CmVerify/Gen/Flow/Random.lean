import CmVerify.Gen.Flow
import CmVerify.Str

/-!
# 制御の流れのプログラムを、疑似乱数で作る

使う構文の種類（`Grammar`）を選んで、小さい関数を作る。

- 変数の名前は、関数の中で重ならない（Cmは、見えている変数と同じ名前の宣言を拒否する）
- ループの回数を決める変数へは、本体の中で代入しない（必ず終わる）
- 通ったブロックが分かるように、入れ子のブロックの先頭で、番号の行を出す
- 評価できないプログラム（`int` のあふれなど）、出力が長すぎるもの、どの入力でも同じ出力になるものは捨てる
-/

namespace CmVerify.Gen.Flow

open CmVerify.Spec.Flow

/-! ## 疑似乱数 -/

/-- 疑似乱数の種と、次に使う名前の番号 -/
structure Rng where
  seed : Nat
  next : Nat := 0
  deriving Inhabited

abbrev R := StateM Rng

/-- `0` から `n - 1` までの数 -/
def pick (n : Nat) : R Nat := modifyGet fun g =>
  let s := lcgNext g.seed
  ((s / 2 ^ 24) % max n 1, { g with seed := s })

/-- `den` 回に `num` 回の割合で真になる -/
def chance (num den : Nat) : R Bool := do pure ((← pick den) < num)

/-- まだ使っていない名前 -/
def fresh (stem : String) : R String := modifyGet fun g => (s!"{stem}{g.next}", { g with next := g.next + 1 })

/-- 並びの中の1つ -/
def oneOf [Inhabited α] (xs : List α) : R α := do pure (xs.getD (← pick xs.length) default)

/-- 重みに従って1つを選ぶ -/
def weighted [Inhabited α] (xs : List (Nat × α)) : R α := oneOf (xs.flatMap fun (w, x) => List.replicate w x)

/-! ## 作るものの種類 -/

/-- 使う構文 -/
structure Grammar where
  ternary : Bool := false
  loops : Bool := false
  switches : Bool := false
  arms : Bool := false
  defers : Bool := false
  /-- 値を出力する関数 `say` の呼び出しを、式の中に入れる -/
  calls : Bool := false
  /-- 途中の `return` -/
  early : Bool := false
  /-- `for-in` の反復の対象に、配列リテラルの他の書き方も使う -/
  forms : Bool := false
  /--
  式形式の `match`。
  今のコンパイラが誤る形を避けるため、判別式に三項演算子を書かず、条件、三項演算子の枝、アームの値の中には置かない（その形は、別の検査で確かめる）。
  -/
  selects : Bool := false
  /-- `?` 演算子（関数は `Option` か `Result` を返す） -/
  attempts : Bool := false
  /-- `must` のブロック -/
  musts : Bool := false
  deriving Inhabited

/-- 文を作る場所 -/
structure Ctx where
  /-- 読める変数 -/
  vars : List String
  /-- 代入してよい変数 -/
  muts : List String
  inLoop : Bool := false
  /-- `switch` の `case` の直下（`break` を書かない） -/
  inCase : Bool := false
  /-- 入れてよいブロックの段数 -/
  depth : Nat
  /-- 入れてよいループの段数 -/
  loops : Nat := 2
  /-- 関数の戻り値の型 -/
  kind : Kind := .int
  deriving Inhabited

/-! ## `?` 演算子を付けて呼び出す関数 -/

/-- 戻り値の型ごとの、関数の名前（同じプログラムに、`Option` を返すものと `Result` を返すものを置けるようにする） -/
def helperName (stem : String) (kind : Kind) : String := s!"{stem}_{if kind == .option then "option" else "result"}"

/-- 奇数で失敗し、偶数では3を引いた値を返す関数 -/
def even (kind : Kind) : Fn :=
  { name := helperName "even" kind, params := ["v"], kind
    body := [.branch [(.bin .ne (.bin .mod (.var "v") (.lit 2)) (.lit 0), [.fail (.var "v")])] none, .ret (some (.bin .sub (.var "v") (.lit 3)))] }

/-- 値を出力し、大きい値で失敗する関数 -/
def small (kind : Kind) : Fn :=
  { name := helperName "small" kind, params := ["v"], kind
    body := [.print "small" (.var "v"), .branch [(.bin .gt (.var "v") (.lit 6), [.fail (.lit 77)])] none, .ret (some (.var "v"))] }

/-! ## 式 -/

/-- 小さい整数のリテラル -/
def smallLit : R Expr := do pure (.lit ((← pick 21 : Nat) - 10 : Int))

/-- 変数かリテラル -/
def leaf (c : Ctx) : R Expr := do
  if c.vars.isEmpty || (← chance 1 4) then smallLit else pure (.var (← oneOf c.vars))

/-- 重ならないパターンの並び（`0` から `11` までの値を使う） -/
def patGroups (n : Nat) : R (List (List Pat)) := do
  let mut start := 0
  let mut out := []
  for _ in [0:n] do
    start := start + (← pick 2)
    match ← pick 3 with
    | 0 =>
      out := out ++ [[Pat.one start]]
      start := start + 1
    | 1 =>
      let width := 1 + (← pick 3)
      out := out ++ [[Pat.range start (start + width)]]
      start := start + width + 1
    | _ =>
      out := out ++ [[Pat.one start, .one (start + 2)]]
      start := start + 3
  pure out

mutual

/-- 整数の式 -/
partial def intExpr (g : Grammar) (c : Ctx) : Nat → R Expr
  | 0 => leaf c
  | d + 1 => do
    let kinds := [(2, 0), (3, 1), (2, 2), (1, 3), (2, 4)] ++ (if g.ternary then [(3, 5)] else []) ++ (if g.calls then [(3, 6)] else []) ++
      (if g.selects then [(4, 7)] else []) ++ (if g.attempts then [(3, 8)] else [])
    match ← weighted kinds with
    | 1 => pure (.bin .add (← intExpr g c d) (← leaf c))
    | 2 => pure (.bin .sub (← leaf c) (← intExpr g c d))
    | 3 => pure (.bin .mul (← intExpr g c d) (.lit (2 + (← pick 3))))
    | 4 => pure (.bin .mod (← intExpr g c d) (.lit (2 + (← pick 6))))
    | 5 =>
      let g' := { g with selects := false }
      pure (.cond (← boolExpr g' c d) (← intExpr g' c d) (← intExpr g' c d))
    | 6 => pure (saying (← pick 90) (← intExpr g c d))
    | 7 =>
      let g' := { g with selects := false }
      let arms ← (← patGroups (1 + (← pick 2))).mapM fun ps => do
        let guarded ← if ← chance 1 3 then some <$> boolExpr g' c 0 else pure none
        pure (Head.pats ps, guarded, ← intExpr g' c (min d 1))
      let m ← fresh "m"
      let c' := { c with vars := m :: c.vars }
      let bound := (Head.bind m, some (← boolExpr g' c' 0), ← intExpr g' c' (min d 1))
      let arms := if ← chance 1 2 then arms ++ [bound] else arms
      pure (.select (← intExpr { g' with ternary := false } c d) (arms ++ [(.any, none, ← leaf c)]))
    | 8 => pure (.attempt (helperName (← oneOf ["even", "small"]) c.kind) [← intExpr g c d])
    | _ => leaf c

/-- 真偽の式 -/
partial def boolExpr (g : Grammar) (c : Ctx) : Nat → R Expr
  | 0 => compare 0
  | d + 1 => do
    match ← weighted [(4, 0), (2, 1), (2, 2), (1, 3)] with
    | 1 => pure (.and (← boolExpr g c d) (← boolExpr g c d))
    | 2 => pure (.or (← boolExpr g c d) (← boolExpr g c d))
    | 3 => pure (.not (← boolExpr g c d))
    | _ => compare d
where
  compare (d : Nat) : R Expr := do
    let o ← oneOf [Op.eq, .ne, .lt, .le, .gt, .ge]
    let left ← match d with
      | 0 => leaf c
      | _ => intExpr { g with ternary := false, selects := false } c 1
    pure (.bin o left (← leaf c))

end

/-! ## 文 -/

mutual

/-- `n` 個の文（先の文で宣言した変数は、後の文で使える） -/
partial def stmts (g : Grammar) (c : Ctx) (n : Nat) : R (List Stmt) := do
  if n == 0 then pure []
  else
    let (s, c') ← stmt g c
    pure (s ++ (← stmts g c' (n - 1)))

/-- 入れ子のブロックの中身 -/
partial def body (g : Grammar) (c : Ctx) : R (List Stmt) := do
  let tag ← fresh "at"
  let inner ← stmts g { c with depth := c.depth - 1 } (1 + (← pick 2))
  let jumps := (if c.inLoop then [(3, Stmt.cont)] ++ (if c.inCase then [] else [(3, .brk)]) else [])
  let last ←
    if g.early && (← chance 1 6) then
      if g.attempts && (← chance 1 2) then pure [Stmt.fail (← leaf c)] else pure [Stmt.ret (some (← intExpr g c 1))]
    else if !jumps.isEmpty && (← chance 1 3) then pure [← weighted jumps]
    else pure []
  pure (.mark tag :: inner ++ last)

/-- 1つの文と、その後で使える変数 -/
partial def stmt (g : Grammar) (c : Ctx) : R (List Stmt × Ctx) := do
  let nested := if c.depth == 0 then [] else
    [(5, 3), (1, 4)] ++ (if g.loops && c.loops > 0 then [(5, 5)] else []) ++ (if g.switches then [(4, 6)] else []) ++
      (if g.arms then [(4, 7)] else []) ++ (if g.musts then [(4, 10)] else [])
  let kinds := [(5, 0), (2, 1), (2, 2)] ++ nested ++ (if g.defers then [(3, 8)] else []) ++ (if g.calls then [(1, 9)] else [])
  match ← weighted kinds with
  | 1 =>
    let v ← fresh "v"
    pure ([.decl v (← intExpr g c 2)], { c with vars := v :: c.vars, muts := v :: c.muts })
  | 2 => pure ([.print "v" (.var (← oneOf c.vars))], c)
  | 3 =>
    let n := 1 + (← pick 3)
    let mut arms := []
    for _ in [0:n] do
      arms := arms ++ [(← boolExpr g c 1, ← body g c)]
    let other ← if ← chance 1 2 then some <$> body g c else pure none
    pure ([.branch arms other], c)
  | 4 => pure ([.block (← body g c)], c)
  | 5 => loop g c
  | 6 =>
    let groups ← patGroups (1 + (← pick 3))
    let arms ← groups.mapM fun ps => do pure (ps, ← body g { c with inCase := true })
    let other ← if ← chance 2 3 then some <$> body g { c with inCase := true } else pure none
    pure ([.switchOn (← intExpr g c 1) arms other], c)
  | 7 =>
    let groups ← patGroups (1 + (← pick 2))
    let arms ← groups.mapM fun ps => do
      let guarded ← if ← chance 1 3 then some <$> boolExpr g c 0 else pure none
      pure (Head.pats ps, guarded, ← body g c)
    let n ← fresh "n"
    let c' := { c with vars := n :: c.vars }
    let bound := (Head.bind n, some (← boolExpr g c' 1), ← body g c')
    let arms := if ← chance 1 2 then arms ++ [bound] else bound :: arms
    pure ([.matchOn (← intExpr g c 1) (arms ++ [(.any, none, ← body g c)])], c)
  | 8 =>
    let tag ← fresh "d"
    let x ← oneOf c.vars
    match ← pick 3 with
    | 0 => pure ([.defer (.print tag (.var x))], c)
    | 1 => pure ([.defer (.update (← oneOf c.muts) .add (← leaf c))], c)
    | _ => pure ([.defer (.block [.mark tag, .update (← oneOf c.muts) .sub (← leaf c), .print tag (.var x)])], c)
  | 9 => pure ([.eval (saying (← pick 90) (← intExpr g c 1))], c)
  | 10 => pure ([.must (← body g c)], c)
  | _ =>
    let x ← oneOf c.muts
    match ← pick 6 with
    | 0 => pure ([.step x true], c)
    | 1 => pure ([.step x false], c)
    | 2 => pure ([.update x .add (← intExpr g c 1)], c)
    | 3 => pure ([.update x .sub (← leaf c)], c)
    | _ => pure ([.set x (← intExpr g c 2)], c)

/-- ループ（回数を決める変数は、本体の中で代入しない） -/
partial def loop (g : Grammar) (c : Ctx) : R (List Stmt × Ctx) := do
  let inner := fun (names : List String) => { c with vars := names ++ c.vars, inLoop := true, inCase := false, loops := c.loops - 1 }
  let times : Int := 2 + (← pick 3)
  match ← pick 6 with
  | 0 | 1 =>
    let i ← fresh "i"
    let limit ← if ← chance 1 3 then pure (Expr.bin .mod (.var (← oneOf c.vars)) (.lit 5)) else pure (.lit times)
    -- 上限の式が本体の代入で変わっても終わるように、上限が変数を含むときは、別の変数に取り出す
    let l ← fresh "l"
    let next ← oneOf [Stmt.step i true, .update i .add (.lit 2)]
    pure ([.decl l limit, .forLoop (some (i, .lit 0)) (some (.bin .lt (.var i) (.var l))) (some next) (← body g (inner [i, l]))],
      { c with vars := l :: c.vars })
  | 2 =>
    let i ← fresh "i"
    pure ([.forLoop (some (i, .lit times)) (some (.bin .gt (.var i) (.lit 0))) (some (.step i false)) (← body g (inner [i]))], c)
  | 3 =>
    let i ← fresh "i"
    let xs ← (List.range (1 + (← pick 4))).mapM fun _ => do pure ((← pick 21 : Nat) - 10 : Int)
    let items ←
      if g.forms then
        if ← chance 1 3 then pure (Items.these (← oneOf [.literal, .array, .slice]) xs)
        else
          let n := Expr.bin .mod (← leaf c) (.lit 5)
          pure (Items.upto (← oneOf [.slice, .made, .range, .iterator]) n)
      else pure (.these .literal xs)
    pure ([.forIn i items (← body g (inner [i]))], c)
  | 4 =>
    let w ← fresh "w"
    let c' := inner [w]
    let more ← boolExpr g c 0
    pure ([.decl w (.lit 0), .whileLoop (.and (.bin .lt (.var w) (.lit times)) more) (.step w true :: (← body g c'))], { c with vars := w :: c.vars })
  | _ =>
    let w ← fresh "w"
    let c' := inner [w]
    pure ([.decl w (.lit 0),
      .whileLoop (.bool true) ([.step w true, .branch [(.bin .gt (.var w) (.lit times), [.brk])] none] ++ (← body g c'))],
      { c with vars := w :: c.vars })

end

/-! ## プログラム -/

/-- 種から1つのプログラムを作る（仮引数は `a` と `b` で、最後に変数 `r` と `q` の値を出す） -/
def program (g : Grammar) (name : String) (seed : Nat) : Prog :=
  let make : R Prog := do
    let kind ← if g.attempts then oneOf [Kind.option, .result] else pure .int
    let c : Ctx := { vars := ["r", "q", "a", "b"], muts := ["r", "q"], depth := 3, kind }
    let inner ← stmts g c (2 + (← pick 3))
    let last ← intExpr g c 1
    let inputs ← (List.range 2).mapM fun _ => do pure [((← pick 25 : Nat) - 12 : Int), ((← pick 25 : Nat) - 12 : Int)]
    pure {
      name
      fns := (if g.calls then [say] else []) ++ (if g.attempts then [even kind, small kind] else []) ++ [{
        name, params := ["a", "b"], kind
        body := [.decl "r" (.lit 0), .decl "q" (.var "b")] ++ inner ++ [.print "r" (.var "r"), .print "q" (.var "q"), .ret (some last)] }]
      entry := name
      inputs := [[0, 1], [3, -2]] ++ inputs
      calls := if ← chance 1 2 then .looped else .listed }
  (make.run { seed }).1

/-- 関数のソースの行の数の上限（`-O1` 以上のコンパイルは、大きい関数で急に遅くなる） -/
def maxLines : Nat := 60

/-- 検査に使えるプログラムかどうか（分岐が3つ以上あり、入力によって出力が変わる） -/
def usable (p : Prog) : Bool :=
  let source := p.fns.flatMap fun f => (fnText f).splitOn "\n"
  let blocks := (source.filter fun l => Str.hasSub l "println(\"at").length
  if source.length > maxLines || blocks < 3 then false
  else
    match p.outcomes with
    | none => false
    | some (outs, _) => outs.all (fun ls => ls.length ≤ 40) && (dedup outs).length ≥ 3

/-- 種を変えながら、検査に使えるプログラムを `n` 個作る（名前は `<stem>_<番号>`） -/
def programs (g : Grammar) (stem : String) (seed n : Nat) : List Prog :=
  let tries := (randoms seed (n * 30)).foldl (init := (([] : List Prog), 0)) fun (acc, k) s =>
    if k ≥ n then (acc, k)
    else
      let p := program g s!"{stem}_{k + 1}" s
      if usable p then (acc ++ [p], k + 1) else (acc, k)
  tries.1

end CmVerify.Gen.Flow
