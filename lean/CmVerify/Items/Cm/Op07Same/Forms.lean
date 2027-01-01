import CmVerify.Items.Cm.Op07Same.Widths

/-!
# CM-OP-07: 値が同じで、型の幅だけが違う定数の式（書き方）

`int` の変数 `n` について、`int` の定数との式と、値が同じ `long` の定数との式を、いろいろな書き方で続けて書く。

| 名前の始まり | 変えるもの |
|---|---|
| `same_from_` | 変数 `n` の作り方 |
| `same_const_` | 定数の書き方と、演算子の左右 |
| `same_with_` | 2つの式の間に書く文 |
| `same_in_` | 式を書く場所 |
-/

namespace CmVerify.Items.Cm.Op07Same

open CmVerify.Spec

/-- `n` の値（`int` の最大値） -/
def top : Int := IntTy.int.maxVal

def topDecl : String := s!"int same_top(int n) \{ return {top} - n; }"

/-- 演算子と定数 -/
structure Calc where
  op : BinOp
  c : Int

def calcs : List Calc := [{ op := .add, c := 1 }, { op := .mul, c := 1000 }]

/-- `int` の定数との式の値 -/
def Calc.narrow (k : Calc) (n : Int := top) : String := result k.op .int .int n k.c

/-- `long` の定数との式の値 -/
def Calc.wide (k : Calc) (n : Int := top) : String := result k.op .int .long n k.c

/-- 1件の検査 -/
def formCase (name : String) (decls body want : List String) : ExecCase :=
  { name := s!"same_{name}", decls := topDecl :: decls, body, expect := want.map fun w => Line.exact w "2つの式の値" }

/-- 変数 `n` の作り方（前に置く宣言、文、変数を読む式） -/
structure Origin where
  tag : String
  decls : List String := []
  body : List String
  read : String := "n"

def origins (s : String) : List Origin := [
  { tag := "call", body := ["int n = same_top(0);"] },
  { tag := "set_later", body := ["int n = 0;", "n = same_top(0);"] },
  { tag := "computed", body := ["int n = same_top(1) + 1;"] },
  { tag := "const", body := ["const int n = same_top(0);"] },
  { tag := "auto", body := ["auto n = same_top(0);"] },
  { tag := "field", decls := [s!"struct Spot_{s}x \{ int v; }"], body := [s!"Spot_{s}x spot = Spot_{s}x\{v: same_top(0)};", "int n = spot.v;"] },
  { tag := "field_itself", decls := [s!"struct Spot_{s}x \{ int v; }"], body := [s!"Spot_{s}x spot = Spot_{s}x\{v: same_top(0)};"], read := "spot.v" },
  { tag := "element", body := ["int[2] xs = [same_top(0), 1];", "int n = xs[0];"] },
  { tag := "element_itself", body := ["int[2] xs = [same_top(0), 1];"], read := "xs[0]" },
  { tag := "slice", body := ["int[] xs = [same_top(0), 1];", "int n = xs[0];"] },
  { tag := "pointer", body := ["int m = same_top(0);", "int* p = &m;", "int n = *p;"] },
  { tag := "ternary", body := ["int n = same_top(0) > 5 ? same_top(0) : 4;"] },
  { tag := "match", body := ["int n = match (same_top(0)) { 5 => 4, _ => same_top(0) };"] },
  { tag := "unwrap", body := ["Option<int> o = Option::Some(same_top(0));", "int n = o.unwrap_or(4);"] },
  { tag := "cast", body := ["long m = same_top(0);", "int n = m as int;"] },
  { tag := "static", body := ["static int n = 0;", "n = same_top(0);"] },
  { tag := "global", decls := [s!"int seen_{s} = 0;"], body := [s!"seen_{s} = same_top(0);"], read := s!"seen_{s}" } ]

def fromCases : List ExecCase :=
  calcs.flatMap fun k => ((origins "").map (·.tag)).filterMap fun tag =>
    let s := s!"same_from_{tag}_{k.op.name}"
    (origins s).find? (·.tag == tag) |>.map fun o =>
      formCase s!"from_{tag}_{k.op.name}" o.decls
        (o.body ++ [s!"long wide = {k.c};", s!"int a = {o.read} {k.op.symbol} {k.c};", s!"long b = {o.read} {k.op.symbol} wide;", "println(\"{a} {b}\");"])
        [s!"{k.narrow} {k.wide}"]

/-- 関数、メソッド、ループの変数を、`n` として使う形 -/
def holderCases : List ExecCase := calcs.flatMap fun k =>
  let use (n ind : String) : List String :=
    [s!"{ind}long wide = {k.c};", s!"{ind}int a = {n} {k.op.symbol} {k.c};", s!"{ind}long b = {n} {k.op.symbol} wide;", ind ++ "println(\"{a} {b}\");"]
  let want := [s!"{k.narrow} {k.wide}"]
  let o := k.op.name
  [ formCase s!"from_parameter_{o}" ["\n".intercalate ([s!"void show_same_from_parameter_{o}(int n) \{"] ++ use "n" "    " ++ ["}"])] [s!"show_same_from_parameter_{o}(same_top(0));"] want,
    formCase s!"from_self_{o}" ["\n".intercalate ([s!"struct Spot_same_from_self_{o}x \{ int v; }", s!"impl Spot_same_from_self_{o}x \{", "    void show() {"] ++ use "self.v" "        " ++ ["    }", "}"])]
      [s!"Spot_same_from_self_{o}x spot = Spot_same_from_self_{o}x\{v: same_top(0)};", "spot.show();"] want,
    formCase s!"from_for_{o}" [] (["for (int n = same_top(0); n > 5; n = 0) {"] ++ use "n" "    " ++ ["}"]) want,
    formCase s!"from_for_in_{o}" [] (["int[1] xs = [same_top(0)];", "for (int n in xs) {"] ++ use "n" "    " ++ ["}"]) want,
    formCase s!"from_while_{o}" [] (["int n = same_top(0);", "while (n > 5) {"] ++ use "n" "    " ++ ["    n = 0;", "}"]) want ]

/-- 定数の書き方（前に置く宣言、文、式） -/
def constants (s : String) (k : Calc) : List (String × List String × List String × String × String) := [
  ("local", [], [s!"long q = {k.c};"], s!"{k.c}", "q"),
  ("local_const", [], [s!"const long q = {k.c};"], s!"{k.c}", "q"),
  ("both_variables", [], [s!"int p = {k.c};", s!"long q = {k.c};"], "p", "q"),
  ("both_const", [], [s!"const int p = {k.c};", s!"const long q = {k.c};"], "p", "q"),
  ("cast", [], [], s!"{k.c}", s!"({k.c} as long)"),
  ("hex", [], [s!"long q = 0x{String.ofList (Nat.toDigits 16 k.c.toNat)};"], s!"{k.c}", "q"),
  ("folded", [], [s!"long q = {k.c - 1} + 1;"], s!"{k.c}", "q"),
  ("auto", [], [s!"auto q = {k.c} as long;"], s!"{k.c}", "q"),
  ("global_const", [s!"const long STEP_{s} = {k.c};"], [], s!"{k.c}", s!"STEP_{s}"),
  ("short", [], [s!"short p = {k.c};", s!"long q = {k.c};"], "p", "q") ]

def constCases : List ExecCase :=
  calcs.flatMap fun k => [false, true].flatMap fun left => ((constants "" k).map (·.1)).filterMap fun tag =>
    let name := s!"const_{tag}_{k.op.name}{if left then "_left" else ""}"
    (constants s!"same_{name}" k).find? (·.1 == tag) |>.map fun (_, decls, pre, p, q) =>
      let e (c : String) : String := if left then s!"{c} {k.op.symbol} n" else s!"n {k.op.symbol} {c}"
      formCase name decls (["int n = same_top(0);"] ++ pre ++ [s!"int a = {e p};", s!"long b = {e q};", "println(\"{a} {b}\");"]) [s!"{k.narrow} {k.wide}"]

/-- 2つの式の間に書く文と、後の式での `n` の値 -/
def betweens : List (String × List String × Int) := [
  ("other_assignment", ["int z = n - 7;", "z = z + 1;"], top),
  ("other_expression", ["int z = n * 3;", "long y = n - one;"], top),
  ("call", ["int z = same_top(3);"], top),
  ("branch", ["if (n > 5) { a = a - 0; }"], top),
  ("block", ["{ int z = n - 7; a = a - 0 * z; }"], top),
  ("loop", ["for (int i = 0; i < 2; i++) { a = a - 0; }"], top),
  ("changed", ["n = n - 9;"], top - 9),
  ("changed_by_call", ["n = same_top(20);"], top - 20),
  ("changed_by_step", ["n--;"], top - 1) ]

def withCases : List ExecCase := betweens.map fun (tag, mid, n) =>
  let k : Calc := { op := .add, c := 1 }
  formCase s!"with_{tag}" [] (["int n = same_top(0);", "long one = 1;", "int a = n + 1;"] ++ mid ++ ["long b = n + one;", "println(\"{a} {b}\");"]) [s!"{k.narrow} {k.wide n}"]

/-- 式を書く場所（宣言、文、出力） -/
def places (s : String) : List (String × List String × List String × List String) :=
  let a := result .add .int .int top 1
  let b := result .add .int .long top 1
  [ ("one_text", [], ["println(\"{n + 1} {n + one}\");"], [s!"{a} {b}"]),
    ("arguments", [s!"void two_{s}(int x, long y) \{ println(\"\{x} \{y}\"); }"], [s!"two_{s}(n + 1, n + one);"], [s!"{a} {b}"]),
    ("array_literal", [], ["long[2] xs = [n + 1, n + one];", "println(\"{xs[0]} {xs[1]}\");"], [s!"{a} {b}"]),
    ("struct_literal", [s!"struct Both_{s}x \{ int x; long y; }"], [s!"Both_{s}x both = Both_{s}x\{x: n + 1, y: n + one};", "println(\"{both.x} {both.y}\");"], [s!"{a} {b}"]),
    ("push", [], ["long[] xs = [];", "xs.push(n + 1);", "xs.push(n + one);", "println(\"{xs[0]} {xs[1]}\");"], [s!"{a} {b}"]),
    ("comparison", [], ["bool x = (n + 1) > 0;", "bool y = (n + one) > 0;", "println(\"{x as int} {y as int}\");"], ["0 1"]),
    ("conditions", [], ["int k = 0;", "if ((n + 1) > 0) { k = k + 1; }", "if ((n + one) > 0) { k = k + 2; }", "println(\"{k}\");"], ["2"]),
    ("one_expression", [], ["long d = (n + one) - (n + 1);", "println(\"{d}\");"], ["4294967296"]),
    ("narrow_part", [], ["long d = (n + 1) + (n + one);", "println(\"{d}\");"], ["0"]),
    ("further", [], ["int x = (n + 1) / 2;", "long y = (n + one) / 2;", "println(\"{x} {y}\");"], ["-1073741824 1073741824"]),
    ("returned", [s!"long gap_{s}(int q) \{ int n = same_top(q); long one = 1; int a = n + 1; long b = n + one; return b - a; }"], [s!"println(\"\{gap_{s}(0)}\");"], ["4294967296"]),
    ("lambda", [], ["auto f = (int q) => { int m = -q; long one2 = 1; int a = m + 1; long b = m + one2; return b - a; };", "println(\"{f(0 - n)}\");"], ["4294967296"]) ]

def inCases : List ExecCase := ((places "").map (·.1)).filterMap fun tag =>
  (places s!"same_in_{tag}").find? (·.1 == tag) |>.map fun (_, decls, body, want) =>
    formCase s!"in_{tag}" decls (["int n = same_top(0);", "long one = 1;"] ++ body) want

def formCases : List ExecCase := fromCases ++ holderCases ++ constCases ++ withCases ++ inCases

end CmVerify.Items.Cm.Op07Same
