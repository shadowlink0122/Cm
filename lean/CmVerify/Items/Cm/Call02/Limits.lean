import CmVerify.Items.Cm.Call02.Base

/-!
# `CM-CALL-02` の、書けない定義の検査

文書が書けないと説明している定義が、黙って別のコンストラクタを呼ばずに、コンパイルエラーになることを確かめる。

- `pair_*`: 仮引数の個数が同じで、型が違う2つの定義
- `repeat_*`: 仮引数の型の並びが同じ2つの定義
- `mark_*`: `overload` の付け忘れ
- `method_*`: コンストラクタでないものに付けた `overload` と、同じ名前のメソッド
-/

namespace CmVerify.Items.Cm.Call02

open CmVerify.Gen
open CmVerify.Spec.Overload

/-- コンパイルエラーになる検査（`diag` は、診断に含まれる文字列） -/
def refused (name : String) (decls body : List String) (diag : List String) : ExecCase :=
  { name, decls := dedup decls, body, expect := [], ending := .reject diag }

/-! ## 仮引数の個数が同じ定義

それぞれの型を使う定義が、個数を変えれば書けることは、`type_*` の検査で確かめている。
-/

/-- 個数が同じ2つの定義を持つ構造体の、2つ目の定義の型での呼び出し -/
def clash (name : String) (a b : List Kind) (marks : Bool × Bool := (true, true)) (default' : Bool := true) : ExecCase :=
  let r := s!"R_{name}"
  let cs : List Ctor := (if default' then [{ marked := false, params := [], number := 1 }] else []) ++ [{ marked := marks.1, params := a, number := 2 }, { marked := marks.2, params := b, number := 3 }]
  let ps := numbered b
  { name
    decls := kindDecls cs ++ [structDecl r, implBlock r cs]
    body := ps.flatMap (fun (i, k) => k.setup s!"v_{i}" i) ++ [Form.decl.line r "v" (ps.map fun (i, _) => s!"v_{i}"), readLine "v"]
    expect := []
    ending := .reject (if (faults (cs.map Ctor.def)).isEmpty then ["文書では受理される定義"] else ["error:"]) }

/-- 型の表の、2つずつの組 -/
def pairs : List (String × String) := [
  ("int", "uint"), ("int", "long"), ("int", "bool"), ("int", "char"), ("int", "double"), ("int", "string"), ("int", "point"), ("int", "slot"), ("int", "union"), ("int", "pointer"),
  ("long", "ulong"), ("long", "isize"), ("long", "string"), ("long", "double"), ("ulong", "usize"), ("tiny", "utiny"), ("utiny", "bool"), ("utiny", "char"), ("short", "ushort"), ("float", "double"),
  ("point", "point2"), ("point", "wide"), ("point", "string"), ("slot", "cell"), ("array", "array2"), ("array", "slice"), ("slice", "slice2"), ("slice", "string"), ("pointer", "pointer2"), ("pointer", "slice"),
  ("pointer", "array"), ("function", "function2"), ("color", "long"),
  -- 型の違いが、変換の途中で失われる組
  ("int", "color"), ("color", "int"), ("color", "shape"), ("union", "union2"), ("pointer", "const_pointer"), ("slice", "colors")]

def pairCases : List ExecCase :=
  (pairs.map fun (a, b) => clash s!"pair_{a}_{b}" [kind a] [kind b]) ++ [
  -- 仮引数が2つ以上の定義、引数なしの定義が無い構造体、`overload` の無い定義との組
  clash "pair_two_swapped" [kind "int", kind "string"] [kind "string", kind "int"],
  clash "pair_two_second" [kind "int", kind "int"] [kind "int", kind "double"],
  clash "pair_three_last" [kind "bool", kind "string", kind "long"] [kind "bool", kind "string", kind "double"],
  clash "pair_no_default" [kind "int"] [kind "string"] (true, true) false,
  clash "pair_unmarked_first" [kind "int"] [kind "string"] (false, true) false]

/-! ## 同じ並びの定義 -/

/-- 同じ並びの2つの定義（`blocks` は、`impl` ブロックの分け方） -/
def twice (name : String) (blocks : List (List Ctor)) (arity : Nat) : ExecCase :=
  let r := s!"R_{name}"
  let cs := blocks.flatten
  let ps := numbered (((cs.find? (·.params.length == arity)).map (·.params)).getD [])
  { name
    decls := kindDecls cs ++ [structDecl r] ++ blocks.map (implBlock r ·)
    body := ps.flatMap (fun (i, k) => k.setup s!"v_{i}" i) ++ [Form.decl.line r "v" (ps.map fun (i, _) => s!"v_{i}"), readLine "v"]
    expect := []
    ending := .reject (if (faults (cs.map Ctor.def)).isEmpty then ["文書では受理される定義"] else ["error:"]) }

def repeatCases : List ExecCase :=
  let c := fun (marked : Bool) (ps : List String) (number : Nat) => ({ marked, params := ps.map kind, number } : Ctor)
  [ twice "repeat_int" [[c false [] 1, c true ["int"] 2, c true ["int"] 3]] 1,
    twice "repeat_first_bare" [[c false ["int"] 2, c true ["int"] 3]] 1,
    twice "repeat_two" [[c false [] 1, c true ["int", "string"] 2, c true ["int", "string"] 3]] 2,
    twice "repeat_default" [[c false [] 1, c true [] 2]] 0,
    twice "repeat_alias" [[c false [] 1, c true ["int"] 2, c true ["alias"] 3]] 1,
    twice "repeat_blocks" [[c false [] 1, c true ["int"] 2], [c true ["int"] 3]] 1,
    twice "repeat_blocks_default" [[c false [] 1], [c true [] 2]] 0,
    twice "repeat_blocks_record" [[c false [] 1, c true ["point"] 2], [c true ["point"] 3]] 1 ]

/-! ## `overload` の付け忘れ -/

def markCases : List ExecCase :=
  let c := fun (marked : Bool) (ps : List String) (number : Nat) => ({ marked, params := ps.map kind, number } : Ctor)
  [ twice "mark_second" [[c false [] 1, c false ["int"] 2]] 1,
    twice "mark_third" [[c false [] 1, c true ["int"] 2, c false ["int", "int"] 3]] 2,
    twice "mark_after_overload" [[c true ["int"] 1, c false ["int", "string"] 2, c false [] 3]] 0,
    twice "mark_no_default" [[c false ["int"] 1, c false ["int", "int"] 2]] 1,
    twice "mark_all" [[c false [] 1, c false ["int"] 2, c false ["int", "int"] 3, c false ["int", "int", "int"] 4]] 3,
    twice "mark_blocks" [[c false [] 1], [c false ["string"] 2]] 1 ]

/-! ## コンストラクタでないものの多重定義 -/

/-- `overload` を付けられるのはコンストラクタだけである、という診断 -/
def onlyCtor : List String := ["'overload' is for constructors only"]

def methodCases : List ExecCase :=
  let r := "struct Rm { int k; }"
  let call := ["Rm r = Rm{k: 1};", "println(\"{r.k}\");"]
  [ refused "method_overload" [r, "impl Rm {\n    int get() { return 1; }\n    overload int get(int a) { return 2; }\n}"] call onlyCtor,
    refused "method_overload_alone" [r, "impl Rm {\n    overload int get(int a) { return 2; }\n}"] call onlyCtor,
    refused "method_overload_void" [r, "impl Rm {\n    overload void put(string s) { self.k = 2; }\n}"] call onlyCtor,
    refused "method_overload_static" [r, "impl Rm {\n    overload static int zero(int a) { return 2; }\n}"] call onlyCtor,
    refused "method_overload_operator" [r, "impl Rm {\n    overload operator Rm +(Rm o) { return Rm{k: self.k + o.k}; }\n}"] call onlyCtor,
    refused "method_overload_interface" [r, "interface Getter { int get(int a); }", "impl Rm for Getter {\n    overload int get(int a) { return 2; }\n}"] call onlyCtor,
    refused "method_overload_generic" ["struct Bm<T> { T v; }", "impl<T> Bm<T> {\n    overload int get(int a) { return 2; }\n}"] ["Bm<int> b = Bm<int>{v: 1};", "println(\"{b.v}\");"] onlyCtor,
    -- デストラクタは、オーバーロードできない
    refused "method_overload_destructor" [r, "impl Rm {\n    overload ~self() { println(\"end\"); }\n}"] call onlyCtor,
    refused "method_two_destructors" [r, "impl Rm {\n    ~self() { println(\"first\"); }\n    ~self() { println(\"second\"); }\n}"] call ["Only one destructor allowed"],
    refused "method_destructor_blocks" [r, "impl Rm {\n    ~self() { println(\"first\"); }\n}", "impl Rm {\n    ~self() { println(\"second\"); }\n}"] call ["error:"],
    -- 同じ名前のメソッドは、仮引数が違っても定義できない
    refused "method_same_name" [r, "impl Rm {\n    int get() { return 1; }\n    int get(int a) { return 2; }\n}"] call ["already has method 'get'"],
    refused "method_same_name_blocks" [r, "impl Rm {\n    int get() { return 1; }\n}", "impl Rm {\n    int get(string s) { return 2; }\n}"] call ["already has method 'get'"],
    refused "method_same_name_static" [r, "impl Rm {\n    static int make(int a) { return 1; }\n    static int make(string s) { return 2; }\n}"] call ["already has"] ]

end CmVerify.Items.Cm.Call02
