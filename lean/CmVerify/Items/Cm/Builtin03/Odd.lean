import CmVerify.Items.Cm.Builtin03.Forms

/-!
# CM-BUILTIN-03 の、今の `cm` で誤る形

- `end_`: 部分文字列の終端に負の値を書く形（文書は、負の添字を、末尾からの位置としている）
- `letter_`: `string` の配列とスライスの要素に、続けて添字を書く形（読む位置は、並びの中に収まるものにする）
- `alias_`: `typedef` の別名の型の値が、式の途中で現れる形
- `literal_type`: 文字列リテラル型の値をレシーバにする形
-/

namespace CmVerify.Items.Cm.Builtin03

open CmVerify.Gen
open CmVerify.Spec

/-- 負の終端の検査（書き方と、開始と終端から値を求める計算） -/
def endCase (tag form : String) (value : String → Int → String) : ExecCase :=
  let rows : List (String × Int) := [("Hello, World!", -1), ("aé😀z", -2)]
  written s!"end_{tag}" (showDecls ++ ["void cut(string s, int b) { show(\"end\", " ++ form ++ ", true); }"]) (rows.map fun (s, b) => s!"cut({Op12.lit s}, ({b}));") (rows.map fun (s, b) => shown "end" (value s b) true)

def endCases : List ExecCase := [
  endCase "substring" "s.substring(1, b)" fun s b => StringOps.substring s 1 b,
  endCase "slice" "s.slice(-4, b)" fun s b => StringOps.substring s (-4) b,
  endCase "range" "s[1:b]" fun s b => StringOps.substring s 1 b,
  endCase "open" "s[:b]" fun s b => StringOps.substring s 0 b]

def letterCases : List ExecCase := [
  written "letter_slice" [] ["string[] xs = [\"abc\", \"de\", \"fghi\"];", outAll ["xs[0][1] as int", "xs[1][1] as int"]] ["98 101"],
  written "letter_field" ["struct Page { int id; string[3] names; }"] ["Page p = {id: 1, names: [\"abc\", \"de\", \"fghi\"]};", outAll ["p.names[0][2] as int", "p.names[1][1] as int"]] ["99 101"] ]

def aliasCases : List ExecCase := [
  written "alias_result" ["typedef Text = string;", "Text made() { return \"ab é\"; }"] ["uint n = made().len();", out "n"] ["4"],
  written "alias_pointer" ["typedef Text = string;"] ["Text t = \"ab é\";", "Text* p = &t;", "string up = (*p).toUpperCase();", out "up"] ["AB é"],
  written "alias_pop" ["typedef Text = string;"] ["Text[] ts = [\"x\", \"ab é\"];", "uint n = ts.pop().len();", out "n"] ["4"],
  written "alias_loop" ["typedef Text = string;"] ["Text[] ts = [\"x\", \"ab é\"];", "uint n = 0;", "for (t in ts) { n = n * 10 + t.len(); }", out "n"] ["14"],
  written "literal_type" ["typedef Dir = \"north\" | \"south\";"] ["Dir d = \"south\";", "uint n = d.len();", out "n"] ["5"] ]

/-- 誤った値を出力する形（1つのプログラムにまとめる） -/
def wrongCases : List ExecCase := endCases ++ letterCases

end CmVerify.Items.Cm.Builtin03
