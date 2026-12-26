import CmVerify.Items.Cm.Life09.Known

/-!
# 解放が早すぎないことの検査

所有権が移動した値（変数、構造体のフィールド、配列とスライスの要素、戻り値など）が、文の終わりや再代入で解放されていないことを確かめる。
値を作った後で、同じ大きさの領域をたくさん確保してから、値の全体を出力する（解放された領域は、別の内容で埋まる）。
-/

namespace CmVerify.Items.Cm.Life09

open CmVerify.Gen
open CmVerify.Spec

/-- 解放された領域を、別の内容で埋める関数（確保した値は、関数が終わるまで使い続ける） -/
def churnDecls : List String := [
  "int life_nine(int v) { return 9; }",
  "\n".intercalate [
    "long life_churn(string a) {",
    "    string[] fill = [];",
    "    int[] b = [9, 9, 9, 9, 9];",
    "    int[][] rows = [];",
    "    for (int i = 0; i < 40; i++) {",
    "        fill.push(\"#\" + a);",
    "        fill.push(\"##\" + a);",
    "        fill.push(\"#\" + a + a);",
    "        rows.push(b.map(life_nine));",
    "        int[] w = b.map(life_nine);",
    "        fill.push(w[0] + a);",
    "    }",
    "    return fill.len() as long + rows.len() as long;",
    "}" ] ]

/-- 値を作る文、値を出力する文、出力されるはずの行から、検査を作る -/
def keepCase (name : String) (make : List String) (shows : List String) (expect : List String) (decls : List String := []) (imports : List String := []) : ExecCase :=
  { name := s!"keep_{name}", imports
    decls := sliceFns ++ churnDecls ++ decls
    body := [s!"string a = \"{base}\";"] ++ make ++ ["long filled = life_churn(a);"] ++ shows ++ ["println(\"{filled}\");"]
    expect := (expect.map (Line.exact · "残した値")) ++ [Line.exact "200" "埋めた領域の数"] }

/-- 整数のスライス `xs` の全体を出力する文 -/
def showInts (xs : String) : List String := [s!"for (int x in {xs}) \{ println(x); }"]

def keepCases : List ExecCase := [
  keepCase "local" ["string s = a + \"1\";"] ["println(s);"] [base ++ "1"],
  keepCase "local_int" ["int n = -42;", "string s = a + n;"] ["println(s);"] [base ++ "-42"],
  keepCase "local_ternary" ["bool c = a.len() == 64;", "string s = c ? (a + \"1\") : (a + \"2\");"] ["println(s);"] [base ++ "1"],
  keepCase "local_ternary_borrowed" ["bool c = a.len() == 1;", "string b = a + \"b\";", "string s = c ? (a + \"1\") : b;", "long k = (c ? (a + \"1\") : b).len() as long;"]
    ["println(s);", "println(b);", "println(k);"] [base ++ "b", base ++ "b", "65"],
  keepCase "slice_element" ["string[] rows = [];", "for (int i = 0; i < 3; i++) { rows.push(a + i); }"] ["for (int i = 0; i < 3; i++) { println(rows[i]); }"] [base ++ "0", base ++ "1", base ++ "2"],
  keepCase "slice_literal" ["string[] rows = [a + \"0\", a + \"1\"];"] ["println(rows[0]);", "println(rows[1]);"] [base ++ "0", base ++ "1"],
  keepCase "array_element" ["string[2] rows = [a + \"0\", \"\"];", "rows[1] = a + \"1\";"] ["println(rows[0]);", "println(rows[1]);"] [base ++ "0", base ++ "1"],
  keepCase "field" ["LifeRec r = LifeRec{s: a + \"f\", k: 1};", "LifeRec q = LifeRec{s: \"\", k: 2};", "q.s = a + \"g\";"] ["println(r.s);", "println(q.s);"] [base ++ "f", base ++ "g"] ["struct LifeRec { string s; int k; }"],
  keepCase "method_borrowed" ["LifeNamed r = LifeNamed{s: a + \"f\", k: 1};", "long k = r.name().len() as long;"] ["println(r.s);", "println(k);"] [base ++ "f", "65"]
    ["struct LifeNamed { string s; int k; }", "impl LifeNamed { string name() { return self.s; } }"],
  keepCase "returned_argument" ["string s = life_same(a + \"z\");"] ["println(s);"] [base ++ "z"] ["string life_same(string s) { return s; }"],
  keepCase "returned_local" ["string s = life_appended(a, 3);"] ["println(s);"] [base ++ "!xxx"]
    ["string life_appended(string a, int n) { string s = a + \"!\"; for (int i = 0; i < n; i++) { s = s + \"x\"; } return s; }"],
  keepCase "parameter_reassigned" ["string b = a + \"b\";", "string s = life_grown(b);"] ["println(b);", "println(s);"] [base ++ "b", base ++ "bxx"]
    ["string life_grown(string s) { s = s + \"x\"; s = s + \"x\"; return s; }"],
  keepCase "alias" ["string s = a + \"1\";", "string old = s;", "s = a + \"2\";", "s = s + \"3\";"] ["println(old);", "println(s);"] [base ++ "1", base ++ "23"],
  keepCase "alias_in_slice" ["string s = a + \"1\";", "string[] rows = [];", "rows.push(s);", "s = a + \"2\";", "rows.push(s);", "s = a + \"3\";"]
    ["println(rows[0]);", "println(rows[1]);", "println(s);"] [base ++ "1", base ++ "2", base ++ "3"],
  keepCase "alias_in_branch" ["string s = a + \"1\";", "string old = \"\";", "for (int i = 0; i < 4; i++) { if (i == 2) { old = s; } s = a + i; }"] ["println(old);", "println(s);"] [base ++ "1", base ++ "3"],
  keepCase "literal_reassigned" ["string s = \"lit\";", "s = s + a;", "string r = s;", "s = \"lit\";", "s = s + \"y\";"] ["println(r);", "println(s);", "println(\"lit\");"] ["lit" ++ base, "lity", "lit"],
  keepCase "self_assigned" ["string s = a + \"1\";", "s = s;", "s = s + \"2\";"] ["println(s);"] [base ++ "12"],
  keepCase "swapped" ["string s = a + \"1\";", "string u = a + \"2\";", "string w = s;", "s = u;", "u = w;"] ["println(s);", "println(u);"] [base ++ "2", base ++ "1"],
  keepCase "captured" ["string s = a + \"c\";", "int*(int) f = (int x) => { return x + s.len() as int; };"] ["println(f(1));", "println(s);"] ["66", base ++ "c"],
  keepCase "payload" ["Option<string> o = Option::Some(a + \"p\");"] ["string s = o.unwrap_or(\"none\");", "println(s);"] [base ++ "p"],
  keepCase "reassigned_last" ["string s = a + \"!\";", "for (int i = 0; i < 50; i++) { s = a + i; }"] ["println(s);"] [base ++ "49"],
  keepCase "map_local" ["int[] xs = [1, 2, 3, 4, 5];", "int[] ys = xs.map(life_twice);"] (showInts "ys" ++ showInts "xs") ["2", "4", "6", "8", "10", "1", "2", "3", "4", "5"],
  keepCase "map_chain" ["int[] xs = [1, 2, 3, 4, 5];", "int[] ys = xs.map(life_twice).filter(life_big);"] (showInts "ys") ["4", "6", "8", "10"],
  keepCase "map_returned" ["int[] ys = life_doubled();"] (showInts "ys") ["2", "4", "6", "8", "10"] ["int[] life_doubled() { int[] xs = [1, 2, 3, 4, 5]; return xs.map(life_twice); }"],
  keepCase "map_field" ["int[] xs = [1, 2, 3, 4, 5];", "LifeBag b = LifeBag{items: xs.map(life_twice), k: 1};"] (showInts "b.items") ["2", "4", "6", "8", "10"] ["struct LifeBag { int[] items; int k; }"],
  keepCase "map_ternary_borrowed" ["int[] xs = [1, 2, 3, 4, 5];", "bool c = a.len() == 1;", "long k = (c ? xs.map(life_twice) : xs).len() as long;"] (showInts "xs" ++ ["println(k);"]) ["1", "2", "3", "4", "5", "5"],
  keepCase "map_nested" ["int[] xs = [1, 2, 3, 4, 5];", "int[][] rows = [];", "rows.push(xs.map(life_twice));", "rows.push(xs.filter(life_big));"]
    ["println(\"{rows[0][0]} {rows[0][4]} {rows[1][0]} {rows[1][2]}\");"] ["2 10 3 5"],
  keepCase "clear_reuse" ["int[] xs = [];", "for (int i = 0; i < 5; i++) { xs.clear(); for (int k = 0; k < 6; k++) { xs.push(k + i); } }"] (showInts "xs") ["4", "5", "6", "7", "8", "9"],
  keepCase "builder" ["StringBuilder sb();", "sb.append(a + \"1\");", "string s = sb.to_string();", "sb.clear();", "sb.append(\"next\");", "string u = sb.to_string();"] ["println(s);", "println(u);"]
    [base ++ "1", "next"] [] ["std::strings::StringBuilder"] ]

end CmVerify.Items.Cm.Life09
