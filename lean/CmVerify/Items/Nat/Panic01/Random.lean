import CmVerify.Items.Nat.Panic01.Programs
import CmVerify.Str

/-!
# NAT-PANIC-01 の、擬似乱数のプログラムの検査

`int` の変数、分岐、ループ、関数の呼び出しを並べたプログラムを作り、同じ意味のLeanの定義で実行して、期待する結果を求める。

- 文は、止まることがある式を1つまで持つ（1つの式の中の評価の順は、仕様に規則が無い）
- 計算は、32ビットで折り返す
- 約半分のプログラムが、途中で止まる
-/

namespace CmVerify.Items.Nat.Panic01

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Stop (Act Cause)

abbrev Roll := StateM Nat

/-- `0` 以上 `n` 未満の数 -/
def roll (n : Nat) : Roll Nat := modifyGet fun s => let s := lcgNext s; (s / 65536 % n, s)

def choose [Inhabited α] (xs : List α) : Roll α := do let i ← roll xs.length; return xs[i]!

/-- 止まらない式 -/
inductive Ex where
  | lit (n : Int)
  | var (name : String)
  | bin (op : String) (a b : Ex)
  deriving Inhabited

inductive St where
  /-- `name = base + kind(arg);` -/
  | use (name : String) (base : Ex) (kind : Kind) (arg : Ex)
  /-- `name = base + fn(arg);` -/
  | call (name : String) (base : Ex) (fn : String) (arg : Ex)
  | set (name : String) (e : Ex)
  | say (name : String)
  | cond (e : Ex) (yes no : List St)
  /-- ループの変数 `name` を、`from'` から1ずつ減らして、`count` 回だけ回る -/
  | loop (name : String) (from' : Int) (count : Nat) (body : List St)
  deriving Inhabited

/-- 32ビットの符号つき整数に折り返す -/
def wrap (n : Int) : Int := (n + 2 ^ 31) % 2 ^ 32 - 2 ^ 31

abbrev Env := List (String × Int)

def Ex.eval (env : Env) : Ex → Int
  | .lit n => n
  | .var x => (env.lookup x).getD 0
  | .bin op a b => wrap (match op with | "+" => a.eval env + b.eval env | "-" => a.eval env - b.eval env | _ => a.eval env * b.eval env)

def Ex.text : Ex → String
  | .lit n => if n < 0 then s!"({n})" else s!"{n}"
  | .var x => x
  | .bin op a b => s!"({a.text} {op} {b.text})"

def Env.put (env : Env) (x : String) (v : Int) : Env := (x, v) :: env.filter (·.1 != x)

/-- 途中の状態（変数の値と、これまでの動作。止まったら `stopped` が真になる） -/
structure Run where
  env : Env
  acts : List Act := []
  stopped : Bool := false

/-- 入れ子の深さの上限を超えたときに残す出力（検査の一覧の確認で、現れないことを確かめる） -/
def outOfFuel : String := "上限を超えた"

mutual

/-- 文の並びを実行する（`fns` は、関数の名前と本体、`fuel` は、入れ子の深さの上限） -/
def execAll (fns : List (String × List St)) : Nat → Run → List St → Run
  | 0, r, _ => { r with acts := r.acts ++ [.out outOfFuel], stopped := true }
  | fuel + 1, r, ss => ss.foldl (fun r s => if r.stopped then r else exec fns fuel r s) r

def exec (fns : List (String × List St)) : Nat → Run → St → Run
  | 0, r, _ => { r with acts := r.acts ++ [.out outOfFuel], stopped := true }
  | fuel + 1, r, s =>
    match s with
    | .set x e => { r with env := r.env.put x (e.eval r.env) }
    | .say x => { r with acts := r.acts ++ [.out s!"{x} {(r.env.lookup x).getD 0}\n"] }
    | .use x base k arg =>
      let a := arg.eval r.env
      if a == 0 then { r with acts := r.acts ++ [.stop k.cause], stopped := true } else { r with env := r.env.put x (wrap (base.eval r.env + wrap (k.value a))) }
    | .call x base f arg =>
      let inner := execAll fns fuel { env := [("a", arg.eval r.env), ("b", 1), ("c", 2)], acts := r.acts } ((fns.lookup f).getD [])
      if inner.stopped then { r with acts := inner.acts, stopped := true } else { r with env := r.env.put x (wrap (base.eval r.env + (inner.env.lookup "b").getD 0)), acts := inner.acts }
    | .cond e yes no => execAll fns fuel r (if e.eval r.env > 0 then yes else no)
    | .loop x start count body => (List.range count).foldl (fun r (i : Nat) => if r.stopped then r else execAll fns fuel { r with env := r.env.put x (start - i) } body) r

end

/-- 文を、Cmの行にする -/
partial def St.lines : St → List String
  | .set x e => [s!"{x} = {e.text};"]
  | .say x => [s!"println(\"{x} \{{x}}\");"]
  | .use x base k arg => [s!"{x} = {base.text} + {k.expr arg.text};"]
  | .call x base f arg => [s!"{x} = {base.text} + {f}({arg.text});"]
  | .cond e yes no => [s!"if ({e.text} > 0) \{"] ++ (yes.flatMap St.lines).map ("    " ++ ·) ++ ["} else {"] ++ (no.flatMap St.lines).map ("    " ++ ·) ++ ["}"]
  | .loop x start count body => [s!"for (int {x} = {start}; {x} > {start - count}; {x}--) \{"] ++ (body.flatMap St.lines).map ("    " ++ ·) ++ ["}"]

/-- 文が使う原因 -/
partial def St.kinds : St → List Kind
  | .use _ _ k _ => [k]
  | .cond _ yes no => (yes ++ no).flatMap St.kinds
  | .loop _ _ _ body => body.flatMap St.kinds
  | _ => []

/-- 止まらない式を作る -/
def rollEx (vars : List String) : Nat → Roll Ex
  | 0 => do
    if (← roll 3) == 0 then return .lit ((← roll 9 : Nat) - 4 : Int)
    return .var (← choose vars)
  | d + 1 => do
    if (← roll 3) == 0 then rollEx vars 0
    else
      let op ← choose ["+", "-", "*"]
      let a ← rollEx vars d
      let b ← rollEx vars d
      return .bin op a b

/-- 止まる式に渡す値（`0` になりにくくする） -/
def rollArg (vars : List String) : Roll Ex := do
  let x ← choose vars
  if (← roll 4) == 0 then return .var x
  return .bin "+" (.var x) (.lit ((← roll 9 : Nat) - 4 : Int))

/-- 入れ子を持たない文を作る（`calls` は、呼べる関数の名前） -/
def rollLeaf (ks : List Kind) (calls : List String) (locals vars : List String) : Roll (List St) := do
  let x ← choose locals
  match ← roll 6 with
  | 0 => return [.set x (← rollEx vars 2), .say x]
  | 1 => if calls.isEmpty then return [.say x] else return [.call x (← rollEx vars 1) (← choose calls) (← rollArg vars), .say x]
  | _ => return [.use x (← rollEx vars 1) (← choose ks) (← rollArg vars), .say x]

/-- 文を作る（最後の引数は、ブロックの深さの上限。`tag` は、ループの変数の名前を分ける） -/
def rollSt (ks : List Kind) (calls : List String) (locals vars : List String) (tag : String) : Nat → Roll (List St)
  | 0 => rollLeaf ks calls locals vars
  | d + 1 => do
    let shape ← roll 8
    if shape == 0 then
      let yes ← rollSt ks calls locals vars (tag ++ "y") d
      let no ← rollSt ks calls locals vars (tag ++ "n") d
      return [.cond (← rollEx vars 1) yes no]
    else if shape < 3 then
      let i := "i" ++ tag
      let one ← rollSt ks calls locals (i :: vars) (tag ++ "p") d
      let two ← rollSt ks calls locals (i :: vars) (tag ++ "q") d
      return [.loop i ((← roll 7 : Nat) - 1 : Int) (1 + (← roll 3)) (one ++ two)]
    else rollLeaf ks calls locals vars

def rollBlock (ks : List Kind) (calls : List String) (locals vars : List String) (tag : String) (n depth : Nat) : Roll (List St) := do
  let mut out := []
  for i in List.range n do out := out ++ (← rollSt ks calls locals vars s!"{tag}{i}" depth)
  return out

/-- プログラムを1つ作る -/
def randomCase (pre : String) (ks : List Kind) (seed i : Nat) : ExecCase :=
  let gen : Roll ExecCase := do
    let (f, g) := (s!"{pre}_{i}_f", s!"{pre}_{i}_g")
    let inner ← rollBlock ks [] ["b", "c"] ["a", "b", "c"] "s" 3 1
    let outer ← rollBlock ks [f] ["b", "c"] ["a", "b", "c"] "t" 3 1
    let main ← rollBlock ks [f, g] ["x", "y", "z"] ["x", "y", "z"] "m" 7 2
    let start : List (String × Int) := [("x", (← roll 9 : Nat) + 1), ("y", (← roll 9 : Nat) - 4), ("z", (← roll 200 : Nat) - 100)]
    let r := execAll [(f, inner), (g, outer)] 40 { env := start } main
    let used := (inner ++ outer ++ main).flatMap St.kinds
    let define (name : String) (ss : List St) := fnOf s!"int {name}(int a)" (["int b = 1;", "int c = 2;"] ++ ss.flatMap St.lines ++ ["return b;"])
    return forked s!"{pre}_{i}" (dedup (used.flatMap (·.imports))) (dedup (used.flatMap (·.decls)) ++ [define f inner, define g outer]) (start.map (fun (x, v) => s!"int {x} = {v};") ++ main.flatMap St.lines ++ ["println(\"end {x} {y} {z}\");"])
      (r.acts ++ (if r.stopped then [] else [.out s!"end {(r.env.lookup "x").getD 0} {(r.env.lookup "y").getD 0} {(r.env.lookup "z").getD 0}\n"]))
  (gen.run (seed * 1000003 + i * 7919 + 31 + pre.length)).1

/-- 1つのプログラムに入れる原因（`panic` は、取り込み元を1つに決める） -/
def randomKinds (ks : List Kind) : List Kind := ks.filter fun k => k.tag != "core"

def randomCases (level : Level) (seed : Nat) : List ExecCase := (List.range (match level with | .quick => 90 | .full => 600)).map (randomCase "random" (randomKinds kinds) seed)
def randomChecked (level : Level) (seed : Nat) : List ExecCase := (List.range (match level with | .quick => 60 | .full => 400)).map (randomCase "random_checked" (randomKinds checkedKinds) seed)

#guard (randomCases .quick 1 ++ randomChecked .quick 1).all fun c => c.expect.all fun l => !Str.hasSub l.text outOfFuel
#guard wrap 2147483648 == -2147483648 && wrap (-2147483649) == 2147483647 && wrap 5 == 5

end CmVerify.Items.Nat.Panic01
