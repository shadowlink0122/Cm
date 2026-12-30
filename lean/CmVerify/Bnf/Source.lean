import CmVerify.Bnf.Load
import CmVerify.Bnf.Program
import CmVerify.Bnf.Diagnostic

/-!
# バックエンドが受け付ける構文の文法

バックエンドの文法（`native/source.bnf` など。名前が `.source` で終わる）は、共通の文法を取り込み、受け付けない選択肢を `@reject 規則.名前 診断` で書く。
ここには、`@reject` が実装と合うことを確かめるための、`cm` を動かさない部分を置く（動かす部分は `Bnf/Source/Run.lean`）。

- `@reject` のそれぞれに、その選択肢を使うプログラムを1つ決める（手で書いた例が文法のディレクトリにあれば、それを使う。無ければ、最小のプログラムを作る）
  - 例は、`@reject` を全て外した文法で読め、その `@reject` だけを外した文法でも読め、`@reject` を付けたままの文法では読めないものにする
  - `cm compile` が、診断を出して失敗することを確かめる
- 逆に、`@reject` を付けたままの文法（受け付ける構文）の、選択肢ごとの最小のプログラムに、`@reject` に書いた診断と同じ種類の診断が出ないことを確かめる
  - 識別子の例を `main` にして作る（使われない関数は、実装が診断の前に取り除くので、関数をプログラムの入口の名前にして残す）
  - `main` という名前のために実装が構文エラーにするプログラム（`export` した関数など）は、識別子の例を元に戻して作り直す
- バックエンドで動かすテスト（`tests`）は、`@reject` を付けたままの文法で全て読めるはずである（`cmbnf check` が確かめる。受け付ける構文に `@reject` を足すと、ここで分かる）
-/

namespace CmVerify.Bnf.Source

/-- バックエンドが受け付ける構文の文法の、名前の終わり -/
def ending : String := ".source"

/-- バックエンドが受け付ける構文の文法（名前が `.source` で終わり、`@start` がある）なら、バックエンドの名前（`native.source` なら `native`） -/
def backendOf (g : Grammar) : Option String :=
  if g.name.endsWith ending && g.name.length > ending.length && g.start.isSome then some (Str.dropLast g.name ending.length)
  else none

/-- バックエンドの名前と、そのバックエンドでコンパイルするときに `cm compile` に足す引数 -/
def targets : List (String × List String) := [("native", ["--target=native"])]

/--
バックエンドの名前と、そのバックエンドで動かすテストのディレクトリ（コーパスの中の、名前の先頭）。
テストを動かす手順（`tests/runner/platform.sh` の `get_platform_dirs`）が、バックエンド `llvm` に `common` と `llvm` を選ぶのに合わせてある。
-/
def tests : List (String × List String) := [("native", ["tests/common/", "tests/llvm/"])]

/-- `@reject` で受け付けないことにした選択肢 -/
structure Refusal where
  rule : String
  alt : String
  diag : String
  deriving Repr, BEq, Inhabited

/-- `規則.名前` の形 -/
def Refusal.label (r : Refusal) : String := s!"{r.rule}.{r.alt}"

/-- 合成した文法の中の、`@reject` で受け付けないことにした選択肢（取り込んだ文法が付けたものも含む。規則の順） -/
def refusals (v : View) : List Refusal :=
  v.rules.flatMap fun r => r.alts.filterMap fun a =>
    match a.name, a.rejected with
    | some alt, some diag => some { rule := r.name, alt, diag }
    | _, _ => none

/-- `keep` に合う選択肢を除いて、`@reject` を外した文法（`keep` には、規則の名前と、選択肢の名前を渡す） -/
def lift (v : View) (keep : String → String → Bool) : View :=
  { v with rules := v.rules.map fun r =>
      { r with alts := r.alts.map fun a => if (a.name.map (keep r.name)).getD true then a else { a with rejected := none } } }

/-- `@reject` を全て外した文法 -/
def whole (v : View) : View := lift v fun _ _ => false

/-- `j` のほかの `@reject` を付けたままにして、`j` だけを外した文法 -/
def only (v : View) (j : Refusal) : View := lift v fun rule alt => !(rule == j.rule && alt == j.alt)

/-- 手で書いた例を置くディレクトリの名前（文法のファイルと同じディレクトリの下に置く） -/
def exampleDir : String := "reject"

/-- 選択肢の例のファイル（文法のファイルのあるディレクトリから） -/
def examplePath (j : Refusal) : System.FilePath := (exampleDir : System.FilePath) / j.rule / s!"{j.alt}.cm"

/-- 例のディレクトリからのパス（`規則/名前.cm`）が表す選択肢（この形でなければ `none`） -/
def exampleOf (path : String) : Option (String × String) :=
  match path.splitOn "/" with
  | [rule, file] =>
    if file.endsWith ".cm" && file.length > 3 && !rule.isEmpty then some (rule, Str.dropLast file 3) else none
  | _ => none

/-- 例が、`@reject` の選択肢 `j` の例になっているか（なっていなければ、理由。表は、`whole`、`only`、付けたままの文法のもの） -/
def exampleProblem (wholeTable onlyTable acceptTable : Parse.Table) (lx : Lexer) (j : Refusal) (file source : String) : Option String :=
  match Program.parses wholeTable lx file source with
  | some why => some s!"`@reject` を全て外した文法で、読めない（{why}）"
  | none =>
    if (Program.parses acceptTable lx file source).isNone then
      some "`@reject` の選択肢を使っていない（受け付ける構文だけで読める）"
    else match Program.parses onlyTable lx file source with
      | some why => some s!"{j.label} のほかの `@reject` の選択肢も使っている（{why}）"
      | none => none

/-- 字句の種類ごとの例の、識別子を `identifier` にしたもの -/
def examplesWith (identifier : String) : List (String × String) :=
  Program.examples.map fun (kind, text) => if kind == "identifier" then (kind, identifier) else (kind, text)

/-- 逆の確認で、識別子の例にする名前（プログラムの入口なので、この名前の関数は、使われなくても取り除かれない） -/
def liveName : String := "main"

/-- `cmbnf programs` と同じ、識別子の例（`liveName` にすると構文エラーになるプログラムを、作り直すのに使う） -/
def plainName : String := (Program.examples.lookup "identifier").getD "a"

/--
実装が、構文エラーにしたかどうか。
`cm compile` は、`src/cmd/cm/build.cpp` で、構文エラーを `syntax error: ファイル:行:列: 説明` か、`syntax errors occurred` に続く診断で出す。
-/
def stoppedAtSyntax (output : String) : Bool :=
  (output.splitOn "\n").any fun line => line.startsWith "syntax error:" || Str.trim line == "syntax errors occurred"

/-- `cm compile` の結果 -/
inductive Result where
  /-- コンパイルできた -/
  | compiled
  /-- 診断を出して失敗した（`first` は、出力の初めの行） -/
  | failed (code : UInt32) (first : String)
  /-- コンパイラが異常終了した（シグナルで止まったか、内部エラーを出した） -/
  | crashed (detail : String)
  /-- 時間切れなどで、終わりまでの結果が無い -/
  | halted (why : String)
  deriving Repr, BEq, Inhabited

/-- 出力の初めの行（リンカの警告と、空の行は除く） -/
def firstLine (output : String) : String :=
  let lines := ((output.splitOn "\n").map Str.trim).filter fun l => !l.isEmpty && !l.startsWith "ld: warning"
  String.ofList ((lines.headD "出力が無い").toList.take 160)

/-- 終了コードと出力から、結果を決める（`code` は、終わりまでの結果が無ければ `none` で、`halt` は、その理由） -/
def classify (code : Option UInt32) (halt output : String) : Result :=
  match code with
  | none => .halted halt
  | some n =>
    if n == 0 then .compiled
    else if n ≥ 128 then .crashed s!"終了コード {n}"
    else match (output.splitOn "\n").find? (Str.hasSub · "internal error") with
      | some line => .crashed (Str.trim line)
      | none => .failed n (firstLine output)

/-- 結果の表記 -/
def Result.text : Result → String
  | .compiled => "コンパイルできた"
  | .failed code first => s!"終了コード {code} で失敗した（{first}）"
  | .crashed detail => s!"コンパイラが異常終了した（{detail}）"
  | .halted why => why

/-- `@reject` の例をコンパイルした結果が、決めた通りか（決めた通りなら、出力の中の診断の行。違えば、理由） -/
def judge (p : Diagnostic.Pattern) (r : Result) (output : String) : Except String String :=
  match r with
  | .failed code first =>
    match Diagnostic.firstHit p.fits output with
    | some line => .ok line
    | none => .error s!"終了コード {code} で失敗したが、診断 {p.name} が出力に無い（出力の初めの行: {first}）"
  | other => .error s!"{other.text}（診断 {p.name} を出して失敗するはず）"

/-- 出力の中の、`@reject` に書いた診断と同じ種類の診断（診断の名前と、出力の行） -/
def hits (patterns : List Diagnostic.Pattern) (output : String) : List (String × String) :=
  patterns.filterMap fun p => (Diagnostic.firstHit p.alike output).map fun line => (p.name, line)

end CmVerify.Bnf.Source
