import CmVerify.Items.Cm.Op12.Constants
import CmVerify.Str

/-!
# CM-OP-12 の、文字列のリテラル型の値

文字列のリテラル型（`typedef HttpMethod = "GET" | "POST" | "PUT" | "DELETE";`）の値を、連結と比較の被演算子にする。

`docs/tutorials/ja/types/typedef.md` の「関数引数・戻り値でのリテラル型」は、「文字列リテラル型は `string` として、整数リテラル型は `int` として扱われます」と書いている。
この文を規則として、リテラル型の値の連結と比較は、同じ内容の `string` の値の連結と比較と同じ結果になるものとして、期待値を求める。

- 比較（`lit_<演算>_<形>`）
  - リテラル型の仮引数と `string` の仮引数（左右の両方の向き）
  - リテラル型の仮引数どうし
  - リテラル型の仮引数と、文字列リテラル
  - リテラル型を返す関数の戻り値と `string` の仮引数
  - リテラル型のローカル変数と、`string` のローカル変数
- 連結（`lit_cat_<形>`）
  - リテラル型の仮引数と `string` の仮引数（左右の両方の向き）
  - リテラル型の仮引数と、文字列リテラル（左右の両方の向き）
  - 3つの連結、ローカル変数、関数の戻り値
  - リテラル型の仮引数どうし

リテラル型の値は、リテラル型の仮引数へ、文字列リテラルの実引数で渡す（リテラル型の配列と、`string` の仮引数への実引数は使わない）。
-/

namespace CmVerify.Items.Cm.Op12

open CmVerify.Gen
open CmVerify.Spec

/-- 文字列のリテラル型（チュートリアルと同じ宣言） -/
def methodDecl : String := "typedef HttpMethod = \"GET\" | \"POST\" | \"PUT\" | \"DELETE\";"

/-- リテラル型の値 -/
def methods : List String := ["GET", "POST", "PUT", "DELETE"]

/-- 番号から、リテラル型の値を返す関数（番号は `methods` の中の位置） -/
def pickDecl : String :=
  "HttpMethod pick_method(int k) { if (k == 0) { return \"GET\"; } if (k == 1) { return \"POST\"; } if (k == 2) { return \"PUT\"; } return \"DELETE\"; }"

/-- リテラル型の値と比べる `string` の値（同じ内容、先頭が同じで長さが違うもの、大文字と小文字が違うもの、空の文字列、非ASCIIの文字） -/
def methodPeers : List String := ["POST", "", "GET", "PUT", "DELETE", "GE", "GETS", "get", "POSU", "Q", "é"]

/-- リテラル型の値と連結する `string` の値 -/
def catPeers : List String := ["", "!", " /index", "é"]

/-- 真偽の並びを、1行に並べた表記 -/
def flagsText (bs : List Bool) : String := " ".intercalate (bs.map boolText)

/-- `r<番号>` の変数を、1行に並べて出力する文 -/
def printFlags (first count : Nat) : String :=
  "println(\"" ++ " ".intercalate ((List.range count).map fun k => "{" ++ s!"r{first + k}" ++ "}") ++ "\");"

#guard printFlags 4 3 == "println(\"{r4} {r5} {r6}\");"

/-- リテラル型の仮引数と `string` の仮引数の比較（`m <演算> s`） -/
def litRightCase (op : CmpOp) : ExecCase :=
  let name := s!"lit_{op.name}_right"
  let n := methodPeers.length
  { name
    decls := [methodDecl, s!"bool {name}(HttpMethod m, string s) \{ return m {op.symbol} s; }"]
    body :=
      [s!"string[{n}] vs = [{", ".intercalate (methodPeers.map lit)}];", s!"for (int i = 0; i < {n}; i++) \{"] ++
      methods.zipIdx.map (fun (m, k) => s!"    bool r{k} = {name}({lit m}, vs[i]);") ++
      [s!"    {printFlags 0 methods.length}", "}"]
    expect := methodPeers.map fun s =>
      Line.exact (flagsText (methods.map fun m => Text.cmp op m s)) s!"リテラル型の各値 {op.symbol} {lit s}" }

/-- `string` の仮引数とリテラル型の仮引数の比較（`s <演算> m`） -/
def litLeftCase (op : CmpOp) : ExecCase :=
  let name := s!"lit_{op.name}_left"
  let n := methodPeers.length
  { name
    decls := [methodDecl, s!"bool {name}(string s, HttpMethod m) \{ return s {op.symbol} m; }"]
    body :=
      [s!"string[{n}] vs = [{", ".intercalate (methodPeers.map lit)}];", s!"for (int i = 0; i < {n}; i++) \{"] ++
      methods.zipIdx.map (fun (m, k) => s!"    bool r{k} = {name}(vs[i], {lit m});") ++
      [s!"    {printFlags 0 methods.length}", "}"]
    expect := methodPeers.map fun s =>
      Line.exact (flagsText (methods.map fun m => Text.cmp op s m)) s!"{lit s} {op.symbol} リテラル型の各値" }

/-- リテラル型の仮引数どうしの比較（`a <演算> b`） -/
def litBothCase (op : CmpOp) : ExecCase :=
  let name := s!"lit_{op.name}_both"
  let n := methods.length
  { name
    decls := [methodDecl, s!"bool {name}(HttpMethod a, HttpMethod b) \{ return a {op.symbol} b; }"]
    body := methods.zipIdx.flatMap fun (a, i) =>
      methods.zipIdx.map (fun (b, j) => s!"bool r{i * n + j} = {name}({lit a}, {lit b});") ++ [printFlags (i * n) n]
    expect := methods.map fun a =>
      Line.exact (flagsText (methods.map fun b => Text.cmp op a b)) s!"{lit a} {op.symbol} リテラル型の各値" }

/-- リテラル型の仮引数と、文字列リテラルの比較（`m <演算> "POST"`） -/
def litLiteralCase (op : CmpOp) : ExecCase :=
  let name := s!"lit_{op.name}_literal"
  let pivot := "POST"
  { name
    decls := [methodDecl, s!"bool {name}(HttpMethod m) \{ return m {op.symbol} {lit pivot}; }"]
    body := methods.zipIdx.map (fun (m, k) => s!"bool r{k} = {name}({lit m});") ++ [printFlags 0 methods.length]
    expect := [Line.exact (flagsText (methods.map fun m => Text.cmp op m pivot)) s!"リテラル型の各値 {op.symbol} {lit pivot}"] }

/-- リテラル型を返す関数の戻り値と `string` の仮引数の比較（`pick_method(k) <演算> s`） -/
def litReturnCase (op : CmpOp) : ExecCase :=
  let name := s!"lit_{op.name}_return"
  let n := methodPeers.length
  { name
    decls := [methodDecl, pickDecl, s!"bool {name}(int k, string s) \{ return pick_method(k) {op.symbol} s; }"]
    body :=
      [s!"string[{n}] vs = [{", ".intercalate (methodPeers.map lit)}];", s!"for (int i = 0; i < {n}; i++) \{"] ++
      methods.zipIdx.map (fun (_, k) => s!"    bool r{k} = {name}({k}, vs[i]);") ++
      [s!"    {printFlags 0 methods.length}", "}"]
    expect := methodPeers.map fun s =>
      Line.exact (flagsText (methods.map fun m => Text.cmp op m s)) s!"pick_method の各値 {op.symbol} {lit s}" }

/-- リテラル型のローカル変数と、`string` のローカル変数の比較（両方の向きと、リテラル型のローカル変数どうし） -/
def litLocalCase (op : CmpOp) : ExecCase :=
  let n := methods.length
  let peer := "POST"
  { name := s!"lit_{op.name}_local"
    decls := [methodDecl]
    body :=
      methods.zipIdx.map (fun (m, k) => s!"HttpMethod m{k} = {lit m};") ++
      [s!"string s = {lit peer};"] ++
      (List.range n).map (fun k => s!"bool r{k} = m{k} {op.symbol} s;") ++ [printFlags 0 n] ++
      (List.range n).map (fun k => s!"bool r{n + k} = s {op.symbol} m{k};") ++ [printFlags n n] ++
      (List.range n).map (fun k => s!"bool r{2 * n + k} = m{k} {op.symbol} m1;") ++ [printFlags (2 * n) n]
    expect := [
      Line.exact (flagsText (methods.map fun m => Text.cmp op m peer)) s!"リテラル型のローカル変数 {op.symbol} string のローカル変数",
      Line.exact (flagsText (methods.map fun m => Text.cmp op peer m)) s!"string のローカル変数 {op.symbol} リテラル型のローカル変数",
      Line.exact (flagsText (methods.map fun m => Text.cmp op m (methods.getD 1 ""))) s!"リテラル型のローカル変数 {op.symbol} リテラル型のローカル変数" ] }

/-- リテラル型の値の比較の検査 -/
def literalCompareCases : List ExecCase :=
  cmpOps.flatMap fun op => [litRightCase op, litLeftCase op, litBothCase op, litLiteralCase op, litReturnCase op, litLocalCase op]

#guard (litRightCase .lt).decls == [methodDecl, "bool lit_lt_right(HttpMethod m, string s) { return m < s; }"]
#guard (litRightCase .lt).body == [
  "string[11] vs = [\"POST\", \"\", \"GET\", \"PUT\", \"DELETE\", \"GE\", \"GETS\", \"get\", \"POSU\", \"Q\", \"é\"];",
  "for (int i = 0; i < 11; i++) {",
  "    bool r0 = lit_lt_right(\"GET\", vs[i]);",
  "    bool r1 = lit_lt_right(\"POST\", vs[i]);",
  "    bool r2 = lit_lt_right(\"PUT\", vs[i]);",
  "    bool r3 = lit_lt_right(\"DELETE\", vs[i]);",
  "    println(\"{r0} {r1} {r2} {r3}\");",
  "}" ]
#guard ((litRightCase .lt).expect.map (·.text)).take 3 == ["true false false true", "false false false false", "false false false true"]
#guard (litBothCase .eq).body.take 5 == [
  "bool r0 = lit_eq_both(\"GET\", \"GET\");", "bool r1 = lit_eq_both(\"GET\", \"POST\");", "bool r2 = lit_eq_both(\"GET\", \"PUT\");",
  "bool r3 = lit_eq_both(\"GET\", \"DELETE\");", "println(\"{r0} {r1} {r2} {r3}\");" ]
#guard (litBothCase .eq).expect.map (·.text) ==
  ["true false false false", "false true false false", "false false true false", "false false false true"]
#guard (litLiteralCase .ge).body == [
  "bool r0 = lit_ge_literal(\"GET\");", "bool r1 = lit_ge_literal(\"POST\");", "bool r2 = lit_ge_literal(\"PUT\");",
  "bool r3 = lit_ge_literal(\"DELETE\");", "println(\"{r0} {r1} {r2} {r3}\");" ]
#guard (litLiteralCase .ge).expect.map (·.text) == ["false true true false"]
#guard (litLocalCase .ne).body == [
  "HttpMethod m0 = \"GET\";", "HttpMethod m1 = \"POST\";", "HttpMethod m2 = \"PUT\";", "HttpMethod m3 = \"DELETE\";", "string s = \"POST\";",
  "bool r0 = m0 != s;", "bool r1 = m1 != s;", "bool r2 = m2 != s;", "bool r3 = m3 != s;", "println(\"{r0} {r1} {r2} {r3}\");",
  "bool r4 = s != m0;", "bool r5 = s != m1;", "bool r6 = s != m2;", "bool r7 = s != m3;", "println(\"{r4} {r5} {r6} {r7}\");",
  "bool r8 = m0 != m1;", "bool r9 = m1 != m1;", "bool r10 = m2 != m1;", "bool r11 = m3 != m1;", "println(\"{r8} {r9} {r10} {r11}\");" ]

/-- リテラル型の値の連結の検査を作る（`results` は、何の結果かの説明と、その値） -/
def litCatCase (name : String) (decls body : List String) (results : List (String × String)) : ExecCase :=
  { name
    decls := [methodDecl] ++ decls ++ Display.text.decls
    body
    expect := results.flatMap fun (what, v) => Display.text.lines what v }

/-- `string` の値の配列を回して、リテラル型の各値と連結する検査 -/
def litCatLoop (name fnDecl : String) (call : String → String) (value : String → String → String) : ExecCase :=
  let n := catPeers.length
  litCatCase name [fnDecl]
    ([s!"string[{n}] vs = [{", ".intercalate (catPeers.map lit)}];", s!"for (int i = 0; i < {n}; i++) \{"] ++
      methods.map (fun m => s!"    show_text({call (lit m)});") ++ ["}"])
    (catPeers.flatMap fun s => methods.map fun m => (s!"{lit m} と {lit s}", value m s))

/--
リテラル型の値の連結の検査。
期待する値は、リテラル型の値を、同じ内容の `string` の値として連結したものである。
-/
def literalConcatCases : List ExecCase := [
  -- リテラル型の仮引数と `string` の仮引数
  litCatLoop "lit_cat_right" "string lit_cat_right(HttpMethod m, string s) { return m + s; }"
    (fun m => s!"lit_cat_right({m}, vs[i])") (fun m s => Text.concat m s),
  litCatLoop "lit_cat_left" "string lit_cat_left(string s, HttpMethod m) { return s + m; }"
    (fun m => s!"lit_cat_left(vs[i], {m})") (fun m s => Text.concat s m),
  -- 3つの連結
  litCatLoop "lit_cat_three" "string lit_cat_three(HttpMethod m, string path) { return m + \" \" + path; }"
    (fun m => s!"lit_cat_three({m}, vs[i])") (fun m s => Text.concat (Text.concat m " ") s),
  -- リテラル型の仮引数と、文字列リテラル
  litCatCase "lit_cat_lit_right" ["string lit_cat_lit_right(HttpMethod m) { return m + \"!\"; }"]
    (methods.map fun m => s!"show_text(lit_cat_lit_right({lit m}));")
    (methods.map fun m => (s!"{lit m} + \"!\"", Text.concat m "!")),
  litCatCase "lit_cat_lit_left" ["string lit_cat_lit_left(HttpMethod m) { return \"<\" + m; }"]
    (methods.map fun m => s!"show_text(lit_cat_lit_left({lit m}));")
    (methods.map fun m => (s!"\"<\" + {lit m}", Text.concat "<" m)),
  -- リテラル型のローカル変数
  litCatCase "lit_cat_local" []
    ["HttpMethod m = \"POST\";", "string right = m + \"!\";", "string left = \"<\" + m;", "show_text(right);", "show_text(left);"]
    [("m + \"!\"", Text.concat "POST" "!"), ("\"<\" + m", Text.concat "<" "POST")],
  -- リテラル型を返す関数の戻り値
  litCatCase "lit_cat_return" [pickDecl, "string lit_cat_return(int k) { return pick_method(k) + \"/\"; }"]
    (methods.zipIdx.map fun (_, k) => s!"show_text(lit_cat_return({k}));")
    (methods.map fun m => (s!"{lit m} を返す関数の戻り値 + \"/\"", Text.concat m "/")),
  -- リテラル型の仮引数どうし
  litCatCase "lit_cat_both" ["string lit_cat_both(HttpMethod a, HttpMethod b) { return a + b; }"]
    (methods.flatMap fun a => methods.map fun b => s!"show_text(lit_cat_both({lit a}, {lit b}));")
    (methods.flatMap fun a => methods.map fun b => (s!"{lit a} + {lit b}", Text.concat a b)) ]

#guard ((literalConcatCases.find? (·.name == "lit_cat_right")).map (·.body)) == some [
  "string[4] vs = [\"\", \"!\", \" /index\", \"é\"];",
  "for (int i = 0; i < 4; i++) {",
  "    show_text(lit_cat_right(\"GET\", vs[i]));",
  "    show_text(lit_cat_right(\"POST\", vs[i]));",
  "    show_text(lit_cat_right(\"PUT\", vs[i]));",
  "    show_text(lit_cat_right(\"DELETE\", vs[i]));",
  "}" ]
#guard ((literalConcatCases.find? (·.name == "lit_cat_three")).map fun c => (c.expect.filter (·.text.startsWith "v=")).map (·.text)) == some [
  "v=[GET ]", "v=[POST ]", "v=[PUT ]", "v=[DELETE ]", "v=[GET !]", "v=[POST !]", "v=[PUT !]", "v=[DELETE !]",
  "v=[GET  /index]", "v=[POST  /index]", "v=[PUT  /index]", "v=[DELETE  /index]", "v=[GET é]", "v=[POST é]", "v=[PUT é]", "v=[DELETE é]" ]
#guard ((literalConcatCases.find? (·.name == "lit_cat_local")).map fun c => (c.expect.filter (·.text.startsWith "v=")).map (·.text)) ==
  some ["v=[POST!]", "v=[<POST]"]
#guard ((literalConcatCases.find? (·.name == "lit_cat_return")).map (·.body)) ==
  some ["show_text(lit_cat_return(0));", "show_text(lit_cat_return(1));", "show_text(lit_cat_return(2));", "show_text(lit_cat_return(3));"]
-- 連結の結果は、全てそのまま出力できる
#guard literalConcatCases.all fun c => c.expect.all fun l => !l.text.startsWith "v=" || printable (Str.dropLast (Str.dropFirst l.text 3) 1)

end CmVerify.Items.Cm.Op12
