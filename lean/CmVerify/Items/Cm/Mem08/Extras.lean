import CmVerify.Items.Cm.Mem08.Places

/-!
# CM-MEM-08 の表に入らない検査

文書の例、仮引数の位置と関数の種類、式の形、複合代入、ループと分岐、グローバル変数の初期化子、場所の比較、コンパイルエラーになる形を確かめる。
期待する行は、`Spec/Address.lean` の規則（ポインタ越しの読み書きは、指す場所への直接の読み書きと同じ）と、文書の例の値から書く。
-/

namespace CmVerify.Items.Cm.Mem08

open CmVerify.Gen
open CmVerify.Spec

/-- 宣言、本体、期待する行から、検査を1つ作る -/
def plain (name : String) (decls body expect : List String) : ExecCase := { name, decls, body, expect := exacts expect }

def bumpDecl : String := "void bump(int* p) {\n    *p = *p + 1;\n}"
def setDecl : String := "void set_long(long* p, long v) {\n    *p = v;\n}"

/-! ## 文書の例 -/

def docCases : List ExecCase := [
  plain "doc_next" [bumpDecl, "int next(int x) {\n    bump(&x);\n    return x;\n}"]
    ["int n = 5;", "int m = next(n);", "println(\"{m} {n}\");"] ["6 5"],
  plain "doc_address_of" [ptDecl] ["int x = 42;", "int* p = &x;", "Pt pt = Pt{x: 10, y: 20};", "Pt* q = &pt;", "println(\"{*p} {(*q).x} {q->y}\");"]
    ["42 10 20"],
  plain "doc_deref" [] ["int x = 10;", "int* p = &x;", "int value = *p;", "*p = 20;", "println(\"{value} {x}\");"] ["10 20"],
  plain "doc_borrow" [] ["const int value = 42;", "const int* immutable_ref = &value;", "println(\"借用した値: {*immutable_ref}\");",
    "int mut_value = 100;", "int* mutable_ref = &mut_value;", "*mutable_ref = 200;", "println(\"変更後: {mut_value}\");"] ["借用した値: 42", "変更後: 200"],
  plain "doc_use_pointer" ["void use_pointer(int* p) {\n    *p = 100;\n}"] ["int x = 50;", "use_pointer(&x);", "println(\"{x}\");"] ["100"],
  plain "doc_struct_pointer" [ptDecl] ["Pt pt = Pt{x: 10, y: 20};", "Pt* ptr = &pt;", "(*ptr).x = 30;", "(*ptr).y = 40;", "println(\"{pt.x} {pt.y}\");"]
    ["30 40"],
  plain "doc_method" ["interface Printable {\n    void print();\n}", "struct Spot { int x; int y; }",
      "impl Spot for Printable {\n    void print() {\n        println(\"({self.x}, {self.y})\");\n    }\n}"]
    ["Spot pt = Spot{x: 5, y: 10};", "Spot* ptr = &pt;", "(*ptr).print();"] ["(5, 10)"],
  plain "doc_pointer_table" [] ["int a = 10;", "int b = 20;", "int*[2] table = [&a, &b];", "int** pp = &table[0];", "int* second = pp[1];",
    "int v = *second;", "println(\"{v} {second == &b} {second == &a}\");"] ["20 true false"],
  plain "doc_typedef" ["typedef MyInt = int;"] ["MyInt x = 42;", "MyInt* p1 = &x;", "int* q = &x;", "*p1 = *p1 + 1;", "println(\"{x} {*q}\");"] ["43 43"],
  plain "doc_return_outer" [ptDecl, "long outer_g = 5000000001;", "long* of_global() {\n    return &outer_g;\n}",
      "long* of_static() {\n    static long kept = 7;\n    println(\"kept={kept}\");\n    return &kept;\n}", "int* of_pointer(Pt* p) {\n    return &p->y;\n}",
      "struct Cell { tiny pad; long v; }", "impl Cell {\n    long* slot() {\n        return &self.v;\n    }\n}"]
    ["*of_global() = -5000000002;", "println(\"{outer_g}\");", "long* s = of_static();", "*s = -5000000003;", "of_static();",
      "Pt pt = Pt{x: 1, y: 2};", "*of_pointer(&pt) = 30;", "println(\"{pt.x} {pt.y}\");", "Cell c = Cell{pad: 3, v: 4};", "long* v = c.slot();",
      "*v = -5000000004;", "println(\"{c.pad} {c.v}\");"]
    ["-5000000002", "kept=7", "kept=-5000000003", "1 30", "3 -5000000004"],
  plain "doc_global_init" ["int g_counter = 0;", "int* g_counter_ptr = &g_counter;"]
    ["println(\"{*g_counter_ptr} {g_counter_ptr == &g_counter}\");", "*g_counter_ptr = 12;", "println(\"{g_counter} {*g_counter_ptr}\");"] ["0 true", "12 12"],
  plain "doc_upcast_pointer" ["interface Tally {\n    void inc();\n    int get();\n}", "struct Count { int n; }",
      "impl Count for Tally {\n    void inc() { self.n = self.n + 1; }\n    int get() { return self.n; }\n}"]
    ["Count c = {n: 0};", "Tally* p = &c;", "p->inc();", "println(\"{c.n}\");"] ["1"]]

/-! ## 仮引数の位置と、関数の種類 -/

private def big1 : String := "5000000001"

def paramCases : List ExecCase := [
  -- 直っているはずの不具合の再現プログラムの形（関数の中で代入していない仮引数のアドレスを、別の関数へ渡す）
  plain "param_read_only" ["long deref(long* p) {\n    return *p;\n}", "long read_param(long x) {\n    return deref(&x);\n}"]
    ["long five = 5;", "long a = read_param(five);", "println(\"{a}\");"] ["5"],
  plain "param_write_only" ["void bump_long(long* p) {\n    *p = *p + 1;\n}", "long write_param(long x) {\n    bump_long(&x);\n    return x;\n}"]
    ["long five = 5;", "long b = write_param(five);", "println(\"{b} {five}\");"] ["6 5"],
  plain "param_pointer" ["long deref2(long** pp) {\n    return **pp;\n}", "long ptr_param(long* p) {\n    return deref2(&p);\n}"]
    ["long five = 5;", "long r = ptr_param(&five);", "println(\"{r}\");"] ["5"],
  plain "param_assigned" [setDecl, "long assigned(long x) {\n    x = x + 1;\n    long* p = &x;\n    *p = *p * 2;\n    set_long(p, *p + 3);\n    return x;\n}"]
    [s!"long n = {big1};", "long m = assigned(n);", "println(\"{m} {n}\");"] ["10000000007 5000000001"],
  -- レジスタに載る仮引数と、スタックで渡る仮引数
  plain "param_many_read"
    ["string many_read(tiny a, double b, long c, float d, int e, short f, long g, utiny h, long i, int j, long k, string l) {\n" ++
      "    tiny* pa = &a;\n    double* pb = &b;\n    long* pc = &c;\n    float* pd = &d;\n    int* pe = &e;\n    short* pf = &f;\n    long* pg = &g;\n" ++
      "    utiny* ph = &h;\n    long* pi = &i;\n    int* pj = &j;\n    long* pk = &k;\n    string* pl = &l;\n" ++
      "    return \"{*pa} {*pb} {*pc} {*pd} {*pe} {*pf} {*pg} {*ph} {*pi} {*pj} {*pk} {*pl}\";\n}"]
    ["println(many_read(-1, 2.5, -5000000003, 4.5, -5, -600, 5000000007, 208, -5000000009, 2000000010, 5000000011, \"twelve\"));"]
    ["-1 2.5 -5000000003 4.5 -5 -600 5000000007 208 -5000000009 2000000010 5000000011 twelve"],
  plain "param_many_write" [setDecl,
      "string many_write(long a, long b, long c, long d, long e, long f, long g, long h, long i, tiny j, tiny k, long l) {\n" ++
      "    set_long(&b, -5000000002);\n    set_long(&i, -5000000009);\n    tiny* p = &k;\n    *p = -11;\n" ++
      "    return \"{a} {b} {c} {d} {e} {f} {g} {h} {i} {j} {k} {l}\";\n}"]
    ["println(many_write(1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12));"] ["1 -5000000002 3 4 5 6 7 8 -5000000009 10 -11 12"],
  plain "param_array_element" ["int tweak(int[3] v, int k) {\n    int* p = &v[k];\n    *p = *p + 500;\n    return v[0] * 1000000 + v[1] * 1000 + v[2];\n}"]
    ["int[3] a = [1, 2, 3];", "int r = tweak(a, 1);", "println(\"{r} {a[0]} {a[1]} {a[2]}\");"] ["1502003 1 2 3"],
  plain "param_recursion" ["int depth(int n, int* up) {\n    int own = n;\n    if (n > 0) {\n        depth(n - 1, &own);\n    }\n    *up = *up + own;\n    return own;\n}"]
    ["int total = 100;", "int r = depth(4, &total);", "println(\"{r} {total}\");"] ["10 110"],
  plain "param_recursion_param" ["int count_up(int n) {\n    int* p = &n;\n    if (n < 5) {\n        int below = count_up(n + 1);\n        *p = *p + below;\n    }\n    return n;\n}"]
    ["println(\"{count_up(1)}\");"] ["15"],
  plain "param_not_caller" ["bool same_place(int x, int* outer) {\n    return &x == outer;\n}"] ["int n = 5;", "println(\"{same_place(n, &n)}\");"] ["false"],
  plain "param_method" [bumpDecl, "struct Adder { int base; }", "impl Adder {\n    int add(int v) {\n        bump(&v);\n        return v + self.base;\n    }\n}"]
    ["Adder a = Adder{base: 100};", "int v = 5;", "println(\"{a.add(v)} {v}\");"] ["106 5"],
  plain "param_lambda" [] ["const int*(int, int) f = (int v, int w) => {", "    int* p = &w;", "    *p = *p + 1;", "    return v * 100 + w;", "};", "println(\"{f(3, 4)}\");"] ["305"],
  plain "param_bool_branch" ["int choose(bool on) {\n    bool* p = &on;\n    *p = !*p;\n    if (on) {\n        return 1;\n    }\n    return 0;\n}"]
    ["println(\"{choose(true)} {choose(false)}\");"] ["0 1"],
  plain "self_address" [ptDecl, "struct Node { int v; int w; }", "impl Node {\n    void touch() {\n        Node* me = &self;\n        me->v = 50;\n        self.w = 60;\n        println(\"{self.v} {me->w}\");\n    }\n}"]
    ["Node n = Node{v: 1, w: 2};", "n.touch();", "println(\"{n.v} {n.w}\");"] ["50 60", "50 60"]]

/-- ジェネリック関数の中で、仮引数とローカル変数のアドレスを取る検査 -/
def genericCase (k : Kind) : ExecCase :=
  let t := k.tag
  caseOf "generic" k ["<T> T echo(T x) {\n    T* p = &x;\n    T y = *p;\n    T* q = &y;\n    return *q;\n}", "<T> void put(T* p, T v) {\n    *p = v;\n}",
      "<T> void swap_at(T* a, T* b) {\n    T keep = *a;\n    *a = *b;\n    *b = keep;\n}", "<T> T replaced(T x, T y) {\n    put(&x, y);\n    return x;\n}"]
    [s!"{k.ty} a = {k.gen 0};", s!"{k.ty} b = {k.gen 1};", s!"{k.ty} c = {k.gen 2};", s!"{k.ty} r1 = echo(a);", s!"println(show_{t}(r1));",
      "swap_at(&a, &b);", s!"println(show_{t}(a));", s!"println(show_{t}(b));", "put(&a, c);", s!"println(show_{t}(a));",
      s!"{k.ty} r2 = replaced(b, c);", s!"println(show_{t}(r2));", s!"println(show_{t}(b));"]
    ([0, 1, 0, 2, 2, 0].map k.shown)

/-- ジェネリック構造体のメソッドで、フィールドのアドレスを返す検査 -/
def genericFieldCase (k : Kind) : ExecCase :=
  let t := k.tag
  caseOf "genericfield" k ["struct Slot<T> { T a; T b; }", "impl<T> Slot<T> {\n    T* second() {\n        return &self.b;\n    }\n}"]
    [s!"Slot<{k.ty}> s = Slot<{k.ty}>\{a: {k.gen 0}, b: {k.gen 1}};", s!"{k.ty}* p = s.second();", s!"println(show_{t}(*p));", s!"*p = {k.gen 2};",
      s!"{k.ty} b = s.b;", s!"println(show_{t}(b));", s!"{k.ty} a = s.a;", s!"println(show_{t}(a));"]
    ([1, 2, 0].map k.shown)

/-! ## 式の形、ポインタの置き場所 -/

def shapeCases : List ExecCase := [
  plain "swap" ["void swap_long(long* a, long* b) {\n    long t = *a;\n    *a = *b;\n    *b = t;\n}"]
    [s!"long a = {big1};", "long mid = 77;", "long b = -6000000002;", "swap_long(&a, &b);", "println(\"{a} {mid} {b}\");"] ["-6000000002 77 5000000001"],
  plain "alias_args" ["void add_into(long* a, long* b) {\n    *a = *a + *b;\n    *b = *b + *a;\n}"]
    ["long x = 3000000001;", "add_into(&x, &x);", "println(\"{x}\");"] ["12000000004"],
  plain "alias_param_global" ["long alias_g = 5;", "long mixed(long* p) {\n    long before = alias_g;\n    *p = 9;\n    return before * 10 + alias_g;\n}"]
    ["println(\"{mixed(&alias_g)}\");"] ["59"],
  plain "pointer_in_field" ["struct Link { long* to; long v; }"]
    ["Link a = Link{to: null, v: 1};", "a.to = &a.v;", "*a.to = -5000000001;", "Link* q = &a;", "println(\"{a.v} {*q->to} {a.to == &q->v}\");"]
    ["-5000000001 -5000000001 true"],
  plain "pointer_in_array" [] ["long a = 1;", "long b = 2;", "long*[3] t = [&a, &b, &a];", "*t[1] = 20;", "*t[2] = 10;",
    "println(\"{a} {b} {*t[0]} {t[0] == t[2]} {t[0] == t[1]}\");"] ["10 20 10 true false"],
  plain "pointer_in_slice" [] ["long a = 1;", "long b = 2;", "long*[] t = [];", "t.push(&a);", "t.push(&b);", "*t[1] = 20;", "println(\"{a} {b} {t[1] == &b}\");"]
    ["1 20 true"],
  plain "linked_nodes" ["struct Chain { int v; Chain* next; }"]
    ["Chain c = Chain{v: 3, next: null};", "Chain b = Chain{v: 2, next: &c};", "Chain a = Chain{v: 1, next: &b};", "int* deep = &a.next->next->v;",
      "*deep = 30;", "a.next->v = 20;", "println(\"{a.v} {b.v} {c.v}\");"] ["1 20 30"],
  plain "ternary_address" [] ["long a = 1;", "long b = 2;", "bool c = a == 1;", "long* p = c ? (&b) : (&a);", "*p = 9;", "println(\"{a} {b}\");"] ["1 9"],
  plain "triple_pointer" [] ["int x = 1;", "int y = 2;", "int* p = &x;", "int** pp = &p;", "int*** ppp = &pp;", "***ppp = 10;", "**ppp = &y;", "*p = 20;",
    "println(\"{x} {y} {***ppp} {*pp == &y}\");"] ["10 20 20 true"],
  plain "address_deref_cancel" [] ["int x = 5;", "int* p = &x;", "int* q = &*p;", "*&x = 6;", "println(\"{*q} {x} {p == q}\");"] ["6 6 true"],
  plain "whole_array_index" [] ["int[3] a = [1, 2, 3];", "int[3]* p = &a;", "(*p)[1] = 90;", "int r = a[1];", "println(\"{r} {(*p)[2]} {a[0]}\");"] ["90 3 1"],
  plain "whole_array_element_address" [] ["long[3] a = [1, 2, 3];", "long[3]* p = &a;", "long* q = &(*p)[2];", "*q = 90;", "println(\"{a[0]} {a[1]} {a[2]} {q == &a[2]}\");"]
    ["1 2 90 true"],
  plain "array_in_pointed_struct" ["struct Wide { tiny pad; long[3] d; long end; }"]
    ["Wide w = Wide{pad: 1, d: [2, 3, 4], end: 5};", "Wide* p = &w;", "int i = 2;", "long* q = &p->d[i];", "*q = -5000000001;",
      "println(\"{w.pad} {w.d[0]} {w.d[1]} {w.d[2]} {w.end}\");"] ["1 2 3 -5000000001 5"],
  plain "void_pointer" [] ["long x = 5;", "void* raw = &x as void*;", "long* q = raw as long*;", "*q = -5000000001;", "println(\"{x} {q == &x}\");"] ["-5000000001 true"],
  plain "array_address_as_void" ["void set_first(void* p, int v) {\n    int* ip = p as int*;\n    *ip = v;\n}"]
    ["int[3] c = [1, 2, 3];", "set_first(&c[0] as void*, 99);", "println(\"{c[0]} {c[1]}\");"] ["99 2"],
  plain "equal_elements" [] ["int[3] a = [1, 1, 1];", "int n = 0;", "for (int i = 0; i < 3; i++) {", "    for (int j = 0; j < 3; j++) {",
    "        if (&a[i] == &a[j]) { n = n + 1 + i * 10; }", "    }", "}", "println(\"{n} {&a[0] != &a[1]}\");"] ["33 true"],
  plain "equal_fields" [ptDecl] ["Pt s = Pt{x: 1, y: 1};", "Pt t = Pt{x: 1, y: 1};", "Pt* p = &s;",
    "println(\"{&s.x == &p->x} {&s.x == &s.y} {&s.y == &t.y} {p == &s} {p == &t}\");"] ["true false false true false"],
  plain "const_address" ["const long KEPT = 5000000001;", "long through(const long* p) {\n    return *p;\n}"]
    ["const long own = -6000000002;", "const long* p = &own;", "const long* g = &KEPT;", "println(\"{*p} {through(&own)} {*g} {through(&KEPT)}\");"]
    ["-6000000002 -6000000002 5000000001 5000000001"],
  plain "zero_initialized" [ptDecl] ["long x;", "long* p = &x;", "string s;", "string* q = &s;", "Pt t;", "int* r = &t.y;", "println(\"{*p} {(*q).len()} {*r}\");",
    "*p = 5000000001;", "*q = \"abc\";", "*r = -7;", "println(\"{x} {s} {t.x} {t.y}\");"] ["0 0 0", "5000000001 abc 0 -7"]]

/-! ## 最適化で古い値になりやすい形 -/

def flowCases : List ExecCase := [
  plain "stale_local" [] ["int x = 5;", "int* p = &x;", "int a = x;", "*p = 6;", "int b = x;", "*p = x + 10;", "int c = x + *p;", "println(\"{a} {b} {c}\");"] ["5 6 32"],
  plain "stale_field" [ptDecl] ["Pt s = Pt{x: 5, y: 7};", "int* p = &s.x;", "int a = s.x;", "*p = 6;", "int b = s.x;", "s.x = 8;", "int c = *p;", "*p = 9;",
    "Pt t = s;", "println(\"{a} {b} {c} {t.x} {t.y}\");"] ["5 6 8 9 7"],
  plain "stale_element" [] ["int[3] s = [1, 5, 9];", "int* p = &s[1];", "int a = s[1];", "*p = 6;", "int b = s[1];", "s[1] = 8;", "int c = *p;", "*p = 4;",
    "int[3] t = s;", "println(\"{a} {b} {c} {t[0]} {t[1]} {t[2]}\");"] ["5 6 8 1 4 9"],
  plain "stale_slice" [] ["int[] s = [1, 5, 9];", "int* p = &s[1];", "int a = s[1];", "*p = 6;", "int b = s[1];", "s[1] = 8;", "int c = *p;", "println(\"{a} {b} {c}\");"] ["5 6 8"],
  plain "stale_global" ["int stale_g = 5;"] ["int* p = &stale_g;", "int a = stale_g;", "*p = 6;", "int b = stale_g;", "*p = 7;", "int c = stale_g;", "println(\"{a} {b} {c}\");"]
    ["5 6 7"],
  plain "stale_struct_copy" [ptDecl] ["Pt s = Pt{x: 1, y: 2};", "Pt* p = &s;", "Pt before = s;", "*p = Pt{x: 3, y: 4};", "Pt after = s;", "p->y = 5;",
    "println(\"{before.x} {before.y} {after.x} {after.y} {s.x} {s.y}\");"] ["1 2 3 4 3 5"],
  plain "stale_field_through" [ptDecl] ["Pt s = Pt{x: 1, y: 2};", "Pt* p = &s;", "p->x = 10;", "int a = s.x;", "(*p).y = 20;", "int b = s.y;", "p->x += 5;", "int c = s.x;",
    "println(\"{a} {b} {c}\");"] ["10 20 15"],
  plain "loop_field_counter" ["struct Cursor { tiny pad; int at; }", "void advance_field(int* p, int by) {\n    *p = *p + by;\n}"]
    ["Cursor c = Cursor{pad: 1, at: 0};", "int n = 0;", "while (c.at < 10) {", "    advance_field(&c.at, 3);", "    n = n + 1;", "    if (n == 20) { break; }", "}", "println(\"{c.at} {n}\");"] ["12 4"],
  plain "loop_exit_in_body" ["void advance_body(int* p, int by) {\n    *p = *p + by;\n}"]
    ["int i = 0;", "int n = 0;", "while (true) {", "    if (i >= 10) { break; }", "    advance_body(&i, 3);", "    n = n + 1;", "    if (n == 20) { break; }", "}", "println(\"{i} {n}\");"]
    ["12 4"],
  plain "loop_flag" [] ["bool go = true;", "bool* p = &go;", "int n = 0;", "while (go) {", "    n = n + 1;", "    if (n == 4) { *p = false; }", "}", "println(\"{n} {go}\");"] ["4 false"],
  plain "loop_body_local" [] ["long total = 0;", "for (int i = 1; i <= 4; i++) {", "    long v = i * 10;", "    long* p = &v;", "    *p = *p + 1;", "    total = total * 100 + v;", "}",
    "println(\"{total}\");"] ["11213141"],
  plain "loop_rewrite_then_take" [] ["int x = 0;", "int seen = 0;", "for (int i = 1; i <= 3; i++) {", "    x = i;", "    int* p = &x;", "    seen = seen * 10 + *p;", "    *p = 9;",
    "    seen = seen * 10 + x;", "}", "println(\"{seen}\");"] ["192939"],
  plain "loop_elements" [] ["long[5] a = [1, 2, 3, 4, 5];", "for (int i = 0; i < 5; i++) {", "    long* p = &a[i];", "    *p = *p * 1000000007;", "}",
    "println(\"{a[0]} {a[1]} {a[4]}\");"] ["1000000007 2000000014 5000000035"],
  plain "branch_write" ["int pick_branch(int k) {\n    int x = 0;\n    int* p = &x;\n    if (k > 0) {\n        *p = 1;\n    } else {\n        *p = 2;\n    }\n    return x;\n}"]
    ["println(\"{pick_branch(1)} {pick_branch(-1)}\");"] ["1 2"],
  plain "branch_alias" ["int which(bool c) {\n    int x = 1;\n    int y = 2;\n    int* p = &x;\n    if (c) {\n        p = &y;\n    }\n    *p = 9;\n    return x * 10 + y;\n}"]
    ["println(\"{which(true)} {which(false)}\");"] ["19 92"],
  plain "block_pointer" [] ["int b = 1;", "{", "    int* p = &b;", "    *p = 5;", "}", "println(\"{b}\");"] ["5"],
  plain "defer_reads" ["void deferred() {\n    int x = 1;\n    int* p = &x;\n    defer println(\"end {x}\");\n    *p = 20;\n    println(\"body {x}\");\n}"] ["deferred();"] ["body 20", "end 20"],
  plain "lambda_captures_pointer" [] ["int x = 1;", "int* p = &x;", "const int*(int) f = (int v) => {", "    *p = v;", "    return *p + 1;", "};", "int r = f(41);", "println(\"{x} {r}\");"]
    ["41 42"]]

/-! ## 複合代入と `++` -/

/-- ポインタ越しの複合代入と `++`、`--` の後の値を、場所を直接読んで確かめる（フィールドと要素では、続けて、場所への直接の複合代入と `++`、`--` の後の値を、先に取ったポインタ越しに確かめる） -/
def compoundCase (place : String) (k : Kind) : ExecCase :=
  let (decls, setup, at_) : List String × List String × String := match place with
    | "global" => ([s!"{k.ty} cg_{k.tag} = 0;"], [s!"cg_{k.tag} = five;"], s!"cg_{k.tag}")
    | "field" => ([s!"struct Trip_{k.tag} \{ {k.ty} a; {k.ty} b; {k.ty} c; }"], [s!"Trip_{k.tag} s = Trip_{k.tag}\{a: 1, b: five, c: 3};"], "s.b")
    | "element" => ([], [s!"{k.ty}[3] s = [1, five, 3];"], "s[1]")
    | _ => ([], [s!"{k.ty} x = five;"], "x")
  let read := fun (n : Nat) => [s!"{k.ty} r{n} = {at_};", s!"println(\"\{r{n}}\");"]
  let load := fun (n : Nat) => [s!"{k.ty} d{n} = *p;", s!"println(\"\{d{n}}\");"]
  let direct := if place == "field" || place == "element" then
      ([s!"{at_} += v;"] ++ load 1 ++ [s!"{at_}++;"] ++ load 2 ++ [s!"--{at_};"] ++ load 3 ++ [s!"{at_} *= five;"] ++ load 4, ["25", "26", "25", "125"])
    else ([], [])
  caseOf s!"compound{place}" k decls ([s!"{k.ty} five = 5;", s!"{k.ty} v = 7;"] ++ setup ++ [s!"{k.ty}* p = &{at_};", "*p += v;"] ++ read 1 ++ ["*p *= v;"] ++ read 2 ++
    ["*p -= five;"] ++ read 3 ++ ["(*p)++;"] ++ read 4 ++ ["--(*p);"] ++ read 5 ++ ["*p /= five;"] ++ read 6 ++ [s!"{k.ty} old = (*p)++;", "println(\"{old}\");"] ++ read 7 ++
    ["*p |= v;"] ++ read 8 ++ ["*p ^= five;"] ++ read 9 ++ direct.1) (["12", "84", "79", "80", "79", "15", "15", "16", "23", "18"] ++ direct.2)

/-! ## グローバル変数の初期化子と、ポインタを持つグローバル変数 -/

def globalInitCases : List ExecCase := [
  plain "init_global_element" ["long[3] ge_arr = [1, 2, 3];", "long* ge_p = &ge_arr[1];", "long ge_get() {\n    return ge_arr[1];\n}"]
    ["println(\"{*ge_p} {ge_p == &ge_arr[1]}\");", "*ge_p = -5000000001;", "println(\"{ge_arr[0]} {ge_get()} {ge_arr[2]}\");"] ["2 true", "1 -5000000001 3"],
  plain "init_global_field" [ptDecl, "Pt gf_s = Pt{x: 1, y: 2};", "int* gf_p = &gf_s.y;"]
    ["println(\"{*gf_p}\");", "*gf_p = -20;", "println(\"{gf_s.x} {gf_s.y}\");", "gf_s.y = 21;", "println(\"{*gf_p}\");"] ["2", "1 -20", "21"],
  plain "init_global_struct" ["long gs_a = 5000000001;", "struct Ref2 { tiny pad; long* to; tiny end; }", "Ref2 gs_r = Ref2{pad: 1, to: &gs_a, end: 2};"]
    ["println(\"{*gs_r.to}\");", "*gs_r.to = -5000000002;", "println(\"{gs_a} {gs_r.pad} {gs_r.end}\");"] ["5000000001", "-5000000002 1 2"],
  plain "init_global_table" ["long gt_a = 1;", "long gt_b = 2;", "typedef LongRef = long*;", "LongRef[2] gt_t = [&gt_a, &gt_b];"]
    ["*gt_t[1] = 20;", "println(\"{*gt_t[0]} {gt_a} {gt_b} {gt_t[1] == &gt_b}\");"] ["1 1 20 true"],
  plain "init_global_double_pointer" ["long gd_a = 1;", "long* gd_p = &gd_a;", "long** gd_pp = &gd_p;"]
    ["**gd_pp = 5000000001;", "println(\"{gd_a} {*gd_p} {*gd_pp == &gd_a}\");"] ["5000000001 5000000001 true"],
  plain "global_pointer_reassign" ["long gr_a = 1;", "long gr_b = 2;", "long* gr_p = null;", "void gr_aim(bool second) {\n    if (second) {\n        gr_p = &gr_b;\n    } else {\n        gr_p = &gr_a;\n    }\n}",
      "void gr_write(long v) {\n    *gr_p = v;\n}"]
    ["gr_aim(false);", "gr_write(10);", "gr_aim(true);", "gr_write(20);", "println(\"{gr_a} {gr_b}\");", "long** pp = &gr_p;", "*pp = &gr_a;", "gr_write(30);", "println(\"{gr_a} {gr_b}\");"]
    ["10 20", "30 20"],
  plain "static_pointer" ["long sp_g = 1;", "long step_static(long by) {\n    static long* keep = &sp_g;\n    *keep = *keep + by;\n    return sp_g;\n}"]
    ["println(\"{step_static(5000000000)} {step_static(1)}\");"] ["5000000001 5000000002"],
  plain "static_self_pointer" ["int ticks() {\n    static int n = 0;\n    int* p = &n;\n    *p = *p + 1;\n    return n;\n}"] ["println(\"{ticks()} {ticks()} {ticks()}\");"] ["1 2 3"]]

/-! ## コンパイルエラーになる形 -/

/-- 診断の文面を定めた文書が無いときに照合する文字列（リンクエラーの出力には、2つ目が無い） -/
def rejectDiags : List String := ["error: ", " --> "]

def reject (name : String) (decls body : List String) (diags : List String := rejectDiags) : ExecCase :=
  { name := s!"reject_{name}", decls, body, expect := [], ending := .reject diags }

private def returned (v : String) : List String := [s!"Cannot return reference to local variable '{v}': variable will be dropped when function returns"]
private def stored (v r : String) : List String := [s!"Cannot store reference to '{v}' in '{r}': '{v}' may be dropped while '{r}' is still alive"]

def rejectCases : List ExecCase := [
  reject "assign_borrowed" [] ["int x = 100;", "int* px = &x;", "x = 200;", "println(\"{*px}\");"],
  reject "increment_borrowed" [] ["int x = 100;", "int* px = &x;", "x++;", "println(\"{*px}\");"],
  reject "move_borrowed" [] ["int x = 100;", "int* px = &x;", "int y = move x;", "println(\"{*px} {y}\");"],
  reject "assign_after_argument" ["void use_pointer(int* p) {\n    *p = 100;\n}"] ["int x = 50;", "use_pointer(&x);", "x = 60;", "println(\"{x}\");"],
  reject "write_const_pointer" [] ["int x = 42;", "const int* cptr = &x;", "*cptr = 50;", "println(\"{x}\");"],
  reject "write_const_postfix" [] ["int x = 42;", "const int* cptr = &x;", "(*cptr)++;", "println(\"{x}\");"],
  reject "write_const_prefix" [] ["int x = 42;", "const int* cptr = &x;", "--(*cptr);", "println(\"{x}\");"],
  reject "write_const_index" [] ["int[3] a = [1, 2, 3];", "const int* cptr = &a[0];", "cptr[1] = 50;", "println(\"{*(cptr + 1)}\");"],
  reject "write_const_field" [ptDecl] ["Pt s = Pt{x: 1, y: 2};", "const Pt* cptr = &s;", "cptr->x = 50;", "println(\"{s.x}\");"],
  reject "write_const_field_increment" [ptDecl] ["Pt s = Pt{x: 1, y: 2};", "const Pt* cptr = &s;", "cptr->y++;", "println(\"{s.y}\");"],
  reject "write_const_param" ["void write_const(const int* cptr) {\n    *cptr = 50;\n}"] ["int x = 42;", "write_const(&x);", "println(\"{x}\");"],
  reject "return_local" ["int* local_addr() {\n    int local = 42;\n    return &local;\n}"] ["int* p = local_addr();", "println(\"{*p}\");"] (returned "local"),
  reject "return_param" ["int* param_addr(int v) {\n    return &v;\n}"] ["int* p = param_addr(1);", "println(\"{*p}\");"] (returned "v"),
  reject "return_field" [ptDecl, "int* field_addr() {\n    Pt p = Pt{x: 1, y: 2};\n    return &p.x;\n}"] ["int* p = field_addr();", "println(\"{*p}\");"] (returned "p"),
  reject "return_element" ["int* elem_addr() {\n    int[3] arr = [1, 2, 3];\n    return &arr[0];\n}"] ["int* p = elem_addr();", "println(\"{*p}\");"] (returned "arr"),
  reject "store_inner" [] ["int* r;", "{", "    int x = 5;", "    r = &x;", "}"] (stored "x" "r"),
  reject "store_inner_field" [ptDecl] ["int* r;", "{", "    Pt inner = Pt{x: 1, y: 2};", "    r = &inner.x;", "}"] (stored "inner" "r"),
  reject "store_inner_element" [] ["int* r;", "{", "    int[3] arr = [1, 2, 3];", "    r = &arr[1];", "}"] (stored "arr" "r")]

end CmVerify.Items.Cm.Mem08
