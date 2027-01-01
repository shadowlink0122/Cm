import CmVerify.Item

/-!
# CM-CALL-07 への追加: 組み込みの型に定義した演算子

`docs/architecture/codegen/operators/operator-overload.md` は、組み込みの型の演算（`int + int`、`string == string` など）は、利用者が定義した演算子を探さずに、組み込みの処理になると定めている。
組み込みの型に、値の違う演算子を定義したプログラムでも、組み込みの型の演算の結果が変わらないことを確かめる。

元の `CM-CALL-07` の演算子は、全て構造体に定義している。
`*` の演算子は、戻り値の型の後ろの `*` がポインタの型として読まれて書けないので、外した（`docs/bnf/common/decl.bnf`）。
-/

namespace CmVerify.Items.Cm.Call07Builtin

/-- 組み込みの型（名前、左と右の値、演算と結果、定義する演算子） -/
structure Kind where
  ty : String
  left : String
  right : String
  /-- 演算子、結果の型、正しい結果、利用者の定義が返す値 -/
  ops : List (String × String × String × String)
  deriving Inhabited

def kinds : List Kind := [
  { ty := "int", left := "7", right := "2"
    ops := [("+", "int", "9", "90"), ("-", "int", "5", "91"), ("/", "int", "3", "93"), ("%", "int", "1", "94"), ("&", "int", "2", "95"), ("|", "int", "7", "96"), ("^", "int", "5", "97"), ("<<", "int", "28", "98"), (">>", "int", "1", "99"),
      ("==", "bool", "false", "true"), ("<", "bool", "false", "true")] },
  { ty := "ulong", left := "7", right := "2", ops := [("+", "ulong", "9", "90"), ("-", "ulong", "5", "91"), ("==", "bool", "false", "true"), ("<", "bool", "false", "true")] },
  { ty := "double", left := "7.5", right := "2.5", ops := [("+", "double", "10", "90.0"), ("-", "double", "5", "91.0"), ("/", "double", "3", "93.0"), ("==", "bool", "false", "true"), ("<", "bool", "false", "true")] },
  { ty := "string", left := "\"ab\"", right := "\"cd\"", ops := [("+", "string", "abcd", "\"wrong\""), ("==", "bool", "false", "true"), ("<", "bool", "true", "false")] },
  { ty := "bool", left := "true", right := "false", ops := [("==", "bool", "false", "true")] },
  { ty := "char", left := "'a'", right := "'b'", ops := [("==", "bool", "false", "true"), ("<", "bool", "true", "false")] } ]

/-- 利用者が定義する演算子 -/
def decl (k : Kind) : String :=
  s!"impl {k.ty} \{ " ++ " ".intercalate (k.ops.map fun (o, r, _, wrong) => s!"operator {r} {o}({k.ty} other) \{ return {wrong}; }") ++ " }"

/-- 仮引数、ローカル変数、配列の要素の演算 -/
def plainCase (k : Kind) : ExecCase :=
  let tags := k.ops.zipIdx
  { name := s!"builtin_{k.ty}"
    decls := decl k :: tags.map fun ((o, r, _, _), i) => s!"{r} {k.ty}_op{i}({k.ty} a, {k.ty} b) \{ return a {o} b; }"
    body := [s!"{k.ty} a = {k.left};", s!"{k.ty} b = {k.right};", s!"{k.ty}[2] xs = [{k.left}, {k.right}];"] ++
      tags.flatMap fun ((o, r, _, _), i) => [s!"println(\"\{{k.ty}_op{i}(a, b)}\");", s!"{r} r{i} = a {o} b;", s!"println(\"\{r{i}}\");", s!"{r} e{i} = xs[0] {o} xs[1];", s!"println(\"\{e{i}}\");"]
    expect := tags.flatMap fun ((o, _, want, _), _) => ["仮引数", "ローカル変数", "配列の要素"].map fun w => .exact want s!"{w}の {k.left} {o} {k.right}" }

/-- 複合代入、`++`、ループの条件と更新（`int`）、`switch` と文字列の補間 -/
def usesCase : ExecCase :=
  { name := "builtin_uses", decls := (kinds.filter fun k => k.ty == "int" || k.ty == "string").map decl
    body := ["int total = 0;", "for (int i = 0; i < 5; i++) { total += i; }", "println(\"{total}\");", "int n = 3;", "n *= 4;", "n -= 2;", "n++;", "println(\"{n}\");", "string s = \"a\";", "s += \"b\";", "println(\"{s}{n}\");",
      "if (s == \"ab\") { println(\"equal\"); }", "switch (n) { case(11) { println(\"eleven\"); } else { println(\"other\"); } }"]
    expect := [.exact "10" "ループの条件、更新、`+=`", .exact "11" "`*=`、`-=`、`++`", .exact "ab11" "文字列の `+=` と補間", .exact "equal" "文字列の `==`", .exact "eleven" "`switch`"] }

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  kinds.map (fun k => { name := s!"builtin-{k.ty}", cases := [plainCase k] }) ++ [{ name := "builtin-uses", cases := [usesCase] }]

def item : Item := { id := "CM-CALL-07", minCases := 7, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Call07Builtin
