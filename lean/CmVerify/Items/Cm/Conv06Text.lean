import CmVerify.Item

/-!
# CM-CONV-06 への追加: `as` で文字列へ変換できない値

`docs/architecture/types/casts.md` は、整数、浮動小数、`bool`、`char` の値を、`as` で `string` と `cstring` へ変換すると型エラーになると定めている（値をポインタとして読んでしまうからである）。
値enumの値は `int` と互換なので（`docs/design/CANONICAL_SPEC.md` の10.16節）、同じ規則に当たる。

- `reject_text_<変換先>_<値>`: 変換がコンパイルエラーになること
- `accept_text`: 同じ変換先への、正しい変換（`cstring` と `string` の間）が受理されること

元の `CM-CONV-06` は、`as` を書かない変換だけを確かめている。
-/

namespace CmVerify.Items.Cm.Conv06Text

/-- 変換する値（名前、前に書く文、式） -/
structure Value where
  name : String
  setup : List String := []
  expr : String := "v"

def typed (t v : String) : Value := { name := t, setup := [s!"{t} v = {v};"] }

def values : List Value :=
  (["tiny", "utiny", "short", "ushort", "int", "uint", "long", "ulong", "isize", "usize"].map fun t => typed t "65") ++
  (["float", "double", "ufloat", "udouble"].map fun t => typed t "1.5") ++
  [ typed "char" "'a'", typed "bool" "true", { typed "Level" "Level::High" with name := "enum" },
    { name := "literal_int", expr := "65" }, { name := "literal_double", expr := "1.5" }, { name := "literal_char", expr := "'a'" }, { name := "literal_bool", expr := "true" }, { name := "literal_enum", expr := "Level::High" },
    { name := "const", setup := ["const int v = 65;"] },
    { name := "sum", setup := ["int v = 1;"], expr := "(v + 1)" },
    { name := "compare", setup := ["int v = 1;"], expr := "(v < 2)" },
    { name := "call", expr := "one()" },
    { name := "field", setup := ["Pair p = Pair{n: 1, m: 2};"], expr := "p.n" },
    { name := "element", setup := ["int[] xs = [1, 2];"], expr := "xs[1]" },
    { name := "pointee", setup := ["int v = 1;", "int* q = &v;"], expr := "(*q)" } ]

def decls : List String := ["enum Level { Low = 1, High = 5 }", "struct Pair { int n; int m; }", "int one() { return 1; }"]

def refused : List ExecCase := ["string", "cstring"].flatMap fun t => values.map fun v =>
  { name := s!"reject_text_{t}_{v.name}"
    decls := decls
    body := v.setup ++ [s!"{t} r = {v.expr} as {t};", "println(r);"]
    expect := []
    ending := .reject ["error: ", " --> "] }

/-- 受理される変換 -/
def acceptCase : ExecCase :=
  { name := "accept_text"
    body := ["string s = \"ab\";", "cstring c = s as cstring;", "string t = c as string;", "string u = s as string;", "println(\"{t} {u}\");", "println((\"cd\" as string).len());"]
    expect := [.exact "ab ab" "string と cstring の間の変換", .exact "2" "リテラルの変換"] }

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [
  { name := "text-accept", cases := [acceptCase] },
  { name := "text-reject", cases := refused } ]

def item : Item := { id := "CM-CONV-06", minCases := 59, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Conv06Text
