import CmVerify.Item

/-!
# CM-MEM-07 への追加: ポインタと整数の変換と、要素の大きさの倍数でない差

`docs/architecture/codegen/pointers-ffi/pointers.md` は、次のように定めている。

- ポインタと整数は `as` で互いに変換でき、整数はアドレスになる（`0 as void*` は `null` である）
- ポインタどうしの差は、バイト単位の差を要素の大きさで割った商になり、倍数でない差でも不定の値にならない

| 名前の始まり | 形 |
|---|---|
| `integer_round_` | アドレスを整数にして関数へ渡し、ポインタへ戻して読み書きする |
| `integer_step_` | 整数にしたアドレスに、要素の大きさの倍数を足して、ポインタへ戻す |
| `integer_null` | `null` と `0` の変換 |
| `apart_` | 要素の大きさの倍数でない差（`0` の方向へ切り捨てた商になる） |
-/

namespace CmVerify.Items.Cm.Mem07Integers

/-- 指す先の型（名前、型、バイト数、4つの値、値を出力する式） -/
structure Elem where
  name : String
  ty : String
  size : Nat
  values : List String
  shown : List String
  read : String → String := id
  deriving Inhabited

def pointDecl : String := "struct Spot { int a; short b; long c; }"

def elems : List Elem := [
  { name := "utiny", ty := "utiny", size := 1, values := ["200", "7", "0", "255"], shown := ["200", "7", "0", "255"] },
  { name := "char", ty := "char", size := 1, values := ["'a'", "'b'", "'c'", "'d'"], shown := ["a", "b", "c", "d"] },
  { name := "short", ty := "short", size := 2, values := ["-5", "300", "-32768", "9"], shown := ["-5", "300", "-32768", "9"] },
  { name := "int", ty := "int", size := 4, values := ["10", "-20", "2147483647", "40"], shown := ["10", "-20", "2147483647", "40"] },
  { name := "long", ty := "long", size := 8, values := ["4294967298", "-2", "3", "4"], shown := ["4294967298", "-2", "3", "4"] },
  { name := "float", ty := "float", size := 4, values := ["0.5", "-2.25", "8.0", "1.5"], shown := ["0.5", "-2.25", "8", "1.5"] },
  { name := "double", ty := "double", size := 8, values := ["0.25", "-2.5", "16.0", "3.5"], shown := ["0.25", "-2.5", "16", "3.5"] },
  { name := "struct", ty := "Spot", size := 16, values := ["Spot{a: 1, b: 2, c: 3}", "Spot{a: 4, b: 5, c: 6}", "Spot{a: 7, b: 8, c: 9}", "Spot{a: 10, b: 11, c: 12}"], shown := ["3", "6", "9", "12"]
    read := fun e => s!"({e}).c" } ]

/-- アドレスを入れる整数の型 -/
def holders : List String := ["long", "ulong", "isize", "usize"]

def decls (e : Elem) : List String := if e.ty == "Spot" then [pointDecl] else []

/-- アドレスを整数にして関数へ渡し、読んで書く検査（書いた値は、次の要素と同じ値である） -/
def roundCase (e : Elem) (h : String) : ExecCase :=
  let fn := s!"{e.name}_{h}"
  let v := fun (i : Nat) => e.values[i]!
  { name := s!"integer_round_{fn}"
    decls := decls e ++ [s!"{e.ty} load_{fn}({h} place) \{ {e.ty}* p = place as {e.ty}*; return *p; }", s!"void store_{fn}({h} place, {e.ty} v) \{ *(place as {e.ty}*) = v; }"]
    body := [s!"{e.ty} x = {v 0};", s!"{e.ty} got = load_{fn}((&x) as {h});", s!"println(\"\{{e.read "got"}}\");", s!"{e.ty} next = {v 1};", s!"store_{fn}((&x) as {h}, next);", s!"println(\"\{{e.read "x"}}\");"]
    expect := [.exact e.shown[0]! s!"{h} にしたアドレスから読んだ値", .exact e.shown[1]! s!"{h} にしたアドレスへ書いた値"] }

/-- 要素の大きさの倍数を足したアドレスを、ポインタへ戻す検査 -/
def stepCase (e : Elem) : ExecCase :=
  { name := s!"integer_step_{e.name}", decls := decls e ++ [s!"{e.ty} at_{e.name}(long base, int i) \{ {e.ty}* p = (base + i * {e.size}) as {e.ty}*; return *p; }"]
    body := [s!"{e.ty}[4] xs = [{", ".intercalate e.values}];", "long base = (&xs[0]) as long;", "for (int i = 0; i < 4; i++) {", s!"    {e.ty} got = at_{e.name}(base, i);", s!"    println(\"\{{e.read "got"}}\");", "}",
      s!"{e.ty}* last = (base + {3 * e.size}) as {e.ty}*;", "println(\"{last == &xs[3]} {(&xs[2]) as long - base}\");"]
    expect := e.shown.map (.exact · s!"{e.size} バイトずつ進めたアドレスの値") ++ [.exact s!"true {2 * e.size}" "最後の要素のアドレスと、要素2つ分の差"] }

def nullCase : ExecCase :=
  { name := "integer_null", decls := ["bool empty(void* p) { return p == null; }", "void* place(long n) { return n as void*; }"]
    body := ["void* none = 0 as void*;", "void* some = 16 as void*;", "println(\"{none == null} {some == null}\");", "println(\"{none as long} {some as long}\");", "println(\"{empty(place(0))} {empty(place(4096))}\");",
      "int* p = null as int*;", "println(\"{p as long} {(0 as int*) == null}\");"]
    expect := [.exact "true false" "`0 as void*` と `16 as void*`", .exact "0 16" "整数へ戻した値", .exact "true false" "実行時の整数から作ったポインタ", .exact "0 true" "`null as int*` の整数と、`0 as int*`"] }

/-- 差を調べる型（名前、宣言、型、バイト数） -/
def gaps : List (String × List String × String × Nat) := [
  ("short", [], "short", 2), ("int", [], "int", 4), ("double", [], "double", 8), ("bytes3", ["struct Bytes3 { utiny a; utiny b; utiny c; }"], "Bytes3", 3),
  ("ints3", ["struct Ints3 { int a; int b; int c; }"], "Ints3", 12), ("longs3", ["struct Longs3 { long a; long b; long c; }"], "Longs3", 24), ("pointer", [], "int*", 8) ]

/-- 倍数でない差の検査 -/
def apartCase : String × List String × String × Nat → ExecCase
  | (n, ds, ty, size) =>
    let steps := [0, 1, size - 1, size, size + 1, 2 * size - 1, 2 * size, 3 * size + 1]
    { name := s!"apart_{n}", decls := ds ++ [s!"long apart_{n}({ty}* p, {ty}* q) \{ return p - q; }"]
      body := [s!"{ty}* base = 65536 as {ty}*;", s!"int[{steps.length}] steps = [{", ".intercalate (steps.map toString)}];", s!"for (int i = 0; i < {steps.length}; i++) \{",
        s!"    {ty}* far = (65536 + steps[i]) as {ty}*;", s!"    println(\"\{apart_{n}(far, base)} \{apart_{n}(base, far)}\");", "}"]
      expect := steps.map fun (d : Nat) => .exact s!"{(d / size : Nat)} {-((d / size : Nat) : Int)}" s!"{d} バイトの差（要素は {size} バイト）" }

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [
  { name := "integers", cases := elems.flatMap (fun e => holders.map (roundCase e)) ++ elems.map stepCase ++ [nullCase] },
  { name := "apart", cases := gaps.map apartCase } ]

def item : Item := { id := "CM-MEM-07", minCases := 48, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Mem07Integers
