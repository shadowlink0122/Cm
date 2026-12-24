import CmVerify.Items.Cm.Mem01.Types

/-!
# CM-MEM-01 の、`__sizeof__` と `__alignof__` の値の検査

型ごとに、`__sizeof__(T)` と `__alignof__(T)` の値が、規則から求めた値と一致することを確かめる。

- 式に直接書く形（`size_`、`align_`）
- 値を返すだけの関数にして呼ぶ形（`sizeof_`、`alignof_`、`sizeof32_`、`alignof32_`）。同じ関数を、証明の対象にもする
- `typedef` の別名を書く形（`alias_`）
- 定数の式として使う形（`const_`）: グローバルとローカルの `const`、グローバル変数と `static` の変数の初期化子、固定長配列の要素の数、算術の式
- 式を渡す形（`expr_`）: `sizeof(x)`
- ジェネリック関数の中の `__sizeof__(T)`（`generic_`）

`__sizeof__` と `__alignof__` の結果の型は `uint` である（`docs/tutorials/ja/stdlib/mem.md` の `size_of` と `align_of` の戻り値と同じ）。
証明の対象の関数は、戻り値の型を `ulong` にしたもの（`uint` からの拡大が入る）と、`uint` にしたものを用意する。
-/

namespace CmVerify.Items.Cm.Mem01

open CmVerify.Gen
open CmVerify.Spec

/-- `__sizeof__(T)` を式に直接書く検査 -/
def sizeCase (t : CmTy) : Option ExecCase :=
  t.size.map fun n =>
    { name := s!"size_{t.tag}"
      decls := t.decls
      body := [printAll [s!"__sizeof__({t.src})"]]
      expect := [Line.exact (toString n) s!"__sizeof__({t.src})"] }

/-- `__alignof__(T)` を式に直接書く検査 -/
def alignCase (t : CmTy) : Option ExecCase :=
  t.align.map fun n =>
    { name := s!"align_{t.tag}"
      decls := t.decls
      body := [printAll [s!"__alignof__({t.alignSrc})"]]
      expect := [Line.exact (toString n) s!"__alignof__({t.alignSrc})"] }

/-- 値を返すだけの関数の種類 -/
structure Probe where
  /-- 関数の名前の先頭 -/
  stem : String
  /-- 戻り値の型 -/
  ret : String
  /-- 戻り値の幅（ビット数） -/
  width : Nat
  /-- アライメントを返すかどうか（偽なら大きさ） -/
  isAlign : Bool
  deriving Inhabited

/-- 大きさを `ulong` で返す関数 -/
def probeSize : Probe := { stem := "sizeof", ret := "ulong", width := 64, isAlign := false }
/-- アライメントを `ulong` で返す関数 -/
def probeAlign : Probe := { stem := "alignof", ret := "ulong", width := 64, isAlign := true }
/-- 大きさを `uint` で返す関数 -/
def probeSize32 : Probe := { stem := "sizeof32", ret := "uint", width := 32, isAlign := false }
/-- アライメントを `uint` で返す関数 -/
def probeAlign32 : Probe := { stem := "alignof32", ret := "uint", width := 32, isAlign := true }

namespace Probe

/-- 関数の名前 -/
def fnName (k : Probe) (t : CmTy) : String := s!"{k.stem}_{t.tag}"

/-- 関数が返す式 -/
def expr (k : Probe) (t : CmTy) : String :=
  if k.isAlign then s!"__alignof__({t.alignSrc})" else s!"__sizeof__({t.src})"

/-- 関数の定義 -/
def source (k : Probe) (t : CmTy) : String :=
  s!"{k.ret} {k.fnName t}() \{ return {k.expr t}; }"

/-- 規則から求めた値 -/
def value (k : Probe) (t : CmTy) : Option Nat := if k.isAlign then t.align else t.size

/-- 規則から求めた値を表すLeanの式（定理の右辺） -/
def term (k : Probe) (t : CmTy) : String :=
  let fn := if k.isAlign then "Spec.Layout.alignOf" else "Spec.Layout.sizeOf"
  s!"(Spec.Layout.word {k.width} ({fn} {t.ty.term}))"

/-- 関数を呼んで、戻り値を出力する文 -/
def call (k : Probe) (t : CmTy) : String := printAll [s!"{k.fnName t}()"]

/-- 関数を呼ぶ検査 -/
def execCase (k : Probe) (t : CmTy) : Option ExecCase :=
  (k.value t).map fun n =>
    { name := k.fnName t
      decls := t.decls ++ [k.source t]
      body := [k.call t]
      expect := [Line.exact (toString n) (k.expr t)] }

/-- 関数を、証明の対象にする -/
def proofCase (k : Probe) (t : CmTy) : Option ProofCase :=
  (k.value t).map fun _ =>
    { name := k.fnName t
      decls := t.decls ++ [k.source t]
      call := k.call t
      binders := []
      irArgs := []
      val := k.term t
      imports := ["CmVerify.Spec.Layout"] }

end Probe

/-- 証明の対象にする型（生成した並べ替えの構造体は、実行の照合だけにする） -/
def proofTypes : List CmTy :=
  prims ++ [pInt, pVoid, pMixed, ppInt, fnBinary, string, cstring, named, sliceLong] ++
  [arrayTy int 3, arrayTy tiny 5, arrayTy (arrayTy int 4) 3, arrayTy mixed 4, arrayTy outer 3, arrayTy shape 2] ++
  records ++ genericRecords ++ enums

/-- `uint` を返す関数も用意する型 -/
def proofTypes32 : List CmTy :=
  [tiny, long, pInt, named, arrayTy int 3, mixed, inner, outer, deep, pairOf tiny long, color, shape, slot, intOrChar]

/-- 関数の種類と型の、全ての組 -/
def probes : List (Probe × CmTy) :=
  proofTypes.flatMap (fun t => [(probeSize, t), (probeAlign, t)]) ++
  proofTypes32.flatMap (fun t => [(probeSize32, t), (probeAlign32, t)])

/-- 値を返すだけの関数を呼ぶ検査 -/
def probeCases : List ExecCase := probes.filterMap fun (k, t) => k.execCase t

/-- 証明の対象 -/
def proofCases : List ProofCase := probes.filterMap fun (k, t) => k.proofCase t

/-- `typedef` の別名に `__sizeof__` と `__alignof__` を当てる検査（別名は、元の型と同じ配置である） -/
def aliasCase (t : CmTy) : Option ExecCase :=
  match t.size, t.align with
  | some s, some a =>
    let name := "Same" ++ camel t.tag
    some { name := s!"alias_{t.tag}"
           decls := t.decls ++ [s!"typedef {name} = {t.varSrc};"]
           body := [printAll [s!"__sizeof__({name})", s!"__alignof__({name})"]]
           expect := [Line.exact s!"{s} {a}" s!"typedef {name} = {t.varSrc}; の大きさとアライメント"] }
  | _, _ => none

/-- 別名で確かめる型 -/
def aliasTypes : List CmTy := [tiny, long, double, mixed, outer, pairOf tiny long, color, shape, intOrChar, pInt]

/-- 定数の式として使う検査の、1つ分 -/
structure ConstUse where
  name : String
  decls : List String := []
  body : List String
  /-- 出力されるはずの値（規則から求めた値。決まらなければ `none`） -/
  values : List (Option Nat)
  what : String
  deriving Inhabited

/-- 定数の式として使う検査にする -/
def ConstUse.toCase (u : ConstUse) : Option ExecCase :=
  (u.values.mapM id).map fun vs =>
    { name := s!"const_{u.name}", decls := u.decls, body := u.body
      expect := [Line.exact (numbers vs) u.what] }

/-- 2つの値の和 -/
def addOpt (a b : Option Nat) : Option Nat :=
  match a, b with
  | some x, some y => some (x + y)
  | _, _ => none

/-- 値の倍数 -/
def mulOpt (a : Option Nat) (k : Nat) : Option Nat := a.map (· * k)

/-- `struct Buffer { tiny[sizeof(long)] raw; tiny tail; }` の配置（要素の数は、`long` の大きさ） -/
def bufferTy : Option Layout.Ty :=
  long.size.map fun n => .struct [.array (.prim .tiny) n, .prim .tiny]

/-- 定数の式として使う検査 -/
def constUses : List ConstUse :=
  [ -- グローバルの `const`（`uint`、`ulong`、`int`、`long` で受ける）
    { name := "global_uint"
      decls := mixed.decls ++ outer.decls ++
        ["const uint G_MIXED_SIZE = __sizeof__(Mixed);", "const uint G_OUTER_ALIGN = __alignof__(Outer);"]
      body := [printAll ["G_MIXED_SIZE", "G_OUTER_ALIGN"]]
      values := [mixed.size, outer.align]
      what := "グローバルの const uint" },
    { name := "global_ulong"
      decls := outer.decls ++ deep.decls ++
        ["const ulong G_OUTER_SIZE = __sizeof__(Outer);", "const ulong G_DEEP_ALIGN = __alignof__(Deep);"]
      body := [printAll ["G_OUTER_SIZE", "G_DEEP_ALIGN"]]
      values := [outer.size, deep.align]
      what := "グローバルの const ulong" },
    { name := "global_int"
      decls := inner.decls ++ shape.decls ++
        ["const int G_INNER_SIZE = __sizeof__(Inner);", "const long G_SHAPE_SIZE = __sizeof__(Shape);"]
      body := [printAll ["G_INNER_SIZE", "G_SHAPE_SIZE"]]
      values := [inner.size, shape.size]
      what := "グローバルの const int と const long" },
    -- ローカルの `const`
    { name := "local"
      decls := mixed.decls ++ deep.decls
      body := ["const uint local_size = __sizeof__(Deep);", "const uint local_align = __alignof__(Mixed);",
               "const ulong local_wide = __sizeof__(Mixed[4]);", printAll ["local_size", "local_align", "local_wide"]]
      values := [deep.size, mixed.align, (arrayTy mixed 4).size]
      what := "ローカルの const" },
    -- グローバル変数の初期化子
    { name := "global_variable"
      decls := outer.decls ++ slot.decls ++
        ["ulong g_outer_size = __sizeof__(Outer);", "uint g_slot_size = __sizeof__(Slot);",
         "uint g_slot_align = __alignof__(Slot);"]
      body := [printAll ["g_outer_size", "g_slot_size", "g_slot_align"]]
      values := [outer.size, slot.size, slot.align]
      what := "グローバル変数の初期化子" },
    -- `static` の変数の初期化子
    { name := "static_variable"
      decls := outer.decls
      body := ["static uint kept_size = __sizeof__(Outer);", "static uint kept_align = __alignof__(Outer);",
               printAll ["kept_size", "kept_align"]]
      values := [outer.size, outer.align]
      what := "static の変数の初期化子" },
    -- 算術の式
    { name := "arithmetic"
      decls := mixed.decls ++ outer.decls
      body := ["uint twice = __sizeof__(Mixed) * 2;",
               "ulong sum = __sizeof__(Mixed) as ulong + __sizeof__(Outer) as ulong;",
               printAll ["twice", "sum", "__sizeof__(Mixed) + __alignof__(Mixed)"]]
      values := [mulOpt mixed.size 2, addOpt mixed.size outer.size, addOpt mixed.size mixed.align]
      what := "算術の式の中" },
    -- 関数の実引数と戻り値
    { name := "argument"
      decls := inner.decls ++ ["ulong pass_size(ulong n) { return n + 1; }"]
      body := [printAll ["pass_size(__sizeof__(Inner))", "pass_size(__alignof__(Inner))"]]
      values := [addOpt inner.size (some 1), addOpt inner.align (some 1)]
      what := "関数の実引数" },
    -- 固定長配列の要素の数（`docs/tutorials/ja/basics/arrays.md` の「プリミティブ・ポインタ・その固定長配列のsizeof」）
    { name := "array_length_int"
      body := ["int[sizeof(int)] d;", printAll ["d.len()", "__sizeof__(d)"]]
      values := [int.size, mulOpt int.size 4]
      what := "int[sizeof(int)] の要素の数と大きさ" },
    { name := "array_length_prims"
      body := ["tiny[sizeof(long)] a;", "tiny[sizeof(short) + 1] b;", "tiny[sizeof(double) * 2] c;",
               "tiny[sizeof(tiny)] e;", printAll ["a.len()", "b.len()", "c.len()", "e.len()"]]
      values := [long.size, addOpt short.size (some 1), mulOpt double.size 2, tiny.size]
      what := "プリミティブの sizeof を書いた要素の数" },
    { name := "array_length_pointer"
      body := ["tiny[sizeof(int*)] a;", "tiny[sizeof(int[3])] b;", printAll ["a.len()", "b.len()"]]
      values := [pInt.size, (arrayTy int 3).size]
      what := "ポインタと固定長配列の sizeof を書いた要素の数" },
    { name := "array_length_field"
      decls := ["struct Buffer { tiny[sizeof(long)] raw; tiny tail; }"]
      body := ["Buffer b;", printAll ["b.raw.len()", "__sizeof__(Buffer)", "(&b.tail) as long - (&b) as long"]]
      values := [long.size, bufferTy.bind Layout.sizeOf, bufferTy.bind fun t => Layout.offsetAt t [1]]
      what := "フィールドの固定長配列の要素の数に書いた sizeof" } ]

/-- 定数の式として使う検査 -/
def constCases : List ExecCase := constUses.filterMap (·.toCase)

/--
式を渡す `sizeof` の検査（式の型の大きさになる）。
`docs/design/cm_grammar.md` に `'sizeof' unary_expr` の形があるが、値を説明した文は無いので、型を渡した場合と同じ値とした。
-/
def exprCases : List ExecCase :=
  let mk (name : String) (decls body : List String) (values : List (Option Nat)) (what : String) : Option ExecCase :=
    (values.mapM id).map fun vs =>
      { name := s!"expr_{name}", decls, body, expect := [Line.exact (numbers vs) what] }
  [ mk "variable" (inner.decls ++ outer.decls)
      ["Inner x;", "long y = 0;", "Outer z;", printAll ["sizeof(x)", "sizeof(y)", "__sizeof__(z)"]]
      [inner.size, long.size, outer.size] "変数を渡した sizeof",
    mk "field" outer.decls
      ["Outer z;", printAll ["sizeof(z.i)", "sizeof(z.i.l)", "sizeof(z.h)", "sizeof(z.s)"]]
      [inner.size, long.size, tiny.size, short.size] "フィールドを渡した sizeof",
    mk "array" mixed.decls
      ["int[3] a;", "Mixed[4] b;", printAll ["sizeof(a)", "sizeof(b)", "sizeof(a[0])", "sizeof(b[1])"]]
      [(arrayTy int 3).size, (arrayTy mixed 4).size, int.size, mixed.size] "配列と要素を渡した sizeof",
    mk "keyword" (mixed.decls ++ shape.decls)
      [printAll ["sizeof(Mixed)", "sizeof(long)", "sizeof(Shape)", "sizeof(int[3])"]]
      [mixed.size, long.size, shape.size, (arrayTy int 3).size] "sizeof と書いた形（__sizeof__ の別名）" ].filterMap id

/-- ジェネリック関数の中の `__sizeof__(T)` を、実引数の型から型引数が決まる形で確かめる型 -/
def genericArgs : List (CmTy × String) :=
  [ (tiny, "1 as tiny"), (short, "2 as short"), (int, "3"), (long, "4 as long"), (double, "5.5"), (bool, "true"),
    (char, "'c'") ]

/-- ジェネリック関数の宣言 -/
def genericDecls : List String :=
  [ "<T> uint size_by_value(T x) { return __sizeof__(T); }",
    "<T> uint size_by_pointer(T* p) { return __sizeof__(T); }",
    "<T, U> uint size_of_second(T x, U y) { return __sizeof__(U); }" ]

/--
ジェネリック関数の中の `__sizeof__(T)` の検査。
`docs/architecture/codegen/pointers-ffi/pointers.md` が、「ジェネリクス内の `__sizeof__(T)` も単相化後に同様の定数へ落ちる」と書いている。
-/
def genericCases : List ExecCase :=
  let byValue := genericArgs.filterMap fun (t, lit) =>
    t.size.map fun n =>
      ({ name := s!"generic_value_{t.tag}"
         decls := genericDecls
         body := [s!"{t.varSrc} x = {lit};", printAll ["size_by_value(x)"]]
         expect := [Line.exact (toString n) s!"T が {t.src} のときの __sizeof__(T)"] } : ExecCase)
  let byPointer := (genericArgs.map (·.1) ++ [mixed, inner, outer]).filterMap fun t =>
    t.size.map fun n =>
      ({ name := s!"generic_pointer_{t.tag}"
         decls := t.decls ++ genericDecls
         body := [s!"{t.varSrc}[2] arr;", printAll ["size_by_pointer(&arr[0])"]]
         expect := [Line.exact (toString n) s!"T* の仮引数から T が {t.src} に決まるときの __sizeof__(T)"] } : ExecCase)
  let records := [mixed, inner, outer, deep].filterMap fun t =>
    t.size.map fun n =>
      ({ name := s!"generic_value_{t.tag}"
         decls := t.decls ++ genericDecls
         body := [s!"{t.varSrc} x;", printAll ["size_by_value(x)"]]
         expect := [Line.exact (toString n) s!"T が {t.src} のときの __sizeof__(T)"] } : ExecCase)
  let second := [(tiny, long), (long, tiny), (int, short)].filterMap fun (a, b) =>
    b.size.map fun n =>
      ({ name := s!"generic_second_{a.tag}_{b.tag}"
         decls := genericDecls
         body := [s!"{a.varSrc} x = 1 as {a.src};", s!"{b.varSrc} y = 2 as {b.src};", printAll ["size_of_second(x, y)"]]
         expect := [Line.exact (toString n) s!"2つ目の型引数が {b.src} のときの __sizeof__(U)"] } : ExecCase)
  byValue ++ records ++ byPointer ++ second

end CmVerify.Items.Cm.Mem01
