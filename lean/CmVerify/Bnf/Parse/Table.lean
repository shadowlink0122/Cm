import CmVerify.Bnf.Load
import CmVerify.Bnf.Lex

/-!
# 構文解析の表

合成した文法（`View`）の構文の規則を、構文解析が使う表にする。

- `*`、`+`、`?`、`( )` は、補助の規則に直す（`X*` は `A ::= 空 | A X`、`X+` は `A ::= X | A X`、`X?` は `A ::= 空 | X`）
- リテラルは、字句の規則で字句に分け、その並びにする（2つ目からの字句は、前の字句とくっついているものにだけ一致する）
- 字句の規則の名前は、その種類の字句1つにする
- 空に導出できる規則と、規則の先頭に来る字句の集合を、先に求めておく
-/

namespace CmVerify.Bnf.Parse

/-- 終端の記号（字句1つに一致する） -/
inductive Terminal where
  /-- 字句の規則の名前（その種類の字句） -/
  | kind (name : String)
  /-- リテラルを分けた字句の1つ（`glued` は、前の字句とくっついているものにだけ一致すること） -/
  | lit (kind text : String) (glued : Bool)
  deriving Repr, BEq, Hashable, Inhabited

/-- 報告に出す形 -/
def Terminal.text : Terminal → String
  | .kind name => name
  | .lit _ text false => s!"'{text}'"
  | .lit _ text true => s!"'{text}'（前の字句に続けて書く）"

/-- 記号 -/
inductive Sym where
  /-- 終端の番号 -/
  | term (id : Nat)
  /-- 非終端（規則）の番号 -/
  | nt (id : Nat)
  deriving Repr, BEq, Inhabited

/-- 文法の選択肢 -/
structure AltInfo where
  rule : String
  /-- 名前（名前を省略した選択肢は、参照している規則の名前） -/
  name : String
  file : String
  line : Nat
  deriving Repr, Inhabited

/-- 一覧や報告に書く形（`規則.名前`） -/
def AltInfo.label (a : AltInfo) : String := s!"{a.rule}.{a.name}"

/-- 生成規則（右辺が記号の並びだけの規則） -/
structure Prod where
  lhs : Nat
  rhs : Array Sym
  /-- 元の選択肢の番号（補助の規則は `none`） -/
  alt : Option Nat
  deriving Repr, Inhabited

/-- 表を作る途中の状態 -/
structure Builder where
  /-- 非終端の名前（補助の規則は、元の規則の名前に番号を付けたもの） -/
  nts : Array String := #[]
  prods : Array Prod := #[]
  terms : Array Terminal := #[]
  termIds : Std.HashMap Terminal Nat := {}
  alts : Array AltInfo := #[]
  errors : List String := []

namespace Builder

/-- 終端の番号（無ければ足す） -/
def term (b : Builder) (t : Terminal) : Nat × Builder :=
  match b.termIds[t]? with
  | some id => (id, b)
  | none => (b.terms.size, { b with terms := b.terms.push t, termIds := b.termIds.insert t b.terms.size })

/-- 補助の規則を足す -/
def fresh (b : Builder) (owner : String) : Nat × Builder :=
  (b.nts.size, { b with nts := b.nts.push s!"{owner}#{b.nts.size}" })

def prod (b : Builder) (lhs : Nat) (rhs : List Sym) (alt : Option Nat := none) : Builder :=
  { b with prods := b.prods.push { lhs, rhs := rhs.toArray, alt } }

def fail (b : Builder) (message : String) : Builder := { b with errors := b.errors ++ [message] }

end Builder

/-- 規則の名前から記号を決めるのに使うもの -/
structure Env where
  lexer : Lexer
  /-- 構文の規則の名前と番号 -/
  rules : Std.HashMap String Nat
  /-- 字句の規則（`@token`）の名前 -/
  tokens : List String

mutual
  /-- 式を記号の並びにする（`owner` は、式を書いた規則の名前） -/
  def lower (env : Env) (owner : String) : Expr → Builder → List Sym × Builder
    | .lit text _, b =>
      match env.lexer.literal text with
      | .ok parts =>
        parts.zipIdx.foldl (init := ([], b)) fun (out, b) ((kind, piece), k) =>
          let (id, b) := b.term (.lit kind piece (k != 0))
          (out ++ [.term id], b)
      | .error why => ([], b.fail s!"規則 {owner} のリテラル '{text}' を字句に分けられない（{why}）")
    | .cls _ _ _, b => ([], b.fail s!"規則 {owner} に、文字の集合 `[ ]` がある")
    | .ref name _, b =>
      match env.rules[name]? with
      | some id => ([.nt id], b)
      | none =>
        if env.tokens.contains name then
          let (id, b) := b.term (.kind name)
          ([.term id], b)
        else ([], b.fail s!"規則 {owner} が参照する {name} が、構文の規則でも字句の規則でもない")
    | .seq xs, b => lowerSeq env owner xs b
    | .alt xs, b =>
      let (id, b) := b.fresh owner
      ([.nt id], lowerChoices env owner id xs b)
    | .star x, b =>
      let (id, b) := b.fresh owner
      let (body, b) := lower env owner x b
      ([.nt id], (b.prod id []).prod id (.nt id :: body))
    | .plus x, b =>
      let (id, b) := b.fresh owner
      let (body, b) := lower env owner x b
      ([.nt id], (b.prod id body).prod id (.nt id :: body))
    | .opt x, b =>
      let (id, b) := b.fresh owner
      let (body, b) := lower env owner x b
      ([.nt id], (b.prod id []).prod id body)
  /-- 式の並びを、記号の並びにする -/
  def lowerSeq (env : Env) (owner : String) : List Expr → Builder → List Sym × Builder
    | [], b => ([], b)
    | x :: xs, b =>
      let (head, b) := lower env owner x b
      let (tail, b) := lowerSeq env owner xs b
      (head ++ tail, b)
  /-- `( )` の中の選択肢を、補助の規則 `id` の生成規則にする -/
  def lowerChoices (env : Env) (owner : String) (id : Nat) : List Expr → Builder → Builder
    | [], b => b
    | x :: xs, b =>
      let (body, b) := lower env owner x b
      lowerChoices env owner id xs (b.prod id body)
end

/-- 構文解析の表 -/
structure Table where
  alts : Array AltInfo
  terms : Array Terminal
  /-- 非終端の名前（最後は、開始の規則を右辺に持つ、足した規則） -/
  nts : Array String
  /-- 補助の規則を書いた選択肢（文法の規則と、足した開始の規則は `none`） -/
  within : Array (Option Nat)
  prods : Array Prod
  /-- 足した開始の生成規則の番号 -/
  top : Nat
  -- 位置（生成規則の中の点の位置）ごとの表。生成規則 `p` の位置は `base[p]` から、右辺の長さ + 1 個ある
  /-- 位置の次の記号（0 は右辺の終わり、奇数は終端 `(v - 1) / 2`、0 でない偶数は非終端 `v / 2 - 1`） -/
  after : Array Nat
  /-- 位置が属する生成規則 -/
  owner : Array Nat
  base : Array Nat
  /-- 非終端ごとの生成規則（右辺が空のものを除く） -/
  prodsOf : Array (Array Nat)
  nullable : Array Bool
  /-- 非終端を空に導出するときに使う選択肢 -/
  emptyAlts : Array (Array Nat)
  /-- 非終端の先頭に来る終端の集合（終端の番号のビット） -/
  first : Array Nat
  /-- 字句の種類の名前と番号 -/
  kindIds : Std.HashMap String Nat
  /-- リテラルを分けた字句の、文字列と番号 -/
  litIds : Std.HashMap String Nat
  /-- リテラルを分けた字句の種類の番号 -/
  litKinds : Array Nat
  /-- 字句の類の数（最後の類は、入力の終わり） -/
  classes : Nat
  /-- 類と終端ごとの、一致するかどうか（`類 * 終端の数 + 終端`） -/
  scans : ByteArray
  /-- 類と生成規則ごとの、その類の字句から始められるかどうか（`類 * 生成規則の数 + 生成規則`） -/
  predicts : ByteArray
  deriving Inhabited

namespace Table

/-- 位置の数 -/
def states (t : Table) : Nat := t.after.size

/-- 入力の終わりの類 -/
def endClass (t : Table) : Nat := t.classes - 1

/-- 字句の類（一致する終端の集合が同じ字句は、同じ類になる） -/
def classOf (t : Table) (token : Token) : Nat :=
  let kind := (t.kindIds[token.kind]?).getD t.kindIds.size
  match t.litIds[token.text]? with
  | some l => if t.litKinds[l]! == kind then 2 * l + (if token.glued then 1 else 0) else 2 * t.litKinds.size + kind
  | none => 2 * t.litKinds.size + kind

/-- 終端の集合を、報告に出す形の並びにする（同じ形は1つにまとめる） -/
def termTexts (t : Table) (set : Nat) : List String :=
  (List.range t.terms.size).foldl (init := []) fun out id =>
    if set.testBit id then
      let text := t.terms[id]!.text
      if out.contains text then out else out ++ [text]
    else out

end Table

/-- 空に導出できる非終端と、そのときに使う選択肢を求める -/
def nullables (nts : Nat) (prods : Array Prod) : Array Bool × Array (Array Nat) := Id.run do
  let mut nullable := Array.replicate nts false
  let mut used : Array (Array Nat) := Array.replicate nts #[]
  for _ in [0:nts + 1] do
    let mut changed := false
    for p in prods do
      if !nullable[p.lhs]! then
        let empty := p.rhs.all fun
          | .term _ => false
          | .nt id => nullable[id]!
        if empty then
          let inner := p.rhs.foldl (init := (#[] : Array Nat)) fun out s =>
            match s with
            | .term _ => out
            | .nt id => out ++ used[id]!
          nullable := nullable.set! p.lhs true
          used := used.set! p.lhs (p.alt.toArray ++ inner)
          changed := true
    if !changed then break
  return (nullable, used)

/-- 記号の並びの先頭に来る終端の集合 -/
def firstOf (nullable : Array Bool) (first : Array Nat) (rhs : Array Sym) : Nat := Id.run do
  let mut set := 0
  for s in rhs do
    match s with
    | .term id =>
      set := set ||| (1 <<< id)
      break
    | .nt id =>
      set := set ||| first[id]!
      if !nullable[id]! then break
  return set

/-- 非終端の先頭に来る終端の集合を求める -/
def firsts (nts : Nat) (prods : Array Prod) (nullable : Array Bool) : Array Nat := Id.run do
  let mut first := Array.replicate nts 0
  for _ in [0:nts + 1] do
    let mut changed := false
    for p in prods do
      let set := first[p.lhs]! ||| firstOf nullable first p.rhs
      if set != first[p.lhs]! then
        first := first.set! p.lhs set
        changed := true
    if !changed then break
  return first

/-- 選択肢の名前（名前を省略した選択肢は、参照している規則の名前） -/
def altName (a : Alt) : String :=
  match a.name, a.body with
  | some n, _ => n
  | none, .ref n _ => n
  | none, _ => s!"{a.line}行"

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
  let mut b : Builder := { nts := rules.map (·.name) }
  let mut within : Array (Option Nat) := Array.replicate rules.size none
  for r in rules, i in [0:rules.size] do
    for a in r.alts do
      -- `@reject` で受け付けないことにした選択肢は、文法の表す入力に含めない
      if a.rejected.isSome then continue
      let id := b.alts.size
      let name := altName a
      if b.alts.any fun x => x.rule == r.name && x.name == name then
        b := b.fail s!"規則 {r.name} の選択肢 {name} が2つあり、見分けられない"
      b := { b with alts := b.alts.push { rule := r.name, name, file := a.file, line := a.line } }
      let (body, b') := lower env r.name a.body b
      b := b'.prod i body (some id)
      within := within ++ Array.replicate (b.nts.size - within.size) (some id)
  within := within.push none
  let top := b.prods.size
  b := (b.fresh "開始").2.prod (b.nts.size) [.nt startId]
  if !b.errors.isEmpty then throw b.errors
  let nts := b.nts.size
  let prods := b.prods
  let terms := b.terms
  let (nullable, emptyAlts) := nullables nts prods
  let first := firsts nts prods nullable
  -- 位置ごとの表
  let mut after : Array Nat := #[]
  let mut owner : Array Nat := #[]
  let mut base : Array Nat := #[]
  let mut prodsOf : Array (Array Nat) := Array.replicate nts #[]
  for p in prods, i in [0:prods.size] do
    base := base.push after.size
    for s in p.rhs do
      after := after.push (match s with
        | .term id => 2 * id + 1
        | .nt id => 2 * id + 2)
      owner := owner.push i
    after := after.push 0
    owner := owner.push i
    if !p.rhs.isEmpty then prodsOf := prodsOf.modify p.lhs (·.push i)
  -- 字句の類
  let kinds := (lexer.names.zip lexer.skips).filterMap fun (n, skip) => if skip then none else some n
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
  -- 類ごとの、一致する終端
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
  let mut predicts := ByteArray.emptyWithCapacity (classes * prods.size)
  let prodFirst := prods.map fun p => firstOf nullable first p.rhs
  for c in [0:classes] do
    let mut set := 0
    for t in terms, id in [0:terms.size] do
      let ok := c + 1 < classes && fits c t
      scans := scans.push (if ok then 1 else 0)
      if ok then set := set ||| (1 <<< id)
    for f in prodFirst do
      predicts := predicts.push (if f &&& set != 0 then 1 else 0)
  return {
    alts := b.alts, terms, nts := b.nts, within, prods, top, after, owner, base, prodsOf, nullable, emptyAlts, first
    kindIds, litIds, litKinds, classes, scans, predicts }

end CmVerify.Bnf.Parse
