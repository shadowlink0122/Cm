import CmVerify.Gen.Generic.Build

/-!
# CM-GEN-04 の、コンパイルエラーになるプログラムの検査

- `reject_body_`: ジェネリック関数の本体の中のラムダの、キャプチャの規則に反する使い方
- `reject_pass_`: ジェネリック関数の関数ポインタの仮引数へ渡せない値
- `accept_`: 同じ宣言を使う正しいプログラム（拒否の理由が、確かめたい1行だけであることを確かめる）

診断の文面は、`docs/tutorials/ja/advanced/lambda.md` と `docs/tutorials/ja/types/generics.md` にあるものを確かめ、無いものは、型検査がエラーを出したことだけを確かめる。
-/

namespace CmVerify.Items.Cm.Gen04

open CmVerify.Gen
open CmVerify.Gen.Generic

private def onceDecl : String := "<T, U> U call_once(T v, U*(T) f) { return f(v); }"

/-- 型検査の診断（文書に文面が無いもの） -/
private def anyError : List String := ["error: ", " --> "]

/-- ジェネリック関数の本体が誤っているもの（名前、本体、診断） -/
def wrongBodies : List (String × List String × List String) := [
  ("assign", ["T v = a;", "const void*(T) f = (T y) => { v = y; };", "f(b);", "return v;"], ["Cannot assign to captured variable 'v' inside a closure"]),
  ("move", ["const T*() f = () => { T m = move a; return m; };", "return f();"], ["Cannot move captured variable 'a' inside a closure"]),
  ("name", ["const T*(T) f = (T a) => a;", "return f(b);"], ["Variable 'a' is already declared in an enclosing scope"]),
  ("local", ["const T*(T) f = (T y) => { T b = y; return b; };", "return f(a);"], ["Variable 'b' is already declared in an enclosing scope"]),
  ("nested", ["const T*() g = () => a;", "const T*() h = () => g();", "return h();"], ["Cannot capture the capturing closure 'g' in another lambda"]),
  ("arity", ["const T*(T) f = (T y) => y;", "return f(a, b);"], anyError) ]

/-- 呼び出しが誤っているもの -/
def wrongCalls : List (String × List String × List String) := [
  ("captured", ["int r = call_once(i, (int n) => n + k);"], ["Cannot pass a capturing closure to function parameter 2 of 'call_once'"]),
  ("held", ["const int*(int) f = (int n) => n + k;", "int r = call_once(i, f);"], ["Cannot pass a capturing closure to function parameter 2 of 'call_once'"]),
  ("parameter", ["string r = call_once(s, (int n) => s);"], anyError),
  ("named", ["int r = call_once(s, twice);"], ["Conflicting types for type parameter 'T'"]),
  ("count", ["int r = call_once(i, sum);"], anyError),
  ("value", ["int r = call_once(i, k);"], anyError),
  ("result", ["string r = call_once(i, twice);"], anyError),
  ("given", ["string r = call_once<int, string>(i, twice);"], anyError) ]

private def scope : List String := ["int i = 3;", "int k = 5;", "string s = \"six\";"]
private def callDecls : List String := [onceDecl, "int twice(int n) { return n * 2; }", "int sum(int a, int b) { return a + b; }"]

private def bodyDecls (name : String) (body : List String) : List String := ["struct Pair { long key; int count; }", fn s!"<T> T {name}(T a, T b)" body]
/-- 本体を、2つのフィールドを持つ構造体で呼ぶ（正しい本体の結果が、型引数の大きさに左右されないようにする） -/
private def bodyCall (name : String) : List String :=
  ["Pair x = Pair{key: 3, count: 30};", "Pair y = Pair{key: 4, count: 40};", s!"Pair r = {name}(x, y);", say "{r.key} {r.count}"]

def rejectCases : List ExecCase :=
  wrongBodies.map (fun (n, body, text) => { name := s!"reject_body_{n}", decls := bodyDecls "wrong" body, body := bodyCall "wrong", expect := [], ending := .reject text }) ++
  (("return", ["Cannot return a capturing closure"]) :: []).map (fun (n, text) =>
    { name := s!"reject_body_{n}", decls := ["<T> T*(T) wrong(T a) { return (T y) => a; }"], body := ["const int*(int) f = wrong(3);", say "{f(4)}"], expect := [], ending := .reject text }) ++
  wrongCalls.map fun (n, body, text) => { name := s!"reject_pass_{n}", decls := callDecls, body := scope ++ body, expect := [], ending := .reject text }

/-- 正しい本体と、`bodyCall` の結果 -/
def rightBodies : List (String × List String × String) := [
  ("pointer", ["T v = a;", "T* p = &v;", "T w = b;", "const void*(T) f = (T y) => { *p = y; };", "f(w);", "T r = *p;", "return r;"], "4 40"),
  ("own", ["const T*(T) f = (T y) => { T m = y; T n = a; m = n; return m; };", "return f(b);"], "3 30"),
  ("again", ["const T*(int) f = (int n) => a;", "T r = f(1);", "const T*(int) g = (int m) => b;", "r = g(1);", "return r;"], "4 40"),
  ("inside", ["const T*() h = () => { const T*() g = () => b; return g(); };", "return h();"], "4 40") ]

def acceptCases : List ExecCase :=
  rightBodies.map (fun (n, body, out) => written s!"accept_body_{n}" (bodyDecls s!"right_{n}" body) (bodyCall s!"right_{n}") [out]) ++
  [written "accept_pass" callDecls (scope ++ ["int a = call_once(i, (int n) => n + 40);", "int b = call_once(i, twice);", "string c = call_once(s, (string t) => t);", "int d = call_once<int, int>(k, twice);",
    say "{a} {b} {c} {d} {sum(i, k)}"]) ["43 6 six 10 8"]]

end CmVerify.Items.Cm.Gen04
