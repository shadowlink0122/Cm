import CmVerify.Gen.Batches
import CmVerify.Gen.Rows
import CmVerify.Items.Cm.Conv06.Places

/-!
# CM-CONV-06 への追加: 配列リテラルの要素と構造体リテラルのフィールドの変換は、リテラルを書く場所によらない

`docs/tutorials/ja/basics/arrays.md` の「要素の型検査」は、配列リテラルの各要素に、変数宣言と同じ規則が適用されると説明している。
要素の型と違う数値を要素に書いたリテラルを、宣言、代入、実引数、`return` などの38の場所（`CmVerify/Gen/Rows.lean`）に書き、どの場所でも、要素の型へ変換した値になることを確かめる。

- `row_<場所>_<変換元>_<変換先>`、`…_lit`: 型の9組と、実行時の値と定数。リテラルの1つ目と3つ目を変換する要素に、2つ目と4つ目を要素の型の値にする（1つ目の要素の型を、全ての要素の型と見なす誤りと、要素ごとの変換の漏れの、どちらも見つける）
- `row_<場所>_plain_<型>`: 型を書かない数のリテラルだけから成るリテラル
- `record_<場所>_…`: 同じ場所に書いた、同じ値の構造体リテラル（スライスの場所を除く31の場所。型の組は5つ）
-/

namespace CmVerify.Items.Cm.Conv06Literal

open CmVerify.Gen
open CmVerify.Items.Cm.Conv06

/--
確かめる型の組。

今の `cm` が変換せずに書き込む場所でも、配列の外まで書き換えないように、変換元の大きさは、変換先の2倍までにする（4つ目の要素は、変換しない）。
-/
def pairs : List (NumTy × NumTy) := [
  (.int .int, .int .long), (.int .short, .int .int), (.int .long, .int .int), (.int .int, .int .uint),
  (.int .int, .flt .double), (.int .long, .flt .float), (.flt .double, .int .int), (.flt .float, .flt .double), (.flt .double, .flt .float) ]

/-- 構造体リテラルで確かめる型の組 -/
def recordPairs : List (NumTy × NumTy) := [(.int .int, .int .long), (.int .long, .int .int), (.int .int, .flt .double), (.int .long, .flt .float), (.flt .double, .int .int)]

/-- 場所の目印を、型の組の目印に置き換える -/
def fill (p : RowPlace) (t : String) : String :=
  replaceAll [("@ELEM", "@DST")] (replaceAll [("@ROW", p.literal ["@VAL", "@BEF", "@VAL", "@AFT"]), ("@OLD", p.literal ["@PRE", "@AFT", "@PRE", "@BEF"]), ("@FIRST", p.literal ["@ZERO", "@AFT", "@ZERO", "@BEF"])] t)

/-- 場所1つの形 -/
def shapeOf (p : RowPlace) : Shape :=
  { tag := p.name
    place := "PL-14"
    title := p.title
    decls := p.decls.map (fill p)
    body := p.body.map (fill p) ++ ["println(\"" ++ " ".intercalate (p.reads.map fun r => "{@SHOW(" ++ fill p r ++ ")}") ++ "\");"]
    pre := p.over
    out := [.res, .bef, .res, .aft]
    paths := if p.constant then [.lit] else [.run, .lit] }

/-- 型を書かない数のリテラルだけから成るリテラル（型、リテラル、先に入れる値、出力） -/
structure Plain where
  ty : String
  row : List String
  old : List String
  want : String

def plains : List Plain := [
  { ty := "double", row := ["1", "-2", "3", "4"], old := ["0.5", "1.5", "2.5", "3.5"], want := "1 -2 3 4" },
  { ty := "float", row := ["4.5", "5.25", "-6.75", "8.5"], old := ["0.5", "1.5", "2.5", "3.5"], want := "4.5 5.25 -6.75 8.5" },
  { ty := "long", row := ["-1", "2", "3", "4"], old := ["5000000001", "5000000002", "5000000003", "5000000004"], want := "-1 2 3 4" },
  { ty := "utiny", row := ["250", "2", "3", "4"], old := ["7", "8", "9", "10"], want := "250 2 3 4" } ]

def plainCase (p : RowPlace) (x : Plain) : ExecCase :=
  let s := s!"{p.name}_plain_{x.ty}"
  let fill (t : String) : String := replaceAll [("@ELEM", x.ty), ("@CPARAM", ""), ("@CARG", ""), ("@PARAM", ""), ("@ARG", ""), ("@TAG", s)] (replaceAll [("@ROW", p.literal x.row), ("@OLD", p.literal x.old), ("@FIRST", p.literal x.old)] t)
  { name := s
    decls := p.decls.map fill
    body := p.body.map fill ++ ["println(\"" ++ " ".intercalate (p.reads.map fun r => "{" ++ fill r ++ "}") ++ "\");"]
    expect := [.exact x.want "4つの要素"] }

def batches (level : Level) (seed : Nat) : List Batch :=
  (rowPlaces ++ recordPlaces).map fun p =>
    { name := p.name.replace "_" "-", cases := (if p.record then recordPairs else pairs).flatMap (fun (s, d) => (shapeOf p).cases s d level seed) ++ plains.map (plainCase p) }

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-CONV-06", minCases := 1219, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Conv06Literal
