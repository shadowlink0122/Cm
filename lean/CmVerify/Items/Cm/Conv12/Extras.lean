import CmVerify.Items.Cm.Conv12.Rejects

/-!
# CM-CONV-12 の、ジェネリック構造体、`static` の変数、グローバル変数、チュートリアルの例の検査

- `generic_`: ジェネリック構造体のコンストラクタ（型引数を書いた宣言の形）
  - `docs/tutorials/ja/types/generics.md` の「ジェネリックコレクションのRAII」が、`Vector<int> v;` と `Vector<int> v();` の両方で、引数なしのコンストラクタが呼ばれると定めている
  - `docs/tutorials/ja/stdlib/mem.md` の `UniquePtr<int> u(42);` が、型パラメータの仮引数へ実引数を渡す形である
  - 仮引数の型は、型パラメータへ型引数を当てはめた型として扱う（`Box<long>` の `self(T a0)` の仮引数は `long`）
  - `generic_param_bare` は、ジェネリック関数の中で、型パラメータそのものを型にした、初期化子の無い宣言（`T z;`）である
    - `docs/design/CANONICAL_SPEC.md` の10.6節が、「`T`が引数なしコンストラクタを持つ構造体であってもコンストラクタは呼ばれない」と定めている
- `generic_expr_`: ジェネリック構造体のコンストラクタを、初期化子の形（`Box<int> b = Box<int>(6);`）と `auto` の形で呼ぶ
  - `docs/tutorials/ja/basics/pointers.md` の `Point pt = Point(10, 20);` と同じ形を、ジェネリック構造体に使う
- `reject_generic_`: ジェネリック構造体のコンストラクタの、型の合わない実引数と、個数の合わない実引数
  - `docs/design/CANONICAL_SPEC.md` の10.9節の「ジェネリック構造体のメソッド呼び出しでも、実引数の型を束縛済みの型引数と照合する」と同じ規則が、コンストラクタにも当たるとして確かめる
- `static_`: `static` を付けた宣言の形と、初期化子の形
  - `docs/tutorials/ja/basics/variables.md` の「static変数」が、`static` の変数は「初回のみ初期化」され、「値が保持される」と定めている
- `global_`: グローバル変数の宣言の初期化子に書いた、式の形のコンストラクタの呼び出し
  - `docs/tutorials/ja/basics/variables.md` の「グローバル変数の初期化」が、「関数呼び出しなど実行時にしか決まらない初期化子は、`main` の本体より前に宣言順で1回だけ評価されます」と定めている
  - 今の `cm` ではリンクできないので、他の検査と別のまとまり（別のプログラム）にする
- `example_`: `docs/tutorials/ja/types/structs.md` の「コンストラクタ」と「直接実装 (Inherent Impl)」の例
-/

namespace CmVerify.Items.Cm.Conv12

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Construct

/-- ジェネリック構造体 `Box<T>` の宣言 -/
def boxDecls : List String := [
  "struct Box<T> { T item; int count; }",
  "\n".intercalate [
    "impl<T> Box<T> {",
    "    self() { self.count = -1; }",
    "    overload self(T a0) { self.item = a0; self.count = 1; }",
    "    overload self(T a0, int a1) { self.item = a0; self.count = a1; }",
    "}" ] ]

/-- ジェネリック構造体 `Box<T>` と `Pair<A, B>` の宣言 -/
def genericDecls : List String := boxDecls ++ [
  "struct Pair<A, B> { A first; B second; }",
  "impl<A, B> Pair<A, B> { self(A a0, B a1) { self.first = a0; self.second = a1; } }" ]

/-- 型引数が `t` のときの、`Box<T>` のコンストラクタの一覧 -/
def boxCtors (t : Ty) : Ctors := [[], [t], [t, .int .int]]

/-- `Box<T>` のコンストラクタの本体が `count` に入れる値（`i` は定義の順の番号、`count` は2番目の実引数） -/
def boxCount (i : Nat) (count : Int) : Int :=
  match i with
  | 0 => -1
  | 1 => 1
  | _ => count

/-- `Box<T> b(item, count);` などの呼び出しの後の、`item` と `count` を出力した行（`item` は、出力したときの文字列） -/
def boxLine (t : Ty) (args : List Ty) (item : String) (count : Int) : String :=
  let o := if args.isEmpty then bare (boxCtors t) else Construct.call (boxCtors t) args
  match o with
  | some (.calls 0) => toString (boxCount 0 count)
  | some (.calls i) => s!"{item} {boxCount i count}"
  | _ => "規定しない"

/-- 引数なしのコンストラクタを持つ構造体 `Gz` と、型パラメータそのものを型にした宣言を持つジェネリック関数（10.6節の例と同じ形） -/
def gzDecls : List String := [
  "struct Gz { int mark; int v; }",
  "impl Gz { self() { self.mark = 10; self.v = -100; } }",
  "<T> T gen_zero(T sample) { T z; return z; }" ]

/-- `Gz` のコンストラクタの一覧 -/
def gzCtors : Ctors := [[]]

/-- 宣言の結果から決まる、`mark` と `v` を出力した行 -/
def gzLine (o : Option Outcome) : String :=
  match o with
  | some (.calls 0) => "10 -100"
  | some .zero => "0 0"
  | _ => "規定しない"

/-- ジェネリック構造体のコンストラクタの検査 -/
def genericCases : List ExecCase :=
  let int : Ty := .int .int
  [ { name := "generic_int_bare"
      decls := genericDecls
      body := ["Box<int> b;", "println(\"{b.count}\");"]
      expect := [Line.exact (boxLine int [] "" 0) "Box<int> b; の count"] },
    { name := "generic_int_paren"
      decls := genericDecls
      body := ["Box<int> b();", "println(\"{b.count}\");"]
      expect := [Line.exact (boxLine int [] "" 0) "Box<int> b(); の count"] },
    { name := "generic_int_decl_1"
      decls := genericDecls
      body := ["Box<int> b(5);", "println(\"{b.item} {b.count}\");"]
      expect := [Line.exact (boxLine int [int] "5" 0) "Box<int> b(5); の item、count"] },
    { name := "generic_int_decl_2"
      decls := genericDecls
      body := ["Box<int> b(6, 7);", "println(\"{b.item} {b.count}\");"]
      expect := [Line.exact (boxLine int [int, int] "6" 7) "Box<int> b(6, 7); の item、count"] },
    { name := "generic_long_decl_1"
      decls := genericDecls
      body := ["long big = 9000000000;", "Box<long> b(big);", "println(\"{b.item} {b.count}\");"]
      expect := [Line.exact (boxLine (.int .long) [.int .long] "9000000000" 0) "Box<long> b(big); の item、count"] },
    { name := "generic_string_decl_2"
      decls := genericDecls
      body := ["Box<string> b(\"x\", 3);", "println(\"[{b.item}] {b.count}\");"]
      expect := [Line.exact (boxLine .string [.string, int] "[x]" 3) "Box<string> b(\"x\", 3); の item、count"] },
    { name := "generic_bool_decl_1"
      decls := genericDecls
      body := ["Box<bool> b(true);", "println(\"{b.item} {b.count}\");"]
      expect := [Line.exact (boxLine .bool [.bool] "true" 0) "Box<bool> b(true); の item、count"] },
    { name := "generic_pair_decl"
      decls := genericDecls
      body := ["Pair<int, string> p(3, \"x\");", "println(\"{p.first} [{p.second}]\");"]
      expect := [Line.exact (match Construct.call [[int, .string]] [int, .string] with
        | some (.calls 0) => "3 [x]"
        | _ => "規定しない") "Pair<int, string> p(3, \"x\"); の first、second"] },
    { name := "generic_int_run"
      decls := genericDecls ++ ["void gen_via(int k) { Box<int> b(k, k + 1); println(\"{b.item} {b.count}\"); }"]
      body := [
        "int[2] ks = [5, -6];",
        "for (int i = 0; i < 2; i++) {",
        "    gen_via(ks[i]);",
        "}" ]
      expect := ([5, -6] : List Int).map fun k =>
        Line.exact (boxLine int [int, int] (toString k) (k + 1)) s!"Box<int> b(k, k + 1); の item、count（k = {k}）" },
    -- 型引数を当てはめた仮引数の型に適合するリテラル
    { name := "generic_long_decl_lit"
      decls := genericDecls
      body := ["Box<long> b(5);", "println(\"{b.item} {b.count}\");"]
      expect := [Line.exact (match intLitTy (.int .long) 5 with
        | some t => boxLine (.int .long) [t] "5" 0
        | none => "規定しない") "Box<long> b(5); の item、count"] },
    { name := "generic_ulong_decl_lit"
      decls := genericDecls
      body := ["Box<ulong> b(0xFFFFFFFFFFFFFFFF);", "println(\"{b.item} {b.count}\");"]
      expect := [Line.exact (match intLitTy (.int .ulong) 0xFFFFFFFFFFFFFFFF with
        | some t => boxLine (.int .ulong) [t] (toString (0xFFFFFFFFFFFFFFFF : Nat)) 0
        | none => "規定しない") "Box<ulong> b(0xFFFFFFFFFFFFFFFF); の item、count"] },
    -- 型引数を当てはめた仮引数の型への「拡大」
    { name := "generic_long_decl_widen"
      decls := genericDecls
      body := ["int k = -7;", "Box<long> b(k);", "println(\"{b.item} {b.count}\");"]
      expect := [Line.exact (boxLine (.int .long) [int] (toString (widenInt .int .long (-7))) 0)
        "int k = -7; Box<long> b(k); の item、count"] },
    -- 型パラメータそのものを型にした、初期化子の無い宣言（コンストラクタは呼ばれない）
    { name := "generic_param_bare"
      decls := gzDecls
      body := [
        "Gz seed;",
        "Gz got = gen_zero(seed);",
        "println(\"{seed.mark} {seed.v}\");",
        "println(\"{got.mark} {got.v}\");" ]
      expect := [
        Line.exact (gzLine (bare gzCtors)) "Gz seed; の mark、v",
        Line.exact (gzLine (some (bareParam gzCtors))) "T が Gz のときの T z; の mark、v" ] } ]

/-- ジェネリック構造体のコンストラクタを、宣言の形のほかで呼ぶ検査（ジェネリックでない構造体と、同じ意味にする） -/
def genericExprCases : List ExecCase :=
  let int : Ty := .int .int
  let box (name : String) (form : Form) (t : Ty) (ty : String) (args : List String) (tys : List Ty) (item : String) (count : Int) : ExecCase :=
    { name := s!"generic_expr_{name}", decls := genericDecls
      body := [form.stmt s!"Box<{ty}>" "b" args, if args.isEmpty then "println(\"{b.count}\");" else "println(\"{b.item} {b.count}\");"]
      expect := [Line.exact (boxLine t tys item count) (form.stmt s!"Box<{ty}>" "b" args)] }
  [ box "int_0" .init int "int" [] [] "" 0, box "int_1" .init int "int" ["6"] [int] "6" 0, box "int_2" .init int "int" ["6", "7"] [int, int] "6" 7,
    box "string_2" .init .string "string" ["\"x\"", "3"] [.string, int] "x" 3, box "int_auto" .auto int "int" ["6"] [int] "6" 0,
    { name := "generic_expr_pair", decls := genericDecls
      body := ["Pair<int, string> p = Pair<int, string>(3, \"x\");", "println(\"{p.first} [{p.second}]\");"]
      expect := [Line.exact "3 [x]" "Pair<int, string>(3, \"x\") の first、second"] } ]

/-- ジェネリック構造体のコンストラクタの、合わない実引数が、コンパイルエラーになることの検査 -/
def genericRejectCases : List ExecCase := [
  { name := "reject_generic_type"
    decls := boxDecls
    body := ["Box<int> b(\"x\");", "println(\"{b.count}\");"]
    expect := []
    ending := .reject rejectDiags },
  { name := "reject_generic_count"
    decls := boxDecls
    body := ["Box<int> b(1, 2, 3);", "println(\"{b.count}\");"]
    expect := []
    ending := .reject rejectDiags } ]

/-- `static` の変数にする構造体の宣言 -/
def staticDecls : List String := [
  "struct St { int id; }",
  "impl St { self(int a0) { self.id = a0; } }" ]

/--
`static` の変数を、最初の呼び出しでコンストラクタが実引数 `start` で初期化し、呼び出しのたびに `id` を1つ増やして返す関数の、
`n` 回目（`1` から数える）の呼び出しの戻り値。
-/
def staticValue (start : Int) (n : Nat) : Option Int :=
  match Construct.call [[.int .int]] [.int .int] with
  | some (.calls 0) => some (start + (n : Int))
  | _ => none

/-- `static` の変数の検査（`init` は、関数の中の宣言の文） -/
def staticCase (name init : String) : ExecCase :=
  let fn := s!"st_{name}_next"
  let text := fun (n : Nat) => match staticValue 5 n with
    | some v => toString v
    | none => "規定しない"
  { name := s!"static_{name}"
    decls := staticDecls ++ [s!"int {fn}() \{ {init} r.id = r.id + 1; return r.id; }"]
    body := [
      s!"int first = {fn}();",
      s!"int second = {fn}();",
      s!"int third = {fn}();",
      "println(\"{first} {second} {third}\");" ]
    expect := [Line.exact s!"{text 1} {text 2} {text 3}" s!"{init} の後、id を1つ増やして返す関数の、3回の呼び出しの戻り値"] }

/-- `static` の変数の検査 -/
def staticCases : List ExecCase := [
  staticCase "decl" "static St r(5);",
  staticCase "init" "static St r = St(5);" ]

/-- グローバル変数にする構造体の宣言 -/
def globalDecls : List String := [
  "struct Gl { int a; int b; }",
  "impl Gl { self(int a0, int a1) { self.a = a0; self.b = a1; } }" ]

/-- `Gl(a0, a1)` で作った値のフィールド `a` と `b`（意味論の定義が選んだコンストラクタの本体が入れる値） -/
def globalFields (a0 a1 : Int) : Option (Int × Int) :=
  match Construct.call [[.int .int, .int .int]] [.int .int, .int .int] with
  | some (.calls 0) => some (a0, a1)
  | _ => none

/-- グローバル変数の宣言の初期化子に、式の形のコンストラクタの呼び出しを書く検査 -/
def globalCase : ExecCase :=
  let init := "Gl gl_made = Gl(6, 7);"
  { name := "global_init"
    decls := globalDecls ++ [init]
    body := ["println(\"{gl_made.a} {gl_made.b}\");"]
    expect := [Line.exact (match globalFields 6 7 with
      | some (a, b) => s!"{a} {b}"
      | none => "規定しない") s!"グローバル変数の宣言 {init} の a、b"] }

/-- 「デフォルトコンストラクタ」と「引数付きコンストラクタ」の `Point`（チュートリアルと同じく、2つの `impl` に分けて書く） -/
def pointDecls : List String := [
  "struct Point {\n    int x;\n    int y;\n}",
  "impl Point {\n    self() {\n        self.x = 0;\n        self.y = 0;\n    }\n}",
  "impl Point {\n    overload self(int x, int y) {\n        self.x = x;\n        self.y = y;\n    }\n}" ]

/-- `Point` のコンストラクタの一覧 -/
def pointCtors : Ctors := [[], [.int .int, .int .int]]

/-- `Point` のコンストラクタの本体が、`x` と `y` に入れる値 -/
def pointBody (i : Nat) (args : List Int) : Option (Int × Int) :=
  match i, args with
  | 0, [] => some (0, 0)
  | 1, [x, y] => some (x, y)
  | _, _ => none

/-- `Point p(args);`（`args` が空のときは `Point p;`）の `(x, y)` -/
def pointText (args : List Int) : String :=
  let o := if args.isEmpty then bare pointCtors else Construct.call pointCtors (args.map fun _ => .int .int)
  match o.bind fun
    | .calls i => pointBody i args
    | _ => none with
  | some (x, y) => s!"({x}, {y})"
  | none => "規定しない"

/-- 「複数のコンストラクタ」の `Rectangle` -/
def rectangleDecls : List String := [
  "struct Rectangle {\n    int width;\n    int height;\n}",
  "\n".intercalate [
    "impl Rectangle {",
    "    self() {",
    "        self.width = 1;",
    "        self.height = 1;",
    "    }",
    "    overload self(int size) {",
    "        self.width = size;",
    "        self.height = size;",
    "    }",
    "    overload self(int w, int h) {",
    "        self.width = w;",
    "        self.height = h;",
    "    }",
    "}" ] ]

/-- `Rectangle` のコンストラクタの一覧 -/
def rectangleCtors : Ctors := [[], [.int .int], [.int .int, .int .int]]

/-- `Rectangle` のコンストラクタの本体が、`width` と `height` に入れる値 -/
def rectangleBody (i : Nat) (args : List Int) : Option (Int × Int) :=
  match i, args with
  | 0, [] => some (1, 1)
  | 1, [size] => some (size, size)
  | 2, [w, h] => some (w, h)
  | _, _ => none

/-- `Rectangle r(args);`（`args` が空のときは `Rectangle r;`）の `幅x高さ` -/
def rectangleText (args : List Int) : String :=
  let o := if args.isEmpty then bare rectangleCtors else Construct.call rectangleCtors (args.map fun _ => .int .int)
  match o.bind fun
    | .calls i => rectangleBody i args
    | _ => none with
  | some (w, h) => s!"{w}x{h}"
  | none => "規定しない"

/-- 「複数のコンストラクタ」の `Value` -/
def valueDecls : List String := [
  "struct Value {\n    long number;\n    string text;\n}",
  "\n".intercalate [
    "impl Value {",
    "    self() {",
    "        self.number = 0;",
    "        self.text = \"\";",
    "    }",
    "    overload self(long n) {",
    "        self.number = n;",
    "        self.text = \"\";",
    "    }",
    "    static Value from_text(string s) {",
    "        return Value{number: 0, text: s};",
    "    }",
    "}" ] ]

/-- 「直接実装 (Inherent Impl)」の `Point`（コンストラクタは `self(int x, int y)` だけ） -/
def inherentDecls : List String := [
  "struct Point {\n    int x;\n    int y;\n}",
  "\n".intercalate [
    "impl Point {",
    "    self(int x, int y) {",
    "        self.x = x;",
    "        self.y = y;",
    "    }",
    "    void translate(int dx, int dy) {",
    "        self.x += dx;",
    "        self.y += dy;",
    "    }",
    "    void print() {",
    "        println(\"Point({self.x}, {self.y})\");",
    "    }",
    "}" ] ]

/-- 「コンストラクタ」の節の例（1つのプログラムにまとめられるもの） -/
def exampleCases : List ExecCase := [
  -- 「デフォルトコンストラクタ」
  { name := "example_point_default"
    decls := pointDecls
    body := ["Point origin;", "println(\"({origin.x}, {origin.y})\");"]
    expect := [Line.exact (pointText []) "注釈: Point origin;  // (0, 0)で初期化"] },
  -- 「引数付きコンストラクタ」（例は値を出力しないので、出力の文を足す）
  { name := "example_point_args"
    decls := pointDecls
    body := [
      "Point p1;",
      "Point p2(10, 20);",
      "println(\"({p1.x}, {p1.y}) ({p2.x}, {p2.y})\");" ]
    expect := [Line.exact s!"{pointText []} {pointText [10, 20]}" "注釈: デフォルト: (0, 0)、引数付き: (10, 20)"] },
  -- 「複数のコンストラクタ」（例は値を出力しないので、出力の文を足す）
  { name := "example_rectangle"
    decls := rectangleDecls
    body := [
      "Rectangle r1;",
      "Rectangle r2(5);",
      "Rectangle r3(3, 4);",
      "println(\"{r1.width}x{r1.height} {r2.width}x{r2.height} {r3.width}x{r3.height}\");" ]
    expect := [
      Line.exact s!"{rectangleText []} {rectangleText [5]} {rectangleText [3, 4]}" "注釈: 1x1、5x5、3x4" ] },
  -- 「複数のコンストラクタ」の `Value`
  { name := "example_value"
    decls := valueDecls
    body := [
      "Value a(5);",
      "Value b = Value::from_text(\"hello\");",
      "println(\"{a.number} {b.text}\");" ]
    expect := [Line.exact (match Construct.call [[], [.int .long]] ((intLitTy (.int .long) 5).toList) with
      | some (.calls 1) => "5 hello"
      | _ => "規定しない") "注釈: println(\"{a.number} {b.text}\");  // 5 hello"] } ]

/-- 「直接実装 (Inherent Impl)」の例（`Point` の定義が違うので、別のプログラムにする） -/
def inherentCase : ExecCase :=
  let made := match Construct.call [[.int .int, .int .int]] [.int .int, .int .int] with
    | some (.calls 0) => some ((10 : Int), (20 : Int))
    | _ => none
  let text := fun (dx dy : Int) => match made with
    | some (x, y) => s!"Point({x + dx}, {y + dy})"
    | none => "規定しない"
  { name := "example_inherent"
    decls := inherentDecls
    body := ["Point p(10, 20);", "p.print();", "p.translate(5, 5);", "p.print();"]
    expect := [
      Line.exact (text 0 0) "注釈: p.print();      // Point(10, 20)",
      Line.exact (text 5 5) "注釈: p.print();      // Point(15, 25)" ] }

-- ジェネリック構造体の期待する行
#guard (genericCases.map fun c => c.expect.map (·.text)) == [
  ["-1"], ["-1"], ["5 1"], ["6 7"], ["9000000000 1"], ["[x] 3"], ["true 1"], ["3 [x]"], ["5 6", "-6 -5"],
  ["5 1"], ["18446744073709551615 1"], ["-7 1"], ["10 -100", "0 0"] ]
-- ジェネリック構造体の、合わない実引数は、型引数を当てはめた仮引数の型で、意味論の定義でコンパイルエラーになる
#guard Construct.call (boxCtors (.int .int)) [.string] == some .reject
#guard Construct.call (boxCtors (.int .int)) [.int .int, .int .int, .int .int] == some .reject
#guard genericRejectCases.all (·.alone)
-- `static` の変数は、最初の呼び出しで `5` になり、呼び出しのたびに1つ増える
#guard staticCases.map (fun c => c.expect.map (·.text)) == [["6 7 8"], ["6 7 8"]]
#guard (staticCases.map fun c => c.decls.getLast?) == [
  some "int st_decl_next() { static St r(5); r.id = r.id + 1; return r.id; }",
  some "int st_init_next() { static St r = St(5); r.id = r.id + 1; return r.id; }" ]
-- グローバル変数の宣言の初期化子に書いたコンストラクタの呼び出しは、実引数の値を、順にフィールドへ入れる
#guard globalCase.expect.map (·.text) == ["6 7"]
#guard globalCase.decls == [
  "struct Gl { int a; int b; }",
  "impl Gl { self(int a0, int a1) { self.a = a0; self.b = a1; } }",
  "Gl gl_made = Gl(6, 7);" ]
#guard !globalCase.alone
-- チュートリアルの注釈の値
#guard exampleCases.map (fun c => c.expect.map (·.text)) == [
  ["(0, 0)"], ["(0, 0) (10, 20)"], ["1x1 5x5 3x4"], ["5 hello"] ]
#guard inherentCase.expect.map (·.text) == ["Point(10, 20)", "Point(15, 25)"]
-- 期待する行に、規定しない値は無い
#guard (genericCases ++ staticCases ++ [globalCase] ++ exampleCases ++ [inherentCase]).all fun c =>
  c.expect.all fun l => !hasText l.text "規定しない"

end CmVerify.Items.Cm.Conv12
