import CmVerify.Items.Cm.Call04.Base

/-!
# CM-CALL-04 の、分岐とループの中の代入の検査

分岐とループの書き方（`Shape`）ごとに、Cmの文と、同じ意味の `Stmt` を並べ、置き場所と、代入する値の書き方に当てはめる。

- `branch_<書き方>_<場所>_names`: 代入する値が、関数の名前である
- `branch_<書き方>_<場所>_values`: 代入する値が、実行のときに決まる値（関数の戻り値と、配列の要素）である
-/

namespace CmVerify.Items.Cm.Call04

open CmVerify.Gen
open CmVerify.Spec.FnPtr

/-- 分岐やループの書き方の材料 -/
structure Parts where
  /-- 番号の関数を代入する文 -/
  put : Nat → String
  /-- 式の値を代入する文 -/
  store : String → String
  /-- 番号の関数を指す値の式 -/
  value : Nat → String
  /-- 場所の関数を呼び出す文（語は、束ねる変数の名前を分けるのに使う） -/
  use : String → List String

/-- 分岐やループの書き方（最後の呼び出しの前まで） -/
structure Shape where
  tag : String
  /-- 入力の数 -/
  inputs : List Nat := [1, 2, 3]
  lines : Parts → List String
  meaning : Stmt
  /-- 三項演算子や `match` の式の値を、代入する書き方かどうか -/
  isExpr : Bool := false

/-- 入力の数で選ぶ、2つか3つの代入 -/
def pick3 : Stmt := .choose (.input 1) (to 1) (.choose (.input 2) (to 2) (to 3))

/-- 分岐やループの書き方の一覧（最初の値は、番号 `4` の関数） -/
def shapes : List Shape := [
  { tag := "if", inputs := [1, 2], lines := fun q => braces "if (k == 1)" [q.put 1], meaning := .choose (.input 1) (to 1) .skip },
  { tag := "if_else", inputs := [1, 2], lines := fun q => braces "if (k == 1)" [q.put 1] " else {" ++ indent [q.put 2] ++ ["}"], meaning := .choose (.input 1) (to 1) (to 2) },
  { tag := "else_if"
    lines := fun q => ["if (k == 1) {", "    " ++ q.put 1, "} else if (k == 2) {", "    " ++ q.put 2, "} else {", "    " ++ q.put 3, "}"], meaning := pick3 },
  { tag := "nested"
    lines := fun q => braces "if (k != 3)" (["if (k == 1) {", "    " ++ q.put 1, "} else {", "    " ++ q.put 2, "}"]) ++ q.use "n"
    meaning := block [.choose (.input 3) .skip (.choose (.input 1) (to 1) (to 2)), .call 0] },
  { tag := "switch", lines := fun q => braces "switch (k)" ["case(1) { " ++ q.put 1 ++ " }", "case(2) { " ++ q.put 2 ++ " }", "else { " ++ q.put 3 ++ " }"], meaning := pick3 },
  { tag := "match", lines := fun q => braces "match (k)" ["1 => { " ++ q.put 1 ++ " }", "2 => { " ++ q.put 2 ++ " }", "_ => { " ++ q.put 3 ++ " }"], meaning := pick3 },
  { tag := "reassign", inputs := [1, 2]
    lines := fun q => braces "if (k == 1)" [q.put 1] ++ q.use "n" ++ [q.put 2], meaning := block [.choose (.input 1) (to 1) .skip, .call 0, to 2] },
  { tag := "for", inputs := [0]
    lines := fun q => braces "for (int i = 0; i < 4; i++)" (q.use "n" ++ ["if (i == 0) { " ++ q.put 1 ++ " }", "if (i == 2) { " ++ q.put 2 ++ " }"])
    meaning := .loop 4 (block [.call 0, .choose (.round 0) (to 1) .skip, .choose (.round 2) (to 2) .skip]) },
  { tag := "while", inputs := [0, 1, 2]
    lines := fun q => ["int i = 0;"] ++ braces "while (i < 3)" (["if (i == k) { " ++ q.put 1 ++ " }"] ++ q.use "n" ++ ["i++;"])
    meaning := .loop 3 (block [.choose .reached (to 1) .skip, .call 0]) },
  { tag := "return", inputs := [1, 2]
    lines := fun q => braces "if (k == 1)" ([q.put 1] ++ q.use "n" ++ ["return acc;"]) ++ [q.put 2], meaning := .choose (.input 1) (to 1) (to 2) },
  { tag := "ternary", inputs := [1, 2], lines := fun q => [q.store s!"k == 1 ? {q.value 1} : {q.value 2}"], meaning := .choose (.input 1) (to 1) (to 2), isExpr := true },
  { tag := "nested_ternary", lines := fun q => [q.store s!"k == 1 ? {q.value 1} : (k == 2 ? {q.value 2} : {q.value 3})"], meaning := pick3, isExpr := true },
  { tag := "match_value"
    lines := fun q => [q.store "match (k) {", s!"    1 => {q.value 1},", s!"    2 => {q.value 2},", s!"    _ => {q.value 3},", "};"], meaning := pick3, isExpr := true }]

/-- 名前で選んだ書き方 -/
def shapesOf (tags : List String) : List Shape := shapes.filter fun s => tags.contains s.tag

/-- 書き方と場所の組の検査（`names` は、代入する値が関数の名前かどうか） -/
def branchCase (s : Shape) (p : Place) (names : Bool) : ExecCase :=
  let id := s!"branch_{s.tag}_{p.tag}_{if names then "names" else "values"}"
  let w := if names then Writing.name else .element
  let first := if names then Writing.name else .result
  -- `return` で先に抜ける書き方は、両隣の値を出力しない（出力する行の数が、入力で変わるため）
  let p := if s.tag == "return" then { p with around := fun _ => ([], []) } else p
  let parts : Parts :=
    { put := fun n => p.put id (w.expr n), value := w.expr, use := p.use id
      store := fun e => if e.endsWith "{" then s!"{p.expr id} = {e}" else p.put id e }
  runCase id p [first, w] (first.expr 4, 4) s.inputs (s.lines parts ++ p.use id "z") (block [s.meaning, .call 0])

/-- 関数の名前を代入する検査 -/
def nameBranches : List ExecCase :=
  (shapes.flatMap fun s => (placesOf ["local", "param", "field", "element", "global"]).map (branchCase s · true)) ++
  ((shapesOf ["if_else", "switch", "for"]).flatMap fun s =>
    (placesOf ["aliased", "static", "nested", "arrow", "indexed", "element_field", "field_element", "global_field", "global_element", "namespace_bound"]).map (branchCase s · true))

/-- 実行のときに決まる値を代入する検査 -/
def valueBranches : List ExecCase := shapes.flatMap fun s => (placesOf ["local", "param", "field"]).map (branchCase s · false)

end CmVerify.Items.Cm.Call04
