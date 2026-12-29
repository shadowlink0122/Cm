import CmVerify.Meta
import Lean
import Std

/-!
# 検証の仕組み自体の規則の検査の確認

ビルドのときに、禁止した書き方を1つずつ含むソースが、違反になることを確かめる。
終わりで、文面の読み分けが頼っている、Leanの字句の表と構文の形を確かめる。
-/

namespace CmVerify.Meta.Test

open CmVerify.Meta

/-- 意味論でも命題でもないファイルの名前 -/
def other : String := "CmVerify/Gen/X.lean"

/-- 意味論のファイルの名前 -/
def spec : String := "CmVerify/Spec/X.lean"

/-- 命題のファイルの名前 -/
def challenge : String := "Challenge/Spec/X.lean"

/-- 違反の数 -/
def count (path text : String) : Nat := (violations path text).length

-- 禁止した書き方が無ければ、違反は無い
#guard count other "theorem t : True := trivial" == 0

-- 証明を素通りさせる書き方
#guard violations other "theorem t : True := sorry" == [s!"{other}: `sorry` を書いてはいけない"]
#guard count other "theorem t : True := by admit" == 1
#guard count other "axiom t : False" == 1

-- カーネルが確かめない計算
#guard count other "theorem t : 1 = 1 := by native_decide" == 1
#guard count other "theorem t : 1 = 1 := by decide +native" == 1

-- Leanの外の実装へ差し替える書き方
#guard count other "unsafe def f : Nat := 0" == 1
#guard count other "@[implemented_by g] def f : Nat := 0" == 1
#guard count other "@[extern \"f\"] def f : Nat := 0" == 1

-- 停止しない定義は、意味論にだけ書けない
#guard count spec "partial def f (n : Nat) : Nat := f n" == 1
#guard count "CmVerify/Target/X.lean" "partial def f (n : Nat) : Nat := f n" == 1
#guard count other "partial def f (n : Nat) : Nat := f n" == 0

-- 注釈と文字列の中身は調べない
#guard count other "-- sorry\n/- axiom -/\ndef s := \"native_decide\"" == 0
-- 名前の一部は、禁止した単語にしない
#guard count other "def sorryCount : Nat := 0" == 0
#guard count other "def x1macro : Nat := 1" == 0
-- 識別子の一部（`.` でつないだ名前、`!` や `?` で終わる名前）も、禁止した単語にしない
#guard count other "def x : Nat := a.sorry + sorry! + sorry? + sorry.x" == 0
-- 記号の直後の単語は、別の語として読む（Leanは、`!sorry` を `!` と `sorry`、`1...sorry` を `1` と `...` と `sorry` に分ける）
#guard count other "def b : Bool := !sorry" == 1
#guard count other "def r := 1...sorry" == 1
#guard count other "def r := x..sorry" == 1
-- `.` の直後の単語も、別の語として読む（証明の中の `.sorry` は、箇条書きの印の `.` と `sorry` である）
#guard count other "theorem bad : False := by .sorry" == 1
#guard count other "theorem bad : False := by\n  constructor\n  .exact sorry" == 1
-- 列挙の値は、型の名前から書く（`.unsafe` と省くと、禁止した単語として読む）
#guard count other "def s : DefinitionSafety := .unsafe" == 1
#guard count other "def s := DefinitionSafety.unsafe" == 0
-- 単語の直後の `.` に、識別子が続かなければ、そこで単語が切れる（`sorry.1` は、`sorry` と `.1` である）
#guard count other "def n : Nat := sorry.1" == 1
#guard count other "def n : Nat := (sorry).1 + sorry.«x»" == 1
-- 記号で始まる単語は、後ろに何が続いても、単語になる（Leanは、`#evalx` を `#eval` と `x` に分ける）
#guard count other "#evalx" == 1
-- 数のリテラルの直後の単語は、別の語として読む（Leanは、`1macro` を `1` と `macro` に分ける）
#guard count other "def m : Nat := 1macro \"x\" : term => pure x" == 1
#guard count other "def m : Nat := 1macro_rules | x => pure x" == 1
#guard count other "def m : Nat := 1initialize pure ()" == 1
#guard count other "def m : Nat := p.1run_cmd pure ()" == 1
#guard count other "def m : Nat := 1unsafe def f : Nat := 0" == 1
#guard count other "def m : Nat := 1attribute [init] setup" == 1

-- 生の文字列の中では、`\` を特別に扱わない（`\` で終わる生の文字列の後ろのコードも調べる）
#guard violations other "def s : String := r\"\\\"\nelab \"#x\" : command => pure ()" == [s!"{other}: `elab` を書いてはいけない"]
#guard count other "def s : String := r#\"a\"#\ntheorem t : True := sorry" == 1
#guard count other "def s : String := r#\"sorry \" axiom\"#" == 0
#guard count other "def path : String := r\"C:\\tmp\\\"\ndef msg : String := \"sorry, this axiom is unsafe\"" == 0
-- 数の直後に空白なしで書いた `r"` は、Leanが受け付ける形が無く、読み分けを決められないので、違反にする
#guard violations other "def g : String := f 1r\"x\"" ==
  [s!"{other}: 1 行: 数の直後に生の文字列がある（文字列や注釈の範囲を、文面から決められない）"]
-- 識別子の終わりの `r` の直後の `"` は、普通の文字列の始まり
#guard count other "def error : String := \"error\"" == 0
-- 識別子の中の `.` の直後の `r` も、識別子の続きである（Leanは、`x.r"…"` を、識別子 `x.r` と普通の文字列に分ける）
#guard count other "def g : String := x.r\"\\\" sorry \"" == 0
#guard count other "def g : String := «x».r\"\\\" sorry \"" == 0
-- 識別子の続きでない `.` の直後の名前を、Leanは識別子として読む（`(x).r` の後ろに、空白を挟まずに文字列を書くと、Leanは構文エラーにする）
#guard ["def g : String := (x).r\"\\\" ++ sorry", "def g : List String := [a..r\"\\\", sorry]"].all fun text => violations other text ==
  [s!"{other}: `sorry` を書いてはいけない", s!"{other}: 1 行: `.` の直後の `r` の後ろに文字列があり、生の文字列かどうかを決められない（文字列や注釈の範囲を、文面から決められない）"]
-- `do` の中では、`(x).r` と、空白を挟まない文字列を、Leanは2つの文として読む（文字列の範囲が1つずれて、後ろの行が隠れる）
#guard violations other "def a (x : Foo) : Id String := do\n  (x).r\"\\\"\"\ntheorem bad : False := sorry\ndef b : String := \"\"\n-- \"" ==
  [s!"{other}: 2 行: `.` の直後の `r` の後ろに文字列があり、生の文字列かどうかを決められない（文字列や注釈の範囲を、文面から決められない）"]
-- `.` の前が、どの形でも同じである
#guard ["x |>.r\"\\\"\"", ".r\"\\\"\"", "x[0].r\"\\\"\"", "'a'.r\"\\\"\""].all fun form =>
  violations other s!"def a (x : Foo) : Id String := do\n  {form}\ntheorem bad : False := sorry\ndef b : String := \"\"\n-- \"" ==
    [s!"{other}: 2 行: `.` の直後の `r` の後ろに文字列があり、生の文字列かどうかを決められない（文字列や注釈の範囲を、文面から決められない）"]
#guard count other "def g (b : Bool) : String := if b then \"a\" else if b then\"for\"else\"sorry\"" == 0
-- 記号の単語（`!`、`?`）の直後の `r"` は、生の文字列を始める
#guard count other "def g : Bool := !r\"\\\".isEmpty && sorry" == 1
-- `#check` や名前のリテラルの直後に続けて書いた `r"` は、Leanの読み方に合わせる
#guard violations other "#checkr\"\\\"\ntheorem bad : False := sorry --\"" ==
  [s!"{other}: `sorry` を書いてはいけない",
   s!"{other}: 1 行: 記号の直後の `r` の後ろに文字列があり、生の文字列かどうかを決められない（文字列や注釈の範囲を、文面から決められない）"]
#guard count other "def g : Nat := f `r\"\\\" \" sorry" == 1

-- `s!` などの直後の文字列は、埋め込み `{…}` の中をコードとして読む（中に文字列があっても、外側の文字列は終わらない）
#guard violations other "def s : String := s!\"{f \"a\"}{(sorry : String)}\"" == [s!"{other}: `sorry` を書いてはいけない"]
#guard count other "def s : String := s!\"{f \"a\"} sorry {g \"b\"}\"" == 0
#guard count other "def s : String := s!\"a\\{b {f \"x\"} sorry\"" == 0
#guard count other "def p : IO Unit := println! \"v={f \"b\" (by_elab pure x)}\"" == 1
#guard violations other "def q (n : Nat) : Nat := dbg_trace \"n={f \"c\" (unsafe n)}\"; n" ==
  [s!"{other}: `unsafe` を書いてはいけない", s!"{other}: `dbg_trace` を書いてはいけない"]
/-- `.` の直後の名前の後ろに、文字列を書いた形（Leanは、どれも普通の文字列として読む） -/
def dotForms : List String :=
  ["def b (x : S) : Nat := (x).s! \"{\"", "def b : T := .f! \"{\"", "def b (x : Nat) : Nat := x |>.println! \"{\"",
   "def b := \"a\".s! \"{\"", "def b := f (·.s! \"{\")", "def b (x : S) : Nat := (x).s! /- -/ \"{\"",
   "#check x |>..s! \"{\"", "def b := x[0].s! \"{\"", "def b := ⟨1, 2⟩.s! \"{\""]

-- `dbg_trace` は、どこにも書けない（作戦の中では、直後の文字列を普通の文字列として読むので、`{` から先の読み方が、Leanと変わる）
#guard violations other "theorem t : True := by\n  dbg_trace \"{\"\n  trivial\ntheorem bad : False := sorry\ndef b : String := \"}\"" ==
  [s!"{other}: `dbg_trace` を書いてはいけない"]
#guard violations other "theorem t : True := by\n  dbg_trace \"x\"\n  trivial" == [s!"{other}: `dbg_trace` を書いてはいけない"]
#guard violations "CmVerify/Witness.lean" "def q (n : Nat) : Nat := dbg_trace \"n\"; n" == ["CmVerify/Witness.lean: `dbg_trace` を書いてはいけない"]
#guard count other "def f (x : Nat) : Nat := x.dbg_trace" == 0
-- 記号の単語（`!`）の直後の `s!` も、埋め込みを読む
#guard count other "def s : Bool := !s!\"{(sorry : String)}\".isEmpty" == 1
-- `s!` などと文字列の間に、文字のリテラルを挟むと、埋め込みを読まない（注釈は、挟める）
#guard count "CmVerify/Witness.lean" "def e : MetaM Unit := throwError 'a' \"{\" ++ sorry ++ \"}\"" == 1
#guard count "CmVerify/Witness.lean" "def e : MetaM Unit := throwError /- c -/ \"{(sorry : String)}\"" == 1
-- 識別子の一部の `s!` と、名前のリテラルの `s!` は、埋め込みを読まない
#guard count other "def s : String := xs!\"{\" ++ \"sorry\" ++ \"}\"" == 0
#guard count other "def s : Nat := f `s!\"{\" (sorry) \"}\"" == 1
-- 数や `#check` の直後に続けて書いた `s!` は、読み方を決められないので、違反にする
#guard violations other "#checks!\"{(1 : Nat)}\"" ==
  [s!"{other}: 1 行: 数や記号の直後に `s!` などがあり、その後ろに文字列がある（文字列や注釈の範囲を、文面から決められない）"]
#guard count other "def s : String := x.1s!\"{(1 : Nat)}\"" == 1
-- 埋め込みの中の `{ }`（構造体の値）と、その中の文字列
#guard count other "def s : String := s!\"{({ fst := 1, snd := \"}\" } : Nat × String).2}{(sorry : String)}\"" == 1
-- 普通の文字列の中の `{` は、埋め込みを始めない
#guard count other "def s : String := \"{\" ++ \"sorry\" ++ \"}\"" == 0
-- `m!` と `throwError` は、検査の命令を定義するファイルにだけ書ける（そこでは、埋め込みを読む）
#guard violations other "def e : MetaM Unit := throwError \"x\"" == [s!"{other}: `throwError` を書いてはいけない"]
#guard count other "def e : MessageData := m!\"x\"" == 1
#guard count "CmVerify/Witness.lean" "def e : MetaM Unit := throwError m!\"{f \"a\"}{(sorry : String)}\"" == 1
#guard count "CmVerify/Witness.lean" "def e : MetaM Unit := throwError\"{f \"a\"}{(sorry : String)}\"" == 1
#guard count "CmVerify/Witness.lean" "def e : MetaM Unit := throwError m!\"{f \"a\"} sorry\"" == 0
-- 引数を挟んで埋め込みを読む構文と、生の文面を読む構文は、どこにも書けない
#guard count "CmVerify/Witness.lean" "def e : MetaM Unit := throwErrorAt ref \"{f \"a\"}\"" == 1
#guard count "CmVerify/Witness.lean" "def e : MetaM Unit := do trace[Meta.debug] \"{f \"a\"}\"" == 1
#guard violations other "def x := html%{ a }" == [s!"{other}: `html%` を書いてはいけない"]
-- `prelude`（Leanの基本のライブラリを取り込まない）は、ファイルの初めに書けない（ほかの場所では、ただの名前）
#guard violations other "prelude\ndef x := 1" == [s!"{other}: ファイルの初めに `prelude` を書いてはいけない"]
#guard count other "-- 注釈\nmodule\nprelude\nimport Init.Prelude" == 1
#guard count other "def f (prelude : String) : String := prelude" == 0
-- 初めの `#lang` の行は、Leanが読む前に取り除くので、書けない（次の行の `prelude` と取り込みは、ファイルの初めに書いたものとして読む）
#guard violations other "#lang lean4\ndef x := 1" == [s!"{other}: ファイルの初めに `#lang` を書いてはいけない"]
#guard violations other "#lang lean4\nprelude\ndef x := 1" ==
  [s!"{other}: ファイルの初めに `prelude` を書いてはいけない", s!"{other}: ファイルの初めに `#lang` を書いてはいけない"]
#guard count other "#langlean4\r\nmodule\r\nprelude\r\n" == 2
#guard count other "#lang lean4\nimport Lake\ndef x := 1" == 2
#guard count other "#lang lean4\nimport Challenge.Spec.X\ndef x := 1" == 2
#guard count other "#lang lean4" == 1
-- `prelude` を隠して、`println!` を関数として定義し直し、その引数の文字列の間に書いた `sorry`
#guard (violations other "#lang lean4\nprelude\nimport Init.Core\ndef println! (_ : String) : Nat := 0\ndef a : Nat := println! \"{\"\ntheorem bad : False := sorry\ndef b : Nat := println! \"}\"").contains
  s!"{other}: ファイルの初めに `prelude` を書いてはいけない"
-- ファイルの初めでない `#lang` は、Leanが取り除かない（Leanは、構文の誤りにする）
#guard dropLang " #lang lean4\nprelude" == " #lang lean4\nprelude"
#guard dropLang "-- 注釈\n#lang lean4\nprelude" == "-- 注釈\n#lang lean4\nprelude"
#guard dropLang "#lang lean4\nprelude" == "\nprelude"
#guard dropLang "#lang lean4" == ""
-- 取り除いた後も、行の番号は変わらない
#guard (violations challenge "#lang lean4\ndef x := 1").contains s!"{challenge}: 2 行: 命題のファイルに書けない行（`def`）"
-- NULは、どこにも書けない（注釈と文字列の中でも）
#guard violations other "def x := 1 -- a\x00b" == [s!"{other}: NUL（U+0000）を書いてはいけない"]
#guard count other "def s : String := \"a\x00b\"" == 1
#guard count challenge "theorem a.stmt : f \"\x00\" = 1 := sorry" == 1
-- 構文の引用は、検査の命令を定義するファイルにだけ書ける
#guard violations other "def z : MacroM Syntax := `(tactic| rfl)" == [s!"{other}: ``(…)` を書いてはいけない"]
#guard count "CmVerify/Witness.lean" "def z : MacroM Syntax := `(tactic| rfl)" == 0
#guard count other "def n : Lean.Name := `a.b" == 0
-- 字句の表に単語を足す命令も同じ
#guard violations other "notation \"X\" => True" == [s!"{other}: `notation` を書いてはいけない"]
#guard count other "local infixl:65 \" +- \" => f" == 1
#guard count other "syntax \"y-\" : term" == 1
#guard count "CmVerify/Witness.lean" "syntax \"y\" : term" == 0

-- `«…»` で囲んだ名前の中の `"` や `--` は、文字列や注釈を始めない
#guard violations other "def «\"» : Nat := 0\nelab \"#x\" : command => pure ()" == [s!"{other}: `elab` を書いてはいけない"]
#guard violations other "def «--» : Nat := 1 elab \"#x\" : command => pure ()" == [s!"{other}: `elab` を書いてはいけない"]
-- `"` を含む文字のリテラルは、文字列を始めない
#guard count other "def c : Char := '\"'\ndef d : String := \"sorry\"\ndef e : Char := '\\\"'\ndef f := \"axiom\"" == 0
#guard count other "def c : List Char := ['\\x41', '\\u0041', 'a', '\\n', '\\'']\ndef h (x' : Nat) := x'" == 0
-- 識別子や `]` の直後の `'` は、文字のリテラルを始めない（後ろの `"` は、文字列の始まりになる）
#guard violations other "def y : String := a'\"'\"\nelab \"#x\" : command => pure ()" == [s!"{other}: `elab` を書いてはいけない"]
#guard violations other "def y : Nat := #[5][0]'\"'x\"\nelab \"#x\" : command => pure ()" == [s!"{other}: `elab` を書いてはいけない"]
#guard count other "def y (xs : Array Nat) (h' : 0 < xs.size) : Nat := xs[0]'h'" == 0
-- 記号の直後の `'` は、文字のリテラルを始める（`!` と、識別子の直後の `.` も、記号である）
#guard count other "def y : Bool := !'\"'.isAlpha\ndef z : String := \"sorry\"" == 0
#guard count other "def y : Bool := f x.'\"' \"sorry\"" == 0
-- 数の直後の `'` は、文字のリテラルを始める（識別子の続きとして読むと、後ろの読み分けがずれるので、違反にする）
#guard violations other "def y : Nat := f 1'«' \"»\" sorry \"\"" ==
  [s!"{other}: `sorry` を書いてはいけない",
   s!"{other}: 1 行: 数や記号の直後に `'` があり、文字のリテラルの始まりかどうかを決められない（文字列や注釈の範囲を、文面から決められない）"]
#guard (violations other "def y : Nat := f 1'+'\"' \" sorry \"\"").length == 2
-- `#'` と `+1]` は、名前空間を開いたときだけ単語になるので、その直後の `'` は、読み方を決められない
#guard violations other "def y : Nat := f #'a' 1" ==
  [s!"{other}: 1 行: `#` や `+1]` の直後の `'` が、文字のリテラルの始まりかどうかを決められない（文字列や注釈の範囲を、文面から決められない）"]
#guard count other "def y (xs : Array Nat) (i : Nat) (h : i+1 < xs.size) : Nat := xs[i+1]'h" == 1
#guard count other "def y (xs : Array Nat) (i : Nat) (h : i + 1 < xs.size) : Nat := xs[i + 1]'h" == 0
-- `//`、`\/`、`<-` の直後の `-` は、注釈を始めない（文面では注釈に見えるので、違反にする）
#guard violations other "def b : { x : Int //-1 < x } := ⟨0, by decide⟩\nelab \"#x\" : command => pure ()" ==
  [s!"{other}: 1 行: `/` や `\\` の直後に `/-` がある（Leanは `//` や `\\/` と `-` に分けて読み、注釈にしない）（文字列や注釈の範囲を、文面から決められない）"]
#guard count other "def e : Prop := True \\/-True" == 1
#guard violations other "def e : Id Nat := do let x<--(pure 1); pure x" ==
  [s!"{other}: 1 行: `<` の直後に `--` がある（Leanは `<-` と `-` に分けて読み、注釈にしない）（文字列や注釈の範囲を、文面から決められない）"]
-- 注釈を始める印の次の1文字は、注釈の終わりや入れ子の始まりの一部にならない（`/-/-/` は、閉じた注釈である）
#guard count other "/-/-/ theorem bad : False := sorry\n-- -/ -/" == 1
#guard count other "/--/ \" -/ theorem bad : False := sorry -- \"\ndef x := 1" == 1
#guard count other "/-/ sorry -/ def x := 1" == 0
-- 識別子、数、括弧の直後の注釈は、そのまま注釈として読む
#guard count other "def e : Nat := 1-- sorry\ndef f : Nat := 2/- sorry -/\ndef g : Nat := (3)-- sorry" == 0
-- Leanは、読む前に `\r\n` を `\n` に直すので、`'\r\n'` は、改行の文字のリテラルである（その後ろの `"` は、文字列を始める）
#guard count other "def p : Prop := '\r\n'='\"'\ntheorem bad : False := sorry\n-- \"" == 1
#guard count other "def c : Char := '\r\n'\ndef s := \"sorry\"" == 0
-- 行の終わりが `\r\n` のファイルは、`\n` のファイルと同じに読む
#guard count other "def x : Nat := 1\r\n-- sorry\r\ndef y : Nat := 2\r\n" == 0
#guard count other "def x : Nat := 1\r\ntheorem bad : False := sorry\r\n" == 1
-- 直すのは1回だけ（`\r\r\n` は `\r\n` になり、残った `\r` を、Leanは字句の誤りにする）
#guard (scan "def x := 1\r\r\n").2.length == 1
#guard count other "def x := 1\r\r\n" == 1
#guard count other "def x := 1\r\n" == 0
#guard (scan "def x := 1\rdef y := 2").2.length == 1
-- 文字列、注釈、文字のリテラルの中の `\r` は、そのまま読む
#guard (scan "def s := \"a\rb\" -- c\rd\ndef c := '\r'").2 == []
-- 文字列の中の改行（`\` の直後の改行を含む）は、行の数を変えない
#guard ((stripCommentsAndStrings "def s := \"a\\\nb\"\n-- c\nx").splitOn "\n").length == 4

-- カーネルの検査を止める設定
#guard violations other "set_option debug.skipKernelTC true in\ntheorem t : True := trivial" == [s!"{other}: `debug.skipKernelTC` を書いてはいけない"]
#guard count other "set_option debug.«skipKernelTC» true" == 1

-- 命令や項の処理を足す書き方は、検査の命令を定義するファイルにだけ書ける
#guard violations other "elab \"#x\" : command => pure ()" == [s!"{other}: `elab` を書いてはいけない"]
#guard count other "macro \"x\" : term => pure x" == 1
#guard count other "run_cmd pure ()" == 1
#guard count other "initialize pure ()" == 1
-- 属性は、書ける一覧にあるものだけを書ける（取り込んだときに処理を動かす `init` は、`initialize` と同じ働きをする）
#guard violations other "@[init] def setup : IO Unit := pure ()" ==
  [s!"{other}: `@[init]` を書いてはいけない（書ける属性は、`lean/README.md` の規則にある）"]
#guard count other "@[inline, init setup] opaque x : Nat" == 1
#guard count other "attribute [init] setup" == 1
#guard count other "attribute\n  [init] setup" == 1
#guard count other "@[«init»] def setup : IO Unit := pure ()" == 1
#guard count other "def a : Nat := b@[init] def setup : IO Unit := pure ()" == 1
#guard count "CmVerify/Witness.lean" "@[init] def setup : IO Unit := pure ()" == 1
-- 命令、項、作戦の処理を足す属性
#guard count other "@[builtin_command_elab kind] def f : Nat := 0" == 1
#guard count other "@[tactic kind] def f : Nat := 0" == 1
#guard count other "@[specialize, app_unexpander f] def g : Nat := 0" == 1
#guard count other "@[tactic a] def f : Nat := 0\n@[tactic b] def g : Nat := 0" == 1
-- 単語として違反にした名前は、属性としては重ねて出さない
#guard count other "@[command_elab kind] def f : Nat := 0" == 1
#guard count "CmVerify/Witness.lean" "@[command_elab kind] def f : Nat := 0" == 0
-- 書ける属性
#guard count other "@[simp, cm_spec, inline] def f : Nat := 0" == 0
#guard count other "@[simp ←, grind =] theorem t : True := trivial" == 0
#guard count other "@[deprecated f (since := \"2026-12-29\"), reducible] def g : Nat := 0" == 0
#guard count other "attribute [simp] f" == 0
#guard count other "attribute [local simp] f" == 0
#guard count other "attribute [-simp] f" == 0
#guard count other "attribute [cm_spec_proc] Nat.reduceAdd" == 0
-- 名前が `attribute` で終わる関数の、インスタンスの引数は、属性にしない
#guard count other "def emit_attribute [ToString α] (x : α) : String := toString x" == 0
-- `init` という名前の変数と、名前付きの引数は、属性にしない
#guard count other "def f (init : Nat) : List Nat := [init]" == 0
#guard count other "def f (xs : List Nat) : Nat := xs.foldl (init := 0) (· + ·)" == 0
-- `simp` の中で動く処理を足す書き方は、証明の道具を定義するファイルにだけ書ける
#guard count other "simproc_decl p (_) := fun _ => pure .continue" == 1
#guard count other "simproc_pattern% _ => p" == 1
#guard count "CmVerify/Proof/Norm.lean" "simproc_decl p (_) := fun _ => pure .continue" == 0
-- `#eval` は、`Test.lean` という名前のファイルにだけ書ける
#guard violations other "#eval 1" == [s!"{other}: `#eval` を書いてはいけない（`Test.lean` という名前のファイルにだけ書ける）"]
#guard count "CmVerify/Backend/X/Test.lean" "#guard_msgs in #eval f" == 0
-- `#eval!` は、`Test.lean` にも書けない
#guard violations other "#guard_msgs in #eval! f" ==
  [s!"{other}: `#eval!` を書いてはいけない", s!"{other}: `#eval` を書いてはいけない（`Test.lean` という名前のファイルにだけ書ける）"]
#guard violations "CmVerify/Backend/X/Test.lean" "#eval! f" == ["CmVerify/Backend/X/Test.lean: `#eval!` を書いてはいけない"]
-- 命令は、書ける一覧（`allowedCommands`）にあるものだけを書ける
#guard allowedCommands.all commandWords.contains
#guard allowedCommands.all fun w => count other s!"{w} Lean" == 0
-- `#eval` と同じに、書いた項を処理として動かす命令と、作戦が呼ぶ処理を登録する命令
#guard ["#html", "postprocess_traces", "set_library_suggestions"].all fun w =>
  violations other s!"{w} (fun x => do pure x)" == [s!"{other}: `{w}` を書いてはいけない"]
#guard (violations other "#postprocess_traces").contains s!"{other}: `#postprocess_traces` を書いてはいけない"
-- 一覧に無い命令は、どれも違反になる（検査の命令を定義するファイルには書ける）
#guard (commandWords.filter fun w => !allowedCommands.contains w).all fun w => count other s!"{w} x" != 0
#guard count "CmVerify/Witness.lean" "#html x" == 0
-- 文書の注釈や修飾の後ろにしか書けない命令も、違反になる
#guard violations other "/-- 説明 -/\nadd_decl_doc x" == [s!"{other}: `add_decl_doc` を書いてはいけない"]
#guard violations other "private aux_def foo : Nat := 42" == [s!"{other}: `aux_def` を書いてはいけない"]
-- 一覧に無い命令の単語は、コンストラクタの名前や、`.` の直後の名前としても書けない（Leanは名前として読むが、検査は単語で調べる）
#guard violations other "inductive Op where\n  | seal\ndef a : Op := .seal" == [s!"{other}: `seal` を書いてはいけない"]
-- 命令でない単語は、一覧に無くても書ける
#guard count other "def f (x : Nat) : Nat := by\n  show x = x\n  exact rfl" == 0
#guard count "CmVerify/Backend/X/Test.lean" "#eval 1" == 0
#guard count other "def evalAll : Nat := 0" == 0
-- `#` は名前の一部にならないので、名前や数の直後の `#eval` も動く
#guard count other "def b : Nat := 2#eval 1" == 1
#guard count other "def b : Nat := c#eval 1" == 1
-- 項や作戦の中で処理を動かす書き方も同じ
#guard count other "def t : Nat := by_elab pure (Lean.mkNatLit 1)" == 1
#guard count other "theorem t : True := by run_tac pure ()" == 1
#guard count "CmVerify/Witness.lean" "elab \"#x\" : command => pure ()" == 0
#guard count other "def f := Lean.Elab.Command.elabCommand" == 0

/-- 命題のファイルの違反から、パスを除いたもの -/
def shape (text : String) : List String := (violations challenge text).map fun v => (v.drop (challenge.length + 2)).toString

-- 命題のファイルに書ける形
#guard shape "import CmVerify.Spec.X\n\nnamespace A\n\nvariable {α : Type}\n\ntheorem t.stmt (n : Nat) :\n    n = n := sorry\n\nend A\n" == []
#guard shape "-- 注釈\ntheorem t.stmt : \"x := sorry\" = \"x := sorry\" := sorry" == []
-- 命題でない定理と、`:= sorry` で終わらない命題
#guard shape "theorem t : True := sorry" == ["1 行: 命題の名前（t）は、`.stmt` で終える"]
#guard shape "theorem t.stmt : True := by sorry" ==
  ["`sorry` を書いてはいけない", "`by` を書いてはいけない", "最後の命題が `:= sorry` で終わっていない"]
#guard shape "theorem t.stmt : True :=\n  sorry" == ["`sorry` を書いてはいけない", "最後の命題が `:= sorry` で終わっていない"]
#guard shape "theorem t.stmt : True := trivial\ntheorem u.stmt : True := sorry" == ["2 行: 前の命題が `:= sorry` で終わっていない"]
-- 命題を文面に書かずに作る書き方
#guard shape "theorem t.stmt : type_of% @t := sorry" == ["名前の直後に `%` を付けた書き方（`type_of%` など）を書いてはいけない（剰余は、`%` の前に空白を入れる）"]
#guard shape "theorem t.stmt : value_of% t := sorry" == ["名前の直後に `%` を付けた書き方（`type_of%` など）を書いてはいけない（剰余は、`%` の前に空白を入れる）"]
#guard shape "theorem t.stmt : by_elab pure (Lean.mkConst `True) := sorry" == ["`by_elab` を書いてはいけない"]
-- 命令を始める単語は、どれも命題の中に書けない（記号や数の直後でも、そこから命令が始まる）
#guard shape "theorem t.stmt : True := trivial unif_hint (x : Nat) where ⊢ x ≟ x theorem u.stmt : True := sorry" == [
  "1 行: 命題の中の、括弧の外の `:=` は、最後の `:= sorry` だけにする",
  "1 行: 命題の中に `theorem` を書いてはいけない（別の命令が始まる）",
  "1 行: 命題の中に `unif_hint` を書いてはいけない（別の命令が始まる）",
  "1 行: 命題の中に `where` を書いてはいけない（別の命令が始まる）"]
#guard shape "theorem t.stmt : f ⟨1, 2⟩seal f = 1 := sorry" == ["1 行: 命題の中に `seal` を書いてはいけない（別の命令が始まる）"]
#guard shape "theorem t.stmt : g 1 = 1@[simp] := sorry" == ["1 行: 命題の中に `@[` を書いてはいけない（別の命令が始まる）"]
#guard shape "theorem t.stmt : x.end = y.open := sorry" == []
-- ファイルの中身を取り込む書き方は、どこにも書けない（命題が文面に現れない）
#guard shape "theorem t.stmt : \"a\" = include_str \"x.txt\" := sorry" == ["`include_str` を書いてはいけない"]
-- 文字列の埋め込みは、命題のファイルに書けない
#guard shape "theorem t.stmt : s!\"{1}\" = \"1\" := sorry" == ["`s!` を書いてはいけない"]
#guard shape "theorem t.stmt : (dbg_trace \"x\"; 1) = 1 := sorry" == ["`dbg_trace` を書いてはいけない"]
-- `.` の直後の名前を、Leanは予約語として読まない（`(x).s! "{"` の文字列は、普通の文字列である）
#guard dotForms.all fun head => violations other (head ++ "\ntheorem bad : False := sorry\ndef c : String := \"}\"") ==
  [s!"{other}: `sorry` を書いてはいけない", s!"{other}: 1 行: `.` の直後に `s!` などがあり、その後ろに文字列がある（文字列や注釈の範囲を、文面から決められない）"]
-- `.` の直後でも、名前が続いていれば、1つの識別子である（`x.s!`、`(x).a.s!`）。空白を挟めば、`s!` は予約語である
#guard ["def b := x.s! \"{\"", "def b := (x).a.s! \"{\"", "def b := (x).s!.a \"{\""].all fun head =>
  violations other (head ++ "\ntheorem bad : False := sorry\ndef c : String := \"}\"") == [s!"{other}: `sorry` を書いてはいけない"]
#guard count other "def b := f (. s! \"{1}\")\ndef c := !s! \"{1}\"\ndef d (x : S) : Nat := (x).s! + (x).r" == 0
-- docコメントの中のコードを動かす設定と命令は、どこにも書けない（注釈の中は、検査が読まない）
#guard ["set_option doc.verso true", "set_option «doc».«verso» true in\ntheorem t : True := trivial",
    "set_option doc.verso.module true"].all fun text => violations other text == [s!"{other}: `doc.verso` を書いてはいけない"]
#guard violations other "docs_to_verso x" == [s!"{other}: `docs_to_verso` を書いてはいけない", s!"{other}: `doc.verso` を書いてはいけない"]
#guard violations "CmVerify/Witness.lean" "docs_to_verso x" == ["CmVerify/Witness.lean: `doc.verso` を書いてはいけない"]
#guard violations "CmVerify/Witness.lean" "set_option doc.verso true" == ["CmVerify/Witness.lean: `doc.verso` を書いてはいけない"]
#guard count other "def s : String := \"doc.verso\" -- docs_to_verso" == 0
-- 剰余は、`%` の前に空白を入れれば書ける
#guard shape "theorem t.stmt (n : Nat) : n % 2 = n % 2 := sorry" == []
-- 命題のほかの宣言（字下げした行から始める書き方を含む）
#guard shape "axiom t : False" == ["`axiom` を書いてはいけない", "1 行: 命題のファイルに書けない行（`axiom`）"]
#guard shape "def helper : Prop := True" == ["1 行: 命題のファイルに書けない行（`def`）"]
#guard shape "run_cmd pure ()" == ["`run_cmd` を書いてはいけない", "1 行: 命題のファイルに書けない行（`run_cmd`）"]
#guard shape "theorem t.stmt : True := sorry\n  alias u.stmt := u" == ["2 行: 字下げした行は、命題の中にだけ書ける"]
#guard shape "variable (h : True := sorry)" == ["`sorry` を書いてはいけない"]
#guard shape "theorem t.stmt (h : True := sorry) : True := sorry" == ["`sorry` を書いてはいけない"]
#guard shape "open A in theorem t : True := sorry" == ["1 行: `open` の行は、`open 名前…` の形で書く（`in` と、別の命令は続けられない）"]
-- 命題でない行の後ろに、別の命令を続ける書き方
#guard shape "section def helper : Prop := True" == ["1 行: `section` の行は、`section` か `section 名前` の形で書く"]
#guard shape "end X notation \"X\" => True" == ["`notation` を書いてはいけない", "1 行: `end` の行は、`end` か `end 名前` の形で書く"]
#guard shape "namespace A instance : Inhabited Nat := ⟨0⟩" == ["1 行: `namespace` の行は、`namespace 名前` の形で書く"]
#guard shape "import CmVerify.M def x : Nat := 1" == ["1 行: `import` の行は、`import モジュール` の形で、1行に1つ書く"]
#guard shape "open Nat in notation \"X\" => True" ==
  ["`notation` を書いてはいけない", "1 行: `open` の行は、`open 名前…` の形で書く（`in` と、別の命令は続けられない）"]
#guard (shape "open Nat export Foo (bar)").length == 1
#guard shape "variable (n : Nat) def helper : Nat := n" == ["1 行: `variable` の行は、括弧で囲んだ変数の宣言だけを、1行で書く"]
#guard shape "open A.B (c d) E\nvariable {α : Type} [Inhabited α] (xs : List (α × Nat))\nsection S\nend S\nsection\nend" == []
-- 証明を書いて命題を終え、同じ行や続きの行から、別の宣言を始める書き方
#guard shape "theorem t.stmt : True := trivial def helper : False := sorry" ==
  ["1 行: 命題の中の、括弧の外の `:=` は、最後の `:= sorry` だけにする", "1 行: 命題の中に `def` を書いてはいけない（別の命令が始まる）"]
#guard shape "theorem t.stmt : True := trivial\n  local notation \"X\" => True\n  theorem u.stmt : X := sorry" ==
  ["`notation` を書いてはいけない", "1 行: 命題の中の、括弧の外の `:=` は、最後の `:= sorry` だけにする",
   "1 行: 命題の中に `local` を書いてはいけない（別の命令が始まる）", "1 行: 命題の中に `notation` を書いてはいけない（別の命令が始まる）",
   "1 行: 命題の中に `theorem` を書いてはいけない（別の命令が始まる）"]
#guard (shape "theorem t.stmt : True := trivial variable [NeZero n] theorem u.stmt : n = n := sorry").length == 3
#guard shape "theorem t.stmt : True → True\n  | _ => trivial\n  def junk : True := sorry" ==
  ["1 行: 命題の中に `def` を書いてはいけない（別の命令が始まる）"]
-- 括弧の中の `:=`（既定値、構造体の値）は、命題の中に書ける
#guard shape "theorem t.stmt (n : Nat := 0) : ({ fst := n, snd := 2 } : Nat × Nat).2 = 2 := sorry" == []
-- 文書の注釈と同じ行に書いた命題は、字下げした行にしない
#guard shape "/-- 説明 -/ theorem t.stmt : True := sorry" == []

-- 命題を取り込めるのは、命題のファイルだけ
#guard violations spec "import Challenge.Spec.X" == [s!"{spec}: `Challenge` を取り込んではいけない"]
#guard count "Solution.lean" "import Challenge" == 1
#guard count "Challenge.lean" "import Challenge.Spec.X" == 0
#guard count spec "import CmVerify.Spec.Challenge" == 0
-- `import` の後で改行する書き方、1行に2つ書く書き方、`«»` で囲んだ名前も見つける
#guard count spec "import\n  Challenge.Spec.X" == 1
#guard count spec "import CmVerify.Str import Challenge.Spec.X" == 1
#guard count spec "import «Challenge».Spec.X" == 1
#guard count spec "import all Challenge.Spec.X" == 1
#guard count spec "module\npublic import Challenge.Spec.X" == 1
-- 取り込みは、ファイルの初めの並びだけから集める（`«import»` という名前の関数の呼び出しは、取り込みでない）
#guard imports "import A.B\nimport all C\npublic meta import «D».E\ndef «import» (n : Nat) : Nat := n\ndef x := «import» F" == ["A.B", "C", "D.E"]
#guard count spec "def «import» (n : Nat) : Nat := n\ntheorem u : «import» Challenge = 0 := rfl" == 0
-- 取り込めるのは、Leanの基本のライブラリと、このライブラリのモジュールだけ
#guard violations other "import Lake\nimport Std.Data.HashMap\nimport Lean\nimport CmVerify.Str" ==
  [s!"{other}: `Lake` を取り込んではいけない（取り込めるのは、`Init`、`Std`、`Lean` と、このライブラリのモジュールだけ）"]
-- 名前に `Challenge` を含むだけのファイルは、命題のファイルにしない
#guard count "CmVerify/Spec/Challenge.lean" "theorem t : True := sorry" == 1

-- ビルドの設定に書ける行
#guard lakefileProblems "name = \"cmverify\"\nversion = \"0.1.0\"\ndefaultTargets = [\"CmVerify\", \"cmverify\"]\n\n# 注釈\n[[lean_lib]]\nname = \"CmVerify\"\n\n[[lean_exe]]\nname = \"cmverify\"\nroot = \"Main\"\n" == []
-- Leanへ渡す設定、ソースの場所、ほかのパッケージは書けない（エスケープで書いた設定の名前も止まる）
#guard (lakefileProblems "[leanOptions]\ndebug.\"skipKernel\\u0054C\" = true").length == 2
#guard lakefileProblems "[[lean_lib]]\nname = \"Extra\"\nsrcDir = \"../other\"" ==
  ["lakefile.toml: 3 行: 書けない設定（`srcDir = \"../other\"`）。書けるのは、`name`、`version`、`root`、`defaultTargets` と、`[[lean_lib]]`、`[[lean_exe]]` だけ"]
#guard (lakefileProblems "[[require]]\nname = \"mathlib\"").length == 1
#guard (lakefileProblems "moreLeanArgs = [\"-DwarningAsError=false\"]").length == 1
#guard (lakefileProblems "name = \"a b\"").length == 1

/-! ## 文面の読み分けが頼っている、Leanの字句の表と構文の形 -/

open Lean in
/-- 字句の表の単語（名前空間を開くと使えるようになる単語も入れる） -/
def allTokens : CoreM (List String) := do
  let env ← getEnv
  let mut opened := env
  for ns in env.getNamespaces.toList do
    opened := Parser.parserExtension.activateScoped opened ns
  return (Parser.getTokenTable opened).values.toList

/-- 単語の中の `c`（先頭を除く）ごとの、直前の文字と直後の文字 -/
def around (token : String) (c : Char) : List (Char × Option Char) :=
  let cs := token.toList
  ((cs.zip (cs.drop 1)).zip ((cs.drop 2).map some ++ [none])).filterMap fun ((before, here), after) =>
    if here == c then some (before, after) else none

/-- 単語の中の、隣り合う2文字の並び -/
def pairs (token : String) : List (Char × Char) :=
  let cs := token.toList
  cs.zip (cs.drop 1)

/-- 識別子の形（`.` で区切った各部分が、識別子の始まりの文字で始まる）かどうか -/
def identShaped (token : String) : Bool :=
  (token.splitOn ".").all fun part => (part.toList.head?.map Lean.isIdFirst).getD false

/--
字句の表の単語のうち、読み分けの前提に合わないものの説明。

- `"` と `«»` と空白を含む単語は無い（コードの中の `"` は、いつも文字列の始まりになる）
- 単語の中の `'` の前は、識別子の文字か、`primeGlue` の文字である
- `-` で終わる単語（注釈を始める印を除く）の、`-` の前は、`dashGlue` の文字である（`/` も同じ）
- 注釈を始める印（`/` と `-` の並び）を含む単語は、文書の注釈を始める2つだけである
- 記号の直後の `r` で終わる単語は無い（記号の直後の `r"` は、いつも生の文字列の始まりになる）
- 記号の直後に識別子の始まりの文字が続く単語は、`wordGlue` の文字か、構文の引用の `(` で始まる（ほかの記号の後ろでは、識別子が新しい単語として始まる）
- 識別子の文字と `.` だけの単語は、識別子の形か、`wordStep` が記号として読む5つである
- `primeGlue` の文字で終わる2文字以上の単語は、`+1]` だけである（`primeUnsure`）
- バッククォートの直後に識別子の文字が続く単語は無い（バッククォートの直後の識別子は、いつも名前のリテラルになる）
-/
def tokenProblems (tokens : List String) : List String :=
  tokens.flatMap fun t =>
    let quote := if t.toList.any (fun c => c == '"' || c == '«' || c == '»' || c.isWhitespace) then [s!"`{t}`: `\"` か `«»` か空白を含む"] else []
    let prime := if t.startsWith "'" || (around t '\'').any (fun (b, _) => !(Lean.isIdRest b || primeGlue.contains b)) then
      [s!"`{t}`: `'` の前が、識別子の文字でも `primeGlue` の文字でもない"] else []
    let last (a : Option Char) : Bool := a == none || a == some '-'
    let comment := if t.startsWith "/-" then (if t == "/--" || t == "/-!" then [] else [s!"`{t}`: 注釈を始める印で始まる"]) else
      (if (around t '-').any (fun (b, a) => last a && !dashGlue.contains b) then [s!"`{t}`: `-` の前が、`dashGlue` の文字でない"] else [])
      ++ (if (around t '/').any (fun (b, a) => last a && !slashGlue.contains b) then [s!"`{t}`: `/` の前が、`slashGlue` の文字でない"] else [])
      ++ (if (pairs t).contains ('/', '-') then [s!"`{t}`: 注釈を始める印を含む"] else [])
    let raw := if (around t 'r').any (fun (b, a) => !Lean.isIdRest b && (a == none || a == some '"' || a == some '#')) then
      [s!"`{t}`: 記号の直後の `r` で終わる"] else []
    let cs := t.toList
    let glue := if ((cs.zip (cs.drop 1)).zip ('\x00' :: cs)).any (fun ((a, b), before) =>
        !wordChar a && Lean.isIdFirst b && !(wordGlue.contains a || (a == '(' && before == '`'))) then
      [s!"`{t}`: 記号の直後に、識別子の始まりの文字が続く"] else []
    let word := if cs.all wordChar && !(identShaped t || ["?", "!", ".", "..", "..."].contains t) then
      [s!"`{t}`: 識別子の文字と `.` だけでできているが、識別子の形でない"] else []
    let tail := if t.length ≥ 2 && t != "+1]" && (cs.getLast?.map primeGlue.contains).getD false then
      [s!"`{t}`: `primeGlue` の文字で終わる"] else []
    let tick := if (pairs t).any (fun (a, b) => a == '`' && Lean.isIdRest b) then [s!"`{t}`: バッククォートの直後に、識別子の文字が続く"] else []
    quote ++ prime ++ comment ++ raw ++ glue ++ word ++ tail ++ tick

#guard tokenProblems ["<-", "//", "\\/", "/--", "]'", "for_in'%", "#reduce", "->", "<->", "-", "/", "s!"] == []
#guard ["a\"b", "|'", "|-", "+/", "(r", "simp-"].all fun t => !(tokenProblems [t]).isEmpty
#guard tokenProblems ["#check", "~m", "`(tactic|", "+1]", "x.y", "?", "...", "trace[", "=ₐ", ",*,?"] == []
#guard ["a b", "x/-y", "/-?", "@foo", "(tactic|", "x..y", "1st", "]]", "`x"].all fun t => !(tokenProblems [t]).isEmpty

open Lean in
/-- 文字を1つずつ読む、構文解析の関数（これを使う定義は、字句の規則と違う読み方で、生の文面を読める） -/
def lowLevel : List Name :=
  [``Lean.Parser.takeWhileFn, ``Lean.Parser.takeWhile1Fn, ``Lean.Parser.takeUntilFn, ``Lean.Parser.satisfyFn,
   ``Lean.Parser.rawFn, ``Lean.Parser.chFn, ``Lean.Parser.rawCh, ``Lean.Parser.ParserState.next,
   ``Lean.Parser.ParserState.next', ``Lean.Parser.ParserState.setPos, ``Lean.Parser.finishCommentBlock,
   ``Lean.Parser.rawStrLitFnAux, ``Lean.Parser.interpolatedStrFn]

open Lean in
/--
定義の名前。
`partial def` の中身は、名前の終わりに `_unsafe_rec` の付いた定義にあるので、元の名前に直す。
`builtin_initialize` の中身は、名前の後ろに、書いた場所ごとの印の付いた定義にあるので、印を除く。
`private` な定義の名前（`_private` で始まる）と、Leanが作る補助の定義の名前は、そのまま返す。
-/
def ownerName (name : Name) : Name :=
  match name.eraseMacroScopes with
  | .str owner "_unsafe_rec" => owner
  | other => other

#guard ownerName `A.b._unsafe_rec == `A.b
#guard ownerName (Lean.addMacroScope `M `A.initFn 1) == `A.initFn
#guard ownerName `_private.M.A.b == `_private.M.A.b

open Lean in
/-- 文字列の埋め込みを読む構文の名前、生の文面を読む関数を使うモジュールの名前、`interpMarkers` の単語を文字列として持つ定義の名前 -/
def rawSyntax : CoreM (List String × List String × List String) := do
  let env ← getEnv
  let mut interp : List String := []
  let mut mods : List Name := []
  let mut users : List String := []
  for (name, info) in env.constants.toList do
    if info matches .thmInfo _ then continue
    let some value := info.value? | continue
    -- このファイルの定義（一覧を作る関数そのもの）は、数えない
    let some idx := env.getModuleIdxFor? name | continue
    let used := value.getUsedConstants
    if used.any (lowLevel.contains ·) then
      let m := env.header.moduleNames[idx.toNat]!
      unless mods.contains m do mods := m :: mods
    let owner := ownerName name
    if !interp.contains (toString owner) && (used.contains ``Lean.Parser.interpolatedStr
        || (value.find? (· == .lit (.strVal "interpolatedStr"))).isSome) then
      interp := toString owner :: interp
    -- 構文の中の単語は、前後に空白を付けて書いてあることがある（`"dbg_trace "`）
    let marker (e : Expr) : Bool := match e with
      | .lit (.strVal text) => interpMarkers.contains (Str.trim text)
      | _ => false
    if !(`CmVerify).isPrefixOf (privateToUserName owner) && !users.contains (toString owner) && (value.find? marker).isSome then
      users := toString owner :: users
  return (interp.mergeSort (· < ·), (mods.map toString).mergeSort (· < ·), users.mergeSort (· < ·))

/--
文字列の埋め込みを読む構文（初めの2つは、埋め込みを読む構文解析器そのもの）。
`scan` は、`s!`、`f!`、`println!`、`dbg_trace`、`m!`、`throwError` の直後の文字列で、埋め込みを読む（`interpMarkers`）。
残り（引数や `[…]` を挟むものと、`report…Issue!`）は、`forbiddenEverywhere` と `forbiddenParts` で禁止している。
終わりの3つ（`_private` で始まるもの）は、構文ではない（`macro` の引数の扱い、構文解析器の別名の登録、説明の登録）。
-/
def expectedInterp : List String :=
  ["Lean.Parser.interpolatedStr", "Lean.Parser.interpolatedStrNoAntiquot",
   "termS!_", "Std.termF!_", "termPrintln!__", "Lean.Parser.Term.dbgTrace", "Lean.Parser.Term.doDbgTrace",
   "Lean.termM!_", "Lean.termThrowError__",
   "Lean.termThrowErrorAt____", "Lean.Parser.Term.throwNamedErrorMacro", "Lean.Parser.Term.throwNamedErrorAtMacro",
   "Lean.Parser.Term.logNamedErrorMacro", "Lean.Parser.Term.logNamedErrorAtMacro",
   "Lean.Parser.Term.logNamedWarningMacro", "Lean.Parser.Term.logNamedWarningAtMacro",
   "Lean.«doElemTrace[_]__»", "Lean.«termMacro.trace[_]_»", "Lean.Meta.Grind.«doElemTrace_goal[_]__»",
   "Lean.Meta.Sym.doElemReportIssue!__", "Lean.Meta.Sym.doElemReportDbgIssue!__",
   "Lean.Meta.Grind.EMatch.doElemReportEMatchIssue!__",
   "_private.Lean.Elab.MacroArgUtil.0.Lean.Elab.Command.expandMacroArg.mkSyntaxAndPat", "_private.Lean.Parser.0.Lean.Parser.initFn",
   "_private.Lean.Parser.StrInterpolation.0.Lean.Parser.interpolatedStr._regBuiltin.Lean.Parser.interpolatedStr.docString_1"]

/--
`interpMarkers` の単語を、文字列として持つ定義（Leanの基本のライブラリの全体から集める）。

- 文字列の埋め込みを読む構文: `termS!_`、`Std.termF!_`、`termPrintln!__`、`Lean.termM!_`、`Lean.termThrowError__`、`Lean.Parser.Term.dbgTrace`、`Lean.Parser.Term.doDbgTrace`
- 普通の文字列を読む構文: `Lean.Parser.Tactic.dbgTrace`（作戦の `dbg_trace`。このために、`dbg_trace` を `forbiddenEverywhere` で禁止している）
- 残りは、文字列を読まない（構文を表示する処理、展開する処理、`do` の中で項の始まりにできない単語の一覧）。`macro_rules` の中身は、`_aux_` で始まる名前の定義にある

ここに無い定義が増えたら、その単語の直後の文字列を、普通の文字列として読む構文でないことを確かめる。
-/
def expectedMarkerUsers : List String :=
  ["Lean.Elab.Do.elabDoDbgTrace", "Lean.Elab.ErrorExplanation.expandNamedErrorMacro", "Lean.Elab.Term.Do.ToTerm.seqToTerm",
   "Lean.Elab.Term.expandDbgTrace", "Lean.Meta.Sym.expandReportDbgIssueMacro", "Lean.Parser.Tactic.dbgTrace",
   "Lean.Parser.Term.dbgTrace", "Lean.Parser.Term.dbgTrace.formatter", "Lean.Parser.Term.dbgTrace.parenthesizer",
   "Lean.Parser.Term.doDbgTrace", "Lean.Parser.Term.doDbgTrace.formatter", "Lean.Parser.Term.doDbgTrace.parenthesizer",
   "Lean.Parser.Term.notFollowedByRedefinedTermToken", "Lean.Parser.Term.notFollowedByRedefinedTermToken.formatter",
   "Lean.Parser.Term.notFollowedByRedefinedTermToken.parenthesizer",
   "Lean.termM!_", "Lean.termThrowError__", "Std.termF!_", "termPrintln!__", "termS!_",
   "Lean.Meta.Grind.«_aux_Lean_Meta_Tactic_Grind_Types___macroRules_Lean_Meta_Grind_doElemTrace_goal[_]___1»",
   "Lean._aux_Lean_Exception___macroRules_Lean_termThrowErrorAt_____1", "Lean._aux_Lean_Exception___macroRules_Lean_termThrowError___1",
   "Lean.«_aux_Init_MacroTrace___macroRules_Lean_termMacro.trace[_]__1»", "_aux_Init_System_IO___macroRules_termPrintln!___1",
   "_private.Lean.Elab.Tactic.Config.0.Lean.Elab.Tactic.mkConfigElaborator",
   "_private.Lean.Meta.Sym.SymM.0.Lean.Meta.Sym.expandReportIssueMacro", "_private.Lean.Util.Trace.0.Lean.expandTraceMacro"]

open Lean in
/-- 構文木の中の、種類が `kind` の節の数 -/
partial def countKind (kind : SyntaxNodeKind) : Syntax → Nat
  | .node _ k args => (if k == kind then 1 else 0) + (args.map (countKind kind)).foldl (· + ·) 0
  | _ => 0

open Lean in
/--
`interpMarkers` の単語の直後に文字列を書いた命令を、項、`do`、作戦の中と、予約語を無視して名前を読む場所に置いて、Leanの構文解析で読む。
返すのは、直後の文字列を、普通の文字列として読んだ場所とその文面、埋め込みのある文字列として読んだ場所（命令として読めない場所は、どちらにも入らない）。
-/
def markerReads (env : Environment) : List (String × String) × List String :=
  let places : List (String × (String → String)) :=
    [("項", fun m => s!"example := {m} \"\{ 1 }\""),
     ("続きのある項", fun m => s!"example := {m} \"\{ 1 }\"; 2"),
     ("do", fun m => s!"example : IO Unit := do\n  {m} \"\{ 1 }\"\n  pure ()"),
     ("作戦", fun m => s!"example : True := by\n  {m} \"\{ 1 }\"\n  trivial"),
     -- 予約語を無視して名前を読む場所（`expectedRawIdentUsers`）
     ("射影", fun m => s!"example := (x).{m} \"\{ 1 }\""),
     ("`.` で始まる名前", fun m => s!"example : T := .{m} \"\{ 1 }\""),
     ("`|>.`", fun m => s!"example := x |>.{m} \"\{ 1 }\""),
     ("コンストラクタ", fun m => s!"inductive T where\n  | {m} \"\{ 1 }\""),
     ("属性の取り消し", fun m => s!"attribute [-{m} \"\{ 1 }\"] x")]
  let read := interpMarkers.flatMap fun m => places.filterMap fun (place, text) =>
    match Parser.runParserCategory env `command (text m) with
    | .ok stx => some (s!"{m}（{place}）", text m, countKind strLitKind stx != 0, countKind interpolatedStrKind stx != 0)
    | .error _ => none
  ((read.filter (·.2.2.1)).map (fun r => (r.1, r.2.1)), (read.filter (·.2.2.2)).map (·.1))

/-- 直後の文字列を、Leanが普通の文字列として読む場所（作戦の `dbg_trace` と、`.` の直後の名前） -/
def expectedPlainReads : List String :=
  interpMarkers.flatMap fun m =>
    (if m == "dbg_trace" then [s!"{m}（作戦）"] else []) ++ ["射影", "`.` で始まる名前", "`|>.`"].map fun place => s!"{m}（{place}）"

open Lean in
/-- `targets` の定数を使う定義と、`literals` の文字列を持つ定義の名前（このライブラリの定義は、`private` なものも除く。Leanの `private` な定義は数える） -/
def usersOf (targets : List Name) (literals : List String) : CoreM (List String) := do
  let env ← getEnv
  let mut users : List String := []
  for (name, info) in env.constants.toList do
    if info matches .thmInfo _ then continue
    let some value := info.value? | continue
    let owner := ownerName name
    if (`CmVerify).isPrefixOf (privateToUserName owner) || users.contains (toString owner) then continue
    let hit (e : Expr) : Bool := match e with
      | .lit (.strVal text) => literals.contains text
      | _ => false
    if targets.any (value.getUsedConstants.contains ·) || (value.find? hit).isSome then
      users := toString owner :: users
  return users.mergeSort (· < ·)

/--
予約語を無視して名前を読む構文解析器（`rawIdent`）を使う定義。

- `.` の直後の名前: `Lean.Parser.Term.proj`、`dotIdent`、`pipeProj`（`scan` は、その後ろに文字列があれば、読み分けられない書き方として扱う）
- 直後に文字列を書けない場所: `Lean.Parser.Command.ctor`（コンストラクタの名前）、`eraseAttr`（`attribute [-名前]`）
- docコメントの中身をコードとして読む処理: 名前に `Lean.Doc` を含むもの（`doc.verso` を禁止している）
- 残りは、構文解析器そのものと、字句解析（`tokenFnAux`、`nameLitAux`）、構文解析器の別名の登録（`initFn`）
-/
def expectedRawIdentUsers : List String :=
  ["Lean.Doc.Parser.nameAndArgsFn", "Lean.Doc.Parser.valFn", "Lean.Doc.suggestOption", "Lean.Doc.syntaxCat",
   "Lean.Parser.Command.ctor", "Lean.Parser.Command.eraseAttr", "Lean.Parser.Term.dotIdent", "Lean.Parser.Term.pipeProj",
   "Lean.Parser.Term.proj", "Lean.Parser.rawIdent", "Lean.Parser.rawIdentFn", "Lean.Parser.rawIdentNoAntiquot",
   "_private.Lean.DocString.Parser.0.Lean.Doc.Parser.argFn.flagName",
   "_private.Lean.DocString.Parser.0.Lean.Doc.Parser.argFn.potentiallyNamed",
   "_private.Lean.DocString.Parser.0.Lean.Doc.Parser.argFn.withParens",
   "_private.Lean.Elab.DocString.Builtin.0.Lean.Doc.getConvTactic", "_private.Lean.Parser.0.Lean.Parser.initFn",
   "_private.Lean.Parser.Basic.0.Lean.Parser.nameLitAux", "_private.Lean.Parser.Basic.0.Lean.Parser.tokenFnAux"]

/--
構文解析の途中で設定（`set_option`）を読む定義と、docコメントをコードとして読み直す命令。

- docコメントの中身の読み方を変えるもの: `Lean.Doc.Parser` で始まるもの（`doc.verso`、`doc.verso.module`）と、`Lean.Elab.Command.elabDocsToVerso`（`docs_to_verso`）。どちらも、`forbiddenParts` で禁止している
- `open … in` と `set_option … in` の後ろを、名前空間を開き、設定を足して読む処理: `withNamespaces`、`withSetOptionValueFnCore.insertOption`（字句の表は、全ての名前空間を開いた表でも確かめている）
- 残りは、構文の引用の中の読み方（引用は、検査の命令を定義するファイルの外に書けない）
-/
def expectedOptionReaders : List String :=
  ["Lean.Doc.Parser.ifVersoFn", "Lean.Doc.Parser.ifVersoModuleDocsFn", "Lean.Doc.Parser.withoutVersoSyntax",
   "Lean.Elab.Command.elabDocsToVerso", "Lean.Parser.ParserContext.resolveParserName", "Lean.Parser.evalInsideQuot",
   "Lean.Parser.evalInsideQuot.formatter", "Lean.Parser.evalInsideQuot.parenthesizer", "Lean.Parser.evalParserConst",
   "Lean.Parser.parserOfStackFn", "_private.Lean.Parser.Extension.0.Lean.Parser.withNamespaces",
   "_private.Lean.Parser.Extension.0.Lean.Parser.withSetOptionValueFnCore.insertOption"]

/--
生の文面を読む関数を使うモジュール。
字句の規則そのもの（`Lean.Parser.Basic`、`Types`、`StrInterpolation`）と、文書の注釈の中身（`Lean.Parser.Term`、`Command`、`DocString`）は、`scan` の読み方と合う。
`Lean.Data.Html.Syntax`（`html%{…}`）は、`forbiddenEverywhere` で禁止している。
-/
def expectedRawModules : List String :=
  ["Lean.Parser.Basic", "Lean.Parser.Types", "Lean.Parser.StrInterpolation", "Lean.Parser.Term", "Lean.Parser.Command",
   "Lean.DocString.Add", "Lean.DocString.Parser", "Lean.DocString.Syntax", "Lean.Elab.DocString.Builtin.Parsing",
   "Lean.Data.Html.Syntax"]

open Lean in
/-- 名前空間を全て開いたときの、命令の構文（名前空間を開くと使えるようになる命令も入る。単語と種類の確認は、どれもここから読む） -/
def openedCommands : CoreM (Option Parser.ParserCategory) := do
  let env ← getEnv
  let mut opened := env
  for ns in env.getNamespaces.toList do
    opened := Parser.parserExtension.activateScoped opened ns
  return (Parser.parserExtension.getState opened).categories.find? `command

/-- 検査の命令（このライブラリが定義する。この確認が読み込む環境には無いので、Leanの構文の表に出てこない） -/
def gateCommandWords : List String :=
  ["witness", "restate_all", "#axiom_check", "#witness_check", "#stmt_check", "#expect_axiom_problems",
   "#expect_witness_problems", "#expect_witness_error", "#expect_strays", "#expect_stmt_problems"]

/-- 命令の名前のうち、命令の初めに置けないもの（文書の注釈や修飾の後ろにしか書けない） -/
def nonLeadingCommandWords : List String := ["add_decl_doc", "aux_def"]

#guard (gateCommandWords ++ nonLeadingCommandWords).all commandWords.contains

open Lean in
/--
命令の初めに置ける単語と `commandWords` の食い違い（名前空間を開くと使えるようになる命令も入れる）。
初めに置ける単語のうち `commandWords` に無いものと、`commandWords` のうち初めに置けないもの（検査の命令と `nonLeadingCommandWords` は除く）を返す。

次の記号は、単語として調べないので、除く。

- 文書の注釈を始める印（`/` に `--` か `-!` を続けたもの）: 注釈として除いてから調べる
- `@[`: 命題の中に書けない（`statementProblems`）
- `$`: 構文の引用の中にしか書けない（引用は、検査の命令を定義するファイルの外に書けない）
- `?`: `binder_predicate` の前にしか書けない
-/
def missingCommandWords : CoreM (List String) := do
  let some category ← openedCommands
    | return ["命令の構文の表が無い"]
  unless category.tables.leadingParsers.isEmpty do
    return ["初めの単語が決まっていない命令がある"]
  let keys := category.tables.leadingTable.foldl (init := []) fun acc key _ => key.toString (escape := false) :: acc
  let words := keys.map fun k => if k.endsWith "%" then (k.dropEnd 1).toString else k
  let missing := words.filter fun w => !(commandWords.contains w || ["/--", "/-!", "@[", "$", "?"].contains w)
  let stale := commandWords.filter fun w =>
    !(words.contains w || gateCommandWords.contains w || nonLeadingCommandWords.contains w)
  return (missing.mergeSort (· < ·)).map (s!"{·}（`commandWords` に無い）")
    ++ stale.map (s!"{·}（`commandWords` にあるが、初めに置けない）")

/--
命令の構文に出てくる、予約語になる単語のうち、命令の名前にならないもの（宣言の中の `where`、`extends`、`termination_by`、名前空間を開くときの `hiding` など）。
命令の構文に、`commandWords` にもここにも無い単語が増えたら、命令の名前なら `commandWords` に足す（書ける命令は、`allowedCommands` が決める）。
-/
def innerCommandWords : List String :=
  ["_", "by", "cbv_eval", "coinductive_fixpoint", "decreasing_by", "extends", "finally", "for", "hiding", "in",
   "inductive_fixpoint", "monotonicity_by", "partial_fixpoint", "renaming", "termination_by", "termination_by?",
   "unicode(", "where", "with"]

open Lean in
/--
命令の構文に出てくる単語のうち、予約語になるものの全て（初めに置けない単語も入れる。名前空間を開くと使えるようになる命令も入れる）。
`missingCommandWords` は、初めに置ける単語だけを見るので、文書の注釈や修飾の後ろにしか書けない命令の名前は、ここで見つける。
単語は、英字、`_`、`#` で始まるものだけを数える（項や作戦の構文の中の単語は、入らない）。
予約語にならない単語（`#print axioms` の `axioms`、`def` の `requires` など）は、構文の表に出てこないので、集まらない。
そういう単語や、既にある単語だけを名前にする命令が増えたことは、命令の種類の一覧（`expectedCommandKinds`）で見つける。
初めに書く構文の単語と、命令の後ろに続く構文（`in`）の単語を、分けて返す。
-/
def commandSyntaxWords : CoreM (List String × List String) := do
  let some category ← openedCommands
    | return ([], [])
  let tables := category.tables
  let wordLike (token : String) : Bool := token.toList.head?.any fun c => c.isAlpha || c == '_' || c == '#'
  let wordsOf (parsers : List Parser.Parser) : List String :=
    let tokens := (parsers.foldl (init := []) fun acc parser => parser.info.collectTokens acc).map Str.trim
    let words := (tokens.filter wordLike).map fun t => if t.endsWith "%" then (t.dropEnd 1).toString else t
    words.eraseDups.mergeSort (· < ·)
  let leading := tables.leadingTable.foldl (init := tables.leadingParsers.map (·.1)) fun acc _ found => found.map (·.1) ++ acc
  let trailing := tables.trailingTable.foldl (init := tables.trailingParsers.map (·.1)) fun acc _ found => found.map (·.1) ++ acc
  return (wordsOf leading, wordsOf trailing)

/--
命令の種類（名前空間を全て開いたときの、命令の構文の名前）。名前の前の部分ごとに並べる。
命令が増えるか減るかすると、ビルドが失敗する。
増えた命令は、`allowedCommands` に無い予約語を必ず書くことを確かめてから、ここに足す（単語の確認は、既にある単語や、予約語にならない単語だけを名前にする命令を、見つけられない）。
書ける単語だけで書けるなら、書いた項を処理として動かさないこと、検査を止めないことを確かめる（そうでなければ、`violations` に規則を足す）。
既にある命令の中に、既にある単語や、予約語にならない単語だけでできた書き方が増えても、この一覧は変わらない。
-/
def expectedCommandKinds : List (String × List String) :=
  [("", ["commandDeclare_bitwise_int_theorems__", "commandDeclare_bitwise_uint_theorems__",
     "commandDeclare_decidable_int_quantifiers__", "commandDeclare_decidable_uint_quantifiers__",
     "commandDeclare_int_theorems__", "commandDeclare_uint_theorems__"]),
   ("Lean", ["commandDeclare_sint_simprocs_", "commandDeclare_uint_simprocs_", "guardMsgsCmd", "guardPanicCmd",
     "infoTreesCmd", "reduceCmd", "runCmd", "runElab", "runMeta", "setLibrarySuggestionsCmd", "testExternCmd",
     "«command__Unif_hint____Where_|_-⊢__»"]),
   ("Lean.Elab.Command", ["aux_def", "reprove"]),
   ("Lean.Elab.ConfigEval", ["declareCommandConfig", "declareCoreConfigElab", "declareTacticConfig",
     "declareTermConfigElab", "defEvalConfigItemCmd", "deriveEvalExprUsingMeta", "ensureEvalExprInstance",
     "ensureEvalTermExprInstances", "ensureEvalTermInstance"]),
   ("Lean.Elab.Html", ["htmlCmd"]),
   ("Lean.Elab.Tactic", ["commandConfigElab", "configElab"]),
   ("Lean.Elab.Term.Quotation", ["commandElab_stx_quot_"]),
   ("Lean.Grind", ["grindLintCheck", "grindLintInspect", "grindLintMute", "grindLintSkip"]),
   ("Lean.Linter", ["«command_Register_linter_set_:=_»"]),
   ("Lean.Meta.Sym.DSimp", ["commandDeclare_eval_bin__", "commandDeclare_eval_bin_bitwise__",
     "commandDeclare_eval_bin_bool_pred__"]),
   ("Lean.Meta.Sym.Simp", ["commandDeclare_eval_bin__", "commandDeclare_eval_bin_bitwise__",
     "commandDeclare_eval_bin_bool_pred__"]),
   ("Lean.Option", ["registerBuiltinOption", "registerOption"]),
   ("Lean.Parser", ["cbvSimprocPattern", "cbvSimprocPatternBuiltin", "checkSimp", "checkSimpFailure", "checkTactic",
     "checkTacticFailure", "commandSeal__", "commandUnseal__", "discrTreeKeyCmd", "discrTreeSimpKeyCmd",
     "resetGrindAttrs", "simprocPattern", "simprocPatternBuiltin", "timeCmd",
     "«command_Builtin_cbv_simproc_decl_(_):=_»", "«command_Builtin_dsimproc_decl_(_):=_»",
     "«command_Builtin_grind_propagator____:=_»", "«command_Builtin_simproc_decl_(_):=_»",
     "«command_Cbv_simproc_decl_(_):=_»", "«command_Dsimproc_decl_(_):=_»", "«command_Grind_propagator___(_):=_»",
     "«command_Simproc_decl_(_):=_»", "«command__Builtin_cbv_simproc____(_):=_»",
     "«command__Builtin_dsimproc__[_]_(_):=_»", "«command__Builtin_simproc__[_]_(_):=_»",
     "«command__Cbv_simproc____(_):=_»", "«command__Dsimproc__[_]_(_):=_»", "«command__Simproc__[_]_(_):=_»"]),
   ("Lean.Parser.Command", ["addDocString", "assertNotExists", "assertNotImported", "attribute", "binderPredicate",
     "check", "checkAssertions", "check_failure", "classAbbrev", "declaration", "deprecatedSyntax", "deprecated_module",
     "deriving", "docs_to_verso", "dumpAsyncEnvState", "elab", "elab_rules", "end", "eval", "evalBang", "exit",
     "export", "genInjectiveTheorems", "grindAnnotated", "grindPattern", "guardCmd", "guardExprCmd", "import",
     "importPath", "in", "include", "initGrindNorm", "init_quot", "initialize", "macro", "macro_rules", "mixfix",
     "moduleDoc", "mutual", "namespace", "notation", "omit", "open", "print", "printAxioms", "printEqns", "printSig",
     "printTacTags", "recallCmd", "recallQuestionCmd", "recommended_spelling", "registerErrorExplanationStx",
     "registerGrindAttr", "registerLabelAttr", "registerSimpAttr", "registerSymDSimp", "registerSymSimp",
     "registerSymSimpAttr", "registerTryTactic", "register_tactic_tag", "section", "set_option",
     "showDeprecatedModules", "syntax", "syntaxAbbrev", "syntaxCat", "synth", "tactic_extension", "universe",
     "unlock_limits", "variable", "version", "where", "withExporting", "withWeakNamespace"]),
   ("Lean.Parser.Command.InternalSyntax", ["end_local_scope", "without_check_deprecated"]),
   ("Lean.Parser.Tactic", ["declareSimpLikeTactic", "normCastAddElim"]),
   ("Lean.PostprocessTraces", ["postprocessStoredTracesCmd", "postprocessTracesCmd", "storeTracesAsCmd"]),
   ("Lean.Server.Test.Cancel", ["commandWait_for_cancel_once_command_"]),
   ("Lean.Widget", ["showPanelWidgetsCmd", "widgetCmd"])]

open Lean in
/-- 命令の種類のうち、`expectedCommandKinds` に無いものと、`expectedCommandKinds` にあるのに無くなったもの -/
def commandKindChanges : CoreM (List String × List String) := do
  let some category ← openedCommands
    | return ([], [])
  let kinds := (category.kinds.toList.map fun (kind, _) => toString kind).mergeSort (· < ·)
  let expected := expectedCommandKinds.flatMap fun (front, names) =>
    names.map fun name => if front.isEmpty then name else s!"{front}.{name}"
  return (kinds.filter (!expected.contains ·), expected.filter (!kinds.contains ·))

-- 取り込めるモジュールの名前の初めのうち、Leanの基本のライブラリのもの（`unloadedModules` が、この3つを数える）
#guard allowedImportRoots == ["Init", "Std", "Lean", "CmVerify", "Challenge", "Solution"]

open Lean in
/--
取り込めるLeanのモジュール（名前の初めが `Init`、`Std`、`Lean` のもの）のうち、この確認の環境に読み込まれていないもの。
単語と構文の一覧は、読み込んだモジュールだけを見るので、ここが空でなくなったら、このファイルの初めに取り込みを足す。
モジュールは、動いているLeanのライブラリの場所にある `.olean` で数える。
-/
def unloadedModules : CoreM (List String) := do
  let loaded := (← getEnv).header.moduleNames.foldl (init := (∅ : Std.HashSet String)) fun acc name => acc.insert (toString name)
  let lib ← getLibDir (← getBuildDir)
  let mut found : List String := []
  for root in ["Init", "Std", "Lean"] do
    if ← (lib / s!"{root}.olean").pathExists then
      found := root :: found
    for file in ← (lib / root).walkDir do
      if file.extension == some "olean" then
        found := ".".intercalate ((file.withExtension "").components.drop lib.components.length) :: found
  if found.length < 1000 then
    return [s!"Leanのライブラリのモジュールを数えられない（{lib} に {found.length} 個）"]
  return (found.filter fun name => !loaded.contains name).mergeSort (· < ·)

open Lean in
/-- 型の結果が、構文解析器（`Parser`、`TrailingParser`）か -/
def isParserType : Expr → Bool
  | .forallE _ _ body _ => isParserType body
  | .mdata _ e => isParserType e
  | .const n _ => n == ``Lean.Parser.Parser || n == ``Lean.Parser.TrailingParser
  | _ => false

open Lean in
/--
文字を1つずつ読む関数（`lowLevel`）を、構文解析器でない定義だけを通って使う、構文解析器の名前。
`partial def` の中身は、名前の終わりに `_unsafe_rec` の付いた定義にあるので、そこから元の名前へもたどる。
実装を差し替えた定義（`implemented_by`）は、実装から元の定義へもたどる。
`lowLevel` の関数を使わずに、読む位置を直接書き換える構文解析器は、見つけない（Leanの `Lean.Parser` には、今は無い）。
-/
def charReaders : CoreM (List String) := do
  let env ← getEnv
  let mut users : Std.HashMap Name (Array Name) := {}
  for (name, info) in env.constants.toList do
    if info matches .thmInfo _ then continue
    let some value := info.value? | continue
    if (`CmVerify).isPrefixOf name then continue
    for used in value.getUsedConstants do
      users := users.insert used ((users.getD used #[]).push name)
  for (name, _) in env.constants.toList do
    if let some impl := Compiler.getImplementedBy? env name then
      users := users.insert impl ((users.getD impl #[]).push name)
  let isParser (n : Name) : Bool := (env.find? n).any fun info => isParserType info.type
  let mut seen : Std.HashSet Name := {}
  let mut todo : List Name := lowLevel
  let mut found : List String := []
  repeat
    let cur :: rest := todo | break
    todo := rest
    if seen.contains cur then continue
    seen := seen.insert cur
    let inner := if ownerName cur == cur then #[] else #[ownerName cur]
    for user in users.getD cur #[] ++ inner do
      if isParser user then
        unless found.contains (toString user) do found := toString user :: found
      else unless seen.contains user do todo := user :: todo
  return found.mergeSort (· < ·)

/--
文字を1つずつ読む関数を使う構文解析器（`charReaders`）。

- 字句解析で読んだ単語を確かめるもの: `identNoAntiquot`、`symbolNoAntiquot`、`strLitNoAntiquot` など、`NoAntiquot` で終わるものの多くと、`identEq`、`errorAtSavedPos`
- 予約語を無視して名前を読むもの: `rawIdentNoAntiquot`（使う場所は、`expectedRawIdentUsers`）
- 文字列の埋め込みを読むもの: `interpolatedStrNoAntiquot`（使う構文は、`expectedInterp`）
- `.` の直後の数と、`#` の直後の16進の数: `fieldIdx`、`hexnumNoAntiquot`（数や `#` の直後の単語は、`scan` が読み分けられないとして扱う）
- バッククォートを2つ重ねた名前: `rawCh`、`Lean.Parser.Term.doubleQuotedName`
- 注釈: `Lean.Parser.Command.commentBody`、`docCommentOpen`、`versoCommentBody` と、構文エラーの後を読み飛ばす `skipUntil`
- 禁止した構文の中身: `Lean.Html` で始まるもの（`html%`）
- 構文の引用で名前を付けたときにだけ使えるもの: `Lean.Doc` で始まるもの（引用は、検査の命令を定義するファイルの外に書けない）
-/
def expectedCharReaders : List String :=
  ["Lean.Doc.Parser.Block.blockquote", "Lean.Doc.Parser.Block.directive", "Lean.Doc.Parser.Block.dl",
   "Lean.Doc.Parser.Block.footnote_ref", "Lean.Doc.Parser.Block.header", "Lean.Doc.Parser.Block.ol", "Lean.Doc.Parser.Block.para",
   "Lean.Doc.Parser.Block.ul", "Lean.Doc.Parser.DescItem.item", "Lean.Doc.Parser.Inline.bold", "Lean.Doc.Parser.Inline.emph",
   "Lean.Doc.Parser.Inline.link", "Lean.Doc.Parser.Inline.role", "Lean.Doc.Parser.ListItem.item", "Lean.Doc.Parser.block",
   "Lean.Doc.Parser.inline", "Lean.Html.Syntax.comment", "Lean.Html.Syntax.rawSymbol", "Lean.Html.Syntax.text",
   "Lean.Parser.Command.commentBody", "Lean.Parser.Command.docCommentOpen", "Lean.Parser.Command.versoCommentBody",
   "Lean.Parser.Term.doubleQuotedName", "Lean.Parser.charLitNoAntiquot", "Lean.Parser.errorAtSavedPos", "Lean.Parser.fieldIdx",
   "Lean.Parser.hexnumNoAntiquot", "Lean.Parser.identEq", "Lean.Parser.identNoAntiquot", "Lean.Parser.interpolatedStrNoAntiquot",
   "Lean.Parser.nameLitNoAntiquot", "Lean.Parser.nonReservedSymbolNoAntiquot", "Lean.Parser.numLitNoAntiquot", "Lean.Parser.rawCh",
   "Lean.Parser.rawIdentNoAntiquot", "Lean.Parser.scientificLitNoAntiquot", "Lean.Parser.strLitNoAntiquot",
   "Lean.Parser.symbolNoAntiquot", "Lean.Parser.unicodeSymbolNoAntiquot",
   "_private.Lean.Data.Html.Syntax.0.Lean.Html.Syntax.parseFirstMany", "_private.Lean.DocString.Syntax.0.Lean.Doc.Parser.atomOf",
   "_private.Lean.DocString.Syntax.0.Lean.Doc.Parser.bulletAtom", "_private.Lean.DocString.Syntax.0.Lean.Doc.Parser.charRun",
   "_private.Lean.DocString.Syntax.0.Lean.Doc.Parser.descItemMarker",
   "_private.Lean.DocString.Syntax.0.Lean.Doc.Parser.inlineCode", "_private.Lean.DocString.Syntax.0.Lean.Doc.Parser.numberAtom",
   "_private.Lean.Parser.Command.0.Lean.Parser.Command.skipUntil"]

-- Leanの版を上げてここが失敗したら、足された単語や構文を `scan` と禁止する単語へ反映してから、一覧を直す
#eval show Lean.CoreM Unit from do
  let (interp, mods, users) ← rawSyntax
  let missing ← missingCommandWords
  let unloaded ← unloadedModules
  let (leadingWords, trailingWords) ← commandSyntaxWords
  let vocabulary := (leadingWords ++ trailingWords).eraseDups
  let unknownWords := vocabulary.filter fun w => !(commandWords.contains w || innerCommandWords.contains w)
  let staleWords := innerCommandWords.filter (!vocabulary.contains ·)
  let lostWords := commandWords.filter fun w => !(vocabulary.contains w || gateCommandWords.contains w)
  let (addedKinds, removedKinds) ← commandKindChanges
  -- `scan` は、`interpMarkers` の単語の直後の文字列を、いつも埋め込みのある文字列として読む
  let (plainReads, interpReads) := markerReads (← Lean.getEnv)
  -- Leanが普通の文字列として読む場所は、検査の命令を定義するファイルでも、違反にしていなければならない
  let unguarded := (plainReads.filter fun (_, text) => (violations "CmVerify/Witness.lean" text).isEmpty).map (·.1)
  let rawIdents ← usersOf [``Lean.Parser.rawIdent, ``Lean.Parser.rawIdentNoAntiquot, ``Lean.Parser.rawIdentFn, ``Lean.Parser.identFnAux]
    ["rawIdent", "rawIdentNoAntiquot"]
  let optionReaders ← usersOf [``Lean.Parser.ParserModuleContext.options, ``Lean.makeDocStringVerso] []
  let readers ← charReaders
  -- `]'` などは、名前空間を開かなくても単語である（`primeStep` は、その直後の `'` を、いつも単語の一部として読む）
  let plain := (Lean.Parser.getTokenTable (← Lean.getEnv)).values.toList
  let closedOnly := (primeGlue.filter fun c => !primeUnsure [c]).map (s!"{·}'") |>.filter (!plain.contains ·)
  let problems := tokenProblems (← allTokens)
    ++ (if closedOnly.isEmpty then [] else [s!"名前空間を開かないと単語にならない: {closedOnly}"])
    ++ (if missing.isEmpty then [] else [s!"命令の初めに置ける単語と、`commandWords` が食い違う: {missing}"])
    ++ (if unloaded.isEmpty then [] else [s!"取り込めるのに、この確認が読み込んでいないモジュールがある: {unloaded}"])
    ++ (if unknownWords.isEmpty then [] else [s!"命令の構文に出てくる単語が、`commandWords` にも `innerCommandWords` にも無い: {unknownWords}"])
    ++ (if staleWords.isEmpty then [] else [s!"`innerCommandWords` の単語が、命令の構文に出てこない: {staleWords}"])
    ++ (if lostWords.isEmpty then [] else [s!"`commandWords` の単語が、命令の構文に出てこない: {lostWords}"])
    ++ (if trailingWords == ["in"] then [] else [s!"命令の後ろに続く構文の単語が、`in` だけでない: {trailingWords}"])
    ++ (if addedKinds.isEmpty then [] else [s!"命令の種類が増えた（`expectedCommandKinds` に無い）: {addedKinds}"])
    ++ (if removedKinds.isEmpty then [] else [s!"`expectedCommandKinds` の命令の種類が、無くなった: {removedKinds}"])
    ++ (if interp == expectedInterp.mergeSort (· < ·) then [] else [s!"文字列の埋め込みを読む構文が、一覧と違う: {interp}"])
    ++ (if mods == expectedRawModules.mergeSort (· < ·) then [] else [s!"生の文面を読む関数を使うモジュールが、一覧と違う: {mods}"])
    ++ (if users == expectedMarkerUsers.mergeSort (· < ·) then [] else [s!"文字列の埋め込みを読む単語を使う定義が、一覧と違う: {users}"])
    ++ (if unguarded.isEmpty then [] else [s!"直後の文字列を、普通の文字列として読む場所があるのに、違反にしていない: {unguarded}"])
    ++ (if plainReads.map (·.1) == expectedPlainReads then [] else [s!"直後の文字列を、普通の文字列として読む場所が、一覧と違う: {plainReads.map (·.1)}"])
    ++ (if rawIdents == expectedRawIdentUsers.mergeSort (· < ·) then [] else [s!"予約語を無視して名前を読む定義が、一覧と違う: {rawIdents}"])
    ++ (if optionReaders == expectedOptionReaders.mergeSort (· < ·) then [] else [s!"構文解析の途中で設定を読む定義が、一覧と違う: {optionReaders}"])
    ++ (if readers == expectedCharReaders.mergeSort (· < ·) then [] else [s!"文字を1つずつ読む関数を使う構文解析器が、一覧と違う: {readers}"])
    -- 6つの単語を、項（`dbg_trace` は、続きのある項）と `do` の中で読めていること（構文解析が動いていないと、上の確認が空回りする）
    ++ (if interpReads.length == 12 then [] else [s!"文字列の埋め込みを読む場所の数が、12 でない: {interpReads}"])
  unless problems.isEmpty do
    Lean.logError s!"文面の読み分け（`Meta.lean` の `scan`）の前提が、Leanの字句の表や構文と合わない: {problems}"

end CmVerify.Meta.Test
