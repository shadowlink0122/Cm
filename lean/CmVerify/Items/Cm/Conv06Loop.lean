import CmVerify.Items.Cm.Conv06.Places

/-!
# CM-CONV-06 への追加: `for-in` のループ変数に書いた型への変換

`docs/architecture/types/inference.md` は、`for-in` のループ変数に型を書いたときに、要素の型と合うかを調べると定めている。
数値どうしなら、要素の値を、ループ変数の型へ変換する（値は、宣言の初期化と同じ規則で決まる）。
合わない型なら、コンパイルエラーになる。

- `for_array_<要素の型>_<ループ変数の型>`: 固定長配列の要素（数値の型の全ての組）
- `for_slice_`、`for_list_`、`for_call_`: スライスの変数、配列リテラル、関数の戻り値のスライスの要素（代表の組）
- `reject_for_`: 合わない型を書いたループ変数

元の `CM-CONV-06` は、ループ変数を、変換する場所として使っていない。
-/

namespace CmVerify.Items.Cm.Conv06Loop

open CmVerify.Gen
open CmVerify.Items.Cm.Conv06 (NumTy Shape show2 helperDecls)

/-- 要素を、ループ変数と同じ型の配列 `seen` へ順に写して、ループの後で出力する本体（`@XS` は、要素を並べた式） -/
def loopBody (before : List String) (xs : String) : List String :=
  before ++ ["@DST[2] seen = [@ZERO, @ZERO];", "int k = 0;", s!"for (@DST e in {xs}) \{", "    seen[k] = e;", "    k++;", "}", show2 "seen[0]" "seen[1]"]

/-- ループ変数の型への変換の形（2つの要素の値は、変換する値と `7`） -/
def arrayShape : Shape :=
  { tag := "for_array", place := "PL-28", title := "固定長配列の要素を、型を書いたループ変数で受ける"
    body := loopBody ["@SRC[2] xs = [@VAL, @ALT];"] "xs"
    out := [.res, .alt] }

def otherShapes : List Shape := [
  { tag := "for_slice", place := "PL-28", title := "スライスの要素を、型を書いたループ変数で受ける"
    body := loopBody ["@SRC[] xs = [@VAL, @ALT];"] "xs"
    out := [.res, .alt] },
  { tag := "for_list", place := "PL-28", title := "配列リテラルの要素を、型を書いたループ変数で受ける"
    body := loopBody [] "[@VAL, @ALT]"
    out := [.res, .alt] },
  { tag := "for_call", place := "PL-28", title := "関数の戻り値のスライスの要素を、型を書いたループ変数で受ける"
    decls := ["@SRC[] pair_of_@SRC(@SRC a, @SRC b) { @SRC[] xs = [a, b]; return xs; }"]
    body := loopBody [] "pair_of_@SRC(@VAL, @ALT)"
    out := [.res, .alt] } ]

/-- 代表の組（拡大、縮小、符号解釈の変化、整数と浮動小数） -/
def pairs : List (NumTy × NumTy) := [
  (.int .int, .int .long), (.int .uint, .int .long), (.int .tiny, .int .int), (.int .long, .int .int), (.int .int, .int .short), (.int .int, .int .uint), (.int .uint, .int .int),
  (.int .int, .flt .double), (.int .ulong, .flt .float), (.flt .double, .int .int), (.flt .float, .int .long), (.flt .float, .flt .double), (.flt .double, .flt .float),
  (.int .isize, .int .int), (.int .int, .int .usize) ]

/-- 数値の型の全ての組（同じ型を除く） -/
def allPairs : List (NumTy × NumTy) := NumTy.all.flatMap fun s => (NumTy.all.filter (· != s)).map fun d => (s, d)

def arrayCases (level : Level) (seed : Nat) : List ExecCase := allPairs.map fun (s, d) => arrayShape.case s d .run level seed
def otherCases (level : Level) (seed : Nat) : List ExecCase := otherShapes.flatMap fun sh => pairs.flatMap fun (s, d) => sh.cases s d level seed

/-- 合わない型（要素の型、要素の値、ループ変数の型） -/
def mismatched : List (String × String × String) := [
  ("int", "1", "string"), ("int", "1", "bool"), ("int", "1", "char"), ("string", "\"a\"", "int"), ("bool", "true", "int"), ("char", "'a'", "int"), ("double", "1.5", "string"), ("double", "1.5", "bool"),
  ("string", "\"a\"", "bool"), ("Pair", "Pair{n: 1, m: 2}", "int"), ("int", "1", "Pair"), ("Pair", "Pair{n: 1, m: 2}", "Other"), ("int*", "&k", "int"), ("int", "1", "int*") ]

def tagOf (t : String) : String := (t.replace "*" "_pointer").toLower

def refused : List ExecCase :=
  [("array", "[1]"), ("slice", "[]")].flatMap fun (place, suffix) => mismatched.map fun (s, v, d) =>
    { name := s!"reject_for_{place}_{tagOf s}_{tagOf d}"
      decls := ["struct Pair { int n; int m; }", "struct Other { int n; int m; }"]
      body := ["int k = 1;", s!"{s}{suffix} xs = [{v}];", s!"for ({d} e in xs) \{", "    println(\"x\");", "}"]
      expect := []
      ending := .reject ["error: ", " --> "] }

def batches (level : Level) (seed : Nat) : List Batch := [
  { name := "for-array", cases := arrayCases level seed },
  { name := "for-other", cases := otherCases level seed },
  { name := "for-reject", cases := refused } ]

def item : Item := { id := "CM-CONV-06", minCases := 250, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Conv06Loop
