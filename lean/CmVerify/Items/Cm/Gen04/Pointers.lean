import CmVerify.Gen.Generic.Build
import CmVerify.Gen.Generic.Keep

/-!
# CM-GEN-04 の、関数ポインタの型引数の検査

シグネチャの違う関数ポインタを、ジェネリック関数、ジェネリック構造体、ジェネリックなenumの型引数にする。
関数は3つずつあり、値の番号で選ぶ。関数の値は、補助の関数へ渡して呼び、その結果で見分ける。

- `same_`、`second_`、`choose_`、`swap_`、`twin_`: ジェネリック関数（再帰、選択、ポインタを通した交換、固定長配列の戻り値）
- `field_`、`whole_`、`pass_`、`list_`: ジェネリック構造体のフィールド（代入、複製、受け渡し、要素）
- `payload_`: `Option` のペイロード
- `member_`: ジェネリック構造体のメソッド
- `mixed_`: シグネチャの違う関数ポインタの特殊化を、1つのプログラムで使う
- `slot_`、`entry_`: 関数ポインタとほかの型のフィールドを持つ構造体を、値とポインタで、ジェネリック関数へ渡す
- `row_`: スライスの要素
-/

namespace CmVerify.Items.Cm.Gen04

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec.Generic (Ty)

/-! ## 関数ポインタの種類 -/

private def t (n : String) : Ty := .named n

/-- 番号 `i` の関数の宣言（`body`）、呼んで結果を文字列にする関数の本体（`probe`）、その結果（`result`） -/
structure Signature where
  tag : String
  spec : Ty
  /-- シグネチャの引数の並び -/
  params : String
  ret : String
  body : Nat → List String
  probe : List String
  result : Nat → String
  uses : List String := []

def signatures : List Signature := [
  { tag := "int_int", spec := .func (t "int") (t "int"), params := "int x", ret := "int", body := fun i => [s!"return x + {i * 100 + 7};"], probe := ["return \"{f(1000)}\";"], result := fun i => toString (1007 + i * 100) },
  { tag := "long_long", spec := .func (t "long") (t "long"), params := "long x", ret := "long", body := fun i => [s!"return x + {5000000007 + i * 100};"], probe := ["long a = 7000000000;", "return \"{f(a)}\";"], result := fun i => toString (12000000007 + i * 100) },
  { tag := "string_string", spec := .func (t "string") (t "string"), params := "string x", ret := "string", body := fun i => ["return \"{x}-" ++ toString i ++ "\";"], probe := ["string a = \"abc\";", "return f(a);"], result := fun i => s!"abc-{i}" },
  { tag := "double_two", spec := .func2 (t "double") (t "double") (t "double"), params := "double x, double y", ret := "double", body := fun i => [s!"return x - y + {i}.25;"], probe := ["return \"{f(10.5, 4.0)}\";"], result := fun i => s!"{6 + i}.75" },
  { tag := "bool_mixed", spec := .func2 (t "bool") (t "char") (t "int"), params := "char x, int y", ret := "bool", body := fun i => [s!"return x == 'k' && y > {i * 10};"], probe := ["return \"{f('k', 5)} {f('k', 15)} {f('k', 25)} {f('j', 25)}\";"]
    result := fun i => s!"{decide (5 > i * 10)} {decide (15 > i * 10)} {decide (25 > i * 10)} false" },
  { tag := "void_ref", spec := .func (t "void") (.pointer (t "int")), params := "int* x", ret := "void", body := fun i => [s!"*x = *x + {i * 100 + 9};"], probe := ["int a = 1000;", "f(&a);", "return \"{a}\";"], result := fun i => toString (1009 + i * 100) },
  { tag := "record_int", spec := .func (t "St_l3") (t "int"), params := "int x", ret := "St_l3", body := fun i => [s!"return St_l3\{m0: x as long, m1: ({i + 40} as ulong), m2: (-{i + 1} as long)};"], probe := ["St_l3 r = f(1000);", "return \"{r.m0}/{r.m1}/{r.m2}\";"]
    result := fun i => "1000/" ++ toString (i + 40) ++ "/-" ++ toString (i + 1), uses := (record "l3" [long, ulong, long]).uses } ]

/-- 関数ポインタの型引数 -/
def Signature.kind (s : Signature) : Kind :=
  { tag := s.tag, spec := s.spec, layout := .function
    uses := s.uses ++ (List.range 3).map (fun i => fn s!"{s.ret} {s.tag}_{i}({s.params})" (s.body i)) ++ [fn s!"string call_{s.tag}({s.spec.text} f)" s.probe]
    lit := fun k => s!"{s.tag}_{k % 3}", view := fun p => hole s!"call_{s.tag}({p})", shown := fun k => s.result (k % 3), picks := (1, 2), zero := (isNull, "true") }

def pointerKinds : List Kind := signatures.map Signature.kind

/-! ## 検査 -/

private def pointerCase (name : String) (k : Kind) (decls body expect : List String) : ExecCase := written s!"{name}_{k.tag}" (dedup (k.uses ++ decls)) body expect

/-- 関数ポインタのローカル変数（`const` を付けないと、戻り値の型によっては宣言できない） -/
private def hold (k : Kind) (x e : String) : String := s!"const {k.ty} {x} = {e};"

def fnCell : String := "struct Cell<U> { long n; U v; int z; }"

def pointerCases (k : Kind) : List ExecCase :=
  let f := k.lit
  let see := fun (x : String) => say (k.view x)
  let cell := s!"Cell<{k.ty}>"
  let around := say "{c.n} {c.z}"
  let fill := [s!"{cell} c;", "c.n = 7000000001;", s!"c.v = {f 4};", "c.z = 1234567;"]
  let peek := fun (x e : String) => [hold k x e, see x]
  [pointerCase "same" k ["<T> T same(T v, int n) { if (n == 0) { return v; } return same(v, n - 1); }"] ([hold k "p" (f 4)] ++ peek "r" s!"same({f 5}, 3)" ++ peek "s" "same(p, 0)") [k.shown 5, k.shown 4],
    pointerCase "second" k ["<T> T second(T a, T b) { return b; }"] (peek "r" s!"second({f 3}, {f 5})" ++ peek "s" s!"second({f 5}, {f 4})") [k.shown 5, k.shown 4],
    pointerCase "choose" k ["<T> T choose(bool c, T a, T b) { return c ? a : b; }"] (peek "r" s!"choose(true, {f 3}, {f 5})" ++ peek "s" s!"choose(false, {f 3}, {f 4})") [k.shown 3, k.shown 4],
    pointerCase "twin" k ["<T> T[2] twin(T a, T b) { T[2] r = [a, b]; return r; }"] ([s!"{k.ty}[2] r = twin({f 5}, {f 4});"] ++ peek "p" "r[0]" ++ peek "q" "r[1]") [k.shown 5, k.shown 4],
    pointerCase "field" k [fnCell] (fill ++ peek "p" "c.v" ++ [s!"c.v = {f 5};"] ++ peek "q" "c.v" ++ [around]) [k.shown 4, k.shown 5, "7000000001 1234567"],
    pointerCase "whole" k [fnCell] (fill ++ [s!"{cell} d = c;", s!"d.v = {f 5};"] ++ peek "p" "c.v" ++ peek "q" "d.v" ++ [around]) [k.shown 4, k.shown 5, "7000000001 1234567"],
    pointerCase "pass" k [fnCell, "<T> Cell<T> changed(Cell<T> c, T v) { c.v = v; return c; }"] (fill ++ [s!"{cell} d = changed(c, {f 5});"] ++ peek "p" "c.v" ++ peek "q" "d.v" ++ [say "{d.n} {d.z}"]) [k.shown 4, k.shown 5, "7000000001 1234567"],
    pointerCase "list" k [fnCell] (fill ++ [s!"{cell}[2] xs;", "xs[1] = c;", s!"{cell} d = xs[1];", s!"{cell} e = xs[0];"] ++ peek "p" "d.v" ++ [say "{d.n} {d.z} {e.v == null}"]) [k.shown 4, "7000000001 1234567 true"],
    pointerCase "payload" k [fn "<T> T open_or(Option<T> o, T other)" ["match (o) {", "    Option::Some(v) => { return v; },", "    Option::None => { return other; },", "}", "return other;"]]
      ([s!"Option<{k.ty}> o = Option::Some({f 4});", s!"Option<{k.ty}> n = Option::None;"] ++ peek "p" s!"open_or(o, {f 5})" ++ peek "q" s!"open_or(n, {f 5})") [k.shown 4, k.shown 5],
    pointerCase "member" k [fnCell, "impl<U> Cell<U> { U get() { return self.v; } }"] (fill ++ peek "p" "c.get()") [k.shown 4],
    pointerCase "row" k ["<T> T at(T[] xs, int i) { return xs[i]; }"] ([s!"{k.ty}[] xs = [];", s!"xs.push({f 3});", s!"xs.push({f 5});"] ++ peek "p" "at(xs, 1)" ++ peek "q" "at(xs, 0)") [k.shown 5, k.shown 3]]

/-- シグネチャの違う2つの特殊化を、同じジェネリック関数と構造体で使う -/
def mixedCases : List ExecCase :=
  let ks := pointerKinds
  (ks.zip (ks.drop 1 ++ ks.take 1)).map fun (a, b) => written s!"mixed_{a.tag}_{b.tag}"
    (dedup (a.uses ++ b.uses ++ [fnCell, "struct Both<A, B> { A a; B b; }", "<T> T second(T a, T b) { return b; }", "<A, B> B other(A a, B b) { return b; }"]))
    [s!"Cell<{a.ty}> c;", s!"c.v = {a.lit 4};", s!"Cell<{b.ty}> d;", s!"d.v = {b.lit 5};", hold a "p" "c.v", hold b "q" "d.v", say (a.view "p" ++ " " ++ b.view "q"),
      hold a "r" s!"second(p, {a.lit 5})", hold b "s" s!"second({b.lit 3}, q)", say (a.view "r" ++ " " ++ b.view "s"),
      hold b "v" s!"other(p, {b.lit 4})", hold a "w" s!"other(q, {a.lit 3})", say (b.view "v" ++ " " ++ a.view "w"),
      s!"Both<{a.ty}, {b.ty}> t = \{a: {a.lit 3}, b: {b.lit 5}};", hold a "x" "t.a", hold b "y" "t.b", say (a.view "x" ++ " " ++ b.view "y")]
    [s!"{a.shown 4} {b.shown 5}", s!"{a.shown 5} {b.shown 5}", s!"{b.shown 4} {a.shown 3}", s!"{a.shown 3} {b.shown 5}"]

/-- 関数ポインタと、ほかの型のフィールドを持つ構造体を、ジェネリック関数へ渡す -/
def entryCases (k : Kind) : List ExecCase :=
  let slot := ["struct Slot<F> { F run; int id; }"]
  let entry := ["struct Entry<K, F> { K key; F run; }"]
  let fill := [s!"Slot<{k.ty}> s = \{run: {k.lit 4}, id: 40};"]
  let set := [s!"Entry<long, {k.ty}> e = \{key: 7000000001, run: {k.lit 5}};"]
  [pointerCase "slot_ref" k (slot ++ ["<F> int id_at(Slot<F>* s) { return s->id; }", "<F> F run_at(Slot<F>* s) { return s->run; }"]) (fill ++ [say "{id_at(&s)}", hold k "r" "run_at(&s)", say (k.view "r")]) ["40", k.shown 4],
    pointerCase "slot_out" k (slot ++ ["<F> F run_of(Slot<F> s) { return s.run; }"]) (fill ++ [hold k "r" "run_of(s)", say (k.view "r"), say "{s.id}"]) [k.shown 4, "40"],
    pointerCase "slot_id" k (slot ++ ["<F> int id_of(Slot<F> s) { return s.id; }"]) (fill ++ [say "{id_of(s)}", say "{s.id}"]) ["40", "40"],
    pointerCase "entry_key" k (entry ++ ["<K, F> string key_text(Entry<K, F> e) { return \"key {e.key}\"; }"]) (set ++ ["string r = key_text(e);", say "{r} {e.key}"]) ["key 7000000001 7000000001"],
    pointerCase "entry_out" k (entry ++ ["<K, F> F run_of(Entry<K, F> e) { return e.run; }"]) (set ++ [hold k "r" "run_of(e)", say (k.view "r")]) [k.shown 5]]

end CmVerify.Items.Cm.Gen04
