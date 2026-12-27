import CmVerify.Item

/-!
# スキップされていたテストと同じ形のプログラム

スキップの理由には、到達しないコードを前提にした最適化が、不正な命令を作る、と書かれていた。
そこで、最適化が「到達しない」と見なす場所のある、次の形のプログラムを、期待する出力と比べる。

- 再帰: 自分を呼ぶ関数、互いに呼び合う関数、末尾で呼ぶ関数、構造体を返す関数
- 全ての経路の `return`: 分岐、`switch`、`match`、抜けないループ、`panic` で終わる関数
- 明示的に実装した演算子: 途中で値を変えてから返す `==` と `<`

どのプログラムも、仕様で結果が1つに決まる。
-/

namespace CmVerify.Items.Nat.O301

open CmVerify.Gen

/-- 1つの検査（`body` は出力する文、`lines` は期待する行） -/
def form (name : String) (decls body : List String) (lines : List String) (imports : List String := []) : ExecCase :=
  { name := s!"form_{name}", imports, decls, body, expect := lines.map (.exact ·) }

/-- 1つの関数に、いくつかの引数を渡して、結果を1行ずつ出す文 -/
def calls (f : String) (args : List String) : List String := args.map fun a => "println(\"{" ++ f ++ "(" ++ a ++ ")}\");"

/-- 引数と期待値から、呼び出しと期待する行を作る -/
def table (name f : String) (decls : List String) (ns : List Int) (value : Int → Int) : ExecCase :=
  form name decls (calls f (ns.map fun n => if n < 0 then s!"0 - {-n}" else toString n)) (ns.map fun n => toString (value n))

/-! ## 再帰 -/

def factorial : Nat → Nat
  | 0 => 1
  | n + 1 => (n + 1) * factorial n

def fibonacci : Nat → Nat
  | 0 => 0
  | 1 => 1
  | n + 2 => fibonacci (n + 1) + fibonacci n

def recursions : List ExecCase :=
  [table "factorial" "fact" ["long fact(long n) {\n    if (n <= 1) {\n        return 1;\n    }\n    return n * fact(n - 1);\n}"] [0, 1, 5, 20] fun n => factorial n.toNat,
   table "fibonacci" "fib" ["int fib(int n) {\n    if (n <= 1) {\n        return n;\n    }\n    return fib(n - 1) + fib(n - 2);\n}"] [0, 1, 10, 20] fun n => fibonacci n.toNat,
   form "mutual" ["bool is_even(int n) {\n    if (n == 0) {\n        return true;\n    }\n    return is_odd(n - 1);\n}", "bool is_odd(int n) {\n    if (n == 0) {\n        return false;\n    }\n    return is_even(n - 1);\n}"]
     (calls "is_even" ["0", "7", "10"]) ["true", "false", "true"],
   form "tail" ["long sum_to(int n, long total) {\n    if (n == 0) {\n        return total;\n    }\n    return sum_to(n - 1, total + n);\n}"] (calls "sum_to" ["0, 5", "1000, 0"]) ["5", toString ((List.range 1001).foldl (· + ·) 0)],
   form "remainder" ["int common(int a, int b) {\n    if (b == 0) {\n        return a;\n    }\n    return common(b, a % b);\n}"] (calls "common" ["84, 36", "17, 5"]) [toString (Nat.gcd 84 36), toString (Nat.gcd 17 5)],
   table "nested" "ninety" ["int ninety(int n) {\n    if (n > 100) {\n        return n - 10;\n    }\n    return ninety(ninety(n + 11));\n}"] [50, 100, 101, 120] fun n => if n > 100 then n - 10 else 91,
   form "structure" ["struct Trio {\n    long low;\n    long high;\n    long count;\n}", "Trio walk(int n) {\n    if (n == 0) {\n        return Trio{low: 9, high: 0, count: 0};\n    }\n    Trio t = walk(n - 1);\n    if (n < t.low) {\n        t.low = n;\n    }\n    t.high = n;\n    t.count += 1;\n    return t;\n}"]
     ["Trio t = walk(6);", "println(\"{t.low} {t.high} {t.count}\");"] ["1 6 6"]]

/-! ## 全ての経路の `return` -/

def returns : List ExecCase :=
  [table "branches" "sign" ["int sign(int n) {\n    if (n < 0) {\n        return -1;\n    } else if (n == 0) {\n        return 0;\n    } else {\n        return 1;\n    }\n}"] [-7, 0, 9] fun n => n.sign,
   table "inner" "grade" ["int grade(int n) {\n    if (n > 10) {\n        if (n > 20) {\n            return 3;\n        } else {\n            return 2;\n        }\n    } else {\n        return 1;\n    }\n}"] [5, 15, 25] fun n => if n > 20 then 3 else if n > 10 then 2 else 1,
   table "switch" "price" ["int price(int n) {\n    switch (n) {\n        case(1) {\n            return 10;\n        }\n        case(2) {\n            return 25;\n        }\n        else {\n            return 0;\n        }\n    }\n}"] [1, 2, 3] fun n => if n == 1 then 10 else if n == 2 then 25 else 0,
   form "match" ["enum Light {\n    Red,\n    Yellow,\n    Green\n}", "int wait_for(Light l) {\n    match (l) {\n        Light::Red => {\n            return 30;\n        }\n        Light::Yellow => {\n            return 5;\n        }\n        Light::Green => {\n            return 0;\n        }\n    }\n}"]
     (calls "wait_for" ["Light::Red", "Light::Yellow", "Light::Green"]) ["30", "5", "0"],
   table "loop" "grow" ["int grow(int n) {\n    while (true) {\n        if (n > 100) {\n            return n;\n        }\n        n = n * 3;\n    }\n}"] [1, 50, 101] fun n => if n > 100 then n else if n * 3 > 100 then n * 3 else 243,
   form "panic" ["int pick(int n) {\n    if (n == 1) {\n        return 10;\n    }\n    if (n == 2) {\n        return 20;\n    }\n    panic(\"no such number\");\n}"] (calls "pick" ["1", "2"]) ["10", "20"] ["std::debug::panic"]]

/-! ## 明示的に実装した演算子 -/

def vector : String := "struct Vec {\n    float x;\n    float y;\n}"

def operators : List ExecCase :=
  let make (x y : String) : String := s!"Vec\{x: {x} as float, y: {y} as float}"
  [form "equal" [vector, "impl Vec for Eq {\n    operator bool ==(Vec other) {\n        float dx = self.x - other.x;\n        float dy = self.y - other.y;\n        if (dx < 0.0) {\n            dx = -dx;\n        }\n        if (dy < 0.0) {\n            dy = -dy;\n        }\n        return dx < 0.001 && dy < 0.001;\n    }\n}"]
     [s!"Vec a = {make "1.0" "2.0"};", s!"Vec b = {make "1.0" "2.0"};", s!"Vec c = {make "1.5" "2.0"};", s!"Vec d = {make "1.0" "1.5"};", "println(\"{a == b} {a == c} {c == a} {a == d}\");"] ["true false false false"],
   form "less" [vector, "impl Vec for Ord {\n    operator bool <(Vec other) {\n        if (self.x < other.x) {\n            return true;\n        } else if (self.x > other.x) {\n            return false;\n        } else {\n            return self.y < other.y;\n        }\n    }\n}"]
     [s!"Vec a = {make "1.0" "2.0"};", s!"Vec b = {make "1.5" "0.5"};", s!"Vec c = {make "1.0" "3.0"};", "println(\"{a < b} {b < a} {a < c} {c < a} {a < a}\");"] ["true false true false false"]]

def forms : List ExecCase := recursions ++ returns ++ operators

-- `grow` は、100を超えるまで3倍する
#guard [1, 3, 9, 27, 81, 243].getLast? == some 243

end CmVerify.Items.Nat.O301
