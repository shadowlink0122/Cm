import CmVerify.Gen.Basic
import CmVerify.Items.Nat.Loop01.Ends

/-!
# 擬似乱数で作る、必ず終わるループ

1つの整数 `n` を進めるループを、進め方、条件、ループの書き方、型の組で作る。
Leanで同じ計算を行い、上限の回数までに終わる値の組だけを使う。

ループの中で変わらない値で割る進め方は使わない（終わるループでも、最適化の後に拒否される不具合があり、表の検査で確かめる）。
-/

namespace CmVerify.Items.Nat.Loop01

open CmVerify.Gen

abbrev Roll := StateM Nat

/-- `0` 以上 `n` 未満の数 -/
def roll (n : Nat) : Roll Nat := modifyGet fun s => let s := lcgNext s; (s / 65536 % n, s)

def choose [Inhabited α] (xs : List α) : Roll α := do let i ← roll xs.length; return xs[i]!

/-- ループの変数の型 -/
structure Num where
  name : String
  width : Nat
  signed : Bool
  deriving Inhabited

def nums : List Num := [⟨"int", 32, true⟩, ⟨"uint", 32, false⟩, ⟨"long", 64, true⟩, ⟨"ulong", 64, false⟩]

/-- 型の範囲に折り返す -/
def Num.wrap (t : Num) (v : Int) : Int :=
  let r := v % (2 ^ t.width : Nat)
  if t.signed && r ≥ (2 ^ (t.width - 1) : Nat) then r - (2 ^ t.width : Nat) else r

/-- 型を付けたリテラル -/
def Num.lit (t : Num) (v : Int) : String := if t.name == "int" then s!"({v})" else s!"({v} as {t.name})"

/-- ループの変数 `n` の進め方（`a` は、ループの中で変わらない仮引数） -/
structure Step where
  text : (Int → String) → String
  next : Num → (a n : Int) → Int
  deriving Inhabited

def steps : List Step := [
  { text := fun _ => "n = n + a;", next := fun _ a n => n + a },
  { text := fun _ => "n = n - a;", next := fun _ a n => n - a },
  { text := fun _ => "n = n * a;", next := fun _ a n => n * a },
  { text := fun _ => "n++;", next := fun _ _ n => n + 1 },
  { text := fun _ => "n--;", next := fun _ _ n => n - 1 },
  { text := fun l => s!"n = n / {l 2};", next := fun _ _ n => n.tdiv 2 },
  { text := fun l => s!"n = n / {l 3};", next := fun _ _ n => n.tdiv 3 },
  { text := fun l => s!"n = n * {l 2} + {l 1};", next := fun _ _ n => n * 2 + 1 },
  { text := fun l => s!"n = n % {l 2} == {l 0} ? n / {l 2} : n * {l 3} + a;", next := fun _ a n => if n.tmod 2 == 0 then n.tdiv 2 else n * 3 + a },
  { text := fun _ => "n = a - n;", next := fun _ a n => a - n },
  { text := fun _ => "n = n ^ a;", next := fun t a n => (BitVec.ofInt t.width n ^^^ BitVec.ofInt t.width a).toNat },
  { text := fun l => s!"n = (n & {l 255}) * a + {l 7};", next := fun _ a n => n % 256 * a + 7 },
  { text := fun l => s!"if (n > a) \{ n = n - a; } else \{ n = n + {l 9}; }", next := fun _ a n => if n > a then n - a else n + 9 }]

/-- ループを続ける条件 -/
structure Going where
  text : (Int → String) → String
  holds : (a b n : Int) → Bool
  deriving Inhabited

def goings : List Going := [
  { text := fun _ => "n != b", holds := fun _ b n => n != b },
  { text := fun _ => "n < b", holds := fun _ b n => n < b },
  { text := fun _ => "n > b", holds := fun _ b n => n > b },
  { text := fun _ => "n <= b", holds := fun _ b n => n ≤ b },
  { text := fun _ => "n != b && n != a", holds := fun a b n => n != b && n != a },
  { text := fun l => s!"(n & {l 7}) != {l 3}", holds := fun _ _ n => n % 8 != 3 },
  { text := fun l => s!"n % {l 11} != {l 4}", holds := fun _ _ n => n.tmod 11 != 4 }]

/-- ループの書き方（条件と本体の文を受け取る。`once` が真なら、条件を調べる前に1回進める） -/
structure Frame where
  lines : (go : String) → (body : List String) → List String
  once : Bool := false
  deriving Inhabited

def inner (ls : List String) : List String := ls.map ("    " ++ ·)

def frames : List Frame := [
  { lines := fun go body => [s!"while ({go}) \{"] ++ inner body ++ ["}"] },
  { lines := fun go body => [s!"for (; {go};) \{"] ++ inner body ++ ["}"] },
  { lines := fun go body => ["while (true) {", s!"    if (!({go})) \{", "        break;", "    }"] ++ inner body ++ ["}"] },
  { lines := fun go body => ["for (;;) {", s!"    if ({go}) \{"] ++ inner (inner body) ++ ["        continue;", "    }", "    break;", "}"] },
  { lines := fun go body => ["while (true) {"] ++ inner body ++ [s!"    if (!({go})) \{", "        break;", "    }", "}"], once := true }]

/-- ループの1回分: 値を進めて、途中の値を `sum` に混ぜる -/
def advance (t : Num) (s : Step) (a : Int) (st : Int × Nat) : Int × Nat :=
  let n := t.wrap (s.next t a st.1)
  (n, (st.2 * 31 + (n % 2 ^ 32).toNat) % 2 ^ 32)

/-- 繰り返す回数の上限（これまでに終わる組だけを使う） -/
def most : Nat := 3000

/-- 値の組を選び直しながら、必ず終わるループを1つ作る（`tries` は選び直す回数の上限） -/
def rollLoop (name : String) (t : Num) (s : Step) (g : Going) (f : Frame) : Nat → Roll (Option ExecCase)
  | 0 => return none
  | tries + 1 => do
    let start : Int := (← roll 60)
    let a : Int := (← roll 9) + 1
    let far ← roll 300
    -- `n` が通る値と、それ以外の値を、半分ずつ選ぶ
    let passed := (iterate (fun _ => true) (advance t s a) (start, 7) (far + 1)).1.1
    let other ← roll 900
    let b : Int := if (← roll 2) == 0 then passed else other
    let first := if f.once then advance t s a (start, 7) else (start, 7)
    let ((n, sum), count) := iterate (fun st => g.holds a b st.1) (advance t s a) first most
    if count == most then rollLoop name t s g f tries
    else
      let body := [s.text t.lit, "count++;", "sum = sum * (31 as uint) + (n as uint);"]
      return some {
        name
        decls := ["\n".intercalate ([s!"void {name}_run({t.name} n, {t.name} a, {t.name} b) \{"] ++ inner (["int count = 0;", "uint sum = 7 as uint;"] ++ f.lines (g.text t.lit) body ++ ["println(\"{n} {count} {sum}\");"]) ++ ["}"])]
        body := [s!"{name}_run({t.lit start}, {t.lit a}, {t.lit b});"]
        expect := [.exact s!"{n} {if f.once then count + 1 else count} {sum}"] }

/-- 1つの検査（終わる組が見つからない進め方と条件なら、選び直す） -/
def rollCase (name : String) : Nat → Roll ExecCase
  | 0 => return { name, expect := [] }
  | tries + 1 => do
    match ← rollLoop name (← choose nums) (← choose steps) (← choose goings) (← choose frames) 20 with
    | some c => return c
    | none => rollCase name tries

def randomCases (level : Level) (seed : Nat) : List ExecCase :=
  (List.range (if level == .quick then 60 else 600)).map fun i => ((rollCase s!"random_{i}" 50).run (seed * 1000003 + i * 7919 + 29)).1

end CmVerify.Items.Nat.Loop01
