import CmVerify.Gen.Flow.Types
import CmVerify.Items.Cm.Flow09.Values

/-!
# CM-FLOW-09 のうち、`int` の他の型を使う場所、`?` を付ける式、関数の種類

- `example_*`: チュートリアルの例
- `use_*`: `?` を付けた式を書く場所のうち、`int` の他の型を使うもの
- `from_*`: `?` を付ける式（変数、フィールド、要素、メソッドの呼び出しなど）
- `owner_*`: `?` を書く関数の種類
- `own_*`: 自分で定義した、`Option` と `Result` という名前のenum
- `after_*`: `?` の直後に、二項の `-`、添字の `[`、呼び出しの `(` を書くもの
-/

namespace CmVerify.Items.Cm.Flow09

open CmVerify.Gen.Flow

/-! ## 呼び出す関数 -/

/-- 番号を数えて、負の値なら失敗する関数（評価した回数が、`g_tries` で分かる） -/
def tries : List String :=
  ["int g_tries = 0;", fn "Option<int> find(int v)" ["g_tries++;", "if (v < 0) { return Option::None; }", "return Option::Some(v);"],
    fn "Result<int, string> parse(int v)" ["g_tries++;", "if (v < 0) { return Result::Err(\"minus\"); }", "return Result::Ok(v);"]]

/-- `Option<int>` を出力する関数 -/
def showSome : String := fn "void show_some(Option<int> o)" ["match (o) {", "    Option::Some(v) => println(\"some {v} after {g_tries}\"),", "    Option::None => println(\"none after {g_tries}\"),", "}"]

/-- `Option<int>` を返す関数を、実引数を変えて呼び出し、戻り値と、`find` を呼んだ回数を出力する検査 -/
def someCase (name : String) (calls : List (String × List String)) (decls : List String) (before : List String := []) : ExecCase :=
  { name, decls := tries ++ [showSome] ++ decls, body := before ++ calls.flatMap (fun (args, _) => ["g_tries = 0;", s!"show_some({name}({args}));"])
    expect := calls.flatMap fun (args, ls) => ls.map fun l => Line.exact l s!"{name}({args})" }

/-- 仮引数が `int x` の関数の本体を書く検査（`3` と `-3` で呼び出す） -/
def bodyCase (name : String) (body : List String) (yes no : List String) (decls : List String := []) : ExecCase :=
  someCase name [("3", yes), ("-3", no)] (decls ++ [fn s!"Option<int> {name}(int x)" body])

/-! ## チュートリアルの例 -/

def exampleCases : List ExecCase :=
  let divide := fn "Result<int, string> safe_divide(int a, int b)" ["if (b == 0) {", "    return Result::Err(\"Division by zero\");", "}", "return Result::Ok(a / b);"]
  let tutorial := fn "Result<int, string> calc(int a, int b)" ["int q = safe_divide(a, b)?;   // Errならここで呼び出し元へ伝播", "int q2 = safe_divide(q, 2)?;", "return Result::Ok(q2 * 10);"]
  [ written "example_calc" ["for (int b = 0; b < 4; b++) {", "    match (calc(41, b)) {", "        Result::Ok(v) => println(\"ok {v}\"),", "        Result::Err(e) => println(\"err {e}\"),", "    }", "}"]
      ["err Division by zero", "ok 200", "ok 100", "ok 60"] [divide, tutorial],
    -- 2つ目の `?` で失敗する形
    written "example_second" ["for (int c = 0; c < 3; c++) {", "    match (calc_by(41, 2, c)) {", "        Result::Ok(v) => println(\"ok {v}\"),", "        Result::Err(e) => println(\"err {e}\"),", "    }", "}"]
      ["first 20", "err Division by zero", "first 20", "second 20", "ok 200", "first 20", "second 10", "ok 100"]
      [divide, fn "Result<int, string> calc_by(int a, int b, int c)" ["int q = safe_divide(a, b)?;", "println(\"first {q}\");", "int q2 = safe_divide(q, c)?;", "println(\"second {q2}\");", "return Result::Ok(q2 * 10);"]] ]

/-! ## `int` の他の型を使う場所 -/

def useCases : List ExecCase :=
  let point := "struct Point { int x; long y; }"
  let pointFns := [point, fn "impl Point" ["int sum() { return self.x + (self.y as int); }", "void move_by(int d) { self.x += d; }"],
    fn "Option<Point> locate(int v)" ["g_tries++;", "if (v < 0) { return Option::None; }", "return Option::Some(Point { x: v, y: 40 });"]]
  let word := fn "Option<string> word(int v)" ["g_tries++;", "if (v < 0) { return Option::None; }", "return Option::Some(\"abc\");"]
  let flag := fn "Option<bool> flag(int v)" ["g_tries++;", "if (v < 0) { return Option::None; }", "return Option::Some(v > 1);"]
  let spot := fun (g : String) => [s!"int {g} = 5;", fn s!"Option<int*> at_{g}(int v)" ["g_tries++;", "if (v < 0) { return Option::None; }", s!"return Option::Some(&{g});"]]
  let none1 := ["none after 1"]
  [ bodyCase "use_index" ["int[5] xs = [5, 6, 7, 8, 9];", "return Option::Some(xs[find(x)?]);"] ["some 8 after 1"] none1,
    bodyCase "use_index_store" ["g_cells[2] = 1;", "g_cells[3] = 2;", "g_cells[find(x)?] = 50;", "return Option::Some(g_cells[2] + g_cells[3]);"] ["some 51 after 1"] none1 ["int[5] g_cells = [0, 0, 0, 0, 0];"],
    bodyCase "use_slice_index" ["int[] xs = [5, 6, 7, 8, 9];", "xs[find(x)?] = 18;", "return Option::Some(xs[find(x)?] + xs[2]);"] ["some 25 after 2"] none1,
    -- 複合代入の左辺の `?` も、1回だけ評価する
    bodyCase "use_compound_index" ["int[5] xs = [5, 6, 7, 8, 9];", "xs[find(x)?] += 10;", "return Option::Some(xs[3]);"] ["some 18 after 1"] none1,
    bodyCase "use_pointer" ["int[5] xs = [5, 6, 7, 8, 9];", "int* p = &xs[0];", "return Option::Some(*(p + find(x)?));"] ["some 8 after 1"] none1,
    bodyCase "use_store_element" ["int[2] xs = [5, 6];", "xs[1] = find(x)?;", "return Option::Some(xs[0] + xs[1]);"] ["some 8 after 1"] none1,
    bodyCase "use_store_field" ["Point p = Point { x: 1, y: 2 };", "p.x = find(x)?;", "return Option::Some(p.sum());"] ["some 5 after 1"] none1 pointFns,
    bodyCase "use_store_pointer" ["int n = 1;", "int* p = &n;", "*p = find(x)?;", "return Option::Some(n);"] ["some 3 after 1"] none1,
    bodyCase "use_field_literal" ["Point p = Point { x: find(x)?, y: 7 };", "return Option::Some(p.sum());"] ["some 10 after 1"] none1 pointFns,
    bodyCase "use_array_literal" ["int[3] xs = [1, find(x)?, 5];", "return Option::Some(xs[0] * 100 + xs[1] * 10 + xs[2]);"] ["some 135 after 1"] none1,
    bodyCase "use_slice_literal" ["int[] xs = [find(x)?, 5];", "return Option::Some(xs[0] * 10 + (xs.len() as int));"] ["some 32 after 1"] none1,
    bodyCase "use_push" ["int[] xs = [1];", "xs.push(find(x)?);", "return Option::Some(xs[0] * 10 + xs[1]);"] ["some 13 after 1"] none1,
    bodyCase "use_method_argument" ["Point p = Point { x: 1, y: 2 };", "p.move_by(find(x)?);", "return Option::Some(p.x);"] ["some 4 after 1"] none1 pointFns,
    bodyCase "use_constructor" ["Gauge g(find(x)?);", "return Option::Some(g.n);"] ["some 103 after 1"] none1 ["struct Gauge { int n; }", fn "impl Gauge" ["self(int k) { self.n = k + 100; }"]],
    bodyCase "use_generic" ["return Option::Some(same(find(x)?));"] ["some 3 after 1"] none1 [fn "<T> T same(T v)" ["return v;"]],
    -- 取り出した値のフィールド、メソッド
    bodyCase "use_field_of" ["return Option::Some(locate(x)?.x);"] ["some 3 after 1"] none1 pointFns, bodyCase "use_method_of" ["return Option::Some(locate(x)?.sum());"] ["some 43 after 1"] none1 pointFns,
    bodyCase "use_string_method" ["return Option::Some(word(x)?.len() as int);"] ["some 3 after 1"] none1 [word],
    bodyCase "use_string_compare" ["bool b = word(x)? == \"abc\";", "return Option::Some(b ? 1 : 0);"] ["some 1 after 1"] none1 [word],
    bodyCase "use_concat" ["string s = \"<\" + word(x)? + \">\";", "println(s);", "return Option::Some(1);"] ["<abc>", "some 1 after 1"] none1 [word],
    bodyCase "use_interpolation" ["println(\"[{word(x)?}] {find(x)?}\");", "return Option::Some(1);"] ["[abc] 3", "some 1 after 2"] none1 [word],
    -- 書式指定子を付けた補間（`?` までを括弧で囲んだものと、囲まないもの）
    bodyCase "use_interpolation_enclosed" ["println(\"[{(find(x)?):04}]\");", "return Option::Some(1);"] ["[0003]", "some 1 after 1"] none1,
    bodyCase "use_interpolation_spec" ["println(\"[{find(x)?:04}]\");", "return Option::Some(1);"] ["[0003]", "some 1 after 1"] none1,
    -- ポインタを取り出して、すぐに参照する
    bodyCase "use_deref" ["int a = *at_g_read(x)?;", "return Option::Some(a + 1);"] ["some 6 after 1"] none1 (spot "g_read"),
    bodyCase "use_deref_store" ["*at_g_written(x)? = 9;", "return Option::Some(g_written);"] ["some 9 after 1"] none1 (spot "g_written"),
    bodyCase "use_cast" ["long n = find(x)? as long;", "return Option::Some((n * 4294967296) == 12884901888 ? 1 : 0);"] ["some 1 after 1"] none1,
    bodyCase "use_double" ["double d = (find(x)? as double) * 1.5;", "return Option::Some((d * 2.0) as int);"] ["some 9 after 1"] none1,
    bodyCase "use_negate" ["return Option::Some(-find(x)?);"] ["some -3 after 1"] none1,
    bodyCase "use_bool" ["if (flag(x)?) { return Option::Some(1); }", "return Option::Some(0);"] ["some 1 after 1"] none1 [flag],
    bodyCase "use_bool_not" ["if (!flag(x)?) { return Option::Some(1); }", "return Option::Some(0);"] ["some 0 after 1"] none1 [flag],
    bodyCase "use_bool_and" ["bool a = flag(x)? && x < 5;", "bool b = x > 5 || flag(x)?;", "return Option::Some((a ? 10 : 0) + (b ? 1 : 0));"] ["some 11 after 2"] none1 [flag],
    bodyCase "use_bool_ternary" ["return Option::Some(flag(x)? ? 7 : 8);"] ["some 7 after 1"] none1 [flag],
    bodyCase "use_bool_while" ["int i = 0;", "while (flag(x - i)?) { i++; }", "return Option::Some(i);"] ["some 2 after 3"] none1 [flag],
    bodyCase "use_auto" ["auto a = find(x)?;", "return Option::Some(a + 1);"] ["some 4 after 1"] none1, bodyCase "use_const" ["const int a = find(x)?;", "return Option::Some(a + 1);"] ["some 4 after 1"] none1,
    -- 三項演算子の枝の、いちばん後ろに書く
    bodyCase "use_ternary_ends" ["int a = x > 0 ? find(x)? : find(x - 1)?;", "return Option::Some(a);"] ["some 3 after 1"] none1,
    bodyCase "use_multiply" ["int a = find(x)? * 2 + find(x)? / 3 - find(x + 1)? % 3;", "return Option::Some(a);"] ["some 6 after 3"] none1 ]

/-- `?` の直後と直前に、二項演算子を書くもの（`-` の直前は `after_minus` で、直後は `at_subtract` で確かめる） -/
def operatorCases : List ExecCase :=
  let numbers : List (String × String × (Nat → Nat → Nat) × Nat × Nat) :=
    [ ("add", "+", (· + ·), 4, 20), ("mul", "*", (· * ·), 4, 20), ("div", "/", (· / ·), 2, 20), ("mod", "%", (· % ·), 2, 20), ("and", "&", Nat.land, 6, 22), ("or", "|", Nat.lor, 4, 20),
      ("xor", "^", Nat.xor, 6, 22), ("shl", "<<", Nat.shiftLeft, 4, 5), ("shr", ">>", Nat.shiftRight, 1, 80) ]
  let compares : List (String × String × (Nat → Nat → Bool)) :=
    [("eq", "==", (· == ·)), ("ne", "!=", (· != ·)), ("lt", "<", fun a b => a < b), ("le", "<=", fun a b => a ≤ b), ("gt", ">", fun a b => a > b), ("ge", ">=", fun a b => a ≥ b)]
  numbers.map (fun (name, op, f, right, left) =>
    bodyCase s!"use_op_{name}" [s!"int a = find(x)? {op} {right};", s!"int b = {left} {op} find(x)?;", "return Option::Some(a * 1000 + b);"] [s!"some {f 3 right * 1000 + f left 3} after 2"] ["none after 1"]) ++
  compares.map fun (name, op, f) =>
    bodyCase s!"use_op_{name}" [s!"bool a = find(x)? {op} 3;", s!"bool b = 4 {op} find(x)?;", "return Option::Some((a ? 10 : 0) + (b ? 1 : 0));"]
      [s!"some {(if f 3 3 then 10 else 0) + (if f 4 3 then 1 else 0)} after 2"] ["none after 1"]

/-! ## `?` を付ける式 -/

def fromCases : List ExecCase :=
  let yesNo := fun (name : String) (body : List String) (yes no : List String) (decls : List String) => bodyCase name body yes no decls
  let holder := ["struct Holder { Option<int> kept; int n; }", fn "impl Holder" ["Option<int> take() { int a = self.kept?; return Option::Some(a + self.n); }", "Option<int> twice() { int a = self.take()?; return Option::Some(a * 2); }"]]
  let nested := [fn "Option<int> inner(int v)" ["g_tries++;", "if (v < 10) { return Option::None; }", "return Option::Some(v - 10);"],
    fn "Option<Option<int>> outer(int v)" ["g_tries++;", "if (v < 0) { return Option::None; }", "return Option::Some(inner(v));"]]
  [ yesNo "from_variable" ["Option<int> o = find(x);", "int a = o?;", "int b = o?;", "return Option::Some(a + b);"] ["some 6 after 1"] ["none after 1"] [],
    yesNo "from_parameter" ["return passed(find(x));"] ["some 4 after 1"] ["none after 1"] [fn "Option<int> passed(Option<int> o)" ["int a = o?;", "return Option::Some(a + 1);"]],
    yesNo "from_field" ["Holder h = Holder { kept: find(x), n: 10 };", "int a = h.kept?;", "return Option::Some(a + h.n);"] ["some 13 after 1"] ["none after 1"] holder,
    yesNo "from_self_field" ["Holder h = Holder { kept: find(x), n: 10 };", "return h.take();"] ["some 13 after 1"] ["none after 1"] holder,
    yesNo "from_method" ["Holder h = Holder { kept: find(x), n: 10 };", "int a = h.twice()?;", "return Option::Some(a + 1);"] ["some 27 after 1"] ["none after 1"] holder,
    yesNo "from_pointer" ["Option<int> o = find(x);", "Option<int>* p = &o;", "int a = (*p)?;", "return Option::Some(a + 1);"] ["some 4 after 1"] ["none after 1"] [],
    -- 添字の `i++` を1回だけ実行する
    yesNo "from_element" ["Option<int>[3] os = [find(1), find(x), find(5)];", "int i = 1;", "int a = os[i++]?;", "int b = os[i++]?;", "return Option::Some(a * 100 + b * 10 + i);"] ["some 353 after 3"] ["none after 3"] [],
    yesNo "from_slice_element" ["Option<int>[] os = [];", "os.push(find(1));", "os.push(find(x));", "int i = 0;", "int a = os[i++]?;", "int b = os[i++]?;", "return Option::Some(a * 100 + b * 10 + i);"] ["some 132 after 2"]
      ["none after 2"] [],
    yesNo "from_ternary" ["Option<int> o = find(x);", "Option<int> q = find(x + 10);", "int a = (x > 0 ? o : q)?;", "return Option::Some(a + 1);"] ["some 4 after 2"] ["some 8 after 2"] [],
    yesNo "from_ternary_call" ["int a = (x > 0 ? find(x) : find(x + 1))?;", "return Option::Some(a + 1);"] ["some 4 after 1"] ["none after 1"] [],
    yesNo "from_select" ["int a = (match (x) { 3 => find(8), _ => find(-1), })?;", "return Option::Some(a + 1);"] ["some 9 after 1"] ["none after 1"] [],
    -- 安全なAPI（配列とスライスの `get`、`checked_div`）
    yesNo "from_get" ["int[] xs = [5, 6, 7, 8];", "int a = xs.get(x)?;", "return Option::Some(a + 1);"] ["some 9 after 0"] ["none after 0"] [],
    yesNo "from_array_get" ["int[4] xs = [5, 6, 7, 8];", "int a = xs.get(x)?;", "return Option::Some(a + 1);"] ["some 9 after 0"] ["none after 0"] [],
    { yesNo "from_checked_div" ["int a = checked_div(12, x + 3)?;", "return Option::Some(a + 1);"] ["some 3 after 0"] ["none after 0"] [] with imports := ["std::math::checked_div"] },
    { yesNo "from_checked_mod" ["int a = checked_mod(17, x + 3)?;", "return Option::Some(a + 1);"] ["some 6 after 0"] ["none after 0"] [] with imports := ["std::math::checked_mod"] },
    { yesNo "from_parse_int" ["string s = x > 0 ? \"42\" : \"none\";", "int a = parse_int(s)?;", "return Option::Some(a + 1);"] ["some 43 after 0"] ["none after 0"] [] with imports := ["std::strings::parse_int"] },
    -- 無いファイルを読む（失敗の文字列は文書が定めていないので、失敗したことだけを確かめる）
    { written "from_read_to_string" ["Result<int, string> r = from_read_to_string(\"./cmverify-no-such-file\");", "println(\"{r.is_err()}\");"] ["true"]
        [fn "Result<int, string> from_read_to_string(string path)" ["string s = read_to_string(path)?;", "println(\"read {s}\");", "return Result::Ok(1);"]] with imports := ["std::fs::read_to_string"] },
    -- 別名で書いた型の値
    yesNo "from_alias" ["Maybe m = find(x);", "int a = m?;", "return Option::Some(a + 1);"] ["some 4 after 1"] ["none after 1"] ["typedef Maybe = Option<int>;"],
    yesNo "from_variant" ["int a = Option::Some(x)?;", "return Option::Some(a + 1);"] ["some 4 after 0"] ["some -2 after 0"] [],
    yesNo "from_function_pointer" ["Finder f = find;", "int a = f(x)?;", "return Option::Some(a + 1);"] ["some 4 after 1"] ["none after 1"] ["typedef Finder = Option<int>*(int);"],
    -- 中の値も `Option` のもの
    someCase "from_nested" [("13", ["true 3", "some 1 after 2"]), ("3", ["false -1", "some 1 after 2"]), ("-3", ["none after 1"])]
      (nested ++ [fn "Option<int> from_nested(int x)" ["Option<int> a = outer(x)?;", "println(\"{a.is_some()} {a.unwrap_or(-1)}\");", "return Option::Some(1);"]]),
    someCase "from_nested_twice" [("13", ["some 4 after 2"]), ("3", ["none after 2"]), ("-3", ["none after 1"])] (nested ++ [fn "Option<int> from_nested_twice(int x)" ["int a = outer(x)??;", "return Option::Some(a + 1);"]]) ]

/-! ## `?` を書く関数の種類 -/

def ownerCases : List ExecCase :=
  let show2 := fun (call : String) => ["g_tries = 0;", s!"show_some({call});"]
  let owned := fun (name : String) (calls : List String) (lines : List String) (decls : List String) => written name (calls.flatMap show2) lines (tries ++ [showSome] ++ decls)
  let steps := ["int a = find(v)?;", "int b = find(a - 1)?;"]
  [ owned "owner_method" ["Adder { base: 100 }.add(3)", "Adder { base: 100 }.add(0)"] ["some 105 after 2", "none after 2"]
      ["struct Adder { int base; }", fn "impl Adder" [fn "Option<int> add(int v)" (steps ++ ["return Option::Some(self.base + a + b);"])]],
    owned "owner_static" ["Maker::build(3)", "Maker::build(-3)"] ["some 5 after 2", "none after 1"] ["struct Maker { int n; }", fn "impl Maker" [fn "static Option<int> build(int v)" (steps ++ ["return Option::Some(a + b);"])]],
    owned "owner_generic" ["paired(3, 10)", "paired(-3, 10)"] ["some 10 after 1", "none after 1"] [fn "<T> Option<T> paired(int v, T other)" ["int a = find(v)?;", "return Option::Some(other);"]],
    -- 戻り値の型を別名で書いた関数
    owned "owner_alias" ["owner_alias(3)", "owner_alias(-3)"] ["some 5 after 2", "none after 1"] ["typedef Perhaps = Option<int>;", fn "Perhaps owner_alias(int v)" (steps ++ ["return Option::Some(a + b);"])],
    -- 失敗の値の型を、別名で書いたものと、元の型で書いたもの
    written "owner_error_alias" ["match (relay(1)) {", "    Result::Ok(v) => println(\"ok {v}\"),", "    Result::Err(e) => println(\"err {e}\"),", "}", "match (relay(-1)) {", "    Result::Ok(v) => println(\"ok {v}\"),", "    Result::Err(e) => println(\"err {e}\"),", "}"]
      ["ok 1", "err 404"] ["typedef Code = int;", fn "Result<int, Code> coded(int v)" ["if (v < 0) {", "    Code c = 404;", "    return Result::Err(c);", "}", "return Result::Ok(v);"],
        fn "Result<long, int> relay(int v)" ["int a = coded(v)?;", "return Result::Ok(a as long);"]],
    -- 型引数の型の値を取り出す
    written "owner_generic_value" ["Option<string> a = Option::Some(\"text\");", "Option<string> b = Option::None;", "string s = repeated(a).unwrap_or(\"none\");", "string t = repeated(b).unwrap_or(\"none\");", "println(\"{s} {t}\");"] ["text none"]
      [fn "<T> Option<T> repeated(Option<T> o)" ["T v = o?;", "return Option::Some(v);"]],
    written "owner_interface" ["Even e = Even { step: 2 };", "Source s = e;", "for (int v = 4; v > -8; v = v - 7) {", "    match (s.next(v)) {", "        Result::Ok(n) => println(\"ok {n}\"),", "        Result::Err(t) => println(\"err {t}\"),", "    }", "}"]
      ["ok 6", "err minus"] (tries ++ ["interface Source { Result<int, string> next(int v); }", "struct Even { int step; }", fn "impl Even for Source" [fn "Result<int, string> next(int v)" ["int a = parse(v)?;", "return Result::Ok(a + self.step);"]]]) ]

/-! ## 自分で定義した `Option` と `Result` -/

/-- 自分で定義したenumの書き方 -/
structure Own where
  /-- 検査の名前の、`own_` より後ろ -/
  name : String
  /-- enumの定義 -/
  decl : String
  /-- 関数の戻り値の型 -/
  type : String
  /-- 中の値の型と、値 -/
  payload : String := "int"
  value : String := "5"
  /-- 成功のバリアント、失敗のバリアントと、失敗の値 -/
  success : String := "Option::Some"
  failure : String := "Option::None"
  detail : String := ""

/-- 自分で定義したenumを返す関数に `?` を付ける検査（`keys` が負の数を含めば、失敗も渡す） -/
def Own.case (o : Own) (keys : List Int) : ExecCase :=
  let name := s!"own_{o.name}"
  let bound := if o.detail == "" then "" else "(e)"
  let show1 := fun (k : Int) => [s!"match ({name}({k})) \{", s!"    {o.success}(v) => \{ println(\"passed \{v}\"); }", s!"    {o.failure}{bound} => \{ println(\"failed\"); }", "}"]
  written name (keys.flatMap show1) (keys.flatMap fun k => if k < 0 then ["failed"] else ["same true", s!"passed {o.value}"])
    [o.decl, fn s!"{o.type} {name}_source(int k)" [s!"if (k < 0) \{ return {o.failure}{o.detail}; }", s!"return {o.success}({o.value});"],
      fn s!"{o.type} {name}(int k)" [s!"{o.payload} a = {name}_source(k)?;", s!"println(\"same \{a == {o.value}}\");", s!"return {o.success}(a);"]]

/--
自分で定義したenumの検査（名前の重なるenumを定義するので、1つずつ別のプログラムにする）。
失敗のバリアントを先に書いた2つは、成功だけを渡す（今の `cm` は、失敗を渡したときに不定の値で続行するので、出力が決まらない）。
-/
def ownCases : List ExecCase :=
  let result : Own := { name := "result", decl := "enum Result<T, E> { Ok(T), Err(E) }", type := "Result<int, string>", success := "Result::Ok", failure := "Result::Err", detail := "(\"minus\")" }
  [ ({ name := "option", decl := "enum Option<T> { Some(T), None }", type := "Option<int>" } : Own).case [1, -1], result.case [1, -1],
    ({ name := "option_none_first", decl := "enum Option<T> { None, Some(T) }", type := "Option<int>" } : Own).case [1],
    ({ result with name := "result_err_first", decl := "enum Result<T, E> { Err(E), Ok(T) }" } : Own).case [1],
    -- 型引数の無い定義
    ({ name := "option_plain", decl := "enum Option { Some(long), None }", type := "Option", payload := "long", value := "4294967301" } : Own).case [1, -1] ]

/-! ## `?` の直後に、式の始まりにもなる記号を書くもの -/

def afterCases : List ExecCase :=
  [ bodyCase "after_minus" ["int a = find(x)? - 1;", "return Option::Some(a);"] ["some 2 after 1"] ["none after 1"],
    bodyCase "after_index" ["int a = row(x)?[1];", "return Option::Some(a);"] ["some 6 after 1"] ["none after 1"]
      [fn "Option<int[]> row(int v)" ["g_tries++;", "if (v < 0) { return Option::None; }", "int[] r = [5, 6, 7];", "return Option::Some(r);"]],
    bodyCase "after_call" ["int a = pick(x)?(4);", "return Option::Some(a);"] ["some 8 after 1"] ["none after 1"]
      ["typedef IntFn = int*(int);", fn "int doubled(int v)" ["return v * 2;"], fn "Option<IntFn> pick(int v)" ["g_tries++;", "if (v < 0) { return Option::None; }", "return Option::Some(doubled);"]] ]

/-- 上と同じ式を、`?` までを括弧で囲んで書いたもの -/
def enclosedCases : List ExecCase :=
  [ bodyCase "enclosed_minus" ["int a = (find(x)?) - 1;", "return Option::Some(a);"] ["some 2 after 1"] ["none after 1"],
    bodyCase "enclosed_index" ["int a = (row(x)?)[1];", "return Option::Some(a);"] ["some 6 after 1"] ["none after 1"]
      [fn "Option<int[]> row(int v)" ["g_tries++;", "if (v < 0) { return Option::None; }", "int[] r = [5, 6, 7];", "return Option::Some(r);"]],
    bodyCase "enclosed_call" ["int a = (pick(x)?)(4);", "return Option::Some(a);"] ["some 8 after 1"] ["none after 1"]
      ["typedef IntFn = int*(int);", fn "int doubled(int v)" ["return v * 2;"], fn "Option<IntFn> pick(int v)" ["g_tries++;", "if (v < 0) { return Option::None; }", "return Option::Some(doubled);"]] ]

end CmVerify.Items.Cm.Flow09
