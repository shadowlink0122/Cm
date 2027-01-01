import CmVerify.Items.Cm.Builtin06.Script

/-!
# CM-BUILTIN-06 の、`assert_eq` と `assert_ne`、`unwrap` の検査

- `pass_eq_`、`pass_ne_`: 等しい値の `assert_eq` と、違う値の `assert_ne`（何も出力しない）
- `fail_eq_`、`fail_ne_`: 違う値の `assert_eq` と、等しい値の `assert_ne`（止まる）
- `shown_`: 止まるときに、両方の値が表示されること
- `panic_unwrap_`: `Result` と `Option` の `unwrap`、`expect`、`unwrap_err` が、値の無いときに止まること

違う値の組は、下位の32ビットだけが同じ値、最後の文字だけが違う文字列、2つ目のフィールドだけが違う構造体のように、比べ方の誤りが結果に出るものを選ぶ。
表示の文面は文書に無いので、`fail_eq_` と `fail_ne_` では、最初の行が `assertion failed` で始まることだけを確かめる。
-/

namespace CmVerify.Items.Cm.Builtin06

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Assert (Act)

/-- `assert_eq` と `assert_ne` で比べる型（`a` と `b` は違う値） -/
structure Kind where
  tag : String
  ty : String
  decls : List String := []
  a : String
  b : String

def pointDecl : String := "struct Point with Eq { int x; long y; }"

def kinds : List Kind := [
  { tag := "tiny", ty := "tiny", a := "(-128 as tiny)", b := "(127 as tiny)" }, { tag := "utiny", ty := "utiny", a := "(255 as utiny)", b := "(127 as utiny)" },
  { tag := "short", ty := "short", a := "(-32768 as short)", b := "(-32512 as short)" }, { tag := "ushort", ty := "ushort", a := "(65535 as ushort)", b := "(255 as ushort)" },
  { tag := "int", ty := "int", a := "2147483647", b := "-2147483647" }, { tag := "uint", ty := "uint", a := "(4294967295 as uint)", b := "(2147483647 as uint)" },
  { tag := "long", ty := "long", a := "4294967299", b := "3" }, { tag := "ulong", ty := "ulong", a := "(9223372036854775808 as ulong)", b := "(0 as ulong)" },
  { tag := "bool", ty := "bool", a := "true", b := "false" }, { tag := "char", ty := "char", a := "'a'", b := "'A'" },
  { tag := "string", ty := "string", a := "\"assert\"", b := "\"asserts\"" }, { tag := "string_wide", ty := "string", a := "\"日本\"", b := "\"日木\"" }, { tag := "string_empty", ty := "string", a := "\"\"", b := "\" \"" },
  { tag := "enum", ty := "Hue", decls := ["enum Hue { RED, GREEN = 5, BLUE }"], a := "Hue::GREEN", b := "Hue::BLUE" },
  { tag := "alias", ty := "Count", decls := ["typedef Count = long;"], a := "(4294967301 as Count)", b := "(5 as Count)" },
  { tag := "struct", ty := "Point", decls := [pointDecl], a := "Point{x: 1, y: 4294967297}", b := "Point{x: 1, y: 1}" },
  { tag := "nested", ty := "Line", decls := [pointDecl, "struct Line with Eq { Point from_end; Point to_end; string name; }"], a := "Line{from_end: Point{x: 1, y: 2}, to_end: Point{x: 3, y: 4}, name: \"ab\"}", b := "Line{from_end: Point{x: 1, y: 2}, to_end: Point{x: 3, y: 5}, name: \"ab\"}" } ]

/-- 今の `cm` では、`Eq` を満たさないとして拒否されるか、表示の処理がコンパイルできない型 -/
def refusedKinds : List Kind := [
  { tag := "isize", ty := "isize", a := "(-4294967297 as isize)", b := "(-1 as isize)" }, { tag := "usize", ty := "usize", a := "(8589934592 as usize)", b := "(0 as usize)" },
  { tag := "double", ty := "double", a := "0.5", b := "0.25" }, { tag := "float", ty := "float", a := "(0.5 as float)", b := "(0.25 as float)" }]

/-- 2つの値を仮引数で受け取って、検査の文を実行する関数 -/
def compareDecl (name ty stmt : String) : String := fnOf s!"void {name}({ty} left, {ty} right)" ["println(\"before\");", stmt, "println(\"after\");"]

/-- 成功する検査 -/
def passKind (k : Kind) : List ExecCase :=
  let make := fun (fn a b : String) =>
    let name := s!"pass_{(fn.drop 7).toString}_{k.tag}"
    script name (k.decls ++ [compareDecl name k.ty s!"{fn}(left, right);"]) [s!"{name}({a}, {b});"] [.out "before\n", .assert true "", .out "after\n"] [fn]
  [make "assert_eq" k.a k.a, make "assert_ne" k.a k.b]

/-- 表示の行（文面は規定しない） -/
def anyLine : Line := .unspec "任意の行" (fun _ => true) "値の表示"
/-- 失敗の文面の最初の行 -/
def failLine : Line := .unspec "`assertion failed` で始まる行" (·.startsWith "assertion failed") "失敗の文面"

/-- 失敗する検査 -/
def failKind (k : Kind) : List ExecCase :=
  let make := fun (fn a b : String) =>
    let name := s!"fail_{(fn.drop 7).toString}_{k.tag}"
    { script name (k.decls ++ [compareDecl name k.ty s!"{fn}(left, right);"]) [s!"{name}({a}, {b});"] [] [fn] with
      expect := [Line.exact "before", failLine, anyLine, anyLine, anyLine, anyLine], ending := .stop 1 }
  [make "assert_eq" k.a k.b, make "assert_ne" k.b k.b]

/-- 両方の値の表示を確かめる検査（値は、3行目と5行目に、それだけの行として出力される） -/
def shownCase (fn tag ty a b va vb : String) : ExecCase :=
  { script s!"shown_{(fn.drop 7).toString}_{tag}" [] [s!"{ty} left = {a};", s!"{ty} right = {b};", s!"{fn}(left, right);"] [] [fn] with
    expect := [failLine, anyLine, Line.exact va "左の値", anyLine, Line.exact vb "右の値"], ending := .stop 1 }

def shownCases : List ExecCase := [
  shownCase "assert_eq" "int" "int" "-7" "2147483647" "-7" "2147483647", shownCase "assert_ne" "int" "int" "12" "12" "12" "12", shownCase "assert_eq" "tiny" "tiny" "(-5 as tiny)" "(100 as tiny)" "-5" "100", shownCase "assert_eq" "ushort" "ushort" "(65535 as ushort)" "(1 as ushort)" "65535" "1",
  shownCase "assert_eq" "long" "long" "4294967299" "3" "4294967299" "3", shownCase "assert_eq" "bool" "bool" "true" "false" "true" "false", shownCase "assert_eq" "string" "string" "\"abc\"" "\"abd\"" "abc" "abd" ]

/-! ## `Result` と `Option` -/

def unwrapDecls : List String := [
  fnOf "Result<int, string> half(int n)" ["if (n % 2 != 0) {", "    return Result::Err(\"odd {n}\");", "}", "return Result::Ok(n / 2);"],
  fnOf "Option<string> label(int n)" ["if (n > 3) {", "    return Option::None;", "}", "return Option::Some(\"n{n}\");"] ]

/-- 値の無い `Result` か `Option` から値を取り出して止まる検査（`text` は、標準エラー出力に含まれる文字列） -/
def unwrapCase (tag good goodOut ty bad : String) (errs : List String) : ExecCase :=
  { script s!"panic_unwrap_{tag}" unwrapDecls [s!"println({good});", "print(\"partial\");", s!"{ty} v = {bad};", "println(v);"] [] [] with
    expect := exacts [goodOut, "partial"], ending := .abort errs }

def unwrapCases : List ExecCase := [
  unwrapCase "result" "half(8).unwrap()" "4" "int" "half(7).unwrap()" ["panic: "],
  unwrapCase "expect" "half(6).expect(\"even\")" "3" "int" "half(5).expect(\"must be even\")" ["panic: ", "must be even"],
  unwrapCase "err" "half(3).unwrap_err()" "odd 3" "string" "half(4).unwrap_err()" ["panic: "],
  unwrapCase "option" "label(2).unwrap()" "n2" "string" "label(9).unwrap()" ["panic: "] ]

def equalBatches : List Batch := [
  { name := "equal-pass", cases := kinds.flatMap passKind }, { name := "equal-refused", cases := (refusedKinds.flatMap passKind).filter fun c => ["pass_eq_isize", "pass_eq_usize", "pass_eq_double", "pass_ne_float"].contains c.name },
  { name := "equal-fail", cases := kinds.flatMap failKind ++ shownCases }, { name := "unwrap", cases := unwrapCases }]

end CmVerify.Items.Cm.Builtin06
