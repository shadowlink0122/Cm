import CmVerify.Gen.Batches
import CmVerify.Gen.Rows

/-!
# CM-CONV-10 への追加: リテラルに並べた値は、リテラルを書く場所によらず、ユニオンの値へ変換される

ユニオンの配列かスライスが期待される場所へ、変種の型の違う値を並べた配列リテラルを書き、どの要素も、書いた値の変種になり、値を読めることを、38の場所（`CmVerify/Gen/Rows.lean`）で確かめる。

- `row_<場所>_literals`: 数と文字列のリテラルを並べる
- `row_<場所>_values`: 変数を並べる
- `row_<場所>_casts`: 変数に、`as` を付けて並べる
- `row_<場所>_same`: 1つの変種の値だけを並べる
- `record_<場所>_…`: 同じ場所に、同じ値をフィールドに入れた構造体リテラルを書く
-/

namespace CmVerify.Items.Cm.Conv10Literal

open CmVerify.Gen

def unionDecls : List String := [
  "typedef RowNum = int | string;",
  "string row_tell(RowNum v) {\n    if (v is int) { int n = v as int; return \"int {n}\"; }\n    string s = v as string;\n    return \"string {s}\";\n}" ]

/-- 並べる要素（変数を使うかどうか、4つの要素、変種と値） -/
structure Row where
  tag : String
  vars : Bool := true
  cells : List String
  want : String

def rows : List Row := [
  { tag := "literals", vars := false, cells := ["5", "\"x\"", "-7", "\"yz\""], want := "int 5 string x int -7 string yz" },
  { tag := "values", cells := ["word", "five", "text", "minus"], want := "string x int 5 string yz int -7" },
  { tag := "casts", cells := ["five as RowNum", "word as RowNum", "minus as RowNum", "text as RowNum"], want := "int 5 string x int -7 string yz" },
  { tag := "same", vars := false, cells := ["5", "6", "-7", "8"], want := "int 5 int 6 int -7 int 8" } ]

def varDecls : List String := ["int five = 5;", "string word = \"x\";", "int minus = -7;", "string text = \"yz\";"]

def rowCase (p : RowPlace) (r : Row) : ExecCase :=
  let s := s!"{p.name}_{r.tag}"
  let (ps, args) := if r.vars then ("int five, string word, int minus, string text", "five, word, minus, text") else ("", "")
  let old := p.literal ["1 as RowNum", "\"b\" as RowNum", "\"c\" as RowNum", "4 as RowNum"]
  let fill (t : String) : String := [("@ELEM", "RowNum"), ("@ROW", p.literal r.cells), ("@OLD", old), ("@FIRST", old),
    ("@CPARAM", if r.vars then ", " ++ ps else ""), ("@CARG", if r.vars then ", " ++ args else ""), ("@PARAM", ps), ("@ARG", args), ("@TAG", s)].foldl (fun t (k, v) => t.replace k v) t
  { name := s
    decls := unionDecls ++ p.decls.map fill
    body := (if r.vars then varDecls else []) ++ p.body.map fill ++ ["println(\"" ++ " ".intercalate (p.reads.map fun c => "{row_tell(" ++ fill c ++ ")}") ++ "\");"]
    expect := [.exact r.want "4つの要素の変種と値"] }

def rowCases (p : RowPlace) : List ExecCase := (rows.filter fun r => !(p.constant && r.vars)).map (rowCase p)

def batches (_ : Level) (_ : Nat) : List Batch := (rowPlaces ++ recordPlaces).map fun p => { name := p.name.replace "_" "-", cases := rowCases p }

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-CONV-10", minCases := 262, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Conv10Literal
