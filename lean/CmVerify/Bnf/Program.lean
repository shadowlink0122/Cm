import CmVerify.Bnf.Parse.Earley
import CmVerify.Bnf.Prepare
import CmVerify.Str

/-!
# 最小のプログラム

合成した文法の選択肢ごとに、その選択肢を使う、できるだけ短い入力を、開始の規則から作る。
作った入力を実装に読ませて、構文エラーにならないことを確かめるのに使う（文法が、実装より広くないことの確認）。

- 規則ごとの、一番短い導出と、開始の規則からその規則までの、周りの字句が一番少ない使い方を、先に求めておく
- 選択肢の中の `?`、`*`、`+`、`( )` の分かれ方のうち、選択肢の一番短い入力に現れないものにも、それを使う入力を作る
  （省略できる部分を書いた形、繰り返しを1回増やした形、`( )` の中の別の選択）
- 字句の規則の名前には、種類ごとに決めた例（`examples`）を当てる
- 文法を変えたときの探索のために、選択肢の中の規則の1つを、その規則の別の選択肢にした入力も作れる（組み合わせ）
-/

namespace CmVerify.Bnf.Program

open CmVerify.Bnf.Parse

/-- 字句の種類ごとの例（その種類の字句1つになることは、`exampleOf` が確かめる） -/
def examples : List (String × String) := [
  ("identifier", "a"),
  ("integer_literal", "0"),
  ("float_literal", "0.0"),
  ("char_literal", "'a'"),
  ("string_literal", "\"a\""),
  ("masked_binary_literal", "0b?")]

/-- 字句の規則 `kind` の例（例が無いか、その種類の字句1つにならなければ、理由を返す） -/
def exampleOf (lx : Lexer) (table : List (String × String)) (kind : String) : Except String String :=
  match table.lookup kind with
  | none => .error s!"字句の規則 {kind} の例が無い（`lean/CmVerify/Bnf/Program.lean` の `examples` に足す）"
  | some text =>
    match lx.tokenizeString text with
    | .ok #[tok] =>
      if tok.kind == kind && tok.text == text then .ok text
      else .error s!"字句の規則 {kind} の例 `{text}` が、{tok.kind} の字句になる"
    | _ => .error s!"字句の規則 {kind} の例 `{text}` が、1つの字句にならない"

/-- 作れないことを表す長さ -/
def never : Nat := 1000000000

/-- 記号の並びの、一番短い導出の字句の数 -/
def lengthOf (len : Array Nat) (rhs : Array Sym) : Nat :=
  rhs.foldl (init := 0) fun n s =>
    match s with
    | .term _ => n + 1
    | .nt id => min never (n + len[id]!)

/-- 非終端ごとの、一番短い導出の字句の数と、そのときに使う生成規則 -/
def shortest (t : Table) : Array Nat × Array Nat := Id.run do
  let mut len := Array.replicate t.nts.size never
  let mut best := Array.replicate t.nts.size 0
  for _ in [0:t.nts.size + 1] do
    let mut changed := false
    for p in t.prods, i in [0:t.prods.size] do
      let total := lengthOf len p.rhs
      if total < len[p.lhs]! then
        len := len.set! p.lhs total
        best := best.set! p.lhs i
        changed := true
    if !changed then break
  return (len, best)

/--
非終端ごとの、開始の規則からその非終端までの使い方のうち、周りの字句が一番少ないもの。
返すのは、周りの字句の数と、使い方（生成規則と、右辺の中の位置）である。
-/
def contexts (t : Table) (len : Array Nat) : Array Nat × Array (Nat × Nat) := Id.run do
  let mut around := (Array.replicate t.nts.size never).set! (t.nts.size - 1) 0
  let mut via := Array.replicate t.nts.size (0, 0)
  for _ in [0:t.nts.size + 1] do
    let mut changed := false
    for p in t.prods, i in [0:t.prods.size] do
      let outer := around[p.lhs]!
      let total := lengthOf len p.rhs
      if outer < never && total < never then
        for s in p.rhs, k in [0:p.rhs.size] do
          if let .nt id := s then
            let cost := outer + total - len[id]!
            if cost < around[id]! then
              around := around.set! id cost
              via := via.set! id (i, k)
              changed := true
    if !changed then break
  return (around, via)

/-- 入力を作るのに使う表 -/
structure Plan where
  table : Table
  /-- 非終端ごとの、一番短い導出の字句の数 -/
  len : Array Nat
  /-- 非終端ごとの、一番短い導出に使う生成規則 -/
  best : Array Nat
  /-- 非終端ごとの、周りの字句の数 -/
  around : Array Nat
  /-- 非終端ごとの、周りの字句が一番少ない使い方 -/
  via : Array (Nat × Nat)
  deriving Inhabited

def Plan.make (t : Table) : Plan :=
  let (len, best) := shortest t
  let (around, via) := contexts t len
  { table := t, len, best, around, via }

namespace Plan

mutual
  /-- 記号の並びを、一番短い導出で、終端の並びにする -/
  def spell (p : Plan) : Nat → List Sym → Array Nat → Array Nat
    | _, [], out => out
    | fuel, .term id :: rest, out => spell p fuel rest (out.push id)
    | fuel, .nt id :: rest, out => spell p fuel rest (grow p fuel id out)
  /-- 非終端を、一番短い導出で、終端の並びにする -/
  def grow (p : Plan) : Nat → Nat → Array Nat → Array Nat
    | 0, _, out => out
    | fuel + 1, id, out => spell p fuel p.table.prods[p.best[id]!]!.rhs.toList out
end

/-- 記号の並びの、一番短い導出の終端の並び -/
def shortestOf (p : Plan) (rhs : Array Sym) : Array Nat := spell p (p.table.nts.size + 1) rhs.toList #[]

/-- 非終端 `id` の導出 `inner` を、開始の規則からの、周りの字句が一番少ない入力にする -/
def wrap (p : Plan) : Nat → Nat → Array Nat → Array Nat
  | 0, _, inner => inner
  | fuel + 1, id, inner =>
    if id + 1 == p.table.nts.size then inner
    else
      let (q, k) := p.via[id]!
      let prod := p.table.prods[q]!
      wrap p fuel prod.lhs (p.shortestOf (prod.rhs.extract 0 k) ++ inner ++ p.shortestOf (prod.rhs.extract (k + 1) prod.rhs.size))

/-- 生成規則 `q` を使う、一番短い入力（終端の並び）。作れなければ `none` -/
def input (p : Plan) (q : Nat) : Option (Array Nat) :=
  let prod := p.table.prods[q]!
  if lengthOf p.len prod.rhs ≥ never || p.around[prod.lhs]! ≥ never then none
  else some (wrap p (p.table.nts.size + 1) prod.lhs (p.shortestOf prod.rhs))

end Plan

/-- 非終端ごとの、全ての生成規則 -/
def byLhs (t : Table) : Array (Array Nat) :=
  t.prods.zipIdx.foldl (init := Array.replicate t.nts.size #[]) fun out (p, i) => out.modify p.lhs (·.push i)

mutual
  /--
  非終端 `id` の導出のうち、生成規則を1つ選び、残りを一番短い導出にしたもの。
  補助の規則（`?`、`*`、`+`、`( )`）は、その中に書いた規則の選び方まで進み（`depth` 段まで）、
  規則1つを参照するだけの選択肢は、参照した規則の選び方まで進む。
  -/
  def slotVariants (p : Plan) (all : Array (Array Nat)) : Nat → Nat → Nat → List (Array Nat)
    | 0, _, _ => []
    | fuel + 1, depth, id =>
      all[id]!.toList.flatMap fun r =>
        let rhs := p.table.prods[r]!.rhs
        if p.table.within[id]!.isSome then
          if depth == 0 then [] else p.shortestOf rhs :: seqVariants p all fuel (depth - 1) rhs rhs.size
        else
          match rhs.toList with
          | [.nt child] => slotVariants p all fuel depth child
          | _ => [p.shortestOf rhs]
  /-- 記号の並び `rhs` の、`k` 番目より前の記号の1つを、別の導出にしたもの -/
  def seqVariants (p : Plan) (all : Array (Array Nat)) : Nat → Nat → Array Sym → Nat → List (Array Nat)
    | _, _, _, 0 => []
    | fuel, depth, rhs, k + 1 =>
      let here := match rhs[k]! with
        | .term _ => []
        | .nt id =>
          (slotVariants p all fuel depth id).map fun v =>
            p.shortestOf (rhs.extract 0 k) ++ v ++ p.shortestOf (rhs.extract (k + 1) rhs.size)
      seqVariants p all fuel depth rhs k ++ here
end

/-- 組み合わせを作るときに、規則1つを参照するだけの選択肢をたどる回数の上限 -/
def pairFuel : Nat := 48

/-- 組み合わせを作るときに、補助の規則（`?`、`*`、`+`、`( )`）の中へ進む段の数 -/
def pairDepth : Nat := 2

/-- 終端の並びを、ソースにする（字句の間は空白1つ。前の字句に続けて書く字句の前には、空白を入れない） -/
def render (t : Table) (sample : String → String) (terms : Array Nat) : String :=
  terms.foldl (init := "") fun out id =>
    match t.terms[id]! with
    | .kind name => (if out.isEmpty then "" else out ++ " ") ++ sample name
    | .lit _ text glued => (if out.isEmpty || glued then out else out ++ " ") ++ text

/-- 入力の作り方 -/
inductive Origin where
  /-- 選択肢を使う、一番短い入力 -/
  | alt
  /-- 選択肢の中の分かれ方を使う入力 -/
  | part
  /-- 選択肢と、その中に書く規則の選択肢の、組み合わせ（探索のときだけ作る） -/
  | pair
  deriving Repr, BEq, Inhabited

/-- 確かめる入力 -/
structure Case where
  /-- 名前（選択肢は `規則.名前`、選択肢の中の分かれ方は `規則.名前#番号`、組み合わせは `規則.名前~番号`） -/
  label : String
  origin : Origin
  /-- 選択肢を書いた文法のファイル -/
  file : String
  source : String
  deriving Repr, BEq, Inhabited

/-- 入力を作った結果 -/
structure Cases where
  cases : List Case := []
  errors : List String := []
  deriving Inhabited

/--
文法の全ての選択肢と、選択肢の中の分かれ方について、入力を作る。
選択肢の中の分かれ方のうち、入力が、その選択肢の入力か、同じ選択肢の前の分かれ方の入力と同じになるものは、作らない。
`pairs` なら、選択肢の中の規則の1つを、その規則の別の選択肢にした入力も作る（探索。他の入力と同じになるものは、作らない）。
-/
def cases (t : Table) (lx : Lexer) (table : List (String × String) := examples) (pairs : Bool := false) : Cases := Id.run do
  let plan := Plan.make t
  let mut errors : List String := []
  -- 字句の種類の例
  let mut texts : List (String × String) := []
  for term in t.terms do
    if let .kind name := term then
      if !texts.any (·.1 == name) then
        match exampleOf lx table name with
        | .ok text => texts := texts ++ [(name, text)]
        | .error why => errors := errors ++ [why]
  if !errors.isEmpty then return { errors }
  let sample := fun name => (texts.lookup name).getD name
  let mut out : Array Case := #[]
  -- 選択肢ごとの、選択肢の入力と、分かれ方の入力
  let mut seen : Array (List String) := Array.replicate t.alts.size []
  let mut parts : Array Nat := Array.replicate t.alts.size 0
  -- 選択肢を先に作る（分かれ方の入力を、選択肢の入力と比べるため）
  for prod in t.prods, q in [0:t.prods.size] do
    if let some a := prod.alt then
      match plan.input q with
      | some terms =>
        let source := render t sample terms
        out := out.push { label := t.alts[a]!.label, origin := .alt, file := t.alts[a]!.file, source }
        seen := seen.modify a (source :: ·)
      | none => errors := errors ++ [s!"選択肢 {t.alts[a]!.label} を使う入力を、作れない（開始の規則から届かないか、有限の入力にならない）"]
  for prod in t.prods, q in [0:t.prods.size] do
    if prod.alt.isNone then
      if let some a := t.within[prod.lhs]! then
        parts := parts.modify a (· + 1)
        if let some terms := plan.input q then
          let source := render t sample terms
          if !seen[a]!.contains source then
            out := out.push { label := s!"{t.alts[a]!.label}#{parts[a]!}", origin := .part, file := t.alts[a]!.file, source }
            seen := seen.modify a (source :: ·)
  -- 選択肢と、その中に書く規則の選択肢の、組み合わせ
  if pairs then
    let all := byLhs t
    let mut known : Std.HashSet String := out.foldl (fun m c => m.insert c.source) {}
    for prod in t.prods do
      if let some a := prod.alt then
        if plan.around[prod.lhs]! < never then
          let mut n := 0
          for v in seqVariants plan all pairFuel pairDepth prod.rhs prod.rhs.size do
            let source := render t sample (plan.wrap (t.nts.size + 1) prod.lhs v)
            if !known.contains source then
              n := n + 1
              known := known.insert source
              out := out.push { label := s!"{t.alts[a]!.label}~{n}", origin := .pair, file := t.alts[a]!.file, source }
  return { cases := out.toList, errors }

/-- 同じ入力を1つにまとめたもの -/
structure Program where
  source : String
  /-- この入力を使う選択肢と、選択肢の中の分かれ方の名前 -/
  labels : List String
  /-- 探索のために作った入力かどうか（組み合わせだけが使う入力） -/
  explore : Bool
  deriving Repr, BEq, Inhabited

/-- 同じ入力を、1つにまとめる（順番は、初めに現れた順） -/
def distinct (cases : List Case) : List Program :=
  let (merged, _) := cases.foldl (init := ((#[] : Array Program), ({} : Std.HashMap String Nat))) fun (out, index) c =>
    match index[c.source]? with
    | some i => (out.modify i fun p => { p with labels := p.labels ++ [c.label], explore := p.explore && c.origin == .pair }, index)
    | none => (out.push { source := c.source, labels := [c.label], explore := c.origin == .pair }, index.insert c.source out.size)
  merged.toList

/-- 実装（`cm check`）に入力を読ませた結果 -/
inductive Verdict where
  /-- 構文解析の段階を通った（型の誤りなど、後の段階の診断は、あってもよい） -/
  | accepted
  /-- 通らなかった（`kind` は種類、`detail` は実装の出力から取った説明） -/
  | refused (kind detail : String)
  deriving Repr, BEq, Inhabited

/-- 文字列の中の、初めの `key` より後ろの部分（無ければ、全体） -/
def afterFirst (text key : String) : String :=
  match text.splitOn key with
  | _ :: rest@(_ :: _) => key.intercalate rest
  | _ => text

/--
`cm check --lang=en ファイル` の結果から、実装が入力を受け付けたかどうかを決める（`src/cmd/cm/check.cpp` の出力の形による）。

- 実装は、ファイルが字句解析と構文解析を通ったときだけ、調べたファイルに数える（終わりに `files: 1/1` と出す）
- 構文エラーは、標準エラー出力に `syntax error: ファイル:行:列: 説明` と出る（字句の誤りも同じ形である）
- 型の誤りなどの、後の段階の診断は、調べたファイルに数えた後に出るので、失敗にしない
- `code` は終了コードで、時間切れなどで終わりまでの結果が無ければ `none`（`halt` は、その理由）
-/
def judge (code : Option UInt32) (halt stdout stderr : String) : Verdict :=
  let lines := (stderr.splitOn "\n") ++ (stdout.splitOn "\n")
  match code with
  | none => .refused halt ""
  | some n =>
    if n ≥ 128 then .refused "異常終了" s!"終了コード {n}"
    else if let some line := lines.find? (Str.hasSub · "internal error") then .refused "内部エラー" line
    else if let some line := lines.find? (·.startsWith "syntax error:") then .refused "構文エラー" (afterFirst line ".cm:")
    else if lines.contains "files: 1/1" then .accepted
    else .refused "構文解析の段階を通らない" ((lines.find? (· != "")).getD "出力が無い")

/-- 入力が、文法の開始の規則に一致するかどうか（一致しなければ、理由） -/
def parses (t : Table) (lx : Lexer) (label source : String) : Option String :=
  match lx.tokenize (Prepare.apply [] source.toUTF8).bytes with
  | .error e => some s!"{label}:{e.line}:{e.col}: どの字句の規則にも一致しない: {e.char}"
  | .ok tokens =>
    match t.parse tokens with
    | .ok _ _ => none
    | .stop index expected => some (describe label tokens index expected)

end CmVerify.Bnf.Program
