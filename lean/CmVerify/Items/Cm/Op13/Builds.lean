import CmVerify.Items.Cm.Op13.Constants

/-!
# CM-OP-13 の、作り方の違う値どうしの検査

同じ内容の配列とスライスを、違う作り方で作って比べる検査を置く（要素は `int`）。

- スライス
  - リテラルで作ったものと、`push` で作ったもの
  - 関数の戻り値どうしと、関数の戻り値とローカル変数
  - 仮引数で受け取ったものを、別の関数へ渡して比べたもの
  - `pop` で要素を減らしたものと、`pop` で空にしたもの
  - 空のスライスの作り方（空のリテラル、`pop`、`filter` の結果、要素を足さずに返した関数の戻り値）
  - 要素へ書き込んだもの
  - ループで1つずつ要素を足していく途中の値
  - 別の変数へ入れたものと、関数をそのまま通したもの
- 固定長の配列
  - ループで要素を入れたもの
  - 関数の戻り値
  - 仮引数で受け取ったものを、別の関数へ渡して比べたもの

スライスの内容は、`docs/tutorials/ja/advanced/slices.md` の「スライス専用メソッド」の表（`push` は末尾に要素を足し、`pop` は末尾の要素を取り出して削る）と、「高階関数」の例（`filter` は条件に合う要素のスライスを返す）から、Leanの `List` で求める。
固定長の配列の仮引数が値で渡ることは、`docs/tutorials/ja/basics/arrays.md` に書かれている。
-/

namespace CmVerify.Items.Cm.Op13

open CmVerify.Gen
open CmVerify.Spec

/-- `int` の要素の並びどうしの比較 -/
def relInts (rel : Rel) (xs ys : List Int) : Res Bool :=
  match rel with
  | .eq => Sequence.eq (Sequence.intElem 32) xs ys
  | .ne => Sequence.ne (Sequence.intElem 32) xs ys

/-- 並びの説明 -/
def showInts (xs : List Int) : String := "[" ++ ", ".intercalate (xs.map toString) ++ "]"

/-- `l` と `r` を比べた結果を出力する文と、期待する行（`xs` と `ys` は、その時点の左右の内容） -/
def cmpInts (rel : Rel) (l r : String) (xs ys : List Int) : Shown :=
  { stmts := ["println(\"{" ++ s!"{l} {rel.symbol} {r}" ++ "}\");"]
    lines := [resultLine (relInts rel xs ys) 1 s!"{l} {rel.symbol} {r}（{showInts xs} と {showInts ys}）"] }

/-- `==` と `!=` の両方で比べる -/
def cmpBoth (l r : String) (xs ys : List Int) : Shown := cmpInts .eq l r xs ys ++ cmpInts .ne l r xs ys

/-- 文の並び -/
def stmts (ss : List String) : Shown := { stmts := ss }

/-- `4` から始まる `n` 個の整数（`made_push(n)` の内容） -/
def countFrom4 (n : Nat) : List Int := (List.range n).map fun i => Int.ofNat i + 4

/-- リテラルで作ったスライスを返す関数 -/
def madeLiteralDecl : String := "int[] made_literal() { int[] r = [4, 5, 6]; return r; }"

/-- `push` で作った、`4` から始まる `n` 個の要素のスライスを返す関数 -/
def madePushDecl : String := "int[] made_push(int n) { int[] r = []; for (int i = 0; i < n; i++) { r.push(i + 4); } return r; }"

/-- リテラルで作ったスライスと、`push` で作ったスライス -/
def buildPush : ExecCase :=
  constCase "build_push" [] [
    stmts ["int[] lit = [4, 5, 6];", "int[] pushed = [];", "pushed.push(4);", "pushed.push(5);"],
    cmpBoth "lit" "pushed" [4, 5, 6] [4, 5],
    stmts ["pushed.push(6);"],
    cmpBoth "lit" "pushed" [4, 5, 6] [4, 5, 6],
    cmpBoth "pushed" "lit" [4, 5, 6] [4, 5, 6],
    stmts ["pushed.push(7);"],
    cmpBoth "lit" "pushed" [4, 5, 6] [4, 5, 6, 7] ]

/-- 関数の戻り値 -/
def buildReturn : ExecCase :=
  constCase "build_return" [madeLiteralDecl, madePushDecl] [
    stmts ["int[] lit = [4, 5, 6];"],
    cmpBoth "made_literal()" "lit" [4, 5, 6] [4, 5, 6],
    cmpBoth "lit" "made_push(3)" [4, 5, 6] (countFrom4 3),
    cmpBoth "made_literal()" "made_push(3)" [4, 5, 6] (countFrom4 3),
    cmpBoth "made_push(3)" "made_push(3)" (countFrom4 3) (countFrom4 3),
    cmpBoth "made_literal()" "made_literal()" [4, 5, 6] [4, 5, 6],
    cmpBoth "made_push(2)" "made_push(3)" (countFrom4 2) (countFrom4 3),
    cmpBoth "made_literal()" "made_push(4)" [4, 5, 6] (countFrom4 4),
    cmpBoth "made_push(0)" "made_push(0)" (countFrom4 0) (countFrom4 0),
    cmpBoth "made_push(0)" "lit" (countFrom4 0) [4, 5, 6] ]

/-- 仮引数で受け取ったスライスを、別の関数へ渡して比べる関数 -/
def paramDecls : List String := [
  "bool same_ints(int[] a, int[] b) { return a == b; }",
  "bool differ_ints(int[] a, int[] b) { return a != b; }",
  "bool relay_same(int[] a, int[] b) { return same_ints(a, b); }",
  "bool swap_differ(int[] a, int[] b) { return differ_ints(b, a); }",
  "bool self_same(int[] a) { return a == a; }",
  "bool self_differ(int[] a) { return a != a; }" ]

/-- 関数の呼び出しの結果を出力する文と、期待する行 -/
def callLine (call : String) (r : Res Bool) : Shown :=
  { stmts := ["println(\"{" ++ call ++ "}\");"], lines := [resultLine r 1 call] }

/-- 仮引数で受け取ったスライス -/
def buildParam : ExecCase :=
  constCase "build_param" ([madePushDecl] ++ paramDecls) [
    stmts ["int[] lit = [4, 5, 6];", "int[] same = [4, 5, 6];", "int[] last = [4, 5, 7];", "int[] none = [];"],
    callLine "relay_same(lit, same)" (relInts .eq [4, 5, 6] [4, 5, 6]),
    callLine "relay_same(lit, last)" (relInts .eq [4, 5, 6] [4, 5, 7]),
    callLine "relay_same(lit, made_push(3))" (relInts .eq [4, 5, 6] (countFrom4 3)),
    callLine "relay_same(none, lit)" (relInts .eq [] [4, 5, 6]),
    callLine "relay_same(none, made_push(0))" (relInts .eq [] (countFrom4 0)),
    callLine "swap_differ(lit, same)" (relInts .ne [4, 5, 6] [4, 5, 6]),
    callLine "swap_differ(lit, last)" (relInts .ne [4, 5, 7] [4, 5, 6]),
    callLine "swap_differ(none, lit)" (relInts .ne [4, 5, 6] []),
    callLine "self_same(lit)" (relInts .eq [4, 5, 6] [4, 5, 6]),
    callLine "self_same(none)" (relInts .eq [] []),
    callLine "self_differ(lit)" (relInts .ne [4, 5, 6] [4, 5, 6]),
    callLine "self_differ(none)" (relInts .ne [] []) ]

/-- `pop` で要素を減らしたスライス -/
def buildPop : ExecCase :=
  let full : List Int := [4, 5, 6, 7]
  constCase "build_pop" [] [
    stmts ["int[] lit = [4, 5, 6];", "int[] two = [4, 5];", "int[] popped = [4, 5, 6, 7];"],
    cmpBoth "popped" "lit" full [4, 5, 6],
    stmts ["popped.pop();"],
    cmpBoth "popped" "lit" full.dropLast [4, 5, 6],
    cmpBoth "lit" "popped" [4, 5, 6] full.dropLast,
    cmpBoth "popped" "two" full.dropLast [4, 5],
    stmts ["popped.pop();"],
    cmpBoth "popped" "lit" full.dropLast.dropLast [4, 5, 6],
    cmpBoth "popped" "two" full.dropLast.dropLast [4, 5] ]

/-- 空のスライスの作り方 -/
def buildEmpty : ExecCase :=
  let src : List Int := [1, 2, 3]
  let filtered := src.filter (· > 10)
  let popped := ([1] : List Int).dropLast
  let twice := ([1, 2] : List Int).dropLast.dropLast
  constCase "build_empty" [madePushDecl] [
    stmts [
      "int[] lit = [];",
      "int[] other = [];",
      "int[] popped = [1];",
      "popped.pop();",
      "int[] twice = [1, 2];",
      "twice.pop();",
      "twice.pop();",
      "int[] src = [1, 2, 3];",
      "int[] filtered = src.filter((int x) => { return x > 10; });",
      "int[] made = made_push(0);" ],
    cmpBoth "lit" "other" [] [],
    cmpBoth "lit" "popped" [] popped,
    cmpBoth "popped" "lit" popped [],
    cmpBoth "lit" "twice" [] twice,
    cmpBoth "lit" "filtered" [] filtered,
    cmpBoth "filtered" "popped" filtered popped,
    cmpBoth "lit" "made" [] (countFrom4 0),
    cmpBoth "made" "filtered" (countFrom4 0) filtered,
    cmpBoth "twice" "popped" twice popped,
    cmpBoth "lit" "src" [] src,
    cmpBoth "src" "popped" src popped,
    cmpBoth "filtered" "src" filtered src ]

/-- 要素へ書き込んだスライス -/
def buildWrite : ExecCase :=
  constCase "build_write" [] [
    stmts ["int[] lit = [4, 5, 6];", "int[] w = [4, 5, 0];"],
    cmpBoth "w" "lit" [4, 5, 0] [4, 5, 6],
    stmts ["w[2] = 6;"],
    cmpBoth "w" "lit" [4, 5, 6] [4, 5, 6],
    stmts ["w[0] = 9;"],
    cmpBoth "w" "lit" [9, 5, 6] [4, 5, 6],
    stmts ["w[0] = 4;", "w[1] = 5;"],
    cmpBoth "lit" "w" [4, 5, 6] [4, 5, 6] ]

/-- ループで1つずつ要素を足していく途中のスライス（片方が1つ多い間は等しくなく、追い付くと等しい） -/
def buildGrow : ExecCase :=
  let rounds := 6
  let content : Nat → List Int := fun n => (List.range n).map fun i => Int.ofNat i * 3
  { name := "build_grow"
    body := [
      "int[] a = [];",
      "int[] b = [];",
      s!"for (int i = 0; i < {rounds}; i++) \{",
      "    b.push(i * 3);",
      s!"    {printTwo "a == b" "a != b"}",
      "    a.push(i * 3);",
      s!"    {printTwo "a == b" "a != b"}",
      "}" ]
    expect := (List.range rounds).flatMap fun i =>
      let line := fun (xs ys : List Int) =>
        let r := relInts .eq xs ys
        let q := relInts .ne xs ys
        Line.exact s!"{boolText r.val} {boolText q.val}" s!"{showInts xs} と {showInts ys} の == と !="
      [line (content i) (content (i + 1)), line (content (i + 1)) (content (i + 1))] }

/-- 別の変数へ入れたスライスと、関数をそのまま通したスライス -/
def buildCopy : ExecCase :=
  constCase "build_copy" ["int[] pass_ints(int[] a) { return a; }"] [
    stmts ["int[] lit = [4, 5, 6];", "int[] held = lit;", "int[] none = [];", "int[] kept = none;"],
    cmpBoth "held" "lit" [4, 5, 6] [4, 5, 6],
    cmpBoth "pass_ints(lit)" "lit" [4, 5, 6] [4, 5, 6],
    cmpBoth "pass_ints(lit)" "pass_ints(held)" [4, 5, 6] [4, 5, 6],
    cmpBoth "kept" "none" [] [],
    cmpBoth "pass_ints(none)" "lit" [] [4, 5, 6] ]

/-- ループで要素を入れた固定長の配列 -/
def buildArrayLoop : ExecCase :=
  constCase "build_array_loop" [] [
    stmts [
      "int[4] a = [0, 0, 0, 0];",
      "int[4] b = [0, 0, 0, 0];",
      "for (int i = 0; i < 4; i++) {",
      "    a[i] = i + 1;",
      "    b[i] = i + 1;",
      "}" ],
    cmpBoth "a" "b" [1, 2, 3, 4] [1, 2, 3, 4],
    stmts ["b[3] = 9;"],
    cmpBoth "a" "b" [1, 2, 3, 4] [1, 2, 3, 9],
    stmts ["b[3] = 4;"],
    cmpBoth "a" "b" [1, 2, 3, 4] [1, 2, 3, 4],
    stmts ["a[0] = 7;"],
    cmpBoth "a" "b" [7, 2, 3, 4] [1, 2, 3, 4],
    cmpBoth "b" "a" [1, 2, 3, 4] [7, 2, 3, 4] ]

/-- 固定長の配列を返す関数（先頭の要素だけを引数で決める） -/
def madeArrayDecl : String := "int[3] made_array(int first) { int[3] r = [first, 5, 6]; return r; }"

/-- 関数の戻り値の固定長の配列 -/
def buildArrayReturn : ExecCase :=
  constCase "build_array_return" [madeArrayDecl] [
    stmts ["int[3] lit = [4, 5, 6];"],
    cmpBoth "made_array(4)" "lit" [4, 5, 6] [4, 5, 6],
    cmpBoth "lit" "made_array(4)" [4, 5, 6] [4, 5, 6],
    cmpBoth "made_array(4)" "made_array(4)" [4, 5, 6] [4, 5, 6],
    cmpBoth "made_array(4)" "made_array(1)" [4, 5, 6] [1, 5, 6],
    cmpBoth "made_array(1)" "lit" [1, 5, 6] [4, 5, 6] ]

/-- 仮引数で受け取った固定長の配列を、別の関数へ渡して比べる関数 -/
def arrayParamDecls : List String := [
  "bool same_triple(int[3] a, int[3] b) { return a == b; }",
  "bool differ_triple(int[3] a, int[3] b) { return a != b; }",
  "bool relay_triple(int[3] a, int[3] b) { return same_triple(a, b); }",
  "bool swap_triple(int[3] a, int[3] b) { return differ_triple(b, a); }",
  "bool self_triple(int[3] a) { return a == a; }" ]

/-- 仮引数で受け取った固定長の配列 -/
def buildArrayParam : ExecCase :=
  constCase "build_array_param" ([madeArrayDecl] ++ arrayParamDecls) [
    stmts ["int[3] lit = [4, 5, 6];", "int[3] same = [4, 5, 6];", "int[3] mid = [4, 0, 6];"],
    callLine "relay_triple(lit, same)" (relInts .eq [4, 5, 6] [4, 5, 6]),
    callLine "relay_triple(lit, mid)" (relInts .eq [4, 5, 6] [4, 0, 6]),
    callLine "relay_triple(lit, made_array(4))" (relInts .eq [4, 5, 6] [4, 5, 6]),
    callLine "relay_triple(made_array(1), lit)" (relInts .eq [1, 5, 6] [4, 5, 6]),
    callLine "swap_triple(lit, same)" (relInts .ne [4, 5, 6] [4, 5, 6]),
    callLine "swap_triple(lit, mid)" (relInts .ne [4, 0, 6] [4, 5, 6]),
    callLine "self_triple(lit)" (relInts .eq [4, 5, 6] [4, 5, 6]),
    callLine "self_triple(made_array(9))" (relInts .eq [9, 5, 6] [9, 5, 6]) ]

/-- 作り方の違う値どうしの検査 -/
def buildCases : List ExecCase := [
  buildPush, buildReturn, buildParam, buildPop, buildEmpty, buildWrite, buildGrow, buildCopy,
  buildArrayLoop, buildArrayReturn, buildArrayParam ]

-- 検査の形
#guard buildPush.body == [
  "int[] lit = [4, 5, 6];",
  "int[] pushed = [];",
  "pushed.push(4);",
  "pushed.push(5);",
  "println(\"{lit == pushed}\");",
  "println(\"{lit != pushed}\");",
  "pushed.push(6);",
  "println(\"{lit == pushed}\");",
  "println(\"{lit != pushed}\");",
  "println(\"{pushed == lit}\");",
  "println(\"{pushed != lit}\");",
  "pushed.push(7);",
  "println(\"{lit == pushed}\");",
  "println(\"{lit != pushed}\");" ]
#guard buildPush.expect.map (·.text) == ["false", "true", "true", "false", "true", "false", "false", "true"]
#guard buildPop.expect.map (·.text) == ["false", "true", "true", "false", "true", "false", "false", "true", "false", "true", "true", "false"]
-- 空のスライスは、作り方によらず等しい
#guard (buildEmpty.expect.take 18).map (·.text) == (List.range 9).flatMap fun _ => ["true", "false"]
#guard (buildEmpty.expect.drop 18).map (·.text) == (List.range 3).flatMap fun _ => ["false", "true"]
#guard buildGrow.expect.map (·.text) == (List.range 6).flatMap fun _ => ["false true", "true false"]
#guard buildParam.expect.map (·.text) ==
  ["true", "false", "true", "false", "true", "false", "true", "true", "true", "true", "false", "false"]
#guard buildArrayParam.expect.map (·.text) == ["true", "false", "true", "false", "false", "true", "true", "true"]
#guard countFrom4 3 == [4, 5, 6] && countFrom4 0 == []
#guard buildCases.length == 11

end CmVerify.Items.Cm.Op13
