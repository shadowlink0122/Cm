import CmVerify.Gen.Flow.Types

/-!
# CM-FLOW-06 のうち、右側と枝に書く、副作用の種類

`&&` と `||` の右側と、三項演算子の枝に、変数を変える式、メソッド、関数ポインタなどを書き、評価するはずのときだけ1回評価されることを確かめる。
-/

namespace CmVerify.Items.Cm.Flow06

open CmVerify.Gen.Flow

/-- 関数 `effect_<name>` を、`calls` の実引数で1回ずつ呼び出す検査 -/
def effect (name : String) (params : String) (body calls lines : List String) (decls : List String := []) : ExecCase :=
  let fn := s!"effect_{name}"
  written fn (calls.map fun c => s!"{fn}({c});") lines (decls ++ [s!"void {fn}({params}) \{\n{"\n".intercalate (body.map ("    " ++ ·))}\n}"])

def askInt : String := "int num(int k, int v) {\n    println(\"num {k}\");\n    return v;\n}"

def effectCases : List ExecCase :=
  [ -- 変数を変える式
    effect "step" "int x"
      ["int i = 0;", "bool a = x > 0 && i++ > 0;", "println(\"{a} {i}\");", "bool b = x > 0 || ++i > 5;", "println(\"{b} {i}\");", "bool c = x > 0 && --i == 0;", "println(\"{c} {i}\");",
        "bool d = x > 0 || i-- == 1;", "println(\"{d} {i}\");", "int e = x > 0 ? i++ : i--;", "println(\"{e} {i}\");", "int f = x > 0 ? (i += 5) : (i -= 5);", "println(\"{f} {i}\");"]
      ["1", "0"] ["false 1", "true 1", "true 0", "true 0", "0 1", "6 6", "false 0", "false 1", "false 1", "true 0", "0 -1", "-6 -6"],
    -- 先の条件で、右側の失敗する計算を避ける書き方
    effect "guard" "int a, int b"
      ["int[] xs = [4, 5, 6];", "bool c = b != 0 && a / b > 1;", "bool d = b == 0 || a % b == 0;", "bool e = a >= 0 && a < 3 && xs[a] > 4;", "int f = b == 0 ? -1 : a / b;",
        "println(\"{c} {d} {e} {f}\");"] ["1, 0", "6, 2", "2, 3", "-1, 1", "0, 0"]
      ["false true true -1", "true true false 3", "false false true 0", "false true false -1", "false true false -1"],
    effect "guard_loop" "int n"
      ["int[4] a = [10, 7, 9, 3];", "int[4] b = [5, 0, 2, 0];", "int hits = 0;", "int sum = 0;", "for (int i = 0; i < n; i++) {", "    int k = i % 4;",
        "    if (b[k] != 0 && a[k] % b[k] == 0) { hits++; }", "    sum += b[k] == 0 ? 1 : a[k] / b[k];", "}", "println(\"{hits} {sum}\");"] ["4", "1000"] ["1 8", "250 2000"],
    effect "pointer_guard" "int x" ["int v = 7;", "int* p = &v;", "bool a = x > 0 && *p > 5;", "bool b = x > 0 || set(p, 9) == 9;", "println(\"{a} {b} {v}\");"] ["1", "0"] ["true true 7", "false true 9"]
      ["int set(int* p, int v) {\n    *p = v;\n    return v;\n}"],
    -- 呼び出しの種類
    effect "global" "int x" ["g_count = 0;", "bool a = x > 0 && more(1) > 0;", "bool b = x > 0 || more(10) > 0;", "int c = x > 0 ? more(100) : more(1000);", "println(\"{a} {b} {c} {g_count}\");"]
      ["1", "0"] ["true true 101 101", "false true 1010 1010"] ["int g_count = 0;", "int more(int d) {\n    g_count += d;\n    return g_count;\n}"],
    effect "method" "int x"
      ["Meter m = Meter { n: 0 };", "bool a = x > 0 && m.next(5);", "bool b = x > 0 || m.next(1);", "println(\"{a} {b} {m.n}\");", "while (m.n < 4 && m.next(9)) { println(\"loop {m.n}\"); }"]
      ["1", "0"] ["true true 1", "loop 2", "loop 3", "loop 4", "false false 1", "loop 2", "loop 3", "loop 4"]
      ["struct Meter { int n; }", "impl Meter {\n    bool next(int limit) {\n        self.n++;\n        return self.n < limit;\n    }\n}"],
    effect "function_pointer" "int x" ["int*(int, int) f = num;", "bool a = x > 0 && f(1, 5) == 5;", "int b = x > 0 ? f(2, 6) : f(3, 7);", "println(\"{a} {b}\");"] ["1", "0"]
      ["num 1", "num 2", "true 6", "num 3", "false 7"] [askInt],
    effect "lambda" "int x" ["int*(int) sq = (int v) => v * v;", "bool a = x > 0 && sq(3) == 9;", "int b = x > 0 ? sq(4) : sq(5);", "println(\"{a} {b}\");"] ["1", "0"] ["true 16", "false 25"],
    effect "interface" "int x" ["Yes y = Yes { base: 2 };", "Asker* p = &y;", "bool a = x > 0 && p->query(2);", "bool b = x > 0 || p->query(3);", "println(\"{a} {b}\");"] ["1", "0"]
      ["query 2", "true true", "query 3", "false false"]
      ["interface Asker { bool query(int k); }", "struct Yes { int base; }", "impl Yes for Asker {\n    bool query(int k) {\n        println(\"query {k}\");\n        return self.base == k;\n    }\n}"],
    effect "void" "int x" ["x > 0 ? hello(1) : hello(2);", "println(\"end\");"] ["1", "0"] ["hello 1", "end", "hello 2", "end"] ["void hello(int k) {\n    println(\"hello {k}\");\n}"],
    effect "slice" "int x" ["int[] xs = [1, 2, 3];", "bool a = x > 0 && take(&xs) == 3;", "int b = x > 0 ? take(&xs) : 50;", "println(\"{a} {b} {xs.len()}\");"] ["1", "0"] ["true 2 1", "false 50 3"]
      ["int take(int[]* xs) {\n    return (*xs).pop();\n}"],
    -- 右側の呼び出しの実引数にも呼び出しがある
    effect "nested" "int x" ["bool a = x > 0 && num(1, num(2, 5)) == 5;", "int b = x > 0 ? num(3, num(4, 6)) : num(5, num(6, 7));", "println(\"{a} {b}\");"] ["1", "0"]
      ["num 2", "num 1", "num 4", "num 3", "true 6", "num 6", "num 5", "false 7"] [askInt],
    -- 左側と条件が、コンパイルのときに決まる
    effect "constant" "int x"
      ["bool a = false && num(1, x) > 0;", "bool b = true || num(2, x) > 0;", "bool c = true && num(3, x) > 0;", "bool d = false || num(4, x) > 0;", "int e = true ? num(5, x) : num(6, x);",
        "int f = false ? num(7, x) : num(8, x);", "bool g = 1 > 2 && num(9, x) > 0;", "println(\"{a} {b} {c} {d} {e} {f} {g}\");"] ["1", "0"]
      ["num 3", "num 4", "num 5", "num 8", "false true true true 1 1 false", "num 3", "num 4", "num 5", "num 8", "false true false false 0 0 false"] [askInt],
    -- 右側の値がコンパイルのときに決まっていても、左側は評価する
    effect "constant_right" "int x" ["bool a = num(1, x) > 0 && false;", "bool b = num(2, x) > 0 || true;", "int c = num(3, x) > 0 ? 7 : 7;", "println(\"{a} {b} {c}\");"] ["1", "0"]
      ["num 1", "num 2", "num 3", "false true 7", "num 1", "num 2", "num 3", "false true 7"] [askInt],
    -- 一時的に作る文字列
    effect "text" "int x"
      ["string s = \"ab\";", "bool a = x > 0 && (s + \"c\") == \"abc\";", "bool b = x > 0 || (s + \"d\").len() == 3;", "string t = x > 0 ? s + \"x\" : s + \"yy\" + \"z\";",
        "ulong n = x > 0 ? (s + \"1\").len() : (s + \"22\").len();", "println(\"{a} {b} {t} {n}\");"] ["1", "0"] ["true true abx 3", "false true abyyz 4"],
    effect "text_loop" "int n"
      ["string s = \"\";", "int hits = 0;", "for (int i = 0; i < n; i++) {", "    if (i % 3 == 0 && (s + \"q\").len() > 5) { hits++; }", "    s = i % 10 == 9 ? \"\" : s + (i % 2 == 0 ? \"a\" : \"bb\");", "}",
        "println(\"{hits} [{s}]\");"] ["10", "1003"]
      -- 10回ごとに、長さは 0, 1, 3, 4, 6, 7, 9, 10, 12, 13 と増えるので、`i % 10` が 4 以上（長さが 5 以上）で、`i` が3の倍数の回を数える
      [s!"{((List.range 10).filter fun i => i % 3 == 0 && i % 10 ≥ 4).length} []", s!"{((List.range 1003).filter fun i => i % 3 == 0 && i % 10 ≥ 4).length} [abba]"],
    -- 回数の多いループの中で、右側を評価した回数を数える
    effect "long_loop" "int n"
      ["g_count = 0;", "int hits = 0;", "int sum = 0;", "for (int i = 0; i < n; i++) {", "    if (i % 3 == 0 && more(1) % 2 == 0) { hits++; }", "    if (i % 5 != 0 || more(1) % 7 == 0) { hits++; }",
        "    sum += i % 4 == 0 ? more(1) % 10 : 1;", "}", "println(\"{hits} {sum} {g_count}\");"] ["10", "100000"]
      (let count := fun (n : Nat) =>
        let step := fun (s : Nat × Nat × Nat) (i : Nat) =>
          let (hits, sum, g) := s
          let (hits, g) := if i % 3 == 0 then (if (g + 1) % 2 == 0 then hits + 1 else hits, g + 1) else (hits, g)
          let (hits, g) := if i % 5 != 0 then (hits + 1, g) else (if (g + 1) % 7 == 0 then hits + 1 else hits, g + 1)
          if i % 4 == 0 then (hits, sum + (g + 1) % 10, g + 1) else (hits, sum + 1, g)
        let (hits, sum, g) := (List.range n).foldl step (0, 0, 0)
        s!"{hits} {sum} {g}"
      [count 10, count 100000]) ["int g_count = 0;", "int more(int d) {\n    g_count += d;\n    return g_count;\n}"] ]

/-! ## `Option` と `Result` のメソッド -/

/-- 呼び出した回数を数えて、`k` が正なら値を、そうでなければ失敗を返す関数 -/
def finders : List String :=
  ["int calls = 0;",
    "Option<int> find(int k) {\n    calls++;\n    if (k > 0) { return Option::Some(k * 10); }\n    return Option::None;\n}",
    "Result<int, string> check(int k) {\n    calls++;\n    if (k > 0) { return Result::Ok(k * 10); }\n    return Result::Err(\"bad\");\n}"]

/-- `&&` と `||` の右側と、三項演算子の枝で、関数が返した値のメソッドを呼び出すもの -/
def optionCases : List ExecCase :=
  let mk := fun (name expr : String) (type : String) (lines : List String) =>
    effect s!"option_{name}" "int x" ["calls = 0;", s!"{type} r = {expr};", "println(\"{r} {calls}\");"] ["1", "0"] lines finders
  [ mk "and" "x > 0 && find(4).is_some()" "bool" ["true 1", "false 0"], mk "or" "x > 0 || find(4).is_some()" "bool" ["true 0", "true 1"],
    mk "ternary" "x > 0 ? find(4).unwrap_or(-1) : -2" "int" ["40 1", "-2 0"], mk "result_and" "x > 0 && check(4).is_ok()" "bool" ["true 1", "false 0"],
    mk "result_ternary" "x > 0 ? 5 : check(0).unwrap_or(-7)" "int" ["5 0", "-7 1"],
    -- 左側と条件に書いた呼び出しは、いつも評価する
    mk "left" "find(x).is_some() && x < 5" "bool" ["true 1", "false 1"], mk "condition" "find(x).is_none() ? 3 : 4" "int" ["4 1", "3 1"],
    -- 変数へ受けたものは、右側に書いても正しい（上の対照）
    effect "option_saved" "int x" ["calls = 0;", "Option<int> o = find(x);", "bool a = calls == 1 && o.is_some();", "int b = x > 0 ? o.unwrap_or(-1) : o.unwrap_or(-3);", "println(\"{a} {b} {calls}\");"]
      ["1", "0"] ["true 10 1", "false -3 1"] finders ]

end CmVerify.Items.Cm.Flow06
