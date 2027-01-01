import Std.Data.HashMap

/-!
# 字句の規則のオートマトン

字句の規則の正規表現を、前もって決定性のオートマトン（DFA）に変換する。
入力は、UTF-8のバイトの並びとして読む（Cmの字句解析が、1バイトずつ読むためである）。

- 正規表現の、バイトに一致する場所（位置）ごとに、次に来られる位置を求める
- DFAの状態は位置の集合で、初めの状態から届くものだけを作る
- 256種類のバイトは、どの位置の集合でも区別されないものを1つの類にまとめ、遷移の表を小さくする
-/

namespace CmVerify.Bnf

/-- バイトの集合（含むバイトの番号のビットが立つ） -/
structure ByteSet where
  bits : Nat
  deriving BEq, Repr, Inhabited

namespace ByteSet

def empty : ByteSet := ⟨0⟩

/-- 1つのバイトだけの集合 -/
def single (b : Nat) : ByteSet := ⟨1 <<< b⟩

/-- `lo` から `hi` まで（両端を含む）の集合 -/
def range (lo hi : Nat) : ByteSet := ⟨(1 <<< (hi + 1)) - (1 <<< lo)⟩

def union (a b : ByteSet) : ByteSet := ⟨a.bits ||| b.bits⟩

/-- 含まないバイトの全て（ASCIIでないバイトも含む） -/
def negate (a : ByteSet) : ByteSet := ⟨((1 <<< 256) - 1) ^^^ a.bits⟩

def has (a : ByteSet) (b : Nat) : Bool := a.bits.testBit b

end ByteSet

/-- バイトの並びについての正規表現 -/
inductive Regex where
  /-- 空の並び -/
  | eps
  /-- 集合の中の1バイト -/
  | set (s : ByteSet)
  | seq (a b : Regex)
  | alt (a b : Regex)
  | star (a : Regex)
  | plus (a : Regex)
  deriving Repr, Inhabited

namespace Regex

/-- 空の並びに一致するかどうか -/
def nullable : Regex → Bool
  | .eps => true
  | .set _ => false
  | .seq a b => a.nullable && b.nullable
  | .alt a b => a.nullable || b.nullable
  | .star _ => true
  | .plus a => a.nullable

/-- バイトの並びそのものに一致する正規表現 -/
def ofBytes : List Nat → Regex
  | [] => .eps
  | [b] => .set (.single b)
  | b :: rest => .seq (.set (.single b)) (ofBytes rest)

end Regex

/-- 正規表現の中の位置（バイトに一致する場所と、規則の終わりの印） -/
structure Positions where
  /-- 位置ごとの、一致するバイトの集合（終わりの印は空） -/
  sets : Array ByteSet := #[]
  /-- 位置ごとの、次に来られる位置 -/
  follow : Array (List Nat) := #[]
  /-- 位置ごとの、終わりの印が表す規則の番号（印でなければ `none`） -/
  ends : Array (Option Nat) := #[]

namespace Positions

/-- 位置を1つ足し、その番号を返す -/
def add (p : Positions) (s : ByteSet) (rule : Option Nat := none) : Nat × Positions :=
  (p.sets.size, { sets := p.sets.push s, follow := p.follow.push [], ends := p.ends.push rule })

/-- `froms` のそれぞれの次に、`tos` が来られるようにする -/
def link (p : Positions) (froms tos : List Nat) : Positions :=
  { p with follow := froms.foldl (fun f i => f.modify i (tos ++ ·)) p.follow }

end Positions

/-- 正規表現の一部の性質（空の並びに一致するか、先頭になれる位置、末尾になれる位置） -/
structure Info where
  nullable : Bool
  first : List Nat
  last : List Nat

/-- 正規表現に位置を割り当て、次に来られる位置を求める -/
def Regex.place : Regex → Positions → Info × Positions
  | .eps, p => ({ nullable := true, first := [], last := [] }, p)
  | .set s, p =>
    let (i, p) := p.add s
    ({ nullable := false, first := [i], last := [i] }, p)
  | .seq a b, p =>
    let (x, p) := a.place p
    let (y, p) := b.place p
    ({ nullable := x.nullable && y.nullable
       first := if x.nullable then x.first ++ y.first else x.first
       last := if y.nullable then x.last ++ y.last else y.last }, p.link x.last y.first)
  | .alt a b, p =>
    let (x, p) := a.place p
    let (y, p) := b.place p
    ({ nullable := x.nullable || y.nullable, first := x.first ++ y.first, last := x.last ++ y.last }, p)
  | .star a, p =>
    let (x, p) := a.place p
    ({ nullable := true, first := x.first, last := x.last }, p.link x.last x.first)
  | .plus a, p =>
    let (x, p) := a.place p
    ({ nullable := x.nullable, first := x.first, last := x.last }, p.link x.last x.first)

/-- 小さい順に並べ、重複を除く -/
def sortDedup (xs : List Nat) : List Nat :=
  let rec go : List Nat → List Nat → List Nat
    | [], acc => acc.reverse
    | x :: rest, [] => go rest [x]
    | x :: rest, y :: acc => if x == y then go rest (y :: acc) else go rest (x :: y :: acc)
  go (xs.mergeSort (· ≤ ·)) []

/-- 字句の規則をまとめた決定性のオートマトン -/
structure Dfa where
  /-- バイトから類へ（256個） -/
  classOf : Array Nat
  /-- 類の数 -/
  classes : Nat
  /-- 状態と類から、次の状態に1を足したものへ（`0` は、行き先が無い） -/
  trans : Array Nat
  /-- 状態から、そこで一致する規則のうち最も先に書かれたものの番号へ（無ければ `rules`） -/
  accept : Array Nat
  /-- 規則の数 -/
  rules : Nat
  deriving Inhabited

namespace Dfa

/-- 状態の数 -/
def states (d : Dfa) : Nat := d.accept.size

/-- どの集合でも区別されないバイトを1つの類にまとめる（返すのは、バイトから類への表と、類の代表のバイト） -/
def byteClasses (sets : List ByteSet) : Array Nat × Array Nat := Id.run do
  let mut ids : Std.HashMap (List Bool) Nat := {}
  let mut classOf : Array Nat := Array.replicate 256 0
  let mut reps : Array Nat := #[]
  for b in [0:256] do
    let sig := sets.map (·.has b)
    match ids[sig]? with
    | some c => classOf := classOf.set! b c
    | none =>
      let c := reps.size
      ids := ids.insert sig c
      reps := reps.push b
      classOf := classOf.set! b c
  return (classOf, reps)

/--
規則の正規表現（書かれた順）から、オートマトンを作る。
状態の数が `limit` を超えたら、作るのをやめて `none` を返す。
-/
def make (regexes : List Regex) (limit : Nat := 50000) : Option Dfa := Id.run do
  -- 規則ごとに、正規表現の後ろへ終わりの印を置く
  let mut pos : Positions := {}
  let mut start : List Nat := []
  let mut rule := 0
  for r in regexes do
    let (info, p) := r.place pos
    let (stop, p) := p.add .empty (some rule)
    pos := p.link info.last [stop]
    start := start ++ info.first ++ (if info.nullable then [stop] else [])
    rule := rule + 1
  let rules := rule
  let distinct := pos.sets.foldl (init := ([] : List ByteSet)) fun acc s => if acc.contains s then acc else s :: acc
  let (classOf, reps) := byteClasses distinct
  let classes := reps.size
  -- 位置ごとの、一致する類
  let posClasses := pos.sets.map fun s => (List.range classes).filter fun c => s.has reps[c]!
  let first := sortDedup start
  let mut ids : Std.HashMap (List Nat) Nat := ({} : Std.HashMap (List Nat) Nat).insert first 0
  let mut states : Array (List Nat) := #[first]
  let mut trans : Array Nat := #[]
  let mut accept : Array Nat := #[]
  let mut i := 0
  for _ in [0:limit] do
    if i >= states.size then break
    let st := states[i]!
    accept := accept.push (st.foldl (fun m p => match pos.ends[p]! with
      | some r => min m r
      | none => m) rules)
    let mut buckets : Array (List Nat) := Array.replicate classes []
    for p in st do
      let next := pos.follow[p]!
      if !next.isEmpty then
        for c in posClasses[p]! do
          buckets := buckets.modify c (next ++ ·)
    for c in [0:classes] do
      let bucket := buckets[c]!
      if bucket.isEmpty then
        trans := trans.push 0
      else
        let key := sortDedup bucket
        match ids[key]? with
        | some id => trans := trans.push (id + 1)
        | none =>
          let id := states.size
          ids := ids.insert key id
          states := states.push key
          trans := trans.push (id + 1)
    i := i + 1
  if i < states.size then return none
  return some { classOf, classes, trans, accept, rules }

/--
位置 `i` から読み進め、最も長く一致したところの、終わりの位置と規則を返す。
`stop` と `rule` は、ここまでで最も長い一致で、一致が無ければ `rule` は規則の数である。
-/
def longest (d : Dfa) (bytes : ByteArray) : Nat → Nat → Nat → Nat → Nat → Nat × Nat
  | 0, _, _, stop, rule => (stop, rule)
  | fuel + 1, i, state, stop, rule =>
    if i < bytes.size then
      let next := d.trans[state * d.classes + d.classOf[bytes[i]!.toNat]!]!
      if next == 0 then (stop, rule)
      else
        let found := d.accept[next - 1]!
        if found < d.rules then longest d bytes fuel (i + 1) (next - 1) (i + 1) found
        else longest d bytes fuel (i + 1) (next - 1) stop rule
    else (stop, rule)

/-- 一致した範囲（読み飛ばす字句を含む） -/
structure Lexeme where
  /-- 規則の番号 -/
  rule : Nat
  start : Nat
  stop : Nat
  deriving Repr, BEq, Inhabited

/--
入力を、先頭から順に、最も長く一致する規則で分ける（同じ長さなら、先に書かれた規則）。
どの規則にも一致しない位置があれば、そこで止まり、その位置も返す。
-/
def lexemes (d : Dfa) (bytes : ByteArray) : Array Lexeme × Option Nat :=
  let rec go : Nat → Nat → Array Lexeme → Array Lexeme × Option Nat
    | 0, pos, acc => (acc, if pos < bytes.size then some pos else none)
    | fuel + 1, pos, acc =>
      if pos < bytes.size then
        let (stop, rule) := d.longest bytes (bytes.size - pos + 1) pos 0 pos d.rules
        -- 空の並びにしか一致しないときも、先へ進めないので止める
        if rule < d.rules && stop > pos then go fuel stop (acc.push { rule, start := pos, stop })
        else (acc, some pos)
      else (acc, none)
  go (bytes.size + 1) 0 #[]

/-- どの入力でも選ばれない規則の番号 -/
def neverChosen (d : Dfa) : List Nat :=
  (List.range d.rules).filter fun r => !d.accept.contains r

end Dfa

end CmVerify.Bnf
