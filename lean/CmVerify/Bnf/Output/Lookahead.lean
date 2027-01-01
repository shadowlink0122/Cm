import CmVerify.Bnf.Output.Table

/-!
# 先読みの検査

出力の文法の表（`Output/Table.lean`）が見つけた、先読みで決められない所を、検査の誤りにする。

- 規則の選択肢どうし、`*` と `+` の「続けるか、抜けるか」、`?` の「書くか、省くか」、`( )` の中の選択を、同じに確かめる
- 字句を1つも読まずに自分自身に戻る規則（左再帰）は、先読みで決められないので、別の誤りにする（左再帰があるうちは、ほかの所は確かめない）
- 同じ所は、取り込む側の文法ごとに見つかるので、文法によらない名前（`subject`）を付けて、1つにまとめられるようにする
- 同じ規則を2回書いた、名前の無い選択肢は、表を作れないので、表を作る前に、選択肢どうしの重なりとして見つける
-/

namespace CmVerify.Bnf.Output

/--
同じ規則を2回書いた、名前の無い選択肢（選択肢の名前は、右辺の規則の名前になるので、2つを見分けられず、表を作れない）。
どちらにも同じ入力が合うので、選択肢どうしの重なりと同じ誤りにする。
-/
def duplicateProblems (v : View) : List Problem :=
  (v.rules.filter (·.kind == .rule)).flatMap fun r =>
    let alts := r.alts.filter (·.rejected.isNone)
    alts.zipIdx.filterMap fun (a, i) =>
      let name := Parse.altName a
      ((alts.take i).find? fun x => Parse.altName x == name).map fun x =>
        let scope := if a.file == v.grammar.file then "" else s!"文法 {v.grammar.name} では、"
        { kind := .lookaheadAlt, file := a.file, line := a.line, subject := s!"same:{r.name}:{name}:{i}"
          message := s!"{scope}規則 {r.name} に、選択肢 {name}（{x.file}:{x.line}）と同じ選択肢が、もう1つある（どちらにも同じ入力が合うので、先読みで決められない）" }

/--
補助の規則 `a` の、同じ選択肢の中での順番（1から）。
繰り返しの後ろを続けるかどうかの規則は、数に入れず、同じ繰り返しの初めの規則と同じ順番にする（1つの繰り返しを、1つの所として報告するため）。
-/
def ordinal (t : Table) (a : Nat) : Nat :=
  let first := (t.helpers[a]!.bind (·.head)).getD a
  let alt := t.helpers[a]!.map (·.alt)
  ((List.range first).filter fun b =>
    match t.helpers[b]! with
    | some h => h.head.isNone && some h.alt == alt
    | none => false).length + 1

/-- 表が見つけた、先読みで決められない所（`v` は、表を作った文法） -/
def Table.problems (t : Table) (v : View) : List Problem :=
  let scope := fun (file : String) => if file == v.grammar.file then "" else s!"文法 {v.grammar.name} では、"
  if !t.cycles.isEmpty then
    -- 1つの繰り返しの2つの補助の規則が、どちらも自分自身に戻るときは、同じ誤りになるので、1つにまとめる
    List.eraseDups <| t.cycles.filterMap fun a =>
      match t.helpers[a]! with
      | none =>
        (v.rules.find? fun r => r.kind == .rule && r.name == t.nts[a]!).map fun r =>
          { kind := .leftRecursion, file := r.file, line := r.line, subject := s!"cycle:{r.name}"
            message := s!"{scope r.file}規則 {r.name} が、字句を1つも読まずに自分自身に戻る（左再帰。出力の文法では、繰り返しを `*` か `+` で書く）" }
      | some h =>
        match h.shape with
        | .opt | .group => none
        | .star | .plus | .more _ => t.alts[h.alt]?.map fun info =>
          { kind := .leftRecursion, file := info.file, line := h.line, subject := s!"cycle:{info.rule}:{info.name}:{ordinal t a}"
            message := s!"{scope info.file}規則 {info.rule} の選択肢 {info.name} の繰り返しの中身が、空になれる（字句を1つも読まずに、繰り返しの先頭に戻る）" }
  else
    t.conflicts.filterMap fun c =>
      let tokens := "、".intercalate (c.samples.map t.pairText)
      match t.helpers[c.nt]! with
      | none =>
        match t.prods[c.first]!.alt.bind (t.alts[·]?), t.prods[c.second]!.alt.bind (t.alts[·]?) with
        | some x, some y =>
          some { kind := .lookaheadAlt, file := y.file, line := y.line, subject := s!"alt:{x.rule}:{x.name}:{y.name}"
                 message := s!"{scope y.file}規則 {x.rule} の選択肢 {x.name}（{x.file}:{x.line}）と {y.name} を、先読み{lookahead}個で決められない（次の字句の並びが {tokens} のとき、どちらにも合う）" }
        | _, _ => none
      | some h =>
        (t.alts[h.alt]?).map fun info =>
          let place := s!"{scope info.file}規則 {info.rule} の選択肢 {info.name} の"
          let key := s!"{info.rule}:{info.name}:{ordinal t c.nt}"
          match h.shape with
          | .star | .plus | .more _ =>
            { kind := .lookaheadRepeat, file := info.file, line := h.line, subject := s!"repeat:{key}"
              message := s!"{place}繰り返し（`*` か `+`）を、続けるか抜けるか、先読み{lookahead}個で決められない（次の字句の並びが {tokens} のとき、どちらにも合う）" }
          | .opt =>
            { kind := .lookaheadOptional, file := info.file, line := h.line, subject := s!"optional:{key}"
              message := s!"{place}省略できる部分（`?`）を、書くか省くか、先読み{lookahead}個で決められない（次の字句の並びが {tokens} のとき、どちらにも合う）" }
          | .group =>
            let own := t.prodsOf[c.nt]!
            let index := fun (p : Nat) => (own.idxOf? p).map (· + 1) |>.getD 0
            { kind := .lookaheadGroup, file := info.file, line := h.line, subject := s!"group:{key}:{index c.first}:{index c.second}"
              message := s!"{place} `( )` の中の {index c.first} 番目と {index c.second} 番目の選択を、先読み{lookahead}個で決められない（次の字句の並びが {tokens} のとき、どちらにも合う）" }

end CmVerify.Bnf.Output
