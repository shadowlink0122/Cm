import CmVerify.Items.Cm.Builtin03.Script

/-!
# CM-BUILTIN-03 の、レシーバの形、戻り値の使い方、文書の例

- `receiver_`: レシーバの式の形（変数の置き場所、要素、フィールド、呼び出しの結果など）ごとに、全てのメソッドを1回ずつ呼ぶ
- `use_`: 戻り値を、条件、添字、実引数、フィールド、要素などに直接使う形と、自分から作った値を自分へ代入し直す形
- `law_`: メソッドの戻り値を組み合わせて、元の文字列に戻す計算
- `example_`: 文書の例を、書かれたとおりの式で確かめる
-/

namespace CmVerify.Items.Cm.Builtin03

open CmVerify.Gen
open CmVerify.Spec

/-! ## レシーバの形 -/

/-- 式 `e` をレシーバにして、全てのメソッドを1回ずつ呼ぶ文（`é` を1つだけ含む、3文字以上の値に使う。`e[i]` の形は、`index_` の検査で別に確かめる） -/
def everyCall (e : String) : List String :=
  bind [("uint", s!"{e}.len()"), ("uint", s!"{e}.byte_len()"), ("int", s!"{e}.charAt(1) as int"), ("int", s!"{e}.at(2) as int"), ("uint", s!"{e}.codepoint_at(1)"), ("int", s!"{e}.byte_at(2)"),
    ("int", s!"{e}.first() as int"), ("int", s!"{e}.last() as int"), ("int", s!"{e}.indexOf(\"é\")"), ("bool", s!"{e}.contains(\"é\")"), ("bool", s!"{e}.startsWith(\"é\")"), ("bool", s!"{e}.endsWith(\"é\")")] ++
  [s!"show(\"upper\", {e}.toUpperCase(), true);", s!"show(\"lower\", {e}.toLowerCase(), true);", s!"show(\"trim\", {e}.trim(), true);", s!"show(\"part\", {e}.substring(1, 3), true);", s!"show(\"slice\", {e}[1:], true);",
    s!"show(\"swap\", {e}.replace(\"é\", \"<>\"), true);", s!"show(\"twice\", {e}.repeat(2), true);", s!"uint[] cs = {e}.chars();", "println(\"{cs.len()} {cs[2]}\");", "int sum = 0;", s!"for (char ch in {e}) \{ sum = sum * 3 + (ch as int); }", out "sum", s!"show(\"same\", {e}, true);"]

/-- `everyCall` が出力する行 -/
def everyLines (v : String) : List String :=
  let yes := fun (o : Option Bool) => o.getD false
  [s!"{Text.len v} {Text.byteLen v} {StringOps.charAt v 1} {StringOps.charAt v 2} {StringOps.codepointAt v 1} {StringOps.byteAt v 2} {StringOps.first v} {StringOps.last v} {(StringOps.indexOf v "é").getD (-2)} {yes (StringOps.contains v "é")} {yes (StringOps.startsWith v "é")} {yes (StringOps.endsWith v "é")}",
    shown "upper" (StringOps.upper v) true, shown "lower" (StringOps.lower v) true, shown "trim" (StringOps.trim v) true, shown "part" (StringOps.substring v 1 3) true, shown "slice" (StringOps.drop v 1) true,
    shown "swap" ((StringOps.replace v "é" "<>").getD "") true, shown "twice" ((StringOps.repeated v 2).getD "") true, s!"{Text.len v} {StringOps.codepointAt v 2}", toString ((Text.utf8 v).foldl (fun acc b => acc * 3 + b) 0), shown "same" v true]

/-- レシーバの形1つ（名前、宣言、前の文、式、値） -/
def receiver (tag : String) (decls pre : List String) (e v : String) (imports : List String := []) : ExecCase :=
  written s!"receiver_{tag}" (showDecls ++ decls) (pre ++ everyCall e) (everyLines v) imports

/-- メソッドの本体で、`self` のフィールドをレシーバにする形 -/
def selfReceiver : ExecCase :=
  written "receiver_self" (showDecls ++ ["struct Tag { int id; string name; }", "\n".intercalate (["impl Tag {", "    void run() {"] ++ (everyCall "self.name").map ("        " ++ ·) ++ ["    }", "}"])])
    ["Tag t = {id: 1, name: \" sélf\"};", "t.run();"] (everyLines " sélf")

/-- 仮引数をレシーバにする形 -/
def paramReceiver : ExecCase :=
  written "receiver_param" (showDecls ++ ["void take(string s) {\n    " ++ "\n    ".intercalate (everyCall "s") ++ "\n}"]) ["take(\"aéBc \");"] (everyLines "aéBc ")

/-- `->` でメソッドを呼ぶ形 -/
def arrowReceiver : ExecCase :=
  written "receiver_arrow" showDecls ["string s = \"qé U\";", "string* p = &s;", outAll ["p->len()", "p->byte_len()", "p->charAt(0) as int", "p->codepoint_at(1)", "p->byte_at(1)", "p->last() as int"],
      "show(\"upper\", p->toUpperCase(), true);", "show(\"part\", p->substring(1, 3), true);", "show(\"swap\", p->replace(\"é\", \"\"), true);"]
    ["4 5 113 233 195 85", shown "upper" "Qé U" true, shown "part" "é " true, shown "swap" "q U" true]

def receiverCases : List ExecCase := [
  receiver "literal" [] [] "\"aé Bc\"" "aé Bc",
  receiver "raw" [] [] "`aé\\Bc`" "aé\\Bc",
  receiver "const" [] ["const string s = \"cé X\";"] "s" "cé X",
  receiver "global" ["string label = \"glé \";"] [] "label" "glé ",
  receiver "global_const" ["const string LABEL = \"Lé-9\";"] [] "LABEL" "Lé-9",
  receiver "static" ["string next_word() {\n    static string word = \"wé\";\n    word = word + \"A\";\n    return word;\n}"] ["next_word();", "string s = next_word();"] "s" "wéAA",
  receiver "field" ["struct Tag { int id; string name; }"] ["Tag t = {id: 1, name: \"fé Y\"};"] "t.name" "fé Y",
  receiver "inner_field" ["struct Tag { int id; string name; }", "struct Card { bool on; Tag tag; string note; }"] ["Card c = {on: true, tag: {id: 1, name: \"iné\"}, note: \"zzz\"};"] "c.tag.name" "iné",
  receiver "pointer" [] ["string s = \"pé T\";", "string* p = &s;"] "(*p)" "pé T",
  receiver "pointer_field" ["struct Tag { int id; string name; }"] ["Tag t = {id: 1, name: \"ptré\"};", "Tag* p = &t;"] "p->name" "ptré",
  receiver "array" [] ["string[3] a = [\"x\", \"aré\", \"yy\"];"] "a[1]" "aré",
  receiver "slice" [] ["string[] a = [\"x\", \"slé Z\", \"yy\"];", "int k = 1;"] "a[k]" "slé Z",
  receiver "grid" [] ["string[2][2] g = [[\"a\", \"b\"], [\"c\", \"gré\"]];"] "g[1][1]" "gré",
  receiver "rows" [] ["string[][] g = [[\"a\"], [\"c\", \"rowé\"]];"] "g[1][1]" "rowé",
  receiver "global_array" ["string[2] words = [\"w\", \"gaé\"];"] [] "words[1]" "gaé",
  receiver "array_field" ["struct Page { int id; string[2] ends; string[] body; }"] ["Page p = {id: 1, ends: [\"[\", \"é ]\"], body: [\"b\"]};"] "p.ends[1]" "é ]",
  receiver "slice_field" ["struct Page { int id; string[2] ends; string[] body; }"] ["Page p = {id: 1, ends: [\"[\", \"]\"], body: [\"b\", \"bodyé\"]};"] "p.body[1]" "bodyé",
  receiver "call" ["string made(string a) { return a + \"é \"; }"] [] "made(\"Ca\")" "Caé ",
  receiver "method" ["struct Tag { int id; string name; }", "impl Tag {\n    string full() { return self.name + \"-é\"; }\n    static string base() { return \"baSé\"; }\n}"] ["Tag t = {id: 1, name: \"m\"};"] "t.full()" "m-é",
  receiver "static_method" ["struct Tag { int id; string name; }", "impl Tag {\n    string full() { return self.name + \"-é\"; }\n    static string base() { return \"baSé\"; }\n}"] [] "Tag::base()" "baSé",
  receiver "function_pointer" ["string made(string a) { return a + \"é \"; }"] ["string*(string) f = made;"] "f(\"Fp\")" "Fpé ",
  receiver "lambda" [] ["string*(string) f = (string a) => a.trim() + \"é.\";"] "f(\"  L \")" "Lé.",
  receiver "concat" [] ["string a = \"c+\";", "string b = \"é d\";"] "(a + b)" "c+é d",
  receiver "interpolation" [] ["int n = 42;", "string b = \"é\";"] "\"{n}{b}!\"" "42é!",
  receiver "ternary" [] ["string a = \"no\";", "string b = \"yésX\";", "bool c = false;"] "(c ? a : b)" "yésX",
  receiver "chain" [] ["string s = \"  Ché n  \";"] "s.trim().toUpperCase()" "CHé N",
  receiver "part" [] ["string s = \"0123é567\";"] "s[2:6]" "23é5",
  receiver "payload" ["enum Item { Word(string), Stop }"] ["Item w = Item::Word(\"pay é\");", "string s = match (w) { Item::Word(v) => v, Item::Stop => \"\" };"] "s" "pay é",
  receiver "generic" ["struct Box<T> { int id; T value; }"] ["Box<string> b = {id: 1, value: \"boé X\"};"] "b.value" "boé X",
  receiver "first" [] ["string[] a = [\"firé\", \"x\"];"] "a.first()" "firé",
  receiver "alias" ["typedef Text = string;"] ["Text t = \"al é\";"] "t" "al é",
  receiver "alias_element" ["typedef Text = string;"] ["Text[] ts = [\"x\", \"alté\"];"] "ts[1]" "alté",
  receiver "alias_field" ["typedef Text = string;", "struct Note { int id; Text text; }"] ["Note m = {id: 1, text: \"alfé \"};"] "m.text" "alfé ",
  receiver "option" [] ["Option<string> o = Option::Some(\"opé T\");"] "o.unwrap_or(\"none\")" "opé T" ["std::core::*"],
  selfReceiver, paramReceiver, arrowReceiver ]

/-- `e[i]` と `e[a:b]` を、レシーバの式の形ごとに読む検査（`string` の配列とスライスの要素に続けて添字を書く形は、`Odd.lean` にある） -/
def indexReceivers : ExecCase :=
  written "receiver_index" ["struct Tag { int id; string name; }", "string mark = \"glé\";", "string made(string a) { return a + \"é \"; }"]
    ["string s = \"pqr\";", "string* p = &s;", "Tag[2] tags = [{id: 1, name: \"ab\"}, {id: 2, name: \"cdé\"}];", "Tag* q = &tags[1];", "string[] xs = [\"firé\", \"x\"];", "bool no = false;", "int k = 1;",
      outAll ["s[k] as int", "(*p)[k] as int", "tags[k].name[k] as int", "q->name[k] as int", "mark[k] as int", "made(s)[k] as int", "s.toUpperCase()[k] as int", "(s + mark)[4] as int", "(no ? s : mark)[0] as int", "s[k:][k] as int", "xs.first()[k] as int"],
      outAll ["s[k:]", "(*p)[k:]", "tags[k].name[k:]", "q->name[k:]", "mark[k:]", "made(s)[k:4]", "s.toUpperCase()[k:]", "(s + mark)[k:4]", "(no ? s : mark)[:k]", "xs[0][k:]", "xs.first()[k:]"],
      "char lone = \"literal\"[2];", "string cut = \"literal\"[1:4];", outAll ["lone", "cut"]]
    ["113 113 100 100 108 113 81 108 103 114 105", "qr qr dé dé lé qré QR qrg g iré iré", "t ite"]

/-! ## 戻り値の使い方 -/

def useCases : List ExecCase := [
  written "use_condition" [] ["string s = \"alpha beta\";", "if (s.startsWith(\"alpha\") && !s.endsWith(\"x\") && s.trim() == s) { println(\"yes\"); } else { println(\"no\"); }", "if (s.contains(\"z\") || s.len() > 20) { println(\"yes\"); } else { println(\"no\"); }",
    "int k = s.contains(\"beta\") ? s.indexOf(\"beta\") : 99;", out "k", out "s.len() == 10 && s.byte_len() == 10"] ["yes", "no", "6", "true"],
  written "use_argument" ["string glue(string a, int n, string b, bool c) { return \"{a}|{n}|{b}|{c}\"; }", "string same(string v) { return v; }"]
    ["string s = \" aé \";", out "glue(s.trim(), s.len() as int, s.toUpperCase(), s.contains(\\\"é\\\"))", "string t = same(same(s.trim() + \"!\").toUpperCase());", out "t"] ["aé|4| Aé |true", "Aé!"],
  written "use_return" ["string tidy(string s) { return s.trim(); }", "uint size_of_word(string s) { return s.trim().len(); }", "bool polite(string s) { return s.endsWith(\"please\"); }", "char initial(string s) { return s.charAt(0); }"]
    ["string a = tidy(\"  go \" + \"é \");", "uint n = size_of_word(\"  goé \");", "bool b = polite(\"now please\");", "char d = initial(\"Zé\");", out "a", outAll ["n", "b", "d"]] ["go é", "3 true Z"],
  written "use_field" ["struct SizedTag { int id; string name; uint size; }"] ["string s = \" tag-é \";", "SizedTag t = {id: 7, name: s.trim(), size: s.len()};", outAll ["t.id", "t.name", "t.size"], "t.name = t.name.toUpperCase();", "t.size = t.name.byte_len();", outAll ["t.id", "t.name", "t.size"], "t.name = t.name.replace(\"TAG\", \"x\") + t.name.substring(0, 1);", outAll ["t.id", "t.name", "s.len()"]]
    ["7 tag-é 7", "7 TAG-é 6", "7 x-éT 7"],
  written "use_element" [] ["string s = \"abcdé\";", "string[] xs = [s.substring(0, 2), s.toUpperCase()];", "xs.push(s.substring(3, 5));", "string[2] ys = [\"p\".repeat(2), s.slice(1, 2)];", "ys[1] = xs[2].replace(\"d\", \"D\");", "xs[0] = ys[0].repeat(2);", outAll ["xs.len()", "xs[0]", "xs[1]", "xs[2]", "ys[0]", "ys[1]"]]
    ["3 pppp ABCDé dé pp Dé"],
  written "use_index" [] ["string s = \"banana\";", "int[26] counts;", "for (int i = 0; i < 26; i++) { counts[i] = 0; }", "for (int i = 0; i < s.len() as int; i++) { counts[s.byte_at(i) - 97] += 1; }", outAll ["counts[0]", "counts[1]", "counts[13]", "counts[25]"],
    "int[4] table = [10, 20, 30, 40];", outAll ["table[s.indexOf(\\\"n\\\")]", "table[s.len() - 3]", "s[s.len() - 5]"]] ["3 1 2 0", "30 40 a"],
  written "use_switch" ["int kind(string s, int i) {\n    switch (s.charAt(i)) {\n        case ('a') { return 1; }\n        case ('+') { return 2; }\n        else { return 9; }\n    }\n    return 0;\n}"]
    ["string s = \"a+é\";", outAll ["kind(s, 0)", "kind(s, 1)", "kind(s, 2)", "kind(s, 3)"], "int m = match (s.indexOf(\"+\")) { 0 => 100, 1 => 200, _ => 300 };", out "m"] ["1 2 9 9", "200"],
  written "use_reassign" [] ["string s = \"  aXbXc  \";", "s = s.trim();", out "s", "s = s.substring(1, 4);", out "s", "s = s.toLowerCase() + s;", out "s", "s = s.repeat(2);", out "s", "for (int i = 0; i < 3; i++) { s = s.slice(1, s.len() as int - 1); }", out "s", "s = s.replace(s, \"\");", out "s.len()"]
    ["aXbXc", "XbX", "xbxXbX", "xbxXbXxbxXbX", "XbXxbx", "0"],
  written "use_shrink" [] ["string s = \"   é lead\";", "int n = 0;", "while (s.startsWith(\" \")) { s = s[1:]; n++; }", "println(\"{n} [{s}]\");", "while (s.len() > 2) { s = s.substring(0, s.len() - 1); }", "println(\"[{s}]\");", "string u = \"a-b-c-d\";", "n = 0;", "while (u.contains(\"-\")) { u = u.substring(0, u.indexOf(\"-\")) + u[u.indexOf(\"-\") + 1:]; n++; }", outAll ["n", "u"]]
    ["3 [é lead]", "[é ]", "3 abcd"],
  written "use_reverse" [] ["string s = \"aé😀z\";", "string r = \"\";", "for (int i = s.len() as int - 1; i >= 0; i--) { r = r + s.substring(i, i + 1); }", outAll ["r", "r.len()", "r.byte_len()"], "string q = \"\";", "for (int i = 0; i < s.len() as int; i++) { q = s[i:i + 1] + q; }", out "q == r"] ["z😀éa 4 8", "true"],
  written "use_compare" [] ["string s = \" Apple \";", "string t = \"apricot\";", outAll ["s.trim() == \\\"Apple\\\"", "s.toLowerCase().trim() < t", "s.trim().toUpperCase() != t.toUpperCase()", "t.charAt(0) == 'a'", "t.first() < t.last()", "s.byte_at(1) == 65"]] ["true true true true true true"],
  written "use_arithmetic" [] ["string s = \"héllo wörld\";", "uint extra = s.byte_len() - s.len();", "int twice = (s.len() as int) * 2 - 1;", "long wide = (s.byte_len() as long) * 1000000000;", "double half = (s.len() as double) / 2.0;", outAll ["extra", "twice", "wide", "half", "s.indexOf(\\\"w\\\") + 1", "-(s.len() as int)", "s.byte_at(0) + s.byte_at(1)"]]
    ["2 21 13000000000 5.5 7 -11 299"],
  written "use_concat" [] ["string s = \" a \";", "string r = s.trim() + \"-\" + s.toUpperCase() + s.repeat(2) + s.substring(1, 2) + \"é\".repeat(2);", "println(\"[{r}]\");", "r = r + s.trim();", "println(\"{r.len()} {r.byte_len()}\");"] ["[a- A  a  a aéé]", "15 17"],
  written "use_placeholder" [] ["string s = \" ab,é \";", "string mark = \",\";", "println(\"{s.trim()}|{s.len()}|{s.charAt(1)}|{s.indexOf(mark)}|{s.contains(mark)}|{s.substring(1, 3)}|{s[1:3]}|{s[2]}|{s.trim().toUpperCase().replace(mark, mark.repeat(3))}\");", "string kept = \"<{s.trim()}>{s.byte_len()}\";", out "kept"]
    ["ab,é|6|a|3|true|ab|ab|b|AB,,,é", "<ab,é>7"],
  written "use_defer" [] ["string s = \"ab\";", "{", "    defer println(\"{s.len()} {s.toUpperCase()}\");", "    s = s.repeat(2) + \"é\";", "    println(\"{s.len()}\");", "}", "s = \"\";", out "s.len()"] ["5", "5 ABABé", "0"],
  written "use_once" ["int texts = 0;", "int places = 0;", "string made() { texts++; return \"abcdefgh\"; }", "int place(int n) { places++; return n; }"]
    ["texts = 0;", "places = 0;", "string a = made().substring(place(1), place(3));", outAll ["a", "texts", "places"], "char b = made().charAt(place(4));", outAll ["b", "texts", "places"], "string c = made()[place(2):place(4)];", outAll ["c", "texts", "places"], "string d = made().repeat(place(2));", outAll ["d.len()", "texts", "places"],
      "int e = made().indexOf(made());", outAll ["e", "texts", "places"], "int n = 0;", "for (char ch in made()) { n++; }", "for (cp in made().chars()) { n++; }", outAll ["n", "texts", "places"], "string f = made().trim().toUpperCase();", outAll ["f", "texts"]]
    ["bc 1 2", "e 2 3", "cd 3 5", "16 4 6", "0 6 6", "16 8 6", "ABCDEFGH 9"],
  written "use_kept" [] ["string s = \"original é\";", "string a = s.substring(0, 4);", "string b = s.trim();", "string c = s.repeat(1);", "string d = s.replace(\"zz\", \"\");", "string e = s.toLowerCase();", "string f = s[:];", "string g = s;", "s = s.toUpperCase();", "println(\"{a}|{b}|{c}|{d}|{e}|{f}|{g}|{s}\");"]
    ["orig|original é|original é|original é|original é|original é|original é|ORIGINAL é"],
  written "use_many" [] ["string[] xs = [];", "for (int i = 0; i < 300; i++) { xs.push(\"item{i}é\".toUpperCase().substring(2, 9)); }", "int bad = 0;", "for (int i = 0; i < 300; i++) { if (xs[i] != \"EM{i}é\") { bad++; } }", outAll ["xs.len()", "bad", "xs[0]", "xs[299]"]] ["300 0 EM0é EM299é"],
  written "use_places" ["string label = \" Glé \";", "string grow() {\n    static string held = \"a\";\n    held = held.repeat(2).toUpperCase();\n    return held;\n}", "struct Tag { int id; string name; }", "impl Tag {\n    void tidy() { self.name = self.name.trim().toLowerCase(); }\n    uint size() { return self.name.len(); }\n}", "void shout(string* p) { *p = (*p).toUpperCase(); }"]
    ["label = label.trim();", outAll ["label", "label.len()"], "grow();", "grow();", out "grow()", "Tag t = {id: 1, name: \" TÉ É \"};", "t.tidy();", outAll ["t.name", "t.size()"], "string v = \"low é\";", "shout(&v);", out "v"] ["Glé 3", "AAAAAAAA", "tÉ É 4", "LOW é"],
  written "use_lambda" [] ["int*(string) size = (string q) => q.len() as int;", "string*(string) polish = (string q) => q.trim().toUpperCase();", "string outer = \"outer é\";", "int*(int) pick = (int k) => outer.codepoint_at(k) as int;", "int n = size(\"abc\" + \"é\");", "string t = polish(\"  z \");", outAll ["n", "t", "pick(1)", "pick(6)", "pick(7)"]] ["4 Z 117 233 0"],
  written "use_generic" ["<T> T keep(T v) { return v; }", "struct Box<T> { int id; T value; }"] ["string s = \"  bóx \";", "Box<string> b = {id: 1, value: s.trim()};", "string k = keep(s.substring(2, 4));", "uint n = keep(s.len());", outAll ["b.value", "k", "n", "keep(b.value.toUpperCase())"]] ["bóx bó 6 BóX"],
  written "use_chars" [] ["string s = \"héé→z\";", outAll ["s.chars().len()", "s.chars()[3]", "s.chars().indexOf(233)", "s.chars().includes(8594)", "s.chars().first()", "s.chars().last()"], "uint sum = s.chars().reduce((uint acc, uint c) => acc + c, 0);", out "sum", "uint[] back = s.chars().reverse();", outAll ["back[0]", "back[4]", "back.len()"], "uint[] none = \"\".chars();", "none.push(7);", outAll ["none.len()", "none[0]"]]
    ["5 8594 1 true 104 122", "9286", "122 104 5", "1 7"],
  written "use_nested" ["bool palindrome(string s) {\n    if (s.len() < 2) { return true; }\n    if (s.substring(0, 1) != s[-1:]) { return false; }\n    return palindrome(s.substring(1, s.len() - 1));\n}"]
    ["string s = \"a[bé]c\";", outAll ["s.substring(s.indexOf(\\\"[\\\") + 1, s.indexOf(\\\"]\\\"))", "s.indexOf(s.substring(2, 4))", "s.replace(s.substring(1, 5), s.toUpperCase())", "s.substring(1, 5).contains(s.slice(3, 4))"], outAll ["palindrome(\\\"été\\\")", "palindrome(\\\"a😀😀a\\\")", "palindrome(\\\"abca\\\")"]]
    ["bé 2 aA[Bé]Cc true", "true true false"] ]

/-! ## 元に戻す計算 -/

/-- 計算の検査に使う文字列 -/
def lawSamples : List Sample := samples.filter fun s => ["mixed", "space", "nul", "zigzag", "cased", "edges"].contains s.tag

/-- 文字列 `s` から、期待する行を求める計算（位置ごとの一致の数と、`==` の結果） -/
def lawCase (s : Sample) : ExecCase :=
  let n := Text.len s.text
  let (pre, e) := source s.text
  written s!"law_{s.tag}" [
      "int splits(string s) {\n    int hits = 0;\n    for (int k = 0; k <= s.len() as int; k++) { if (s[:k] + s[k:] == s && s.substring(0, k).len() + s.substring(k, s.len()).len() == s.len()) { hits++; } }\n    return hits;\n}",
      "bool rebuilt(string s) {\n    string r = \"\";\n    for (int i = 0; i < s.len() as int; i++) { r = r + s.substring(i, i + 1); }\n    utiny[] bytes = [];\n    for (int i = 0; i < s.byte_len() as int; i++) { bytes.push(s.byte_at(i) as utiny); }\n    return r == s && from_bytes(bytes) == s;\n}",
      "int found(string s) {\n    int hits = 0;\n    for (int i = 0; i < s.len() as int; i++) {\n        string t = s.substring(i, i + 2);\n        int k = s.indexOf(t);\n        if (k >= 0 && k <= i && s.substring(k, k + t.len() as int) == t && s.contains(t)) { hits++; }\n    }\n    return hits;\n}",
      "bool folded(string s) { return s.toUpperCase().toLowerCase() == s.toLowerCase() && s.repeat(3) == s + s + s && (\" \" + s.trim() + \"\\t\").trim() == s.trim(); }"]
    (pre ++ [s!"string s = {e};", outAll ["splits(s)", "rebuilt(s)", "found(s)", "folded(s)"]]) [s!"{n + 1} true {n} true"]

/-! ## 文書の例 -/

def exampleCases : List ExecCase := [
  written "example_length" [] ["string ascii = \"hello\";", "println(ascii.len());", "println(ascii.byte_len());", "string ja = \"こんにちは\";", "println(ja.len());", "println(ja.byte_len());", "string emoji = \"😀🚀\";", "println(emoji.len());", "println(emoji.byte_len());"] ["5", "5", "5", "15", "2", "8"],
  written "example_index" [] ["string s = \"あいうえお\";", "println(s.indexOf(\"うえ\"));", "println(s.indexOf(\"か\"));"] ["2", "-1"],
  written "example_loops" [] ["string s = \"aé😀\";", "for (char ch in s) { println(ch as int); }", "for (cp in s.chars()) { println(cp); }"] ["97", "195", "169", "240", "159", "152", "128", "97", "233", "128512"],
  written "example_methods" [] ["string str = \"Hello, World!\";", "int len = str.len();", "char first = str.charAt(0);", "string sub1 = str.substring(0, 5);", "int pos = str.indexOf(\"World\");", "string upper = str.toUpperCase();", "string lower = str.toLowerCase();", "string trimmed = \"  text  \".trim();", "bool starts = str.startsWith(\"Hello\");", "bool ends = str.endsWith(\"!\");",
      "bool contains = str.contains(\"World\");", "string repeated = \"Ha\".repeat(3);", "string replaced = str.replace(\"World\", \"Cm\");", "println(\"{len}|{first}|{sub1}|{pos}|{upper}|{lower}|{trimmed}|{starts}|{ends}|{contains}|{repeated}|{replaced}\");"]
    ["13|H|Hello|7|HELLO, WORLD!|hello, world!|text|true|true|true|HaHaHa|Hello, Cm!"],
  written "example_rules" [] ["string padded = \" \\t\\v\\f hi \\r\\n\";", "println(\"[{padded.trim()}]\");", "string nbsp = \"\\u00a0x\";", "println(nbsp.trim().len());", "string ascii = \"Hello\";", "println(\"{ascii.first()}{ascii.last()}\");", "string mixed = \"abあ\";", "char tail = mixed.last();", "println(tail as int);", "println(mixed.codepoint_at(mixed.len() - 1));",
      -- NULを含むリテラルは、置かれる番地によって途中で切れることがあるので（`CM-OP-12` で確かめる）、同じ値を実行時に作る
      "utiny[] bytes = [65, 0, 66];", "string nul = from_bytes(bytes);", "string lower = nul.toLowerCase();", "string joined = \"<{nul}>\";", "println(\"{lower.byte_len()} {joined.byte_len()}\");"] ["[hi]", "2", "Ho", "0", "12354", "3 5"] [Op12.fromBytesImport],
  written "example_slices" [] ["string s = \"Hello, World!\";", "string sub1 = s[0:5];", "string sub2 = s[7:12];", "string tail = s[7:];", "string head = s[:5];", "string copy = s[:];", "string last3 = s[-3:];", "println(\"{sub1}|{sub2}|{tail}|{head}|{copy}|{last3}\");"] ["Hello|World|World!|Hello|Hello, World!|ld!"],
  written "example_escapes" [] ["string a = \"\\x41\";", "string e = \"\\u00e9\";", "string g = \"\\U0001F600\";", "string path = `C:\\path\\n`;", "string tick = `a\\`b`;", "println(\"{a} {a.len()} {e.len()} {e.byte_len()} {g.codepoint_at(0)} {path.len()} {path.indexOf(`\\\\n`)} {tick} {tick.len()}\");"] ["A 1 1 2 128512 9 7 a`b 3"] ]

def formBatches : List Batch := [
  { name := "receiver", cases := receiverCases ++ [indexReceivers] },
  { name := "use", cases := useCases },
  { name := "law", cases := lawSamples.map lawCase },
  { name := "example", cases := exampleCases }]

end CmVerify.Items.Cm.Builtin03
