import CmVerify.Gen.Basic
import CmVerify.Gen.Drop.Forms

/-!
# 疑似乱数で作る、破棄の検査

宣言、代入、`move`、一時の値、分岐、ループ、早い脱出を組み合わせたプログラムを、`CmVerify/Spec/Drop.lean` の構文で作る。
期待する行は、同じプログラムを評価器で実行して求める（評価できないプログラムは、次の種で作り直す）。

別の項目で扱う形や、今の `cm` の不具合に当たる形を作らないように、次の決まりで作る。

- 変数の全体の `move` は、その文と同じブロックで宣言した変数だけにする
  - `inner` を指定すると、必ず1回だけ実行する内側のブロックでも、外側の変数を `move` する
  - 実行しないことがある枝では、全体を `move` しない（枝を通らない経路で、値が破棄されない不具合に当たる）
- 変数の一部の取り出しも、同じブロックで宣言した変数だけにする（`inner` を指定すると、内側のブロックと枝でも取り出す）
- ループの本体では、ループの外の変数を `move` しない（コンパイルエラーになる）
- 変数の宣言を `move` で初期化するのは、直前に宣言した変数だけにする（間に別の変数があると、破棄の順の不具合に当たる）
- `move` した変数と、一部を取り出した変数は、その後で使わない
- 変数の宣言の初期化子では、入れ子の配列リテラルの中に `move` を書かない（正しくても、型検査に拒否される）
- `defer` は、入れ子のブロックを抜ける `return`、`break`、`continue` の無い関数にだけ書く（抜けるときの順の不具合がある）
- `for` の更新式には、一時の値を書かない
-/

namespace CmVerify.Gen.Drop.Random

open CmVerify.Gen
open CmVerify.Spec.Drop
open CmVerify.Gen.Drop.Types
open CmVerify.Gen.Drop.Forms

/-- 乱数の状態と、名前の番号 -/
structure Seed where
  s : Nat
  next : Nat := 0

abbrev G := StateM Seed

/-- `0` 以上 `n` 未満の数 -/
def pick (n : Nat) : G Nat := do
  let st ← get
  let s := lcgNext st.s
  set { st with s }
  pure ((s >>> 33) % n)

/-- 新しい変数の名前 -/
def fresh (p : String) : G String := do
  let st ← get
  set { st with next := st.next + 1 }
  pure s!"{p}{st.next}"

/-- 検査で使う、固定長配列でない型 -/
def singles : List (Ty × Nat) := (subjects.filter fun (_, t, _) => single t).map (·.2)

/-- 場所の候補（構造体の番号を読める場所） -/
partial def numbered (t : Ty) (path : Path := []) : List Path :=
  match t with
  | .record _ _ n fields => (if n then [path] else []) ++ (List.range fields.length).flatMap fun i => match fields[i]? with
    | some (_, t) => numbered t (path ++ [i])
    | none => []
  | .array n t => (List.range n).flatMap fun i => numbered t (path ++ [i])
  | _ => []

/-- 値の一部の場所と型（全体を除く。enumとデストラクタの無い部分は除く） -/
partial def parts (t : Ty) (path : Path := []) : List (Path × Ty) :=
  let inner : List (Path × Ty) := match t with
    | .record _ _ _ fields => (List.range fields.length).filterMap fun i => (fields[i]?).map fun (f : String × Ty) => (path ++ [i], f.2)
    | .array n t => (List.range n).map fun i => (path ++ [i], t)
    | _ => []
  inner.flatMap fun (p, t) => (if zeroable t && Gen.Drop.drops t then [(p, t)] else []) ++ parts t p

/-- 生成の途中で見えている変数 -/
structure Scope where
  /-- 使える値の変数（名前と型） -/
  owned : List (String × Ty) := []
  /-- そのうち、全体を `move` してよい変数の名前 -/
  here : List String := []
  /-- そのうち、一部を取り出してよい変数の名前 -/
  loose : List String := []
  /-- 今のブロックで、破棄の要る変数のうち、最後に宣言したもの（値を手放していなければ、その名前） -/
  last : Option String := none
  /-- 番号の変数 -/
  nums : List String := []
  /-- ループの本体の中かどうか -/
  inLoop : Bool := false
  /-- 早い脱出を書いてよいかどうか -/
  exits : Bool := true
  /-- `defer` を書いてよいかどうか -/
  defers : Bool := false
  /-- 内側のブロックでも、外側の変数を `move` してよいかどうか -/
  inner : Bool := false
  deriving Inhabited

/-- 入れ子の部分の種類 -/
inductive Inside where
  /-- 必ず1回だけ実行するブロック -/
  | block
  /-- 実行しないことがある枝 -/
  | branch
  /-- 繰り返すループの本体 -/
  | loop
  deriving BEq

/-- 入れ子の部分に入ったときのスコープ -/
def Scope.enter (sc : Scope) (k : Inside) : Scope :=
  { sc with here := if sc.inner && k == .block then sc.here else [], loose := if sc.inner && k != .loop then sc.loose else [], last := none }

/-- 番号の式（呼び出しを含む形は、`deep` が正のときだけ） -/
partial def genNum (sc : Scope) (deep : Nat) : G Num := do
  match ← pick 8 with
  | 0 | 1 => return .lit (← pick 90)
  | 2 | 3 => match sc.nums[← pick (max sc.nums.length 1)]? with
    | some x => return .var x
    | none => return .lit (← pick 90)
  | 4 | 5 => match sc.owned[← pick (max sc.owned.length 1)]? with
    | some (x, t) =>
      let ps := numbered t
      match ps[← pick (max ps.length 1)]? with
      | some p => return .id ⟨x, p⟩
      | none => return .lit (← pick 90)
    | none => return .lit (← pick 90)
  | _ =>
    if deep == 0 then return .plus (.lit (← pick 50)) (← pick 40)
    else do
      let ts := singles.filter fun (t, _) => readable t
      let (t, p) := ts.getD (← pick ts.length) default
      let n ← genNum sc (deep - 1)
      let m := made t p n
      let m := if (← pick 4) == 0 then pass t m else m
      return .plus (.first m) (← pick 5)

/-- 型 `t` の値を、部分から組み立てられるときの、部分の型の並び -/
def partTypes (t : Ty) (p : Nat) : List Ty :=
  match t with
  | .record _ _ _ fields => (fields.map (·.2)).filter fun | .plain .. => false | _ => true
  | .array n t => List.replicate n t
  | .enum _ variants => ((variants[p % variants.length]?).bind (·.2)).toList
  | .plain .. => []

def isArray (t : Ty) : Bool := !single t

/-- 型 `t` の値を作る式（`moves` は、`move` で渡せる変数の名前） -/
partial def genMake (sc : Scope) (t : Ty) (p : Nat) (moves : List String) : G Make := do
  -- 呼び出しを含む番号の式は、番号が1つの型のリテラルだけに書ける
  let n ← genNum sc (if (t.fill p 0).2 == 1 then 1 else 0)
  -- 値の一部だけに現れる型には、値を作る関数が無い
  if !(subjects.any fun (_, u, _) => u == t) then return .literal t p n
  match ← pick 6 with
  | 0 | 1 => return .literal t p n
  | 2 | 3 => return made t p n
  | 4 => return .call (mover t p).name [.num n]
  | _ => match moves[← pick (max moves.length 1)]? with
    | some x => return .take ⟨x, []⟩
    | none => return if single t then pass t (made t p n) else made t p n

def genCond (sc : Scope) (deep : Nat) : G Cond := do
  let one := do
    let a ← genNum sc deep
    if (← pick 2) == 0 then return Cond.less a (← pick 60) else return Cond.not (.less a (← pick 60))
  match ← pick 5 with
  | 0 => return .and (← one) (← one)
  | 1 => return .or (← one) (← one)
  | _ => one

/-- 変数を使えなくする -/
def Scope.drop (sc : Scope) (x : String) : Scope :=
  { sc with owned := sc.owned.filter (·.1 != x), here := sc.here.filter (· != x), loose := sc.loose.filter (· != x), last := if sc.last == some x then none else sc.last }

/-- 値の変数を宣言する -/
def Scope.add (sc : Scope) (x : String) (t : Ty) : Scope := { sc with owned := (x, t) :: sc.owned, here := x :: sc.here, loose := x :: sc.loose, last := some x }

/-- 値を作る式が、`move` で手放す変数 -/
partial def Make.taken : Make → List String
  | .take p => [p.var]
  | .call _ args => args.flatMap fun | .own m => Make.taken m | .num _ => []
  | .build _ _ _ parts => parts.flatMap Make.taken
  | _ => []

/-- 入れ子の文も含めて、全体か一部を `move` した変数 -/
partial def Stmt.taken : Stmt → List String
  | .bind _ _ m | .set _ m | .discard m | .retOwn m => Make.taken m
  | .call _ args => args.flatMap fun | .own m => Make.taken m | .num _ => []
  | .branch _ yes no => (yes ++ no.getD []).flatMap Stmt.taken
  | .switchOn _ arms other | .matchOn _ arms other => (arms.flatMap (·.2) ++ other).flatMap Stmt.taken
  | .whileLoop _ body | .forLoop _ _ _ body | .forIn _ _ body | .block body | .must body => body.flatMap Stmt.taken
  | _ => []

/-- 入れ子の文の中で `move` した変数を、使えなくする -/
def Scope.without (sc : Scope) (body : List Stmt) : Scope := (body.flatMap Stmt.taken).foldl Scope.drop sc

/--
部分から組み立てる式（変数の `move`、リテラル、関数の呼び出しを、部分に使う。呼び出しは1つまで）。
変数の宣言の初期化子で、入れ子の配列リテラルに `move` を書くと、正しくても型検査に拒否されるので、`moves` を偽にして、`move` を使わない。
-/
partial def genBuild (sc : Scope) (t : Ty) (p : Nat) (used : List String := []) (depth : Nat := 2) (moves : Bool := true) : G Make := do
  let mut parts : List Make := []
  let mut used := used
  let mut active := false
  for u in partTypes t p do
    let cs := sc.owned.filter fun (x, v) => moves && v == u && sc.here.contains x && !used.contains x
    let q := ((subjects.find? fun (_, v, _) => v == u).map (·.2.2)).getD 0
    let k ← pick 5
    let m ← match cs[← pick (max cs.length 1)]?, k with
      | some (x, _), 0 | some (x, _), 1 | some (x, _), 2 => pure (Make.take ⟨x, []⟩)
      | _, 3 =>
        if active || !(singles.any fun (v, _) => v == u) then pure (.literal u q (.lit (← pick 90)))
        else pure (made u q (.lit (← pick 90)))
      | _, 4 => if depth > 0 && !(partTypes u q).isEmpty && !active then genBuild sc u q used (depth - 1) (moves && !(isArray t && isArray u)) else pure (.literal u q (.lit (← pick 90)))
      | _, _ => pure (.literal u q (.lit (← pick 90)))
    used := used ++ Make.taken m
    active := active || m.active
    parts := parts ++ [m]
  return .build t p (← pick 90) parts

mutual

/-- 文を `n` 個作る -/
partial def genStmts (depth n : Nat) (sc : Scope) : G (List Stmt) := do
  match n with
  | 0 => return []
  | n + 1 =>
    let (ss, sc, ends) ← genStmt depth sc
    if ends then return ss
    return ss ++ (← genStmts depth n sc)

/-- 入れ子のブロックの中身 -/
partial def genBlock (depth : Nat) (sc : Scope) (k : Inside) : G (List Stmt) := do genStmts (depth - 1) (1 + (← pick 4)) (sc.enter k)

/-- 1つの文と、その後のスコープと、後に文を続けられないかどうか -/
partial def genStmt (depth : Nat) (sc : Scope) : G (List Stmt × Scope × Bool) := do
  let k ← pick (if depth == 0 then 13 else 20)
  match k with
  | 0 | 1 | 2 | 3 =>
    let (_, t, p) := subjects.getD (← pick subjects.length) default
    let m ← if (← pick 4) == 0 then genBuild sc t p else genMake sc t p (sc.last.toList.filter fun y => sc.owned.lookup y == some t)
    let x ← fresh "v"
    return ([.bind x t m], ((Make.taken m).foldl Scope.drop sc).add x t, false)
  | 4 =>
    let zs := subjects.filter fun (_, t, _) => zeroable t
    let (_, t, _) := zs.getD (← pick zs.length) default
    let x ← fresh "z"
    return ([.zero x t], sc.add x t, false)
  | 5 | 6 =>
    -- 変数の全体か、その一部への代入
    match sc.owned[← pick (max sc.owned.length 1)]? with
    | none => return ([.say (← fresh "s")], sc, false)
    | some (x, t) =>
      let ps := parts t
      let k ← pick (max ps.length 1)
      let all := (← pick 2) == 0
      let (path, u) := if all then ([], t) else (ps[k]?).getD ([], t)
      let m ← genMake sc u ((subjects.find? fun (_, v, _) => v == u).map (·.2.2) |>.getD 0) ((sc.owned.filter fun (y, v) => v == u && y != x && sc.here.contains y).map (·.1))
      let sc := (Make.taken m).foldl Scope.drop sc
      return ([.set ⟨x, path⟩ m], sc, false)
  | 7 =>
    -- 一部を取り出して、新しい変数に入れる
    let cs := sc.owned.filter fun (x, t) => sc.loose.contains x && !(parts t).isEmpty
    match cs[← pick (max cs.length 1)]? with
    | none => return ([.say (← fresh "s")], sc, false)
    | some (x, t) =>
      let ps := parts t
      let (path, u) := ps.getD (← pick ps.length) default
      let y ← fresh "p"
      return ([.bind y u (.take ⟨x, path⟩)], (sc.drop x).add y u, false)
  | 8 =>
    let x ← fresh "n"
    return ([.num x (← genNum sc 2), .tell s!"{x}=" (.var x)], { sc with nums := x :: sc.nums }, false)
  | 9 => return ([.tell (← fresh "t") (← genNum sc 2)], sc, false)
  | 10 =>
    let (t, p) := singles.getD (← pick singles.length) default
    let m ← genMake sc t p ((sc.owned.filter fun (x, u) => u == t && sc.here.contains x).map (·.1))
    let sc := (Make.taken m).foldl Scope.drop sc
    -- リテラルだけの式の文は、文書が時点を定めていないので、関数を通す
    let m := match m with | .call .. => m | _ => pass t m
    return ([if (← pick 2) == 0 then .discard m else sink t m], sc, false)
  | 11 =>
    let d ← fresh "d"
    let k ← pick 180
    return ([if !sc.defers then .say d else if k < 90 then .defer (.say d) else .defer (.discard (made res 0 (.lit (k - 90))))], sc, false)
  | 12 =>
    let es := sc.owned.filter fun (_, t) => t == slot
    match es[← pick (max es.length 1)]? with
    | some (x, t) => return ([.look ⟨x, []⟩ t (← fresh "m")], sc, false)
    | none => return ([.say (← fresh "s")], sc, false)
  | 13 | 14 =>
    let yes ← genBlock depth sc .branch
    let no ← if (← pick 2) == 0 then pure none else some <$> genBlock depth (sc.without yes) .branch
    return ([.branch (← genCond sc 1) yes no], (sc.without yes).without (no.getD []), false)
  | 15 =>
    let body ← genBlock depth sc .block
    return ([if (← pick 3) == 0 then .must body else .block body], sc.without body, false)
  | 16 =>
    let x ← fresh "i"
    let body ← genBlock depth { sc with nums := x :: sc.nums, inLoop := true } .loop
    return ([.forLoop (.num x (.lit 0)) (.less (.var x) (1 + (← pick 3))) (.addNum x (.lit 1)) body], sc, false)
  | 17 =>
    let x ← fresh "w"
    let body ← genBlock depth { sc with nums := x :: sc.nums, inLoop := true } .loop
    -- 条件の中で一時の値を作る（反復ごとに破棄する）
    let limit : Int := 1 + (← pick 3)
    let c := if (← pick 2) == 0 then Cond.less (.var x) limit else .less (.first (made res 0 (.var x))) limit
    return ([.num x (.lit 0), .whileLoop c (.addNum x (.lit 1) :: body)], { sc with nums := x :: sc.nums }, false)
  | 18 =>
    let mut arms : List (Int × List Stmt) := []
    for i in List.range (1 + (← pick 3)) do
      arms := arms ++ [((i : Int), ← genBlock depth (sc.without (arms.flatMap (·.2))) .branch)]
    let after := sc.without (arms.flatMap (·.2))
    let other ← genBlock depth after .branch
    let x ← fresh "c"
    let n ← genNum sc 1
    -- 判別する値を、`case` の範囲の近くにする
    let head := [Stmt.num x (.lit (← pick 4)), .tell s!"{x}=" n]
    return (head ++ [if (← pick 2) == 0 then .switchOn (.var x) arms other else .matchOn (.first (made res 0 (.var x))) arms other], { after.without other with nums := x :: sc.nums }, false)
  | _ =>
    if !sc.exits then return ([.say (← fresh "s")], sc, false)
    if sc.inLoop then
      let s := match ← pick 3 with | 0 => Stmt.brk | 1 => .cont | _ => .ret
      return ([s], sc, true)
    return ([.ret], sc, true)

end

/-- 1つのプログラム（値の引数を受け取る関数と、それを呼び出す関数） -/
def genForm (name : String) (seed : Nat) (inner : Bool := false) : Form :=
  let go : G Form := do
    let defers := (← pick 3) == 0
    let ps ← (List.range (1 + (← pick 2))).mapM fun i => do
      let (t, p) := singles.getD (← pick singles.length) default
      return (s!"a{i}", t, p)
    let sc : Scope := { owned := (ps.map fun (x, t, _) => (x, t)).reverse, here := ps.map (·.1), loose := ps.map (·.1), nums := ["n"], exits := !defers, defers, inner }
    let body ← genStmts 3 (7 + (← pick 6)) sc
    let f : Fn := { name := name ++ "_body", params := [("n", none)] ++ ps.map (fun (x, t, _) => (x, some t)), body := body ++ (match body.getLast? with | some .ret => [] | _ => [.say "end"]) }
    let args := (List.range ps.length).filterMap fun i => ps[i]?.map fun (_, t, p) => Arg.own (.literal t p (.plus (.lit 200) (i * 40)))
    let main : Fn := { name, params := [("n", none)], body := [.call f.name (.num (.var "n") :: args), .say "back"] }
    return { name, calls := [[0], [1], [30]], fns := [main, f] }
  (go.run { s := seed }).1

/-- 評価でき、出力が短すぎも長すぎもしないプログラムを、種を変えながら探す -/
def genCase (name : String) (seed : Nat) (inner : Bool := false) : ExecCase :=
  let try' := fun (k : Nat) =>
    let c := (genForm name (seed + k * 7919) inner).toCase
    if c.expect.length ≥ 40 && c.expect.length ≤ 400 then some c else none
  ((List.range 60).findSome? try').getD { name, expect := [] }

/-- 種から作る、`count` 個の検査 -/
def cases (count seed : Nat) (inner : Bool := false) : List ExecCase :=
  (List.range count).map fun i => genCase s!"random_{i}" (seed * 1000003 + i * 104729 + 17) inner

end CmVerify.Gen.Drop.Random
