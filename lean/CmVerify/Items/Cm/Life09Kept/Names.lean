import CmVerify.Items.Cm.Life09Kept.Base

/-!
# 関数の名前が、文字列の扱いを変えない

利用者の関数が返す文字列は、ほかの変数も使っている文字列や、リテラルでありうる。
戻り値を入れた変数へもう一度代入しても、関数の名前によらず、もとの文字列は壊れない。

- `kept_named_<名前>_<返す文字列>`: 関数の名前と宣言の種類、返す文字列の全ての組
- `kept_named_<名前>_then_<2つ目>`: 2つ目の代入の形
- `kept_given_<名前>_<残す所>`: 渡された文字列を残す関数へ渡した後で、渡した変数へもう一度代入する
- `kept_passed_<名前>_<残す所>_<式>`: 名前の無い文字列を、渡された文字列を残す関数へ渡す
-/

namespace CmVerify.Items.Cm.Life09Kept

/-- 返す文字列（宣言、`n` を受け取る関数の本体で返す式、呼び出す前に実行する文、もとの文字列を読む式、値） -/
structure Source where
  tag : String
  decls : String → List String
  ret : String → String
  before : String → List String := fun _ => []
  origin : String → String
  value : String

def sources : List Source := [
  { tag := "literal", decls := fun _ => [], ret := fun _ => "\"literal-of-the-function\"", origin := fun _ => "\"literal-of-the-function\"", value := "literal-of-the-function" },
  { tag := "constant", decls := fun s => [s!"const string WORD_{s} = \"constant-of-the-case\";"], ret := fun s => s!"WORD_{s}", origin := fun s => s!"WORD_{s}", value := "constant-of-the-case" },
  { tag := "global", decls := fun s => [s!"string word_{s} = \"none\";"], ret := fun s => s!"word_{s}", before := fun s => [s!"word_{s} = kept_make(n);"], origin := fun s => s!"word_{s}", value := "made-by-function-7" },
  { tag := "element", decls := fun s => [s!"string[] words_{s} = [\"none\", \"none\"];"], ret := fun s => s!"words_{s}[1]", before := fun s => [s!"words_{s}[1] = kept_make(n);"], origin := fun s => s!"words_{s}[1]", value := "made-by-function-7" },
  { tag := "fresh", decls := fun _ => [], ret := fun _ => "\"made-by-function-{n}\"", origin := fun _ => "kept_make(n)", value := "made-by-function-7" } ]

/-- 呼び出す関数の書き方（宣言、呼び出しの準備、呼び出し） -/
structure Callee where
  tag : String
  /-- `s` は検査ごとの名前、`r` は返す式 -/
  decls : String → String → List String
  prep : String → List String := fun _ => []
  call : String → String

def callees : List Callee := [
  { tag := "function", decls := fun s r => [s!"string show_{s}_to_string(int n) \{ return {r}; }"], call := fun s => s!"show_{s}_to_string(n)" },
  { tag := "middle", decls := fun s r => [s!"string show_{s}_to_string_short(int n) \{ return {r}; }"], call := fun s => s!"show_{s}_to_string_short(n)" },
  { tag := "generic", decls := fun s r => [s!"<T> string show_{s}_to_string(T n) \{ return {r}; }"], call := fun s => s!"show_{s}_to_string(n)" },
  { tag := "method", decls := fun s r => [s!"struct Tool_{s}x \{ int k; }", s!"impl Tool_{s}x \{ string to_string(int n) \{ return {r}; } }"], prep := fun s => [s!"Tool_{s}x tool = Tool_{s}x\{k: 1};"], call := fun _ => "tool.to_string(n)" },
  { tag := "static", decls := fun s r => [s!"struct Tool_{s}x \{ int k; }", s!"impl Tool_{s}x \{ static string to_string(int n) \{ return {r}; } }"], call := fun s => s!"Tool_{s}x::to_string(n)" },
  { tag := "implemented", decls := fun s r => [s!"interface Show_{s}x \{ string to_string(int n); }", s!"struct Tool_{s}x \{ int k; }", s!"impl Tool_{s}x for Show_{s}x \{ string to_string(int n) \{ return {r}; } }"]
    prep := fun s => [s!"Tool_{s}x tool = Tool_{s}x\{k: 1};"], call := fun _ => "tool.to_string(n)" },
  { tag := "interface", decls := fun s r => [s!"interface Show_{s}x \{ string to_string(int n); }", s!"struct Tool_{s}x \{ int k; }", s!"impl Tool_{s}x for Show_{s}x \{ string to_string(int n) \{ return {r}; } }"]
    prep := fun s => [s!"Tool_{s}x tool = Tool_{s}x\{k: 1};", s!"Show_{s}x view = tool;"], call := fun _ => "view.to_string(n)" },
  { tag := "enum", decls := fun s r => [s!"enum Kind_{s}x \{ On, Off }", s!"impl Kind_{s}x \{ string to_string(int n) \{ return {r}; } }"], prep := fun s => [s!"Kind_{s}x kind = Kind_{s}x::Off;"], call := fun _ => "kind.to_string(n)" },
  { tag := "generic_struct", decls := fun s r => [s!"struct Tool_{s}x<T> \{ T v; }", s!"impl<T> Tool_{s}x<T> \{ string to_string(int n) \{ return {r}; } }"], prep := fun s => [s!"Tool_{s}x<int> tool = Tool_{s}x<int>\{v: 1};"], call := fun _ => "tool.to_string(n)" },
  { tag := "pointer", decls := fun s r => [s!"string show_{s}_to_string(int n) \{ return {r}; }"], prep := fun s => [s!"string*(int) show = show_{s}_to_string;"], call := fun _ => "show(n)" },
  { tag := "format", decls := fun s r => [s!"string cm_format_{s}(int n) \{ return {r}; }"], call := fun s => s!"cm_format_{s}(n)" },
  { tag := "plain", decls := fun s r => [s!"string text_of_{s}(int n) \{ return {r}; }"], call := fun s => s!"text_of_{s}(n)" },
  { tag := "camel", decls := fun s r => [s!"struct Tool_{s}x \{ int k; }", s!"impl Tool_{s}x \{ string toString(int n) \{ return {r}; } }"], prep := fun s => [s!"Tool_{s}x tool = Tool_{s}x\{k: 1};"], call := fun _ => "tool.toString(n)" },
  { tag := "starting", decls := fun s r => [s!"string to_string_{s}(int n) \{ return {r}; }"], call := fun s => s!"to_string_{s}(n)" } ]

def named (name : String) (c : Callee) (src : Source) (second : String → String → String) (value : String → String) : ExecCase :=
  let call := c.call name
  { name, decls := [fillDecl, makeDecl] ++ src.decls name ++ c.decls name (src.ret name)
    body := ["int n = 7;"] ++ src.before name ++ c.prep name ++ [s!"string got = {call};", second "got" call, "int filled = kept_fill(n);", "println(\"{got}\");", s!"string origin = {src.origin name};", "println(origin);", "println(\"{filled}\");"]
    expect := [.exact (value src.value) "代入した変数の値", .exact src.value "もとの文字列", .exact "119" "埋めた領域の数"] }

def namedCases : List ExecCase :=
  (callees.flatMap fun c => sources.map fun src => named s!"kept_named_{c.tag}_{src.tag}" c src (fun p _ => s!"{p} += \"{two}\";") (· ++ two)) ++
  ((callees.filter fun c => ["function", "method", "plain"].contains c.tag).flatMap fun c => (sources.filter fun src => ["literal", "global"].contains src.tag).flatMap fun src =>
    [ named s!"kept_named_{c.tag}_{src.tag}_then_plus" c src (fun p _ => s!"{p} = {p} + \"{two}\";") (· ++ two),
      named s!"kept_named_{c.tag}_{src.tag}_then_interp" c src (fun p _ => s!"{p} = \"<\{{p}}>\";") (fun v => s!"<{v}>"),
      named s!"kept_named_{c.tag}_{src.tag}_then_fresh" c src (fun p _ => s!"{p} = \"fresh-value-\{n}\";") (fun _ => "fresh-value-7"),
      named s!"kept_named_{c.tag}_{src.tag}_then_again" c src (fun p call => s!"{p} = {call};") id,
      named s!"kept_named_{c.tag}_{src.tag}_then_branch" c src (fun p _ => s!"if (n > 0) \{ {p} += \"{two}\"; }") (· ++ two),
      named s!"kept_named_{c.tag}_{src.tag}_then_loop" c src (fun p _ => s!"for (int i = 0; i < 2; i++) \{ {p} += \"{two}\"; }") (· ++ two ++ two),
      named s!"kept_named_{c.tag}_{src.tag}_then_literal" c src (fun p _ => s!"{p} = \"literal-after-the-call\";") (fun _ => "literal-after-the-call"),
      named s!"kept_named_{c.tag}_{src.tag}_only_read" c src (fun p _ => s!"int size = {p}.len() as int;") id ])

/-- 渡された文字列を残す関数（宣言、文字列 `p` を渡す文、残した値を読む式） -/
def keepers : List (String × (String → String → List String) × (String → String → String → List String) × (String → String)) := [
  ("global", fun s f => [s!"string seen_{s} = \"none\";", s!"void {f}(string v) \{ seen_{s} = v; }"], fun _ f p => [s!"{f}({p});"], fun s => s!"seen_{s}"),
  ("slice", fun s f => [s!"string[] rows_{s} = [];", s!"int {f}(string v) \{ rows_{s}.push(v); return rows_{s}.len() as int; }"], fun _ f p => [s!"int k = {f}({p});"], fun s => s!"rows_{s}[0]"),
  ("returned", fun _ f => [s!"string {f}(string v) \{ return v; }"], fun _ f p => [s!"string kept = {f}({p});"], fun _ => "kept"),
  ("record", fun s f => [s!"struct Rec_{s}x \{ string word; int k; }", s!"Rec_{s}x {f}(string v) \{ return Rec_{s}x\{word: v, k: 1}; }"], fun s f p => [s!"Rec_{s}x held = {f}({p});"], fun _ => "held.word") ]

def keeperNames : List (String × (String → String)) := [
  ("suffix", fun s => s!"save_{s}_to_string"), ("middle", fun s => s!"save_{s}_to_string_short"), ("format", fun s => s!"cm_format_{s}"), ("plain", fun s => s!"save_{s}") ]

def givenCases : List ExecCase :=
  (keeperNames.flatMap fun (kn, f) => keepers.map fun (tag, ds, run, read) =>
    let name := s!"kept_given_{kn}_{tag}"
    ({ name, decls := [fillDecl] ++ ds name (f name)
       body := ["int n = 7;", "string got = \"given-value-{n}\";"] ++ run name (f name) "got" ++ [s!"got = \"later-value-\{n}\";", "int filled = kept_fill(n);", s!"string seen = {read name};", "println(seen);", "println(\"{got} {filled}\");"]
       expect := [.exact "given-value-7" "残した値", .exact "later-value-7 119" "変数の値と、埋めた領域の数"] } : ExecCase)) ++
  ([("to_string", "method_to_string"), ("keep", "method_keep"), ("put_to_string", "method_put_to_string")].map fun (m, tag) =>
    let name := s!"kept_given_{tag}"
    { name, decls := [fillDecl, s!"struct Box_{name}x \{ string word; int k; }", s!"impl Box_{name}x \{ void {m}(string v) \{ self.word = v; } }"]
      body := ["int n = 7;", s!"Box_{name}x box = Box_{name}x\{word: \"none\", k: 2};", "string got = \"given-value-{n}\";", s!"box.{m}(got);", "got = \"later-value-{n}\";", "int filled = kept_fill(n);", "string seen = box.word;", "println(seen);", "println(\"{got} {filled}\");"]
      expect := [.exact "given-value-7" "残した値", .exact "later-value-7 119" "変数の値と、埋めた領域の数"] })

/-- 名前の無い文字列を受け取る関数の名前（ランタイムの関数の名前と、始まりが同じもの、途中までが同じもの、似ていないもの） -/
def passedNames : List (String × (String → String)) := [
  ("format", fun s => s!"cm_format_{s}"), ("slice_get", fun s => s!"cm_slice_get_{s}"), ("runtime", fun s => s!"cm_keep_{s}"), ("formatted", fun s => s!"cm_formatted_{s}"), ("plain", fun s => s!"keep_{s}") ]

/-- 名前の無い文字列を作る式（名前、式、値） -/
def passedTemps : List (String × String × String) := [
  ("concat", "base + \"-added-to-the-base\"", "base-of-the-text-added-to-the-base"),
  ("chain", "base + \"-\" + n + \"-\" + base", "base-of-the-text-7-base-of-the-text"),
  ("interp", "\"<{base}>-{n}-interpolated\"", "<base-of-the-text>-7-interpolated"),
  ("upper", "base.toUpperCase()", "BASE-OF-THE-TEXT"),
  ("replace", "base.replace(\"text\", \"page-of-words\")", "base-of-the-page-of-words"),
  ("call", "kept_make(n)", "made-by-function-7") ]

def passed (name f : String) (t : String × String × String) (k : String × (String → String → List String) × (String → String → String → List String) × (String → String)) : ExecCase :=
  let (_, e, v) := t
  let (_, ds, run, read) := k
  { name, decls := [fillDecl, makeDecl] ++ ds name f
    body := ["int n = 7;", "string base = \"base-of-the-text\";"] ++ run name f e ++ ["int filled = kept_fill(n);", s!"string seen = {read name};", "println(seen);", "println(\"{base} {filled}\");"]
    expect := [.exact v "残した値", .exact "base-of-the-text 119" "もとの変数の値と、埋めた領域の数"] }

def passedCases : List ExecCase :=
  passedNames.flatMap fun (kn, f) => keepers.zipIdx.flatMap fun (k, i) => (if i == 0 then passedTemps else passedTemps.take 1).map fun t =>
    let name := s!"kept_passed_{kn}_{k.1}_{t.1}"
    passed name (f name) t k

end CmVerify.Items.Cm.Life09Kept
