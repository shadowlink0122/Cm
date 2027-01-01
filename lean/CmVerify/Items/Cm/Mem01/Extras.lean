import CmVerify.Items.Cm.Mem01.Consts

/-!
# CM-MEM-01 の、そのほかの検査

- 文書の例（`example_`）: `docs/tutorials/ja/basics/variables.md` の「型のサイズ」の例と、`docs/tutorials/ja/stdlib/mem.md` の「型情報」の例
- 大きさと実際の配置が食い違わないこと（`consistent_`）: 配置の値を文書が定めていない型でも、`__sizeof__` の値と、配列の要素の間隔は一致する
  - `docs/architecture/codegen/pointers-ffi/pointers.md` が、「`__sizeof__(T)` はDataLayoutに基づくコンパイル時定数に解決され」と書いている
- `__alignof__` に、`typedef` の別名を使わずに型を書く形（`align_direct_`）
- 今の `cm` で誤る、ジェネリック関数の中の形（`generic_name_`、`generic_array_`、`generic_align_`）
-/

namespace CmVerify.Items.Cm.Mem01

open CmVerify.Gen
open CmVerify.Spec

/-- 「型のサイズ」の例を、文書に書かれたとおりに動かす検査（`Pair` の名前だけ、他の検査の宣言と重ならないように変える） -/
def variablesExample : Option ExecCase :=
  ([color.size, shape.size, slot.size, intOrChar.size, shape.align].mapM id).map fun vs =>
    { name := "example_variables"
      decls := dedup (color.decls ++ shape.decls ++ slot.decls ++ intOrChar.decls)
      body := ["println(\"{__sizeof__(Color)}\");", "println(\"{__sizeof__(Shape)}\");",
               "println(\"{__sizeof__(Slot)}\");", "println(\"{__sizeof__(IntOrChar)}\");",
               "println(\"{__alignof__(Shape)}\");"]
      expect := (vs.zip ["__sizeof__(Color)", "__sizeof__(Shape)", "__sizeof__(Slot)", "__sizeof__(IntOrChar)",
                         "__alignof__(Shape)"]).map fun (v, what) => Line.exact (toString v) what }

/-- `mem.md` の「型情報」の例（`size_of<int>()` は「4」、`align_of<double>()` は「8」） -/
def memExample : Option ExecCase :=
  match int.size, double.align with
  | some s, some a =>
    some { name := "example_mem"
           imports := ["std::mem::{size_of, align_of}"]
           body := ["uint s = size_of<int>();", "uint a = align_of<double>();", printAll ["s", "a"]]
           expect := [Line.exact s!"{s} {a}" "size_of<int>() と align_of<double>()"] }
  | _, _ => none

/-- `pointers.md` の `__sizeof__` の例（`struct Node { int value; Node* next; }` は16バイト） -/
def nodeExample : Option ExecCase :=
  (Layout.sizeOf (.struct [.prim .int, .pointer])).map fun n =>
    { name := "example_node"
      decls := ["struct Node { int value; Node* next; }", "long node_size() { return __sizeof__(Node) as long; }"]
      body := [printAll ["node_size()"]]
      expect := [Line.exact (toString n) "__sizeof__(Node) as long"] }

/-- 文書の例 -/
def exampleCases : List ExecCase := [variablesExample, memExample, nodeExample].filterMap id

/--
大きさと実際の配置が食い違わないことの検査。
`decls` は型の宣言、`ty` は型の名前、`last` は最後のフィールドの名前である（フィールドの無い型は `none`）。

- `__sizeof__` の値が、配列の要素の間隔と同じである
- 最後のフィールドが、`__sizeof__` の値の内側にある
-/
def consistentCase (name : String) (decls : List String) (ty : String) (last : Option String)
    (prelude : List String := []) : ExecCase :=
  let stride := "(&arr[1]) as long - (&arr[0]) as long"
  match last with
  | some f =>
    { name := s!"consistent_{name}"
      decls
      body := prelude ++
              [s!"{ty}[3] arr;", s!"long size = __sizeof__({ty}) as long;", s!"long stride = {stride};",
               s!"long last = (&arr[0].{f}) as long - (&arr[0]) as long;",
               printAll ["size == stride", "last < size"]]
      expect := [Line.exact "true true" s!"{ty} の __sizeof__ が要素の間隔と同じで、最後のフィールドがその内側にあること"] }
  | none =>
    { name := s!"consistent_{name}"
      decls
      body := prelude ++
              [s!"{ty}[3] arr;", s!"long size = __sizeof__({ty}) as long;", s!"long stride = {stride};",
               printAll ["size == stride"]]
      expect := [Line.exact "true" s!"{ty} の __sizeof__ が要素の間隔と同じであること"] }

/--
配置の値を文書が定めていない型の検査。

- インターフェースへのポインタをフィールドに持つ構造体（インターフェースへのポインタの大きさは、文書の読み方が分かれるので、値は規定しない。`Spec/Layout.lean` の先頭の説明）
- フィールドの無い構造体と、それをフィールドに持つ構造体（大きさを定めた文書が無い）
- ペイロードが9バイトのペイロード付きenumとtypedefユニオン（`4 + N` が4の倍数にならないので、値は規定しない）
-/
def consistentCases : List ExecCase :=
  [ consistentCase "interface_pointer"
      (named.decls ++ ["struct HasNamedRef { tiny t; Named* n; tiny u; }"]) "HasNamedRef" (some "u"),
    consistentCase "interface_pointer_alone" (named.decls ++ ["typedef NamedRef = Named*;"]) "NamedRef" none,
    -- 対照: インターフェース値と、構造体へのポインタのフィールド
    consistentCase "interface_value"
      (named.decls ++ ["struct HasNamedValue { tiny t; Named n; tiny u; }"]) "HasNamedValue" (some "u"),
    consistentCase "struct_pointer"
      (named.decls ++ ["struct HasTaggedRef { tiny t; Tagged* n; tiny u; }"]) "HasTaggedRef" (some "u"),
    consistentCase "empty_struct" ["struct Empty {}"] "Empty" none,
    consistentCase "empty_field" ["struct Empty {}", "struct HasEmpty { tiny t; Empty e; tiny u; }"] "HasEmpty" (some "u"),
    consistentCase "odd_enum" ["struct Nine { tiny[9] b; }", "enum OddEnum { Nothing, Filled(Nine) }"] "OddEnum" none
      (prelude := ["Nine keep_nine;"]),
    consistentCase "odd_union" ["struct Nine { tiny[9] b; }", "typedef OddUnion = int | Nine;"] "OddUnion" none
      (prelude := ["Nine keep_nine;"]) ]

/--
型の値を、プログラムのどこでも作らない形の検査（今の `cm` で、実際の配置が宣言と違うものになる）。
ほかの検査は、同じ型のローカル変数を置いて、この形を避けている（`CmTy.prelude`）。

- ジェネリック構造体の具体化を、構造体のフィールドの型としてだけ使う
- ジェネリック構造体の具体化を、固定長配列の要素の型としてだけ使い、要素の位置だけを取る
- 構造体を、typedefユニオンの変種としてだけ使う
- 構造体を、ペイロード付きenumのペイロードとしてだけ使う
-/
def unusedCases : List ExecCase :=
  [ consistentCase "unused_specialization"
      ["struct Both<T> { T x; T y; }", "struct Span { Both<int> v; int z; }"] "Span" (some "z"),
    consistentCase "unused_element" ["struct Both<T> { T x; T y; }"] "Both<int>" (some "y"),
    consistentCase "unused_payload"
      ["struct Wide { long a; long b; }", "typedef IntOrWide = int | Wide;"] "IntOrWide" none,
    consistentCase "unused_enum_payload"
      ["struct Wide { long a; long b; }", "enum Holder { Nothing, Filled(Wide) }"] "Holder" none ]

/--
`__alignof__` に、`typedef` の別名を使わずに型を書く検査。
`docs/tutorials/ja/basics/variables.md` の「アライメントは `__alignof__(型)` で取得できます」から、型をそのまま書ける。
今の `cm` は、後ろに `[N]` や `[]` の付く型と、`*` が2つ以上付く型を、構文エラーにする。
-/
def alignDirectCases : List ExecCase :=
  let mk (t : CmTy) : Option ExecCase :=
    t.align.map fun a =>
      { name := s!"align_direct_{t.tag}"
        decls := t.decls
        body := [s!"uint a = __alignof__({t.src});", printAll ["a"]]
        expect := [Line.exact (toString a) s!"__alignof__({t.src})"] }
  -- スライスは、要素のアライメントが8のものを使う（今の `cm` は、スライスのアライメントとして、要素のアライメントを返す）
  [ppInt, arrayTy int 3, sliceLong, arrayTy mixed 4].filterMap mk

/--
ジェネリック関数の中の、今の `cm` で誤る形。

- 型パラメータの名前が、大文字1文字でない（`Elem`）
- 型パラメータを要素にした固定長配列の型（`T[4]`）
- `__alignof__(T)`
-/
def genericBrokenCases : List ExecCase :=
  let mk (name decl call : String) (lit : String) (t : CmTy) (value : Option Nat) (what : String) : Option ExecCase :=
    value.map fun n =>
      { name := s!"generic_{name}_{t.tag}"
        decls := [decl]
        body := [s!"{t.varSrc} x = {lit};", printAll [s!"{call}(x)"]]
        expect := [Line.exact (toString n) what] }
  [ mk "name" "<Elem> uint size_by_name(Elem x) { return __sizeof__(Elem); }" "size_by_name" "1 as tiny" tiny tiny.size
      "型パラメータの名前が Elem で、型引数が tiny のときの __sizeof__(Elem)",
    mk "name" "<Elem> uint size_by_name(Elem x) { return __sizeof__(Elem); }" "size_by_name" "3" int int.size
      "型パラメータの名前が Elem で、型引数が int のときの __sizeof__(Elem)",
    mk "array" "<T> uint size_of_four(T x) { return __sizeof__(T[4]); }" "size_of_four" "1 as tiny" tiny (arrayTy tiny 4).size
      "型引数が tiny のときの __sizeof__(T[4])",
    mk "array" "<T> uint size_of_four(T x) { return __sizeof__(T[4]); }" "size_of_four" "3" int (arrayTy int 4).size
      "型引数が int のときの __sizeof__(T[4])",
    mk "align" "<T> uint align_by_value(T x) { return __alignof__(T); }" "align_by_value" "1 as tiny" tiny tiny.align
      "型引数が tiny のときの __alignof__(T)",
    mk "align" "<T> uint align_by_value(T x) { return __alignof__(T); }" "align_by_value" "3" int int.align
      "型引数が int のときの __alignof__(T)" ].filterMap id

end CmVerify.Items.Cm.Mem01
