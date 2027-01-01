import CmVerify.Bnf.Read
import CmVerify.Bnf.Load
import CmVerify.Bnf.Lex
import CmVerify.Bnf.Output.Lookahead

/-!
# BNFの検査

文法のファイルの集まりを読み、誤りを全て返す。

- 書式の誤りがあるファイルと、取り込みをたどれない文法は、そこで止める（それを取り込む文法も、直すまで先の検査をしない）
- 残りの文法は、取り込んだ規則を合わせた文法ごとに検査する（同じ誤りが複数の文法から見つかっても、1回だけ報告する）
- 開始の規則から届かない規則の検査は、全ての文法を合成できたときだけ行う（取り込む側の文法が欠けると、届くかどうかを決められない）
- 出力の文法（名前が `.output` で終わる文法）は、ほかの誤りが無ければ、先読みで選択肢を決められることも確かめる（`Output/Lookahead.lean`）
-/

namespace CmVerify.Bnf

/-- `frontier` から `next` をたどって届く名前を、`seen` に足す -/
def reach (next : String → List String) : Nat → List String → List String → List String
  | 0, _, seen => seen
  | fuel + 1, frontier, seen =>
    let fresh := (frontier.flatMap next).eraseDups.filter (!seen.contains ·)
    if fresh.isEmpty then seen else reach next fuel fresh (seen ++ fresh)

/-- 字句の規則が参照する規則の名前（字句の規則でなければ、たどらない） -/
def lexNext (v : View) (name : String) : List String :=
  match v.find name with
  | some r => if r.kind.lexical then r.refs.map (·.1) else []
  | none => []

/-- `@import` の誤り（取り込む文法が無い、循環している） -/
def importProblems (gs : List Grammar) (g : Grammar) : List Problem :=
  g.imports.filterMap fun (i, line) =>
    if (findGrammar gs i).isNone then
      some { kind := .importMissing, file := g.file, line, message := s!"取り込む文法 {i} が無い" }
    else if i == g.name || (order gs i).contains g.name then
      some { kind := .importCycle, file := g.file, line, message := s!"取り込みが循環している（{i} から、{g.name} に戻る）" }
    else none

/-- 同じ名前の規則が、自分と取り込んだ文法、または取り込んだ文法どうしにある -/
def duplicateProblems (gs : List Grammar) (v : View) : List Problem :=
  let g := v.grammar
  let own := g.rules.filterMap fun r =>
    (v.base.find? (·.name == r.name)).map fun b =>
      ({ kind := .duplicateRule, file := g.file, line := r.line, message := s!"規則 {r.name} は、取り込んだ文法（{b.file}）にもある" } : Problem)
  let (_, between) := g.imports.foldl (init := (([] : List (String × String)), ([] : List Problem))) fun (seen, out) (i, line) =>
    let rules := ((order gs i).filterMap (findGrammar gs)).flatMap (·.rules)
    rules.foldl (init := (seen, out)) fun (seen, out) r =>
      match seen.find? (·.1 == r.name) with
      | some (_, file) =>
        if file == r.file then (seen, out)
        else (seen, out ++ [{ kind := .duplicateRule, file := g.file, line, message := s!"取り込んだ文法の {file} と {r.file} の両方に、規則 {r.name} がある" }])
      | none => (seen ++ [(r.name, r.file)], out)
  own ++ between

/-- `@extend` が、取り込み元に無い規則を指している -/
def extendProblems (v : View) : List Problem :=
  let g := v.grammar
  g.extensions.filterMap fun e =>
    if v.base.any (·.name == e.rule) then none
    else if g.rules.any (·.name == e.rule) then
      some { kind := .extendMissingRule, file := g.file, line := e.line, message := s!"`@extend` の規則 {e.rule} は、この文法の規則である（取り込んだ規則にだけ使い、自分の規則には選択肢を直接足す）" }
    else some { kind := .extendMissingRule, file := g.file, line := e.line, message := s!"`@extend` の規則 {e.rule} が、取り込んだ文法に無い" }

/-- `@reject` が、取り込み元に無い規則や選択肢を指している -/
def rejectProblems (v : View) : List Problem :=
  let g := v.grammar
  let (_, out) := g.rejects.foldl (init := (([] : List (String × String)), ([] : List Problem))) fun (seen, out) j =>
    let mk := fun (kind : Kind) (message : String) => some ({ kind, file := g.file, line := j.line, message } : Problem)
    let p := match v.base.find? (·.name == j.rule) with
      | none => mk .rejectMissingRule s!"`@reject` の規則 {j.rule} が、取り込んだ文法に無い"
      | some r =>
        if !r.alts.any (·.name == some j.alt) then mk .rejectMissingAlt s!"`@reject` の選択肢 {j.rule}.{j.alt} が、取り込んだ文法に無い"
        else if seen.contains (j.rule, j.alt) then mk .rejectDuplicate s!"選択肢 {j.rule}.{j.alt} を、2回 `@reject` している"
        else none
    (seen ++ [(j.rule, j.alt)], out ++ p.toList)
  out

/-- 選択肢の名前の重複と付け忘れ、字句の規則の選択肢の名前 -/
def nameProblems (v : View) : List Problem :=
  v.rules.flatMap fun r =>
    if r.kind.lexical then
      r.alts.filterMap fun a => a.name.map fun n =>
        ({ kind := .lexAltName, file := a.file, line := a.line, message := s!"字句の規則 {r.name} の選択肢には、名前を付けられない: @{n}" } : Problem)
    else
      let (_, out) := r.alts.foldl (init := (([] : List String), ([] : List Problem))) fun (seen, out) a =>
        match a.name with
        | some n =>
          if !seen.contains n then (seen ++ [n], out)
          else if a.extended then
            (seen, out ++ [{ kind := .extendNameDuplicate, file := a.file, line := a.line, message := s!"`@extend` で足した選択肢の名前 {r.name}.{n} が、既にある" }])
          else (seen, out ++ [{ kind := .altNameDuplicate, file := a.file, line := a.line, message := s!"規則 {r.name} に、同じ名前の選択肢 @{n} が2つある" }])
        | none =>
          match a.body with
          | .ref _ _ => (seen, out)
          | _ => (seen, out ++ [{ kind := .altNameMissing, file := a.file, line := a.line, message := s!"規則 {r.name} の選択肢に、名前が無い（省略できるのは、規則の名前が1つだけの選択肢）" }])
      out

/-- 未定義の規則の参照、参照できない種類の規則の参照、構文の規則の中の文字の集合 -/
def refProblems (v : View) : List Problem :=
  v.rules.flatMap fun r =>
    r.alts.flatMap fun a =>
      let refs := a.body.refs.filterMap fun (n, line) =>
        let mk := fun (kind : Kind) (message : String) => some ({ kind, file := a.file, line, message } : Problem)
        match v.find n with
        | none => mk .undefinedRule s!"未定義の規則 {n} を参照している"
        | some t =>
          if r.kind.lexical then
            if t.kind == .fragment then none
            else mk .lexRefNotFragment s!"字句の規則 {r.name} が、`@fragment` でない規則 {n} を参照している"
          else match t.kind with
            | .skip => mk .syntaxRefSkip s!"構文の規則 {r.name} が、読み飛ばす字句の規則 {n} を参照している"
            | .fragment => mk .syntaxRefFragment s!"構文の規則 {r.name} が、字句の規則の部品 {n} を参照している（`@token` の規則を参照する）"
            | _ => none
      let classes := if r.kind.lexical then [] else a.body.leaves.filterMap fun
        | .cls _ _ line => some ({ kind := .syntaxClass, file := a.file, line, message := s!"構文の規則 {r.name} に、文字の集合 `[ ]` は書けない（字句の規則に書く）" } : Problem)
        | _ => none
      refs ++ classes

/-- 字句の規則の再帰 -/
def recursionProblems (v : View) : List Problem :=
  v.rules.filterMap fun r =>
    if !r.kind.lexical then none
    else
      let direct := (r.refs.map (·.1)).eraseDups
      if (reach (lexNext v) (v.rules.length + 1) direct direct).contains r.name then
        some { kind := .lexRecursion, file := r.file, line := r.line, message := s!"字句の規則 {r.name} が、自分自身に戻る参照を持つ（字句の規則は再帰できない）" }
      else none

/-- `@start` の規則が無い、構文の規則でない -/
def startProblems (v : View) : List Problem :=
  let g := v.grammar
  match g.start with
  | none => []
  | some (n, line) =>
    match v.find n with
    | none => [{ kind := .undefinedRule, file := g.file, line, message := s!"`@start` の規則 {n} が未定義である" }]
    | some r =>
      if r.kind == .rule then []
      else [{ kind := .startNotRule, file := g.file, line, message := s!"`@start` の規則 {n} が、構文の規則でない" }]

/-- 字句解析器を作った結果 -/
structure LexStage where
  /-- 字句解析器（字句の規則が無いか、誤りがあれば `none`） -/
  lexer : Option Lexer := none
  /-- `@token` か `@skip` の規則があるかどうか -/
  hasRules : Bool := false
  problems : List Problem := []
  deriving Inhabited

/-- 合成した文法の字句の規則から、字句解析器を作る（`limit` は、オートマトンの状態の数の上限） -/
def LexStage.of (v : View) (limit : Nat) : LexStage :=
  let lexical := v.rules.filter fun r => r.kind == .token || r.kind == .skip
  if lexical.isEmpty then {}
  else
    let table := fragmentTable v.rules
    let regexes := lexical.map fun r => (r, r.toRegex table)
    -- 正規表現にできない規則は、未定義の規則の参照や再帰として、ほかの検査が報告する
    if regexes.any (·.2.isNone) then { hasRules := true }
    else
      let empties := regexes.filterMap fun (r, x) =>
        if (x.map (·.nullable)).getD false then
          some ({ kind := .emptyMatch, file := r.file, line := r.line, message := s!"{r.kind.label} {r.name} が、空の文字列に一致する（字句に分けるときに、先へ進めなくなる）" } : Problem)
        else none
      if !empties.isEmpty then { hasRules := true, problems := empties }
      else match Dfa.make (regexes.filterMap (·.2)) limit with
        | none =>
          { hasRules := true, problems := [{ kind := .lexTooLarge, file := v.grammar.file, line := 1, message := s!"字句の規則が大きすぎる（オートマトンの状態が {limit} 個を超える）" }] }
        | some dfa =>
          let lexer : Lexer := { names := (lexical.map (·.name)).toArray, skips := (lexical.map (·.kind == .skip)).toArray, dfa }
          let never := dfa.neverChosen.filterMap fun i => lexical[i]?.map fun r =>
            ({ kind := .tokenNeverWins, file := r.file, line := r.line, message := s!"{r.kind.label} {r.name} は、どの入力でも選ばれない（一致する入力の全てで、先に書いた規則が、同じ長さで一致する）" } : Problem)
          { lexer := some lexer, hasRules := true, problems := never }

/-- 構文の規則のリテラルを、字句に分けられるかどうか -/
def literalProblems (v : View) (stage : LexStage) : List Problem :=
  v.rules.flatMap fun r =>
    if r.kind.lexical then []
    else r.alts.flatMap fun a => a.body.lits.filterMap fun (text, line) =>
      let scope := if a.file == v.grammar.file then "" else s!"文法 {v.grammar.name} の字句の規則では、"
      let mk := fun (why : String) =>
        some ({ kind := .literalNotTokens, file := a.file, line, message := s!"{scope}リテラル '{text}' を字句に分けられない（{why}）", subject := text } : Problem)
      match stage.lexer with
      | some lx =>
        match lx.literal text with
        | .ok _ => none
        | .error why => mk why
      -- 字句の規則に誤りがあるときは、それを直してから確かめる
      | none => if stage.hasRules then none else mk "字句の規則が無い"

/-- 合成した文法1つの検査 -/
def viewProblems (gs : List Grammar) (v : View) (stage : LexStage) : List Problem :=
  duplicateProblems gs v ++ extendProblems v ++ rejectProblems v ++ nameProblems v ++ refProblems v ++
    recursionProblems v ++ startProblems v ++ stage.problems ++ literalProblems v stage

/--
出力の文法の、先読みで決められない所。
`@start` のある出力の文法を、取り込んだ規則を合わせた形で確かめる（`@start` の無い出力の文法の規則は、取り込む側の文法で確かめる）。
表を作れないときは、その理由を誤りにする（同じ規則を2回書いた、名前の無い選択肢。ほかの理由は、ほかの検査が先に報告するので、ここには来ない）。
-/
def lookaheadProblems (v : View) (stage : LexStage) : List Problem :=
  if !Output.isOutput v.grammar.name || v.grammar.start.isNone then []
  else match stage.lexer with
    | none => []
    | some lx =>
      match Output.Table.make v lx with
      | .ok t => t.problems v
      | .error es =>
        match Output.duplicateProblems v with
        | [] => es.map fun e =>
          { kind := .lookaheadAlt, file := v.grammar.file, line := (v.grammar.start.map (·.2)).getD 1, subject := s!"table:{e}"
            message := s!"出力の構文解析の表を作れないので、先読みを確かめられない: {e}" }
        | found => found

/-- 開始の規則から届く規則の名前（リテラルが分かれる先の字句の規則も含む） -/
def reachable (v : View) (lexer : Option Lexer) : List String :=
  match v.grammar.start with
  | none => []
  | some (s, _) =>
    let next := fun (name : String) =>
      match v.find name with
      | some r =>
        if r.kind != .rule then []
        else r.alts.flatMap fun a =>
          a.body.refs.map (·.1) ++ a.body.lits.flatMap fun (text, _) =>
            match lexer with
            | some lx =>
              match lx.literal text with
              | .ok ts => ts.map (·.1)
              | .error _ => []
            | none => []
      | none => []
    reach next (v.rules.length + 1) [s] [s]

/-- `@token` と `@skip` の規則が使う部品の名前 -/
def usedFragments (v : View) : List String :=
  let roots := (v.rules.filter fun r => r.kind == .token || r.kind == .skip).map (·.name)
  reach (lexNext v) (v.rules.length + 1) roots roots

/--
開始の規則から届かない規則と、使われない部品。
規則は、それを定義した文法か、その文法を取り込んだ文法のどれかで届けばよい。
-/
def reachProblems (gs : List Grammar) (views : List View) (lexers : List (String × Lexer)) : List Problem :=
  let reached := views.map fun v => (v.grammar.name, reachable v (lexers.lookup v.grammar.name))
  let used := views.map fun v => (v.grammar.name, usedFragments v)
  gs.flatMap fun g =>
    let names := g.name :: (importers gs g).map (·.name)
    let reachedHere := names.flatMap fun n => (reached.lookup n).getD []
    let usedHere := names.flatMap fun n => (used.lookup n).getD []
    let started := names.any fun n => ((findGrammar gs n).bind (·.start)).isSome
    let hint := if started then "" else "（この文法にも、取り込む側の文法にも、`@start` が無い）"
    let lexReady := names.all fun n => (lexers.lookup n).isSome
    -- `@start` の規則に誤りがある文法があれば、届くかどうかを決められない（その誤りは別に報告する）
    let startReady := names.all fun n => ((views.find? (·.grammar.name == n)).map fun v => (startProblems v).isEmpty).getD true
    g.rules.filterMap fun r =>
      let mk := fun (kind : Kind) (message : String) => some ({ kind, file := g.file, line := r.line, message } : Problem)
      match r.kind with
      | .rule =>
        if !startReady || reachedHere.contains r.name then none
        else mk .unreachableRule s!"規則 {r.name} に、開始の規則から届かない{hint}"
      | .token =>
        -- 字句だけの文法の字句の規則は、対象にしない（構文の規則も持つ文法の字句の規則は、取り込む側の `@start` から届けばよい）
        if g.lexicalOnly || !lexReady || !startReady || reachedHere.contains r.name then none
        else mk .unreachableRule s!"字句の規則 {r.name} を、開始の規則から届く規則が使っていない{hint}"
      | .skip => none
      | .fragment => if usedHere.contains r.name then none else mk .unusedFragment s!"部品 {r.name} を、どの字句の規則も使っていない"

/-- 検査の結果 -/
structure Checked where
  grammars : List Grammar
  /-- 書式の誤りが無く、取り込みをたどれた文法の、取り込んだ規則を合わせたもの -/
  views : List View
  /-- 文法の名前ごとの字句解析器（字句の規則に誤りが無いものだけ） -/
  lexers : List (String × Lexer)
  problems : List Problem
  deriving Inhabited

/--
字句の規則の並びを見分ける鍵（同じ並びの字句解析器を、作り直さないために使う）。
選択肢の書いてある場所も含めるので、`@extend` で別々の選択肢を足した文法どうしは、別の鍵になる。
-/
def lexKey (v : View) : List (String × Nat × List (String × Nat)) :=
  (v.rules.filter (·.kind.lexical)).map fun r => (r.file, r.line, r.alts.map fun a => (a.file, a.line))

/-- 文法のファイル（パスと中身）の集まりを検査する（`limit` は、字句の規則のオートマトンの状態の数の上限） -/
def check (files : List (String × ByteArray)) (limit : Nat := 50000) : Checked :=
  let read := files.map fun (file, bytes) =>
    match String.fromUTF8? bytes with
    | some text => Read.read file text
    | none => ({ name := Read.nameOf file, file }, [{ kind := .notUtf8, file, line := 1, message := "UTF-8として読めない" }])
  let gs := read.map (·.1)
  let format := read.flatMap (·.2)
  let imports := gs.flatMap (importProblems gs)
  let bad := (read.filter (!·.2.isEmpty)).map (·.1.name) ++ (gs.filter fun g => !(importProblems gs g).isEmpty).map (·.name)
  let views := (gs.filter fun g => (order gs g.name).all (!bad.contains ·)).map (View.of gs)
  let (_, stages) := views.foldl (init := (([] : List (List (String × Nat × List (String × Nat)) × LexStage)), ([] : List LexStage))) fun (cache, out) v =>
    let key := lexKey v
    match cache.lookup key with
    | some stage => (cache, out ++ [stage])
    | none =>
      let stage := LexStage.of v limit
      ((key, stage) :: cache, out ++ [stage])
  let perView := (views.zip stages).flatMap fun (v, stage) =>
    let found := viewProblems gs v stage
    -- 先読みは、ほかの誤りを直してから確かめる
    if found.isEmpty then lookaheadProblems v stage else found
  let lexers := (views.zip stages).filterMap fun (v, stage) => stage.lexer.map fun lx => (v.grammar.name, lx)
  let reachability := if format.isEmpty && imports.isEmpty then reachProblems gs views lexers else []
  { grammars := gs, views, lexers, problems := Problem.tidy (format ++ imports ++ perView ++ reachability) }

/-- 文字列で渡した文法を検査する -/
def checkText (files : List (String × String)) (limit : Nat := 50000) : Checked :=
  check (files.map fun (file, text) => (file, text.toUTF8)) limit

end CmVerify.Bnf
