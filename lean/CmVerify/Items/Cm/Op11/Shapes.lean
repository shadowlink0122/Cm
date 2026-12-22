import CmVerify.Items.Cm.Op11.Types
import CmVerify.Str

/-!
# CM-OP-11 の関数の形

`&&`、`||`、三項演算子の式を返す関数の形を並べる。
形は、ソースに書く式（`src`）と、括弧を全て補った意味（`meaning`）の組である。
意味は、`docs/design/cm_grammar.md` の「演算子の優先順位（低→高）」の規則で、ソースの式から読み取ったものを書く。

- `logical_or_expr ::= logical_or_expr '||' logical_and_expr`: `||` は `&&` より弱く、左から順に結び付く
- `logical_and_expr ::= logical_and_expr '&&' inclusive_or_expr`: `&&` は比較と等価より弱く、左から順に結び付く
- `conditional_expr ::= logical_or_expr '?' expression ':' conditional_expr`: 三項演算子は `||` より弱く、偽の枝は右へ結び付く

形は、次の種類に分ける。

- 式を1つだけ返す形（`logicShapes`、`boolTernaryShapes`、`selectShapes`、`compareShapes`、`mixedShapes`）
  - `src` と `meaning` が同じ式であることを、`meaning` から要る括弧だけを付けて作った式と比べて確かめる（このファイルの末尾）
- 被演算子、条件、枝を、変数でない場所から読む形（`placeShapes`）
- 式の値を、いろいろな場所で使う形（`useShapes`）
- 被演算子、条件、枝が、関数かメソッドの呼び出しである形（`callShapes`）
- 真の枝が、識別子でもリテラルでもない字句で始まる形（`branchShapes`）

後の4種類は、関数の本体（`body`）を持ち、`meaning` は関数の戻り値を仮引数で表したものである。
-/

namespace CmVerify.Items.Cm.Op11

open CmVerify.Gen
open CmVerify.Spec

/-- 仮引数と戻り値の種類 -/
inductive Kind where
  /-- `bool` -/
  | cond
  /-- 形に当てはめる値の型 -/
  | val
  deriving Repr, BEq, Inhabited

/-- 関数の形 -/
structure Shape where
  /-- 関数の名前から、型を除いた部分 -/
  stem : String
  /-- 仮引数の名前と種類 -/
  params : List (String × Kind)
  /-- 戻り値の種類 -/
  ret : Kind
  /-- 確かめる式（`body` が無ければ、`return` に書く式） -/
  src : String
  /-- 戻り値の意味（括弧を全て補った形） -/
  meaning : Term
  /-- 当てはめる値の型 -/
  tys : List ValTy
  /-- 全ての入力についての証明の対象にするかどうか -/
  proved : Bool := true
  /-- 証明の対象にする型（`none` なら、当てはめる型のうち、浮動小数でないもの全て） -/
  proofTys : Option (List ValTy) := none
  /-- 関数より前に置く宣言 -/
  extra : List String := []
  /-- 関数の本体（`none` なら `return <src>;`） -/
  body : Option String := none
  deriving Inhabited

/-- `bool` の仮引数の並び -/
def conds (names : List String) : List (String × Kind) := names.map (·, Kind.cond)

/-- 値の型の仮引数の並び -/
def vals (names : List String) : List (String × Kind) := names.map (·, Kind.val)

/-- 式の種類（種類が合わない式は `none`） -/
def kindOf (params : List (String × Kind)) : Term → Option Kind
  | .var n => params.lookup n
  | .tt | .ff => some .cond
  | .num _ => some .val
  | .not a => if kindOf params a == some .cond then some .cond else none
  | .and a b | .or a b | .same _ a b =>
    if kindOf params a == some .cond && kindOf params b == some .cond then some .cond else none
  | .cmp _ a b => if kindOf params a == some .val && kindOf params b == some .val then some .cond else none
  | .cond c a b =>
    if kindOf params c == some .cond && kindOf params a == kindOf params b then kindOf params a else none

/-- 名前を付けた `bool` の定数（`const` の被演算子と条件に使う） -/
def boolConsts : List String := ["const bool K_T = true;", "const bool K_F = false;"]

/-- 名前を付けた `bool` の定数と、その値のリテラル -/
def boolConstNames : List (String × String) := [("K_T", "true"), ("K_F", "false")]

section
-- 意味を書くための変数
private def a := Term.var "a"
private def b := Term.var "b"
private def c := Term.var "c"
private def d := Term.var "d"
private def e := Term.var "e"
private def f := Term.var "f"
private def g := Term.var "g"
private def h := Term.var "h"
private def p := Term.var "p"
private def q := Term.var "q"
private def x := Term.var "x"
private def y := Term.var "y"
private def z := Term.var "z"
private def w := Term.var "w"
private def lo := Term.var "lo"
private def hi := Term.var "hi"

/-- `bool` の仮引数だけの形を作る -/
private def onBool (stem : String) (names : List String) (src : String) (meaning : Term) : Shape :=
  { stem, params := conds names, ret := .cond, src, meaning, tys := [.bool] }

/-- `bool` の被演算子だけの `&&` と `||` の形 -/
def logicShapes : List Shape := [
  -- 真理値表
  onBool "and" ["a", "b"] "a && b" (.and a b),
  onBool "or" ["a", "b"] "a || b" (.or a b),
  -- 3つ以上をつないだ式（左から順に結び付く）
  onBool "and3" ["a", "b", "c"] "a && b && c" (.and (.and a b) c),
  onBool "or3" ["a", "b", "c"] "a || b || c" (.or (.or a b) c),
  onBool "and4" ["a", "b", "c", "d"] "a && b && c && d" (.and (.and (.and a b) c) d),
  onBool "or4" ["a", "b", "c", "d"] "a || b || c || d" (.or (.or (.or a b) c) d),
  onBool "and8" ["a", "b", "c", "d", "e", "f", "g", "h"] "a && b && c && d && e && f && g && h"
    (.and (.and (.and (.and (.and (.and (.and a b) c) d) e) f) g) h),
  -- `-O3` のIRに `freeze` 命令が現れ、IRを読む部分が扱えないので、証明の対象にしない
  { onBool "or8" ["a", "b", "c", "d", "e", "f", "g", "h"] "a || b || c || d || e || f || g || h"
      (.or (.or (.or (.or (.or (.or (.or a b) c) d) e) f) g) h) with proved := false },
  -- `&&` は `||` より先に結び付く
  onBool "or_and" ["a", "b", "c"] "a || b && c" (.or a (.and b c)),
  onBool "and_or" ["a", "b", "c"] "a && b || c" (.or (.and a b) c),
  onBool "and_or_and" ["a", "b", "c", "d"] "a && b || c && d" (.or (.and a b) (.and c d)),
  onBool "or_and_or" ["a", "b", "c", "d"] "a || b && c || d" (.or (.or a (.and b c)) d),
  -- 括弧
  onBool "paren_or_and" ["a", "b", "c"] "(a || b) && c" (.and (.or a b) c),
  onBool "and_paren_or" ["a", "b", "c"] "a && (b || c)" (.and a (.or b c)),
  onBool "paren_or_and_paren_or" ["a", "b", "c", "d"] "(a || b) && (c || d)" (.and (.or a b) (.or c d)),
  onBool "and_paren_and" ["a", "b", "c"] "a && (b && c)" (.and a (.and b c)),
  onBool "or_paren_or" ["a", "b", "c"] "a || (b || c)" (.or a (.or b c)),
  -- `!` は `&&` と `||` より先に結び付く
  onBool "not_and" ["a", "b"] "!a && b" (.and (.not a) b),
  onBool "not_or" ["a", "b"] "!a || b" (.or (.not a) b),
  onBool "and_not" ["a", "b"] "a && !b" (.and a (.not b)),
  onBool "or_not" ["a", "b"] "a || !b" (.or a (.not b)),
  onBool "not_paren_and" ["a", "b"] "!(a && b)" (.not (.and a b)),
  onBool "not_paren_or" ["a", "b"] "!(a || b)" (.not (.or a b)),
  -- `==` と `!=` は `&&` と `||` より先に結び付く
  onBool "eq_and" ["a", "b", "c"] "a == b && c" (.and (.same false a b) c),
  onBool "and_eq" ["a", "b", "c"] "a && b == c" (.and a (.same false b c)),
  onBool "ne_or" ["a", "b", "c"] "a != b || c" (.or (.same true a b) c),
  onBool "or_ne" ["a", "b", "c"] "a || b != c" (.or a (.same true b c)),
  -- 同じ変数を2回使う式
  onBool "and_self" ["a"] "a && a" (.and a a),
  onBool "or_self" ["a"] "a || a" (.or a a),
  onBool "and_not_self" ["a"] "a && !a" (.and a (.not a)),
  onBool "or_not_self" ["a"] "a || !a" (.or a (.not a)) ]

/-- `bool` の値だけの三項演算子と、`&&` や `||` を組み合わせた形 -/
def boolTernaryShapes : List Shape := [
  -- 条件を括弧で囲んだ三項演算子（偽の枝が右へ結び付く形と、値が分かれる）
  onBool "paren_cond" ["a", "b", "c", "d", "e"] "(a ? b : c) ? d : e" (.cond (.cond a b c) d e),
  -- 偽の枝には、`||` と `&&` の式を括弧なしで書ける
  onBool "cond_or" ["a", "b", "c", "d"] "a ? b : c || d" (.cond a b (.or c d)),
  onBool "cond_and" ["a", "b", "c", "d"] "a ? b : c && d" (.cond a b (.and c d)),
  -- 真の枝には、全ての式を括弧なしで書ける
  onBool "cond_then_or" ["a", "b", "c", "d"] "a ? b || c : d" (.cond a (.or b c) d),
  onBool "cond_then_and" ["a", "b", "c", "d"] "a ? b && c : d" (.cond a (.and b c) d),
  onBool "cond_then_not" ["c", "a", "b"] "c ? !a : b" (.cond c (.not a) b),
  -- 三項演算子を `&&` と `||` の被演算子にするときは、括弧で囲む
  onBool "paren_cond_and" ["a", "b", "c", "d"] "(a ? b : c) && d" (.and (.cond a b c) d),
  onBool "or_paren_cond" ["a", "b", "c", "d"] "a || (b ? c : d)" (.or a (.cond b c d)),
  -- 枝がリテラルの三項演算子
  onBool "to_bool" ["c"] "c ? true : false" (.cond c .tt .ff),
  onBool "to_not" ["c"] "c ? false : true" (.cond c .ff .tt),
  onBool "cond_else_false" ["a", "b"] "a ? b : false" (.cond a b .ff),
  onBool "cond_then_true" ["a", "b"] "a ? true : b" (.cond a .tt b) ]

/-- 値を選ぶ三項演算子の形（条件は `bool` の変数と、その `&&`、`||`、`!`） -/
def selectShapes : List Shape := [
  { stem := "select", params := conds ["c"] ++ vals ["a", "b"], ret := .val, src := "c ? a : b"
    meaning := .cond c a b, tys := ValTy.all },
  -- 入れ子（偽の枝は右へ結び付く）
  { stem := "nest_else", params := conds ["c", "d"] ++ vals ["x", "y", "z"], ret := .val, src := "c ? x : d ? y : z"
    meaning := .cond c x (.cond d y z), tys := ValTy.all },
  { stem := "nest_then", params := conds ["c", "d"] ++ vals ["x", "y", "z"], ret := .val, src := "c ? d ? x : y : z"
    meaning := .cond c (.cond d x y) z, tys := [.bool, .int .int] },
  { stem := "nest_both", params := conds ["c", "d", "e"] ++ vals ["x", "y", "z", "w"], ret := .val
    src := "c ? d ? x : y : e ? z : w", meaning := .cond c (.cond d x y) (.cond e z w), tys := [.bool, .int .int] },
  { stem := "chain3", params := conds ["c", "d", "e"] ++ vals ["x", "y", "z", "w"], ret := .val
    src := "c ? x : d ? y : e ? z : w", meaning := .cond c x (.cond d y (.cond e z w)), tys := [.bool, .int .int] },
  -- 条件が `&&`、`||`、`!` の式（三項演算子より先に結び付く）
  { stem := "select_and", params := conds ["p", "q"] ++ vals ["a", "b"], ret := .val, src := "p && q ? a : b"
    meaning := .cond (.and p q) a b, tys := [.bool, .int .int] },
  { stem := "select_or", params := conds ["p", "q"] ++ vals ["a", "b"], ret := .val, src := "p || q ? a : b"
    meaning := .cond (.or p q) a b, tys := [.bool, .int .int] },
  { stem := "select_not", params := conds ["c"] ++ vals ["a", "b"], ret := .val, src := "!c ? a : b"
    meaning := .cond (.not c) a b, tys := [.bool, .int .int] } ]

/-- 比較の式を被演算子と条件にした形 -/
def compareShapes : List Shape := [
  { stem := "and_range", params := vals ["x", "lo", "hi"], ret := .cond, src := "x > lo && x < hi"
    meaning := .and (.cmp .gt x lo) (.cmp .lt x hi), tys := ValTy.ordered },
  { stem := "or_range", params := vals ["x", "lo", "hi"], ret := .cond, src := "x < lo || x > hi"
    meaning := .or (.cmp .lt x lo) (.cmp .gt x hi), tys := ValTy.ordered },
  { stem := "pick_gt", params := vals ["x", "y", "a", "b"], ret := .val, src := "x > y ? a : b"
    meaning := .cond (.cmp .gt x y) a b, tys := ValTy.ordered },
  { stem := "between", params := vals ["x", "lo", "hi"], ret := .cond, src := "x >= lo && x <= hi"
    meaning := .and (.cmp .ge x lo) (.cmp .le x hi), tys := [.int .int] },
  { stem := "eq_or", params := vals ["x", "a", "b"], ret := .cond, src := "x == a || x == b"
    meaning := .or (.cmp .eq x a) (.cmp .eq x b), tys := [.int .int] },
  { stem := "ne_and", params := vals ["x", "a", "b"], ret := .cond, src := "x != a && x != b"
    meaning := .and (.cmp .ne x a) (.cmp .ne x b), tys := [.int .int] },
  { stem := "select_range", params := vals ["x", "lo", "hi", "a", "b"], ret := .val, src := "x > lo && x < hi ? a : b"
    meaning := .cond (.and (.cmp .gt x lo) (.cmp .lt x hi)) a b, tys := [.int .int] },
  -- チュートリアルの「三項演算子」の例（括弧つき）と、括弧を省いた形
  { stem := "sign", params := vals ["x"], ret := .val, src := "(x > 0) ? 1 : (x < 0) ? -1 : 0"
    meaning := .cond (.cmp .gt x (.num 0)) (.num 1) (.cond (.cmp .lt x (.num 0)) (.num (-1)) (.num 0)), tys := [.int .int] },
  { stem := "sign_plain", params := vals ["x"], ret := .val, src := "x > 0 ? 1 : x < 0 ? -1 : 0"
    meaning := .cond (.cmp .gt x (.num 0)) (.num 1) (.cond (.cmp .lt x (.num 0)) (.num (-1)) (.num 0)), tys := [.int .int] },
  -- 大きい方、小さい方を選ぶ形と、範囲に収める形は、`-O3` のIRが `llvm.smax` と `llvm.smin` の呼び出しになり、IRを読む部分が扱えない
  { stem := "max", params := vals ["a", "b"], ret := .val, src := "(a > b) ? a : b"
    meaning := .cond (.cmp .gt a b) a b, tys := [.int .int], proved := false },
  { stem := "min", params := vals ["a", "b"], ret := .val, src := "a < b ? a : b"
    meaning := .cond (.cmp .lt a b) a b, tys := [.int .int], proved := false },
  { stem := "clamp", params := vals ["x", "lo", "hi"], ret := .val, src := "x < lo ? lo : x > hi ? hi : x"
    meaning := .cond (.cmp .lt x lo) lo (.cond (.cmp .gt x hi) hi x), tys := [.int .int], proved := false } ]

/--
被演算子、条件、枝の一部が定数の形（リテラルと、名前を付けた `const`）。
名前を付けた `const` を読む形は、`-O0` のIRがグローバル変数からの `load` になり、IRを読む部分が扱えないので、証明の対象にしない。
-/
def mixedShapes : List Shape :=
  let named := fun (sh : Shape) => { sh with extra := boolConsts, proved := false }
  [ onBool "and_true_left" ["x"] "true && x" (.and .tt x),
    onBool "and_true_right" ["x"] "x && true" (.and x .tt),
    onBool "and_false_left" ["x"] "false && x" (.and .ff x),
    onBool "and_false_right" ["x"] "x && false" (.and x .ff),
    onBool "or_true_left" ["x"] "true || x" (.or .tt x),
    onBool "or_true_right" ["x"] "x || true" (.or x .tt),
    onBool "or_false_left" ["x"] "false || x" (.or .ff x),
    onBool "or_false_right" ["x"] "x || false" (.or x .ff),
    named (onBool "and_const_left" ["x"] "K_T && x" (.and .tt x)),
    named (onBool "and_const_right" ["x"] "x && K_F" (.and x .ff)),
    named (onBool "or_const_left" ["x"] "K_F || x" (.or .ff x)),
    named (onBool "or_const_right" ["x"] "x || K_T" (.or x .tt)),
    -- 条件が定数の三項演算子
    { stem := "select_true", params := vals ["a", "b"], ret := .val, src := "true ? a : b"
      meaning := .cond .tt a b, tys := ValTy.all, proofTys := some [.bool, .int .int] },
    { stem := "select_false", params := vals ["a", "b"], ret := .val, src := "false ? a : b"
      meaning := .cond .ff a b, tys := ValTy.all, proofTys := some [.bool, .int .int] },
    named { stem := "select_const_true", params := vals ["a", "b"], ret := .val, src := "K_T ? a : b"
            meaning := .cond .tt a b, tys := [.int .int] },
    named { stem := "select_const_false", params := vals ["a", "b"], ret := .val, src := "K_F ? a : b"
            meaning := .cond .ff a b, tys := [.int .int] },
    { stem := "select_cmp_true", params := vals ["a", "b"], ret := .val, src := "1 < 2 ? a : b"
      meaning := .cond (.cmp .lt (.num 1) (.num 2)) a b, tys := [.int .int] },
    { stem := "select_cmp_false", params := vals ["a", "b"], ret := .val, src := "2 < 1 ? a : b"
      meaning := .cond (.cmp .lt (.num 2) (.num 1)) a b, tys := [.int .int] },
    -- 枝がリテラルの三項演算子
    { stem := "pick_lit", params := conds ["c"], ret := .val, src := "c ? 7 : 8"
      meaning := .cond c (.num 7) (.num 8), tys := [.int .int] },
    { stem := "pick_neg_lit", params := conds ["c"] ++ vals ["a"], ret := .val, src := "c ? -1 : a"
      meaning := .cond c (.num (-1)) a, tys := [.int .int] },
    { stem := "pick_paren", params := conds ["c"] ++ vals ["a", "b"], ret := .val, src := "c ? (a) : (b)"
      meaning := .cond c a b, tys := [.int .int] } ]

/-- `bool` の仮引数だけで、本体を持つ形を作る -/
private def bodyBool (stem : String) (names : List String) (src body : String) (meaning : Term)
    (extra : List String := []) (proved : Bool := false) : Shape :=
  { stem, params := conds names, ret := .cond, src, meaning, tys := [.bool], proved, extra, body := some body }

/-- 条件と、`int` の値2つを受けて、本体を持つ形を作る -/
private def bodyInt (stem : String) (src body : String) (meaning : Term) (extra : List String := [])
    (proved : Bool := false) : Shape :=
  { stem, params := conds ["c"] ++ vals ["a", "b"], ret := .val, src, meaning, tys := [.int .int], proved
    extra, body := some body }

/-- 間に別の値を挟んだ `bool` のフィールド -/
private def flagsDecl : String := "struct Flags { bool p; tiny pad; bool q; }"

/-- `int` のフィールド2つ -/
private def pairDecl : String := "struct Pair { int x; int y; }"

/--
被演算子、条件、枝を、変数でない場所（グローバル変数、フィールド、配列の要素、ポインタの指す先）から読む形。
IRが、グローバル変数、構造体、配列、ポインタを通した読み書きになり、IRを読む部分が扱えないので、証明の対象にしない。
-/
def placeShapes : List Shape := [
  bodyBool "and_global" ["a", "b"] "g_and_p && g_and_q" "g_and_p = a; g_and_q = b; return g_and_p && g_and_q;" (.and a b)
    ["bool g_and_p = false;", "bool g_and_q = false;"],
  bodyBool "or_global" ["a", "b"] "g_or_p || g_or_q" "g_or_p = a; g_or_q = b; return g_or_p || g_or_q;" (.or a b)
    ["bool g_or_p = false;", "bool g_or_q = false;"],
  bodyBool "and_field" ["a", "b"] "f.p && f.q" "Flags f = Flags { p: a, pad: 7, q: b }; return f.p && f.q;" (.and a b) [flagsDecl],
  bodyBool "or_field" ["a", "b"] "f.p || f.q" "Flags f = Flags { p: a, pad: 7, q: b }; return f.p || f.q;" (.or a b) [flagsDecl],
  bodyBool "and_elem" ["a", "b"] "xs[0] && xs[2]" "bool[3] xs = [a, true, b]; return xs[0] && xs[2];" (.and a b),
  bodyBool "or_elem" ["a", "b"] "xs[0] || xs[2]" "bool[3] xs = [a, false, b]; return xs[0] || xs[2];" (.or a b),
  bodyBool "and_ptr" ["a", "b"] "*p && *q" "bool u = a; bool v = b; bool* p = &u; bool* q = &v; return *p && *q;" (.and a b),
  bodyBool "or_ptr" ["a", "b"] "*p || *q" "bool u = a; bool v = b; bool* p = &u; bool* q = &v; return *p || *q;" (.or a b),
  bodyInt "cond_global" "g_cond ? a : b" "g_cond = c; return g_cond ? a : b;" (.cond c a b) ["bool g_cond = false;"],
  bodyInt "cond_field" "f.p ? a : b" "Flags f = Flags { p: c, pad: 7, q: !c }; return f.p ? a : b;" (.cond c a b) [flagsDecl],
  bodyInt "cond_elem" "xs[1] ? a : b" "bool[2] xs = [!c, c]; return xs[1] ? a : b;" (.cond c a b),
  bodyInt "cond_ptr" "*p ? a : b" "bool k = c; bool* p = &k; return *p ? a : b;" (.cond c a b),
  bodyInt "branch_global" "c ? g_branch_a : g_branch_b"
    "g_branch_a = a; g_branch_b = b; return c ? g_branch_a : g_branch_b;" (.cond c a b)
    ["int g_branch_a = 0;", "int g_branch_b = 0;"],
  bodyInt "branch_field" "c ? s.x : s.y" "Pair s = Pair { x: a, y: b }; return c ? s.x : s.y;" (.cond c a b) [pairDecl],
  bodyInt "branch_elem" "c ? xs[0] : xs[1]" "int[2] xs = [a, b]; return c ? xs[0] : xs[1];" (.cond c a b),
  bodyInt "branch_ptr" "c ? (*p) : (*q)" "int u = a; int v = b; int* p = &u; int* q = &v; return c ? (*p) : (*q);" (.cond c a b) ]

/--
式の値を、いろいろな場所で使う形。
IRが、整数の演算、分岐、同じプログラムの関数の呼び出しだけになる形は、証明の対象にする（`proved := true`）。
構造体、配列、ポインタ、グローバル変数、ループを使う形は、IRを読む部分が扱えないので、実行の照合だけで確かめる。
-/
def useShapes : List Shape := [
  -- `&&` と `||` の値
  bodyBool "use_init_and" ["a", "b"] "a && b" "bool r = a && b; return r;" (.and a b) (proved := true),
  bodyBool "use_assign_or" ["a", "b"] "a || b" "bool r = false; r = a || b; return r;" (.or a b) (proved := true),
  bodyBool "use_arg_and" ["a", "b"] "a && b" "return id_bool(a && b);" (.and a b) ["bool id_bool(bool v) { return v; }"] (proved := true),
  bodyBool "use_if_and" ["a", "b"] "a && b" "if (a && b) { return true; } return false;" (.and a b) (proved := true),
  bodyBool "use_if_or" ["a", "b"] "a || b" "if (a || b) { return true; } return false;" (.or a b) (proved := true),
  bodyBool "use_if_not_and" ["a", "b"] "!(a && b)" "if (!(a && b)) { return true; } return false;" (.not (.and a b)) (proved := true),
  bodyBool "use_while_and" ["a", "b"] "a && b && !hit" "bool hit = false; while (a && b && !hit) { hit = true; } return hit;" (.and a b),
  bodyBool "use_for_or" ["a", "b"] "(a || b) && i < 1"
    "bool hit = false; for (int i = 0; (a || b) && i < 1; i++) { hit = true; } return hit;" (.or a b),
  bodyBool "use_field_and" ["a", "b"] "a && b" "Flag s = Flag { v: a && b }; return s.v;" (.and a b) ["struct Flag { bool v; }"],
  bodyBool "use_elem_or" ["a", "b"] "a || b" "bool[2] xs = [a || b, false]; return xs[0];" (.or a b),
  bodyBool "use_global_and" ["a", "b"] "a && b" "g_use_and = a && b; return g_use_and;" (.and a b) ["bool g_use_and = false;"],
  bodyBool "use_eq_and" ["a", "b", "c"] "(a && b) == c" "return (a && b) == c;" (.same false (.and a b) c) (proved := true),
  bodyBool "use_if_cond" ["c", "p", "q"] "c ? p : q" "if (c ? p : q) { return true; } return false;" (.cond c p q) (proved := true),
  -- 三項演算子の値
  bodyInt "use_init" "c ? a : b" "int r = c ? a : b; return r;" (.cond c a b) (proved := true),
  bodyInt "use_assign" "c ? a : b" "int r = 0; r = c ? a : b; return r;" (.cond c a b) (proved := true),
  bodyInt "use_xor_assign" "c ? a : b" "int r = 0; r ^= c ? a : b; return r;" (.cond c a b) (proved := true),
  bodyInt "use_const" "c ? a : b" "const int m = c ? a : b; return m;" (.cond c a b) (proved := true),
  bodyInt "use_arg" "c ? a : b" "return id_int(c ? a : b);" (.cond c a b) ["int id_int(int v) { return v; }"] (proved := true),
  bodyInt "use_operand" "(c ? a : b)" "return (c ? a : b) ^ 0;" (.cond c a b) (proved := true),
  bodyInt "use_index" "c ? 0 : 1" "int[2] xs = [a, b]; return xs[c ? 0 : 1];" (.cond c a b),
  bodyInt "use_field_init" "c ? a : b" "Pair s = Pair { x: c ? a : b, y: 0 }; return s.x;" (.cond c a b) [pairDecl],
  bodyInt "use_elem_init" "c ? a : b" "int[2] xs = [c ? a : b, 0]; return xs[0];" (.cond c a b),
  bodyInt "use_global_store" "c ? a : b" "g_use = c ? a : b; return g_use;" (.cond c a b) ["int g_use = 0;"],
  bodyInt "use_ptr_store" "c ? a : b" "int r = 0; int* p = &r; *p = c ? a : b; return r;" (.cond c a b),
  bodyInt "use_field_store" "c ? a : b" "Pair s = Pair { x: 0, y: 0 }; s.y = c ? a : b; return s.y;" (.cond c a b) [pairDecl],
  bodyInt "use_elem_store" "c ? a : b" "int[2] xs = [0, 0]; xs[1] = c ? a : b; return xs[1];" (.cond c a b),
  bodyInt "use_member" "(c ? s : t).x"
    "Pair s = Pair { x: a, y: 0 }; Pair t = Pair { x: b, y: 0 }; return (c ? s : t).x;" (.cond c a b) [pairDecl],
  bodyInt "use_index_of" "(c ? xs : ys)[0]" "int[2] xs = [a, 0]; int[2] ys = [b, 0]; return (c ? xs : ys)[0];" (.cond c a b),
  bodyInt "use_deref_of" "*(c ? p : q)" "int u = a; int v = b; int* p = &u; int* q = &v; return *(c ? p : q);" (.cond c a b),
  bodyInt "use_switch" "c ? 1 : 2"
    "switch (c ? 1 : 2) { case (1) { return a; } case (2) { return b; } else { return -1; } } return -2;" (.cond c a b) (proved := true),
  bodyInt "use_match_stmt" "c ? 1 : 2"
    "int r = 0; match (c ? 1 : 2) { 1 => { r = a; } 2 => { r = b; } _ => { r = -1; } } return r;" (.cond c a b) (proved := true),
  bodyInt "use_match_expr" "c ? 1 : 2" "return match (c ? 1 : 2) { 1 => a, 2 => b, _ => -1, };" (.cond c a b),
  bodyInt "use_lambda" "k ? u : v"
    "int*(bool, int, int) pick = (bool k, int u, int v) => k ? u : v; return pick(c, a, b);" (.cond c a b) (proved := true) ]

/-- 正の数かどうかを返す関数 -/
private def isPosDecl : String := "bool is_pos(int v) { return v > 0; }"

/-- 真偽と数を持つ構造体と、それを読むメソッド -/
private def gateDecls : List String := [
  "struct Gate { bool open; int level; }",
  "impl Gate { bool is_open() { return self.open; } int get() { return self.level; } }" ]

/--
被演算子、条件、枝が、関数かメソッドの呼び出しである形（呼び出す関数は、副作用を持たない）。
関数の呼び出しだけの形は、証明の対象にする。
メソッドの呼び出しの形は、IRが構造体を通した読み書きになり、IRを読む部分が扱えないので、実行の照合だけで確かめる。
-/
def callShapes : List Shape := [
  { stem := "and_call", params := vals ["x", "y"], ret := .cond, src := "is_pos(x) && is_pos(y)"
    meaning := .and (.cmp .gt x (.num 0)) (.cmp .gt y (.num 0)), tys := [.int .int], extra := [isPosDecl]
    body := some "return is_pos(x) && is_pos(y);" },
  { stem := "or_call", params := vals ["x", "y"], ret := .cond, src := "is_pos(x) || is_pos(y)"
    meaning := .or (.cmp .gt x (.num 0)) (.cmp .gt y (.num 0)), tys := [.int .int], extra := [isPosDecl]
    body := some "return is_pos(x) || is_pos(y);" },
  { stem := "cond_call", params := vals ["x", "a", "b"], ret := .val, src := "is_pos(x) ? a : b"
    meaning := .cond (.cmp .gt x (.num 0)) a b, tys := [.int .int], extra := [isPosDecl]
    body := some "return is_pos(x) ? a : b;" },
  bodyInt "branch_call" "c ? id_int(a) : id_int(b)" "return c ? id_int(a) : id_int(b);" (.cond c a b)
    ["int id_int(int v) { return v; }"] (proved := true),
  bodyBool "and_method" ["a", "b"] "g.is_open() && h.is_open()"
    "Gate g = Gate { open: a, level: 1 }; Gate h = Gate { open: b, level: 2 }; return g.is_open() && h.is_open();" (.and a b) gateDecls,
  bodyBool "or_method" ["a", "b"] "g.is_open() || h.is_open()"
    "Gate g = Gate { open: a, level: 1 }; Gate h = Gate { open: b, level: 2 }; return g.is_open() || h.is_open();" (.or a b) gateDecls,
  bodyInt "cond_method" "g.is_open() ? a : b" "Gate g = Gate { open: c, level: 0 }; return g.is_open() ? a : b;" (.cond c a b) gateDecls,
  bodyInt "branch_method" "c ? g.get() : h.get()"
    "Gate g = Gate { open: true, level: a }; Gate h = Gate { open: false, level: b }; return c ? g.get() : h.get();" (.cond c a b) gateDecls ]

/--
真の枝が、識別子でもリテラルでもない字句（`*`、`&`、`self`）で始まる形と、それを括弧で囲んだ形、偽の枝に書いた形。
`conditional_expr` の真の枝は `expression` なので、括弧が無くても書ける。
-/
def branchShapes : List Shape :=
  let box := fun (name method expr : String) => [
    s!"struct {name} \{ int v; }",
    s!"impl {name} \{ int {method}(bool c, int b) \{ return {expr}; } }" ]
  [ bodyInt "then_deref" "c ? *p : b" "int u = a; int* p = &u; return c ? *p : b;" (.cond c a b),
    bodyInt "then_paren_deref" "c ? (*p) : b" "int u = a; int* p = &u; return c ? (*p) : b;" (.cond c a b),
    bodyInt "else_deref" "c ? b : *p" "int u = a; int* p = &u; return c ? b : *p;" (.cond c b a),
    bodyInt "then_addr" "c ? &u : &v" "int u = a; int v = b; int* r = c ? &u : &v; return *r;" (.cond c a b),
    bodyInt "then_paren_addr" "c ? (&u) : (&v)" "int u = a; int v = b; int* r = c ? (&u) : (&v); return *r;" (.cond c a b),
    bodyInt "else_addr" "c ? p : &v" "int u = a; int v = b; int* p = &u; int* r = c ? p : &v; return *r;" (.cond c a b),
    bodyInt "then_self" "c ? self.v : b" "BoxThen k = BoxThen { v: a }; return k.pick(c, b);" (.cond c a b)
      (box "BoxThen" "pick" "c ? self.v : b"),
    bodyInt "then_paren_self" "c ? (self.v) : b" "BoxParen k = BoxParen { v: a }; return k.pick(c, b);" (.cond c a b)
      (box "BoxParen" "pick" "c ? (self.v) : b"),
    bodyInt "else_self" "c ? b : self.v" "BoxElse k = BoxElse { v: a }; return k.pick(c, b);" (.cond c b a)
      (box "BoxElse" "pick" "c ? b : self.v") ]

end

/-- 式を1つだけ返す形の全て -/
def pureShapes : List Shape := logicShapes ++ boolTernaryShapes ++ selectShapes ++ compareShapes ++ mixedShapes

/-- 本体を持つ形の全て -/
def bodyShapes : List Shape := placeShapes ++ useShapes ++ callShapes ++ branchShapes

/-- 形の全て -/
def shapes : List Shape := pureShapes ++ bodyShapes

/-- 名前で形を探す -/
def shapeOf (stem : String) : Shape := (shapes.find? (·.stem == stem)).getD default

/-- 括弧を除いた式 -/
def unparen (s : String) : String := String.ofList (s.toList.filter fun ch => ch != '(' && ch != ')')

-- 形の名前は重ならない
#guard (dedup (shapes.map (·.stem))).length == shapes.length
-- 意味に現れる変数は仮引数で、仮引数は全て意味に現れ、意味の種類は戻り値の種類に合う
#guard shapes.all fun sh => sh.meaning.vars.all fun v => (sh.params.map (·.1)).contains v
#guard shapes.all fun sh => sh.params.all fun (n, _) => sh.meaning.vars.contains n
#guard shapes.all fun sh => kindOf sh.params sh.meaning == some sh.ret
-- 仮引数の名前は、形の中で重ならない
#guard shapes.all fun sh => (dedup (sh.params.map (·.1))).length == sh.params.length
-- 式を1つだけ返す形は、本体を持たない
#guard pureShapes.all (·.body.isNone) && bodyShapes.all (·.body.isSome)
-- 式を1つだけ返す形のソースの式は、意味から要る括弧だけを付けて作った式と、括弧を除けば同じである（名前を付けた定数は、その値に読み替える）
#guard pureShapes.all fun sh => unparen (substitute sh.src boolConstNames) == unparen sh.meaning.source
-- 要らない括弧を書いた形は、次の3つだけである（他の形は、要る括弧だけを付けた式と完全に同じ）
#guard (pureShapes.filter fun sh => substitute sh.src boolConstNames != sh.meaning.source).map (·.stem) == ["sign", "max", "pick_paren"]
-- 本体を持つ形の本体には、確かめる式がある
#guard bodyShapes.all fun sh =>
  (sh.body.map fun b => Str.hasSub b sh.src || sh.extra.any (Str.hasSub · sh.src)).getD false
-- 本体を持つ形のうち、証明の対象にするのは、式の値を使う場所の形と、関数の呼び出しの形だけである
#guard (bodyShapes.filter (·.proved)).all fun sh => (useShapes ++ callShapes).any (·.stem == sh.stem)
#guard ((useShapes.filter (·.proved)).length, (callShapes.filter (·.proved)).map (·.stem)) ==
  (17, ["and_call", "or_call", "cond_call", "branch_call"])
-- 比較の式を含む形は、大小を比べられる型だけに当てはめる
#guard pureShapes.all fun sh => !(unparen sh.src).any (fun ch => ch == '<' || ch == '>') || sh.tys.all ValTy.ordered.contains
-- 整数のリテラルを含む形は、`int` だけに当てはめる
#guard pureShapes.all fun sh => !sh.src.any Char.isDigit || sh.tys == [.int .int]
-- 名前を付けた定数を使う形は、その宣言を持つ
#guard pureShapes.all fun sh => !(Str.hasSub sh.src "K_T" || Str.hasSub sh.src "K_F") || sh.extra == boolConsts

end CmVerify.Items.Cm.Op11
