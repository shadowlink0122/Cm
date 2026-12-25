import CmVerify.Gen.Flow
import CmVerify.Gen.Flow.Types
import CmVerify.Items.Cm.Flow04.Examples

/-!
# CM-FLOW-04 のうち、アームの順、ガード、アームの本体、判別式を評価する回数

`int` だけで書けるものは、期待値を `CmVerify/Spec/Flow.lean` の評価器で求める。

- `order_*`: アームとガードを調べる順
- `body_*`: アームの本体に書く文（`return`、`break`、`continue`、入れ子の `match`、同じ名前の変数など）
- `once_*`: 判別式を評価する回数
- `keep_*`、`change_*`: 判別式の元になった変数を、ガードが書き換えるもの
- `arms_*`: アームの数
- `place_*`: `match` を書く場所
-/

namespace CmVerify.Items.Cm.Flow04

open CmVerify.Gen.Flow
open CmVerify.Spec.Flow (Expr Stmt Fn Head Kind Items)

/-- 渡した値をグローバル変数 `g` に足して、足した後の値を返す関数 -/
def bump : Fn := { name := "bump", params := ["d"], body := [.update "g" .add "d", back "g"] }

/-- 1つの関数を、`x` の値を変えて呼び出すプログラム -/
def scene (name : String) (body : List Stmt) (inputs : List Int := [1, 2, 3, 5]) (globals : List (String × Int) := []) (kind : Kind := .int) : Prog :=
  { name, globals, fns := (if globals.isEmpty then [say] else [say, bump]) ++ [{ name, params := ["x"], body, kind }], entry := name, inputs := inputs.map ([·]) }

abbrev Arm := Head × Option Expr × List Stmt

/-- 1つの値のアーム -/
def on (n : Int) (body : List Stmt) : Arm := (.pats [.one n], none, body)

/-- 範囲のアーム -/
def within (lo hi : Int) (body : List Stmt) : Arm := (.pats [.range lo hi], none, body)

/-- 束縛のアーム -/
def named (v : String) (body : List Stmt) : Arm := (.bind v, none, body)

/-- `_` のアーム -/
def rest (body : List Stmt) : Arm := (.any, none, body)

/-- アームにガードを付ける -/
def Arm.guarded (a : Arm) (g : Expr) : Arm := (a.1, some g, a.2.2)

/-! ## アームとガードを調べる順 -/

def orderScenes : List Prog :=
  let to9 : List Int := [0, 1, 3, 5, 6, 9, 10]
  -- 選ばれたアームの番号を出力してから、`match` の後の文へ進む
  let pick := fun (name : String) (arms : List Arm) => scene name [.matchOn "x" arms, .mark "after", back 0] to9
  [ pick "order_overlap" [within 1 5 [.mark "a"], on 3 [.mark "b"], within 3 9 [.mark "c"], rest [.mark "d"]],
    pick "order_twice" [on 1 [.mark "a"], (.pats [.one 1, .one 3], none, [.mark "b"]), (.pats [.range 0 1, .one 9], none, [.mark "c"]), rest [.mark "d"]],
    pick "order_any_first" [rest [.mark "a"], on 1 [.mark "b"]],
    pick "order_any_middle" [on 1 [.mark "a"], rest [.mark "b"], on 3 [.mark "c"], named "v" [.print "v" "v"]],
    pick "order_bind_middle" [on 1 [.mark "a"], named "v" [.print "v" "v"], on 3 [.mark "c"], rest [.mark "d"]],
    pick "order_guard" [(named "v" [.print "v" "v"]).guarded (gt "v" 8), (named "w" [.print "w" "w"]).guarded (gt "w" 4), (on 3 [.mark "c"]).guarded (gt "x" 100), within 1 3 [.mark "d"], rest [.mark "e"]],
    -- ガードが評価されたときに、番号と値を出力する
    pick "order_guard_calls"
      [(on 1 [.mark "a"]).guarded (gt (saying 1 "x") 5), (within 1 3 [.mark "b"]).guarded (gt (saying 2 "x") 1), (named "v" [.print "v" "v"]).guarded (gt (saying 3 "v") 8),
        (within 5 9 [.mark "d"]).guarded (eq (saying 4 "x") 6), on 5 [.mark "e"], (rest [.mark "f"]).guarded (lt (saying 5 "x") 1), rest [.mark "g"]],
    pick "order_guard_logic"
      [(named "v" [.print "v" "v"]).guarded (.and (gt (saying 1 "v") 3) (lt (saying 2 "v") 9)), (named "w" [.print "w" "w"]).guarded (.or (eq (saying 3 "w") 1) (.not (ne (saying 4 "w") 9))),
        (rest [.mark "c"]).guarded (.cond (gt "x" 5) (eq (saying 5 "x") 10) (eq (saying 6 "x") 0)), rest [.mark "d"]],
    pick "order_guard_constant" [(on 1 [.mark "a"]).guarded (.bool false), (on 1 [.mark "b"]).guarded (.bool true), (on 3 [.mark "c"]).guarded (.bool false), (named "v" [.print "v" "v"]).guarded (.bool true), rest [.mark "e"]],
    -- ガードが、判別する値と関係の無い変数を見る
    scene "order_guard_outer"
      [.decl "k" 0, .whileLoop (lt "k" 3) [.step "k" true, .matchOn "x" [(on 1 [.print "one" "k"]).guarded (eq "k" 2), (rest [.print "odd" "k"]).guarded (eq (.bin .mod "k" 2) 1), rest [.print "even" "k"]]], back "k"] [1, 2],
    -- ガードが、判別する値と関係の無い変数を書き換える
    scene "order_guard_count"
      [.set "g" 0, .matchOn "x" [(within 1 3 [.print "a" "g"]).guarded (gt (.call "bump" [1]) 1), (within 2 5 [.print "b" "g"]).guarded (gt (.call "bump" [10]) 11), (named "v" [.print "c" "g"]).guarded (eq (.call "bump" [100]) 111),
        rest [.print "d" "g"]], back "g"] [1, 2, 3, 4, 9] [("g", 0)] ]

/-! ## アームの本体 -/

def bodyScenes : List Prog :=
  let to5 : List Int := [0, 1, 2, 3, 4, 5]
  [ -- 全てのアームが `return` する（`match` の後に `return` を書かない）
    scene "body_return_all" [.matchOn "x" [on 1 [back 10], (within 2 3 [back ("x" * 7)]), named "v" [.print "v" "v", back ("v" + 100)]]] to5,
    scene "body_return_some" [.matchOn "x" [on 1 [back 10], (on 2 [.mark "two"]), (named "v" [back ("v" + 100)]).guarded (gt "v" 3), rest []], .mark "after", back 7] to5,
    scene "body_return_void" [.matchOn "x" [on 1 [.mark "one", .ret none], (within 2 3 [.mark "two"]), rest [.ret none]], .mark "after"] to5 (kind := .void),
    -- `if` と `else` の枝の、全てのアームで `return` する
    scene "body_return_nested" [ifElse (gt "x" 2) [.matchOn "x" [on 3 [back 30], rest [back 40]]] [.matchOn "x" [on 1 [back 10], named "v" [back ("v" - 5)]]]] to5,
    -- ループの中の `break` と `continue`
    scene "body_break" [.decl "i" 0, .whileLoop (lt "i" 9) [.step "i" true, .matchOn "i" [on 2 [.cont], (named "v" [.print "leave" "v", .brk]).guarded (gt "v" "x"), named "v" [.print "v" "v"]], .print "end" "i"], back "i"] to5,
    scene "body_continue" [.decl "r" 0, countUp "i" 6 [.matchOn (.bin .mod "i" 3) [on 0 [.cont], on 1 [.update "r" .add 10], rest [when (gt "i" "x") [.brk]]], .update "r" .add 1, .print "i" "i"], back "r"] to5,
    scene "body_forin" [.decl "r" 0, .forIn "v" (.these .literal [4, 7, 1, 9, 2]) [.matchOn "v" [on 7 [.cont], (within 0 3 [.update "r" .sub "v"]), (named "w" [.print "w" "w", .brk]).guarded (gt "w" ("x" + 5)), rest [.update "r" .add "v"]], .print "r" "r"], back "r"] to5,
    -- 内側のループだけを抜ける
    scene "body_break_inner"
      [.decl "r" 0, countUp "i" 3 [countUp "j" 4 [.matchOn ("i" * 10 + "j") [(named "v" [.brk]).guarded (eq "v" ("x" * 5 + 1)), on 12 [.cont], rest [.update "r" .add 1]], .update "r" .add 100], .print "i" "r"], back "r"] [0, 2, 4],
    -- アームの中のループを、アームの中の `break` で抜ける
    scene "body_loop"
      [.decl "r" 0, .matchOn "x" [on 1 [countUp "i" 5 [when (eq "i" 3) [.brk], .update "r" .add "i"]], (within 2 4 [.whileLoop (lt "r" "x") [.update "r" .add 1, .print "r" "r"]]), named "v" [.forIn "w" (.these .literal [1, 2]) [.update "r" .add ("w" * "v")]]], back "r"] to5,
    -- 入れ子の `match`
    scene "body_nested"
      [.decl "y" (.bin .mod "x" 3),
        .matchOn "x" [(within 0 1 [.matchOn "y" [on 0 [.mark "a0"], named "v" [.print "a" "v"]]]), (named "k" [.matchOn "y" [(on 0 [.print "b0" "k"]).guarded (gt "k" 3), (named "v" [.print "b" ("k" * 10 + "v")]).guarded (ne "v" 2), rest [.mark "b2"]]]).guarded (gt "k" 2),
          rest [.mark "c"]], back "y"] to5,
    scene "body_nested_deep"
      [.matchOn "x" [(within 0 3 [.matchOn ("x" + 1) [(within 1 2 [.matchOn ("x" * 2) [on 0 [back 1], rest [back 2]]]), named "v" [.matchOn ("v" * 3) [on 9 [.print "v" "v"], rest [.mark "other"]]]]]), rest [.mark "big"]], back 0] to5,
    -- `if` の連鎖
    scene "body_if" [.matchOn "x" [(within 0 2 [.branch [(eq "x" 0, [.mark "zero"]), (eq "x" 1, [.mark "one"])] (some [.mark "two"])]), named "v" [when (gt "v" 4) [.print "large" "v"], .mark "v"]], back 0] to5,
    -- 空の本体
    scene "body_empty" [.matchOn "x" [on 1 [], (on 2 [.mark "two"]), (rest []).guarded (gt "x" 4), rest [.mark "rest"]], .mark "after", back 0] to5,
    scene "body_empty_all" [.matchOn (saying 1 "x") [on 1 [], rest []], back 0] [1, 2],
    -- 別々のアームと、`match` の後で、同じ名前の変数を宣言する
    scene "body_names"
      [.decl "r" 0, .matchOn "x" [(on 1 [.decl "t" 5, .decl "u" ("t" + 1), .set "r" ("t" + "u")]), (named "t" [.decl "u" ("t" * 3), .set "r" "u"]).guarded (gt "t" 3), named "u" [.decl "t" ("u" + 50), .set "r" "t"]],
        .decl "t" 1000, .decl "u" ("t" + "r"), back "u"] to5,
    -- 外側の変数への代入が、`match` の後に残る
    scene "body_assign" [.decl "r" 1, .decl "q" 2, countUp "i" 4 [.matchOn ("i" + "x") [(within 0 2 [.update "r" .add 1]), on 4 [.set "q" "r"], named "v" [.update "q" .add "v", .set "r" ("r" * 2)]]], .print "q" "q", back "r"] to5,
    -- アームの本体が、判別した変数を書き換える（束縛は、判別したときの値のままである）
    scene "body_scrutinee" [.decl "y" "x", .matchOn "y" [(on 1 [.set "y" 2, .print "one" "y"]), on 2 [.mark "two"], named "v" [.set "y" 1, .print "v" "v", .update "y" .add "v", .print "y" "y"]], back "y"] to5,
    -- グローバル変数を判別し、アームの本体から呼んだ関数が書き換える
    scene "body_scrutinee_global" [.set "g" "x", .matchOn "g" [(on 1 [.eval (.call "bump" [1]), .print "one" "g"]), on 2 [.mark "two"], named "v" [.eval (.call "bump" [100]), .print "v" "v"]], back "g"] to5 [("g", 0)],
    -- 続けて書いた2つの `match`
    scene "body_twice" [.decl "y" "x", .matchOn "y" [(on 1 [.set "y" 3]), rest [.update "y" .add 1]], .matchOn "y" [(on 3 [.mark "three"]), named "v" [.print "v" "v"]], back "y"] to5 ]

/-! ## 判別式を評価する回数 -/

/-- 3つのアームを持つ `match` -/
def three (e : Expr) : Stmt := .matchOn e [(on 1 [.mark "one"]), (.pats [.one 2, .range 4 6], none, [.mark "two"]), named "v" [.print "v" "v"]]

def onceScenes : List Prog :=
  let g : List (String × Int) := [("g", 0)]
  [ scene "once_call" [three (saying 1 "x"), back 0], scene "once_operand" [three (saying 1 "x" + 1), three (2 * saying 2 "x"), back 0],
    scene "once_argument" [three (saying 1 (saying 2 "x")), back 0],
    scene "once_global" [.set "g" 0, three (.call "bump" ["x"]), three (.call "bump" [1]), back "g"] (globals := g),
    scene "once_ternary" [three (.cond (gt (saying 1 "x") 1) (saying 2 "x") (saying 3 9)), three (.cond (gt "x" 2) 2 7), back 0],
    scene "once_loop" [.decl "i" 0, .whileLoop (lt "i" "x") [.step "i" true, three (saying 1 "i")], back "i"],
    -- 判別式が、式形式の `match` である
    scene "once_select" [three (.select "x" [(.pats [.one 1], none, 2), (.pats [.one 2], none, 1), (.any, none, "x" * 10)]), back 0],
    -- 判別式とガードの両方に、呼び出しがある
    scene "once_guard" [.matchOn (saying 1 "x") [(on 1 [.mark "one"]).guarded (gt (saying 2 "x") 1), (named "v" [.print "v" "v"]).guarded (gt (saying 3 "v") 2), named "w" [.print "w" "w"]], back 0] ]

/-- 判別式に、値を書き換える式を書いたもの -/
def stepCases : List ExecCase :=
  let next := fn "int next()" ["g_calls++;", "return g_calls;"]
  let count := "int g_calls = 0;"
  let tok := "enum Tok { Num(int), Word(string), End }"
  let see := fun (arms : List String) => arms.map ("    " ++ ·) ++ ["}"]
  let toks := see ["Tok::Num(n) if n > 100 => println(\"large {n}\"),", "Tok::Num(n) => println(\"num {n}\"),", "Tok::Word(s) => println(\"word {s}\"),", "Tok::End => println(\"end\"),"]
  let numbers := see ["1 => println(\"one\"),", "2 if g_calls > 100 => println(\"no\"),", "2 => println(\"two\"),", "v => println(\"v {v}\"),"]
  [ written "once_post_step" (["g_calls = 0;", "for (int i = 0; i < 6; ) {", "    match (i++) {"] ++ numbers.map ("    " ++ ·) ++ ["    println(\"i {i}\");", "}"])
      ["v 0", "i 1", "one", "i 2", "two", "i 3", "v 3", "i 4", "v 4", "i 5", "v 5", "i 6"] [count],
    written "once_pre_step" (["g_calls = 0;", "for (int i = 4; i > 0; ) {", "    match (--i) {"] ++ numbers.map ("    " ++ ·) ++ ["    println(\"i {i}\");", "}"])
      ["v 3", "i 3", "two", "i 2", "one", "i 1", "v 0", "i 0"] [count],
    written "once_element" (["g_calls = 0;", "int[4] xs = [2, 1, 9, 5];", "for (int i = 0; i < 4; ) {", "    match (xs[i++]) {"] ++ numbers.map ("    " ++ ·) ++ ["    println(\"i {i}\");", "}"])
      ["two", "i 1", "one", "i 2", "v 9", "i 3", "v 5", "i 4"] [count],
    written "once_slice_element" (["g_calls = 0;", "int[] xs = [2, 1, 9, 5];", "for (int k = 0; k < 2; k++) {", "    match (xs[next()]) {"] ++ numbers.map ("    " ++ ·) ++ ["    println(\"calls {g_calls}\");", "}"])
      ["one", "calls 1", "v 9", "calls 2"] [count, next],
    written "once_payload_element"
      (["Tok[5] toks = [Tok::Num(11), Tok::Word(\"w\"), Tok::Num(250), Tok::End, Tok::Num(-1)];", "for (int i = 0; i < 5; ) {", "    match (toks[i++]) {"] ++ toks.map ("    " ++ ·) ++ ["    println(\"i {i}\");", "}"])
      ["num 11", "i 1", "word w", "i 2", "large 250", "i 3", "end", "i 4", "num -1", "i 5"] [tok],
    written "once_payload_call" (["g_calls = 0;", "for (int k = 0; k < 4; k++) {", "    match (token(next())) {"] ++ toks.map ("    " ++ ·) ++ ["    println(\"calls {g_calls}\");", "}"])
      ["num 1", "calls 1", "word two", "calls 2", "large 300", "calls 3", "end", "calls 4"]
      [count, next, tok, fn "Tok token(int k)" ["if (k == 1) { return Tok::Num(1); }", "if (k == 2) { return Tok::Word(\"two\"); }", "if (k == 3) { return Tok::Num(300); }", "return Tok::End;"]],
    written "once_option_call" ["g_calls = 0;", "for (int k = 0; k < 3; k++) {", "    match (odd(next())) {", "        Option::Some(v) if v > 1 => println(\"large {v}\"),", "        Option::Some(v) => println(\"some {v}\"),",
        "        Option::None => println(\"none\"),", "    }", "    println(\"calls {g_calls}\");", "}"]
      ["some 1", "calls 1", "none", "calls 2", "large 3", "calls 3"] [count, next, fn "Option<int> odd(int k)" ["if (k % 2 == 0) { return Option::None; }", "return Option::Some(k);"]],
    written "once_string_call" ["g_calls = 0;", "for (int k = 0; k < 3; k++) {", "    match (name(next())) {", "        \"a\" => println(\"first\"),", "        \"b\" | \"d\" => println(\"second\"),", "        s => println(\"other {s}\"),", "    }",
        "    println(\"calls {g_calls}\");", "}"]
      ["first", "calls 1", "second", "calls 2", "other c", "calls 3"] [count, next, fn "string name(int k)" ["if (k == 1) { return \"a\"; }", "if (k == 2) { return \"b\"; }", "return \"c\";"]],
    written "once_method" (["Counter c = Counter { n: 0 };", "g_calls = 0;", "for (int k = 0; k < 3; k++) {", "    match (c.next()) {"] ++ numbers.map ("    " ++ ·) ++ ["    println(\"n {c.n}\");", "}"])
      ["one", "n 1", "two", "n 2", "v 3", "n 3"] [count, "struct Counter { int n; }", fn "impl Counter" ["int next() { self.n++; return self.n; }"]],
    -- ジェネリック構造体のフィールド
    written "once_generic_field" ["Cell<Tok> a = Cell<Tok> { value: Tok::Num(5), tag: 1 };", "Cell<int> b = Cell<int> { value: 2, tag: 1 };", "match (a.value) {", "    Tok::Num(n) => println(\"num {n}\"),", "    _ => println(\"rest\"),", "}",
        "match (b.value) {", "    2 => println(\"two\"),", "    v => println(\"v {v}\"),", "}"] ["num 5", "two"] [tok, "struct Cell<T> { T value; int tag; }"],
    written "once_assign" (["g_calls = 0;", "int y = 0;", "for (int k = 1; k < 4; k++) {", "    match (y = k * 2 - 2) {"] ++ numbers.map ("    " ++ ·) ++ ["    println(\"y {y}\");", "}"]) ["v 0", "y 0", "two", "y 2", "v 4", "y 4"] [count],
    written "once_cast" ["g_calls = 0;", "for (int k = 0; k < 3; k++) {", "    match ((next() + 254) as utiny) {", "        0 => println(\"zero\"),", "        255 => println(\"max\"),", "        v => println(\"v {v}\"),", "    }", "    println(\"calls {g_calls}\");", "}"]
      ["max", "calls 1", "zero", "calls 2", "v 1", "calls 3"] [count, next],
    written "once_bool" ["g_calls = 0;", "for (int k = 0; k < 3; k++) {", "    match (next() == 2) {", "        true => println(\"yes\"),", "        false => println(\"no\"),", "    }", "    println(\"calls {g_calls}\");", "}"]
      ["no", "calls 1", "yes", "calls 2", "no", "calls 3"] [count, next] ]

/-! ## 判別式の元になった変数を、ガードが書き換えるもの -/

/-- 判別式が変数の名前ではないもの（後のアームと束縛は、書き換える前の値を使う） -/
def keepScenes : List Prog :=
  let g : List (String × Int) := [("g", 5)]
  [ scene "keep_operand_arm" [.set "g" "x", .matchOn ("g" + 0) [(on 2 [.mark "no"]).guarded (eq (.call "bump" [1]) 0), on 2 [.mark "two"], on 3 [.mark "three"], rest [.mark "rest"]], back "g"] (globals := g),
    scene "keep_operand_binding" [.set "g" "x", .matchOn ("g" + 0) [(named "a" [.print "a" "a"]).guarded (eq (.call "bump" [10]) 12), named "b" [.print "b" "b"]], back "g"] (globals := g),
    scene "keep_operand_guard" [.set "g" "x", .matchOn ("g" + 0) [(named "a" [.print "a" "a"]).guarded (.and (gt (.call "bump" [10]) 0) (gt "a" 2)), named "b" [.print "b" "b"]], back "g"] (globals := g) ]

/-- 判別式が変数の名前だけのもの -/
def changeScenes : List Prog :=
  let g : List (String × Int) := [("g", 5)]
  [ -- 後のアームのパターン
    scene "change_global_arm" [.set "g" "x", .matchOn "g" [(on 2 [.mark "no"]).guarded (eq (.call "bump" [1]) 0), on 2 [.mark "two"], on 3 [.mark "three"], rest [.mark "rest"]], back "g"] (globals := g),
    -- アームの本体で読む束縛（ガードが真になるアームと、その後のアーム）
    scene "change_global_binding" [.set "g" "x", .matchOn "g" [(named "a" [.print "a" "a"]).guarded (eq (.call "bump" [10]) 12), named "b" [.print "b" "b"]], back "g"] (globals := g),
    -- 同じガードの中で読む束縛
    scene "change_global_guard" [.set "g" "x", .matchOn "g" [(named "a" [.mark "a"]).guarded (.and (gt (.call "bump" [10]) 0) (gt "a" 2)), rest [.mark "b"]], back "g"] (globals := g) ]

def writtenChanges : List ExecCase :=
  let store := fn "bool store(int* p, int v)" ["*p = v;", "return false;"]
  let tok := ["enum Tok { Num(int), End }", "Tok g_tok = Tok::End;", fn "bool advance(bool answer)" ["g_tok = Tok::Num(77);", "return answer;"]]
  let values := ["2 => println(\"two\"),", "3 => println(\"three\"),", "9 => println(\"nine\"),", "v => println(\"v {v}\"),"]
  let local_ := fun (name : String) (setup : List String) (scrutinee guarded : String) (shown : String) (lines : List String) =>
    called name name [("2", lines)] [store, "struct Cell { int v; }", fn s!"void {name}(int x)" (setup ++ [s!"match ({scrutinee}) \{", s!"    2 if {guarded} => println(\"no\"),"] ++ values.map ("    " ++ ·) ++ ["}", s!"println(\"now \{{shown}}\");"])]
  [ local_ "keep_field" ["Cell c = Cell { v: x };"] "c.v" "++c.v > 100" "c.v" ["two", "now 3"], local_ "keep_element" ["int[2] ys = [x, 5];"] "ys[0]" "store(&ys[0], 9)" "ys[0]" ["two", "now 9"],
    local_ "keep_pointer" ["int y = x;", "int* p = &y;"] "*p" "store(p, 9)" "y" ["two", "now 9"],
    local_ "change_step" ["int y = x;"] "y" "y++ > 100" "y" ["two", "now 3"], local_ "change_assign" ["int y = x;"] "y" "(y = 9) == 0" "y" ["two", "now 9"],
    local_ "change_address" ["int y = x;"] "y" "store(&y, 9)" "y" ["two", "now 9"], local_ "change_param" [] "x" "x++ > 100" "x" ["two", "now 3"],
    -- ペイロードの束縛（ガードが真になるアームと、その後のアーム）
    called "change_payload" "change_payload" [("true", ["guarded 5"]), ("false", ["num 5"])]
      (tok ++ [fn "void change_payload(bool answer)" ["g_tok = Tok::Num(5);", "match (g_tok) {", "    Tok::Num(n) if advance(answer) => println(\"guarded {n}\"),", "    Tok::Num(n) => println(\"num {n}\"),", "    Tok::End => println(\"end\"),", "}"]]),
    called "change_payload_guard" "change_payload_guard" [("5", ["same"]), ("77", ["same"])]
      (tok ++ [fn "void change_payload_guard(int k)" ["g_tok = Tok::Num(k);", "match (g_tok) {", "    Tok::Num(n) if advance(true) && n == k => println(\"same\"),", "    Tok::Num(n) => println(\"changed\"),", "    Tok::End => println(\"end\"),", "}"]]) ]

/-! ## アームの数 -/

/-- `n` 個の値のアームを持つ関数を、全てのアームと、前後の、どのアームにも当たらない値で呼び出すプログラム（`mark` は、番号ごとの値） -/
def armsProg (name : String) (inputs : Nat) (arms : List (Head × Int)) (other : Int) : Prog :=
  { name, fns := [{ name, params := ["x"], body := [.decl "r" 0, .matchOn "x" (arms.map (fun (h, v) => (h, none, [Stmt.set "r" (.lit v)])) ++ [rest [.set "r" (.lit other)]]), back "r"] }]
    entry := name, inputs := span (-2) (inputs + 4), calls := .counted }

def armsScenes : List Prog :=
  let ones := fun (n : Nat) (mark : Nat → Int) => (List.range n).map fun (k : Nat) => (Head.pats [.one k], mark k)
  [2, 12, 60, 130].map (fun n => armsProg s!"arms_{n}" n (ones n fun k => k * 7 + 3) (-1)) ++ [12, 60, 150].map (fun n => armsProg s!"arms_same_{n}" n (ones n fun _ => 1) 2) ++
  [ armsProg "arms_ranges" 200 ((List.range 40).map fun (k : Nat) => (.pats [.range (k * 5) (k * 5 + 3)], (k : Int) * 7 + 3)) (-1),
    armsProg "arms_alternatives" 120 [(.pats ((List.range 60).map fun (k : Nat) => .one (k * 2)), 1)] 2 ]

/-! ## `match` を書く場所 -/

/-- 呼び出しを判別する `match` を、いろいろなブロックに書いたもの -/
def placeScenes : List Prog :=
  let m := three (saying 1 "x")
  [ scene "place_if" [ifElse (gt "x" 1) [m, .mark "yes"] [.mark "no", m], back 0], scene "place_while" [.decl "i" 0, .whileLoop (lt "i" 2) [.step "i" true, m], back "i"], scene "place_for" [countUp "i" 2 [m, .print "i" "i"], back 0],
    scene "place_forin" [.forIn "w" (.these .literal [3, 1]) [three (saying 1 ("w" + "x"))], back 0],
    scene "place_case" [.switchOn "x" [([.one 1], [m]), ([.one 2, .one 3], [.mark "case", m])] (some [m, .mark "else"]), back 0],
    scene "place_block" [.block [m, .mark "in"], .mark "out", back 0], scene "place_must" [.must [m], back 0],
    scene "place_defer" [.defer (.block [m]), .mark "body", back 0], scene "place_defer_direct" [.defer m, .mark "body", back 0], scene "place_last" [m] (kind := .void) ]

/-- 関数の種類を変えたもの -/
def placeCases : List ExecCase :=
  let arms := ["    1 => println(\"one\"),", "    v if v > g_limit => println(\"large {v}\"),", "    v => println(\"v {v}\"),", "}"]
  let limit := "int g_limit = 5;"
  [ written "place_lambda" (["int[] xs = [1, 9, 3];", "int[] ys = xs.map((int e) => {", "    int r = 0;", "    match (e) {", "        1 => { r = 10; }", "        w if w > 5 => { r = w * 2; }", "        w => { return w - 1; }", "    }", "    return r;",
        "});", "println(\"{ys[0]} {ys[1]} {ys[2]}\");"]) ["10 18 2"],
    written "place_method" ["Gauge a = Gauge { n: 1 };", "a.show();", "a.n = 9;", "a.show();", "a.n = 3;", "a.show();"] ["one", "large 9", "v 3"] [limit, "struct Gauge { int n; }", fn "impl Gauge" (["void show() {", "    match (self.n) {"] ++ arms.map ("    " ++ ·) ++ ["}"])],
    -- `self` を判別する
    written "place_self" ["Sign s = Sign::Plus;", "s.show();", "s = Sign::Minus;", "s.show();", "Figure f = Figure::Circle(4);", "f.show();", "f = Figure::Dot;", "f.show();"] ["plus", "minus", "circle 4", "dot"]
      ["enum Sign { Plus, Minus }", fn "impl Sign" ["void show() {", "    match (self) {", "        Sign::Plus => println(\"plus\"),", "        Sign::Minus => println(\"minus\"),", "    }", "}"],
        "enum Figure { Circle(int), Dot }", fn "impl Figure" ["void show() {", "    match (self) {", "        Figure::Circle(r) => println(\"circle {r}\"),", "        Figure::Dot => println(\"dot\"),", "    }", "}"]],
    written "place_constructor" ["Meter a(1);", "Meter b(9);", "println(\"{a.n} {b.n}\");"] ["one", "large 9", "101 109"]
      [limit, "struct Meter { int n; }", fn "impl Meter" (["self(int k) {", "    match (k) {"] ++ arms.map ("    " ++ ·) ++ ["    self.n = k + 100;", "}"])],
    written "place_destructor" ["{", "    Handle a = Handle { n: 1 };", "    Handle b = Handle { n: 9 };", "    println(\"body\");", "}", "println(\"after\");"] ["body", "large 9", "one", "after"]
      [limit, "struct Handle { int n; }", fn "impl Handle" (["~self() {", "    match (self.n) {"] ++ arms.map ("    " ++ ·) ++ ["}"])],
    -- ジェネリック関数（型引数ごとに、別の関数になる）
    written "place_generic" ["Option<int> a = Option::Some(5);", "Option<string> b = Option::Some(\"text\");", "Option<int> c = Option::None;", "int one = 1;", "string two = \"two\";", "println(\"{choose(a, one)} {choose(b, two)} {choose(c, one)}\");"] ["5 text 1"]
      [fn "<T> T choose(Option<T> o, T other)" ["match (o) {", "    Option::Some(v) => { return v; }", "    Option::None => { return other; }", "}"]],
    written "place_main" (["int k = 3;", "match (k) {"] ++ arms ++ ["match (k + 4) {"] ++ arms) ["v 3", "large 7"] [limit] ]

end CmVerify.Items.Cm.Flow04
