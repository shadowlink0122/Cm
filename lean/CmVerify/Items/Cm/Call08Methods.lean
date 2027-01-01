import CmVerify.Gen.Batches

/-!
# CM-CALL-08 への追加: メソッドに、型の名前や、コンパイラが作る関数の名前を付けても、メソッドとして動く

予約されている名前は、`__` を含むものだけである（`docs/design/CANONICAL_SPEC.md` の「識別子の予約」）。
コンストラクタは `self(…)`、デストラクタは `~self()` と書くので、ほかの名前のメソッドは、どの名前でも、プログラムに書いた呼び出しでだけ実行される。

- `named_<名前>_<使い方>`: 名前を付けたメソッドを、いろいろなレシーバと書き方で呼ぶ
- `undecided_own_<使い方>`: 型と同じ名前のメソッドは、ほかの名前と同じように呼べるか、位置の付いたコンパイルエラーになる（この名前を認めるかどうかを書いた文書は無い）
- `unasked_<名前>_<形>`: 呼んでいないメソッドが、値の複製、破棄、受け渡しのときに実行されない

型とインターフェースと関数の名前は、検査ごとに変える。
-/

namespace CmVerify.Items.Cm.Call08Methods

open CmVerify.Gen

/-- 検査の部品（`@T` は型、`@I` はインターフェース、`@F` は関数、`@M` はメソッドの名前） -/
structure Form where
  tag : String
  title : String
  decls : List String
  body : List String
  want : List String
  imports : List String := []

def fill (key method t : String) : String := (((t.replace "@T" ("Spot" ++ key)).replace "@I" ("Say" ++ key)).replace "@F" ("make" ++ key)).replace "@M" method

def spot : String := "struct @T { int x; long y; }"
def scaled : String := "impl @T { int @M(int k) { return self.x * k; } }"
def maker : String := "@T @F(int k) { return @T{x: k, y: 4}; }"
def face : List String := ["interface @I { int @M(); int other(); }", spot, "impl @T for @I { int @M() { return self.x; } int other() { return 8; } }"]
def local3 : String := "@T p = @T{x: 3, y: 4};"

def calls : List Form := [
  { tag := "variable", title := "変数", decls := [spot, scaled], body := [local3, "println(\"{p.@M(10)}\");"], want := ["30"] },
  { tag := "alone", title := "引数の無いメソッド", decls := [spot, "impl @T { int @M() { return self.x + 20; } }"], body := [local3, "println(\"{p.@M()}\");"], want := ["23"] },
  { tag := "update", title := "`self` を書き換えるメソッド", decls := [spot, "impl @T { void @M(int k) { self.x = self.x + k; } }"], body := [local3, "p.@M(4);", "println(\"{p.x}\");"], want := ["7"] },
  { tag := "pointer", title := "ポインタ", decls := [spot, scaled], body := [local3, "@T* q = &p;", "println(\"{q->@M(10)}\");"], want := ["30"] },
  { tag := "self", title := "`self`", decls := [spot, "impl @T { int @M(int k) { return self.x * k; } int twice() { return self.@M(2); } }"], body := [local3, "println(\"{p.twice()}\");"], want := ["6"] },
  { tag := "temporary", title := "関数の戻り値", decls := [spot, maker, scaled], body := ["println(\"{@F(3).@M(10)}\");"], want := ["30"] },
  { tag := "element", title := "スライスの要素", decls := [spot, scaled], body := ["@T[] ps = [@T{x: 3, y: 4}, @T{x: 5, y: 6}];", "println(\"{ps[0].@M(10)} {ps[1].@M(10)}\");"], want := ["30 50"] },
  { tag := "static", title := "静的メソッド", decls := [spot, "impl @T { static int @M(int k) { return k + 1; } }"], body := ["println(\"{@T::@M(4)}\");"], want := ["5"] },
  { tag := "interface", title := "インターフェースの値", decls := face, body := [local3, "@I s = p;", "println(\"{s.other()} {s.@M()}\");"], want := ["8 3"] },
  { tag := "bound", title := "境界を付けた型パラメータの値", decls := face ++ ["<Item: @I> int @F(Item v) { return v.@M() * 10 + v.other(); }"], body := [local3, "println(\"{@F(p)}\");"], want := ["38"] },
  { tag := "generic", title := "ジェネリック構造体", decls := ["struct @T<Item> { Item x; }", "impl<Item> @T<Item> { Item @M() { return self.x; } }"], body := ["@T<int> p = @T<int>{x: 3};", "println(\"{p.@M()}\");"], want := ["3"] },
  { tag := "enum", title := "enum", decls := ["enum @T { Near, Far }", "impl @T { int @M(int k) { return (self as int) + k; } }"], body := ["@T p = @T::Far;", "println(\"{p.@M(6)}\");"], want := ["7"] },
  { tag := "payload", title := "ペイロード付きのenum", decls := ["enum @T { Near(int), Far }", "impl @T { int @M(int k) { return match (self) { @T::Near(n) => n + k, @T::Far => 0 }; } }"], body := ["@T p = @T::Near(3);", "println(\"{p.@M(6)}\");"], want := ["9"] } ]

/-- メソッドの名前。コンパイラが作る関数の名前（`dtor`、`op_eq`、`clone` など）、組み込みの型のメソッドの名前、よく使う名前である -/
def methodNames : List String := ["act",
  "dtor", "ctor", "ctor_1", "op_eq", "op_lt", "op_add", "op_index", "vtable", "clone", "hash", "debug", "css", "to_css", "to_string", "eq", "lt",
  "len", "size", "push", "pop", "get", "set", "first", "last", "find", "map", "filter", "reduce", "forEach", "sort", "sortBy", "reverse", "includes", "indexOf", "some", "every", "remove", "delete", "clear", "slice",
  "substring", "charAt", "chars", "is_some", "is_none", "is_ok", "is_err", "unwrap", "unwrap_or", "expect",
  "main", "init", "drop", "free", "data", "at", "insert", "concat", "name", "value"]

def namedCase (i : Nat) (n : String) (f : Form) : ExecCase :=
  let fill := fill s!"{i}{f.tag}" n
  { name := s!"named_{n}_{f.tag}", decls := f.decls.map fill, body := f.body.map fill
    expect := f.want.map fun w => .exact w s!"名前が `{n}` のメソッドを、{f.title}から呼ぶ" }

/-- 型と同じ名前のメソッド -/
def ownCase (f : Form) : ExecCase :=
  let fill := fill ("own" ++ f.tag) ("Spotown" ++ f.tag)
  .undecided s!"own_{f.tag}" (f.decls.map fill) (f.body.map fill) (f.want.map fun w => .exact w s!"型と同じ名前のメソッドを、{f.title}から呼ぶ")

def loud : String := "impl @T { void @M() { println(\"called {self.x}\"); } }"
def faces : List String := [spot, loud, "interface @I { int say(); }", "impl @T for @I { int say() { return self.x; } }"]
/-- デストラクタを持つ型のフィールドがある構造体 -/
def owner : List String := ["struct Inner@T { int id; }", "impl Inner@T { ~self() { println(\"closed {self.id}\"); } }", "struct @T { int x; Inner@T r; }", loud]
def ownerLocal (x id : Nat) : String := "@T p = @T{x: " ++ toString x ++ ", r: Inner@T{id: " ++ toString id ++ "}};"

def silent : List Form := [
  { tag := "local", title := "ローカル変数", decls := [spot, loud], body := ["{", "    " ++ local3, "    println(\"{p.x}\");", "}", "println(\"end\");"], want := ["3", "end"] },
  { tag := "declared", title := "初期化子の無い宣言", decls := [spot, loud], body := ["{", "    @T p;", "    println(\"{p.x}\");", "}", "println(\"end\");"], want := ["0", "end"] },
  { tag := "assigned", title := "代入で上書きした値", decls := [spot, loud], body := ["{", "    " ++ local3, "    p = @T{x: 5, y: 6};", "    println(\"{p.x}\");", "}", "println(\"end\");"], want := ["5", "end"] },
  { tag := "copied", title := "複製した値", decls := [spot, loud], body := ["{", "    " ++ local3, "    @T q = p;", "    q.x = 5;", "    println(\"{p.x} {q.x}\");", "}", "println(\"end\");"], want := ["3 5", "end"] },
  { tag := "iterated", title := "`for-in` の変数", decls := [spot, loud], body := ["@T[2] ps = [@T{x: 3, y: 4}, @T{x: 5, y: 6}];", "for (p in ps) {", "    println(\"{p.x}\");", "}", "println(\"end\");"], want := ["3", "5", "end"] },
  { tag := "temporary", title := "使わない戻り値", decls := [spot, loud, maker], body := ["@F(5);", "println(\"{@F(3).x}\");", "println(\"end\");"], want := ["3", "end"] },
  { tag := "argument", title := "値渡しの引数", decls := [spot, loud, "int @F(@T s) { return s.x; }"], body := ["println(\"{@F(@T{x: 3, y: 4})}\");", "println(\"end\");"], want := ["3", "end"] },
  { tag := "generic_argument", title := "ジェネリック関数の引数", decls := [spot, loud, "<Item> int @F(Item v) { return 7; }"], body := ["println(\"{@F(@T{x: 3, y: 4})}\");", "println(\"end\");"], want := ["7", "end"] },
  { tag := "generic_field", title := "ジェネリック構造体のフィールド", decls := [spot, loud, "struct Case@T<Item> { Item v; }", "impl<Item> Case@T<Item> { Item get() { return self.v; } }"]
    body := ["{", "    Case@T<@T> c = Case@T<@T>{v: @T{x: 3, y: 4}};", "    println(\"{c.v.x}\");", "}", "println(\"end\");"], want := ["3", "end"] },
  { tag := "field", title := "構造体のフィールド", decls := [spot, loud, "struct Pair@T { @T a; @T b; }"], body := ["{", "    Pair@T q = Pair@T{a: @T{x: 3, y: 4}, b: @T{x: 5, y: 6}};", "    println(\"{q.a.x} {q.b.x}\");", "}", "println(\"end\");"], want := ["3 5", "end"] },
  { tag := "array", title := "固定長配列の要素", decls := [spot, loud], body := ["{", "    @T[2] ps = [@T{x: 3, y: 4}, @T{x: 5, y: 6}];", "    println(\"{ps[0].x} {ps[1].x}\");", "}", "println(\"end\");"], want := ["3 5", "end"] },
  { tag := "slice", title := "スライスの要素", decls := [spot, loud], body := ["{", "    @T[] ps = [];", "    ps.push(@T{x: 3, y: 4});", "    ps.push(@T{x: 5, y: 6});", "    ps.pop();", "    println(\"{ps.len()} {ps[0].x}\");", "}", "println(\"end\");"], want := ["1 3", "end"] },
  { tag := "option", title := "`Option` のペイロード", decls := [spot, loud], body := ["{", "    Option<@T> o = Option::Some(@T{x: 3, y: 4});", "    println(\"{o.is_some()}\");", "}", "println(\"end\");"], want := ["true", "end"] },
  { tag := "vector", title := "`Vector` の要素", decls := [spot, loud], imports := ["std::collections::vector::Vector"], body := ["{", "    Vector<@T> v();", "    v.push(@T{x: 3, y: 4});", "    println(\"{v.len()}\");", "}", "println(\"end\");"], want := ["1", "end"] },
  { tag := "map", title := "`HashMap` の値", decls := [spot, loud], imports := ["std::collections::hashmap::HashMap"]
    body := ["{", "    HashMap<int, @T> m();", "    m.insert(1, @T{x: 3, y: 4});", "    m.insert(1, @T{x: 5, y: 6});", "    println(\"{m.len()}\");", "}", "println(\"end\");"], want := ["1", "end"] },
  { tag := "interface", title := "インターフェースの変数へ入れた値", decls := faces, body := ["{", "    " ++ local3, "    @I s = p;", "    println(\"{s.say()}\");", "}", "println(\"end\");"], want := ["3", "end"] },
  { tag := "interface_argument", title := "インターフェースの引数へ渡した値", decls := faces ++ ["int @F(@I s) { return s.say(); }"], body := ["{", "    " ++ local3, "    println(\"{@F(p)}\");", "}", "println(\"end\");"], want := ["3", "end"] },
  { tag := "interface_loop", title := "ループの中で、インターフェースの変数へ入れた値", decls := faces, body := ["for (int i = 0; i < 2; i++) {", "    @T p = @T{x: i + 5, y: 4};", "    @I s = p;", "    println(\"{s.say()}\");", "}", "println(\"end\");"], want := ["5", "6", "end"] },
  { tag := "owner", title := "デストラクタを持つ型のフィールド", decls := owner, body := ["{", "    " ++ ownerLocal 3 7, "    println(\"{p.x}\");", "}", "println(\"end\");"], want := ["3", "closed 7", "end"] },
  { tag := "owner_called", title := "デストラクタを持つ型のフィールドがあり、メソッドを1回だけ呼ぶ", decls := owner, body := ["{", "    " ++ ownerLocal 3 7, "    p.@M();", "    println(\"{p.x}\");", "}", "println(\"end\");"], want := ["called 3", "3", "closed 7", "end"] },
  { tag := "owner_nested", title := "デストラクタを持つ型のフィールドがある構造体を、フィールドに持つ", decls := owner ++ ["struct Outer@T { @T p; int k; }"], body := ["{", "    Outer@T o = Outer@T{p: @T{x: 3, r: Inner@T{id: 7}}, k: 2};", "    println(\"{o.k}\");", "}", "println(\"end\");"], want := ["2", "closed 7", "end"] },
  { tag := "owner_overwrite", title := "デストラクタを持つ型のフィールドを、メソッドで上書きする", decls := (owner.take 3) ++ ["impl @T { void @M(int k) { self.r = Inner@T{id: k}; self.x = self.x + 1; println(\"set {self.x}\"); } }"]
    body := ["{", "    " ++ ownerLocal 3 7, "    p.@M(9);", "    println(\"{p.r.id}\");", "}", "println(\"end\");"], want := ["closed 7", "set 4", "9", "closed 9", "end"] },
  { tag := "payload", title := "ペイロード付きのenum", decls := ["enum @T { Near(int), Far }", "impl @T { void @M() { println(\"called\"); } }"], body := ["{", "    @T p = @T::Near(3);", "    println(match (p) { @T::Near(n) => n, @T::Far => 0 });", "}", "println(\"end\");"], want := ["3", "end"] },
  { tag := "generic_own", title := "ジェネリック構造体", decls := ["struct @T<Item> { Item x; }", "impl<Item> @T<Item> { void @M() { println(\"called\"); } Item get() { return self.x; } }"], body := ["{", "    @T<int> p = @T<int>{x: 3};", "    println(\"{p.get()}\");", "}", "println(\"end\");"], want := ["3", "end"] } ]

/-- 自動で呼ばれる関数と取り違えそうな名前（`done` は対照） -/
def silentNames : List String := ["done", "dtor", "ctor", "ctor_0", "drop", "destroy", "close", "free", "init", "clone"]

def unaskedCase (i : Nat) (n : String) (f : Form) : ExecCase :=
  let fill := fill s!"{i}{f.tag}s" n
  { name := s!"unasked_{n}_{f.tag}", imports := f.imports, decls := f.decls.map fill, body := f.body.map fill
    expect := f.want.map fun w => .exact w s!"名前が `{n}` のメソッドを持つ構造体: {f.title}" }

def namedCases : List ExecCase := methodNames.zipIdx.flatMap fun (n, i) => calls.map (namedCase i n)
def unaskedCases : List ExecCase := silentNames.zipIdx.flatMap fun (n, i) => silent.map (unaskedCase i n)

def batches (_ : Level) (_ : Nat) : List Batch := Gen.batched "named" 122 namedCases ++ [{ name := "named-own", cases := calls.map ownCase }] ++ Gen.batched "unasked" 120 unaskedCases

/-- 検証項目（`minCases` は、全ての検査の数） -/
def item : Item := { id := "CM-CALL-08", minCases := 1046, exec := batches }

#guard Gen.batchesOk (batches .quick 1) item.minCases

end CmVerify.Items.Cm.Call08Methods
