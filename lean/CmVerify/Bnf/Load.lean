import CmVerify.Bnf.Grammar

/-!
# 文法の取り込みと合成

`@import` をたどり、取り込んだ文法の規則を合わせた文法（`View`）を作る。

- 規則は、取り込まれる側の文法が先に並ぶ（字句の規則は、この順で優先される）
- 同じ文法を複数の経路で取り込んでも、規則は1回だけ入る
- `@extend` は取り込んだ規則の選択肢の後ろに足し、`@reject` は取り込んだ選択肢に診断を付ける
-/

namespace CmVerify.Bnf

/-- 名前から文法を探す -/
def findGrammar (gs : List Grammar) (name : String) : Option Grammar := gs.find? (·.name == name)

/--
`name` の文法から取り込みをたどり、訪れた文法の名前を、取り込まれる側が先になる順に `done` へ足す。
`stack` はたどっている途中の文法で、循環していても止まる。
-/
def visit (gs : List Grammar) : Nat → List String → List String → String → List String
  | 0, _, done, _ => done
  | fuel + 1, stack, done, name =>
    if done.contains name || stack.contains name then done
    else match findGrammar gs name with
      | none => done
      | some g =>
        let done := g.imports.foldl (fun done (i, _) => visit gs fuel (name :: stack) done i) done
        done ++ [name]

/-- `name` の文法と、それが取り込む全ての文法の名前（取り込まれる側が先で、`name` が最後） -/
def order (gs : List Grammar) (name : String) : List String := visit gs (gs.length + 1) [] [] name

/-- `g` を取り込んでいる文法（取り込みの取り込みも含む） -/
def importers (gs : List Grammar) (g : Grammar) : List Grammar :=
  gs.filter fun h => h.name != g.name && (order gs h.name).contains g.name

/-- `@extend` の選択肢を、指している規則の後ろに足す（指している規則が無いものは足さない） -/
def applyExtends (rules : List Rule) (g : Grammar) : List Rule :=
  g.extensions.foldl (init := rules) fun rules e =>
    match rules.findIdx? (·.name == e.rule) with
    | some i => rules.modify i fun r => { r with alts := r.alts ++ e.alts }
    | none => rules

/-- `@reject` の診断を、指している選択肢に付ける -/
def applyRejects (rules : List Rule) (g : Grammar) : List Rule :=
  g.rejects.foldl (init := rules) fun rules j =>
    match rules.findIdx? (·.name == j.rule) with
    | some i => rules.modify i fun r =>
      { r with alts := r.alts.map fun a => if a.name == some j.alt then { a with rejected := some j.diag } else a }
    | none => rules

/-- 取り込んだ文法の規則を合わせた文法 -/
structure View where
  grammar : Grammar
  /-- 取り込んだ文法（取り込まれる側が先。自分は含まない） -/
  imported : List Grammar
  /-- 取り込んだ規則（取り込んだ文法の `@extend` と `@reject` を反映したもの） -/
  base : List Rule
  /-- 全ての規則（取り込んだ規則が先。自分の `@extend` と `@reject` も反映したもの） -/
  rules : List Rule
  deriving Inhabited

/-- 文法 `g` に、取り込んだ文法の規則を合わせる -/
def View.of (gs : List Grammar) (g : Grammar) : View :=
  let imported := ((order gs g.name).filter (· != g.name)).filterMap (findGrammar gs)
  let base := imported.foldl (init := []) fun rules h => applyRejects (applyExtends (rules ++ h.rules) h) h
  { grammar := g, imported, base, rules := applyRejects (applyExtends base g) g ++ g.rules }

/-- 名前から規則を探す（同じ名前が2つあれば、先のもの） -/
def View.find (v : View) (name : String) : Option Rule := v.rules.find? (·.name == name)

end CmVerify.Bnf
