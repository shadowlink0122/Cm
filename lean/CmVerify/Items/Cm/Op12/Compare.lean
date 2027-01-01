import CmVerify.Items.Cm.Op12.Concat

/-!
# CM-OP-12 の、実行時の値の比較

`==`、`!=`、`<`、`<=`、`>`、`>=` による文字列の比較を、仮引数の値で計算する関数で確かめる。
関数は、値の配列をループで回して、仮引数の値の全ての組で呼ぶ。

- 仮引数どうしの比較（`<演算>_text`。6つの比較を、同じ値の全ての組で確かめる）
- 片側がリテラルの比較、同じ仮引数どうしの比較、関数の戻り値どうしの比較
- 連結の結果を比べる式（`a + b == c + d` など。連結は比較より強く結び付く）
- フィールド、配列の要素、ポインタの指す先、グローバル変数、`const` を被演算子にした比較
- 6つの比較が互いに矛盾しないことを、1つの式の中で確かめる関数（`law_...`）
- 比較の結果を、`if`、三項演算子、`while`、`&&`、`||`、`!` で使う関数
- 作り方の違う同じ内容の文字列どうしの比較（`made_equal`）
- 比較で並べ替える検査（`sort_text`）
- 長い文字列どうしの比較（`<演算>_long`）
-/

namespace CmVerify.Items.Cm.Op12

open CmVerify.Gen
open CmVerify.Spec

/-- 6つの比較 -/
def cmpOps : List CmpOp := [.eq, .ne, .lt, .le, .gt, .ge]

/-- 仮引数どうしを比べる関数（`bool eq_text(string a, string b) { return a == b; }`） -/
def compareFn (op : CmpOp) : Fn := relFn s!"{op.name}_text" ["a", "b"] { op, l := .var "a", r := .var "b" }

/-- 比較に使う値の集まり（`full` では、疑似乱数の文字列を足す） -/
def comparePool (level : Level) (seed : Nat) : List String :=
  dedup (cmpPool ++ randomTexts seed 21 (3 * extraCount level) 4 cmpAlphabet)

/-- 被演算子の位置を変えた比較に使う、少なめの値の集まり -/
def cmpFew : List String := ["abc", "", "é", "A\x00B", "b", "😀", "ab", "Z", "A\x00C", "あい", "abd", "～"]

/-- 連結の結果を比べる式に使う値の集まり（分け方の違う同じ内容ができる） -/
def cmpParts : List String := ["", "a", "ab", "b"]

/-- 片側に書くリテラル（名前と値） -/
def pivots : List (String × String) := [("abc", "abc"), ("empty", ""), ("wide", "é")]

/-- 式を1つだけ返す比較の関数と、渡す値の集まり -/
def compareShapes (level : Level) (seed : Nat) : List (Fn × List Pool) :=
  let a := Expr.var "a"
  let b := Expr.var "b"
  let c := Expr.var "c"
  let d := Expr.var "d"
  let pool : List Pool := [{ strs := comparePool level seed }]
  let few : List Pool := [{ strs := cmpFew }]
  let parts : List Pool := [{ strs := cmpParts }]
  -- 仮引数どうし
  cmpOps.map (fun op => (compareFn op, pool)) ++
  -- 片側がリテラル（右と左）
  pivots.flatMap (fun (tag, v) => cmpOps.flatMap fun op => [
    (relFn s!"{op.name}_right_{tag}" ["a"] { op, l := a, r := .str v }, pool),
    (relFn s!"{op.name}_left_{tag}" ["a"] { op, l := .str v, r := a }, pool) ]) ++
  -- 同じ仮引数どうし
  cmpOps.map (fun op => (relFn s!"{op.name}_self" ["a"] { op, l := a, r := a }, pool)) ++
  -- 関数の戻り値どうし
  cmpOps.map (fun op => (relFn s!"{op.name}_call" ["a", "b"] { op, l := .same a, r := .same b }, few)) ++
  -- 連結の結果どうし
  cmpOps.map (fun op => (relFn s!"{op.name}_cat" ["a", "b", "c", "d"] { op, l := a + b, r := c + d }, parts)) ++
  -- 片側だけが連結の結果
  [ (relFn "eq_cat_left" ["a", "b", "c"] { op := .eq, l := a + b, r := c }, parts),
    (relFn "ne_cat_right" ["a", "b", "c"] { op := .ne, l := a, r := b + c }, parts),
    (relFn "lt_cat_left" ["a", "b", "c"] { op := .lt, l := a + b, r := c }, parts),
    (relFn "ge_cat_right" ["a", "b", "c"] { op := .ge, l := a, r := b + c }, parts),
    (relFn "eq_cat_lit" ["a", "b"] { op := .eq, l := a + b, r := .str "ab" }, parts),
    (relFn "le_cat_paren" ["a", "b", "c"] { op := .le, l := .paren (a + b), r := .paren (b + c) }, parts) ]

-- 比較の関数の形
#guard (compareFn .ge).source == "bool ge_text(string a, string b) { return a >= b; }"
#guard ((compareShapes .quick 1).map (·.1.source)).contains "bool lt_left_wide(string a) { return \"é\" < a; }"
#guard ((compareShapes .quick 1).map (·.1.source)).contains "bool ne_right_empty(string a) { return a != \"\"; }"
#guard ((compareShapes .quick 1).map (·.1.source)).contains "bool gt_cat(string a, string b, string c, string d) { return a + b > c + d; }"
#guard ((compareShapes .quick 1).map (·.1.source)).contains "bool le_call(string a, string b) { return same(a) <= same(b); }"
#guard ((compareShapes .quick 1).map (·.1.source)).contains "bool le_cat_paren(string a, string b, string c) { return (a + b) <= (b + c); }"
-- 連結の結果を比べる値の集まりには、分け方の違う同じ内容がある
#guard Text.cmp .eq (Text.concat "" "ab") (Text.concat "a" "b") && Text.cmp .lt (Text.concat "a" "a") (Text.concat "a" "b")

/-- 比較の演算子の両側に置く式と、値の作り方から、比較の関数を作る -/
def placeFn (tag : String) (op : CmpOp) (params : List (String × Ty)) (extra : List String) (setup l r : String)
    (eval : List V → Bool) : Fn :=
  { name := s!"{tag}_{op.name}", params, ret := .bool, extra
    body := (if setup.isEmpty then "" else setup ++ " ") ++ s!"return {l} {op.symbol} {r};"
    eval := fun xs => .b (eval xs) }

/-- グローバル変数と `const` の値 -/
def keyText : String := "abc"

/-- 変数でない場所から読んだ値を比べる関数 -/
def placeFns : List Fn :=
  let S := Ty.str
  cmpOps.flatMap fun op => [
    -- 構造体のフィールド
    placeFn "field" op [("a", S), ("b", S)] [pairDecl] "Pair p = Pair { first: a, second: b };" "p.first" "p.second"
      (fun xs => Text.cmp op (strAt xs 0) (strAt xs 1)),
    -- 配列の要素
    placeFn "elem" op [("a", S), ("b", S)] [] "string[2] xs = [a, b];" "xs[0]" "xs[1]"
      (fun xs => Text.cmp op (strAt xs 0) (strAt xs 1)),
    -- ポインタの指す先
    placeFn "ptr" op [("a", S), ("b", S)] [] "string* p = &a; string* q = &b;" "*p" "*q"
      (fun xs => Text.cmp op (strAt xs 0) (strAt xs 1)),
    -- グローバル変数
    placeFn "global" op [("a", S)] [s!"string g_key = {lit keyText};"] "" "a" "g_key"
      (fun xs => Text.cmp op (strAt xs 0) keyText),
    -- グローバルの `const`
    placeFn "const" op [("a", S)] [s!"const string K_KEY = {lit keyText};"] "" "K_KEY" "a"
      (fun xs => Text.cmp op keyText (strAt xs 0)) ]

#guard (placeFns.map (·.source)).contains "bool field_lt(string a, string b) { Pair p = Pair { first: a, second: b }; return p.first < p.second; }"
#guard (placeFns.map (·.source)).contains "bool ptr_ge(string a, string b) { string* p = &a; string* q = &b; return *p >= *q; }"
#guard (placeFns.map (·.source)).contains "bool global_eq(string a) { return a == g_key; }"
#guard (placeFns.map (·.source)).contains "bool const_le(string a) { return K_KEY <= a; }"

/-- 真の数 -/
def countTrue (bs : List Bool) : Int := Int.ofNat (bs.filter id).length

/--
6つの比較が互いに矛盾しないことを、1つの式の中で確かめる関数と、比較の結果を使う関数。
`eval` は、本体の式を `Spec.Text.cmp` で書いたものである。
-/
def lawFns : List Fn :=
  let S := Ty.str
  let two := [("a", S), ("b", S)]
  let cmp := Text.cmp
  [ { name := "law_lt_gt", params := two, ret := .bool
      body := "return (a < b) == (b > a);"
      eval := fun xs => .b (cmp .lt (strAt xs 0) (strAt xs 1) == cmp .gt (strAt xs 1) (strAt xs 0)) },
    { name := "law_le_ge", params := two, ret := .bool
      body := "return (a <= b) == (b >= a);"
      eval := fun xs => .b (cmp .le (strAt xs 0) (strAt xs 1) == cmp .ge (strAt xs 1) (strAt xs 0)) },
    { name := "law_le_not_gt", params := two, ret := .bool
      body := "return (a <= b) == !(a > b);"
      eval := fun xs => .b (cmp .le (strAt xs 0) (strAt xs 1) == !cmp .gt (strAt xs 0) (strAt xs 1)) },
    { name := "law_ge_not_lt", params := two, ret := .bool
      body := "return (a >= b) == !(a < b);"
      eval := fun xs => .b (cmp .ge (strAt xs 0) (strAt xs 1) == !cmp .lt (strAt xs 0) (strAt xs 1)) },
    { name := "law_ne_not_eq", params := two, ret := .bool
      body := "return (a != b) == !(a == b);"
      eval := fun xs => .b (cmp .ne (strAt xs 0) (strAt xs 1) == !cmp .eq (strAt xs 0) (strAt xs 1)) },
    { name := "law_le_split", params := two, ret := .bool
      body := "return (a <= b) == (a < b || a == b);"
      eval := fun xs => .b (cmp .le (strAt xs 0) (strAt xs 1) == (cmp .lt (strAt xs 0) (strAt xs 1) || cmp .eq (strAt xs 0) (strAt xs 1))) },
    { name := "law_eq_sym", params := two, ret := .bool
      body := "return (a == b) == (b == a);"
      eval := fun xs => .b (cmp .eq (strAt xs 0) (strAt xs 1) == cmp .eq (strAt xs 1) (strAt xs 0)) },
    -- `<`、`==`、`>` のうち、真になるものの数
    { name := "count_three", params := two, ret := .int
      body := "int n = 0; if (a < b) { n = n + 1; } if (a == b) { n = n + 1; } if (a > b) { n = n + 1; } return n;"
      eval := fun xs => .n (countTrue [cmp .lt (strAt xs 0) (strAt xs 1), cmp .eq (strAt xs 0) (strAt xs 1), cmp .gt (strAt xs 0) (strAt xs 1)]) },
    -- 6つの比較の結果を、ビットに並べた数
    { name := "all_six", params := two, ret := .int
      body := "int n = 0; if (a == b) { n = n + 1; } if (a != b) { n = n + 2; } if (a < b) { n = n + 4; } if (a <= b) { n = n + 8; } if (a > b) { n = n + 16; } if (a >= b) { n = n + 32; } return n;"
      eval := fun xs =>
        .n (Int.ofNat (((cmpOps.zipIdx.filter fun (op, _) => cmp op (strAt xs 0) (strAt xs 1)).map fun (_, i) => 2 ^ i).foldl (· + ·) 0)) },
    -- `if` と `else if` で分ける
    { name := "order_text", params := two, ret := .int
      body := "if (a < b) { return -1; } else if (a > b) { return 1; } return 0;"
      eval := fun xs => .n (if cmp .lt (strAt xs 0) (strAt xs 1) then -1 else if cmp .gt (strAt xs 0) (strAt xs 1) then 1 else 0) },
    -- 三項演算子の条件
    { name := "ternary_le", params := two, ret := .int
      body := "return a <= b ? 1 : 2;"
      eval := fun xs => .n (if cmp .le (strAt xs 0) (strAt xs 1) then 1 else 2) },
    { name := "ternary_ne", params := two, ret := .int
      body := "return a != b ? 1 : 2;"
      eval := fun xs => .n (if cmp .ne (strAt xs 0) (strAt xs 1) then 1 else 2) },
    -- `!`、`&&`、`||` の被演算子
    { name := "not_eq", params := two, ret := .bool
      body := "return !(a == b);"
      eval := fun xs => .b (!cmp .eq (strAt xs 0) (strAt xs 1)) },
    { name := "in_range", params := [("x", S), ("lo", S), ("hi", S)], ret := .bool
      body := "return lo <= x && x < hi;"
      eval := fun xs => .b (cmp .le (strAt xs 1) (strAt xs 0) && cmp .lt (strAt xs 0) (strAt xs 2)) },
    { name := "out_of_range", params := [("x", S), ("lo", S), ("hi", S)], ret := .bool
      body := "return x < lo || x >= hi;"
      eval := fun xs => .b (cmp .lt (strAt xs 0) (strAt xs 1) || cmp .ge (strAt xs 0) (strAt xs 2)) },
    { name := "all_equal", params := [("a", S), ("b", S), ("c", S)], ret := .bool
      body := "return a == b && b == c;"
      eval := fun xs => .b (cmp .eq (strAt xs 0) (strAt xs 1) && cmp .eq (strAt xs 1) (strAt xs 2)) },
    -- `while` の条件（`unit` を足していき、`goal` と同じになったら回数を返し、5回足しても同じにならなければ `-1` を返す）
    { name := "count_until", params := [("unit", S), ("goal", S)], ret := .int
      body := "string acc = \"\"; int n = 0; while (acc != goal) { if (n == 5) { return -1; } acc = acc + unit; n = n + 1; } return n;"
      eval := fun xs =>
        let unit := strAt xs 0
        let goal := strAt xs 1
        .n (match (List.range 6).find? (fun k => cmp .eq (repeated unit k) goal) with
            | some k => Int.ofNat k
            | none => -1) } ]

/-- 関数ごとの値の集まり -/
def lawPools (level : Level) (seed : Nat) (f : Fn) : List Pool :=
  if f.name == "count_until" then [{ strs := ["", "a", "aa", "aaa", "aaaaa", "aaaaaa", "ab", "é", "éé"] }]
  else if f.params.length == 3 then [{ strs := ["", "a", "ab", "b", "é", "A\x00"] }]
  else [{ strs := comparePool level seed }]

-- `eval` の例
#guard ((lawFns.find? (·.name == "all_six")).map fun f => [f.eval [.s "a", .s "b"], f.eval [.s "b", .s "a"], f.eval [.s "a", .s "a"]]) ==
  some [.n (2 + 4 + 8), .n (2 + 16 + 32), .n (1 + 8 + 32)]
#guard ((lawFns.find? (·.name == "count_until")).map fun f =>
  [f.eval [.s "a", .s "aaa"], f.eval [.s "a", .s ""], f.eval [.s "a", .s "aaaaa"], f.eval [.s "a", .s "aaaaaa"], f.eval [.s "", .s "a"], f.eval [.s "ab", .s "a"]]) ==
  some [.n 3, .n 0, .n 5, .n (-1), .n (-1), .n (-1)]
#guard ((lawFns.find? (·.name == "in_range")).map fun f => [f.eval [.s "b", .s "a", .s "c"], f.eval [.s "c", .s "a", .s "c"], f.eval [.s "a", .s "a", .s "c"]]) ==
  some [.b true, .b false, .b true]
-- 互いに矛盾しないことを確かめる関数は、意味論の定義では、どの値の組でも真になる
#guard (lawFns.filter (·.name.startsWith "law_")).all fun f => cmpPool.all fun x => cmpPool.all fun y => f.eval [.s x, .s y] == .b true
#guard cmpPool.all fun x => cmpPool.all fun y => ((lawFns.find? (·.name == "count_three")).map fun f => f.eval [.s x, .s y]) == some (.n 1)

/-- 長い文字列どうしを比べる関数（`unit` を `n` 回続けた文字列の後ろに、`a` と `b` を足して比べる） -/
def longCompareFns : List Fn :=
  cmpOps.map fun op =>
    { name := s!"{op.name}_long", params := [("unit", .str), ("n", .int), ("a", .str), ("b", .str)], ret := .bool, extra := [repeatDecl]
      body := s!"string x = repeat_text(unit, n) + a; string y = repeat_text(unit, n) + b; return x {op.symbol} y;"
      eval := fun xs =>
        let body := repeated (strAt xs 0) (countAt xs 1)
        .b (Text.cmp op (Text.concat body (strAt xs 2)) (Text.concat body (strAt xs 3))) }

/-- 長い文字列どうしの比較に渡す値の集まり -/
def longComparePool : Pool := { strs := ["", "a", "b", "0123456789", "é\x00"], ints := [0, 100] }

/-- 仮引数の値で計算する比較の検査 -/
def compareCases (level : Level) (seed : Nat) : List ExecCase :=
  (compareShapes level seed).map fun (f, pools) => loopCase f pools

/-- 変数でない場所から読んだ値を比べる検査 -/
def placeCases : List ExecCase := placeFns.map fun f => loopCase f [{ strs := cmpFew }]

/-- 互いに矛盾しないことを確かめる検査と、比較の結果を使う検査 -/
def lawCases (level : Level) (seed : Nat) : List ExecCase := lawFns.map fun f => loopCase f (lawPools level seed f)

/-- 長い文字列どうしの比較の検査 -/
def longCompareCases : List ExecCase := longCompareFns.map fun f => loopCase f [longComparePool]

/-- 6つの比較の結果を1行に並べた表記 -/
def sixText (x y : String) : String := " ".intercalate (cmpOps.map fun op => boolText (Text.cmp op x y))

#guard sixText "abc" "abc" == "true false false true false true"
#guard sixText "ab" "abc" == "false true true true false false"

/--
同じ内容の文字列を、違う作り方で作る式。
`whole` は内容の全体、`half` は前半、`rest` は後半を表す式である（埋め込みのNULを含む値は、実行時に作る式になる）。
-/
def madeExprs (whole half rest : String) : List String := [
  -- 全体をそのまま書く
  whole,
  -- 前半と後半を連結する
  s!"{half} + {rest}",
  -- 変数どうしを連結する
  "head + tail",
  -- 関数の戻り値
  s!"same({whole})",
  -- 仮引数どうしの連結を返す関数
  s!"cat2({half}, {rest})",
  -- 空の文字列から、ループで足していく
  "grown" ]

/--
作り方の違う同じ内容の文字列どうしを、6つの比較で比べる検査。
全ての組で、`==`、`<=`、`>=` が真、`!=`、`<`、`>` が偽になる。
-/
def madeEqualCase (name half rest : String) : ExecCase :=
  let content := Text.concat half rest
  let built := build "zb" [content, half, rest]
  let whole := built.exprs.getD 0 ""
  let halfExpr := built.exprs.getD 1 ""
  let restExpr := built.exprs.getD 2 ""
  let exprs := madeExprs whole halfExpr restExpr
  let n := exprs.length
  { name
    imports := built.imports
    decls := [sameDecl, (exprFn "cat2" ["a", "b"] (.var "a" + .var "b")).source] ++ cmpOps.map fun op => (compareFn op).source
    body := built.prelude ++ [
      s!"string head = {halfExpr};",
      s!"string tail = {restExpr};",
      "string grown = \"\";",
      "string[2] parts = [head, tail];",
      "for (int k = 0; k < 2; k++) {",
      "    grown = grown + parts[k];",
      "}",
      s!"string[{n}] made = [{", ".intercalate exprs}];",
      s!"for (int i = 0; i < {n}; i++) \{",
      s!"    for (int j = 0; j < {n}; j++) \{",
      "        println(\"" ++ " ".intercalate (cmpOps.map fun op => "{" ++ s!"{op.name}_text(made[i], made[j])" ++ "}") ++ "\");",
      "    }",
      "}" ]
    expect := (List.range n).flatMap fun i => (List.range n).map fun j =>
      Line.exact (sixText content content) s!"作り方 {i} と作り方 {j} の {lit content} の比較" }

#guard (madeEqualCase "made_equal" "abc" "def").body.take 2 == ["string head = \"abc\";", "string tail = \"def\";"]
#guard ((madeEqualCase "made_equal" "abc" "def").body.drop 7).take 1 ==
  ["string[6] made = [\"abcdef\", \"abc\" + \"def\", head + tail, same(\"abcdef\"), cat2(\"abc\", \"def\"), grown];"]
-- 埋め込みのNULを含む内容は、全ての作り方で、実行時に作った値から始める
#guard (madeEqualCase "made_equal_nul" "é\x00" "あ").body.take 4 ==
  ["utiny[] zb0 = [195, 169, 0, 227, 129, 130];", "utiny[] zb1 = [195, 169, 0];", "string head = from_bytes(zb1);", "string tail = \"あ\";"]
#guard ((madeEqualCase "made_equal_nul" "é\x00" "あ").body.drop 9).take 1 ==
  ["string[6] made = [from_bytes(zb0), from_bytes(zb1) + \"あ\", head + tail, same(from_bytes(zb0)), cat2(from_bytes(zb1), \"あ\"), grown];"]

/-- 挿入ソートで、`lt` の順に並べる -/
def insertBy (lt : Nat → Nat → Bool) (x : Nat) : List Nat → List Nat
  | [] => [x]
  | y :: ys => if lt x y then x :: y :: ys else y :: insertBy lt x ys

/-- 値の番号を、値のコードポイントの順に並べる -/
def sortedIndices (pool : List String) : List Nat :=
  (List.range pool.length).foldl (fun acc i => insertBy (fun x y => Text.cmp .lt (pool.getD x "") (pool.getD y "")) i acc) []

#guard sortedIndices ["b", "", "a", "ab"] == [1, 2, 3, 0]

/--
比較で並べ替える検査。
番号の配列を、`<` で選択ソートし、並べ替えた後の番号を出力する（値は全て違う内容なので、並びは1通りに決まる）。
-/
def sortCase (pool : List String) : ExecCase :=
  let n := pool.length
  let built := build "zb" pool
  { name := "sort_text"
    imports := built.imports
    body := built.prelude ++ [
      s!"string[{n}] vs = [{", ".intercalate built.exprs}];",
      s!"int[{n}] idx = [{", ".intercalate ((List.range n).map toString)}];",
      s!"for (int i = 0; i < {n}; i++) \{",
      "    int best = i;",
      s!"    for (int j = i + 1; j < {n}; j++) \{",
      "        if (vs[idx[j]] < vs[idx[best]]) {",
      "            best = j;",
      "        }",
      "    }",
      "    int picked = idx[best];",
      "    idx[best] = idx[i];",
      "    idx[i] = picked;",
      "    println(\"at={picked}\");",
      "}" ]
    expect := (sortedIndices pool).zipIdx.map fun (i, k) =>
      Line.exact s!"at={i}" s!"小さい方から {k} 番目の値 {lit (pool.getD i "")} の番号" }

/-- 作り方の違う同じ内容の文字列の検査と、並べ替えの検査 -/
def usageCases (level : Level) (seed : Nat) : List ExecCase := [
  madeEqualCase "made_equal" "abc" "abc",
  madeEqualCase "made_equal_wide" "é～" "あ😀",
  madeEqualCase "made_equal_nul" "A\x00" "\x00B",
  madeEqualCase "made_equal_empty" "" "",
  sortCase (comparePool level seed) ]

-- 並べ替えの検査は、全ての値を1回ずつ出力する
#guard (sortCase cmpPool).expect.length == cmpPool.length
#guard ((sortCase cmpPool).expect.map (·.text)).head? == some s!"at={(cmpPool.findIdx? (· == "")).getD 0}"

end CmVerify.Items.Cm.Op12
