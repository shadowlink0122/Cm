import CmVerify.Bnf.Parse.Table

/-!
# 出力の文法の表

合成した出力の文法（名前が `.output` で終わる文法）の構文の規則を、先読みで選択肢を決める構文解析の表にする。

- `*`、`+`、`?`、`( )` は、補助の規則に直す（`X*` は `A ::= 空 | X B` と `B ::= 空 | X B`、`X+` は `X A` で、`A` と `B` は `X*` と同じ、`X?` は `A ::= 空 | X`）
  - 繰り返しを、初めの1回（`+` は2回目）を書くかどうかの規則 `A` と、その後ろを続けるかどうかの規則 `B` に分けるのは、`*` の中身を1回も書かない形と、`+` の中身をちょうど1回書く形を、`A` の空の生成規則を使った回数で数えるためである（`Output/Usage.lean`）
  - `A` と `B` は、読める入力も、後ろに来る字句も同じなので、先読みで決められない所は、`A` でだけ確かめる
- 規則ごとに、選択肢の先頭に来る字句の並び（2個まで）を求め、選択肢どうしで重ならないことを確かめる（重なる所は `conflicts` に入れる）
- 重ならなければ、次の字句から（それで決まらない所は、その次の字句も見て）、使う選択肢を引く表ができる
- 字句の並びは、字句の類（一致する終端の集合が同じ字句の集まり）の並びで持つ。入力の終わりも、1つの類にする

選択肢の後ろに来る字句は、規則が使われる全ての場所のものを合わせて求める（使われる場所ごとには分けない）。
-/

namespace CmVerify.Bnf.Output

open CmVerify.Bnf.Parse (Terminal Sym AltInfo Prod Builder Env altName)

/-- 先読みに使う字句の数 -/
def lookahead : Nat := 2

/-- 出力の文法（先読みで選択肢を決められる形に書く文法）の名前かどうか -/
def isOutput (name : String) : Bool := name == "output" || name.endsWith ".output"

/-- 補助の規則の種類（生成規則は、`group` のほかは、中身を使わないもの、使うもの、の順に並べる） -/
inductive Shape where
  /-- `*` の、初めの1回を書くかどうか -/
  | star
  /-- `+` の、2回目を書くかどうか -/
  | plus
  /-- `*` と `+` の、その後ろを続けるかどうか（`head` は、同じ繰り返しの `star` か `plus` の規則） -/
  | more (head : Nat)
  /-- `?` -/
  | opt
  /-- `( )` の中の `|` -/
  | group
  deriving Repr, BEq, Inhabited

/-- 補助の規則の出どころ -/
structure Helper where
  shape : Shape
  /-- 書いてある選択肢の番号 -/
  alt : Nat
  /-- 書いてある行（中の初めのリテラルか、規則の名前の行） -/
  line : Nat
  deriving Repr, Inhabited

/-- 繰り返しの後ろを続けるかどうかの規則なら、同じ繰り返しの初めの規則 -/
def Helper.head (h : Helper) : Option Nat :=
  match h.shape with
  | .more head => some head
  | _ => none

/-- 表を作る途中の状態 -/
structure Lowering where
  b : Builder
  /-- 非終端ごとの、補助の規則の出どころ（文法の規則は `none`） -/
  helpers : Array (Option Helper)

namespace Lowering

/-- 補助の規則を足す -/
def fresh (s : Lowering) (owner : String) (h : Helper) : Nat × Lowering :=
  let (id, b) := s.b.fresh owner
  (id, { b, helpers := s.helpers.push (some h) })

def prod (s : Lowering) (lhs : Nat) (rhs : List Sym) : Lowering := { s with b := s.b.prod lhs rhs }

/-- 繰り返しの補助の規則を2つ足す（初めの1回を書くかどうかの規則と、その後ろを続けるかどうかの規則。`shape` は `star` か `plus`） -/
def freshLoop (s : Lowering) (owner : String) (shape : Shape) (alt line : Nat) : Nat × Nat × Lowering :=
  let (id, s) := s.fresh owner { shape, alt, line }
  let (rest, s) := s.fresh owner { shape := .more id, alt, line }
  (id, rest, s)

/-- 繰り返しの2つの補助の規則に、同じ生成規則（空と、中身の後ろに `rest` を続けたもの）を足す -/
def loop (s : Lowering) (id rest : Nat) (body : List Sym) : Lowering :=
  (((s.prod id []).prod id (body ++ [.nt rest])).prod rest []).prod rest (body ++ [.nt rest])

end Lowering

/-- 式の中の初めのリテラルか規則の名前の行（無ければ `fallback`） -/
def lineOf (e : Expr) (fallback : Nat) : Nat :=
  match e.leaves.head? with
  | some (.lit _ line) => line
  | some (.cls _ _ line) => line
  | some (.ref _ line) => line
  | _ => fallback

mutual
  /-- 式を記号の並びにする（`owner` は式を書いた規則の名前、`alt` と `line` は式を書いた選択肢の番号と行） -/
  def lower (env : Env) (owner : String) (alt line : Nat) : Expr → Lowering → List Sym × Lowering
    | .lit text l, s =>
      let (out, b) := Parse.lower env owner (.lit text l) s.b
      (out, { s with b })
    | .cls negated ranges l, s =>
      let (out, b) := Parse.lower env owner (.cls negated ranges l) s.b
      (out, { s with b })
    | .ref name l, s =>
      let (out, b) := Parse.lower env owner (.ref name l) s.b
      (out, { s with b })
    | .seq xs, s => lowerSeq env owner alt line xs s
    | .alt xs, s =>
      let (id, s) := s.fresh owner { shape := .group, alt, line := lineOf (.alt xs) line }
      ([.nt id], lowerChoices env owner alt line id xs s)
    | .star x, s =>
      let (id, rest, s) := s.freshLoop owner .star alt (lineOf x line)
      let (body, s) := lower env owner alt line x s
      ([.nt id], s.loop id rest body)
    | .plus x, s =>
      let (id, rest, s) := s.freshLoop owner .plus alt (lineOf x line)
      let (body, s) := lower env owner alt line x s
      (body ++ [.nt id], s.loop id rest body)
    | .opt x, s =>
      let (id, s) := s.fresh owner { shape := .opt, alt, line := lineOf x line }
      let (body, s) := lower env owner alt line x s
      ([.nt id], (s.prod id []).prod id body)
  /-- 式の並びを、記号の並びにする -/
  def lowerSeq (env : Env) (owner : String) (alt line : Nat) : List Expr → Lowering → List Sym × Lowering
    | [], s => ([], s)
    | x :: xs, s =>
      let (head, s) := lower env owner alt line x s
      let (tail, s) := lowerSeq env owner alt line xs s
      (head ++ tail, s)
  /-- `( )` の中の選択肢を、補助の規則 `id` の生成規則にする -/
  def lowerChoices (env : Env) (owner : String) (alt line id : Nat) : List Expr → Lowering → Lowering
    | [], s => s
    | x :: xs, s =>
      let (body, s) := lower env owner alt line x s
      lowerChoices env owner alt line id xs (s.prod id body)
end

/-- リテラルの字句の類の集合から、前の字句から離して書ける類がある字句の、続けて書く類を除く（`lits` は、リテラルの字句の数） -/
def dropGlued (lits : Nat) (set : Nat) : Nat :=
  (List.range lits).foldl (init := set) fun out l =>
    if out.testBit (2 * l) && out.testBit (2 * l + 1) then out ^^^ (1 <<< (2 * l + 1)) else out

/-- 集合（ビット）に含まれる番号を、小さい順に並べる -/
def bitsOf (set : Nat) : Array Nat := Id.run do
  let mut out := #[]
  let mut rest := set
  for _ in [0:set.log2 + 1] do
    if rest == 0 then break
    let i := (rest &&& (rest ^^^ (rest - 1))).log2
    out := out.push i
    rest := rest ^^^ (1 <<< i)
  return out

/-- 字句の類の並び（初めの2個まで）の集合 -/
structure Seqs where
  /-- 空の並びを含むかどうか -/
  eps : Bool
  /-- 長さ1の並び（類のビット） -/
  one : Nat
  /-- 長さ2以上の並びの初めの2個（1つ目の類ごとの、2つ目の類のビット） -/
  two : Array Nat
  /-- `two` に並びがある、1つ目の類のビット -/
  lead : Nat
  deriving BEq, Inhabited

namespace Seqs

/-- 空の集合 -/
def none (classes : Nat) : Seqs := { eps := false, one := 0, two := Array.replicate classes 0, lead := 0 }

/-- 空の並びだけの集合 -/
def unit (classes : Nat) : Seqs := { none classes with eps := true }

/-- 類の集合 `set` の、長さ1の並びの集合 -/
def single (classes : Nat) (set : Nat) : Seqs := { none classes with one := set }

/-- 空でない並びの、初めの類 -/
def heads (s : Seqs) : Nat := s.one ||| s.lead

/-- 和 -/
def union (x y : Seqs) : Seqs := Id.run do
  let mut two := x.two
  for c in bitsOf y.lead do
    two := two.modify c (· ||| y.two[c]!)
  return { eps := x.eps || y.eps, one := x.one ||| y.one, two, lead := x.lead ||| y.lead }

/-- `x` の並びの後ろに `y` の並びを続けたものの、初めの2個まで -/
def append (x y : Seqs) : Seqs := Id.run do
  let heads := y.heads
  let mut two := x.two
  let mut lead := x.lead
  if heads != 0 then
    for c in bitsOf x.one do
      two := two.modify c (· ||| heads)
    lead := lead ||| x.one
  if x.eps then
    for c in bitsOf y.lead do
      two := two.modify c (· ||| y.two[c]!)
    lead := lead ||| y.lead
  return {
    eps := x.eps && y.eps
    one := (if x.eps then y.one else 0) ||| (if y.eps then x.one else 0)
    two, lead }

/-- 長さが2に満たない並びを含まないかどうか（後ろに何を続けても、変わらない） -/
def full (s : Seqs) : Bool := !s.eps && s.one == 0

end Seqs

/-- 記号の並び `rhs` の `start` 番目から後ろの、先頭に来る字句の類の並び -/
def seqsOf (classes : Nat) (termSets : Array Nat) (first : Array Seqs) (rhs : Array Sym) (start : Nat := 0) : Seqs := Id.run do
  let mut acc := Seqs.unit classes
  for k in [start:rhs.size] do
    if acc.full then break
    acc := acc.append (match rhs[k]! with
      | .term id => Seqs.single classes termSets[id]!
      | .nt id => first[id]!)
  return acc

/-- 非終端ごとの、先頭に来る字句の類の並び -/
def firsts (classes nts : Nat) (termSets : Array Nat) (prods : Array Prod) : Array Seqs := Id.run do
  let mut first := Array.replicate nts (Seqs.none classes)
  -- 集合は増えるだけなので、変わらなくなるまで繰り返せば止まる（回数の上限は、集合の大きさの合計）
  for _ in [0:nts * (classes * classes + classes + 1) + 1] do
    let mut changed := false
    for p in prods do
      let next := first[p.lhs]!.union (seqsOf classes termSets first p.rhs)
      if next != first[p.lhs]! then
        first := first.set! p.lhs next
        changed := true
    if !changed then break
  return first

/--
非終端ごとの、後ろに来る字句の類の並び（必ず2個で、入力が終わった後は、入力の終わりの類で埋める）。
規則が使われる全ての場所の、後ろの並びを合わせる。
-/
def follows (classes nts : Nat) (termSets : Array Nat) (first : Array Seqs) (prods : Array Prod) (start : Nat) : Array Seqs := Id.run do
  let stop := classes - 1
  let ended : Seqs := { Seqs.none classes with two := (Array.replicate classes 0).set! stop (1 <<< stop), lead := 1 <<< stop }
  let mut follow := (Array.replicate nts (Seqs.none classes)).set! start ended
  for _ in [0:nts * (classes * classes + 1) + 1] do
    let mut changed := false
    for p in prods do
      for s in p.rhs, k in [0:p.rhs.size] do
        if let .nt id := s then
          let next := follow[id]!.union ((seqsOf classes termSets first p.rhs (k + 1)).append follow[p.lhs]!)
          if next != follow[id]! then
            follow := follow.set! id next
            changed := true
    if !changed then break
  return follow

/-- 先読みで決められない所 -/
structure Conflict where
  /-- 非終端 -/
  nt : Nat
  /-- 重なる2つの生成規則（先に書いた方が先） -/
  first : Nat
  second : Nat
  /-- 重なる字句の類の並び（初めの数個） -/
  samples : List (Nat × Nat)
  deriving Repr, Inhabited

/-- 出力の構文解析の表 -/
structure Table where
  alts : Array AltInfo
  terms : Array Terminal
  /-- 非終端の名前（補助の規則は、元の規則の名前に番号を付けたもの） -/
  nts : Array String
  /-- 非終端ごとの、補助の規則の出どころ（文法の規則は `none`） -/
  helpers : Array (Option Helper)
  prods : Array Prod
  /-- 非終端ごとの生成規則（書いた順） -/
  prodsOf : Array (Array Nat)
  /-- 開始の規則 -/
  start : Nat
  /-- 字句の種類の名前（読み飛ばさないもの） -/
  kinds : Array String
  kindIds : Std.HashMap String Nat
  /-- リテラルを分けた字句の、文字列と番号 -/
  litIds : Std.HashMap String Nat
  /-- リテラルを分けた字句の種類の番号 -/
  litKinds : Array Nat
  litTexts : Array String
  /-- 字句の類の数（最後の類は、入力の終わり） -/
  classes : Nat
  /-- 類と終端ごとの、一致するかどうか（`類 * 終端の数 + 終端`） -/
  scans : ByteArray
  /-- 終端ごとの、一致する類の集合 -/
  termSets : Array Nat
  /-- 非終端が空に導出できるかどうか -/
  nullable : Array Bool
  /-- 非終端ごとの、先頭に来る類の集合 -/
  heads : Array Nat
  /--
  非終端と次の字句の類ごとの、使う生成規則（`非終端 * 類の数 + 類`）。
  0 は使える生成規則が無いこと、`p + 1` は生成規則 `p`、それより大きい値 `生成規則の数 + 1 + k` は、その次の字句の類で `choose2[k]` から選ぶことを表す。
  -/
  choose1 : Array Nat
  /-- 次の字句だけでは決まらない所の、生成規則と、その次の字句の類の集合 -/
  choose2 : Array (Array (Nat × Nat))
  /-- 字句を1つも読まずに自分自身に戻る規則（左再帰） -/
  cycles : List Nat
  /-- 先読みで決められない所（左再帰があるときは、求めない） -/
  conflicts : List Conflict
  deriving Inhabited

namespace Table

/-- 入力の終わりの類 -/
def endClass (t : Table) : Nat := t.classes - 1

/-- 字句の類（一致する終端の集合が同じ字句は、同じ類になる） -/
def classOf (t : Table) (token : Token) : Nat :=
  let kind := (t.kindIds[token.kind]?).getD t.kinds.size
  match t.litIds[token.text]? with
  | some l => if t.litKinds[l]! == kind then 2 * l + (if token.glued then 1 else 0) else 2 * t.litKinds.size + kind
  | none => 2 * t.litKinds.size + kind

/-- 類の書き方（リテラルの字句は `'x'`、ほかは字句の種類の名前） -/
def className (t : Table) (c : Nat) : String :=
  if c + 1 == t.classes then "入力の終わり"
  else if c < 2 * t.litKinds.size then
    s!"'{t.litTexts[c / 2]!}'" ++ (if c % 2 == 1 then "（前の字句に続けて書く）" else "")
  else t.kinds[c - 2 * t.litKinds.size]!

/--
類の集合を、報告に出す形の並びにする。

- 字句の種類の名前があれば、その種類のリテラルは出さない（種類の名前に一致する所は、その種類のどの字句にも一致するため）
- リテラルは、前の字句から離して書ける類があれば、続けて書く類は出さない
-/
def classTexts (t : Table) (set : Nat) : List String :=
  let lits := t.litKinds.size
  (bitsOf set).toList.filterMap fun c =>
    if c + 1 == t.classes then some (t.className c)
    else if c < 2 * lits then
      if set.testBit (2 * lits + t.litKinds[c / 2]!) then none
      else if c % 2 == 1 && set.testBit (c - 1) then none
      else some (t.className c)
    else some (t.className c)

/-- 重なる字句の並びの書き方 -/
def pairText (t : Table) (pair : Nat × Nat) : String :=
  if pair.2 + 1 == t.classes then s!"{t.className pair.1} と入力の終わり" else s!"{t.className pair.1} {t.className pair.2}"

/-- 生成規則を書いた選択肢（補助の規則の生成規則は、補助の規則を書いた選択肢） -/
def altOf (t : Table) (p : Nat) : Option AltInfo :=
  let prod := t.prods[p]!
  match prod.alt, t.helpers[prod.lhs]! with
  | some a, _ => t.alts[a]?
  | none, some h => t.alts[h.alt]?
  | none, none => none

end Table

/-- 字句を1つも読まずに自分自身に戻る非終端 -/
def cyclesOf (nts : Nat) (prods : Array Prod) (nullable : Array Bool) : List Nat := Id.run do
  -- 非終端ごとの、字句を読まずに先頭に来る非終端の集合
  let mut left := Array.replicate nts 0
  for p in prods do
    for s in p.rhs do
      match s with
      | .term _ => break
      | .nt id =>
        left := left.modify p.lhs (· ||| (1 <<< id))
        if !nullable[id]! then break
  for _ in [0:nts + 1] do
    let mut changed := false
    for a in [0:nts] do
      let next := (bitsOf left[a]!).foldl (init := left[a]!) fun set b => set ||| left[b]!
      if next != left[a]! then
        left := left.set! a next
        changed := true
    if !changed then break
  return (List.range nts).filter fun a => left[a]!.testBit a

/--
合成した文法 `v` の規則と、その字句解析器から、表を作る。
開始の規則は、`start`（無ければ、文法の `@start`）である。
-/
def Table.make (v : View) (lexer : Lexer) (start : Option String := none) : Except (List String) Table := do
  let rules := (v.rules.filter (·.kind == .rule)).toArray
  let some startName := start <|> v.grammar.start.map (·.1)
    | throw [s!"文法 {v.grammar.name} に、`@start` が無い"]
  let ruleIds : Std.HashMap String Nat := rules.zipIdx.foldl (init := {}) fun m (r, i) => m.insert r.name i
  let some startId := ruleIds[startName]?
    | throw [s!"開始の規則 {startName} が、構文の規則でない"]
  let env : Env := { lexer, rules := ruleIds, tokens := (v.rules.filter (·.kind == .token)).map (·.name) }
  let mut s : Lowering := { b := { nts := rules.map (·.name) }, helpers := Array.replicate rules.size none }
  for r in rules, i in [0:rules.size] do
    for a in r.alts do
      -- `@reject` で受け付けないことにした選択肢は、文法の表す入力に含めない
      if a.rejected.isSome then continue
      let id := s.b.alts.size
      let name := altName a
      if s.b.alts.any fun x => x.rule == r.name && x.name == name then
        s := { s with b := s.b.fail s!"規則 {r.name} の選択肢 {name} が2つあり、見分けられない" }
      s := { s with b := { s.b with alts := s.b.alts.push { rule := r.name, name, file := a.file, line := a.line } } }
      let (body, s') := lower env r.name id a.line a.body s
      s := { s' with b := s'.b.prod i body (some id) }
  let b := s.b
  if !b.errors.isEmpty then throw b.errors
  let nts := b.nts.size
  let prods := b.prods
  let terms := b.terms
  let prodsOf := prods.zipIdx.foldl (init := Array.replicate nts #[]) fun out (p, i) => out.modify p.lhs (·.push i)
  -- 字句の類
  let kinds := ((lexer.names.zip lexer.skips).filterMap fun (n, skip) => if skip then none else some n)
  let kindIds : Std.HashMap String Nat := kinds.zipIdx.foldl (init := {}) fun m (n, i) => m.insert n i
  let mut litIds : Std.HashMap String Nat := {}
  let mut litKinds : Array Nat := #[]
  let mut litTexts : Array String := #[]
  let mut problems : List String := []
  for t in terms do
    if let .lit kind text _ := t then
      let k := (kindIds[kind]?).getD kinds.size
      match litIds[text]? with
      | some l =>
        if litKinds[l]! != k then problems := problems ++ [s!"リテラルの字句 '{text}' が、2つの種類の字句になる"]
      | none =>
        litIds := litIds.insert text litKinds.size
        litKinds := litKinds.push k
        litTexts := litTexts.push text
  if !problems.isEmpty then throw problems
  let classes := 2 * litKinds.size + kinds.size + 1
  let fits := fun (c : Nat) (t : Terminal) =>
    if c < 2 * litKinds.size then
      let l := c / 2
      match t with
      | .kind name => kindIds[name]? == some litKinds[l]!
      | .lit _ text glued => text == litTexts[l]! && (!glued || c % 2 == 1)
    else
      match t with
      | .kind name => kindIds[name]? == some (c - 2 * litKinds.size)
      | .lit _ _ _ => false
  let mut scans := ByteArray.emptyWithCapacity (classes * terms.size)
  let mut termSets := Array.replicate terms.size 0
  for c in [0:classes] do
    for t in terms, id in [0:terms.size] do
      let ok := c + 1 < classes && fits c t
      scans := scans.push (if ok then 1 else 0)
      if ok then termSets := termSets.modify id (· ||| (1 <<< c))
  -- 先頭に来る字句と、後ろに来る字句
  let (nullable, _) := Parse.nullables nts prods
  let cycles := cyclesOf nts prods nullable
  let first := firsts classes nts termSets prods
  let follow := follows classes nts termSets first prods startId
  let ahead := prods.map fun p => (seqsOf classes termSets first p.rhs).append follow[p.lhs]!
  -- 選択肢を引く表と、重なる所
  let mut choose1 := Array.replicate (nts * classes) 0
  let mut choose2 : Array (Array (Nat × Nat)) := #[]
  let mut conflicts : List Conflict := []
  for a in [0:nts] do
    let own := prodsOf[a]!
    let lead := own.foldl (init := 0) fun set p => set ||| ahead[p]!.lead
    for c in bitsOf lead do
      let fit := own.filter fun p => ahead[p]!.two[c]! != 0
      if fit.size == 1 then choose1 := choose1.set! (a * classes + c) (fit[0]! + 1)
      else
        choose1 := choose1.set! (a * classes + c) (prods.size + 1 + choose2.size)
        choose2 := choose2.push (fit.map fun p => (p, ahead[p]!.two[c]!))
    -- 繰り返しの後ろを続けるかどうかの規則は、初めの1回の規則と同じ所で重なるので、確かめない
    let again := (s.helpers[a]!.bind (·.head)).isSome
    if cycles.isEmpty && !again then
      for p in own, i in [0:own.size] do
        for q in own.extract (i + 1) own.size do
          -- 1つ目の字句の類のうち、2つ目の字句の類も重なるもの
          let hit := (bitsOf (ahead[p]!.lead &&& ahead[q]!.lead)).foldl (init := 0) fun set c =>
            if ahead[p]!.two[c]! &&& ahead[q]!.two[c]! != 0 then set ||| (1 <<< c) else set
          let samples := (bitsOf (dropGlued litKinds.size hit)).foldl (init := ([] : List (Nat × Nat))) fun out c =>
            let both := dropGlued litKinds.size (ahead[p]!.two[c]! &&& ahead[q]!.two[c]!)
            if out.length ≥ 3 then out else out ++ ((bitsOf both).toList.take (3 - out.length)).map fun d => (c, d)
          if hit != 0 then conflicts := conflicts ++ [{ nt := a, first := p, second := q, samples }]
  return {
    alts := b.alts, terms, nts := b.nts, helpers := s.helpers, prods, prodsOf, start := startId
    kinds, kindIds, litIds, litKinds, litTexts, classes, scans, termSets, nullable
    heads := first.map (·.heads), choose1, choose2, cycles, conflicts }

end CmVerify.Bnf.Output
