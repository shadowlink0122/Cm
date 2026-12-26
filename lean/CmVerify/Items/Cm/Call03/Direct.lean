import CmVerify.Items.Cm.Call03.Primitives

/-!
# CM-CALL-03 の、プリミティブ型の `self` を変数へ写さずに使う検査

`self` はプリミティブ型の値なので（`docs/design/CANONICAL_SPEC.md` の10.20節）、同じ型の変数を書ける場所には `self` を直接書ける。

- `prim_place_` — フィールド、要素、グローバル変数、戻り値、ポインタの先をレシーバにする形（幅や種類の違う型）
- `prim_generic_` — `self` を、ジェネリック関数の実引数に書く形
- `prim_print_` — `self` を、`println` の実引数に書く形（`docs/tutorials/ja/basics/string-interpolation.md` の「整形できる型」）
- `prim_index_` — `self` を、添字に書く形
- `prim_static_` — プリミティブ型への静的メソッド
-/

namespace CmVerify.Items.Cm.Call03

open CmVerify.Gen
open CmVerify.Spec

/-! ## 型ごとのレシーバの形 -/

/-- 型 `k` の値の置き場所をレシーバにして、`self` を返すメソッドを呼ぶ検査（置き場所ごとに違う番号の値を入れ、隣にも値を置く。グローバル変数の値は、初期化子に頼らず、代入で入れる） -/
def placeCase (k : Kind) : ExecCase :=
  let (host, global, made, me) := (s!"Place_{k.tag}", s!"place_global_{k.tag}", s!"place_made_{k.tag}", s!"me_{k.tag}()")
  let uses : List (String × Nat) := [(s!"s.b.{me}", 1), (s!"xs[i].{me}", 2), (s!"{global}.{me}", 3), (s!"{made}(2).{me}", 4), (s!"s.a.{me}.{me}", 5), (s!"p->c.{me}", 6)]
  { name := "prim_place_" ++ k.tag
    decls := k.uses ++ [s!"struct {host} \{ {k.ty} a; {k.ty} b; {k.ty} c; }", s!"{k.ty} {global} = {k.lit 7};", s!"{k.ty} {made}(int n) \{ if (n > 1) \{ return {k.lit 4}; } return {k.lit 7}; }",
      s!"impl {k.ty} \{ {k.ty} {me} \{ return self; } }"]
    body := [s!"{host} s = {host}\{a: {k.lit 5}, b: {k.lit 1}, c: {k.lit 6}};", s!"{host}* p = &s;", s!"{k.ty}[3] xs = [{k.lit 7}, {k.lit 2}, {k.lit 8}];", "int i = 1;", s!"{global} = {k.lit 3};"] ++
      (uses.zipIdx.map fun ((e, _), j) => s!"{k.ty} r{j} = {e};") ++ [say (" ".intercalate ((List.range uses.length).map fun j => k.view s!"r{j}"))]
    expect := lines [" ".intercalate (uses.map fun (_, n) => k.shown (primitive (fun _ (v : Nat) => v) 0 n))] }

def placeCases : List ExecCase := [tiny, short, ushort, ulong, bool, char, float, double].map placeCase
where short : Kind := (num "short").kind

/-! ## ジェネリック関数の実引数 -/

/--
`self` をそのまま返すジェネリック関数へ渡す検査。
型は、アドレスと同じ8バイトのものだけにする。値の代わりにアドレスが届いたときは、8の倍数か、とても小さい浮動小数になるので、奇数と `±2.5` の値とは必ず違う行になる。
-/
def genericCase (k : Kind) (values : List (String × String)) : ExecCase :=
  { name := "prim_generic_" ++ k.tag
    decls := k.uses ++ ["<T> T echo_value(T v) { return v; }", s!"impl {k.ty} \{ {k.ty} echoed_{k.tag}() \{ return echo_value(self); } }"]
    body := values.zipIdx.flatMap fun ((l, _), i) => [s!"{k.ty} x{i} = {l};", s!"{k.ty} r{i} = x{i}.echoed_{k.tag}();", say (k.view s!"r{i}")]
    expect := lines (values.map (·.2)) }

/-- `self` と引数を、ジェネリック関数の中で比べる検査（2つの値の、4通りの組） -/
def genericSameCase (k : Kind) : ExecCase :=
  { name := "prim_generic_" ++ k.tag
    decls := ["<T> bool same_value(T v, T w) { return v == w; }", s!"impl {k.ty} \{ bool same_{k.tag}({k.ty} o) \{ return same_value(self, o); } }"]
    body := [s!"{k.ty} x = {k.lit 0};", s!"{k.ty} y = {k.lit 1};", say (" ".intercalate ([("x", "x"), ("x", "y"), ("y", "x"), ("y", "y")].map fun (a, b) => hole s!"{a}.same_{k.tag}({b})"))]
    expect := lines [" ".intercalate ([(0, 0), (0, 1), (1, 0), (1, 1)].map fun (a, b) => toString (primitive (fun s (o : Int) => s == o) a b))] }

/-- 誤った値になる、ジェネリック関数の検査（1つのプログラムにまとめる） -/
def genericSelfCases : List ExecCase :=
  let doubles : List Int := [-20, 20]
  [ genericSameCase (num "int").kind, genericCase (num "long").kind ([-5000000001, 5].map fun v => (intLit "long" v, toString v)),
    genericCase double (doubles.map fun v => (floatLit .double v, floatBits .double v)), genericSameCase bool, genericSameCase char ]

/-! ## `println` の実引数 -/

/-- `self` を `println` の実引数に直接書く検査 -/
def printCase (ty : String) (values : List (String × Line)) : ExecCase :=
  { name := "prim_print_" ++ ty
    decls := [s!"impl {ty} \{ void print_{ty}() \{ println(self); } }"]
    body := values.zipIdx.flatMap fun ((l, _), i) => [s!"{ty} x{i} = {l};", s!"x{i}.print_{ty}();"]
    expect := values.map (·.2) }

def printInt (name : String) (values : List Int) : ExecCase := printCase name (values.map fun v => (intLit name v, .exact (toString v)))

/-- 浮動小数の値の表記は、桁の選び方を定めた文が無いので、`2.5` で始まることだけを確かめる -/
def printFloat (t : Float.FloatTy) : ExecCase := printCase t.name [(floatLit t 20, .unspec "2.5 の表記" (·.startsWith "2.5"))]

/-- 誤った値を出力する `println` の検査（1つのプログラムにまとめる） -/
def printCases : List ExecCase := [printInt "uint" [4000000000, 7], printInt "long" [-5000000001, 7], printInt "ulong" [0xfffffffffffffff0, 7],
  printCase "bool" [("true", .exact "true"), ("false", .exact "false")], printCase "char" [("'q'", .exact "q")]]

/-! ## 添字 -/

def indexRows : List (String × List String × List String × List String) := [
  ("index_int", ["impl int { int item_at() { int[3] a = [7, 8, 9]; return a[self]; } }"], ["int m = 0;", "int n = 2;", say "{m.item_at()} {n.item_at()}"], ["7 9"]),
  ("index_long", ["impl long { int item_set(int v) { int[3] a = [7, 8, 9]; a[self] = v; return a[0] * 100 + a[1] * 10 + a[2]; } }"], ["long m = 0;", "long n = 2;", say "{m.item_set(1)} {n.item_set(4)}"], ["189 784"]) ]

/-- 添字に `self` を書く形のうち、固定長配列の添字に直接書かないもの -/
def indexOther : String × List String × List String × List String :=
  ("index_other", ["impl int { int slice_at() { int[] a = [7, 8, 9]; return a[self]; } char text_at() { string s = \"abc\"; return s[self]; } int before_at() { int[3] a = [7, 8, 9]; return a[self - 1]; }",
      "    int moved_at() { int[3] a = [7, 8, 9]; int* p = &a[0]; return *(p + self); } }"],
    ["int n = 2;", "char c = n.text_at();", say "{n.slice_at()} {c} {n.before_at()} {n.moved_at()}"], ["9 c 8 9"])

/-! ## 静的メソッド -/

/-- プリミティブ型への静的メソッド（`docs/design/cm_grammar.md` の `impl_decl` と `method_modifier` は、`static` を付けられる `impl` の型を限っていない） -/
def staticRow : String × List String × List String × List String :=
  ("static_int", ["impl int { static int seven() { return 7; } static int tripled(int k) { return k * 3; } }"], ["int s = int::seven();", "int t = int::tripled(-5);", say "{s} {t}"], ["7 -15"])

def primRow (r : String × List String × List String × List String) : ExecCase := { name := "prim_" ++ r.1, decls := r.2.1, body := r.2.2.1, expect := lines r.2.2.2 }

end CmVerify.Items.Cm.Call03
