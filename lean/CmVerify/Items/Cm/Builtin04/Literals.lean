import CmVerify.Items.Cm.Builtin04.Exprs
import CmVerify.Items.Cm.Op12.Values

/-!
# CM-BUILTIN-04 の、エスケープとraw文字列

リテラルの中身を、ソースに書くとおりに表に並べ、期待する値は `Spec/Interp.lean` で求める。

- `escape_`: 通常のリテラルの、波括弧の重ね書き、`\` のエスケープ、式として読めないプレースホルダ
- `raw_`: raw文字列（1行のものと、インデントを取り除く複数行のもの）
- `dollar_`: 式として読めないプレースホルダを、`$` から書いたもの
- `global_`: グローバル変数、グローバルの定数、関数の中の `static` の変数の初期化子
- `value_`: 記号、改行、埋め込みのNUL、波括弧を含む値の埋め込み（波括弧を含む値の後ろのプレースホルダは、文書が制限としているので書かない）

値は、長さと、全てのバイトから計算した検査値で確かめる。
制御文字を含まない値は、`println` の引数に書いた出力も確かめる。
-/

namespace CmVerify.Items.Cm.Builtin04

open CmVerify.Gen
open CmVerify.Spec

/-- リテラルの中で使う変数 -/
def litScope : List String := ["int val = 42;", "string name = \"cm\";", "int x = 7;"]
def litDecls : List String := [Op12.showSumDecl, "int twice(int v) { return v * 2; }"]

/-- プレースホルダの中身と値（式として読めないものは、書いたとおりの文字になる） -/
def litEnv : List (String × String) := [("val", "42"), ("name", "cm"), ("x", "7"), ("val:5", "   42"), ("val:05", "00042"), ("twice(val)", "84"), ("twice(v)", "42"), ("val + 1", "43"), ("x +", "{x +}"), ("val val", "{val val}"), ("* 2 +", "{* 2 +}"), ("val +", "{val +}")]

/-- `show_sum` が出力する行 -/
def sumLine (v : String) : String := s!"len={Text.len v} blen={Text.byteLen v} sum={Op12.checksum v}"

/-- そのまま出力して確かめられる値か（制御文字を含まない） -/
def plain (v : String) : Bool := v.toList.all fun c => (c.toNat ≥ 32 && c.toNat < 127) || c.toNat ≥ 160 || c == '\n'

/-- リテラル `src`（区切りの文字を含む）の値が `v` であることを、2つの経路で確かめる検査 -/
def literalCase (name src v : String) : ExecCase :=
  written name litDecls (litScope ++ [s!"string made = {src};", "show_sum(made);"] ++ (if plain v then [s!"println({src});"] else [])) ([sumLine v] ++ (if plain v then v.splitOn "\n" else []))

/-- 通常のリテラルの中身 -/
def escapes : List (String × String) := [
  ("plain", "plain text"), ("double", "{{x}}"), ("double_empty", "{{}}"), ("double_text", "{{text {val} ...}}"), ("triple", "{{{val}}}"), ("five", "{{{{{val}}}}}"), ("double_only_close", "a}}b {val}"), ("double_only_open", "a{{b {val}"), ("crossed", "}}{val}{{"),
  ("double_then", "{{val}} {val}"), ("two_groups", "{{a}}{val}{{b}}{name}{{c}}"), ("json", "json: {{\\\"key\\\": {val}, \\\"name\\\": \\\"{name}\\\"}}"), ("css", "css {{ width: {val}px; }}"),
  ("back_brace", "\\{x\\}"), ("back_around", "\\{{val}\\}"), ("back_mixed", "\\{{{x}}\\} {val}"), ("dollar_escaped", "\\${x}"), ("dollar_only", "\\$"), ("dollar_all", "\\$\\{x\\}"), ("dollar_hole", "${val}"), ("dollar_two", "$${val}"), ("dollar_text", "$5 a$b {val}$"),
  ("percent", "100% {val}%d %s %%"), ("quotes", "\\\"{name}\\\" \\'x\\' 'y'"), ("newline", "one\\ntwo {val}\\n"), ("tab", "\\t{val}\\t"), ("back", "a\\\\b {val}"), ("back_hole", "\\\\{val}\\\\"), ("back_double", "\\\\{{{val}"), ("control", "\\r\\b\\f\\v\\a{val}"),
  ("hex", "\\x41{val}\\x7e"), ("unicode", "\\u00e9{val}\\u3042"), ("unicode_long", "\\U0001F600{val}\\U00000041"), ("wide_text", "é{val}あ{name}😀"),
  ("broken", "{x +}"), ("broken_words", "{val val}"), ("broken_first", "{* 2 +}"), ("broken_among", "{val} {val +} {name}"), ("broken_double", "{{{x +}}}") ]

/--
NULのエスケープを含むリテラルの検査。
NULを含むリテラルは、実行ファイルの中で置かれる番地によって途中で切れることがある（`CM-OP-12` で確かめる）。
結果が番地で変わらないように、内容の違う2つのリテラルから同じ値を作り、長い方を確かめる。
-/
def nullCase : ExecCase :=
  written "escape_null" litDecls (litScope ++ ["string none = \"\";", "string one = \"a\\0b{val}\\0\";", "string two = \"a\\0b{val}{none}\\0\";", "string made = one.byte_len() < two.byte_len() ? two : one;", "show_sum(made);"])
    [sumLine ((Interp.eval litEnv "a\\0b{val}\\0").getD "?")]

def escapeCases : List ExecCase := (escapes.map fun (tag, src) => literalCase s!"escape_{tag}" s!"\"{src}\"" ((Interp.eval litEnv src).getD "?")) ++ [nullCase]

#guard escapes.all fun (_, src) => (Interp.eval litEnv src).isSome

/-- 1行のraw文字列の中身 -/
def raws : List (String × String) := [
  ("plain", "plain text"), ("empty", ""), ("path", "C:\\path\\n"), ("tick", "a\\`b"), ("braces", "{val} {{val}} }{ {} {"), ("hole", "${val}"), ("holes", "<${val}>${name}${val + 1}"), ("call", "result=${twice(val)}"), ("dollar", "$val $ $$ 5$"),
  ("dollar_two", "$${val}"), ("quotes", "say \"hi\" 'x' \\\" \\\\ end"), ("backs", "\\t\\x41\\u00e9\\0"), ("wide_text", "é${val}あ${name}😀"), ("json", "{\"key\": ${val}, \"name\": \"${name}\"}"), ("around", "{${val}}"), ("spec", "[${val:5}] [${val:05}]"), ("comment", "a // b /* c */ ${val}") ]

def rawCases : List ExecCase := raws.map fun (tag, src) => literalCase s!"raw_{tag}" s!"`{src}`" ((Interp.evalRaw 0 litEnv src).getD "?")

#guard raws.all fun (_, src) => (Interp.evalRaw 0 litEnv src).isSome

/-- 式として読めないプレースホルダを `$` から書いたもの（raw文字列か、中身、値）。書いたまま出力されるので、`$` も残る -/
def dollars : List (String × Bool × String × String) := [
  ("broken", false, "${x +}", "${x +}"), ("among", false, "${val} ${val +} ${name}", "42 ${val +} cm"), ("text", false, "cost: ${val val} yen", "cost: ${val val} yen"), ("two", false, "$${x +}", "$${x +}"),
  ("double", false, "{{${x +}}}", "{${x +}}"), ("plain", false, "{x +} ${val}", "{x +} 42"), ("escaped", false, "\\${x +}", "${x +}"),
  ("broken", true, "${x +}", "${x +}"), ("among", true, "${val} ${val +} ${name}", "42 ${val +} cm"), ("text", true, "<${val val}>", "<${val val}>"), ("around", true, "{${x +}}", "{${x +}}") ]

def dollarCases : List ExecCase := dollars.map fun (tag, raw, src, v) =>
  if raw then literalCase s!"dollar_raw_{tag}" s!"`{src}`" v else literalCase s!"dollar_{tag}" s!"\"{src}\"" v

/-- 複数行のraw文字列（リテラルを書き始める行の字下げと、中身） -/
def blocks : List (String × Nat × String) := [
  ("tutorial", 4, "result=${twice(v)}\n        indented line\n    literal braces: {v}  quote: \"q\"  backslash: \\n"), ("items", 4, "items:\n      - a\n      - b"),
  ("same", 4, "one\n    two\n    three"), ("deep", 8, "one\n        two\n            three\n         four"), ("less", 8, "one\n    two\n  three\nfour"), ("none", 0, "one\n  two\nthree"),
  ("blank", 4, "one\n\n    two\n\n\n    three"), ("first_empty", 4, "\n    one\n    two"), ("last_empty", 4, "one\n    two\n    "), ("last_newline", 4, "one\n"), ("holes", 4, "a ${val}\n    ${name} b\n      ${val}${name}\n    {val}"),
  ("spaces", 4, "one\n      \n    two"), ("trailing", 4, "one  \n    two  \n    end") ]

/-- 字下げを付けた行に、複数行のraw文字列を書いた関数 -/
def blockDecl (tag : String) (indent : Nat) (src : String) : String :=
  let pad := String.ofList (List.replicate indent ' ')
  s!"string block_{tag}(int val, string name) \{\n    int v = val / 2;\n    v = v + 0;\n" ++ (if indent > 4 then "    if (v > 0) {\n" else "") ++ s!"{pad}return `{src}`;\n" ++ (if indent > 4 then "    }\n    return \"\";\n" else "") ++ "}"

def blockCases : List ExecCase := blocks.map fun (tag, indent, src) =>
  let v := (Interp.evalRaw indent litEnv src).getD "?"
  written s!"raw_block_{tag}" (litDecls ++ [blockDecl tag indent src]) [s!"show_sum(block_{tag}(42, \"cm\"));", s!"println(block_{tag}(42, \"cm\"));"] ([sumLine v] ++ v.splitOn "\n")

#guard blocks.all fun (_, indent, src) => (Interp.evalRaw indent litEnv src).isSome

/-! ## グローバルと `static` の初期化子 -/

/-- 値 `v` になる変数 `name` を、宣言 `decl` で作り、値と検査値を出力する検査 -/
def globalCase (tag name decl v : String) (expr : String := name) : ExecCase :=
  written s!"global_{tag}" (litDecls ++ ["const int COUNT = 5;", "struct Note { int k; string v; }", decl]) [s!"show_sum({expr});", s!"println({expr});"] ([sumLine v] ++ v.splitOn "\n")

def globalCases : List ExecCase := [
  globalCase "plain" "PLAIN" "const string PLAIN = \"n=5 é%d\";" "n=5 é%d",
  globalCase "block" "BANNER" "const string BANNER = `head\n  body\ntail\n`;" "head\n  body\ntail\n",
  globalCase "hole" "HOLE" "const string HOLE = \"n={COUNT}\";" "n=5",
  globalCase "hole_change" "CHANGING" "string CHANGING = \"n={COUNT + 1:03}\";" "n=006",
  globalCase "hole_raw" "HOLE_RAW" "const string HOLE_RAW = `n=${COUNT}`;" "n=5",
  globalCase "double" "DOUBLE" "const string DOUBLE = \"{{x}}\";" "{x}",
  globalCase "raw" "RAW" "const string RAW = `{x}`;" "{x}",
  globalCase "field" "NOTE" "Note NOTE = Note{k: 1, v: \"n={COUNT}\"};" "n=5" "NOTE.v",
  globalCase "element" "ROWS" "string[2] ROWS = [\"-\", \"n={COUNT}\"];" "n=5" "ROWS[1]",
  { globalCase "static" "kept" "" "n=5 {x}" with
    body := ["static string kept = \"n={COUNT} {{x}}\";", "show_sum(kept);", "println(kept);"] } ]

/-! ## 文字のリテラルと、バイトのエスケープ -/

def charCases : List ExecCase :=
  let table : List (String × Nat) := [("\\n", 10), ("\\t", 9), ("\\r", 13), ("\\b", 8), ("\\f", 12), ("\\v", 11), ("\\a", 7), ("\\0", 0), ("\\\\", 92), ("\\\"", 34), ("\\'", 39), ("\\{", 123), ("\\}", 125), ("\\$", 36), ("\\x41", 65), ("\\x7f", 127), ("{", 123), ("\"", 34)]
  [ written "escape_char" [] (table.zipIdx.map fun ((c, _), i) => s!"char c{i} = '{c}';" ++ s!" println(c{i} as int);") (table.map fun (_, n) => toString n),
    written "escape_bytes" litDecls ["string made = \"<\\xc3\\xa9\\xe3\\x81\\x82>\";", "show_sum(made);", "println(made);", "println(made == \"<éあ>\");"] [sumLine "<éあ>", "<éあ>", "true"] ]

/-! ## 埋め込む値 -/

def valueCases : List ExecCase :=
  let texts : List (String × String) := [("marks", "%d %s \\n $5 \"q\" 'r'"), ("lines", "p\n    q\n"), ("null", "A\x00B"), ("control", "\t\x01\x7f"), ("wide", "é日本😀"), ("empty", "")]
  (texts.map fun (tag, v) =>
    let b := Op12.build "raw" [v]
    let whole := "<" ++ v ++ "|7|" ++ v ++ ">"
    { written s!"value_{tag}" litDecls (["int x = 7;"] ++ b.prelude ++ [s!"string v = {b.exprs.head!};", "string made = \"<{v}|{x}|{v}>\";", "show_sum(made);", "string raw = `<${v}|${x}|${v}>`;", "println(raw == made);"]) [sumLine whole, "true"] with imports := b.imports }) ++
  [ written "value_brace" litDecls ["int x = 7;", "string v = \"\\{x\\} \\{\\}\";", "string made = \"{x} <{v}>\";", "show_sum(made);", "println(\"{x} <{v}>\");"] [sumLine "7 <{x} {}>", "7 <{x} {}>"] ]

def literalBatches : List Batch := [{ name := "escape", cases := escapeCases ++ charCases }, { name := "raw", cases := rawCases ++ blockCases }, { name := "dollar", cases := dollarCases }, { name := "global", cases := globalCases }, { name := "value", cases := valueCases }]

end CmVerify.Items.Cm.Builtin04
