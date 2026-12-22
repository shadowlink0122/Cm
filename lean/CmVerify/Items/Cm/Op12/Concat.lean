import CmVerify.Items.Cm.Op12.Shapes

/-!
# CM-OP-12 の、実行時の値の連結

`+` による連結を、仮引数の値で計算する関数で確かめる。
関数は、値の配列をループで回して、仮引数の値の全ての組で呼ぶ。

- 式を1つだけ返す関数（`concatShapes`）
  - 仮引数どうしの連結、リテラルとの連結、空の文字列との連結、同じ仮引数を2回以上使う連結
  - 3つ以上の連結と、括弧で結び付き方を変えた形
  - 関数の戻り値と、連結の結果を、被演算子や実引数にした形
- 被演算子が5個から9個の式（`chainShapes`）
- 文を幾つか持つ関数（`formFns`）
  - 連結の結果を、ローカル変数、仮引数、構造体のフィールド、配列の要素、グローバル変数へ入れる形
  - フィールド、要素、ポインタの指す先、グローバル変数、`const` を被演算子にした形
  - ループと再帰でくり返す連結
- 長い文字列（`longFns`。128バイトから12288バイト。長さと、全てのバイトから計算した検査値で確かめる）

連結は、結び付き方を変えても同じ値になるので、括弧つきの形と括弧の無い形は、どちらも「被演算子を書いた順に続けた文字列」を期待値にする。
-/

namespace CmVerify.Items.Cm.Op12

open CmVerify.Gen
open CmVerify.Spec

/-- 連結の式を1つだけ返す関数の形 -/
structure Shape where
  /-- 関数の名前（組み合わせの名前になる） -/
  name : String
  /-- 仮引数の名前 -/
  params : List String
  /-- 返す式 -/
  body : Expr
  deriving Inhabited

/-- 形から作る関数 -/
def Shape.fn (s : Shape) : Fn := exprFn s.name s.params s.body

/-- 仮引数の値の全ての組で確かめる形 -/
def concatShapes : List Shape :=
  let a := Expr.var "a"
  let b := Expr.var "b"
  let c := Expr.var "c"
  let d := Expr.var "d"
  let s := Expr.str
  let p := Expr.paren
  [ -- 仮引数とリテラル
    ⟨"lead_lit", ["a"], s "<" + a⟩,
    ⟨"trail_lit", ["a"], a + s ">"⟩,
    ⟨"wrap_lit", ["a"], s "<" + a + s ">"⟩,
    ⟨"wrap_right", ["a"], s "<" + p (a + s ">")⟩,
    -- 空の文字列（左、右、両方）
    ⟨"empty_left", ["a"], s "" + a⟩,
    ⟨"empty_right", ["a"], a + s ""⟩,
    ⟨"empty_both", ["a"], s "" + a + s ""⟩,
    -- 同じ仮引数を2回以上使う
    ⟨"twice", ["a"], a + a⟩,
    ⟨"thrice", ["a"], a + a + a⟩,
    -- 非ASCIIの文字、波括弧、エスケープで書いた文字のリテラル（埋め込みのNULを含むリテラルは、専用の検査で確かめる）
    ⟨"wrap_wide", ["a"], s "é" + a + s "😀"⟩,
    ⟨"wrap_brace", ["a"], s "{" + a + s "}"⟩,
    ⟨"wrap_escape", ["a"], s "\t\\" + a + s "\"\n"⟩,
    -- 関数の戻り値
    ⟨"same_twice", ["a"], .same a + .same a⟩,
    -- 仮引数2つ
    ⟨"cat2", ["a", "b"], a + b⟩,
    ⟨"cat2_swap", ["a", "b"], b + a⟩,
    ⟨"cat2_paren", ["a", "b"], p (a + b)⟩,
    ⟨"cat2_call", ["a", "b"], .same a + .same b⟩,
    ⟨"cat2_call_arg", ["a", "b"], .same (a + b)⟩,
    ⟨"cat2_join", ["a", "b"], a + s ", " + b⟩,
    ⟨"cat2_abab", ["a", "b"], a + b + a + b⟩,
    ⟨"cat2_nest", ["a", "b"], p (a + b) + p (b + a)⟩,
    -- 仮引数3つ
    ⟨"cat3", ["a", "b", "c"], a + b + c⟩,
    ⟨"cat3_left", ["a", "b", "c"], p (a + b) + c⟩,
    ⟨"cat3_right", ["a", "b", "c"], a + p (b + c)⟩,
    ⟨"cat3_rev", ["a", "b", "c"], c + b + a⟩,
    ⟨"cat3_join", ["a", "b", "c"], a + s "-" + b + s "-" + c⟩,
    -- 仮引数4つ
    ⟨"cat4", ["a", "b", "c", "d"], a + b + c + d⟩,
    ⟨"cat4_pairs", ["a", "b", "c", "d"], p (a + b) + p (c + d)⟩,
    ⟨"cat4_mid", ["a", "b", "c", "d"], a + p (b + c) + d⟩,
    ⟨"cat4_right", ["a", "b", "c", "d"], a + p (b + p (c + d))⟩ ]

/-- 被演算子が5個から9個の形（`p0 + p1 + ... `）と、仮引数の間にリテラルを挟んだ形 -/
def chainShapes : List Shape :=
  let chain := fun (n : Nat) =>
    let names := (List.range n).map fun j => s!"p{j}"
    (⟨s!"chain{n}", names, (names.drop 1).foldl (fun acc x => acc + Expr.var x) (Expr.var (names.headD "p0"))⟩ : Shape)
  let sep := (⟨"chain_sep", ["p0", "p1", "p2", "p3"],
    Expr.var "p0" + .str "," + .var "p1" + .str "," + .var "p2" + .str "," + .var "p3" + .str ";"⟩ : Shape)
  [chain 5, chain 6, chain 7, chain 8, chain 9, sep]

-- 式は、文法が読み取る形と同じ木で、使う変数は全て仮引数である
#guard (concatShapes ++ chainShapes).all fun s => s.body.wellFormed && s.body.vars.all s.params.contains
-- 全ての仮引数を使う
#guard (concatShapes ++ chainShapes).all fun s => s.params.all s.body.vars.contains
-- 関数の形
#guard ((concatShapes.find? (·.name == "wrap_right")).map (·.fn.source)) == some "string wrap_right(string a) { return \"<\" + (a + \">\"); }"
#guard ((concatShapes.find? (·.name == "cat4_right")).map (·.fn.source)) == some "string cat4_right(string a, string b, string c, string d) { return a + (b + (c + d)); }"
#guard ((concatShapes.find? (·.name == "wrap_brace")).map (·.fn.source)) == some "string wrap_brace(string a) { return \"\\{\" + a + \"\\}\"; }"
-- 式に書くリテラルは、埋め込みのNULを含まない
#guard (concatShapes ++ chainShapes).all fun s => !hasNul (s.body.val (s.params.map fun p => (p, "")))
#guard ((chainShapes.find? (·.name == "chain5")).map (·.fn.source)) ==
  some "string chain5(string p0, string p1, string p2, string p3, string p4) { return p0 + p1 + p2 + p3 + p4; }"
#guard ((chainShapes.find? (·.name == "chain_sep")).map (·.fn.source)) ==
  some "string chain_sep(string p0, string p1, string p2, string p3) { return p0 + \",\" + p1 + \",\" + p2 + \",\" + p3 + \";\"; }"
-- 括弧で結び付き方を変えても、値は同じになる
#guard (["cat3", "cat3_left", "cat3_right"].filterMap fun n => (concatShapes.find? (·.name == n)).map fun s =>
  s.fn.eval [.s "x", .s "y", .s "z"]) == [.s "xyz", .s "xyz", .s "xyz"]
#guard ((concatShapes.find? (·.name == "cat3_rev")).map fun s => s.fn.eval [.s "x", .s "y", .s "z"]) == some (.s "zyx")

/-- 仮引数の数に合う値の集まり（そのまま出力できる値の集まりと、バイトだけで比べる値の集まり） -/
def poolsFor (level : Level) (seed : Nat) (arity : Nat) : List Pool :=
  if arity ≤ 2 then
    [{ strs := widen level seed 11 plainAlphabet plainPool }, { strs := widen level seed 12 rawAlphabet rawPool }]
  else if arity == 3 then [{ strs := plainFew }, { strs := rawFew }]
  else [{ strs := plainTiny }, { strs := rawTiny }]

/-- 式を1つだけ返す関数の検査 -/
def shapeCases (level : Level) (seed : Nat) : List ExecCase :=
  concatShapes.map (fun s => loopCase s.fn (poolsFor level seed s.params.length)) ++
  chainShapes.map (fun s => rotCase s.fn rotPool)

/-- 構造体 -/
def pairDecl : String := "struct Pair { string first; string second; }"

/-- `unit` を `n` 回続けた文字列を作る関数（長い文字列を作るのに使う） -/
def repeatDecl : String :=
  "string repeat_text(string unit, int n) { string acc = \"\"; for (int i = 0; i < n; i++) { acc = acc + unit; } return acc; }"

/-- 引数の並びの `i` 番目の文字列 -/
def strAt (xs : List V) (i : Nat) : String := (xs.getD i default).str

/-- 引数の並びの `i` 番目の回数 -/
def countAt (xs : List V) (i : Nat) : Nat := (xs.getD i default).int.toNat

/-- 引数の並びの `i` 番目の真偽 -/
def boolAt (xs : List V) (i : Nat) : Bool := (xs.getD i default).bool

/-- `step` を `n` 回くり返す -/
def iterate (n : Nat) (step : String → String) (init : String) : String :=
  (List.range n).foldl (fun acc _ => step acc) init

/-- `unit` を `n` 回続けた文字列 -/
def repeated (unit : String) (n : Nat) : String := iterate n (Text.concat · unit) ""

#guard repeated "ab" 3 == "ababab" && repeated "ab" 0 == "" && repeated "" 5 == ""

/--
文を幾つか持つ関数。
`eval` は、本体の文を上から順に読んで、同じ計算を `Spec.Text.concat` で書いたものである。
-/
def formFns : List Fn :=
  let S := Ty.str
  let cat := Text.concat
  [ -- 連結の結果をローカル変数に入れてから、さらに連結する
    { name := "step_local", params := [("a", S), ("b", S)]
      body := "string t = a + b; return t + a;"
      eval := fun xs => .s (cat (cat (strAt xs 0) (strAt xs 1)) (strAt xs 0)) },
    -- 変数に、自分自身との連結の結果を代入する（後ろに足す、前に足す、2倍にする）
    { name := "append_local", params := [("a", S), ("b", S)]
      body := "string acc = a; acc = acc + b; return acc;"
      eval := fun xs => .s (cat (strAt xs 0) (strAt xs 1)) },
    { name := "prepend_local", params := [("a", S), ("b", S)]
      body := "string acc = a; acc = b + acc; return acc;"
      eval := fun xs => .s (cat (strAt xs 1) (strAt xs 0)) },
    { name := "double_local", params := [("a", S)]
      body := "string acc = a; acc = acc + acc; return acc;"
      eval := fun xs => .s (cat (strAt xs 0) (strAt xs 0)) },
    -- 仮引数に代入する
    { name := "append_param", params := [("a", S), ("b", S)]
      body := "a = a + b; return a;"
      eval := fun xs => .s (cat (strAt xs 0) (strAt xs 1)) },
    { name := "append_both", params := [("a", S), ("b", S)]
      body := "a = a + b; b = b + a; return b;"
      eval := fun xs => .s (cat (strAt xs 1) (cat (strAt xs 0) (strAt xs 1))) },
    -- 連結の後で、被演算子の変数が変わっていないこと
    { name := "keep_operands", params := [("a", S), ("b", S)]
      body := "string r = a + b; return a + \"|\" + b + \"|\" + r;"
      eval := fun xs => .s (cat (cat (cat (cat (strAt xs 0) "|") (strAt xs 1)) "|") (cat (strAt xs 0) (strAt xs 1))) },
    -- 分岐の中の連結
    { name := "branch_cat", params := [("c", .bool), ("a", S), ("b", S)]
      body := "if (c) { return a + b; } return b + a;"
      eval := fun xs => .s (if boolAt xs 0 then cat (strAt xs 1) (strAt xs 2) else cat (strAt xs 2) (strAt xs 1)) },
    -- 構造体のフィールド
    { name := "field_cat", params := [("a", S), ("b", S)], extra := [pairDecl]
      body := "Pair p = Pair { first: a, second: b }; return p.first + p.second;"
      eval := fun xs => .s (cat (strAt xs 0) (strAt xs 1)) },
    { name := "field_store", params := [("a", S), ("b", S)], extra := [pairDecl]
      body := "Pair p = Pair { first: a, second: b }; p.first = p.first + p.second; p.second = p.second + p.first; return p.second;"
      eval := fun xs => .s (cat (strAt xs 1) (cat (strAt xs 0) (strAt xs 1))) },
    { name := "field_init", params := [("a", S), ("b", S)], extra := [pairDecl]
      body := "Pair p = Pair { first: a + b, second: b + a }; return p.second + p.first;"
      eval := fun xs => .s (cat (cat (strAt xs 1) (strAt xs 0)) (cat (strAt xs 0) (strAt xs 1))) },
    -- 配列の要素
    { name := "elem_cat", params := [("a", S), ("b", S), ("c", S)]
      body := "string[3] xs = [a, b, c]; return xs[0] + xs[1] + xs[2];"
      eval := fun xs => .s (cat (cat (strAt xs 0) (strAt xs 1)) (strAt xs 2)) },
    { name := "elem_store", params := [("a", S), ("b", S)]
      body := "string[2] xs = [a, b]; xs[0] = xs[0] + xs[1]; xs[1] = xs[1] + xs[0]; return xs[1];"
      eval := fun xs => .s (cat (strAt xs 1) (cat (strAt xs 0) (strAt xs 1))) },
    { name := "elem_init", params := [("a", S), ("b", S)]
      body := "string[2] xs = [a + b, b + a]; return xs[1] + xs[0];"
      eval := fun xs => .s (cat (cat (strAt xs 1) (strAt xs 0)) (cat (strAt xs 0) (strAt xs 1))) },
    -- ポインタの指す先
    { name := "ptr_cat", params := [("a", S), ("b", S)]
      body := "string* p = &a; string* q = &b; return *p + *q;"
      eval := fun xs => .s (cat (strAt xs 0) (strAt xs 1)) },
    -- グローバル変数
    { name := "global_cat", params := [("a", S)], extra := ["string g_head = \"<<\";", "string g_tail = \">>\";"]
      body := "return g_head + a + g_tail;"
      eval := fun xs => .s (cat (cat "<<" (strAt xs 0)) ">>") },
    { name := "global_store", params := [("a", S), ("b", S)], extra := ["string g_acc = \"\";"]
      body := "g_acc = a; g_acc = g_acc + b; return g_acc;"
      eval := fun xs => .s (cat (strAt xs 0) (strAt xs 1)) },
    -- グローバルの `const` と、ローカルの `const`
    { name := "const_cat", params := [("a", S)], extra := ["const string K_HEAD = \"[\";", "const string K_TAIL = \"]\";"]
      body := "return K_HEAD + a + K_TAIL;"
      eval := fun xs => .s (cat (cat "[" (strAt xs 0)) "]") },
    { name := "local_const_cat", params := [("a", S)]
      body := "const string head = \"(\"; const string all = head + a + \")\"; return all;"
      eval := fun xs => .s (cat (cat "(" (strAt xs 0)) ")") },
    -- 連結の式を実引数に書く
    { name := "arg_cat", params := [("a", S), ("b", S)], extra := [sameDecl]
      body := "return same(a + b) + same(b + a);"
      eval := fun xs => .s (cat (cat (strAt xs 0) (strAt xs 1)) (cat (strAt xs 1) (strAt xs 0))) },
    -- ループでくり返す連結
    { name := "loop_append", params := [("unit", S), ("n", .int)]
      body := "string acc = \"\"; for (int i = 0; i < n; i++) { acc = acc + unit; } return acc;"
      eval := fun xs => .s (iterate (countAt xs 1) (cat · (strAt xs 0)) "") },
    { name := "loop_prepend", params := [("unit", S), ("n", .int)]
      body := "string acc = \"|\"; for (int i = 0; i < n; i++) { acc = unit + acc; } return acc;"
      eval := fun xs => .s (iterate (countAt xs 1) (cat (strAt xs 0) ·) "|") },
    { name := "loop_double", params := [("unit", S), ("n", .int)]
      body := "string acc = unit; for (int i = 0; i < n; i++) { acc = acc + acc; } return acc;"
      eval := fun xs => .s (iterate (countAt xs 1) (fun acc => cat acc acc) (strAt xs 0)) },
    { name := "loop_pair", params := [("a", S), ("b", S), ("n", .int)]
      body := "string acc = \"\"; for (int i = 0; i < n; i++) { acc = acc + a + b; } return acc;"
      eval := fun xs => .s (iterate (countAt xs 2) (fun acc => cat (cat acc (strAt xs 0)) (strAt xs 1)) "") },
    { name := "while_append", params := [("unit", S), ("n", .int)]
      body := "string acc = \"\"; int i = 0; while (i < n) { acc = acc + unit + \"-\"; i = i + 1; } return acc;"
      eval := fun xs => .s (iterate (countAt xs 1) (fun acc => cat (cat acc (strAt xs 0)) "-") "") },
    -- 再帰でくり返す連結
    { name := "nested_wrap", params := [("a", S), ("n", .int)]
      body := "if (n == 0) { return a; } return \"(\" + nested_wrap(a, n - 1) + \")\";"
      eval := fun xs => .s (iterate (countAt xs 1) (fun acc => cat (cat "(" acc) ")") (strAt xs 0)) } ]

/-- 文を幾つか持つ関数に渡す値の集まり -/
def formPools (f : Fn) : List Pool :=
  let ints : List Int := [0, 1, 2, 5]
  let strCount := (f.params.filter (·.2 == Ty.str)).length
  if f.params.any (·.2 == Ty.int) then [{ strs := ["", "ab", "é"], ints }, { strs := ["\x00", "{}"], ints }]
  else if strCount ≤ 1 then [{ strs := plainPool }, { strs := rawPool }]
  else [{ strs := plainFew }, { strs := rawFew }]

/-- 文を幾つか持つ関数の検査 -/
def formCases : List ExecCase := formFns.map fun f => loopCase f (formPools f)

-- `eval` の例
#guard ((formFns.find? (·.name == "append_both")).map fun f => f.eval [.s "x", .s "y"]) == some (.s "yxy")
#guard ((formFns.find? (·.name == "keep_operands")).map fun f => f.eval [.s "x", .s "y"]) == some (.s "x|y|xy")
#guard ((formFns.find? (·.name == "field_init")).map fun f => f.eval [.s "x", .s "y"]) == some (.s "yxxy")
#guard ((formFns.find? (·.name == "loop_prepend")).map fun f => f.eval [.s "ab", .n 3]) == some (.s "ababab|")
#guard ((formFns.find? (·.name == "loop_double")).map fun f => f.eval [.s "ab", .n 3]) == some (.s "abababababababab")
#guard ((formFns.find? (·.name == "while_append")).map fun f => f.eval [.s "é", .n 3]) == some (.s "é-é-é-")
#guard ((formFns.find? (·.name == "nested_wrap")).map fun f => f.eval [.s "x", .n 3]) == some (.s "(((x)))")
#guard ((formFns.find? (·.name == "branch_cat")).map fun f => [f.eval [.b true, .s "t", .s "f"], f.eval [.b false, .s "t", .s "f"]]) ==
  some [.s "tf", .s "ft"]

/--
長い文字列を作る関数（結果は、長さと検査値で確かめる）。
-/
def longFns : List Fn :=
  let S := Ty.str
  let cat := Text.concat
  [ { name := "long_append", params := [("unit", S), ("n", .int)], display := some .sum
      body := "string acc = \"\"; for (int i = 0; i < n; i++) { acc = acc + unit; } return acc;"
      eval := fun xs => .s (repeated (strAt xs 0) (countAt xs 1)) },
    { name := "long_double", params := [("unit", S), ("n", .int)], display := some .sum
      body := "string acc = unit; for (int i = 0; i < n; i++) { acc = acc + acc; } return acc;"
      eval := fun xs => .s (iterate (countAt xs 1) (fun acc => cat acc acc) (strAt xs 0)) },
    { name := "long_sides", params := [("unit", S), ("n", .int)], display := some .sum, extra := [repeatDecl]
      body := "string body = repeat_text(unit, n); return \"<\" + body + \"|\" + body + \">\";"
      eval := fun xs =>
        let body := repeated (strAt xs 0) (countAt xs 1)
        .s (cat (cat (cat (cat "<" body) "|") body) ">") } ]

/-- 長い文字列の部品 -/
def longUnits : List String := ["0123456789", "é", "あ\x00😀", "{x}\t"]

/-- 長い文字列を作る関数に渡す値の集まり（結果は、128バイトから12288バイトになる） -/
def longPools (f : Fn) : List Pool :=
  if f.name == "long_double" then [{ strs := ["ab", "é\x00"], ints := [8, 10, 12] }]
  else [{ strs := longUnits, ints := [64, 100, 300] }]

/-- 長い文字列の検査 -/
def longCases : List ExecCase := longFns.map fun f => loopCase f (longPools f)

-- 長い文字列の長さ
#guard ((longFns.find? (·.name == "long_append")).map fun f => Text.byteLen (f.eval [.s "0123456789", .n 64]).str) == some 640
#guard ((longFns.find? (·.name == "long_double")).map fun f => Text.byteLen (f.eval [.s "ab", .n 12]).str) == some 8192
#guard ((longFns.find? (·.name == "long_sides")).map fun f => Text.byteLen (f.eval [.s "あ\x00😀", .n 300]).str) == some (3 + 2 * 300 * 8)
-- 結果の長さは、128バイトから12288バイトである
#guard
  let lens := longFns.flatMap fun f => (longPools f).flatMap fun p =>
    (product (f.params.map fun (_, t) => p.cands t)).map fun row => Text.byteLen (f.eval row).str
  lens.foldl min 12288 == 128 && lens.foldl max 0 == 12288

end CmVerify.Items.Cm.Op12
