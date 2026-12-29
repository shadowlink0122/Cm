/-!
# BNFの文法の型

`docs/bnf/` の文法を読んだ結果を表す型である。
記法と検査の内容は `docs/bnf/README.md` にある。

構文の規則（式、文、宣言）も同じ型で持つので、後から足す構文解析も、この型を使える。
-/

namespace CmVerify.Bnf

/-- 規則の右辺の式 -/
inductive Expr where
  /-- `'x'` のリテラル -/
  | lit (text : String) (line : Nat)
  /-- `[ ]` の文字の集合（`ranges` は、両端を含む範囲の並び） -/
  | cls (negated : Bool) (ranges : List (Char × Char)) (line : Nat)
  /-- 規則の名前 -/
  | ref (name : String) (line : Nat)
  /-- 並び -/
  | seq (items : List Expr)
  /-- `( )` の中の `|` -/
  | alt (choices : List Expr)
  /-- `*`（0回以上） -/
  | star (body : Expr)
  /-- `+`（1回以上） -/
  | plus (body : Expr)
  /-- `?`（省略できる） -/
  | opt (body : Expr)
  deriving Repr, Inhabited

mutual
  /-- 式の中のリテラル、文字の集合、規則の名前を、書かれた順に並べる -/
  def Expr.leaves : Expr → List Expr
    | .seq xs => Expr.leavesOf xs
    | .alt xs => Expr.leavesOf xs
    | .star x => x.leaves
    | .plus x => x.leaves
    | .opt x => x.leaves
    | .lit t l => [.lit t l]
    | .cls n r l => [.cls n r l]
    | .ref n l => [.ref n l]
  /-- 式の並びについての `Expr.leaves` -/
  def Expr.leavesOf : List Expr → List Expr
    | [] => []
    | x :: xs => x.leaves ++ Expr.leavesOf xs
end

/-- 式が参照する規則の名前と、その行 -/
def Expr.refs (e : Expr) : List (String × Nat) :=
  e.leaves.filterMap fun
    | .ref n l => some (n, l)
    | _ => none

/-- 式の中のリテラルと、その行 -/
def Expr.lits (e : Expr) : List (String × Nat) :=
  e.leaves.filterMap fun
    | .lit t l => some (t, l)
    | _ => none

/-- 規則の種類 -/
inductive RuleKind where
  /-- 構文の規則（指示の付かない規則） -/
  | rule
  /-- 字句の規則（`@token`） -/
  | token
  /-- 読み飛ばす字句の規則（`@skip`） -/
  | skip
  /-- 字句の規則の部品（`@fragment`） -/
  | fragment
  deriving Repr, BEq, Inhabited

/-- 字句の規則（`@token`、`@skip`、`@fragment`）かどうか -/
def RuleKind.lexical : RuleKind → Bool
  | .rule => false
  | _ => true

/-- 規則の種類の書き方 -/
def RuleKind.label : RuleKind → String
  | .rule => "構文の規則"
  | .token => "`@token` の規則"
  | .skip => "`@skip` の規則"
  | .fragment => "`@fragment` の規則"

/-- 選択肢 -/
structure Alt where
  /-- 選択肢の名前（省略したものは `none`） -/
  name : Option String
  body : Expr
  /-- 書いてあるファイルと行（`@extend` で足したものは、足した側のファイル） -/
  file : String
  line : Nat
  /-- `@reject` の診断（受け付けない選択肢だけ） -/
  rejected : Option String := none
  /-- `@extend` で足した選択肢かどうか -/
  extended : Bool := false
  deriving Repr, Inhabited

/-- 規則 -/
structure Rule where
  kind : RuleKind
  name : String
  alts : List Alt
  file : String
  line : Nat
  deriving Repr, Inhabited

/-- 規則が参照する規則の名前と、書いてあるファイルと行 -/
def Rule.refs (r : Rule) : List (String × String × Nat) :=
  r.alts.flatMap fun a => a.body.refs.map fun (n, l) => (n, a.file, l)

/-- `@extend`（取り込んだ規則に足す選択肢） -/
structure Extend where
  rule : String
  alts : List Alt
  line : Nat
  deriving Repr, Inhabited

/-- `@reject`（受け付けない選択肢と、その診断） -/
structure Reject where
  rule : String
  alt : String
  diag : String
  line : Nat
  deriving Repr, Inhabited

/-- 1つのファイルの文法 -/
structure Grammar where
  /-- 文法の名前（パスから決まる。`common/lexical.bnf` なら `common.lexical`） -/
  name : String
  /-- ファイルのパス（文法のディレクトリから） -/
  file : String
  /-- `@import` した文法の名前と行 -/
  imports : List (String × Nat) := []
  /-- `@start` の規則と行 -/
  start : Option (String × Nat) := none
  rules : List Rule := []
  extensions : List Extend := []
  rejects : List Reject := []
  deriving Repr, Inhabited

/-- 規則の数（種類ごと） -/
def Grammar.count (g : Grammar) (k : RuleKind) : Nat := (g.rules.filter (·.kind == k)).length

/-- 字句だけの文法（構文の規則も `@start` も無い）かどうか -/
def Grammar.lexicalOnly (g : Grammar) : Bool := g.start.isNone && g.rules.all (·.kind.lexical)

/-- 検査が見つける誤りの種類 -/
inductive Kind where
  -- 書式（BNF-01）
  | unknownDirective
  | unclosedLiteral
  | unclosedClass
  | unclosedParen
  | missingDefine
  | missingGrammar
  | nameMismatch
  | duplicateRule
  | unknownChar
  | badEscape
  | emptyLiteral
  | badClass
  | badName
  | badDirective
  | badLineStart
  | strayParen
  | emptyAlternative
  | danglingOperator
  | misplacedName
  | nameInGroup
  | defineInBody
  | grammarNotFirst
  | duplicateStart
  | notUtf8
  -- 規則の参照と到達（BNF-02）
  | undefinedRule
  | importMissing
  | importCycle
  | unreachableRule
  | unusedFragment
  | startNotRule
  -- 選択肢の名前（BNF-03）
  | altNameDuplicate
  | altNameMissing
  -- `@extend` と `@reject`（BNF-04）
  | extendMissingRule
  | extendNameDuplicate
  | rejectMissingRule
  | rejectMissingAlt
  | rejectDuplicate
  -- 字句の規則
  | lexRecursion
  | lexRefNotFragment
  | lexAltName
  | emptyMatch
  | tokenNeverWins
  | lexTooLarge
  -- 構文の規則
  | syntaxClass
  | syntaxRefSkip
  | syntaxRefFragment
  | literalNotTokens
  -- 先読み（BNF-05）
  | leftRecursion
  | lookaheadAlt
  | lookaheadRepeat
  | lookaheadOptional
  | lookaheadGroup
  deriving Repr, DecidableEq, Inhabited

/-- 誤りの種類の全て（宣言の順。番号が種類の数を超えると、`Kind.ofNat` は番号の合わない種類を返すので、それを除く） -/
def Kind.all : List Kind :=
  (List.range 256).filterMap fun i =>
    let k := Kind.ofNat i
    if k.ctorIdx == i then some k else none

/-- 誤りの種類が属する検査（報告の件数をまとめるのに使う） -/
def Kind.group : Kind → String
  | .unknownDirective | .unclosedLiteral | .unclosedClass | .unclosedParen | .missingDefine | .missingGrammar
  | .nameMismatch | .duplicateRule | .unknownChar | .badEscape | .emptyLiteral | .badClass | .badName | .badDirective
  | .badLineStart | .strayParen | .emptyAlternative | .danglingOperator | .misplacedName | .nameInGroup
  | .defineInBody | .grammarNotFirst | .duplicateStart | .notUtf8 => "書式（BNF-01）"
  | .undefinedRule | .importMissing | .importCycle | .unreachableRule | .unusedFragment | .startNotRule =>
    "規則の参照と到達（BNF-02）"
  | .altNameDuplicate | .altNameMissing => "選択肢の名前（BNF-03）"
  | .extendMissingRule | .extendNameDuplicate | .rejectMissingRule | .rejectMissingAlt | .rejectDuplicate =>
    "`@extend` と `@reject`（BNF-04）"
  | .lexRecursion | .lexRefNotFragment | .lexAltName | .emptyMatch | .tokenNeverWins | .lexTooLarge => "字句の規則"
  | .syntaxClass | .syntaxRefSkip | .syntaxRefFragment | .literalNotTokens => "構文の規則"
  | .leftRecursion | .lookaheadAlt | .lookaheadRepeat | .lookaheadOptional | .lookaheadGroup => "先読み（BNF-05）"

/-- 検査の名前（報告に出す順） -/
def groups : List String :=
  ["書式（BNF-01）", "規則の参照と到達（BNF-02）", "選択肢の名前（BNF-03）", "`@extend` と `@reject`（BNF-04）", "字句の規則", "構文の規則",
   "先読み（BNF-05）"]

/-- 見つけた誤り -/
structure Problem where
  kind : Kind
  file : String
  line : Nat
  message : String
  /-- 誤りの対象（取り込む文法ごとに説明が変わる誤りを、1つにまとめるのに使う。空なら、説明で見分ける） -/
  subject : String := ""
  deriving Repr, BEq, Inhabited

/-- 報告に出す形（`ファイル:行: 説明`） -/
def Problem.text (p : Problem) : String := s!"{p.file}:{p.line}: {p.message}"

/-- 誤りを見分ける鍵（対象か、対象が無ければ説明） -/
def Problem.key (p : Problem) : String := if p.subject.isEmpty then p.message else p.subject

/--
同じ誤り（種類、ファイル、行、鍵が同じもの）を1つにまとめ、ファイルと行の順に並べる。
同じ誤りは、取り込んだ規則を合わせた文法ごとに見つかるので、初めの1つだけを残す。
-/
def Problem.tidy (ps : List Problem) : List Problem :=
  let uniq := ps.foldl (init := ([] : List Problem)) fun acc p =>
    if acc.any (fun q => q.kind == p.kind && q.file == p.file && q.line == p.line && q.key == p.key) then acc else p :: acc
  uniq.reverse.mergeSort fun a b => a.file < b.file || (a.file == b.file && a.line ≤ b.line)

/-- 字句 -/
structure Token where
  /-- 種類（字句の規則の名前） -/
  kind : String
  text : String
  /-- 行（1から） -/
  line : Nat
  /-- 列（1から。文字の数で数える） -/
  col : Nat
  /-- 前の字句との間に、読み飛ばした字句が無い（前の字句とくっついている） -/
  glued : Bool
  deriving Repr, BEq, Inhabited

end CmVerify.Bnf
