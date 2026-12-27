import CmVerify.Items.Cm.Gen01.Infer

/-!
# CM-GEN-01 の、名前の検査と、文書の例

- `param_`: 型パラメータの名前（1文字、単語、数字つき、同じプログラムのほかの名前と同じ名前）
- `rename_`: 型パラメータの名前と順序が違うジェネリック関数どうしの呼び出し（束縛の取り違えを見つける）
- `special_`: 特殊化した関数どうしの取り違え（似た名前の関数と型、多数の型引数）
- `spec_`: 仕様とチュートリアルの例
-/

namespace CmVerify.Items.Cm.Gen01

open CmVerify.Gen
open CmVerify.Gen.Generic

/-! ## 型パラメータの名前 -/

/-- 型パラメータの名前だけを変えた関数の組（値、内側の位置、ローカル変数、大きさ） -/
def namedDecls (tag p : String) : List String := [
  s!"<{p}> {p} same_{tag}({p} a) \{ {p} t = a; return t; }", s!"<{p}> {p} at_{tag}({p}[] xs, int i) \{ return xs[i]; }", s!"<{p}> void put_{tag}({p}* q, {p} v) \{ *q = v; }",
  s!"<{p}> ulong size_{tag}({p} a) \{ return __sizeof__({p}); }", s!"<{p}> ulong room_{tag}({p} a) \{ return __sizeof__({p}[4]); }" ]

def spotTypes : List String := ["struct Spot { int x; long y; long z; }"]

/-- 値の受け渡しの検査と、大きさの検査を分ける -/
def namedCases (tag p : String) (extra : List String := []) : List ExecCase :=
  let decls := spotTypes ++ extra ++ namedDecls tag p
  let on := fun (f x : String) => hole s!"{f}_{tag}({x})"
  let setup := ["long a = 7000000001;", "string s = \"ab\";", "Spot q = Spot{x: 1, y: 7000000002, z: 3};", "tiny t = -5 as tiny;"]
  [ written s!"param_{tag}" decls (setup ++ [
      s!"long r = same_{tag}(a);", s!"string u = same_{tag}(s);", s!"Spot v = same_{tag}(q);", "string[] ws = [\"c\", \"de\"];", "long w = 1;", s!"put_{tag}(&w, a);",
      say ("{r} {u} {v.x} {v.y} {v.z} " ++ on "at" "ws, 1" ++ " {w} " ++ on "same" "t")]) ["7000000001 ab 1 7000000002 3 de 7000000001 -5"],
    written s!"param_size_{tag}" decls (setup ++ [say (" ".intercalate (["a", "q", "t", "s"].map (on "size")))]) ["8 24 1 8"],
    written s!"param_room_{tag}" decls (setup ++ [say (" ".intercalate (["a", "q", "t"].map (on "room")))]) ["32 96 4"] ]

/-- 型パラメータと同じ名前の、ほかの宣言 -/
def sharedNames : List (String × List String) := [
  ("function", ["int Mark(int n) { return n + 1; }"]), ("struct", ["struct Mark { tiny only; }"]), ("alias", ["typedef Mark = tiny;"]),
  ("enum", ["enum Mark { One, Two }"]), ("payload", ["enum Mark { One(long), Two }"]), ("generic", ["struct Mark<A> { A v; }"]),
  ("interface", ["interface Mark { int id(); }"]), ("other_alias", ["typedef Other = tiny;"]) ]

def nameCases : List ExecCase :=
  [("t", "T"), ("u", "U"), ("k", "K"), ("elem", "Elem"), ("tt", "TT"), ("tkey", "TKey"), ("t1", "T1"), ("lower", "item"), ("low_t", "t0"), ("value", "Value")].flatMap (fun (tag, p) => namedCases tag p) ++
  sharedNames.map fun (tag, extra) => (namedCases s!"like_{tag}" "Mark" extra).head!

/-! ## 名前と順序の違う型パラメータ -/

/-- 同じプログラムにまとめるために、関数の名前へ検査の名前を付ける -/
def renamed (tag : String) (decls body expect : List String) : ExecCase :=
  let name := fun (l : String) => ["inner", "outer", "turned"].foldl (fun acc f => acc.replace (f ++ "(") (s!"{f}_{tag}(")) (l.replace "inner<" s!"inner_{tag}<")
  written s!"rename_{tag}" (decls.map name) (body.map name) expect

def renameCases : List ExecCase := [
  renamed "swapped" [
      "<A, B> B inner(A a, B b) { return b; }", "<B, A> A outer(B b, A a) { return inner(b, a); }", "<A, B> A turned(A a, B b) { return inner(b, a); }" ]
    ["long l = 7000000003;", "string s = \"ab\";", "string r = outer(l, s);", "long q = outer(s, l);", "long t = turned(l, s);", "string u = turned(s, l);", say "{r} {q} {t} {u}"]
    ["ab 7000000003 7000000003 ab"],
  renamed "given" [
      "<A, B> B inner(A a, B b) { return b; }", "<B, A> A outer(B b, A a) { return inner<B, A>(b, a); }", "<A, B> A turned(A a, B b) { return inner<B, A>(b, a); }" ]
    ["long l = 7000000004;", "string s = \"ab\";", "string r = outer(l, s);", "long q = outer(s, l);", "long t = turned(l, s);", "string u = turned(s, l);", say "{r} {q} {t} {u}"]
    ["ab 7000000004 7000000004 ab"],
  renamed "three" [
      "<X, Y, Z> Y middle(X x, Y y, Z z) { return y; }", "<Z, X, Y> Z pass_z(Z z, X x, Y y) { return middle(x, z, y); }", "<Y, Z, X> X pass_x(Y y, Z z, X x) { return middle(z, x, y); }" ]
    ["tiny t = -6 as tiny;", "double d = 2.5;", "string s = \"abc\";", "tiny r = pass_z(t, d, s);", "double q = pass_z(d, s, t);", "string u = pass_x(t, d, s);", "tiny v = pass_x(s, d, t);", say "{r} {q} {u} {v}"]
    ["-6 2.5 abc -6"],
  renamed "sizes" [
      fn "<A, B> ulong inner(A a, B b)" ["ulong x = __sizeof__(A);", "ulong y = __sizeof__(B);", "return x * 100 + y;"], "<B, A> ulong outer(B b, A a) { return inner(a, b) * 10000 + inner(b, a); }" ]
    ["tiny t = 1 as tiny;", "long l = 2;", say "{outer(t, l)} {outer(l, t)}"] ["8010108 1080801"],
  renamed "same_type" ["<A, B> B inner(A a, B b) { return b; }", "<B, A> A outer(B b, A a) { return inner(b, a); }"]
    ["long a = 5;", "long b = 6;", "long r = outer(a, b);", "long q = outer(b, a);", say "{r} {q}"] ["6 5"],
  renamed "wrapped" [boxDecl, "<T> ulong inner(T a) { return __sizeof__(T); }", fn "<T> ulong outer(T a)" ["Box<T> b;", "b.v = a;", "T[] xs;", "xs.push(a);", "return inner(b) * 100 + inner(xs) * 10 + inner(a);"]]
    ["tiny t = 1 as tiny;", "long l = 2;", say "{outer(t)} {outer(l)}"] [s!"{100 + (slice "tinies" tiny).size * 10 + 1} {800 + (slice "longs" long).size * 10 + 8}"],
  renamed "pointer" ["<T> ulong inner(T a) { return __sizeof__(T); }", "<T> ulong outer(T a) { return inner(&a) * 100 + inner(a); }"] ["tiny t = 1 as tiny;", say "{outer(t)}"] ["801"] ]

/-! ## 特殊化どうしの取り違え -/

def specialCases : List ExecCase := [
  written "special_similar_functions" [sameDecl, "<T> T same_int(T a) { return a; }", "int same_long(int a) { return a + 1; }", "<T> T sam(T a) { return a; }"]
    ["int i = 1;", "long l = 7000000005;", say "{same(i)} {same(l)} {same_int(i)} {same_int(l)} {same_long(i)} {sam(l)}"] ["1 7000000005 1 7000000005 2 7000000005"],
  written "special_similar_types" [sizeDecl, "struct Int { long a; long b; }", "struct String { long a; long b; long c; }", "struct slice_int { long a; long b; long c; long d; }"]
    ["int i = 1;", "string s = \"a\";", "int[] xs = [1];", "Int p = Int{a: 1, b: 2};", "String q = String{a: 1, b: 2, c: 3};", "slice_int r = slice_int{a: 1, b: 2, c: 3, d: 4};",
     say "{size_by(i)} {size_by(p)} {size_by(s)} {size_by(q)} {size_by(xs)} {size_by(r)}"] [s!"4 16 8 24 {(slice "ints" int).size} 32"],
  written "special_pointer_name" [sizeDecl, "struct ptr_int { long a; long b; long c; }"]
    ["int i = 1;", "int* p = &i;", "ptr_int s = ptr_int{a: 1, b: 2, c: 3};", say "{size_by(p)} {size_by(s)}"] ["8 24"],
  written "special_pointer_box" [boxDecl, "struct ptr_int { long a; long b; long c; }", "<T> T open(Box<T> b) { return b.v; }"]
    ["int i = 7;", "Box<int*> p;", "p.v = &i;", "Box<ptr_int> s;", "s.v = ptr_int{a: 1, b: 2, c: 3};", "ptr_int r = open(s);", "int* q = open(p);", say "{*q} {r.a} {r.b} {r.c}"] ["7 1 2 3"],
  written "special_namespaces" [sameDecl, sizeDecl, "namespace a { struct Spot { int x; } }", "namespace b { struct Spot { long x; long y; } }"]
    ["a::Spot p = a::Spot{x: 1};", "b::Spot q = b::Spot{x: 7000000006, y: 7000000007};", "a::Spot r = same(p);", "b::Spot s = same(q);", say "{r.x} {s.x} {s.y} {size_by(p)} {size_by(q)}"] ["1 7000000006 7000000007 4 16"],
  written "special_pairs" [pairDecl, fn "<A, B> ulong sizes(A a, B b)" ["ulong x = __sizeof__(A);", "ulong y = __sizeof__(B);", "return x * 100 + y;"]]
    ["Pair<int, long> p;", "Pair<tiny, tiny> q;", "int i = 1;", "long l = 2;", say "{sizes(p, i)} {sizes(i, p)} {sizes(q, l)} {sizes(l, q)} {sizes(i, l)}"] ["1604 416 208 802 408"],
  -- 同じ関数を、1つのプログラムで40の型に特殊化する
  written "special_many" ((List.range many).map (fun i => s!"struct S{i} \{ {" ".intercalate ((List.range (i + 1)).map fun j => s!"tiny f{j};")} }") ++ [sizeDecl, sameDecl])
    ((List.range many).flatMap fun i => [s!"S{i} s{i};", s!"s{i}.f{i} = {i + 1} as tiny;", s!"S{i} r{i} = same(s{i});", say (hole s!"size_by(s{i})" ++ " " ++ hole s!"r{i}.f{i}")])
    ((List.range many).map fun i => s!"{i + 1} {i + 1}") ]
where
  many : Nat := 40

/-! ## 仕様とチュートリアルの例 -/

def exampleCases : List ExecCase := [
  written "spec_make_pair" ["struct Pair<T, U> {\n    T first;\n    U second;\n}", fn "<T, U> Pair<T, U> make_pair(T first, U second)" ["Pair<T, U> p;", "p.first = first;", "p.second = second;", "return p;"]]
    ["const Pair<int, string> p = make_pair(1, \"one\");", say "{p.first} {p.second}"] ["1 one"],
  written "spec_swap_first" [fn "<T> void swap(T* a, T* b)" ["T tmp = *a;", "*a = *b;", "*b = tmp;"], "<T> T first(T[] xs) { return xs[0]; }"]
    ["int a = 1;", "int b = 2;", "swap(&a, &b);", say "{a} {b}", "int[] xs = [10, 20, 30];", say "{first(xs)}"] ["2 1", "10"],
  written "spec_mapv" [fn "<T, U> U[] mapv(T[] xs, U*(T) f)" ["U[] out = [];", "for (int i = 0; i < xs.len(); i++) {", "    out.push(f(xs[i]));", "}", "return out;"]]
    ["int[] xs = [1, 2, 3];", "double[] ds = mapv(xs, (int x) => x * 0.5);", say "{ds[0]} {ds[1]} {ds[2]}", "double[] es = mapv<int, double>(xs, (int x) => x * 0.25);", say "{es[0]} {es[1]} {es[2]}"] ["0.5 1 1.5", "0.25 0.5 0.75"],
  written "spec_second" [secondDecl, "<T> void copy_to(T* dst, T* src) { *dst = *src; }", "struct Point { int x; int y; }"]
    ["double half = 0.5;", "int n = 7;", "double d = second(half, n);", say "{d}", "long big = 3000000000;", "long m = second(1, big);", say "{m}", "Point p = Point{x: 9, y: 9};", "Point q = second(p, {x: 1, y: 2});", say "{q.x} {q.y}"]
    ["7", "3000000000", "1 2"],
  written "spec_wrap_twice" ["struct Box<T> { T v; }", "impl<T> Box<T> {\n    static Box<T> new(T v) { return Box<T>{v: v}; }\n}", fn "<T> Box<Box<T>> wrap_twice(T x)" ["Box<T> inner = Box<T>::new(x);", "return Box<Box<T>>::new(inner);"]]
    ["Box<Box<int>> bi = wrap_twice(42);", "Box<Box<string>> bs = wrap_twice(\"deep\");", say "{bi.v.v} {bs.v.v}"] ["42 deep"],
  written "spec_max" ["<T: Ord> T bigger(T a, T b) { return a > b ? a : b; }"] ["int a = bigger(3, 9);", say "{a} {bigger(2.5, 1.5)}"] ["9 2.5"] ]

/-! ## 取り込んだ関数 -/

/-- 標準ライブラリのジェネリック関数を、型引数を書いて呼ぶ検査（取り込み方によらず、同じ関数を呼べることだけを確かめる。型引数が結果に届くことは、`only_` で確かめる） -/
def importCases : List ExecCase :=
  let mk (name path : String) : ExecCase := { name := s!"import_{name}_explicit", imports := [path], body := ["uint n = size_of<int>();", say "{n}"], expect := lines ["4"] }
  [mk "named" "std::mem::size_of", mk "wildcard" "std::mem::*"]

end CmVerify.Items.Cm.Gen01
