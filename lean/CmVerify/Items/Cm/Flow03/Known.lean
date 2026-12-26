import CmVerify.Items.Cm.Flow03.Names

/-!
# CM-FLOW-03 の、今の `cm` で誤る形

文書のとおりに動かないことが分かっている形を、1件ずつ別の関数にして確かめる。
期待値は、他の検査と同じ定義から求める。

- `const_*`: `const` の定数を `case` に書く
- `edge_*`: 幅の広い範囲（257個までは当たる）と、型の値の全て
- `wide_*`: 258個以上の値を含む範囲
- `negative_*`: 負の整数を `case` に書く（コンパイルできないので、1件ずつ別のプログラムにする）
- `beyond_*`: 判別する値の型に収まらない値を `case` に書く
- `cross_*`: 範囲が `0x7f` と `0x80` の間をまたぐ `char`
- `text_or*`: 文字列を `|` で並べる
-/

namespace CmVerify.Items.Cm.Flow03

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Switch

/-- 決まった値を渡して、戻り値を確かめる検査（`text` は、`case` に書く値の書き方） -/
def tableCase (name : String) (t : IntTy) (tb : Table) (args : List Int) (text : Int → String := valueText t)
    (decls : List String := []) : ExecCase :=
  { name
    decls := decls ++ [giveSource t.name name text tb]
    body := args.map fun v => s!"println(\"\{{name}({argText t v})}\");"
    expect := args.map fun v => Line.exact (toString (codeOf tb v)) s!"{name}({v})" }

/-- 名前を付けた定数（名前と値） -/
def constText (names : List (Int × String)) (rest : Int → String) (v : Int) : String := (names.lookup v).getD (rest v)

/-- `const` の定数を `case` に書く検査 -/
def constCases : List ExecCase :=
  let ints := constText [(5, "K_FIVE"), (10, "K_LOW"), (20, "K_HIGH")] toString
  let decls := ["const int K_FIVE = 5;", "const int K_LOW = 10;", "const int K_HIGH = 20;"]
  let args : List Int := [0, 4, 5, 6, 9, 10, 15, 20, 21]
  [ tableCase "const_one" .int { name := "", cases := [[.one 5]] } args ints decls,
    tableCase "const_two" .int { name := "", cases := [[.one 5], [.one 9]] } args ints decls,
    tableCase "const_or" .int { name := "", cases := [[.one 5, .one 9]] } args ints decls,
    tableCase "const_range" .int { name := "", cases := [[.range 10 20]] } args ints decls,
    tableCase "const_range_end" .int { name := "", cases := [[.range 9 20]] } args ints decls,
    tableCase "const_long" .long { name := "", cases := [[.one 5000000000]] } [0, 5000000000, 705032704]
      (constText [(5000000000, "K_BIG")] toString) ["const long K_BIG = 5000000000;"],
    tableCase "const_char" .char { name := "", cases := [[.one 0x61]] } [0, 0x61]
      (constText [(0x61, "K_LETTER")] charText) ["const char K_LETTER = 'a';"],
    { name := "const_local"
      decls := [s!"int const_local(int v) \{\n    const int k = 5;\n    switch (v) \{\n        case(k) \{ return {code 0}; }\n        else \{ return {otherCode}; }\n    }\n    return {afterCode};\n}"]
      body := ["println(\"{const_local(5)} {const_local(0)}\");"]
      expect := lines [("5は定数に当たり、0は当たらない", s!"{code 0} {otherCode}")] } ]

/-- 広い範囲のうち、今の `cm` でも当たるもの -/
def edgeCases : List ExecCase := [
  tableCase "edge_256" .int { name := "", cases := [[.range 100 355]] } [99, 100, 200, 355, 356],
  tableCase "edge_257" .int { name := "", cases := [[.range 100 356]] } [99, 100, 200, 355, 356, 357],
  tableCase "edge_two" .short { name := "", cases := [[.range 0 256], [.range 257 513]] } [-1, 0, 256, 257, 513, 514],
  tableCase "edge_tiny_all" .tiny { name := "", cases := [[.range 0 127]] } [-128, -1, 0, 64, 127],
  tableCase "edge_utiny_all" .utiny { name := "", cases := [[.range 0 255]] } [0, 127, 128, 255],
  tableCase "edge_char_all" .char { name := "", cases := [[.range 0 0x7f]] } [0, 0x61, 0x7f, 0x80, 0xff] ]

/-- 258個以上の値を含む範囲の検査 -/
def wideCases : List ExecCase := [
  tableCase "wide_258" .int { name := "", cases := [[.range 100 357]] } [99, 100, 200, 357, 358],
  tableCase "wide_1000" .int { name := "", cases := [[.range 1000 1999]] } [999, 1000, 1500, 1999, 2000],
  tableCase "wide_grade" .int { name := "", cases := [[.range 0 599], [.range 600 1000]] } [-1, 0, 599, 600, 1000, 1001],
  tableCase "wide_or" .int { name := "", cases := [[.range 1 5, .range 1000 2000]] } [0, 3, 6, 1000, 2000, 2001],
  tableCase "wide_long" .long { name := "", cases := [[.range 5000000000 6000000000]] } [4999999999, 5000000000, 5500000000, 6000000000, 6000000001],
  tableCase "wide_ushort" .ushort { name := "", cases := [[.range 0 65535]] } [0, 1000, 65535] ]

/-- 負の整数を `case` に書く検査 -/
def negativeCases : List ExecCase := [
  tableCase "negative_one" .int { name := "", cases := [[.one (-3)]] } [-4, -3, 0, 3],
  tableCase "negative_or" .int { name := "", cases := [[.one 1, .one (-1)]] } [-1, 0, 1],
  tableCase "negative_range" .int { name := "", cases := [[.range (-5) (-1)]] } [-6, -5, -1, 0],
  tableCase "negative_to_positive" .tiny { name := "", cases := [[.range (-5) 5]] } [-6, -5, 0, 5, 6] ]

/-- 判別する値の型に収まらない値を `case` に書く検査（どの値にも当たらない） -/
def beyondCases : List ExecCase := [
  tableCase "beyond_tiny" .tiny { name := "", cases := [[.one 200]] } [-56, 0, 100],
  tableCase "beyond_utiny" .utiny { name := "", cases := [[.one 300]] } [44, 0, 255],
  tableCase "beyond_short" .short { name := "", cases := [[.one 40000]] } [-25536, 0, 32767],
  tableCase "beyond_ushort" .ushort { name := "", cases := [[.one 70000]] } [4464, 0, 65535],
  tableCase "beyond_int" .int { name := "", cases := [[.one 4294967297]] } [1, 0, 2147483647],
  tableCase "beyond_uint" .uint { name := "", cases := [[.one 4294967301]] } [5, 0, 4294967295],
  tableCase "beyond_range" .utiny { name := "", cases := [[.range 250 260]] } [249, 250, 255, 0, 4, 5] ]

/-- 範囲が `0x7f` と `0x80` の間をまたぐ `char` の検査 -/
def crossCases : List ExecCase := [
  tableCase "cross_char" .char { name := "", cases := [[.range 0x7e 0x81]] } [0x7d, 0x7e, 0x7f, 0x80, 0x81, 0x82] ]

/-- 文字列を `|` で並べる検査 -/
def textOrCases : List ExecCase := [
  textCase "or" [["alpha", "beta"]] ["alpha", "beta", "gamma"],
  textCase "or_bare" [["alpha", "beta"]] ["alpha", "beta", "gamma"] (other := false),
  textCase "or_mixed" [["a"], ["b", "c", ""], ["d"]] ["a", "b", "c", "", "d", "e"] ]

end CmVerify.Items.Cm.Flow03
