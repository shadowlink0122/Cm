import CmVerify.Gen.Generic

/-!
# CM-GEN-01 の、関数の形と型引数の組の検査

ジェネリック関数の形ごとに、型引数を変えて呼び、型パラメータをその型に置き換えた関数と同じ結果になることを確かめる。
ジェネリック関数は、型パラメータの値の中身を見ないので、渡した値のどれが、どこへ届くかは、型引数によらない。

- `value`: 値をそのまま返す、2つ目を返す、条件で選ぶ
- `given`: 型引数を明示した呼び出し
- `pointer`: `T*` を通した読み書きと入れ替え
- `local`: `T` のローカル変数への複製、初期化子なしの `T` のローカル変数のゼロ値
- `relay`: 別のジェネリック関数の呼び出し（推論、明示、`T*`）、再帰、相互の再帰
- `array`: `T` の固定長配列
- `slice`: `T[]` の作成、受け渡し、添字、`for`-`in`
- `size`: `__sizeof__(T)` と `__sizeof__(T*)`
- `duo`: 2つの型パラメータと、ジェネリック構造体の戻り値
- `held`: インライン展開されない関数での受け渡し（`-O3` でも、引数と戻り値が呼び出しの規約どおりに渡る）

関数の宣言は、同じプログラムの全ての型引数で共有する（型ごとの特殊化が混ざらないことも、同時に確かめる）。
-/

namespace CmVerify.Items.Cm.Gen01

open CmVerify.Gen
open CmVerify.Gen.Generic

/-! ## ジェネリック関数 -/

def sameDecl : String := "<T> T same(T a) { return a; }"
def secondDecl : String := "<T> T second(T a, T b) { return b; }"
def pickDecl : String := fn "<T> T pick(bool c, T a, T b)" ["if (c) { return a; }", "return b;"]
def chooseDecl : String := "<T> T choose(bool c, T a, T b) { return c ? a : b; }"
def swapDecl : String := fn "<T> void swap_at(T* a, T* b)" ["T tmp = *a;", "*a = *b;", "*b = tmp;"]
def putDecl : String := "<T> void put(T* p, T v) { *p = v; }"
def getDecl : String := "<T> T get(T* p) { return *p; }"
def replaceDecl : String := fn "<T> T replace_at(T* p, T v)" ["T old = *p;", "*p = v;", "return old;"]
/-- 仮引数を書き換えても、先に複製したローカル変数は変わらない -/
def localDecl : String := fn "<T> T keep(T a, T b)" ["T t = a;", "a = b;", "b = t;", "return b;"]
def zeroDecl : String := fn "<T> T blank(T a)" ["T z;", "return z;"]
def relayDecl : String := "<T> T relay(T a, T b) { return second(a, same(b)); }"
def relayGivenDecl : String := "<T> T relay_given(T a, T b) { return second<T>(a, same<T>(b)); }"
def relayPointerDecl : String := fn "<T> void relay_swap(T* a, T* b)" ["swap_at(a, b);", "put(a, get(a));"]
def turnDecl : String := fn "<T> T turn(T a, T b, int n)" ["if (n == 0) { return a; }", "return turn(b, a, n - 1);"]
def pingDecl : String := fn "<T> T ping(T a, T b, int n)" ["if (n == 0) { return a; }", "return pong(b, a, n - 1);"]
def pongDecl : String := fn "<T> T pong(T a, T b, int n)" ["if (n == 0) { return b; }", "return ping(a, b, n - 1);"]
def arrayDecl : String := fn "<T> T nth_of(T a, T b, int i)" ["T[3] xs;", "xs[0] = a;", "xs[1] = b;", "xs[2] = a;", "xs[0] = xs[1];", "return xs[i];"]
def listDecl : String := fn "<T> T[] list_of(T a, T b)" ["T[] xs;", "xs.push(a);", "xs.push(b);", "xs.push(a);", "xs[0] = b;", "return xs;"]
def firstDecl : String := "<T> T first_of(T[] xs) { return xs[0]; }"
def atDecl : String := "<T> T at(T[] xs, int i) { return xs[i]; }"
def lastDecl : String := fn "<T> T last_of(T[] xs)" ["T r = xs[0];", "for (T x in xs) { r = x; }", "return r;"]
def countDecl : String := "<T> int count_of(T[] xs) { return xs.len() as int; }"
def relayListDecl : String := fn "<T> T relay_list(T a, T b)" ["T[] xs = list_of(a, b);", "return at(xs, count_of(xs) - 1);"]
def sizeDecl : String := "<T> ulong size_by(T a) { return __sizeof__(T); }"
def pointerSizeDecl : String := "<T> ulong pointer_size_by(T a) { return __sizeof__(T*); }"
def duoDecl : String := "struct Duo<A, B> { A left; B right; }"
def makeDuoDecl : String := fn "<A, B> Duo<A, B> make_duo(A a, B b)" ["Duo<A, B> d;", "d.left = a;", "d.right = b;", "return d;"]
def crossDecl : String := "<A, B> B cross(A a, B b) { return b; }"

/-- 自分を呼び直す回数（常に `0`） -/
def holdDecl : String := "int hold_left = 0;"
/-- 自分を呼び直す枝（通らない。自分を呼ぶ関数は、コンパイラがインライン展開しない） -/
def holdBranch (again : String) : String := "if (hold_left > 0) { hold_left = hold_left - 1; return " ++ again ++ "; }"
def heldDecl : String := fn "<T> T held(int before, T a, T b, long after)" [holdBranch "held(before, b, a, after)", "return b;"]
def heldWriteDecl : String := fn "<T> int held_put(T* p, T v, int n)" [holdBranch "held_put(p, v, n)", "*p = v;", "return n + 1;"]

/-! ## 検査 -/

/-- 値を1つずつ出力する文 -/
def showAll (k : Kind) (names : List String) : List String := names.map fun x => say (k.view x)

/-- 2つの値（リテラルで書いた値 `a` と、実行時に決まる値 `b`）を変数に入れる文 -/
def setup (k : Kind) : List String := [s!"{k.ty} a = {k.lit k.picks.1};", s!"{k.ty} b = {k.run k.picks.2};"]

/-- 検査を作る（`expect` の `true` は1つ目の値、`false` は2つ目の値） -/
def shapeCase (k : Kind) (name : String) (decls body : List String) (expect : List Bool) : ExecCase :=
  { name := s!"{name}_{k.tag}", decls := k.decls ++ decls, body := setup k ++ body
    expect := lines (expect.map fun first => k.shown (if first then k.picks.1 else k.picks.2)) }

def valueCase (k : Kind) : ExecCase :=
  shapeCase k "value" [sameDecl, secondDecl, pickDecl, chooseDecl] ([
    s!"{k.ty} r0 = same(a);", s!"{k.ty} r1 = same({k.run k.picks.2});", s!"{k.ty} r2 = second(a, b);", s!"{k.ty} r3 = second(b, a);",
    s!"{k.ty} r4 = pick(true, a, b);", s!"{k.ty} r5 = pick(false, a, b);", s!"{k.ty} r6 = choose(true, a, b);", s!"{k.ty} r7 = choose(false, a, b);"
    ] ++ showAll k ["r0", "r1", "r2", "r3", "r4", "r5", "r6", "r7"])
    [true, false, false, true, true, false, true, false]

/-- 型引数を明示した呼び出し（戻り値の型が `T`、仮引数の型が `T*`、`T` を返さない関数） -/
def givenCase (k : Kind) : ExecCase :=
  let c := shapeCase k "given" [sameDecl, secondDecl, putDecl, getDecl, sizeDecl] ([
    s!"{k.ty} r0 = same<{k.ty}>(b);", s!"{k.ty} r1 = second<{k.ty}>(b, a);", s!"put<{k.ty}>(&b, a);", s!"{k.ty} r2 = get<{k.ty}>(&b);",
    s!"ulong n = size_by<{k.ty}>(a);" ] ++ showAll k ["r0", "r1", "r2", "b"]) [false, true, true, true]
  { c with body := c.body ++ [say (hole "n")], expect := c.expect ++ lines [toString k.size] }

def pointerCase (k : Kind) : ExecCase :=
  shapeCase k "pointer" [swapDecl, putDecl, getDecl, replaceDecl] ([
    "swap_at(&a, &b);" ] ++ showAll k ["a", "b"] ++ [
    "put(&b, a);" ] ++ showAll k ["b"] ++ [
    s!"{k.ty} old = replace_at(&b, {k.run k.picks.1});", s!"{k.ty} now = get(&b);" ] ++ showAll k ["old", "now", "a"])
    [false, true, false, false, true, false]

def localCase (k : Kind) : ExecCase :=
  let c := shapeCase k "local" [localDecl, zeroDecl] ([
    s!"{k.ty} r0 = keep(a, b);", s!"{k.ty} r1 = keep(b, a);", s!"{k.ty} z = blank(b);" ] ++ showAll k ["r0", "r1", "a"]) [true, false, true]
  { c with body := c.body ++ [say (k.zero.1 "z")], expect := c.expect ++ lines [k.zero.2] }

def relayCase (k : Kind) : ExecCase :=
  shapeCase k "relay" [sameDecl, secondDecl, relayDecl, relayGivenDecl, swapDecl, putDecl, getDecl, relayPointerDecl, turnDecl, pingDecl, pongDecl] ([
    s!"{k.ty} r0 = relay(a, b);", s!"{k.ty} r1 = relay_given(b, a);", s!"{k.ty} r2 = turn(a, b, 3);", s!"{k.ty} r3 = turn(a, b, 4);",
    s!"{k.ty} r4 = ping(a, b, 1);", s!"{k.ty} r5 = ping(a, b, 2);", "relay_swap(&a, &b);" ] ++ showAll k ["r0", "r1", "r2", "r3", "r4", "r5", "a", "b"])
    -- `ping(a, b, 1)` は `pong(b, a, 0)` で `a`、`ping(a, b, 2)` は `ping(b, a, 0)` で `b` になる
    [false, true, false, true, true, false, false, true]

def arrayCase (k : Kind) : ExecCase :=
  shapeCase k "array" [arrayDecl] ([
    s!"{k.ty} r0 = nth_of(a, b, 0);", s!"{k.ty} r1 = nth_of(a, b, 1);", s!"{k.ty} r2 = nth_of(a, b, 2);" ] ++ showAll k ["r0", "r1", "r2"]) [false, false, true]

/-- `T[]` の変数の型（構造体のポインタと、入れ子の特殊化は、ローカル変数の宣言の書き方の検査ではないので、`auto` にする） -/
def listType (k : Kind) : String := if ["record_ref", "box_box"].contains k.tag then "auto" else (Spec.Generic.Ty.slice k.spec).text

def sliceCase (k : Kind) : ExecCase :=
  let c := shapeCase k "slice" [listDecl, firstDecl, atDecl, lastDecl, countDecl, relayListDecl] ([
    s!"{listType k} xs = list_of(a, b);", s!"{k.ty} r0 = first_of(xs);", s!"{k.ty} r1 = at(xs, 1);", s!"{k.ty} r2 = last_of(xs);",
    s!"{k.ty} r3 = relay_list(b, a);", "int n = count_of(xs);" ] ++ showAll k ["r0", "r1", "r2", "r3"]) [false, false, true, false]
  { c with body := c.body ++ [say (hole "n")], expect := c.expect ++ lines ["3"] }

def sizeCase (k : Kind) : ExecCase :=
  { name := s!"size_{k.tag}", decls := k.decls ++ [sizeDecl, pointerSizeDecl], body := setup k ++ [
      "ulong r0 = size_by(a);", "ulong r1 = pointer_size_by(b);", say "{r0} {r1}" ]
    expect := lines [s!"{k.size} 8"] }

/-- 2つの型パラメータ（もう片方は `tiny` と `long`） -/
def duoCase (k : Kind) : ExecCase :=
  { name := s!"duo_{k.tag}", decls := k.decls ++ [duoDecl, makeDuoDecl, crossDecl], body := setup k ++ [
      "tiny small = 5 as tiny;", "long wide = -5000000001;",
      s!"Duo<{k.ty}, tiny> p = make_duo(a, small);", s!"Duo<long, {k.ty}> q = make_duo(wide, b);",
      say (k.view "p.left" ++ " {p.right}"), say ("{q.left} " ++ k.view "q.right"),
      s!"{k.ty} r = cross(wide, a);", s!"long s = cross(b, wide);", say (k.view "r" ++ " {s}") ]
    expect := lines [s!"{k.shown k.picks.1} 5", s!"-5000000001 {k.shown k.picks.2}", s!"{k.shown k.picks.1} -5000000001"] }

def heldCase (k : Kind) : ExecCase :=
  let c := shapeCase k "held" [holdDecl, heldDecl, heldWriteDecl] ([
    s!"{k.ty} r0 = held(1, a, b, 2);", s!"{k.ty} r1 = held(3, b, a, 4);", "int n = held_put(&a, r0, 6);" ] ++ showAll k ["r0", "r1", "a", "b"]) [false, true, false, false]
  { c with body := c.body ++ [say (hole "n")], expect := c.expect ++ lines ["7"] }

/-- 1つの型引数の、全ての形の検査 -/
def allShapes (k : Kind) : List ExecCase :=
  [valueCase k, givenCase k, pointerCase k, localCase k, relayCase k, arrayCase k, sliceCase k, sizeCase k, duoCase k, heldCase k]

/-- 1つの型引数の検査（関数ポインタは `CM-GEN-04` が詳しく扱うので、基本の形だけにする。固定長配列は、値、明示、ポインタ、大きさにする） -/
def shapeCases (k : Kind) : List ExecCase :=
  if k.tag == "func" then [valueCase k, givenCase k, localCase k, sizeCase k, duoCase k]
  else if arrays.any (·.tag == k.tag) then [valueCase k, givenCase k, pointerCase k, sizeCase k]
  else allShapes k

end CmVerify.Items.Cm.Gen01
