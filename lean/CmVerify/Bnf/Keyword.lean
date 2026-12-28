import CmVerify.Bnf.Check
import CmVerify.Str

/-!
# 予約語の照合

字句解析の実装（`src/internal/syntax/lexer/lexer.cpp`）の予約語の表を読み、字句の文法（`common.lexical`）の `keyword` と一致することを確かめる。

- 表は `{"if", TokenKind::KwIf}` の並びで、どの関数の中にあるかで分ける
  - `init_keywords` の中のものは、どのターゲットでも予約語になる（`keyword` と一致させる）
  - `add_sv_keywords` の中のものは、SystemVerilogのときだけ予約語になる（`common.lexical` の対象でない）
- 読み方に合わない書き方は、失敗にする（足された予約語を見逃して、一致したことにしないため）
  - ほかの関数の中や、関数の外にある表
  - 表の変数 `keywords_` の、知らない使い方（`keywords_["語"] = …` や `emplace` で語を足す形など）
  - 表の中の、`{"語", TokenKind::名前}` の形として読めない件、ブロックの注釈、`#` で始まる指示
  - 表の外で、予約語の字句の種類（`TokenKind::Kw…`）を使う箇所（表を通らずに予約語を作る形）
-/

namespace CmVerify.Bnf.Keyword

/-- 表のあるファイル（`src/` から） -/
def sourcePath : System.FilePath := "internal/syntax/lexer/lexer.cpp"

/-- 照合する文法と規則 -/
def grammarName : String := "common.lexical"

def ruleName : String := "keyword"

/-- どのターゲットでも予約語になる表のある関数 -/
def commonFunction : String := "init_keywords"

/-- SystemVerilogのときだけ予約語になる表のある関数 -/
def svFunction : String := "add_sv_keywords"

/-- 行から `//` の注釈を除く（表の行には、`//` を含む文字列は無い） -/
def stripComment (line : String) : String := (line.splitOn "//").headD ""

/-- 関数の定義の始まりの行なら、その関数の名前（`void Lexer::init_keywords() {` なら `init_keywords`） -/
def functionName (line : String) : Option String :=
  match line.toList.head? with
  | some c =>
    if c.isWhitespace || c == '}' || c == '#' then none
    else match line.splitOn "Lexer::" with
      | _ :: rest :: _ =>
        let name := rest.toList.takeWhile fun x => x.isAlphanum || x == '_'
        if name.isEmpty || (rest.toList.drop name.length).head? != some '(' then none else some (String.ofList name)
      | _ => none
  | none => none

/-- `{"語", TokenKind::名前}` の形の並びから、語を取り出す -/
def entries (text : String) : List String :=
  (text.splitOn "{\"").drop 1 |>.filterMap fun part =>
    let word := part.toList.takeWhile (· != '"')
    let rest := (part.toList.drop (word.length + 1)).dropWhile Char.isWhitespace
    match rest with
    | ',' :: rest =>
      let rest := rest.dropWhile Char.isWhitespace
      let tag := "TokenKind::".toList
      if rest.take tag.length != tag then none
      else
        let rest := (rest.drop tag.length).dropWhile fun x => x.isAlphanum || x == '_'
        if (rest.dropWhile Char.isWhitespace).head? == some '}' then some (String.ofList word) else none
    | _ => none

/-- 予約語の字句の種類の名前の始まり（表の件は、全てこの形である） -/
def kindPrefix : String := "TokenKind::Kw"

/-- `text` の中の `mark` の数 -/
def count (text mark : String) : Nat := (text.splitOn mark).length - 1

/-- 表の中の、`{"語", TokenKind::名前}` の形として読めない件の数（`{"` と `TokenKind::` の数の多い方から、読めた件の数を引く） -/
def unread (text : String) : Nat := max (count text "{\"") (count text "TokenKind::") - (entries text).length

/-- 表の変数（`keywords_`）の、知っている使い方（表を作る、表に足す、語を引く、引いた結果を比べる） -/
def knownUses : List String := [" = {", ".insert({", ".find(", ".end()"]

/-- 行の中の `keywords_` の使い方が、知っている形だけかどうか（`keywords_["語"] = …` や `emplace` で語を足す形は、読めない） -/
def knownUse (line : String) : Bool :=
  ((line.splitOn "keywords_").drop 1).all fun rest => knownUses.any (rest.startsWith ·)

/-- どの関数の中でもない場所の名前 -/
def outside : String := "関数の外"

/-- 実装の予約語の表 -/
structure Table where
  /-- どのターゲットでも予約語になる語 -/
  common : List String
  /-- SystemVerilogのときだけ予約語になる語 -/
  sv : List String
  deriving Repr, BEq, Inhabited

/--
`lexer.cpp` の中身から、予約語の表を読む。
読み方に合わない書き方（このファイルの初めの説明に並べたもの）があれば、表を読まずに、その全てを返す。
-/
def parse (source : String) : Except (List String) Table :=
  let lines := (source.splitOn "\n").map stripComment
  -- 関数ごとに、中の行をつなげる（表の1件が複数の行に分かれていても読めるようにする）。行の先頭の `}` は、関数の終わりである
  let (bodies, _) := lines.foldl (init := ([(outside, "")], outside)) fun (bodies, current) line =>
    match functionName line with
    | some name => (bodies ++ [(name, line)], name)
    | none =>
      if line.startsWith "}" then (bodies, outside)
      else (bodies.map fun (n, text) => if n == current then (n, text ++ " " ++ line) else (n, text), current)
  let tables := [commonFunction, svFunction]
  let found := bodies.map fun (name, text) => (name, entries text)
  let stray := (found.filter fun (name, words) => !words.isEmpty && !tables.contains name).map (·.1)
  let common := (found.filter (·.1 == commonFunction)).flatMap (·.2)
  let sv := (found.filter (·.1 == svFunction)).flatMap (·.2)
  let fix := "`lean/CmVerify/Bnf/Keyword.lean` の読み方を直す"
  let strays := if stray.isEmpty then []
    else [s!"予約語の表が、知らない場所（{", ".intercalate stray.eraseDups}）にある（{fix}）"]
  let uses := lines.zipIdx.filterMap fun (line, i) =>
    if knownUse line then none
    else some s!"{i + 1} 行が、表の変数 `keywords_` を知らない形で使っている（{fix}）: {Str.trim line}"
  let unreads := (bodies.filter fun (name, _) => tables.contains name).filterMap fun (name, text) =>
    let n := unread text
    let directive := ((text.splitOn " ").filter (·.startsWith "#")).length
    if count text "/*" > 0 then some s!"関数 {name} の中に、ブロックの注釈がある（表の中身を決められない。{fix}）"
    else if directive > 0 then some s!"関数 {name} の中に、`#` で始まる指示がある（表の中身を決められない。{fix}）"
    else if n > 0 then some s!"関数 {name} の中に、`\{\"語\", TokenKind::名前}` の形として読めない件が {n} 個ある（{fix}）"
    else none
  let direct := (bodies.filter fun (name, text) => !tables.contains name && count text kindPrefix > 0).map (·.1)
  let directs := if direct.isEmpty then []
    else [s!"予約語の字句の種類（`{kindPrefix}…`）を、表の外（{", ".intercalate direct.eraseDups}）で使っている（表を通らずに予約語を作る形は、読めない。{fix}）"]
  let missing := if common.isEmpty then [s!"関数 {commonFunction} の中に、`\{\"語\", TokenKind::名前}` の形の表が見つからない"] else []
  let problems := strays ++ uses ++ unreads ++ directs ++ missing
  if problems.isEmpty then .ok { common, sv } else .error problems

/-- 文法の `keyword` の規則に並んだ語（リテラルを `|` で並べた形でなければ `none`） -/
def wordsOf (r : Rule) : Option (List String) :=
  r.alts.mapM fun a =>
    match a.body with
    | .lit text _ => some text
    | _ => none

/-- 2回以上現れる語 -/
def duplicates (words : List String) : List String :=
  (words.filter fun w => (words.filter (· == w)).length > 1).eraseDups

/-- 照合の結果 -/
structure Outcome where
  /-- 合格した点の説明 -/
  passed : List String := []
  /-- 文法の中の場所が分かる誤り（ファイル、行、説明） -/
  located : List (String × Nat × String) := []
  /-- そのほかの誤り -/
  errors : List String := []
  deriving Repr, Inhabited

/-- 誤りの全て（`root` は、文法のファイルの前に付けるディレクトリ） -/
def Outcome.texts (o : Outcome) (root : String := "") : List String :=
  (o.located.map fun (file, line, message) => s!"{root}{file}:{line}: {message}") ++ o.errors

/-- 実装の表と、検査した文法の `keyword` を照合する -/
def compare (table : Table) (checked : Checked) : Outcome :=
  let view := checked.views.find? (·.grammar.name == grammarName)
  match view.bind (·.find ruleName) with
  | none => { errors := [s!"文法 {grammarName} に、規則 {ruleName} が無い（文法の誤りを直してから照合する）"] }
  | some rule =>
    match (if rule.kind == .token then wordsOf rule else none) with
    | none => { located := [(rule.file, rule.line, s!"規則 {ruleName} は、`@token` で、リテラルを `|` で並べた形にする")] }
    | some words =>
      let implemented := table.common.eraseDups
      let missing := implemented.filter (!words.contains ·)
      let extra := (words.filter (!implemented.contains ·)).eraseDups
      let repeated := duplicates words
      let here := fun (message : String) => (rule.file, rule.line, message)
      let set := (if missing.isEmpty then [] else [here s!"実装の予約語が、規則 {ruleName} に無い: {", ".intercalate missing}"]) ++
        (if extra.isEmpty then [] else [here s!"規則 {ruleName} の語が、実装の予約語の表に無い: {", ".intercalate extra}"]) ++
        (if repeated.isEmpty then [] else [here s!"規則 {ruleName} に、同じ語が2回ある: {", ".intercalate repeated}"])
      -- 語の集まりが同じでも、識別子の規則より後ろに書くと、予約語の字句にならない（規則に無い語は、上で報告している）
      let lexer := checked.lexers.lookup grammarName
      let unready := if lexer.isSome then []
        else [s!"文法 {grammarName} の字句解析器を作れないので、予約語が {ruleName} の字句になることを確かめられない"]
      let wrong : List String := match lexer with
        | none => []
        | some lx => (implemented.filter (words.contains ·)).filter fun w =>
          match lx.tokenizeString w with
          | .ok ts => ts.toList.map (fun (t : Token) => (t.kind, t.text)) != [(ruleName, w)]
          | .error _ => true
      let kinds := if wrong.isEmpty then []
        else [here s!"予約語 {wrong.length} 個が、{ruleName} の字句にならない（{ruleName} を、同じ語に一致する規則より前に書く）: {", ".intercalate wrong}"]
      let passed :=
        (if set.isEmpty then [s!"実装の予約語 {implemented.length} 個と、{grammarName} の {ruleName} の {words.length} 個が一致した"] else []) ++
        (if set.isEmpty && kinds.isEmpty && unready.isEmpty then [s!"実装の予約語 {implemented.length} 個の全てが、{ruleName} の字句になる"] else []) ++
        [s!"SystemVerilogのときだけの予約語 {table.sv.eraseDups.length} 個は、{grammarName} の対象でない"]
      { passed, located := set ++ kinds, errors := unready }

end CmVerify.Bnf.Keyword
