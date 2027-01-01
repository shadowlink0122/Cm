import CmVerify.Gen.Batches
import CmVerify.Gen.Rows

/-!
# CM-CONV-09 への追加: リテラルに並べた構造体は、リテラルを書く場所によらず、インターフェースの値へ変換される

インターフェースの配列かスライスが期待される場所へ、構造体の値を並べた配列リテラルを書き、どの要素も、元の構造体の実装を呼ぶことを、38の場所（`CmVerify/Gen/Rows.lean`）で確かめる。
2つの構造体は、大きさもメソッドの計算も違うので、変換されなかった要素や、別の要素の実装を呼ぶ誤りは、出力に表れる。

- `row_<場所>_dogs`: 同じ構造体の変数を並べる
- `row_<場所>_mixed`: 2つの構造体の変数を並べる
- `row_<場所>_casts`: 2つの構造体の変数に、`as` を付けて並べる
- `row_<場所>_literals`: 構造体のリテラルを並べる
- `record_<場所>_…`: 同じ場所に、同じ値をフィールドに入れた構造体リテラルを書く
-/

namespace CmVerify.Items.Cm.Conv09Literal

open CmVerify.Gen

def structDecls : List String := [
  "interface RowSay { int say(int k); }", "struct RowDog { int n; }", "struct RowCat { long a; long b; long c; }",
  "impl RowDog for RowSay { int say(int k) { return self.n + k; } }",
  "impl RowCat for RowSay { int say(int k) { return ((self.a * (100 as long) + self.b * (10 as long) + self.c) as int) - k; } }" ]

/-- 並べる要素（変数を使うかどうか、4つの要素、`say(1)` の値） -/
structure Row where
  tag : String
  vars : Bool := true
  cells : List String
  want : String

def rows : List Row := [
  { tag := "dogs", cells := ["dog", "pup", "pup", "dog"], want := "8 9 9 8" },
  { tag := "mixed", cells := ["dog", "cat", "pup", "tom"], want := "8 455 9 122" },
  { tag := "casts", cells := ["dog as RowSay", "cat as RowSay", "pup as RowSay", "tom as RowSay"], want := "8 455 9 122" },
  { tag := "literals", vars := false, cells := ["RowDog{n: 7}", "RowCat{a: 4, b: 5, c: 6}", "RowDog{n: 8}", "RowCat{a: 1, b: 2, c: 3}"], want := "8 455 9 122" } ]

def varDecls : List String := ["RowDog dog = RowDog{n: 7};", "RowCat cat = RowCat{a: 4, b: 5, c: 6};", "RowDog pup = RowDog{n: 8};", "RowCat tom = RowCat{a: 1, b: 2, c: 3};"]

def rowCase (p : RowPlace) (r : Row) : ExecCase :=
  let s := s!"{p.name}_{r.tag}"
  let (ps, args) := if r.vars then ("RowDog dog, RowCat cat, RowDog pup, RowCat tom", "dog, cat, pup, tom") else ("", "")
  let old := p.literal ["RowDog{n: 1}", "RowDog{n: 2}", "RowDog{n: 3}", "RowDog{n: 4}"]
  let fill (t : String) : String := [("@ELEM", "RowSay"), ("@ROW", p.literal r.cells), ("@OLD", old), ("@FIRST", old),
    ("@CPARAM", if r.vars then ", " ++ ps else ""), ("@CARG", if r.vars then ", " ++ args else ""), ("@PARAM", ps), ("@ARG", args), ("@TAG", s)].foldl (fun t (k, v) => t.replace k v) t
  { name := s
    decls := structDecls ++ p.decls.map fill
    body := (if r.vars then varDecls else []) ++ p.body.map fill ++ ["println(\"" ++ " ".intercalate (p.reads.map fun c => "{" ++ fill c ++ ".say(1)}") ++ "\");"]
    expect := [.exact r.want "4つの要素の `say(1)`"] }

def rowCases (p : RowPlace) : List ExecCase := (rows.filter fun r => !(p.constant && r.vars)).map (rowCase p)

def batches (_ : Level) (_ : Nat) : List Batch := (rowPlaces ++ recordPlaces).map fun p => { name := p.name.replace "_" "-", cases := rowCases p }

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-CONV-09", minCases := 255, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Conv09Literal
