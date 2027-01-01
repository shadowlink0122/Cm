import CmVerify.Items.Cm.Call02.Base

/-!
# `CM-CALL-02` の、選択と組み合わせる形の検査

- `many_*`: 1つのプログラムに、コンストラクタを持つ構造体が幾つもある形
- `nested_*`、`generic_*`: ネストした型と、ジェネリック構造体
- `body_*`: 選ばれた定義の本体だけが、1回だけ動くこと
- `static_*`: 型ごとに別の名前の静的メソッド（文書が、多重定義の代わりに勧めている形）
- `omit_*`: 仮引数のデフォルト値
- `example_*`: 文書の例
-/

namespace CmVerify.Items.Cm.Call02

open CmVerify.Gen

/-- 宣言と本体を直接書く検査 -/
def raw (name : String) (decls body expect : List String) (what : String := "選ばれたコンストラクタの結果") : ExecCase :=
  { name, decls, body, expect := expect.map (.exact · what) }

/-! ## 幾つもの構造体 -/

def manyCases : List ExecCase := [
  -- 同じ個数のコンストラクタを持つ、別の構造体
  raw "many_records" ["struct Ra { string t; }", "struct Rb { string t; }", "struct Rc { string t; }",
      "impl Ra {\n    self() { self.t = \"a0\"; }\n    overload self(int v) { self.t = \"a1 {v}\"; }\n    overload self(int v, string s) { self.t = \"a2 {v}{s}\"; }\n}",
      "impl Rb {\n    overload self(string v) { self.t = \"b1 {v}\"; }\n    self() { self.t = \"b0\"; }\n    overload self(double v, bool f) { self.t = \"b2 {v}{f}\"; }\n}",
      "impl Rc {\n    self(Ra a) { self.t = \"c1 \" + a.t; }\n    overload self(Ra a, Rb b) { self.t = \"c2 \" + a.t + \" \" + b.t; }\n}"]
    ["Ra a1(5);", "Rb b1(\"x\");", "Rb b2(1.5, true);", "Ra a2(6, \"y\");", "Rc c1(a1);", "Rc c2(a2, b2);", "Ra a0;", "Rb b0;", "println(a1.t);", "println(b1.t);", "println(b2.t);", "println(a2.t);", "println(c1.t);", "println(c2.t);", "println(\"{a0.t} {b0.t}\");"]
    ["a1 5", "b1 x", "b2 1.5true", "a2 6y", "c1 a1 5", "c2 a2 6y b2 1.5true", "a0 b0"],
  -- 呼び出し先の構造体の名前が、別の構造体の名前の前の部分になっている形
  raw "many_prefix" ["struct Rd { int k; }", "struct Rd1 { int k; }", "struct Rd12 { int k; }", "impl Rd {\n    self(int a) { self.k = a + 100; }\n    overload self(int a, int b) { self.k = a + b + 200; }\n}",
      "impl Rd1 {\n    self(int a) { self.k = a + 300; }\n    overload self(int a, int b) { self.k = a + b + 400; }\n}", "impl Rd12 {\n    self(int a) { self.k = a + 500; }\n    overload self(int a, int b) { self.k = a + b + 600; }\n}"]
    ["Rd a(1);", "Rd b(1, 2);", "Rd1 c(1);", "Rd1 d(1, 2);", "Rd12 e(1);", "Rd12 f(1, 2);", "println(\"{a.k} {b.k} {c.k} {d.k} {e.k} {f.k}\");"] ["101 203 301 403 501 603"]]

/-! ## ネストした型とジェネリック構造体 -/

def nestedCases : List ExecCase := [
  raw "nested_type" ["struct Oa {\n    struct Inner { string t; }\n    int k;\n}", "struct Ob {\n    struct Inner { string t; }\n    int k;\n}",
      "impl Oa::Inner {\n    self() { self.t = \"a0\"; }\n    overload self(int v) { self.t = \"a1 {v}\"; }\n}", "impl Ob::Inner {\n    self() { self.t = \"b0\"; }\n    overload self(int v) { self.t = \"b1 {v}\"; }\n    overload self(int v, int w) { self.t = \"b2 {v} {w}\"; }\n}",
      "impl Oa {\n    self(int k) { self.k = k; }\n}"]
    ["Oa::Inner a(3);", "Ob::Inner b(4);", "Ob::Inner c(5, 6);", "Oa::Inner d;", "Oa o(7);", "println(\"{a.t} {b.t} {c.t} {d.t} {o.k}\");"] ["a1 3 b1 4 b2 5 6 a0 7"],
  raw "generic_record" ["struct Bg<T> { T v; string t; }", "impl<T> Bg<T> {\n    self() { self.t = \"g0\"; }\n    overload self(T v) { self.v = v; self.t = \"g1\"; }\n    overload self(T v, int n) { self.v = v; self.t = \"g2 {n}\"; }\n    overload self(int n, T v, T w) { self.v = w; self.t = \"g3 {n}\"; }\n}"]
    ["Bg<int> a(5);", "Bg<string> b(\"x\");", "Bg<string> c(\"y\", 3);", "Bg<int> d(4, 6, 7);", "Bg<double> e(1.5, 8);", "Bg<int> f;", "println(\"{a.v} {a.t}\");", "println(\"{b.v} {b.t}\");", "println(\"{c.v} {c.t}\");", "println(\"{d.v} {d.t}\");", "println(\"{e.v} {e.t}\");", "println(\"{f.v} {f.t}\");"]
    ["5 g1", "x g1", "y g2 3", "7 g3 4", "1.5 g2 8", "0 g0"],
  raw "generic_two_params" ["struct Pg<K, V> { K k; V v; string t; }", "impl<K, V> Pg<K, V> {\n    self(K k) { self.k = k; self.t = \"p1\"; }\n    overload self(K k, V v) { self.k = k; self.v = v; self.t = \"p2\"; }\n}"]
    ["Pg<int, string> a(1);", "Pg<int, string> b(2, \"b\");", "Pg<string, int> c(\"c\");", "Pg<string, int> d(\"d\", 4);", "println(\"{a.k} [{a.v}] {a.t}\");", "println(\"{b.k} [{b.v}] {b.t}\");", "println(\"{c.k} [{c.v}] {c.t}\");", "println(\"{d.k} [{d.v}] {d.t}\");"]
    ["1 [] p1", "2 [b] p2", "c [0] p1", "d [4] p2"]]

/-! ## 本体が1回だけ動くこと -/

def bodyCases : List ExecCase := [
  raw "body_once" ["struct Rn { int k; }", "impl Rn {\n    self() { println(\"in0\"); self.k = 0; }\n    overload self(int a) { println(\"in1\"); self.k = a; }\n    overload self(int a, int b) { println(\"in2\"); self.k = a * b; }\n    overload self(int a, int b, int c) { println(\"in3\"); self.k = a * b * c; }\n}"]
    ["Rn a(2, 3);", "println(\"{a.k}\");", "Rn b;", "println(\"{b.k}\");", "Rn c = Rn(2, 3, 4);", "println(\"{c.k}\");", "auto d = Rn(9);", "println(\"{d.k}\");"] ["in2", "6", "in0", "0", "in3", "24", "in1", "9"],
  -- 反復ごとに、別の定義を選ぶ
  raw "body_loop" ["struct Rl { string t; }", "impl Rl {\n    self(int a) { self.t = \"one {a}\"; }\n    overload self(int a, int b) { self.t = \"two {a} {b}\"; }\n}"]
    ["for (int i = 0; i < 4; i++) {", "    if (i % 2 == 0) {", "        Rl x(i);", "        println(x.t);", "    } else {", "        Rl x(i, i * 10);", "        println(x.t);", "    }", "}"] ["one 0", "two 1 10", "one 2", "two 3 30"],
  -- コンストラクタの中で、同じ構造体の別のコンストラクタを呼ぶ
  raw "body_inner" ["struct Ri { int k; }", "impl Ri {\n    self() { self.k = 3; }\n    overload self(int a) { Ri base; self.k = base.k + a; }\n    overload self(int a, int b) { Ri one(a); self.k = one.k * b; }\n}"]
    ["Ri x(4, 5);", "Ri y(1);", "println(\"{x.k} {y.k}\");"] ["35 4"],
  -- 再帰するコンストラクタ
  raw "body_recursive" ["struct Rr { int k; }", "impl Rr {\n    self() { self.k = 1; }\n    overload self(int n) {\n        if (n == 0) {\n            self.k = 1;\n            return;\n        }\n        Rr less(n - 1);\n        self.k = less.k * n;\n    }\n}"]
    ["Rr x(5);", "println(\"{x.k}\");"] ["120"],
  -- 途中で抜ける定義と、`self` のメソッドを呼ぶ定義
  raw "body_return" ["struct Re { int k; int m; }", "impl Re {\n    self(int a) {\n        self.k = a;\n        if (a > 10) {\n            return;\n        }\n        self.m = 1;\n    }\n    overload self(int a, int b) {\n        self.set(a + b);\n        self.m = 2;\n    }\n    void set(int v) { self.k = v; }\n}"]
    ["Re x(11);", "Re y(5);", "Re z(6, 7);", "println(\"{x.k}{x.m} {y.k}{y.m} {z.k}{z.m}\");"] ["110 51 132"],
  -- 呼び出し元が、関数、メソッド、静的メソッド、別の構造体のコンストラクタである形
  raw "body_places" ["struct Rp { string t; }", "impl Rp {\n    self() { self.t = \"p0\"; }\n    overload self(int a) { self.t = \"p1 {a}\"; }\n    overload self(string s, int a) { self.t = \"p2 {s}{a}\"; }\n    static string build(int a) { Rp r(a); return r.t; }\n    string again(int a) { Rp r(self.t, a); return r.t; }\n}",
      "struct Rq { string t; }", "impl Rq {\n    self(int a) { Rp r(a); self.t = \"q1 \" + r.t; }\n    overload self(int a, int b) { Rp r(\"z\", b); self.t = \"q2 \" + r.t; }\n}", "string from_function(int a) { Rp r(\"f\", a); return r.t; }"]
    ["Rp r;", "println(r.t);", "println(Rp::build(4));", "println(r.again(5));", "Rq x(6);", "Rq y(7, 8);", "println(x.t);", "println(y.t);", "println(from_function(9));"] ["p0", "p1 4", "p2 p05", "q1 p1 6", "q2 p2 z8", "p2 f9"]]

/-! ## 型ごとに別の名前の静的メソッド -/

def staticCases : List ExecCase := [
  raw "static_factories" ["struct Vs { string t; }", "struct Pv { int x; }", "impl Vs {\n    self() { self.t = \"none\"; }\n    overload self(long n) { self.t = \"long {n}\"; }\n    static Vs from_text(string s) { return Vs{t: \"text \" + s}; }\n    static Vs from_real(double d) { return Vs{t: \"real {d}\"}; }\n    static Vs from_flag(bool b) { return Vs{t: \"flag {b}\"}; }\n    static Vs from_point(Pv p) { return Vs{t: \"point {p.x}\"}; }\n    static Vs from_long(long n) { Vs v(n); return v; }\n}"]
    ["Vs a = Vs::from_text(\"x\");", "Vs b = Vs::from_real(2.5);", "Vs c = Vs::from_flag(true);", "Vs d = Vs::from_point(Pv{x: 4});", "long n = 5000000000;", "Vs e = Vs::from_long(n);", "Vs f(n);", "Vs g;", "println(a.t);", "println(b.t);", "println(c.t);", "println(d.t);", "println(e.t);", "println(f.t);", "println(g.t);"]
    ["text x", "real 2.5", "flag true", "point 4", "long 5000000000", "long 5000000000", "none"] "静的メソッドで作った値"]

/-! ## 仮引数のデフォルト値 -/

def omitDecls (r : String) : List String := [s!"struct {r} \{ int k; }", s!"impl {r} \{\n    self(int a, int b = 5) \{ self.k = a * 10 + b; }\n}"]

def omitThree (r : String) : List String := [s!"struct {r} \{ int k; }", s!"impl {r} \{\n    self() \{ self.k = 1; }\n    overload self(int a, string s = \"abc\", int b = 7) \{ self.k = a * 100 + (s.len() as int) * 10 + b; }\n}"]

def omitCases : List ExecCase := [
  raw "omit_none" (omitDecls "Ro1") ["Ro1 x(1, 2);", "println(\"{x.k}\");"] ["12"],
  raw "omit_last" (omitDecls "Ro2") ["Ro2 x(1);", "println(\"{x.k}\");"] ["15"] "省略した仮引数は、デフォルト値になる",
  raw "omit_init" (omitDecls "Ro3") ["Ro3 x = Ro3(2);", "println(\"{x.k}\");"] ["25"] "省略した仮引数は、デフォルト値になる",
  -- `overload` の付いた定義の、後ろの1つと2つを省略する形
  raw "omit_overload_one" (omitThree "Ro4") ["Ro4 x(1, \"z\");", "println(\"{x.k}\");"] ["117"] "省略した仮引数は、デフォルト値になる",
  raw "omit_overload_two" (omitThree "Ro5") ["Ro5 x(1);", "println(\"{x.k}\");"] ["137"] "省略した仮引数は、デフォルト値になる",
  raw "omit_overload_none" (omitThree "Ro6") ["Ro6 x(1, \"zz\", 4);", "Ro6 y;", "println(\"{x.k} {y.k}\");"] ["124 1"],
  raw "omit_generic" ["struct Rog<T> { T v; int n; }", "impl<T> Rog<T> {\n    self(T v, int n = 5) { self.v = v; self.n = n; }\n}"] ["Rog<string> x(\"b\");", "println(\"{x.v} {x.n}\");"] ["b 5"] "省略した仮引数は、デフォルト値になる"]

/-! ## 文書の例 -/

def example' (name : String) (parts : List String) (lines : List String) : ExecCase :=
  { name := s!"example_{name}", whole := some ("import std::io::println;\n\n" ++ "\n\n".intercalate parts ++ "\n"), expect := lines.map (.exact · "例の出力") }

def exampleCases : List ExecCase := [
  -- 「デフォルトコンストラクタ」と「引数付きコンストラクタ」（`docs/tutorials/ja/types/structs.md`。2つ目の `impl` ブロックは、1つ目へ足す形で書かれている）
  example' "point" [r#"struct Point {
    int x;
    int y;
}"#, r#"impl Point {
    self() {
        self.x = 0;
        self.y = 0;
    }
}"#, r#"impl Point {
    overload self(int x, int y) {
        self.x = x;
        self.y = y;
    }
}"#, r#"int main() {
    Point origin;  // (0, 0)で初期化
    println("({origin.x}, {origin.y})");
    Point p1;           // デフォルト: (0, 0)
    Point p2(10, 20);   // 引数付き: (10, 20)
    println("({p1.x}, {p1.y}) ({p2.x}, {p2.y})");
    return 0;
}"#] ["(0, 0)", "(0, 0) (10, 20)"],
  -- 「複数のコンストラクタ」
  example' "rectangle" [r#"struct Rectangle {
    int width;
    int height;
}"#, r#"impl Rectangle {
    // デフォルト: 1x1
    self() {
        self.width = 1;
        self.height = 1;
    }

    // 正方形
    overload self(int size) {
        self.width = size;
        self.height = size;
    }

    // 長方形
    overload self(int w, int h) {
        self.width = w;
        self.height = h;
    }
}"#, r#"int main() {
    Rectangle r1;        // 1x1
    Rectangle r2(5);     // 5x5
    Rectangle r3(3, 4);  // 3x4
    println("{r1.width}x{r1.height} {r2.width}x{r2.height} {r3.width}x{r3.height}");
    return 0;
}"#] ["1x1 5x5 3x4"],
  example' "value" [r#"struct Value {
    long number;
    string text;
}"#, r#"impl Value {
    self() {
        self.number = 0;
        self.text = "";
    }

    overload self(long n) {
        self.number = n;
        self.text = "";
    }

    // 型ごとに別の名前の静的メソッドで値を作る
    static Value from_text(string s) {
        return Value{number: 0, text: s};
    }
}"#, r#"int main() {
    Value a(5);
    Value b = Value::from_text("hello");
    println("{a.number} {b.text}");  // 5 hello
    return 0;
}"#] ["5 hello"],
  -- 3.1節の `Resource`（デストラクタの本体に、破棄を数えるための出力を足した）
  example' "resource" ["struct Resource { int value; }", r#"impl Resource {
    // デフォルトコンストラクタ（overload不要）
    self() {
        self.value = 0;
    }

    // 追加コンストラクタ（overload必須）
    overload self(int v) {
        self.value = v;
    }

    // デストラクタ（オーバーロード不可）
    ~self() {
        println("drop {self.value}");
    }
}"#, r#"int main() {
    Resource a;
    Resource b(7);
    println("{a.value} {b.value}");
    return 0;
}"#] ["0 7", "drop 7", "drop 0"]]

/-- `structs.md` の、書けないとコメントで説明されている定義を戻した例 -/
def exampleReject : ExecCase :=
  { name := "example_value_text"
    whole := some r#"import std::io::println;

struct Value {
    long number;
    string text;
}

impl Value {
    self() {
        self.number = 0;
        self.text = "";
    }

    overload self(long n) {
        self.number = n;
        self.text = "";
    }

    overload self(string s) {
        self.number = 0;
        self.text = s;
    }
}

int main() {
    Value a(5);
    println("{a.number}");
    return 0;
}
"#
    expect := []
    ending := .reject ["functions named 'Value__ctor_1' have different parameter or return types"] }

end CmVerify.Items.Cm.Call02
