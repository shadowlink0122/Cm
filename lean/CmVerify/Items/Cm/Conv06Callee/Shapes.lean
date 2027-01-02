import CmVerify.Items.Cm.Conv06.Cases
import CmVerify.Gen.Batches

/-!
# 呼び出し先の種類ごとの、数値の暗黙の変換の形

`cm` は、実引数を仮引数の型へ変換する処理を、呼び出し先の種類ごとに別の場所に持つ。
元の `CM-CONV-06` の場所の一覧に無い、次の呼び出し先を、同じ値の表と型の組で確かめる。

- `operator_`: 構造体に定義した演算子の右の値（`PL-28`）
- `fixed_`: ジェネリック構造体のメソッド、静的メソッド、コンストラクタの、型パラメータを含まない仮引数（`PL-11`）
  - 元の `generic_method` は、仮引数の型が型パラメータそのものの形だけを確かめている
- `large_`: 16バイトを超える構造体を返す関数の実引数（`PL-04`。後ろの実引数の型を変える）

演算子の本体は、演算子の名前と受け取った値を、その場で出力する（演算子の結果の構造体が、右の型の大きさだけ写される不具合と、混ざらないようにする）。
-/

namespace CmVerify.Items.Cm.Conv06Callee

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Items.Cm.Conv06

/-- 演算子を定義した構造体（`big` は、16バイトを超えるもの） -/
def operatorDecl (name fields rest : String) : String :=
  s!"struct {name} \{ int n; {fields}}\n" ++ s!"impl {name} \{\n" ++ "\n".intercalate [
    "    operator " ++ name ++ " +(@DST k) { println(\"add {@SHOW(k)}\"); return " ++ name ++ "{n: self.n + 1" ++ rest ++ "}; }",
    "    operator bool ==(@DST k) { println(\"equal {@SHOW(k)}\"); return true; }",
    "    operator bool <(@DST k) { println(\"less {@SHOW(k)}\"); return true; }"] ++ "\n}"

def smallOperator : String := operatorDecl "Op_@DST" "" ""
def largeOperator : String := operatorDecl "Wide_@DST" "long b; long c; " ", b: 1, c: 2"

/-- 型の全ての組で確かめる、演算子の形（実行時の値だけ） -/
def operatorMatrix : Shape :=
  { tag := "operator_add", place := "PL-28", title := "構造体に定義した `+` の右の値", decls := [smallOperator], out := [.lit "add", .res], paths := [.run]
    body := ["Op_@DST a = Op_@DST{n: 1};", "Op_@DST b = a + @VAL;"] }

/-- 代表の組で確かめる、演算子の形 -/
def operatorShapes : List Shape := [
  { operatorMatrix with paths := [.lit] },
  { tag := "operator_assign", place := "PL-28", title := "構造体に定義した `+` の、複合代入の右の値", decls := [smallOperator], out := [.lit "add", .res]
    body := ["Op_@DST a = Op_@DST{n: 1};", "a += @VAL;"] },
  { tag := "operator_equal", place := "PL-28", title := "構造体に定義した `==` の右の値", decls := [smallOperator], out := [.lit "equal", .res]
    body := ["Op_@DST a = Op_@DST{n: 1};", "bool b = a == @VAL;"] },
  { tag := "operator_less", place := "PL-28", title := "構造体に定義した `<` の右の値", decls := [smallOperator], out := [.lit "less", .res]
    body := ["Op_@DST a = Op_@DST{n: 1};", "bool b = a < @VAL;"] },
  { tag := "operator_large", place := "PL-28", title := "16バイトを超える構造体に定義した `+` の右の値", decls := [largeOperator], out := [.lit "add", .res]
    body := ["Wide_@DST a = Wide_@DST{n: 1, b: 1, c: 2};", "Wide_@DST b = a + @VAL;"] } ]

/-- ジェネリック構造体と、型パラメータを含まない仮引数を持つメソッド（`via` は、変換元の型で受け取って、自分のメソッドを呼ぶ） -/
def fixedDecls : List String := [
  "interface Puts_@PAIR { @DST hand(@DST k); }",
  "struct Fx_@PAIR<T> { T unit; int n; }",
  "impl<T> Fx_@PAIR<T> {\n" ++ "\n".intercalate [
    "    self(T unit, @DST k) { self.unit = unit; self.n = 1; println(\"{@SHOW(k)}\"); }",
    "    @DST put(@DST k) { return k; }",
    "    @DST after(T z, @DST k) { return k; }",
    "    @DST via(@SRC q) { return self.put(q); }",
    "    static @DST keep(int z, @DST k) { return k; }"] ++ "\n}",
  "impl<T> Fx_@PAIR<T> for Puts_@PAIR { @DST hand(@DST k) { return k; } }",
  "<T> @DST ask_@PAIR(Fx_@PAIR<T> g, @SRC q) { return g.put(q); }",
  "struct Sp_@PAIR<T> { T unit; int n; }",
  "impl Sp_@PAIR<int> { @DST put(@DST k) { return k; } }" ]

def fixedValue : String := "Fx_@PAIR<int> g = {unit: 1, n: 0};"

/-- ジェネリック構造体の形（呼び出しの式を変える） -/
def fixedShape (tag title : String) (pre : List String) (call : String) : Shape :=
  { tag := "fixed_" ++ tag, place := "PL-11", title := "ジェネリック構造体の、" ++ title, decls := fixedDecls, body := pre ++ ["@DST target = " ++ call ++ ";", show1 "target"] }

def fixedShapes : List Shape := [
  fixedShape "method" "メソッドの実引数" [fixedValue] "g.put(@VAL)",
  fixedShape "after" "型パラメータの実引数の後ろの実引数" [fixedValue] "g.after(5, @VAL)",
  fixedShape "pointer" "ポインタから呼ぶメソッドの実引数" [fixedValue, "Fx_@PAIR<int>* p = &g;"] "p->put(@VAL)",
  fixedShape "element" "配列の要素から呼ぶメソッドの実引数" ["Fx_@PAIR<int>[2] gs = [Fx_@PAIR<int>{unit: 1, n: 0}, Fx_@PAIR<int>{unit: 2, n: 0}];"] "gs[1].put(@VAL)",
  fixedShape "self" "`self` から呼ぶメソッドの実引数" [fixedValue] "g.via(@VAL)",
  fixedShape "static" "静的メソッドの第2引数" [] "Fx_@PAIR<int>::keep(0, @VAL)",
  fixedShape "interface" "インターフェースを実装したメソッドの実引数" [fixedValue] "g.hand(@VAL)",
  fixedShape "inner" "ジェネリック関数の中で呼ぶメソッドの実引数" [fixedValue] "ask_@PAIR(g, @VAL)",
  fixedShape "special" "型引数を決めた `impl` のメソッドの実引数" ["Sp_@PAIR<int> g = {unit: 1, n: 0};"] "g.put(@VAL)",
  { tag := "fixed_constructor", place := "PL-11", title := "ジェネリック構造体の、コンストラクタの第2引数", decls := fixedDecls, body := ["Fx_@PAIR<int> g(1, @VAL);"] } ]

/-- 16バイトを超える構造体を返す関数（`next` は、後ろの仮引数と実引数） -/
def largeShape (tag title params args : String) : Shape :=
  { tag := "large_" ++ tag, place := "PL-04", title := "16バイトを超える構造体を返す関数の、" ++ title, paths := [.run]
    decls := ["struct Lg_@DST { @DST got; long b; long c; }", "Lg_@DST large_" ++ tag ++ "_@DST(" ++ params ++ ") { return Lg_@DST{got: k, b: 1, c: 2}; }"]
    body := ["Lg_@DST r = large_" ++ tag ++ "_@DST(" ++ args ++ ");", show1 "r.got"] }

/-- 型の全ての組で確かめる、大きい戻り値の形 -/
def largeShapes : List Shape := [
  largeShape "last" "最後の実引数" "int z, @DST k" "1, @VAL",
  largeShape "signed" "`int` の前の実引数" "@DST k, int z" "@VAL, 1",
  largeShape "unsigned" "`uint` の前の実引数" "@DST k, uint z" "@VAL, (1 as uint)",
  largeShape "bool" "`bool` の前の実引数" "@DST k, bool z" "@VAL, true",
  largeShape "string" "`string` の前の実引数" "@DST k, string z" "@VAL, \"z\"" ]

/-- 今の `cm` でコンパイルできない組（浮動小数から整数）かどうか -/
def breaks (sh : Shape) (s d : NumTy) : Bool := !sh.tag.startsWith "large_" && s.isFlt && !d.isFlt

/-- 形1つの検査（コンパイルできない組は、後ろにまとめる） -/
def casesOf (sh : Shape) (pairs : List (NumTy × NumTy)) (level : Level) (seed : Nat) : List ExecCase × List ExecCase :=
  let of (ps : List (NumTy × NumTy)) : List ExecCase := ps.flatMap fun (s, d) => sh.cases s d level seed
  (of (pairs.filter fun (s, d) => !breaks sh s d), of (pairs.filter fun (s, d) => breaks sh s d))

/-- 型の全ての組 -/
def allPairs : List (NumTy × NumTy) := NumTy.all.flatMap fun s => NumTy.all.map fun d => (s, d)

/-- 形の並びから、まとまりを作る（コンパイルできない組は、1つずつ別のプログラムにする） -/
def shapeBatches (name : String) (size : Nat) (shapes : List Shape) (pairs : List (NumTy × NumTy)) (level : Level) (seed : Nat) : List Batch :=
  let parts := shapes.map fun sh => casesOf sh pairs level seed
  Gen.batched name size (parts.flatMap (·.1)) ++ parts.flatMap fun p => p.2.map fun c => ({ name := c.name, cases := [c] } : Batch)

end CmVerify.Items.Cm.Conv06Callee
