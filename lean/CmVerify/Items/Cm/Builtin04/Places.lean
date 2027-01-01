import CmVerify.Items.Cm.Builtin04.Exprs

/-!
# CM-BUILTIN-04 の、補間が働く場所

「補間はすべての文字列リテラルで働きます」という規則を、リテラルを書ける場所と、プレースホルダの先頭の文字の組で確かめる。

- `place_`: 識別子、括弧、単項の演算子などで始まるプレースホルダと、エスケープだけのリテラルを、1つの場所に並べる
- `digit_`、`bracket_`、`quote_`: 数字、`[`、引用符で始まるプレースホルダだけのリテラル（`println` の引数では、`place_println` で確かめる）
-/

namespace CmVerify.Items.Cm.Builtin04

open CmVerify.Gen
open CmVerify.Spec

/-- リテラルを書く場所 -/
structure Place where
  tag : String
  decls : List String := []
  /-- リテラル（引用符を含む）と番号から、文字列の変数 `r番号` を作る文 -/
  make : String → Nat → List String
  /-- リテラルの値から、変数の値 -/
  value : String → String := id
  /-- リテラルの場所が関数の中なら、その関数の宣言（リテラルと番号から作る） -/
  own : String → Nat → List String := fun _ _ => []
  deriving Inhabited

def places : List Place := [
  { tag := "init", make := fun l i => [s!"string r{i} = {l};"] },
  { tag := "assign", make := fun l i => [s!"string r{i} = \"-\";", s!"r{i} = {l};"] },
  { tag := "argument", decls := ["string id(string v) { return v; }"], make := fun l i => [s!"string r{i} = id({l});"] },
  { tag := "return", make := fun _ i => [s!"string r{i} = made{i}(n, ok, p);"], own := fun l i => [s!"string made{i}(int n, bool ok, int* p) \{ return {l}; }"] },
  { tag := "left", make := fun l i => [s!"string r{i} = {l} + \"!\";"], value := (· ++ "!") },
  { tag := "right", make := fun l i => [s!"string r{i} = \"!\" + {l};"], value := ("!" ++ ·) },
  { tag := "middle", make := fun l i => [s!"string r{i} = \"<\" + {l} + \">\";"], value := fun v => "<" ++ v ++ ">" },
  { tag := "field", decls := ["struct Note { int k; string v; }"], make := fun l i => [s!"Note note{i} = Note\{k: 1, v: {l}};", s!"string r{i} = note{i}.v;"] },
  { tag := "field_assign", decls := ["struct Note { int k; string v; }"], make := fun l i => [s!"Note note{i};", s!"note{i}.v = {l};", s!"string r{i} = note{i}.v;"] },
  { tag := "element", make := fun l i => [s!"string[2] row{i} = [\"-\", {l}];", s!"string r{i} = row{i}[1];"] },
  { tag := "element_slice", make := fun l i => [s!"string[] row{i} = [{l}, \"-\"];", s!"string r{i} = row{i}[0];"] },
  { tag := "push", make := fun l i => [s!"string[] row{i} = [\"-\"];", s!"row{i}.push({l});", s!"string r{i} = row{i}[1];"] },
  { tag := "ternary", make := fun l i => [s!"string r{i} = ok ? {l} : \"-\";"] },
  { tag := "ternary_second", make := fun l i => [s!"string r{i} = !ok ? \"-\" : {l};"] },
  { tag := "const", make := fun l i => [s!"const string r{i} = {l};"] },
  { tag := "receiver", make := fun l i => [s!"string r{i} = {l}.repeat(2);"], value := fun v => v ++ v },
  { tag := "method", make := fun l i => [s!"string base{i} = \"a-b\";", s!"string r{i} = base{i}.replace(\"-\", {l});"], value := fun v => "a" ++ v ++ "b" },
  { tag := "generic", decls := ["<T> T pass(T v) { return v; }"], make := fun l i => [s!"string r{i} = pass<string>({l});"] },
  { tag := "lambda", make := fun l i => [s!"auto call{i} = (int k) => {l};", s!"string r{i} = call{i}(1);"] },
  { tag := "return_nested", make := fun _ i => [s!"string r{i} = made{i}(n, ok, p);"], own := fun l i => [s!"string made{i}(int n, bool ok, int* p) \{\n    for (int k = 0; k < 3; k++) \{\n        if (k == 1) \{\n            return {l};\n        }\n    }\n    return \"-\";\n}"] },
  { tag := "match_arm", make := fun l i => [s!"Option<int> some{i} = Option::Some(1);", s!"string r{i} = \"-\";", s!"match (some{i}) \{", s!"    Option::Some(k{i}) => \{ r{i} = {l}; }", "    Option::None => { }", "}"] },
  { tag := "payload", make := fun l i => [s!"Option<string> some{i} = Option::Some({l});", s!"string r{i} = some{i}.unwrap_or(\"-\");"] },
  { tag := "compare", make := fun l i => [s!"string twin{i} = {l};", s!"string r{i} = {l} == twin{i} ? twin{i} : \"-\";"] },
  { tag := "nested_block", make := fun l i => [s!"string r{i} = \"-\";", "if (ok) {", s!"    for (int k{i} = 0; k{i} < 2; k{i}++) \{", s!"        r{i} = {l};", "    }", "}"] } ]

/-- プレースホルダの先頭の文字の違うリテラル（中身と、値） -/
def heads : List (String × String) := [
  ("{n}", "4"), ("{(n + 1)}", "5"), ("{-n}", "-4"), ("{!ok}", "false"), ("{~n}", "-5"), ("{*p}", "4"), ("{twice(n)}", "8"), ("{n:3}", "  4"), ("${n}", "4"), ("{n}{2 * n}", "48"), ("a{n}b", "a4b"),
  ("{{{n}}}", "{4}"), ("{{x}}", "{x}"), ("\\{x\\}", "{x}"), ("\\${n}", "${n}"), ("}}{n}{{", "}4{"), ("{ok ? n : 9}", "4") ]

/-- `heads` の値は、意味論から求めたものと同じである（プレースホルダの値だけを渡す） -/
def headEnv : List (String × String) := [("n", "4"), ("(n + 1)", "5"), ("-n", "-4"), ("!ok", "false"), ("~n", "-5"), ("*p", "4"), ("twice(n)", "8"), ("n:3", "  4"), ("2 * n", "8"), ("ok ? n : 9", "4"), ("[1, 2, 3].len()", "3"), ("2 * n:3", "  8")]
#guard heads.all fun (l, v) => Interp.eval headEnv l == some v

/-- ラムダの本体に書くリテラル（ラムダの本体からの関数の呼び出しは、補間と関係なく誤るので、`CM-CALL-07` で確かめている） -/
def headsInLambda : List (String × String) := heads.filter (·.1 != "{twice(n)}")

def headScope : List String := ["int n = 4;", "bool ok = true;", "int* p = &n;"]
def headDecls : List String := [showDecl, "int twice(int v) { return v * 2; }"]

def Place.case (p : Place) (name : String) (literals : List (String × String)) : ExecCase :=
  let rows := literals.zipIdx
  written name (headDecls ++ p.decls ++ rows.flatMap fun ((l, _), i) => p.own s!"\"{l}\"" i) (headScope ++ rows.flatMap fun ((l, _), i) => p.make s!"\"{l}\"" i ++ [s!"show(r{i});"]) (rows.flatMap fun ((_, v), _) => shown (p.value v))

def Place.head (p : Place) (tag : String) (literals : List (String × String)) : ExecCase := p.case s!"{tag}_{p.tag}" literals

/-- 数字、`[`、引用符で始まるプレースホルダ（中身と、値） -/
def digitHead : String × String := ("{2 * n}", "8")
def bracketHead : String × String := ("{[1, 2, 3].len()}", "3")
def quoteHead : String × String := ("{'A'}", "A")
def digitSpecHead : String × String := ("{2 * n:3}", "  8")

/-- リテラルを、`println` と `print` の引数に並べる検査 -/
def printlnCase (name : String) (ls : List (String × String)) : ExecCase := written name headDecls (headScope ++ ls.map fun (l, _) => s!"println(\"{l}\");") (ls.map (·.2))
def printCase (name : String) (ls : List (String × String)) : ExecCase := written name headDecls (headScope ++ (ls.map fun (l, _) => s!"print(\"{l}|\");") ++ ["println(\"\");"]) [String.join (ls.map (·.2 ++ "|"))]

def placeAt (tag : String) : Place := (places.find? (·.tag == tag)).get!

/-- 数字、`[`、引用符で始まるプレースホルダだけのリテラルを、`println` の引数でない場所に書いた検査 -/
def leadCases : List ExecCase :=
  (["init", "argument", "return", "element"].map fun t => (placeAt t).head "digit" [digitHead]) ++ (["init", "field"].map fun t => (placeAt t).head "bracket" [bracketHead]) ++
  [(placeAt "init").head "quote" [quoteHead], (placeAt "init").head "digit_spec" [digitSpecHead], printCase "digit_print" [digitHead]]

def placeBatches : List Batch :=
  [{ name := "place", cases := (places.filter (·.tag != "return_nested")).map (fun p => p.head "place" (if p.tag == "lambda" then headsInLambda else heads)) ++ [printlnCase "place_println" (heads ++ [digitHead, bracketHead, quoteHead, digitSpecHead]), printCase "place_print" heads] },
   -- 関数の名前（`made番号`）が `place` と重なるので、別のプログラムにする
   { name := "place-return", cases := [(placeAt "return_nested").head "place" heads] },
   { name := "lead", cases := leadCases }]

end CmVerify.Items.Cm.Builtin04
