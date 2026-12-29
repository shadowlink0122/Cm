import CmVerify.Bnf.Parse.Table

/-!
# 構文解析

字句の並びが、文法の開始の規則に一致するかどうかを決める（Earleyの方法）。

- 左再帰、曖昧な文法、空に導出できる規則を、そのまま扱える（先読みの数に決まりは無い）
- 字句ごとに、そこまでの入力と矛盾しない「項目」（生成規則の中の位置と、その生成規則が始まった字句の番号）の集合を作る
- 規則を予測するときは、次の字句から始められる生成規則だけを足す
- 空に導出できる規則は、予測するときに、読み終えたものとして先へ進める（空の導出を、後から完了させない）
- 項目は、作った元の項目を1つだけ覚えているので、一致したときに、導出を1つ取り出せる
- 既にある項目を、別の導出でもう一度作ったことを覚えているので、取り出した導出の項目に別の作り方があれば、入力に2通りの導出がある（曖昧である）と分かる
- 繰り返しは、項目の数で決まる回数で必ず止まり、再帰の深さは入力の大きさで増えない
- 項目の数は、ほぼ入力の大きさに比例するが、右再帰の規則が深く入れ子になる入力では、入れ子の深さの2乗になる（途中の項目を省く工夫は、していない）
-/

namespace CmVerify.Bnf.Parse

/-- 構文解析の途中の状態 -/
structure Chart where
  /-- 項目の位置 -/
  state : Array Nat
  /-- 項目の生成規則が始まった字句の番号 -/
  origin : Array Nat
  /-- 項目の左辺を待っている項目の並びの番号 -/
  slot : Array Nat
  /-- 1つ前の位置の項目（番号 + 1。予測した項目は 0） -/
  pred : Array Nat
  /-- 点の前の記号の導出（終端と、予測した項目は 0、空の導出は 1、他は、右辺の終わりまで読んだ項目の番号 + 2） -/
  child : Array Nat
  /-- 同じ並びの、1つ前の項目（番号 + 1。無ければ 0） -/
  next : Array Nat
  /-- 並びごとの、最後の項目（番号 + 1。無ければ 0） -/
  heads : Array Nat
  /-- 非終端ごとの、最後に並びを作った集合（番号 + 1） -/
  slotSet : Array Nat
  /-- 非終端ごとの、最後に作った並びの番号 -/
  slotId : Array Nat
  /-- 位置ごとの、最後に項目を足した集合（番号 + 1） -/
  seenSet : Array Nat
  /-- 位置ごとの、最後に足した集合での、初めの項目の始まり -/
  seenOrigin : Array Nat
  /-- 今の集合で、同じ位置の2つ目からの項目（`位置 * 上限 + 始まり`） -/
  extra : Std.HashSet Nat
  /--
  既にある項目を、別の導出でもう一度作ったときの記録。
  項目の目印（`(位置 * 上限 + 始まり) * 上限 + 集合`）と、点の前の記号の導出（`child` と同じ形）が、交互に入る。
  -/
  twice : Array Nat
  deriving Inhabited

namespace Chart

/-- 項目の数 -/
@[inline] def size (c : Chart) : Nat := c.state.size

/-- 空の状態（`states` は位置の数、`nts` は非終端の数） -/
def empty (states nts : Nat) : Chart := {
  state := #[], origin := #[], slot := #[], pred := #[], child := #[], next := #[], heads := #[]
  slotSet := Array.replicate nts 0, slotId := Array.replicate nts 0
  seenSet := Array.replicate states 0, seenOrigin := Array.replicate states 0, extra := {}, twice := #[] }

/-- 項目を足す（同じ項目が既にあるかどうかは、調べない） -/
def push (c : Chart) (s o sl pred child : Nat) : Chart :=
  match c with
  | ⟨state, origin, slot, preds, childs, next, heads, slotSet, slotId, seenSet, seenOrigin, extra, twice⟩ =>
    ⟨state.push s, origin.push o, slot.push sl, preds.push pred, childs.push child, next.push 0, heads, slotSet, slotId,
      seenSet, seenOrigin, extra, twice⟩

/--
集合 `i` に、まだ無ければ項目を足す（`bound` は、始まりの上限）。
既にあれば、同じ項目に別の導出があるので、項目の目印と、その導出を覚えておく。
-/
def add (c : Chart) (bound i s o sl pred child : Nat) : Chart :=
  if c.seenSet[s]! != i + 1 then
    match c with
    | ⟨state, origin, slot, preds, childs, next, heads, slotSet, slotId, seenSet, seenOrigin, extra, twice⟩ =>
      ⟨state.push s, origin.push o, slot.push sl, preds.push pred, childs.push child, next.push 0, heads, slotSet, slotId,
        seenSet.set! s (i + 1), seenOrigin.set! s o, extra, twice⟩
  else if c.seenOrigin[s]! == o || c.extra.contains (s * bound + o) then
    match c with
    | ⟨state, origin, slot, preds, childs, next, heads, slotSet, slotId, seenSet, seenOrigin, extra, twice⟩ =>
      ⟨state, origin, slot, preds, childs, next, heads, slotSet, slotId, seenSet, seenOrigin, extra,
        (twice.push ((s * bound + o) * bound + i)).push child⟩
  else
    match c with
    | ⟨state, origin, slot, preds, childs, next, heads, slotSet, slotId, seenSet, seenOrigin, extra, twice⟩ =>
      ⟨state.push s, origin.push o, slot.push sl, preds.push pred, childs.push child, next.push 0, heads, slotSet, slotId,
        seenSet, seenOrigin, extra.insert (s * bound + o), twice⟩

/-- 集合 `i` で、非終端 `b` を待つ項目の並びを作る -/
def openSlot (c : Chart) (b i : Nat) : Chart :=
  match c with
  | ⟨state, origin, slot, preds, childs, next, heads, slotSet, slotId, seenSet, seenOrigin, extra, twice⟩ =>
    -- 並びの番号は、`heads` に足す前に求める（足した後にも `heads` を使うと、足すたびに配列の全体が複写される）
    let id := heads.size
    ⟨state, origin, slot, preds, childs, next, heads.push 0, slotSet.set! b (i + 1), slotId.set! b id,
      seenSet, seenOrigin, extra, twice⟩

/-- 項目 `j` を、並び `sl` に足す -/
def wait (c : Chart) (sl j : Nat) : Chart :=
  match c with
  | ⟨state, origin, slot, preds, childs, next, heads, slotSet, slotId, seenSet, seenOrigin, extra, twice⟩ =>
    let last := heads[sl]!
    ⟨state, origin, slot, preds, childs, next.set! j last, heads.set! sl (j + 1), slotSet, slotId, seenSet, seenOrigin, extra, twice⟩

/-- 次の集合を始める -/
def nextSet (c : Chart) : Chart := if c.extra.isEmpty then c else { c with extra := {} }

end Chart

/--
右辺の終わりまで読んだ項目 `j` の左辺を待っていた項目を、1つ先の位置へ進めて、集合 `i` に足す。
`w` は、待っていた項目の並びの、次に見る項目（番号 + 1）である。
-/
def complete (bound i j : Nat) : Nat → Nat → Chart → Chart
  | 0, _, c => c
  | fuel + 1, w, c =>
    if w == 0 then c
    else
      let k := w - 1
      let rest := c.next[k]!
      complete bound i j fuel rest (c.add bound i (c.state[k]! + 1) c.origin[k]! c.slot[k]! w (j + 2))

/-- 集合 `i` の項目 `j` から、同じ集合に入る項目を足す（`cls` は、次の字句の類） -/
def step (t : Table) (cls bound i j : Nat) (c : Chart) : Chart :=
  let s := c.state[j]!
  let a := t.after[s]!
  if a == 0 then
    -- 空の導出は、予測するときに先へ進めてあるので、ここでは扱わない
    if c.origin[j]! < i then complete bound i j c.size c.heads[c.slot[j]!]! c else c
  else if a % 2 == 1 then c
  else
    let b := a / 2 - 1
    let c :=
      if c.slotSet[b]! == i + 1 then c
      else
        -- 並びの番号は、作った後の状態から読む（作る前の `heads` を後で使うと、`heads` に足すたびに配列の全体が複写される）
        let c := c.openSlot b i
        let sl := c.slotId[b]!
        (t.prodsOf[b]!).foldl (init := c) fun c p =>
          if t.predicts[cls * t.prods.size + p]! != 0 then c.push t.base[p]! i sl 0 0 else c
    let c := c.wait c.slotId[b]! j
    if t.nullable[b]! then c.add bound i (s + 1) c.origin[j]! c.slot[j]! (j + 1) 1 else c

/-- 集合 `i` の項目を、`j` 番目から順に調べて、同じ集合に入る項目を全て足す -/
def closure (t : Table) (cls bound i : Nat) : Nat → Nat → Chart → Chart
  | 0, _, c => c
  | fuel + 1, j, c => if j < c.size then closure t cls bound i fuel (j + 1) (step t cls bound i j c) else c

/-- `j` 番目から `stop` 番目の手前までの項目のうち、次の字句（類は `cls`）を読めるものを、1つ先の位置へ進めて足す -/
def scan (t : Table) (cls stop : Nat) : Nat → Nat → Chart → Chart
  | 0, _, c => c
  | fuel + 1, j, c =>
    if j < stop then
      let s := c.state[j]!
      let a := t.after[s]!
      if a % 2 == 1 && t.scans[cls * t.terms.size + (a - 1) / 2]! != 0 then
        scan t cls stop fuel (j + 1) (c.push (s + 1) c.origin[j]! c.slot[j]! (j + 1) 0)
      else scan t cls stop fuel (j + 1) c
    else c

/-- 集合を順に作った結果 -/
structure Sets where
  chart : Chart
  /-- 最後に作った集合の番号と、その初めの項目の番号 -/
  last : Nat
  start : Nat
  /-- 最後に作った集合から、次の字句を読めなかったかどうか -/
  stuck : Bool
  deriving Inhabited

/--
集合 `i` から順に、集合を作る（`classes` は、字句の類の後ろに、入力の終わりの類を足したもの）。
`start` は、集合 `i` の初めの項目の番号である。
-/
def build (t : Table) (classes : Array Nat) : Nat → Nat → Nat → Chart → Sets
  | 0, i, start, c => { chart := c, last := i, start, stuck := true }
  | fuel + 1, i, start, c =>
    let cls := classes[i]!
    let c := closure t cls classes.size i (t.states * (i + 1) + 1) start c.nextSet
    if i + 1 ≥ classes.size then { chart := c, last := i, start, stuck := false }
    else
      let stop := c.size
      let c := scan t cls stop (stop - start) start c
      if c.size == stop then { chart := c, last := i, start, stuck := true }
      else build t classes fuel (i + 1) stop c

/--
集合 `e` の項目 `j` から、作った元の項目をたどり、点の前の記号の導出を集める。
読み終えた項目は、その集合と一緒に `stack` に、空の導出の選択肢は `out` に足す。
`mark` のときは、たどった項目の目印（`Chart.twice` と同じ形）を `live` に足す。
-/
def trace (t : Table) (c : Chart) (bound : Nat) (mark : Bool) :
    Nat → Nat → Nat → Array Nat → Array Nat → Std.HashSet Nat → Array Nat × Array Nat × Std.HashSet Nat
  | 0, _, _, stack, out, live => (stack, out, live)
  | fuel + 1, j, e, stack, out, live =>
    let live := if mark then live.insert ((c.state[j]! * bound + c.origin[j]!) * bound + e) else live
    let child := c.child[j]!
    let pred := c.pred[j]!
    if child ≥ 2 then
      -- 非終端を読んだ項目の1つ前の項目は、その非終端の導出が始まった集合にある
      let k := child - 2
      let stack := (stack.push k).push e
      if pred == 0 then (stack, out, live) else trace t c bound mark fuel (pred - 1) c.origin[k]! stack out live
    else
      let out := if child == 1 then out ++ t.emptyAlts[t.after[c.state[j]! - 1]! / 2 - 1]! else out
      -- 終端を読んだ項目の1つ前の項目は、1つ前の集合に、空の導出で進めた項目の1つ前の項目は、同じ集合にある
      if pred == 0 then (stack, out, live) else trace t c bound mark fuel (pred - 1) (if child == 1 then e else e - 1) stack out live

/--
`stack` の項目（右辺の終わりまで読んだ項目と、その集合の組）の導出が使った選択肢を、`out` に足す。
`mark` のときは、導出に使った項目の目印を `live` に足す。
-/
def collect (t : Table) (c : Chart) (bound : Nat) (mark : Bool) :
    Nat → Array Nat → Array Nat → Std.HashSet Nat → Array Nat × Std.HashSet Nat
  | 0, _, out, live => (out, live)
  | fuel + 1, stack, out, live =>
    if stack.size < 2 then (out, live)
    else
      let e := stack[stack.size - 1]!
      let j := stack[stack.size - 2]!
      let out := match t.prods[t.owner[c.state[j]!]!]!.alt with
        | some a => out.push a
        | none => out
      let (stack, out, live) := trace t c bound mark c.size j e stack.pop.pop out live
      collect t c bound mark fuel stack out live

/--
取り出した導出の項目（目印は `live`）のうち、別の導出でもう一度作ったものについて、その別の導出が、点の前の記号に使った選択肢（同じものは、1つにまとめる）。
1つでもあれば、入力の全体に、取り出した導出とは別の導出がある（空の導出どうしの違いは、数えない）。
`bound` は、目印を作ったときの、始まりの上限である。
-/
def clashes (t : Table) (c : Chart) (bound : Nat) (live : Std.HashSet Nat) : Array Nat := Id.run do
  let mut out : Array Nat := #[]
  for k in [0:c.twice.size:2] do
    let key := c.twice[k]!
    if live.contains key then
      let child := c.twice[k + 1]!
      let found :=
        if child ≥ 2 then
          let p := t.prods[t.owner[c.state[child - 2]!]!]!
          p.alt <|> t.within[p.lhs]!
        else
          -- 別の導出が、点の前の非終端を空に導出した
          let b := t.after[key / bound / bound - 1]! / 2 - 1
          t.within[b]! <|> (t.emptyAlts[b]!)[0]?
      if let some a := found then
        if !out.contains a then out := out.push a
  return out

/-- 構文解析の結果 -/
inductive Outcome where
  /--
  開始の規則に一致した。
  `uses` は、導出の1つが使った選択肢の番号で、使った回数だけ入る。
  `twice` は、入力に別の導出もあるときに、その導出が使う選択肢の番号である（`clashes`。空なら、空の導出どうしの違いを除いて、導出は1通りである）。
  -/
  | ok (uses : Array Nat) (twice : Array Nat)
  /--
  一致しない。
  `index` は、一番先まで読めた位置の字句の番号（字句の数と同じなら、入力の終わり）で、`expected` は、そこに書ける字句である。
  -/
  | stop (index : Nat) (expected : List String)
  deriving Repr, BEq, Inhabited

/-- 一致したかどうか -/
def Outcome.passed : Outcome → Bool
  | .ok _ _ => true
  | .stop _ _ => false

/-- 集合の項目の、点の次に書ける終端の集合 -/
def expectedAt (t : Table) (c : Chart) (start : Nat) : Nat :=
  (List.range (c.size - start)).foldl (init := 0) fun set k =>
    let a := t.after[c.state[start + k]!]!
    if a == 0 then set else if a % 2 == 1 then set ||| (1 <<< ((a - 1) / 2)) else set ||| t.first[a / 2 - 1]!

/-- 字句の並びが、開始の規則に一致するかどうかを決める -/
def Table.parse (t : Table) (tokens : Array Token) : Outcome :=
  let classes := (tokens.map t.classOf).push t.endClass
  let first := ((Chart.empty t.states t.nts.size).openSlot (t.nts.size - 1) 0).push t.base[t.top]! 0 0 0 0
  let sets := build t classes classes.size 0 0 first
  let c := sets.chart
  let goal := t.base[t.top]! + 1
  let found := (List.range (c.size - sets.start)).find? fun k => c.state[sets.start + k]! == goal
  match sets.stuck, found with
  | false, some k =>
    let mark := !c.twice.isEmpty
    let (uses, live) := collect t c classes.size mark (c.size + 1) #[sets.start + k, sets.last] #[] {}
    .ok uses (clashes t c classes.size live)
  | _, _ => .stop sets.last (t.termTexts (expectedAt t c sets.start))

/-- 一致しなかった位置の説明（`ファイル:行:列: …` の形） -/
def describe (file : String) (tokens : Array Token) (index : Nat) (expected : List String) (limit : Nat := 8) : String :=
  let shown := "、".intercalate (expected.take limit)
  let more := if expected.length > limit then s!" ほか {expected.length - limit} 個" else ""
  let want := if expected.isEmpty then "ここには、何も書けない" else s!"ここに書ける字句: {shown}{more}"
  match tokens[index]? with
  | some tok => s!"{file}:{tok.line}:{tok.col}: 構文の規則に一致しない字句 `{tok.text}`（{want}）"
  | none =>
    match tokens.back? with
    | some tok => s!"{file}:{tok.line}:{tok.col}: 最後の字句 `{tok.text}` の後ろで、入力が終わっている（{want}）"
    | none => s!"{file}:1:1: 入力に字句が無い（{want}）"

end CmVerify.Bnf.Parse
