import CmVerify.Str
import CmVerify.Report.Catalog

/-!
# 対応表との照合

バックエンドの対応表（`docs/design/backend_support_matrix.md`）の欄と、バックエンドの文法の `@reject` が食い違わないことを確かめる。

- 対応表からは、見出しにバックエンドの列がある表だけを読む（行の名前は初めの欄、欄の状態は先頭の記号）
- 対応表の行と、文法の選択肢の対応づけは、文法のディレクトリの `support-matrix.txt` に書く（1行に、初めの語と、中身を書く）
  - `行 名前` の後ろの行に、`選択肢 規則.名前 …` か、`構文で決まらない 理由` のどちらかを書く
  - 対応表に行が無い機能は、`表に無い機能 名前` の後ろの行に、`選択肢 …`、`受け付けない バックエンド …`、`理由 …` を書く
- 対応表の行は、全て、対応づけに書く（書いていない行と、対応表に無い名前は、失敗にする）
- バックエンドの文法ごとに、そのバックエンドの列の欄と、`@reject` を比べる
  - ✅ の行の選択肢に、`@reject` したものがあれば、失敗にする
  - ❌ の行の選択肢に、`@reject` していないものがあれば、失敗にする
  - ⚠️ と ― の行の選択肢は、どちらでもよい（― は、エラーになるとは限らない）
  - 表に無い機能の選択肢は、受け付けないと書いたバックエンドでは全て `@reject` し、ほかのバックエンドでは `@reject` しない
  - `@reject` した選択肢が、対応づけのどこにも無ければ、失敗にする
-/

namespace CmVerify.Bnf.Matrix

/-- 対応づけのファイル名（文法のディレクトリに置く） -/
def mapName : String := "support-matrix.txt"

/-- バックエンドの名前（文法のディレクトリの名前）と、対応表の列の名前 -/
def columns : List (String × String) :=
  [("jit", "JIT"), ("native", "Native"), ("wasm", "WASM"), ("js", "JS"), ("sv", "SV"), ("uefi", "UEFI"), ("baremetal", "baremetal")]

/-- 対応表の欄の状態 -/
inductive Status where
  /-- ✅（対応） -/
  | supported
  /-- ⚠️（制限つき） -/
  | limited
  /-- ❌（明示エラー） -/
  | refused
  /-- ―（対象外） -/
  | outside
  deriving Repr, BEq, Inhabited

/-- 欄の先頭の記号から、状態を決める -/
def Status.of (cell : String) : Option Status :=
  match cell.toList.head? with
  | some '✅' => some .supported
  | some '⚠' => some .limited
  | some '❌' => some .refused
  | some '―' => some .outside
  | _ => none

/-- 状態の記号 -/
def Status.mark : Status → String
  | .supported => "✅"
  | .limited => "⚠️"
  | .refused => "❌"
  | .outside => "―"

/-- 対応表の行 -/
structure Row where
  name : String
  /-- 列の名前と、欄 -/
  cells : List (String × String)
  line : Nat
  deriving Repr, BEq, Inhabited

/-- バックエンドの列がある表 -/
structure Table where
  /-- 見出しの初めの欄 -/
  title : String
  /-- バックエンドの列の名前 -/
  columns : List String
  rows : List Row
  line : Nat
  deriving Repr, BEq, Inhabited

/-- 対応表を読んだ結果 -/
structure Sheet where
  tables : List Table := []
  /-- バックエンドの列が無いので読まなかった表（見出しの初めの欄、見出しの行、行の数） -/
  skipped : List (String × Nat × Nat) := []
  errors : List String := []
  deriving Repr, BEq, Inhabited

/-- バックエンドの列がある表の、全ての行 -/
def Sheet.rows (s : Sheet) : List Row := s.tables.flatMap (·.rows)

/-- 見出しと中身を分ける行（欄が `-` と `:` だけ）かどうか -/
def isRule (cells : List String) : Bool :=
  !cells.isEmpty && cells.all fun cell => !cell.isEmpty && cell.toList.all fun x => x == '-' || x == ':'

/-- 文書の中の表を、続いた行のまとまりごとに取り出す（行の番号と、欄） -/
def blocks (text : String) : List (List (Nat × List String)) :=
  let (done, current) := (text.splitOn "\n").zipIdx.foldl
    (init := (([] : List (List (Nat × List String))), ([] : List (Nat × List String)))) fun (done, current) (line, i) =>
      if (Str.trim line).startsWith "|" then (done, current ++ [(i + 1, Report.Catalog.cells line)])
      else if current.isEmpty then (done, current)
      else (done ++ [current], [])
  if current.isEmpty then done else done ++ [current]

/-- 表のまとまりを1つ読む -/
def readBlock (sheet : Sheet) (block : List (Nat × List String)) : Sheet :=
  match block with
  | [] => sheet
  | (line, header) :: rest =>
    let rows := rest.filter fun (_, cells) => !isRule cells
    let known := columns.map (·.2)
    let cols := header.drop 1
    let title := header.headD ""
    if !cols.any known.contains then { sheet with skipped := sheet.skipped ++ [(title, line, rows.length)] }
    else
      let strange := (cols.filter (!known.contains ·)).map fun col =>
        s!"{line} 行: 列 `{col}` が、どのバックエンドの列か分からない（`lean/CmVerify/Bnf/Matrix.lean` の `columns` に足す）"
      let (made, errors) := rows.foldl (init := (([] : List Row), strange)) fun (made, errors) (n, cells) =>
        if cells.length != header.length then
          (made, errors ++ [s!"{n} 行: 欄が {cells.length} 個で、見出しの欄は {header.length} 個である"])
        else
          let name := cells.headD ""
          let pairs := cols.zip (cells.drop 1)
          let bad := (pairs.filter fun (_, cell) => (Status.of cell).isNone).map fun (col, cell) =>
            s!"{n} 行: `{name}` の {col} の欄 `{cell}` が、✅、⚠️、❌、― のどれでも始まらない"
          (made ++ [{ name, cells := pairs, line := n }], errors ++ bad)
      { sheet with tables := sheet.tables ++ [{ title, columns := cols, rows := made, line }], errors := sheet.errors ++ errors }

/-- 対応表を読む -/
def parse (text : String) : Sheet :=
  let sheet := (blocks text).foldl readBlock {}
  let names := sheet.rows.map (·.name)
  let twice := (names.filter fun n => names.count n > 1).eraseDups.map fun n => s!"同じ名前の行 `{n}` が、2つ以上ある"
  { sheet with errors := sheet.errors ++ twice }

/-- 対応づけの1件 -/
structure Entry where
  /-- 対応表の行の名前（`extra` なら、対応表に行が無い機能の名前） -/
  name : String
  /-- 対応表に行が無い機能かどうか -/
  extra : Bool
  /-- 機能を表す選択肢（`規則.名前`） -/
  alts : List String := []
  /-- 構文で決まらない理由か、対応表に行が無い事情 -/
  reason : String := ""
  /-- 対応表に行が無い機能を、受け付けないバックエンド -/
  refusedBy : List String := []
  line : Nat
  deriving Repr, BEq, Inhabited

/-- 対応づけの行の、初めの語 -/
def rowWord : String := "行"

def extraWord : String := "表に無い機能"

def altsWord : String := "選択肢"

def freeWord : String := "構文で決まらない"

def refusedWord : String := "受け付けない"

def reasonWord : String := "理由"

/-- 空白で区切った語 -/
def words (s : String) : List String :=
  let (out, cur) := s.toList.foldl (init := (([] : List String), ([] : List Char))) fun (out, cur) c =>
    if c.isWhitespace then (if cur.isEmpty then out else out ++ [String.ofList cur.reverse], [])
    else (out, c :: cur)
  if cur.isEmpty then out else out ++ [String.ofList cur.reverse]

/-- 件の中身の行（`word` で始まり、中身が `rest`）を、直前の件 `last` に足す（足せなければ、理由） -/
def extend (last : Entry) (word rest : String) : Except String Entry :=
  if word == altsWord then .ok { last with alts := last.alts ++ words rest }
  else if word == freeWord then
    if last.extra then .error s!"`{freeWord}` は、`{rowWord}` の後ろにだけ書ける"
    else if !last.reason.isEmpty then .error s!"`{freeWord}` が、2回ある"
    else .ok { last with reason := rest }
  else if word == refusedWord then
    if last.extra then .ok { last with refusedBy := last.refusedBy ++ words rest }
    else .error s!"`{refusedWord}` は、`{extraWord}` の後ろにだけ書ける"
  else if word == reasonWord then
    if !last.extra then .error s!"`{reasonWord}` は、`{extraWord}` の後ろにだけ書ける"
    else if !last.reason.isEmpty then .error s!"`{reasonWord}` が、2回ある"
    else .ok { last with reason := rest }
  else .error s!"知らない語で始まる: {word}"

/-- 対応づけを読む（`#` で始まる行と空行は読み飛ばす。返すのは、読めた件と、書式の誤り） -/
def parseMap (text : String) : List Entry × List String :=
  let (entries, errors) := (text.splitOn "\n").zipIdx.foldl (init := (([] : List Entry), ([] : List String))) fun (entries, errors) (raw, i) =>
    let line := Str.trim raw
    if line.isEmpty || line.startsWith "#" then (entries, errors)
    else
      let word := String.ofList (line.toList.takeWhile (!·.isWhitespace))
      let rest := Str.trim (Str.dropFirst line word.length)
      let bad := fun (why : String) => (entries, errors ++ [s!"{i + 1} 行: {why}"])
      if rest.isEmpty then bad s!"`{word}` の後ろに、何も書いていない"
      else if word == rowWord || word == extraWord then
        if entries.any (·.name == rest) then bad s!"同じ名前が2回ある: {rest}"
        else (entries ++ [{ name := rest, extra := word == extraWord, line := i + 1 }], errors)
      else
        match entries.getLast? with
        | none => bad s!"`{word}` の前に、`{rowWord}` か `{extraWord}` の行が無い"
        | some last =>
          match extend last word rest with
          | .ok next => (entries.dropLast ++ [next], errors)
          | .error why => bad why
  let shape := entries.filterMap fun e =>
    if e.extra then
      if e.alts.isEmpty || e.refusedBy.isEmpty || e.reason.isEmpty then
        some s!"{e.line} 行: `{extraWord} {e.name}` には、`{altsWord}`、`{refusedWord}`、`{reasonWord}` の3つが要る"
      else none
    else if e.alts.isEmpty == e.reason.isEmpty then
      some s!"{e.line} 行: `{rowWord} {e.name}` には、`{altsWord}` か `{freeWord}` の、どちらか1つが要る"
    else none
  (entries, errors ++ shape)

/-- バックエンドの文法 -/
structure Backend where
  /-- バックエンドの名前（`native`） -/
  name : String
  /-- 文法の名前（`native.source`） -/
  grammar : String
  /-- `@reject` した選択肢（`規則.名前`） -/
  rejected : List String
  deriving Repr, BEq, Inhabited

/-- 照合の結果 -/
structure Outcome where
  /-- 確かめたことの説明（食い違いの無い行も含む） -/
  lines : List String := []
  errors : List String := []
  deriving Repr, BEq, Inhabited

/-- 対応表の行と、対応づけの名前が、過不足なく合うこと、選択肢が文法にあること（`known` は、文法の選択肢） -/
def mapProblems (sheet : Sheet) (entries : List Entry) (known : List String) : List String :=
  let rows := sheet.rows
  let unmapped := rows.filterMap fun r =>
    if entries.any (fun e => !e.extra && e.name == r.name) then none
    else some s!"対応表の行 `{r.name}`（{r.line} 行）が、対応づけに無い（`{rowWord} 名前` の後ろに、`{altsWord}` か `{freeWord}` を書く）"
  let perEntry := entries.flatMap fun e =>
    let place := s!"対応づけの {e.line} 行"
    let isRow := rows.any (·.name == e.name)
    let naming :=
      if e.extra && isRow then [s!"{place}: `{e.name}` は、対応表に行がある（`{rowWord}` で書く）"]
      else if !e.extra && !isRow then [s!"{place}: `{e.name}` が、対応表の行に無い（名前を確かめる）"]
      else []
    let missing := (e.alts.filter (!known.contains ·)).map fun a => s!"{place}: 選択肢 {a} が、文法に無い"
    let strange := (e.refusedBy.filter fun b => (columns.lookup b).isNone).map fun b =>
      s!"{place}: 知らないバックエンド {b}（書けるのは、{"、".intercalate (columns.map (·.1))}）"
    let stale := if !e.extra then [] else e.alts.filterMap fun a =>
      (entries.find? fun o => !o.extra && o.alts.contains a).map fun o =>
        s!"{place}: 選択肢 {a} は、対応表の行 `{o.name}` にも対応づけてある（`{extraWord}` から消す）"
    naming ++ missing ++ strange ++ stale
  unmapped ++ perEntry

/-- バックエンドの文法1つの `@reject` を、対応表の列と比べる -/
def compareBackend (sheet : Sheet) (entries : List Entry) (b : Backend) : Outcome :=
  match columns.lookup b.name with
  | none => { errors := [s!"{b.grammar}: バックエンド {b.name} の列が、対応表のどれか分からない（`lean/CmVerify/Bnf/Matrix.lean` の `columns` に足す）"] }
  | some col =>
    let rows := sheet.rows.filterMap fun r => ((r.cells.lookup col).bind Status.of).map fun s => (r, s)
    let count := fun (s : Status) => (rows.filter (·.2 == s)).length
    let head := s!"- {b.grammar}（列 {col}）: ✅ {count .supported} 行、⚠️ {count .limited} 行、❌ {count .refused} 行、― {count .outside} 行と、`@reject` {b.rejected.length} 個を比べる"
    let absent := if rows.isEmpty then [s!"{b.grammar}: 列 {col} のある表が、対応表に無い"] else []
    let perRow := rows.filterMap fun (r, s) =>
      (entries.find? fun e => !e.extra && e.name == r.name).map fun e =>
        if e.alts.isEmpty then (s!"  - {r.name}: {s.mark}、構文で決まらない（{e.reason}）", ([] : List String))
        else
          let rejected := e.alts.filter b.rejected.contains
          let kept := e.alts.filter (!b.rejected.contains ·)
          let errors := match s with
            | .supported =>
              if rejected.isEmpty then []
              else [s!"{b.grammar}: 対応表の行 `{r.name}` は、{col} が ✅ なのに、選択肢 {"、".intercalate rejected} を `@reject` している"]
            | .refused =>
              if kept.isEmpty then []
              else [s!"{b.grammar}: 対応表の行 `{r.name}` は、{col} が ❌ なのに、選択肢 {"、".intercalate kept} に `@reject` が無い"]
            | _ => []
          (s!"  - {r.name}: {s.mark}、選択肢 {e.alts.length} 個のうち `@reject` {rejected.length} 個", errors)
    let perExtra := (entries.filter (·.extra)).map fun e =>
      let rejected := e.alts.filter b.rejected.contains
      let kept := e.alts.filter (!b.rejected.contains ·)
      let refuses := e.refusedBy.contains b.name
      let errors :=
        if refuses && !kept.isEmpty then
          [s!"{b.grammar}: 表に無い機能 `{e.name}` は、{b.name} が受け付けないと書いてあるのに、選択肢 {"、".intercalate kept} に `@reject` が無い"]
        else if !refuses && !rejected.isEmpty then
          [s!"{b.grammar}: 表に無い機能 `{e.name}` は、{b.name} が受け付けないと書いていないのに、選択肢 {"、".intercalate rejected} を `@reject` している"]
        else []
      (s!"  - 表に無い機能 {e.name}: {if refuses then "受け付けない" else "受け付ける"}、選択肢 {e.alts.length} 個のうち `@reject` {rejected.length} 個（{e.reason}）", errors)
    let loose := (b.rejected.filter fun x => !entries.any (·.alts.contains x)).map fun x =>
      s!"{b.grammar}: `@reject` した選択肢 {x} が、対応づけのどこにも無い（`{mapName}` の、対応表の行か、`{extraWord}` に書く）"
    { lines := head :: (perRow ++ perExtra).map (·.1), errors := absent ++ (perRow ++ perExtra).flatMap (·.2) ++ loose }

/-- 対応表、対応づけ、バックエンドの文法を比べる（`known` は、文法の選択肢） -/
def compare (sheet : Sheet) (entries : List Entry) (known : List String) (backends : List Backend) : Outcome :=
  let rows := sheet.rows
  let mapped := entries.filter fun e => !e.extra && !e.alts.isEmpty
  let free := entries.filter fun e => !e.extra && e.alts.isEmpty
  let extra := entries.filter (·.extra)
  let tables := sheet.tables.map fun t => s!"{t.title}（{t.rows.length} 行）"
  let skipped := sheet.skipped.map fun (title, line, n) => s!"{title}（{line} 行から、{n} 行）"
  let idle := (columns.filter fun (name, _) => !backends.any (·.name == name)).map (·.2)
  let lines := [
    s!"- 対応表: バックエンドの列がある表 {sheet.tables.length} 個（{"、".intercalate tables}）の、行 {rows.length} 個を読んだ",
    s!"- バックエンドの列が無いので、読まなかった表 {skipped.length} 個{if skipped.isEmpty then "" else "（" ++ "、".intercalate skipped ++ "）"}",
    s!"- 対応づけ: 選択肢を書いた行 {mapped.length} 個（選択肢 {(mapped.flatMap (·.alts)).eraseDups.length} 個）、構文で決まらない行 {free.length} 個、対応表に行が無い機能 {extra.length} 個",
    s!"- 文法が無いので、比べない列 {idle.length} 個{if idle.isEmpty then "" else "（" ++ "、".intercalate idle ++ "）"}"]
  let each := backends.map (compareBackend sheet entries)
  { lines := lines ++ each.flatMap (·.lines), errors := mapProblems sheet entries known ++ each.flatMap (·.errors) }

end CmVerify.Bnf.Matrix
