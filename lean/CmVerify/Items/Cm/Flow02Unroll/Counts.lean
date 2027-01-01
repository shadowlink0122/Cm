import CmVerify.Gen.Flow.Random

/-!
# CM-FLOW-02 の、定数の回数のループの回数

`--funroll-loops` は、初期値、境界、増分が全て定数のループを、回数の分だけ本体を並べた形に置き換える（`docs/architecture/pipeline/mir-optimization-passes.md`）。
変数の型、始めの値、比較、境界、増分の組ごとに、回った回数と、途中の値の並びが、書いたとおりになることを確かめる。

回数は、変数の型の幅で折り返す計算を、Leanで繰り返して求める。

- `unroll_count_<型>_<番号>`: 途中で折り返さないループ
- `unroll_wrap_<型>_<番号>`: 変数が型の範囲の端で折り返すループ
- `unroll_write_<書き方>_<増分>`: ループの書き方と、増分の書き方の組
- `unroll_limit_<回数>_<上限>`: 展開する回数の上限（`--funroll-loops=N`）の前後
- `unroll_random_<番号>`: 疑似乱数で選ぶ、型、始めの値、比較、境界、増分の組
-/

namespace CmVerify.Items.Cm.Flow02Unroll

open CmVerify.Gen
open CmVerify.Gen.Flow (R pick oneOf)

def say (s : String) : String := s!"println(\"{s}\");"

/-- ループの変数の型 -/
structure Ty where
  name : String
  width : Nat
  signed : Bool
  deriving Inhabited

def types : List Ty := [⟨"tiny", 8, true⟩, ⟨"utiny", 8, false⟩, ⟨"short", 16, true⟩, ⟨"ushort", 16, false⟩, ⟨"int", 32, true⟩, ⟨"uint", 32, false⟩, ⟨"long", 64, true⟩, ⟨"ulong", 64, false⟩]

def Ty.min (t : Ty) : Int := if t.signed then -(2 ^ (t.width - 1) : Nat) else 0
def Ty.max (t : Ty) : Int := if t.signed then (2 ^ (t.width - 1) : Nat) - 1 else (2 ^ t.width : Nat) - 1

/-- 型の範囲に折り返す -/
def Ty.wrap (t : Ty) (v : Int) : Int :=
  let r := v % (2 ^ t.width : Nat)
  if r > t.max then r - (2 ^ t.width : Nat) else r

/-- ループ（`v` が `cmp bound` を満たす間、`step` を足す） -/
structure Spec where
  start : Int
  cmp : String
  bound : Int
  step : Int
  deriving Inhabited

def holds (cmp : String) (a b : Int) : Bool := match cmp with
  | "<" => a < b | "<=" => a ≤ b | ">" => a > b | ">=" => a ≥ b | "!=" => a != b | _ => false

/-- 回った回数、途中の値を混ぜた数、終わりの値（`fuel` 回までに終わらなければ `none`） -/
def trace (t : Ty) (s : Spec) (fuel : Nat := 400) : Option (Nat × Nat × Int) := go fuel s.start 0 7
where
  go : Nat → Int → Nat → Nat → Option (Nat × Nat × Int)
    | 0, _, _, _ => none
    | fuel + 1, v, n, h => if holds s.cmp v s.bound then go fuel (t.wrap (v + s.step)) (n + 1) ((h * 31 + (v % 2 ^ 32).toNat) % 2 ^ 32) else some (n, h, v)

/-- 折り返さずに数えたときの値が、型の範囲に収まるか -/
def inside (t : Ty) (s : Spec) : Bool := match trace t s with
  | none => false
  | some (n, _, _) => let last := s.start + s.step * n; t.min ≤ last && last ≤ t.max

def stepText (v : Int) : String := if v == 1 then "i++" else if v == -1 then "i--" else if v < 0 then s!"i -= {-v}" else s!"i += {v}"

def loopDecl (fn : String) (t : Ty) (s : Spec) : String :=
  "\n".intercalate [s!"void {fn}() \{", "    int n = 0;", "    uint h = 7 as uint;", s!"    for ({t.name} i = {s.start}; i {s.cmp} {s.bound}; {stepText s.step}) \{", "        n++;", "        h = h * (31 as uint) + (i as uint);", "    }", "    println(\"{n} {h}\");", "}"]

def loopCase (name : String) (t : Ty) (s : Spec) (fuel : Nat := 400) : Option ExecCase := (trace t s fuel).map fun (n, h, _) =>
  { name, decls := [loopDecl s!"run_{name}" t s], body := [s!"run_{name}();"], expect := [.exact s!"{n} {h}" s!"`{t.name} i = {s.start}; i {s.cmp} {s.bound}; {stepText s.step}` は {n} 回まわる"] }

/-- 型によらない組と、型の範囲の端の組 -/
def plainSpecs (t : Ty) : List Spec :=
  [⟨0, "<", 5, 1⟩, ⟨0, "<=", 5, 1⟩, ⟨0, "!=", 6, 2⟩, ⟨10, ">", 0, -3⟩, ⟨10, ">=", 2, -4⟩, ⟨5, "!=", 0, -1⟩, ⟨0, "<", 63, 1⟩, ⟨0, "<", 64, 1⟩, ⟨0, "<", 65, 1⟩, ⟨0, "<", 0, 1⟩, ⟨5, "<", 3, 1⟩, ⟨3, "<", 4, 7⟩, ⟨7, "<=", 7, 1⟩, ⟨t.max - 3, "<", t.max, 1⟩, ⟨t.max - 4, "<=", t.max - 1, 1⟩, ⟨t.max, ">", t.max - 5, -2⟩, ⟨t.min + 3, ">", t.min, -1⟩, ⟨t.max - 5, "<", 5, 1⟩, ⟨5, ">", t.max - 5, -1⟩, ⟨t.max / 2 - 1, "<", t.max / 2 + 3, 1⟩, ⟨t.max / 2 + 3, ">=", t.max / 2 - 1, -2⟩] ++
  if t.signed then [⟨-5, "<", 5, 3⟩, ⟨-1, ">", -9, -2⟩, ⟨t.min, "<", t.min + 3, 1⟩, ⟨-3, "!=", 3, 1⟩, ⟨-7, "<=", -1, 2⟩] else []

def wrapSpecs (t : Ty) : List Spec :=
  [⟨t.max - 5, "<", t.max, 3⟩, ⟨t.max - 5, "<=", t.max - 1, 4⟩, ⟨t.max - 2, "!=", t.min + 1, 1⟩, ⟨t.min + 2, "<=", 100, -1⟩, ⟨t.min + 1, "!=", t.max - 1, -1⟩, ⟨t.max - 2, ">", t.min + 100, 1⟩]

def countCases : List ExecCase := types.flatMap fun t => (plainSpecs t).zipIdx.filterMap fun (s, i) => if inside t s then loopCase s!"unroll_count_{t.name}_{i}" t s else none
def wrapCases : List ExecCase := types.flatMap fun t => (wrapSpecs t).zipIdx.filterMap fun (s, i) => if inside t s then none else loopCase s!"unroll_wrap_{t.name}_{i}" t s

/--
定数の組を1つ選ぶ。

- 始めの値は、`0`、型の範囲の両端、真ん中の近くから選ぶ
- 折り返すループと、符号つき64ビットの範囲をまたぐ組は選ばない（`unroll_wrap_` と `unroll_count_` で確かめる）
-/
def rollSpec (name : String) : Nat → R ExecCase
  | 0 => return { name, expect := [] }
  | tries + 1 => do
    let t ← oneOf types
    let clamp (v : Int) : Int := max t.min (min t.max v)
    let start := clamp ((← oneOf [0, 0, t.max, t.min, t.max / 2]) + (← pick 41) - 20)
    let bound := clamp (start + (← pick 161) - 80)
    let k : Int := (← pick 9) + 1
    let s : Spec := ⟨start, ← oneOf ["<", "<=", ">", ">=", "!="], bound, if (← pick 2) == 0 then k else -k⟩
    let same := (start ≥ 2 ^ 63) == (bound ≥ 2 ^ 63)
    match if inside t s && same then loopCase name t s else none with
    | some c => return c
    | none => rollSpec name tries

def randomLoops (level : Level) (seed : Nat) : List ExecCase :=
  (List.range (if level == .quick then 60 else 600)).map fun i => ((rollSpec s!"unroll_random_{i}" 400).run { seed := seed * 1000003 + i * 7919 + 41 }).1

/-- `--funroll-loops=N` の `N` の値 -/
def limits : List Nat := [1, 2, 7, 64, 200, 1024]

/-- 上限より1つ少ない回数、上限と同じ回数、1つ多い回数のループ -/
def limitCases (n : Nat) : List ExecCase := [n - 1, n, n + 1].filterMap fun (k : Nat) => loopCase s!"unroll_limit_{k}_{n}" ⟨"int", 32, true⟩ ⟨0, "<", k, 1⟩ 1100

/-- ループの書き方（`%S` は増分の文、`%B` は本体） -/
def frames : List (String × List String × List String) := [
  ("for", [], ["for (int i = 0; i < 6; %S) {", "    %B", "}"]), ("outside", [], ["int i = 0;", "for (; i < 6; %S) {", "    %B", "}"]), ("while", [], ["int i = 0;", "while (i < 6) {", "    %B", "    %S;", "}"]),
  ("while_first", [], ["int i = -%K;", "while (i < 6 - %K) {", "    %S;", "    %B", "}"]), ("reversed", [], ["for (int i = 0; 6 > i; %S) {", "    %B", "}"]),
  ("const_bound", [], ["const int LAST = 6;", "for (int i = 0; i < LAST; %S) {", "    %B", "}"]), ("global_bound", ["const int LAST6 = 6;"], ["for (int i = 0; i < LAST6; %S) {", "    %B", "}"]), ("sum_bound", [], ["for (int i = 1 - 1; i < 2 * 3; %S) {", "    %B", "}"]),
  ("variable_bound", [], ["int last = 6;", "for (int i = 0; i < last; %S) {", "    %B", "}"]), ("long_bound", [], ["for (int i = 0; i < (6 as long); %S) {", "    %B", "}"]), ("size_bound", [], ["for (int i = 0; i < sizeof(long) - 2; %S) {", "    %B", "}"]), ("array_bound", [], ["int[6] xs;", "for (int i = 0; i < xs.len(); %S) {", "    %B", "}"]) ]

/-- 増分の書き方と、足す数 -/
def stepForms : List (String × String × Nat) := [("post", "i++", 1), ("pre", "++i", 1), ("add_one", "i += 1", 1), ("add_two", "i += 2", 2), ("plain", "i = i + 1", 1), ("plain_two", "i = i + 2", 2), ("swapped", "i = 1 + i", 1), ("minus", "i -= -1", 1), ("twice", "i = i + 1 + 1", 2), ("const", "i += sizeof(tiny)", 1)]

def writeCases : List ExecCase := frames.flatMap fun (f, decls, ls) => stepForms.map fun (s, text, k) =>
  let visited := (List.range ((6 + k - 1) / k)).map (· * k)
  { name := s!"unroll_write_{f}_{s}", decls
    body := ["int n = 0;", "int seen = 0;"] ++ (ls.map fun l => ((l.replace "%S" text).replace "%B" "n++; seen = seen * 10 + i;").replace "%K" (toString k)) ++ [say "{n} {seen}"]
    expect := [.exact s!"{visited.length} {visited.foldl (fun a i => a * 10 + i) 0}" s!"`{text}` で `0` から `6` の手前まで進む"] }

end CmVerify.Items.Cm.Flow02Unroll
