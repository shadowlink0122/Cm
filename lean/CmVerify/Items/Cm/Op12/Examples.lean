import CmVerify.Items.Cm.Op12.LiteralType

/-!
# CM-OP-12 の、チュートリアルの例

チュートリアルに載っている文字列の連結と比較の例を確かめる。

- 例の注釈に値が書いてあるものは、その値を期待値にする
- 値が書いていないものは、同じ式を `CmVerify/Spec/Text.lean` の定義で計算した値を期待値にする
- 例が標準ライブラリの型（`Interner`、`StringMap`、HTTPのサーバ）を使っているものは、連結と比較の式だけを取り出して確かめる（取り出した式は、検査の注釈に書く）
- `docs/tutorials/ja/basics/control-flow.md` の、判別式が文字列の `switch` の例は、内容の比較を上から順に行う形として確かめる
- `docs/tutorials/ja/advanced/strings.md` の、埋め込みのNULを含むリテラルの例は、`NulLiteral.lean` で確かめる
-/

namespace CmVerify.Items.Cm.Op12

open CmVerify.Gen
open CmVerify.Spec

/-- `docs/tutorials/ja/basics/operators.md` の「文字列比較」の例 -/
def tutorialCompare : ExecCase :=
  { name := "tutorial_compare"
    body := [
      "string s1 = \"abc\";",
      "string s2 = \"abc\";",
      "string s3 = \"def\";",
      "bool same = (s1 == s2);",
      "bool diff = (s1 != s3);",
      "println(\"{same} {diff}\");" ]
    expect := [Line.exact "true true" "注釈の値: same は true、diff は true"] }

/--
`docs/tutorials/ja/basics/operators.md` の「文字列比較」の例の変数を、順序の比較で比べる。
同じ節の「文字列の順序比較（`<`/`<=`/`>`/`>=`）はコードポイント順」の文から、値を定義で求める。
-/
def tutorialOrder : ExecCase :=
  let line := fun (x y : String) => " ".intercalate ([CmpOp.lt, .le, .gt, .ge].map fun op => boolText (Text.cmp op x y))
  { name := "tutorial_order"
    body := [
      "string s1 = \"abc\";",
      "string s2 = \"abc\";",
      "string s3 = \"def\";",
      "bool lt12 = s1 < s2;",
      "bool le12 = s1 <= s2;",
      "bool gt12 = s1 > s2;",
      "bool ge12 = s1 >= s2;",
      "println(\"{lt12} {le12} {gt12} {ge12}\");",
      "bool lt13 = s1 < s3;",
      "bool le13 = s1 <= s3;",
      "bool gt13 = s1 > s3;",
      "bool ge13 = s1 >= s3;",
      "println(\"{lt13} {le13} {gt13} {ge13}\");",
      "bool lt31 = s3 < s1;",
      "bool le31 = s3 <= s1;",
      "bool gt31 = s3 > s1;",
      "bool ge31 = s3 >= s1;",
      "println(\"{lt31} {le31} {gt31} {ge31}\");" ]
    expect := [
      Line.exact (line "abc" "abc") "s1 と s2 の <、<=、>、>=",
      Line.exact (line "abc" "def") "s1 と s3 の <、<=、>、>=",
      Line.exact (line "def" "abc") "s3 と s1 の <、<=、>、>=" ] }

/--
`docs/tutorials/ja/types/enums.md` の、`string` のペイロードの例から取り出した式。
例は `Msg::Text("abc")` と `Msg::Text(part + "c")` が等しいことを示している（enumの比較は `CM-OP-14` が確かめる）。
ここでは、ペイロードの文字列どうしを比べる。
-/
def tutorialPart : ExecCase :=
  let whole := Text.concat "ab" "c"
  { name := "tutorial_part_concat"
    decls := Display.text.decls
    body := [
      "string part = \"ab\";",
      "string whole = part + \"c\";",
      "bool same = whole == \"abc\";",
      "bool differ = whole != \"abc\";",
      "println(\"{same} {differ}\");",
      "show_text(whole);" ]
    expect := [Line.exact s!"{boolText (Text.cmp .eq whole "abc")} {boolText (Text.cmp .ne whole "abc")}" "part + \"c\" と \"abc\" の == と !="] ++
      Display.text.lines "part + \"c\"" whole }

/--
`docs/tutorials/ja/stdlib/strings/chars-parse.md` の `it.intern("fo" + "o")` の例から取り出した式。
例は、`"fo" + "o"` が `"foo"` と同じ内容であることを示している。
-/
def tutorialLiteral : ExecCase :=
  let joined := Text.concat "fo" "o"
  { name := "tutorial_literal_concat"
    decls := Display.text.decls
    body := [
      "string joined = \"fo\" + \"o\";",
      "bool same = joined == \"foo\";",
      "println(\"{same}\");",
      "show_text(joined);" ]
    expect := [Line.exact (boolText (Text.cmp .eq joined "foo")) "\"fo\" + \"o\" と \"foo\" の =="] ++ Display.text.lines "\"fo\" + \"o\"" joined }

/--
`docs/tutorials/ja/stdlib/collections/hashmap.md` の `m.contains("sym" + "bol_7")` の例から取り出した式。
例は、補間で作ったキー `"symbol_{i}"` と、連結で作った `"sym" + "bol_7"` が同じ内容であることを示している。
-/
def tutorialKey : ExecCase :=
  let joined := Text.concat "sym" "bol_7"
  let key := s!"symbol_{7}"
  { name := "tutorial_key_concat"
    decls := Display.text.decls
    body := [
      "int i = 7;",
      "string key = \"symbol_{i}\";",
      "string joined = \"sym\" + \"bol_7\";",
      "bool same = joined == key;",
      "println(\"{same}\");",
      "show_text(joined);" ]
    expect := [Line.exact (boolText (Text.cmp .eq joined key)) "\"sym\" + \"bol_7\" と、補間で作ったキーの =="] ++
      Display.text.lines "\"sym\" + \"bol_7\"" joined }

/--
`docs/tutorials/ja/stdlib/strings/builder.md` の、ループの中の `s = s + "{i},"` の形。
くり返しの回数は、文書の例より少なくしてある。
-/
def tutorialLoop : ExecCase :=
  let count := 50
  let result := (List.range count).foldl (fun acc i => Text.concat acc s!"{i},") ""
  { name := "tutorial_loop_concat"
    decls := Display.sum.decls
    body := [
      "string s = \"\";",
      "int i = 0;",
      s!"while (i < {count}) \{",
      "    s = s + \"{i},\";",
      "    i++;",
      "}",
      "println(\"v=[{s}]\");",
      "show_sum(s);" ]
    expect := [Line.exact s!"v=[{result}]" "ループで連結した文字列"] ++ Display.sum.lines "ループで連結した文字列" result }

/--
`docs/tutorials/ja/stdlib/http.md` の `if (path == "/api/hello")` の形。
例は、パスがリテラルと等しいときと、そうでないときで、応答を分けている。
-/
def tutorialPath : ExecCase :=
  let paths := ["/api/hello", "/api/hello/", "/api", "", "/API/hello"]
  { name := "tutorial_path_equal"
    decls := ["int route(string path) { if (path == \"/api/hello\") { return 200; } else { return 404; } }"]
    body := [
      s!"string[{paths.length}] paths = [{", ".intercalate (paths.map lit)}];",
      s!"for (int i = 0; i < {paths.length}; i++) \{",
      "    println(\"status={route(paths[i])}\");",
      "}" ]
    expect := paths.map fun p =>
      Line.exact s!"status={if Text.cmp .eq p "/api/hello" then 200 else 404}" s!"path が {lit p} のとき" }

/--
`docs/tutorials/ja/basics/string-interpolation.md` の「中括弧のエスケープと補間の併用」の例。
`string braces = "{{x}}";` は文字列 `{x}` になり、`\{` と `\}` も同じ意味のエスケープである。
同じ節は、波括弧を含む値を埋め込むときは、`+` の連結で組み立てるのが安全だと書いている。
-/
def tutorialBrace : ExecCase :=
  let braces := "{x}"
  let joined := Text.concat (Text.concat (Text.concat "[" braces) "]") "cm"
  { name := "tutorial_brace_concat"
    decls := Display.bytes.decls
    body := [
      "string braces = \"{{x}}\";",
      "string name = \"cm\";",
      "string joined = \"[\" + braces + \"]\" + name;",
      "show_bytes(joined);",
      "bool same = braces == \"\\{x\\}\";",
      "println(\"{same}\");" ]
    expect := Display.bytes.lines "\"[\" + braces + \"]\" + name" joined ++
      [Line.exact (boolText (Text.cmp .eq braces "{x}")) "2つの書き方の波括弧のエスケープが、同じ内容になること"] }

/--
`docs/tutorials/ja/advanced/strings.md` の「エスケープシーケンスとraw文字列」の例。
注釈は、`"\x41"` が `"A"`、`"\u00e9"` が `"é"`、`"\U0001F600"` が `"😀"` だと書いている。
生成するプログラムは、表示できない文字をこの3つの書き方で書くので、書き方そのものも確かめる。
-/
def tutorialEscape : ExecCase :=
  let all := Text.concat (Text.concat "A" "é") "😀"
  { name := "tutorial_escape_concat"
    decls := Display.text.decls
    body := [
      "string a = \"\\x41\";",
      "string e = \"\\u00e9\";",
      "string g = \"\\U0001F600\";",
      "string all = a + e + g;",
      "show_text(all);",
      "bool same = all == \"Aé😀\";",
      "println(\"{same}\");" ]
    expect := Display.text.lines "a + e + g" all ++
      [Line.exact (boolText (Text.cmp .eq all "Aé😀")) "エスケープで書いた文字列と、そのまま書いた文字列の =="] }

/--
`docs/tutorials/ja/basics/control-flow.md` の「switch文」の、判別式が文字列の例。
同じ節は、文字列の `switch` が、内容の比較を上から順に行う形になり、`case` の値には文字列リテラルだけを書けるとしている。
期待する値は、`case` のリテラルと内容が同じかどうかを、上から順に `Text.cmp .eq` で調べて求める。
-/
def tutorialSwitch : ExecCase :=
  let arms := [("alpha", "a"), ("beta", "b")]
  let classify := fun (s : String) => ((arms.find? fun (k, _) => Text.cmp .eq s k).map (·.2)).getD "other"
  let values := ["alpha", "beta", "", "gamma", "alph", "alphaa", "Alpha", "bet", "betaa", "alpha\x00", "beta\x00x", "\x00"]
  let built := build "zb" values
  { name := "tutorial_switch_text"
    imports := built.imports
    decls := [
      "string classify(string s) { switch (s) { case(\"alpha\") { return \"a\"; } case(\"beta\") { return \"b\"; } else { return \"other\"; } } return \"\"; }" ]
    body := built.prelude ++ [
      s!"string[{values.length}] vs = [{", ".intercalate built.exprs}];",
      s!"for (int i = 0; i < {values.length}; i++) \{",
      "    println(\"class={classify(vs[i])}\");",
      "}",
      "string head = \"al\";",
      "string joined = head + \"pha\";",
      "println(\"class={classify(joined)}\");" ]
    expect := (values.map fun v => Line.exact s!"class={classify v}" s!"classify({lit v})") ++
      [Line.exact s!"class={classify (Text.concat "al" "pha")}" "classify(head + \"pha\")"] }

/-- チュートリアルの例の検査 -/
def exampleCases : List ExecCase := [
  tutorialCompare, tutorialOrder, tutorialPart, tutorialLiteral, tutorialKey, tutorialLoop, tutorialPath, tutorialBrace, tutorialEscape,
  tutorialSwitch ]

-- 注釈の値と、定義で計算した値が合う
#guard Text.cmp .eq "abc" "abc" && Text.cmp .ne "abc" "def"
-- エスケープの例の注釈の値（`"\u00e9"` は `len=1`、`byte_len=2`）
#guard Text.len "é" == 1 && Text.byteLen "é" == 2 && Text.codepoints "A" == [0x41] && Text.codepoints "😀" == [0x1F600]
#guard tutorialOrder.expect.map (·.text) == ["false true false true", "true true false false", "false false true true"]
#guard (tutorialLoop.expect.map (·.text)).head? ==
  some "v=[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35,36,37,38,39,40,41,42,43,44,45,46,47,48,49,]"
#guard tutorialPath.expect.map (·.text) == ["status=200", "status=404", "status=404", "status=404", "status=404"]
#guard (tutorialBrace.expect.map (·.text)).take 2 == ["len=7 blen=7", "b=91"]
#guard tutorialSwitch.expect.map (·.text) == [
  "class=a", "class=b", "class=other", "class=other", "class=other", "class=other", "class=other", "class=other", "class=other",
  "class=other", "class=other", "class=other", "class=a" ]
#guard tutorialSwitch.body.take 4 == [
  "utiny[] zb9 = [97, 108, 112, 104, 97, 0];", "utiny[] zb10 = [98, 101, 116, 97, 0, 120];", "utiny[] zb11 = [0];",
  "string[12] vs = [\"alpha\", \"beta\", \"\", \"gamma\", \"alph\", \"alphaa\", \"Alpha\", \"bet\", \"betaa\", from_bytes(zb9), from_bytes(zb10), from_bytes(zb11)];" ]

end CmVerify.Items.Cm.Op12
