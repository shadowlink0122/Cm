import CmVerify.Items.Cm.Builtin02.Extras

/-!
# CM-BUILTIN-02 の、今の `cm` で誤る形

- 表の組（メソッド、コールバックの書き方、要素の型）のうち、`Script.lean` で外した組の代表
- `result_`: `map` のコールバックが、要素の型と違う型を返す形
- `small_`: 16バイト以下の構造体、固定長配列、ユニオンをキャプチャする形
- `alias_`: 要素の型を `typedef` の別名で書いた並び
- `filtered_`: `filter` の結果を、型を書かない変数、for-in、三項演算子で直接使う形
- `acc_`: 型検査が受理しないか、要素の幅に切り詰められるアキュムレータ

ゴミの値を読む形は、正しい値と偶然に同じにならない値を選んだ。
-/

namespace CmVerify.Items.Cm.Builtin02

open CmVerify.Gen
open CmVerify.Gen.Elements
open CmVerify.Spec

/-- 表の組の検査（要素の型、コールバックの書き方、メソッド） -/
def pairCases (ps : List (String × Style × Method)) : List ExecCase := ps.map fun (ty, s, m) => methodCase ((kinds.find? (·.ty == ty)).getD int) s m

/-- 要素の並び `[3, -1, 7]` -/
def three : String := "int[] xs = [3, -1, 7];"

/-- `map` が、要素の型と違う型の並びを返す形（読む位置は、4バイトの要素が3つの領域の中に収まるものにする） -/
def resultCase (tag ty body show' line : String) : ExecCase := written s!"result_{tag}" [] [three, s!"{ty}[] r = xs.map({body});", out "r.len()", show'] ["3", line]

/-- `bool` を返す形（`bool` の戻り値の上位のビットは決まっていないので、4バイトの並びとして書かれた領域のうち、2番目の結果の最下位のバイトを読む） -/
def resultBool : ExecCase := written "result_bool" [] ["int[] xs = [3, -1, 7, 8, 9];", "bool[] r = xs.map((int x) => x > 2);", out "r.len()", out "r[4]"] ["5", "true"]

def resultCases : List ExecCase := [
  resultCase "long" "long" "(int x) => (x as long) + (5000000000 as long)" (out "r[0]") "5000000003",
  resultCase "double" "double" "(int x) => (x as double) * 0.5" (out "r[0] == 1.5") "true",
  resultBool]

/-- 16バイト以下の値をキャプチャする形 -/
def smallCase (tag : String) (decls : List String) (pre use : String) : ExecCase :=
  written s!"small_{tag}" (int.decls ++ decls) [pre, three, outInts s!"xs.map((int x) => x + {use})"] [ints [8, 4, 12]]
def smallCases : List ExecCase := [
  smallCase "pair" ["struct Pair { int x; int y; }"] "Pair k = Pair{x: 2, y: 3};" "(k.x + k.y)",
  smallCase "longs" ["struct Longs { long a; long b; }"] "Longs k = Longs{a: 2, b: 3};" "((k.a + k.b) as int)",
  written "small_self" (int.decls ++ ["struct Bag { int[] items; int limit; }", "impl Bag {\n    int[] shifted() { return self.items.map((int x) => x + self.limit); }\n}"])
    ["Bag b = Bag{items: [3, -1, 7], limit: 70005};", outInts "b.shifted()"] [ints [70008, 70004, 70012]]]

/-- 要素の型を別名で書いた並び -/
def aliasCases : List ExecCase := [
  written "alias_filter" ["typedef Id = long;"] ["Id[] xs = [4294967301, 5, 7];", out "xs.filter((Id x) => x > 5).len()"] ["2"],
  written "alias_find" ["typedef Id = long;"] ["Id[] xs = [4294967301, 5, 7];", "Id v = xs.find((Id x) => x == 7);", out "v"] ["7"]]

/-- `filter` などの結果を、スライスの型を書かずに使う形 -/
def filteredCases : List ExecCase := [
  written "filtered_auto" [] [three, "auto ys = xs.filter((int x) => x > 0);", out "ys.len()"] ["2"],
  written "filtered_forin" [] [three, "for (int x in xs.filter((int v) => v > 0)) { println(\"{x}\"); }"] ["3", "7"],
  written "filtered_ternary" int.decls [three, "bool c = true;", "int[] ys = c ? xs.filter((int v) => v > 0) : xs;", outInts "ys"] [ints [3, 7]]]

/-- 要素と同じ狭い型のアキュムレータ -/
def sameCase (ty : String) : ExecCase := written s!"acc_same_{ty}" [] [s!"{ty}[] xs = [10, 20, 30];", s!"{ty} r = xs.reduce(({ty} acc, {ty} x) => (acc + x) as {ty}, 1);", out "r"] ["61"]

/-- 合計が、要素の型の範囲を超える `reduce`（キャプチャのあるラムダ） -/
def totalCase (ty xs : String) (total : Nat) : ExecCase :=
  written s!"acc_total_{ty}" [] ["int extra = 0;", s!"{ty}[] xs = {xs};", s!"int r = xs.reduce((int acc, {ty} x) => acc + x + extra, 0);", out "r"] [toString total]

/-- 実行はできて、値だけが誤る形 -/
def wrongCases : List ExecCase :=
  pairCases [("int", .capture, .find), ("long", .capture, .find), ("double", .capture, .find)] ++ resultCases ++ smallCases ++ aliasCases ++ filteredCases ++
    [sameCase "short", sameCase "utiny", totalCase "utiny" "[200, 100, 50]" 350, totalCase "ushort" "[60000, 50000, 40000]" 150000]

/-- コンパイルできないか、途中で止まる形（1件ずつ、別のプログラムにする） -/
def aloneCases : List ExecCase :=
  pairCases [("long", .named, .some), ("long", .expr, .every), ("ulong", .named, .findIndex), ("long", .block, .forEach), ("int", .capture, .forEach), ("double", .capture, .forEach), ("ufloat", .expr, .map),
      ("udouble", .capture, .sortBy)] ++ [
    resultCase "string" "string" "(int x) => \"<{x}>\"" "string s = r[0]; println(s);" "<3>",
    smallCase "array" [] "int[3] k = [1, 5, 9];" "k[1]",
    smallCase "union" ["typedef Value = int | string;"] "Value k = 5 as Value;" "(k as int)",
    written "acc_same_init" [] ["short[] xs = [10, 20, 30];", "short start = 1;", "short r = xs.reduce((short acc, short x) => (acc + x) as short, start);", out "r"] ["61"],
    written "acc_int_double" [] [three, "double r = xs.reduce((double acc, int x) => acc + (x as double) * 0.5, 0.25);", out "r == 4.75"] ["true"],
    written "acc_tiny_long" [] ["tiny[] xs = [3, -1, 7];", "long r = xs.reduce((long acc, tiny x) => acc + x, 5000000000 as long);", out "r"] ["5000000009"]]

end CmVerify.Items.Cm.Builtin02
