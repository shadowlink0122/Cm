import CmVerify.Gen.Generic.Build
import CmVerify.Spec.Bound

/-!
# CM-GEN-05 の、コンパイルエラーになるプログラムの検査

- `reject_call_`: 境界を満たさない型引数での呼び出し
- `reject_unary_`、`reject_binary_`: 演算子の境界を満たさない型引数での呼び出し
- `reject_body_`: ジェネリック関数の本体の、宣言した境界では許されない使い方
- `reject_decl_`: 誤った宣言
- `accept_`: 同じ宣言を使う正しいプログラム（拒否の理由が、確かめたい1行だけであることを確かめる）

診断の文面は、`docs/tutorials/ja/advanced/operators.md`、`docs/architecture/generics/instantiation-diagnostics.md`、`docs/tutorials/ja/stdlib/core-utils.md` にあるものを確かめ、無いものは、型検査がエラーを出したことだけを確かめる。
-/

namespace CmVerify.Items.Cm.Gen05

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec.Bound (Bound)

/-- 境界の不充足の診断（文書の文面） -/
private def unmet (type : String) (b : Bound) (f : String) (param : String := "T") : List String :=
  [s!"Type '{type}' does not satisfy constraint '{b.text}' for type parameter '{param}' in function '{f}'"]

/-- 型検査の診断（文書に文面が無いもの） -/
private def anyError : List String := ["error: ", " --> "]

private def probe : Bound := .one "Probe"
private def rank : Bound := .one "Rank"

/-- `Full` は両方の、`Half` は `Probe` だけのインターフェースを実装する。`Near` は、同じ名前のメソッドを持つが、どちらも実装しない -/
private def types : List String := [
  "interface Probe { int tell(); }", "interface Rank { int rank(); }",
  "struct Full { int n; }", "impl Full for Probe { int tell() { return self.n + 100; } }", "impl Full for Rank { int rank() { return self.n + 200; } }",
  "struct Half { int n; }", "impl Half for Probe { int tell() { return self.n + 300; } }",
  "struct Near { int n; }", "impl Near { int tell() { return self.n + 400; } }",
  "struct Num { int n; }", "impl Num for Add { operator Num +(Num o) { return Num{n: self.n + o.n}; } }", "impl Num for Ord { operator bool <(Num o) { return self.n < o.n; } }", "impl Num { int minus() { return 0 - self.n; } }"]

private def functions : List String := [
  "<T: Probe> int run_one(T v) { return v.tell(); }",
  "<T: Probe + Rank> int run_two(T v) { return v.tell() + v.rank(); }",
  "<T: Probe, U: Rank> int run_pair(T a, U b) { return a.tell() + b.rank(); }",
  "<T: Probe> int run_list(T[] xs) { return xs[0].tell(); }",
  "<T: Probe> int run_ref(T* p) { return p->tell(); }",
  "<T: Neg> T negate(T x) { return -x; }",
  "<T: BitNot> T invert(T x) { return ~x; }",
  "<T: Ord> T top(T a, T b) { return a > b ? a : b; }",
  "<T: Add> T sum(T a, T b) { return a + b; }"]

private def values : List String := ["Full full = {n: 1};", "Half half = {n: 2};", "Near near = {n: 3};", "Num num = {n: 4};"]

/-- 呼び出しが誤っているもの（名前、文、診断） -/
def wrongCalls : List (String × List String × List String) := [
  ("call_missing", ["int r = run_one(num);"], unmet "Num" probe "run_one"),
  ("call_inherent", ["int r = run_one(near);"], unmet "Near" probe "run_one"),
  ("call_half", ["int r = run_two(half);"], unmet "Half" (.all probe rank) "run_two"),
  ("call_first", ["int r = run_pair(near, full);"], unmet "Near" probe "run_pair"),
  ("call_second", ["int r = run_pair(full, half);"], unmet "Half" rank "run_pair" "U"),
  ("call_given", ["int r = run_one<Near>(near);"], unmet "Near" probe "run_one"),
  ("call_list", ["Near[] xs = [];", "xs.push(near);", "int r = run_list(xs);"], unmet "Near" probe "run_list"),
  ("call_pointer", ["int r = run_ref(&near);"], unmet "Near" probe "run_ref"),
  ("call_int", ["int r = run_one(5);"], unmet "int" probe "run_one"),
  ("unary_negate_string", ["string s = \"a\";", "string r = negate(s);"], unmet "string" (.one "Neg") "negate"),
  ("unary_negate_bool", ["bool b = true;", "bool r = negate(b);"], unmet "bool" (.one "Neg") "negate"),
  ("unary_negate_struct", ["Num r = negate(num);"], unmet "Num" (.one "Neg") "negate"),
  ("unary_invert_double", ["double d = 2.5;", "double r = invert(d);"], unmet "double" (.one "BitNot") "invert"),
  ("unary_invert_string", ["string s = \"a\";", "string r = invert(s);"], unmet "string" (.one "BitNot") "invert"),
  ("unary_invert_struct", ["Num r = invert(num);"], unmet "Num" (.one "BitNot") "invert"),
  ("binary_add_int", ["int r = sum(1, 2);"], unmet "int" (.one "Add") "sum"),
  ("binary_add_struct", ["Full r = sum(full, full);"], unmet "Full" (.one "Add") "sum"),
  ("binary_order_struct", ["Near r = top(near, near);"], unmet "Near" (.one "Ord") "top") ]

/-- 本体が誤っているもの（名前、宣言、使う文、診断） -/
def wrongBodies : List (String × List String × List String × List String) := [
  ("body_minus", ["<T> T wrong(T x) { return -x; }"], ["int r = wrong(5);"], ["type parameter 'T' uses operator '-' but no declared bound provides it (declare <T: Neg>)"]),
  ("body_tilde", ["<T: Ord> T wrong(T x) { return ~x; }"], ["int r = wrong(5);"], ["type parameter 'T' uses operator '~' but no declared bound provides it (declare <T: Ord + BitNot>)"]),
  ("body_unbound", ["<T> int wrong(T x) { return run_one(x); }"], ["int r = wrong(full);"], unmet "T" probe "run_one"),
  ("body_other", ["<T: Rank> int wrong(T x) { return run_one(x); }"], ["int r = wrong(full);"], unmet "T" probe "run_one"),
  ("body_convert", ["<T: Rank> int wrong(T x) { Probe p = x as Probe; return p.tell(); }"], ["int r = wrong(half);"], anyError),
  ("body_method", ["<T: Rank> int wrong(T x) { x.tell(); return 0; }"], ["int r = wrong(full);"], anyError),
  ("body_undeclared", ["<T: Probe> int wrong(T x) { x.nothing(); return 0; }"], ["int r = wrong(full);"], anyError) ]

/-- 宣言が誤っているもの -/
def wrongDecls : List (String × List String × List String × List String) := [
  ("decl_impl_neg", ["impl Num for Neg { operator Num -() { return Num{n: 0 - self.n}; } }"], [], anyError),
  ("decl_impl_bitnot", ["impl Num for BitNot { operator Num ~() { return Num{n: ~self.n}; } }"], [], anyError),
  ("decl_unknown", ["<T: Nothing> int wrong(T x) { return 1; }"], [], anyError),
  ("decl_type", ["<T: int> int wrong(T x) { return 1; }"], [], ["error: "]),
  ("decl_struct", ["<T: Full> int wrong(T x) { return 1; }"], ["int r = wrong(full);"], anyError),
  ("decl_field", ["struct Held<U: Probe> { U v; }"], ["Held<Near> h;", "h.v = near;", "int r = h.v.n;"], anyError) ]

private def rejected (name : String) (more body text : List String) : ExecCase :=
  { name := s!"reject_{name}", decls := types ++ functions ++ more, body := values ++ body, expect := [], ending := .reject text }

def rejectCases : List ExecCase :=
  wrongCalls.map (fun (n, body, text) => rejected n [] body text) ++ (wrongBodies ++ wrongDecls).map (fun (n, more, body, text) => rejected n more body text) ++
    [{ name := "reject_core_abs", decls := [], imports := ["std::core::abs"], body := ["string s = \"a\";", "string r = abs(s);"], expect := [], ending := .reject (unmet "string" (.all (.one "Ord") (.one "Neg")) "abs") }]

/-- 拒否の検査と同じ宣言を使う、正しいプログラム -/
def acceptCases : List ExecCase := [
  written "accept_calls" (types ++ functions) (values ++ ["Half[] xs = [];", "xs.push(half);", "int a = run_one(full);", "int b = run_one(half);", "int c = run_two(full);", "int d = run_pair(half, full);", "int e = run_list(xs);", "int f = run_ref(&full);",
      "int g = near.tell();", say "{a} {b} {c} {d} {e} {f} {g}"]) ["101 302 302 503 302 101 403"],
  written "accept_operators" (types ++ functions) (values ++ ["Num other = {n: 9};", "Num s = sum(num, other);", "Num t = top(num, other);", "int m = num.minus();", say "{negate(5)} {invert(5)} {top(3, 8)} {s.n} {t.n} {m}"]) ["-5 -6 8 13 9 -4"],
  written "accept_bodies" (types ++ functions ++ ["<T: Probe + Rank> int right(T x) { int a = run_one(x); Rank r = x as Rank; return a * 1000 + r.rank(); }", "<T: Neg + BitNot> T both(T x) { return -(~x); }", "struct Held<U: Probe> { U v; }"])
    (values ++ ["Held<Half> h;", "h.v = half;", "int a = right(full);", "int b = both(6);", say "{a} {b} {h.v.n}"]) ["101201 7 2"] ]

end CmVerify.Items.Cm.Gen05
