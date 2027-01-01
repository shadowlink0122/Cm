import CmVerify.Gen.Batches

/-!
# CM-GEN-03 への追加: 構造体の名前が大文字1文字でも、ジェネリックの型引数に使える

`T`、`K`、`V` のような大文字1文字の名前は、型パラメータの名前としてよく使うが、構造体の名前にも使える（予約されている名前は、`__` を含むものだけである）。
コンパイラが、型パラメータかどうかを名前の形で決めると、同じ名前の構造体を型引数にしたときに、特殊化した関数を取り違える。

- 検査の名前は `letter_<構造体の名前>_<使い方>` である
- ジェネリックの宣言の型パラメータには、構造体と重ならない名前（`Elem`、`Extra`）を使う
- 構造体の名前ごとに、別のプログラムにする
-/

namespace CmVerify.Items.Cm.Gen03Letters

open CmVerify.Gen

/-- 構造体の名前（大文字1文字の全て、大文字と数字、大文字2文字） -/
def names : List String :=
  ((List.range 26).map fun i => String.singleton (Char.ofNat (65 + i))) ++ ["T1", "K2", "V2", "TT", "KV"]

/-- 使い方（`@` は構造体の名前） -/
structure Use where
  tag : String
  title : String
  decls : List String := []
  body : List String
  want : String := "3 4"

def holdDecl : String := "struct Hold<Elem> { Elem v; }"
def toolDecls : List String := ["struct Tool<Elem> { Elem v; }",
  "impl<Elem> Tool<Elem> { self(Elem v) { self.v = v; } Elem get() { return self.v; } void put(Elem v) { self.v = v; } static Tool<Elem> of(Elem v) { return Tool<Elem>{v: v}; } }"]

def uses : List Use := [
  { tag := "plain", title := "ジェネリックを使わない（対照）", decls := ["@ turn(@ p) { return @{x: p.x, y: p.y}; }"], body := ["@ p = turn(@{x: 3, y: 4});"] },
  { tag := "function", title := "ジェネリック関数の、ただ1つの型引数", decls := ["<Elem> Elem same(Elem v) { return v; }"], body := ["@ p = same(@{x: 3, y: 4});"] },
  { tag := "first", title := "2つの型引数の、1つ目", decls := ["<Elem, Extra> Elem left(Elem v, Extra w) { return v; }"], body := ["@ p = left(@{x: 3, y: 4}, 5);"] },
  { tag := "last", title := "2つの型引数の、2つ目", decls := ["<Elem, Extra> Extra right(Elem v, Extra w) { return w; }"], body := ["@ p = right(5, @{x: 3, y: 4});"] },
  { tag := "middle", title := "3つの型引数の、2つ目", decls := ["<Elem, Extra, More> Extra middle(Elem v, Extra w, More z) { return w; }"], body := ["@ p = middle(5, @{x: 3, y: 4}, 'k');"] },
  { tag := "field", title := "ジェネリック構造体のフィールド", decls := [holdDecl], body := ["Hold<@> h = Hold<@>{v: @{x: 3, y: 4}};", "@ p = h.v;"] },
  { tag := "method", title := "ジェネリック構造体のメソッド", decls := toolDecls, body := ["Tool<@> t = Tool<@>{v: @{x: 3, y: 4}};", "@ p = t.get();"] },
  { tag := "method_argument", title := "ジェネリック構造体のメソッドの引数", decls := toolDecls, body := ["Tool<@> t = Tool<@>{v: @{x: 1, y: 2}};", "t.put(@{x: 3, y: 4});", "@ p = t.v;"] },
  { tag := "constructor", title := "ジェネリック構造体のコンストラクタ", decls := toolDecls, body := ["Tool<@> t(@{x: 3, y: 4});", "@ p = t.v;"] },
  { tag := "static", title := "ジェネリック構造体の静的メソッド", decls := toolDecls, body := ["Tool<@> t = Tool<@>::of(@{x: 3, y: 4});", "@ p = t.v;"] },
  { tag := "nested", title := "ジェネリック構造体の入れ子", decls := toolDecls, body := ["Tool<Tool<@>> t = Tool<Tool<@>>{v: Tool<@>{v: @{x: 3, y: 4}}};", "Tool<@> u = t.get();", "@ p = u.get();"] },
  { tag := "pointer", title := "構造体へのポインタを型引数にする", decls := toolDecls, body := ["@ q = @{x: 3, y: 4};", "Tool<@*> t = Tool<@*>{v: &q};", "@ p = *(t.get());"] },
  { tag := "destructor", title := "ジェネリック構造体のデストラクタ", decls := ["int closed = 0;", "struct Door<T> { T v; }", "impl<T> Door<T> { ~self() { closed = closed + 3; } }"]
    body := ["{", "    Door<@> d = Door<@>{v: @{x: 1, y: 2}};", "}", "@ p = @{x: closed, y: 4};"] },
  { tag := "enum", title := "利用者が定義したジェネリックなenum", decls := ["enum Maybe<Elem> { Just(Elem), Zero }"]
    body := ["Maybe<@> m = Maybe::Just(@{x: 3, y: 4});", "@ p = @{x: 0, y: 0};", "match (m) {", "    Maybe::Just(w) => { p = w; }", "    Maybe::Zero => { println(\"zero\"); }", "}"] },
  { tag := "option", title := "`Option`", body := ["Option<@> o = Option::Some(@{x: 3, y: 4});", "@ p = o.unwrap_or(@{x: 0, y: 0});"] },
  { tag := "slice", title := "ジェネリック関数が作るスライス", decls := ["<Elem> Elem[] list(Elem v) { Elem[] vs = []; vs.push(v); return vs; }"], body := ["@[] ps = list(@{x: 3, y: 4});", "@ p = ps[0];"] },
  { tag := "interface", title := "境界を付けた型引数", decls := ["interface Say { int say(); }", "impl @ for Say { int say() { return self.x; } }", "<Elem: Say> int ask(Elem v) { return v.say(); }"]
    body := ["@ p = @{x: ask(@{x: 3, y: 9}), y: 4};"] },
  { tag := "size", title := "`sizeof`", decls := [holdDecl, "struct Same { int x; long y; }"]
    body := ["@ p = @{x: 0, y: 4};", "if (sizeof(@) == sizeof(Same) && sizeof(Hold<@>) == sizeof(Hold<Same>)) { p.x = 3; }"] } ]

def letterCase (n : String) (u : Use) : ExecCase :=
  let fill (t : String) : String := t.replace "@" n
  { name := s!"letter_{n}_{u.tag}"
    decls := (["struct @ { int x; long y; }"] ++ u.decls).map fill
    body := u.body.map fill ++ ["println(\"{p.x} {p.y}\");"]
    expect := [.exact u.want s!"{u.title}に、構造体 `{n}` を使う"] }

def batches (_ : Level) (_ : Nat) : List Batch := names.map fun n => { name := s!"letter-{n}", cases := uses.map (letterCase n) }

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-GEN-03", minCases := 558, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Gen03Letters
