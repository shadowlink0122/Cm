import CmVerify.Items.Cm.Gen04.Bodies

/-!
# CM-GEN-04 の、ジェネリック構造体のメソッドの中のラムダと、ラムダの受け渡しの検査

- `method_echo_`、`method_field_`、`method_store_`、`static_echo_`: メソッドの本体のラムダ（仮引数、`self` のフィールドのキャプチャ、結果のフィールドへの代入、静的メソッド）
- `method_tag_`: 型パラメータと関係の無いフィールドを読むラムダ
- `handed_`、`made_`: ジェネリック関数の本体のラムダを、別のジェネリック関数へ渡す形と、戻り値にする形
- `row_`、`point_`、`wrap_`、`size_`: 型パラメータを使った型（`T*`、`Cell<T>`）を扱うラムダと、`__sizeof__(T)` を使うラムダ
- `plain_`: 型パラメータを使わないラムダ
- `slice_`: `T[]` の組み込みメソッド（ラムダと関数ポインタを受け取るものを含む）
-/

namespace CmVerify.Items.Cm.Gen04

open CmVerify.Gen
open CmVerify.Gen.Generic

/-- フィールドの前後に、決まった型のフィールドを置いた構造体 -/
def keepStruct : String := "struct Keep<U> { long n; U v; int z; }"

/-- 1つのメソッドだけを持つ `Keep<U>` で、`calls` を行う -/
def memberCase (name method : String) (k : Kind) (calls expect : List String) : ExecCase :=
  written s!"{name}_{k.tag}" (dedup (k.uses ++ [keepDecl k, keepStruct, fn "impl<U> Keep<U>" [method]]))
    ([s!"Keep<{k.ty}> o;", "o.n = 7000000001;", s!"o.v = {kept k 5};", "o.z = 1234567;"] ++ calls) expect

def memberCases (k : Kind) : List ExecCase :=
  let whole := say ("{o.n} " ++ k.view "o.v" ++ " {o.z}")
  let shown := fun (n : Nat) => s!"7000000001 {k.shown n} 1234567"
  [memberCase "method_echo" "U echo(U x) { const U*(U) f = (U y) => y; return f(x); }" k [s!"{k.ty} r = o.echo({kept k 6});", say (k.view "r"), whole] [k.shown 6, shown 5],
    memberCase "method_field" "U own() { const U*() f = () => self.v; return f(); }" k [s!"{k.ty} r = o.own();", say (k.view "r"), whole] [k.shown 5, shown 5],
    memberCase "method_store" "void store(U x) { const U*(U) f = (U y) => y; self.v = f(x); }" k [s!"o.store({kept k 6});", whole] [shown 6],
    memberCase "method_tag" "int tag(int k) { const int*(int) f = (int i) => i + self.z; return f(k); }" k ["int r = o.tag(1000);", say "{r}", whole] ["1235567", shown 5],
    memberCase "static_echo" "static U echo(U x) { const U*(U) f = (U y) => y; return f(x); }" k [s!"{k.ty} r = Keep<{k.ty}>::echo({kept k 6});", say (k.view "r"), whole] [k.shown 6, shown 5]]

/-- ジェネリック関数 `decls` を、値 `v`（番号5）と `w`（番号6）で呼ぶ -/
def bodyCase (name : String) (decls : List String) (k : Kind) (calls expect : List String) : ExecCase :=
  written s!"{name}_{k.tag}" (dedup (k.uses ++ [keepDecl k] ++ decls)) ([s!"{k.ty} v = {kept k 5};", s!"{k.ty} w = {kept k 6};"] ++ calls) expect

def bodyCases (k : Kind) : List ExecCase :=
  let r := fun (call : String) => [s!"{k.ty} r = {call};", say (k.view "r")]
  [bodyCase "handed" ["<T> T call_it(T*(T) f, T x) { return f(x); }", "<T> T hand_over(T x) { return call_it((T y) => y, x); }"] k (r "hand_over(w)") [k.shown 6],
    bodyCase "made" ["<T> T*(T) maker(T x) { return (T y) => y; }"] k ([s!"const {k.ty}*({k.ty}) f = maker(v);"] ++ r "f(w)") [k.shown 6],
    bodyCase "row" [fn "<T> T from_row(T* p, int i)" ["const T*(T*, int) f = (T* q, int j) => q[j];", "return f(p, i);"]] k ([s!"{k.ty}[3] xs = [v, v, w];"] ++ r "from_row(&xs[1], 1)") [k.shown 6],
    bodyCase "point" [fn "<T> void write_at(T* p, T x)" ["const void*(T*) f = (T* q) => { *q = x; };", "f(p);"]] k ([s!"{k.ty}[3] xs = [v, v, v];", "write_at(&xs[1], w);"] ++ ["xs[0]", "xs[1]", "xs[2]"].flatMap fun e => [s!"{k.ty} o{(e.splitOn "[")[1]!.take 1} = {e};", say (k.view s!"o{(e.splitOn "[")[1]!.take 1}")]) [k.shown 5, k.shown 6, k.shown 5],
    bodyCase "wrap" ["struct Cell<U> { long n; U v; int z; }", fn "<T> T from_cell(Cell<T> c)" ["const T*(Cell<T>) f = (Cell<T> d) => d.v;", "return f(c);"]] k (["Cell<" ++ k.ty ++ "> c;", "c.v = w;"] ++ r "from_cell(c)") [k.shown 6],
    bodyCase "size" [fn "<T> ulong room(T x)" ["const ulong*() f = () => __sizeof__(T);", "return f();"]] k [say "{room(v)}"] [toString k.size],
    bodyCase "plain" [fn "<T> int count(T x, int n)" ["const int*(int) f = (int i) => i * n;", "return f(3);"]] k [say "{count(v, 1000007)}"] ["3000021"]]

/-- ジェネリック関数の本体で、`T[]` の組み込みメソッドを使う検査（`T` が `int` の特殊化は、`int[]` に使ったときと同じ結果になる） -/
def sliceMethodCases : List ExecCase :=
  let mk (name decl : String) (body expect : List String) : ExecCase := written s!"slice_{name}" [decl] (["int[] a = [3, 1, 2];"] ++ body) expect
  [mk "map" "<T, U> U[] convert(T[] xs, U*(T) f) { return xs.map(f); }" ["int[] b = convert(a, (int x) => x * 10);", say "{b.len()} {b[0]} {b[2]}"] ["3 30 20"],
    mk "filter" "<T> T[] chosen(T[] xs, bool*(T) p) { return xs.filter(p); }" ["int[] b = chosen(a, (int x) => x > 1);", say "{b.len()} {b[0]} {b[1]}"] ["2 3 2"],
    mk "includes" "<T: Eq> bool holds(T[] xs, T x) { return xs.includes(x); }" [say "{holds(a, 2)} {holds(a, 5)}"] ["true false"],
    mk "sort" "<T: Ord> T[] ordered(T[] xs) { return xs.sort(); }" ["int[] b = ordered(a);", say "{b[0]} {b[1]} {b[2]}"] ["1 2 3"],
    mk "first" "<T> T head(T[] xs) { return xs.first(); }" [say "{head(a)}"] ["3"]]

end CmVerify.Items.Cm.Gen04
