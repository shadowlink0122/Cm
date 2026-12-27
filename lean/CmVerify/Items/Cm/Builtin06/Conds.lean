import CmVerify.Items.Cm.Builtin06.Script

/-!
# CM-BUILTIN-06 の、条件とメッセージの検査

- `pass_if_`、`fail_if_`: `assert` の条件に書く式。式の値が真なら続き、偽なら止まる。式の否定も書いて、全ての式で両方を確かめる
- `fail_text_`、`panic_text_`: メッセージの内容と書き方
- `pass_once`: 条件の式が1回だけ評価されること

条件に使う値は、関数の仮引数で受け取る。
-/

namespace CmVerify.Items.Cm.Builtin06

open CmVerify.Gen
open CmVerify.Spec

/-- 条件の式（名前、式、値） -/
def conds : List (String × String × Bool) := [
  ("true", "true", true), ("false", "false", false), ("constant", "1 + 1 == 2", true), ("constant_other", "2 * 3 == 7", false),
  ("equal", "n == 3", true), ("equal_other", "n == 4", false), ("differ", "n != 3", false), ("less", "n < 4", true), ("greater", "n > 4", false), ("less_equal", "n <= 3", true), ("greater_equal", "n >= 4", false),
  ("range", "n > 0 && n < 10", true), ("range_out", "n < 0 || n > 10", false), ("long_low", "big == 3", false), ("long", "big > 4294967296", true), ("uint", "mask > 3000000000", true), ("uint_other", "mask < 5", false),
  ("flag", "on", true), ("flag_off", "off", false), ("not", "!off", true), ("not_on", "!on", false), ("and", "on && off", false), ("or", "off || on", true), ("mixed", "off && n == 3 || n == 5", false), ("flags_equal", "on == off", false),
  ("text", "s == \"ab\"", true), ("text_other", "s == \"abc\"", false), ("text_less", "s < \"b\"", true), ("text_method", "s.startsWith(\"b\")", false), ("text_length", "s.len() == 2", true), ("text_concat", "s + \"c\" == \"abd\"", false),
  ("call", "even(n + 1)", true), ("call_other", "even(n)", false), ("ternary", "n > 2 ? on : off", true), ("ternary_other", "n > 5 ? on : off", false),
  ("double", "d == 0.5", true), ("double_other", "d > 0.5", false), ("char", "c == 'k'", true), ("char_other", "c == 'K'", false), ("enum", "hue == Hue::GREEN", true), ("enum_other", "hue == Hue::RED", false),
  ("element", "xs[2] == 9", true), ("element_other", "xs[0] == 9", false), ("slice_length", "xs.len() == 4", false), ("some", "xs.some((int v) => v > 8)", true), ("every", "xs.every((int v) => v > 8)", false),
  ("field", "flags.on", true), ("field_element", "flags.row[1]", false), ("pointer", "*p == 3", true), ("pointer_null", "p == null", false), ("is", "id is int", true), ("is_other", "id is string", false),
  ("bits", "(n & 2) != 0", true), ("bits_other", "(n & 4) != 0", false), ("cast", "(big as int) == 3", true), ("cast_other", "(n as double) > 3.5", false) ]

def condDecls : List String := ["typedef Id = int | string;", "struct Flags { bool on; bool[2] row; }", "enum Hue { RED, GREEN = 5, BLUE }", "bool even(int n) { return n % 2 == 0; }"]

def condHead (tag : String) : String := s!"void probe_{tag}(int n, long big, uint mask, bool on, bool off, string s, double d, char c, Hue hue)"
def condCall (tag : String) : String := s!"probe_{tag}(3, 4294967299, 4000000000, true, false, \"ab\", 0.5, 'k', Hue::GREEN);"
def condVars : List String := ["int[] xs = [4, 7, 9];", "Flags flags = Flags{on: true, row: [true, false]};", "int* p = &n;", "Id id = 5;"]

/-- 条件の式 `e`（値は `v`）を書いた `assert` の、前と後ろに出力を置いた検査 -/
def condCase (tag e : String) (v : Bool) : ExecCase :=
  script s!"{if v then "pass" else "fail"}_if_{tag}" (condDecls ++ [fnOf (condHead tag) (condVars ++ ["println(\"before\");", s!"assert({e}, \"{tag}\");", "println(\"after\");"])]) [condCall tag]
    [.out "before\n", .assert v tag, .out "after\n"] ["assert"]

def condCases : List ExecCase := conds.flatMap fun (tag, e, v) => [condCase tag e v, condCase s!"{tag}_not" s!"!({e})" (!v)]

/-- メッセージ（名前、式、値） -/
def messages : List (String × String × String) := [
  ("empty", "\"\"", ""), ("plain", "\"x must be 5\"", "x must be 5"), ("wide", "\"é日本😀\"", "é日本😀"), ("percent", "\"100% %d %s %n\"", "100% %d %s %n"), ("hole", "\"n={n}, s={s}\"", "n=3, s=ab"), ("hole_spec", "\"[{n:04}] {n + 1}\"", "[0003] 4"),
  ("braces", "\"{{n}}\"", "{n}"), ("braces_value", "marks", "{n} {}"), ("lines", "\"one\\ntwo\"", "one\ntwo"), ("quotes", "\"say \\\"hi\\\" \\\\n\"", "say \"hi\" \\n"), ("variable", "s", "ab"), ("call", "describe(n)", "<3>"), ("concat", "s + \"-\" + n", "ab-3"),
  ("raw", "`C:\\n ${n}`", "C:\\n 3"), ("ternary", "n > 5 ? \"big\" : \"small\"", "small"), ("method", "s.toUpperCase()", "AB"), ("long", "s.repeat(5000)", String.join (List.replicate 5000 "ab")) ]

def messageDecls : List String := ["string describe(int n) { return \"<{n}>\"; }"]
def messageCase (tag e v : String) (stop : Bool) : ExecCase :=
  let name := s!"{if stop then "panic" else "fail"}_text_{tag}"
  script name (messageDecls ++ [fnOf s!"void {name}(int n, string s)" ["string marks = \"\\{n\\} \\{\\}\";", "println(marks.len());", if stop then s!"panic({e});" else s!"assert(n > 5, {e});", "println(\"after\");"]]) [s!"{name}(3, \"ab\");"]
    [.out "6\n", if stop then .panic v else .assert false v, .out "after\n"]

def messageCases : List ExecCase := messages.flatMap fun (tag, e, v) => [messageCase tag e v false, messageCase tag e v true]

def onceCase : ExecCase :=
  script "pass_once" ["int turns = 0;", fnOf "int turn()" ["turns = turns + 1;", "return turns;"]] ["turns = 0;", "assert(turn() == 1, \"first\");", "assert(turn() == 2 && turn() == 3, \"second\");", "assert(turn() == 9 || turn() == 5, \"third\");", "println(turns);"]
    [.assert true "", .assert true "", .assert true "", .out "5\n"]

def condBatches : List Batch := [{ name := "condition", cases := onceCase :: condCases }, { name := "message", cases := messageCases }]

end CmVerify.Items.Cm.Builtin06
