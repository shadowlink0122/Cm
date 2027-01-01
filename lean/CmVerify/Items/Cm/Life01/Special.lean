import CmVerify.Items.Cm.Life01.Sites

/-!
# CM-LIFE-01 のうち、表に入らないもの

- `example_*`: 文書の例
- `push_*`: ゼロ値のスライスへ、要素を足す
- `text_*`: ゼロ値の `string` が、空文字列と等しい
- `function_*`: 関数ポインタのゼロ値
- `use_*`: ゼロ値のまま使う（複合代入、条件、ループの上限、キャプチャなど）
- `large_*`: 大きい固定長配列と構造体
- `inside_*`: ジェネリック関数の中の、型引数を含む型の宣言
- `constructor_*`: コンストラクタを持つ構造体
- `rest_*`: 宣言の一部だけに値を書いたときの、残り
-/

namespace CmVerify.Items.Cm.Life01

open CmVerify.Gen
open CmVerify.Gen.Zero

def exampleCases : List ExecCase := [
  -- `docs/design/CANONICAL_SPEC.md` の10.6節
  written "example_locals" ["dirty(5);", "example_locals();"] ["0 0 false", "0 true true"]
    [dirty, fn "void example_locals()" ["int a;        // 0", "double d;     // 0.0", "bool b;       // false", "string s;     // \"\"", "int* p;       // null", "int*(int) f;  // null（呼び出しは未定義動作）",
      "println(\"{a} {d} {b}\");", "bool q = p == null;", "bool r = f == null;", "println(\"{s.len()} {q} {r}\");"]],
  written "example_generic" ["dirty(5);", "string s = zero_like(\"abc\");", "bool empty = s == \"\";", "println(\"{zero_like(5)} {zero_like(2.5)} {zero_like(true)} {empty}\");"] ["0 0 false true"]
    [dirty, "<T> T zero_like(T sample) {\n    T z;\n    return z;\n}"],
  -- `docs/tutorials/ja/basics/variables.md` の「基本的な宣言」と「複数変数の宣言」
  written "example_declare" ["dirty(5);", "println(example_declare());"] ["0 10"] [dirty, fn "string example_declare()" ["int x;", "int y = 10;", "return \"{x} {y}\";"]],
  written "example_several" ["dirty(5);", "println(example_several());"] ["0 0 0 1 2 3"]
    [dirty, fn "string example_several()" ["int a, b, c;", "int x = 1;", "int y = 2;", "int z = 3;", "return \"{a} {b} {c} {x} {y} {z}\";"]],
  -- `docs/tutorials/ja/basics/arrays.md` の「基本的な使い方」と「要素のアクセス」
  written "example_array" ["dirty(5);", "println(example_array());"] ["0 0 10 0 0"]
    [dirty, fn "string example_array()" ["int[5] numbers;", "int first = numbers[0];", "numbers[1] = 10;", "return \"{first} {numbers[0]} {numbers[1]} {numbers[2]} {numbers[4]}\";"]],
  written "example_sizes" ["dirty(5);", "println(example_sizes());"] ["6 3 4 0"]
    [dirty, "const int N = 2;", fn "string example_sizes()" ["int[(1 + 2) * 2] b;", "int[N + 1] c;", "int[sizeof(int)] d;", "int s = 0;",
      "for (int x in b) { if (x != 0) { s++; } }", "for (int x in c) { if (x != 0) { s++; } }", "for (int x in d) { if (x != 0) { s++; } }", "return \"{b.len()} {c.len()} {d.len()} {s}\";"]],
  -- `docs/tutorials/ja/types/structs.md` の「デフォルト値」「デフォルトコンストラクタ」「C/C++スタイルの単一宣言（宣言子）」
  written "example_config" ["dirty(5);", "println(example_config());"] ["0 false 30 false"]
    [dirty, "struct Config { int timeout; bool debug; }", fn "string example_config()" ["Config cfg;", "string before = \"{cfg.timeout} {cfg.debug}\";", "cfg.timeout = 30;", "cfg.debug = false;", "return before + \" {cfg.timeout} {cfg.debug}\";"]],
  written "example_origin" ["Origin origin;", "println(\"({origin.x}, {origin.y})\");"] ["(0, 0)"]
    ["struct Origin { int x; int y; }", "impl Origin {\n    self() {\n        self.x = 0;\n        self.y = 0;\n    }\n}"],
  written "example_declarators" ["println(STR.str.mem);", "STR.str.mem = 42;", "println(STR.str.mem);", "dirty(5);", "println(example_declarators());"] ["0", "42", "0 0 0"]
    [dirty, "struct {\n    struct {\n        int mem;\n    } str;\n} STR;", "struct Outer {\n    struct Inner {\n        int mem;\n    } a, b;\n    enum { FAST, SLOW } mode;\n};",
      fn "string example_declarators()" ["Outer o;", "int m = o.mode as int;", "return \"{o.a.mem} {o.b.mem} {m}\";"]] ]

/-- スライスを持つ場所の1つ（宣言と、スライスを指す式） -/
structure Place where
  name : String
  /-- 要素の型から、関数の外の宣言を作る -/
  outer : String → List String := fun _ => []
  /-- 要素の型から、関数の中の宣言を作る -/
  local_ : String → List String
  place : String
  /-- 変わらないはずの、もう1つのスライス -/
  other : Option String := none

/-- 前後にフィールドのある、スライスを持つ構造体 -/
def sliceHolder (t : String) : List String := [s!"struct In \{ tiny front; {t}[] v; tiny back; }"]

/-- スライスを、入れ子の構造体と固定長配列の中に持つ構造体 -/
def sliceOuter (t : String) : List String := sliceHolder t ++ [s!"struct Out \{ tiny head; In one; {t}[][2] rows; In[2] ins; }"]

def slicePlaces : List Place := [
  { name := "variable", local_ := fun t => [s!"{t}[] v;", s!"{t}[] w;"], place := "v", other := some "w" },
  { name := "field", outer := sliceHolder, local_ := fun _ => ["In h;", "In k;"], place := "h.v", other := some "k.v" },
  { name := "pointer", outer := sliceHolder, local_ := fun _ => ["In h;", "In* p = &h;"], place := "p->v" },
  { name := "omitted", outer := sliceHolder, local_ := fun _ => ["In h = In { front: 1 };", "In k = In { back: 1 };"], place := "h.v", other := some "k.v" },
  { name := "static", local_ := fun t => [s!"static {t}[] v;"], place := "v" },
  { name := "generic", outer := fun _ => ["<T> T zero_like(T sample) {\n    T z;\n    return z;\n}"], local_ := fun t => [s!"{t}[] sample = [ELEMENT];", s!"{t}[] v = zero_like(sample);", "sample.pop();"], place := "v", other := some "sample" },
  { name := "generic_struct", outer := fun _ => ["struct Two<A, B> { A a; B b; }"], local_ := fun t => [s!"Two<{t}[], long> p;"], place := "p.a" },
  { name := "returned", outer := fun t => sliceHolder t ++ [fn "In made()" ["In h;", "return h;"]], local_ := fun _ => ["In h = made();", "In k = made();"], place := "h.v", other := some "k.v" },
  { name := "element", local_ := fun t => [s!"{t}[][3] a;"], place := "a[1]", other := some "a[2]" },
  { name := "nested", outer := sliceOuter, local_ := fun _ => ["Out o;"], place := "o.one.v", other := some "o.ins[0].v" },
  { name := "row", outer := sliceOuter, local_ := fun _ => ["Out o;"], place := "o.rows[1]", other := some "o.rows[0]" },
  { name := "inner", outer := sliceOuter, local_ := fun _ => ["Out o;"], place := "o.ins[1].v", other := some "o.ins[0].v" },
  { name := "omitted_nested", outer := sliceOuter, local_ := fun _ => ["Out o = Out { head: 1 };"], place := "o.one.v", other := some "o.ins[0].v" },
  { name := "static_field", outer := sliceHolder, local_ := fun _ => ["static In h;"], place := "h.v" },
  { name := "global_field", outer := fun t => [s!"struct \{ tiny front; {t}[] v; } g_h;"], local_ := fun _ => [], place := "g_h.v" } ]

/-- スライスの要素の型（要素の型、足す要素、要素を文字列にする式） -/
def sliceElements : List (String × String × String × String × (String → String)) :=
  [("ints", "int", "-70001", "12", fun e => "{" ++ e ++ "}"), ("texts", "string", "\"a\"", "\"bc\"", fun e => "{" ++ e ++ "}")]

/-- ゼロ値のスライスの長さを調べてから、要素を2つ足して、別の変数へ受けて読む（`a[1][0]` と続けて書くと、今の `cm` ではコンパイルできない場所がある） -/
def pushCases : List (String × List ExecCase) := sliceElements.map fun (tag, t, a, b, show_) => (tag, slicePlaces.map fun p =>
  let name := s!"push_{p.name}_{tag}"
  let setup := (p.local_ t).map (·.replace "ELEMENT" a)
  let rest := match p.other with
    | some o => s!" \{{o}.len()}"
    | none => ""
  written name ["dirty(5);", s!"println({name}());"] [s!"0 true 2 {(a.replace "\"" "")} {(b.replace "\"" "")}{if p.other.isSome then " 0" else ""}"]
    ([dirty] ++ p.outer t ++ [fn s!"string {name}()" (setup ++ [s!"{t}[] none_yet = [];", s!"bool same = {p.place} == none_yet;", s!"string before = \"\{{p.place}.len()} \{same}\";", s!"{p.place}.push({a});", s!"{p.place}.push({b});",
      s!"{t}[] got = {p.place};", s!"return before + \" \{got.len()} {show_ "got[0]"} {show_ "got[1]"}{rest}\";"])]))

/-- `string` を持つ場所（宣言と、文字列を指す式） -/
def textPlaces : List (String × List String × List String × String) := [
  ("variable", [], ["string v;"], "v"),
  ("generic", ["<T> T zero_like(T sample) {\n    T z;\n    return z;\n}"], ["string v = zero_like(\"abc\");"], "v"),
  ("static", [], ["static string v;"], "v"),
  ("field", ["struct Tag { int id; string name; }"], ["Tag t;"], "t.name"),
  ("element", [], ["string[3] a;"], "a[1]"),
  ("grid", [], ["string[2][2] a;"], "a[1][0]"),
  ("nested", ["struct Tag { int id; string name; }", "struct Box { Tag one; Tag[2] many; }"], ["Box b;"], "b.many[1].name"),
  ("omitted", ["struct Tag { int id; string name; }"], ["Tag t = Tag { id: 4 };"], "t.name"),
  ("generic_struct", ["struct Two<A, B> { A a; B b; }"], ["Two<string, int> p;"], "p.a"),
  ("static_field", ["struct Tag { int id; string name; }"], ["static Tag t;"], "t.name"),
  ("global_field", ["struct { int id; string name; } g_tag;"], [], "g_tag.name") ]

/-- 空文字列と比べる -/
def textEqualCases : List ExecCase := textPlaces.map fun (name, outer, setup, place) =>
  written s!"text_equal_{name}" ["dirty(5);", s!"println(text_equal_{name}());"] ["true true false true"]
    ([dirty] ++ outer ++ [fn s!"string text_equal_{name}()" (setup ++ ["string empty = \"\";", s!"bool left = {place} == \"\";", s!"bool right = \"\" == {place};", s!"bool differ = {place} != \"\";", s!"bool same = {place} == empty;", "return \"{left} {right} {differ} {same}\";"])])

/-- 連結、補間、メソッドの対象、代入 -/
def textUseCases : List ExecCase := textPlaces.map fun (name, outer, setup, place) =>
  written s!"text_use_{name}" ["dirty(5);", s!"println(text_use_{name}());"] ["[] 0 [x] [] [] -1 false new 3"]
    ([dirty] ++ outer ++ [fn s!"string text_use_{name}()" (setup ++ ["string key = \"k\";", s!"string r = \"[\{{place}}] \{{place}.len()} [\" + {place} + \"x] [\{{place}.toUpperCase()}] [\{{place}.trim()}] \{{place}.indexOf(key)} \{{place}.includes(key)}\";",
      s!"{place} = \"new\";", s!"return r + \" \{{place}} \{{place}.len()}\";"])])

/-- 関数ポインタを持つ場所 -/
def functionPlaces : List (String × List String × List String × String) := [
  ("variable", [], ["int*(int) f;"], "f"),
  ("alias", ["typedef Op = int*(int);"], ["Op f;"], "f"),
  ("field", ["struct Hold { int n; int*(int) f; int m; }"], ["Hold h;"], "h.f"),
  ("element", [], ["int*(int)[3] fs;"], "fs[1]"),
  ("omitted", ["struct Hold { int n; int*(int) f; int m; }"], ["Hold h = Hold { n: 1, m: 2 };"], "h.f"),
  ("nested", ["struct Hold { int n; int*(int) f; int m; }", "struct Box { Hold[2] many; }"], ["Box b;"], "b.many[1].f"),
  ("static", [], ["static int*(int) f;"], "f"),
  ("global_field", ["struct { int n; int*(int) f; } g_hold;"], [], "g_hold.f"),
  ("generic", ["<T> T zero_like(T sample) {\n    T z;\n    return z;\n}"], ["int*(int) sample = double_it;", "int*(int) f = zero_like(sample);"], "f") ]

/-- `null` と等しいことと、関数を入れると呼び出せること -/
def functionCases : List ExecCase := functionPlaces.map fun (name, outer, setup, place) =>
  written s!"function_{name}" ["dirty(5);", s!"println(function_{name}());"] ["true false false 42"]
    ([dirty, fn "int double_it(int x)" ["return x * 2;"]] ++ outer ++ [fn s!"string function_{name}()" (setup ++ [s!"bool before = {place} == null;", s!"bool differ = {place} != null;", s!"{place} = double_it;", s!"bool after = {place} == null;",
      s!"int*(int) call = {place};", "int r = call(21);", "return \"{before} {differ} {after} {r}\";"])])

def useCases : List ExecCase := [
  written "use_compound" ["dirty(5);", "println(use_compound(3));"] ["3 -3 0 4 0.5 ab 1 true 7"]
    [dirty, fn "string use_compound(int n)" ["int a;", "a += n;", "long b;", "b -= n;", "int c;", "c *= n;", "int d;", "d++;", "d += n;", "double e;", "e += 0.5;", "string f;", "f += \"ab\";", "utiny g;", "++g;", "bool h;", "h = !h;", "uint k;", "k |= 7;",
      "return \"{a} {b} {c} {d} {e} {f} {g} {h} {k}\";"]],
  written "use_condition" ["dirty(5);", "println(use_condition());"] ["no null zero else"]
    [dirty, fn "string use_condition()" ["bool b;", "string r = \"\";", "if (b) { r = r + \"yes \"; } else { r = r + \"no \"; }", "int* p;", "if (p == null) { r = r + \"null \"; }", "int n;", "switch (n) { case(0) { r = r + \"zero \"; } else { r = r + \"other \"; } }",
      "long m;", "r = r + (m > 0 ? \"then\" : \"else\");", "return r;"]],
  written "use_loop" ["dirty(5);", "println(use_loop(4));", "println(use_loop(0));"] ["10 0,1,2,3, 0", "0  0"]
    [dirty, fn "string use_loop(int n)" ["int sum;", "for (int i = 1; i <= n; i++) { sum += i; }", "string r = \"\";", "for (int i; i < n; i++) { r = r + \"{i},\"; }", "int limit;", "int turns = 0;", "while (turns < limit) { turns++; }", "return \"{sum} \" + r + \" {turns}\";"]],
  written "use_index" ["dirty(5);", "println(use_index());"] ["11 11 1"]
    [dirty, fn "string use_index()" ["int[3] a = [11, 12, 13];", "int i;", "long j;", "int n = a[i];", "int m = a[j];", "a[i] = 1;", "return \"{n} {m} {a[0]}\";"]],
  written "use_argument" ["dirty(5);", "println(use_argument());"] ["0 0 false 0: 5 0"]
    [dirty, fn "string five(int a, double b, bool c, string d)" ["return \"{a} {b} {c} {d.len()}:{d}\";"], fn "void add_to(int* p, int n)" ["*p = *p + n;"],
      fn "string use_argument()" ["int a;", "double b;", "bool c;", "string d;", "string r = five(a, b, c, d);", "int e;", "add_to(&e, 5);", "return r + \" {e} {a}\";"]],
  written "use_copy" ["dirty(5);", "println(use_copy());"] ["0 0 0 0 9 0"]
    [dirty, "struct Pack { int a; long[2] b; }", fn "string use_copy()" ["Pack p;", "Pack q = p;", "Pack r;", "r = q;", "q.a = 9;", "int[4] xs;", "int[4] ys = xs;", "return \"{p.a} {r.b[1]} {ys[3]} {xs[0]} {q.a} {r.a}\";"]],
  written "use_capture" ["dirty(5);", "println(use_capture());"] ["4 0"]
    [dirty, fn "string use_capture()" ["int base;", "const int*(int) f = (int x) => { int z; return x + base + z; };", "int r = f(4);", "return \"{r} {base}\";"]],
  written "use_swap" ["dirty(5);", "println(use_swap());"] ["7 0 0 1.5"]
    [dirty, fn "string use_swap()" ["int a;", "int b = 7;", "int t = a;", "a = b;", "b = t;", "double c;", "double d = 1.5;", "double u;", "u = c;", "c = u;", "return \"{a} {b} {c} {d}\";"]],
  written "use_many" ["dirty(5);", "println(use_many());"] ["0 0 0 0 0 820"]
    [dirty, fn "string use_many()" ((List.range 40).map (fun (i : Nat) => match i % 4 with
        | 0 => s!"int v{i};"
        | 1 => s!"long v{i};"
        | 2 => s!"double v{i};"
        | _ => s!"tiny v{i};") ++
      ["long n = 0;", "double x = 0.0;"] ++ (List.range 40).map (fun (i : Nat) => if i % 4 == 2 then s!"x += v{i};" else s!"n += v{i};") ++ ["string r = \"{v0} {v5} {v10} {v39} {n + (x as long)}\";"] ++
      (List.range 40).map (fun (i : Nat) => s!"v{i} = {i + 1};") ++ (List.range 40).map (fun (i : Nat) => if i % 4 == 2 then s!"x += v{i};" else s!"n += v{i};") ++ ["return r + \" {n + (x as long)}\";"])] ]

/-- `0` でない要素の数を数える二重のループを含む、大きい宣言の検査 -/
def largeCases : List ExecCase := [
  written "large_ints" ["dirty(5);", "println(large_ints());", "println(large_ints());"] ["0 499", "0 499"]
    [dirty, fn "string large_ints()" ["int[500] a;", "int bad = 0;", "for (int i = 0; i < 500; i++) { if (a[i] != 0) { bad++; } a[i] = i; }", "return \"{bad} {a[499]}\";"]],
  written "large_bytes" ["dirty(5);", "println(large_bytes());", "println(large_bytes());"] ["0 3", "0 3"]
    [dirty, fn "string large_bytes()" ["utiny[1027] a;", "int bad = 0;", "for (int i = 0; i < 1027; i++) { if (a[i] != 0) { bad++; } a[i] = 3; }", "return \"{bad} {a[1026]}\";"]],
  written "large_cube" ["dirty(5);", "println(large_cube());", "println(large_cube());"] ["0 9", "0 9"]
    [dirty, fn "string large_cube()" ["long[3][4][5] a;", "int bad = 0;", "for (int i = 0; i < 5; i++) { for (int j = 0; j < 4; j++) { for (int k = 0; k < 3; k++) { if (a[i][j][k] != 0) { bad++; } a[i][j][k] = i + j + k; } } }",
      "return \"{bad} {a[4][3][2]}\";"]],
  written "large_struct" ["dirty(5);", "println(large_struct());", "println(large_struct());"] ["0 0 0 0: 59", "0 0 0 0: 59"]
    [dirty, "struct Wide { long[60] a; string s; tiny[7] t; double d; }", fn "string large_struct()" ["Wide w;", "int bad = 0;", "for (int i = 0; i < 60; i++) { if (w.a[i] != 0) { bad++; } w.a[i] = i; }", "for (int i = 0; i < 7; i++) { if (w.t[i] != 0) { bad++; } }",
      "return \"{bad} {w.d} {w.t[6]} {w.s.len()}:{w.s} {w.a[59]}\";"]],
  written "large_texts" ["dirty(5);", "println(large_texts());"] ["0 100:x"]
    [dirty, fn "string large_texts()" ["string[120] a;", "int bad = 0;", "for (int i = 0; i < 120; i++) { if (a[i].len() != 0) { bad++; } }", "a[100] = \"x\";", "string r = \"\";", "for (int i = 0; i < 120; i++) { if (a[i].len() != 0) { r = r + \"{i}:\" + a[i]; } }", "return \"{bad} \" + r;"]],
  written "large_static" ["println(large_static());", "println(large_static());"] ["0 299", "299 299"]
    [fn "string large_static()" ["static long[300] a;", "int bad = 0;", "for (int i = 0; i < 300; i++) { if (a[i] != 0) { bad++; } long n = i; a[i] = n; }", "return \"{bad} {a[299]}\";"]] ]

/-- ジェネリック関数の中の、型引数を含む型の宣言（型引数と実引数、`T` の値を文字列にする式の期待） -/
def insideCases : List ExecCase := [
  written "inside_int" ["dirty(5);", "println(inside(41));"] ["true 0 3 0 1 41"] [dirty, insideFn "\"{zs[2]}\"" "\"{ss[0]}\""],
  written "inside_long" ["dirty(5);", "println(inside(5000000001));"] ["true 0 3 0 1 5000000001"] [dirty, insideFn "\"{zs[2]}\"" "\"{ss[0]}\""],
  written "inside_double" ["dirty(5);", "println(inside(2.5));"] ["true 0 3 0 1 2.5"] [dirty, insideFn "\"{zs[2]}\"" "\"{ss[0]}\""],
  written "inside_string" ["dirty(5);", "println(inside(\"abc\"));"] ["true 0 3  1 abc"] [dirty, insideFn "\"{zs[2]}\"" "\"{ss[0]}\""],
  -- 型引数を含む構造体（返した値を、呼び出した側で読む）
  written "inside_struct" ["dirty(5);", "Pt a = inside_cells(Pt { x: 7, y: 8 }, 0);", "Pt b = inside_cells(Pt { x: 7, y: 8 }, 1);", "Pt c = inside_cells(Pt { x: 7, y: 8 }, 2);", "println(\"{a.x} {a.y} {b.x} {b.y} {c.x} {c.y}\");"] ["0 0 7 8 0 0"]
    [dirty, "struct Pt { int x; int y; }", "struct Cell<T> { tiny n; T v; }", "<T> T inside_cells(T sample, int k) {\n    Cell<T>[2] cs;\n    Cell<T> c;\n    cs[1].v = sample;\n    if (k > 1) {\n        return c.v;\n    }\n    return cs[k].v;\n}"] ]
where
  insideFn (a b : String) : String :=
    "<T> string inside(T sample) {\n    T[3] zs;\n    T[] ss;\n    T* p;\n    bool none_yet = p == null;\n    int before = ss.len() as int;\n    ss.push(sample);\n    return \"{none_yet} {before} {zs.len()} \" + " ++ a ++ " + \" {ss.len()} \" + " ++ b ++ ";\n}"

/-- 引数なしのコンストラクタを持つ構造体 -/
def seeded : List String := ["struct Seed { int n; int m; }", "impl Seed {\n    self() {\n        self.n = 5;\n        println(\"made\");\n    }\n}"]

def constructorCases : List ExecCase := [
  -- 初期化子なしの宣言は、コンストラクタを呼ぶ。コンストラクタが書かないフィールドは、ゼロ値のままである
  written "constructor_declare" ["dirty(5);", "println(constructor_declare());"] ["made", "5 0"] ([dirty] ++ seeded ++ [fn "string constructor_declare()" ["Seed s;", "return \"{s.n} {s.m}\";"]]),
  -- ジェネリック関数の `T z;` は、コンストラクタを呼ばない
  written "constructor_generic" ["dirty(5);", "Seed given;", "given.n = 9;", "Seed z = zero_like(given);", "println(\"{z.n} {z.m} {given.n}\");"] ["made", "0 0 9"]
    ([dirty] ++ seeded ++ ["<T> T zero_like(T sample) {\n    T z;\n    return z;\n}"]),
  written "constructor_generic_struct" ["dirty(5);", "println(constructor_generic_struct());"] ["7 0 0"]
    [dirty, "struct Jar<T> { int n; T v; T w; }", "impl<T> Jar<T> {\n    self() {\n        self.n = 7;\n    }\n}", fn "string constructor_generic_struct()" ["Jar<long> j;", "return \"{j.n} {j.v} {j.w}\";"]] ]

def restCases : List ExecCase := [
  -- 1つのフィールドや要素だけに値を書く
  written "rest_fields" ["dirty(5);", "println(rest_fields());"] ["0 5 0: 0 0 0 false 2 0"]
    [dirty, "struct Part { long a; int b; string s; double d; int[3] xs; bool on; }", fn "string rest_fields()" ["Part p;", "p.b = 5;", "Part q;", "q.xs[1] = 2;", "return \"{p.a} {p.b} {p.s.len()}:{p.s} {p.d} {p.xs[0]} {p.xs[2]} {p.on} {q.xs[1]} {q.xs[2]}\";"]],
  written "rest_elements" ["dirty(5);", "println(rest_elements(2));", "println(rest_elements(0));"] ["0 0 6 0", "6 0 0 0"]
    [dirty, fn "string rest_elements(int k)" ["long[4] a;", "a[k] = 6;", "return \"{a[0]} {a[1]} {a[2]} {a[3]}\";"]],
  written "rest_rows" ["dirty(5);", "println(rest_rows(1));"] ["0 0 8 9 0 0"]
    [dirty, fn "string rest_rows(int k)" ["int[2][3] a;", "a[k] = [8, 9];", "return \"{a[0][0]} {a[0][1]} {a[1][0]} {a[1][1]} {a[2][0]} {a[2][1]}\";"]],
  -- 型の名前を書かない構造体リテラル、入れ子のリテラル、実引数のリテラルで、フィールドを省く
  written "rest_anonymous" ["dirty(5);", "println(rest_anonymous());"] ["0 3 0 0 4 0"]
    [dirty, "struct Dot { int x; int y; long z; }", "struct Seg { Dot a; Dot b; }", fn "string sum_of(Dot d)" ["return \"{d.x} {d.y} {d.z}\";"],
      fn "string rest_anonymous()" ["Dot d = {y: 3};", "Seg s = Seg { b: {y: 4} };", "return \"{d.x} {d.y} {s.a.y} {s.b.x} {s.b.y} {s.b.z}\";"]],
  written "rest_argument" ["dirty(5);", "println(sum_of({y: 3}));", "println(sum_of(Dot { z: 5000000001 }));", "println(sum_of(made_of(6)));"] ["0 3 0", "0 0 5000000001", "6 0 0"]
    [dirty, "struct Dot { int x; int y; long z; }", fn "string sum_of(Dot d)" ["return \"{d.x} {d.y} {d.z}\";"], fn "Dot made_of(int n)" ["return Dot { x: n };"]],
  written "rest_static" ["println(rest_static());", "println(rest_static());"] ["1 2 0 0 0 3", "2 2 0 0 0 3"]
    ["struct DotPair { int x; int y; }", fn "string rest_static()" ["static int[4] a = [0, 2];", "static DotPair d = DotPair { y: 3 };", "a[0] = a[0] + 1;", "return \"{a[0]} {a[1]} {a[2]} {a[3]} {d.x} {d.y}\";"]] ]

end CmVerify.Items.Cm.Life01
