import CmVerify.Items.Cm.Life09.Places

/-!
# 今の `cm` で、使用量が増え続ける形の検査

`edge_` と `equal_` は、それぞれを1つのまとまりにし、ほかは、検査ごとに別のまとまり（別のプログラム）にする。

- 名前を付けた文字列のローカル変数（`named_`）
- リテラルも入る文字列の変数の、旧い値（`mixed_`）
- 補間の結果と、補間の途中で作る文字列（`interp_`）
- `print`、`eprint`、`eprintln` の実引数に書いた一時の値（`print_`、`eprint_`、`eprintln_`）
- `StringBuilder` の `to_string()` が返した一時の値（`builder_`）
- `for` の更新式の中の一時の値（`update_`）と、`?` で抜ける文の中の一時の値（`question_`）
- `map` と `filter` の結果に、`first()` か `last()` を呼ぶ形（`edge_`）と、`==` か `!=` で比べる形（`equal_`）
-/

namespace CmVerify.Items.Cm.Life09

open CmVerify.Gen
open CmVerify.Spec

/-- 文字列を返す関数（この関数の中では、変数に入れない） -/
def makeDecl : String := "string life_make(string a) { return a + a; }"

def namedForms : List Form := [
  { name := "named_loop", body := ["string s = a + a;", "t = t + s.len() as long;"], fates := [.named], gain := fun _ => 128 },
  { name := "named_function", decls := ["long life_named(string a) { string s = a + a; return s.len() as long; }"]
    body := ["t = t + life_named(a);"], fates := [.named], gain := fun _ => 128 },
  { name := "named_result", decls := [makeDecl], body := ["string s = life_make(a);", "t = t + s.len() as long;"], fates := [.named], gain := fun _ => 128 },
  { name := "named_block", body := ["if (i % 2 == 0) { string s = a + i; t = t + s.len() as long; }"], fates := [.temp, .named], gain := fun i => if i % 2 == 0 then 64 + digits i else 0 } ]

def mixedForms : List Form := [
  { name := "mixed_outer", pre := ["string s = \"\";"], body := ["s = a + a;"], post := ["t = s.len() as long;"], fates := [.overwrittenMixed], last := fun _ => 128 },
  { name := "mixed_append", body := ["string s = \"x\";", "s = s + a;", "t = t + s.len() as long;"], fates := [.named], gain := fun _ => 65 } ]

def interpForms : List Form := [
  { name := "interp_int", body := ["t = t + \"n={i}\".len() as long;"], fates := [.interp], gain := fun i => 2 + digits i },
  { name := "interp_string", body := ["long k = \"{a}!\".len() as long;", "t = t + k;"], fates := [.interp], gain := fun _ => 65 },
  { name := "interp_two", body := ["t = t + \"{a}-{i}\".len() as long;"], fates := [.interp, .interp], gain := fun i => 65 + digits i },
  { name := "interp_compare", body := ["bool k = \"{i}\" == \"5\";", "if (k) { t = t + 1; }"], fates := [.interp], gain := fun i => one (i == 5) },
  { name := "interp_concat", body := ["t = t + (a + \"{i}\").len() as long;"], fates := [.interp, .temp], gain := fun i => 64 + digits i },
  { name := "interp_reassign", pre := ["string s = \"{a}!\";"], body := ["s = \"{a}{i % 10}\";"], post := ["t = s.len() as long;"], fates := [.interp, .overwritten], last := fun _ => 65 },
  Form.brief { name := "interp_println", body := ["println(\"n={i}\");"], fates := [.interp], says := fun i => ["n=" ++ toString i] } ]

def printForms : List Form := [
  Form.brief { name := "print_concat", imports := ["std::io::print"], body := ["print(a + \"\\n\");"], fates := [.temp], says := fun _ => [base] },
  Form.brief { name := "print_int", imports := ["std::io::print"], body := ["print(a + i);", "println(\"\");"], fates := [.temp, .temp], says := fun i => [base ++ toString i] },
  -- 標準エラー出力の内容は、枠組みが照合しないので、使用量だけを確かめる
  Form.brief { name := "eprint_concat", imports := ["std::io::eprint"], body := ["eprint(a + \"\\n\");"], fates := [.temp] },
  Form.brief { name := "eprintln_concat", imports := ["std::io::eprintln"], body := ["eprintln(a + \"x\");"], fates := [.temp] } ]

def builderForms : List Form := [
  { ownedForm "builder_len" ["t = t + sb.to_string().len() as long;"] (fun _ => 64) [] ["StringBuilder sb();", "sb.append(a);"] with fates := [.temp] },
  { (ownedForm "builder_println" ["println(sb.to_string());"] (fun _ => 0) [] ["StringBuilder sb();", "sb.append(a);"]).brief with fates := [.temp], says := fun _ => [base] } ]

def exitForms : List Form := [
  { name := "update_for", body := ["for (long j = 0; j < 256; j += (a + a).len() as long) { t = t + 1; }"], fates := [.update], gain := fun _ => 2 },
  { name := "question_err", decls := questionDecls, body := questionBody "i % 2 == 0", fates := [.temp], gain := fun i => if i % 2 == 0 then 1 else 128 } ]

/-- 検査ごとに、別のまとまりにする形 -/
def growingForms : List Form := namedForms ++ mixedForms ++ interpForms ++ printForms ++ builderForms ++ exitForms

/-- `first()` と `last()` を、`int`、`uint`、`long`、`ulong` のほかの型の要素に呼ぶ形 -/
def edgeGrowing : List Form := edgeForms "edge" ["tiny", "utiny", "short", "ushort", "float", "double", "char", "bool"] ++ [
  sliceForm "edge_first_filter" ["double v = xs.filter((double x) => x > 2.0).first();", "if (v == 2.5) { t = t + 1; }"] (fun _ => 1) 1 ["double[] xs = [1.5, 2.5, 3.5];"] ]

/-- スライスの一時の値を比べる形 -/
def equalForms : List Form := [
  sliceForm "equal_left" ["bool k = xs.map((int x) => x) == xs;", "if (k) { t = t + 1; }"] fun _ => 1,
  sliceForm "equal_right" ["bool k = xs == xs.map((tiny x) => x);", "if (k) { t = t + 1; }"] (fun _ => 1) 1 ["tiny[] xs = [-5, 2, 3];"],
  sliceForm "equal_not" ["bool k = xs.map((double x) => x + 1.0) != xs;", "if (k) { t = t + 1; }"] (fun _ => 1) 1 ["double[] xs = [1.5, 2.5, 3.5];"],
  sliceForm "equal_both" ["bool k = xs.map((long x) => x) == xs.filter((long x) => x > 0);", "if (k) { t = t + 1; }"] (fun _ => 1) 2 ["long[] xs = [1, 2, 5000000001];"] ]

end CmVerify.Items.Cm.Life09
