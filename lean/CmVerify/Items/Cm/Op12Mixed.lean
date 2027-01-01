import CmVerify.Item

/-!
# CM-OP-12 への追加: 文字列と、文字列でない値の `+`

次の2つの文書は、`+` のどちらかが `string` なら文字列の連結になり、もう一方の値は文字列にしてからつなぐと定めている。

- `docs/architecture/types/inference.md` の「式の型伝播と二項演算の合成型」
- `docs/architecture/lowering/method-chains.md` の「文字列連結チェーンの平坦化」（3つ以上の連結は、まとめて1回の呼び出しにする）

`+` は左から結び付くので（`docs/design/cm_grammar.md`）、`1 + 2 + "a"` は `3a`、`"a" + 1 + 2` は `a12` になる。

- `mixed_<形>_<型>`: 数値、`bool`、`char` の16個の型の値を、連結の左、右、間に書いた形（6個までの連結）
- `mixed_sum_<形>_<型>`: 数値の計算と連結が混ざった形
- `mixed_use_<使う場所>`: 連結の結果を使う場所
- `undecided_mixed_compound_`: `string` の変数への `+=`（コンパイルエラーか、連結と同じ値）

文字列にした値は、補間（`"{v}"`）と同じ表記とした。
元の `CM-OP-12` は、`string` どうしの連結だけを確かめている。
-/

namespace CmVerify.Items.Cm.Op12Mixed

/-- 値の型（名前、リテラル、文字列にした値） -/
structure Kind where
  name : String
  value : String
  text : String
  /-- 2つの値の和（数値の型だけ） -/
  sum : Option String := none

def kinds : List Kind := [
  { name := "tiny", value := "-28", text := "-28", sum := some "-56" },
  { name := "utiny", value := "100", text := "100", sum := some "200" },
  { name := "short", value := "-9000", text := "-9000", sum := some "-18000" },
  { name := "ushort", value := "30000", text := "30000", sum := some "60000" },
  { name := "int", value := "-5", text := "-5", sum := some "-10" },
  { name := "uint", value := "2000000000", text := "2000000000", sum := some "4000000000" },
  { name := "long", value := "-9000000000", text := "-9000000000", sum := some "-18000000000" },
  { name := "ulong", value := "9000000000000000000", text := "9000000000000000000", sum := some "18000000000000000000" },
  { name := "isize", value := "-7000000000", text := "-7000000000", sum := some "-14000000000" },
  { name := "usize", value := "8000000000000000000", text := "8000000000000000000", sum := some "16000000000000000000" },
  { name := "float", value := "1.5", text := "1.5", sum := some "3" },
  { name := "double", value := "-0.25", text := "-0.25", sum := some "-0.5" },
  { name := "ufloat", value := "2.5", text := "2.5", sum := some "5" },
  { name := "udouble", value := "0.75", text := "0.75", sum := some "1.5" },
  { name := "bool", value := "true", text := "true" },
  { name := "char", value := "'k'", text := "k" } ]

/-- 連結の形（名前と式。`v` は値、`s` は `"ab"`、`t` は `"cd"`。期待する文字列は、`V` を値の表記にしたもの） -/
def forms : List (String × String × String) := [
  ("left", "v + s", "Vab"),
  ("right", "s + v", "abV"),
  ("left_literal", "v + \"<\"", "V<"),
  ("right_literal", "\">\" + v", ">V"),
  ("between", "s + v + t", "abVcd"),
  ("around", "v + s + v", "VabV"),
  ("group_right", "v + (s + v)", "VabV"),
  ("group_inner", "s + (v + t)", "abVcd"),
  ("four", "s + v + t + v", "abVcdV"),
  ("five", "v + s + v + t + v", "VabVcdV"),
  ("six", "s + v + v + t + v + s", "abVVcdVab"),
  ("two_groups", "(v + s) + (t + v)", "VabcdV") ]

def formCase (f : String × String × String) (k : Kind) : ExecCase :=
  let (n, e, want) := f
  let fn := s!"cat_{n}_{k.name}"
  { name := s!"mixed_{n}_{k.name}"
    decls := [s!"string {fn}({k.name} v, string s, string t) \{ return {e}; }"]
    body := [s!"string r = {fn}({k.value}, \"ab\", \"cd\");", "println(\"{r} {r.byte_len()}\");"]
    expect := [let w := want.replace "V" k.text; .exact s!"{w} {w.utf8ByteSize}" s!"{k.name} の値 v の {e}"] }

/-- 数値の計算と連結が混ざった形（`V` は値、`W` は2つの値の和の表記） -/
def sums : List (String × String × String) := [
  ("before", "v + v + s", "Wab"),
  ("after", "s + v + v", "abVV"),
  ("group", "s + (v + v)", "abW"),
  ("double", "v * 2 + s", "Wab"),
  ("double_after", "s + v * 2", "abW"),
  ("both_sides", "v + v + s + v + v", "WabVV"),
  ("minus", "v + v - v + s", "Vab") ]

def sumCase (f : String × String × String) (k : Kind) : ExecCase :=
  let (n, e, want) := f
  let fn := s!"sum_{n}_{k.name}"
  { name := s!"mixed_sum_{n}_{k.name}"
    decls := [s!"string {fn}({k.name} v, string s) \{ return {e}; }"]
    body := [s!"println({fn}({k.value}, \"ab\"));"]
    expect := [.exact ((want.replace "V" k.text).replace "W" (k.sum.getD "")) s!"{k.name} の値 v の {e}"] }

/-- 連結の結果を使う場所 -/
def uses : List (String × List String × List String) := [
  ("println", ["println(n + s);", "println(s + on);", "println(1 + 2 + s);", "println(s + 1 + 2);"], ["7ab", "abtrue", "3ab", "ab12"]),
  ("interpolation", ["println(\"<{n + s}> <{s + c}>\");"], ["<7ab> <abk>"]),
  ("argument", ["println(size_of_text(n + s + on));"], ["7"]),
  ("compare", ["println(\"{n + s == t} {s + n == t}\");"], ["true false"]),
  ("switch", ["switch (n + s) {", "    case (\"7ab\") { println(\"seven\"); }", "    else { println(\"other\"); }", "}"], ["seven"]),
  ("element", ["string[] xs = [n + s, s + n];", "println(\"{xs[0]} {xs[1]}\");"], ["7ab ab7"]),
  ("field", ["Label p = Label{text: n + s, n: 1};", "println(p.text);"], ["7ab"]),
  ("branch", ["println(on ? n + s : s + n);", "println(!on ? n + s : s + n);"], ["7ab", "ab7"]),
  ("method", ["println((n + s).toUpperCase());"], ["7AB"]),
  ("loop", ["string r = \"\";", "for (int i = 0; i < 4; i++) { r = r + i + \",\"; }", "println(r);"], ["0,1,2,3,"]),
  ("const", ["const int k = 3;", "const string r = k + \"x\";", "println(r);"], ["3x"]),
  ("literals", ["println(1 + \"a\" + 2.5 + 'b' + true);"], ["1a2.5btrue"]) ]

def useCase (u : String × List String × List String) : ExecCase :=
  { name := s!"mixed_use_{u.1}"
    decls := ["struct Label { string text; int n; }", "int size_of_text(string s) { return s.len() as int; }"]
    body := ["int n = 7;", "string s = \"ab\";", "string t = \"7ab\";", "bool on = true;", "char c = 'k';", "double d = 0.5;",
      "if (n > 99) { println(\"{t} {on} {c} {d}\"); }"] ++ u.2.1
    expect := u.2.2.map fun w => .exact w s!"{u.1} に書いた連結" }

/--
`string` の変数への、文字列でない値の `+=`。
`r = r + v` と同じと読めば連結になり、代入の文脈での数値から `string` への変換（`docs/design/CANONICAL_SPEC.md` の10.3節）と読めばコンパイルエラーになるので、どちらでもよい。
-/
def compoundCases : List ExecCase := (kinds.filter fun k => ["int", "double", "bool", "char"].contains k.name).map fun k =>
  { name := s!"undecided_mixed_compound_{k.name}"
    body := ["string r = \"ab\";", s!"{k.name} v = {k.value};", "r += v;", "println(r);"]
    expect := [.exact s!"ab{k.text}" "+= による連結"]
    ending := .rejectOr ["error: ", " --> "] }

/-- `ufloat` と `udouble` の値をつなぐ式は、今の `cm` ではどの形もコンパイルできないので、代表の形だけを残す -/
def kept (form : String) (k : Kind) : Bool := !["ufloat", "udouble"].contains k.name || ["left", "right", "between", "before"].contains form

def formCases : List ExecCase := forms.flatMap fun f => (kinds.filter (kept f.1)).map (formCase f)
def sumCases : List ExecCase := sums.flatMap fun f => (kinds.filter fun k => k.sum.isSome && kept f.1 k).map (sumCase f)
def useCases : List ExecCase := uses.map useCase

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [
  { name := "mixed-forms", cases := formCases },
  { name := "mixed-sums", cases := sumCases },
  { name := "mixed-uses", cases := useCases },
  { name := "mixed-compound", cases := compoundCases } ]

def item : Item := { id := "CM-OP-12", minCases := 276, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Op12Mixed
