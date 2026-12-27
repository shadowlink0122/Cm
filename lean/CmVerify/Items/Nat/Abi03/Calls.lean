import CmVerify.Gen.Foreign

/-!
# Cの関数との、`int` より狭い整数の受け渡し

型ごとに、次の5つの向きの関数を、Cで書いた相手側と組にする。

- `take`: Cmから、Cの関数へ渡す
- `give`: Cの関数が返す
- `call`: Cmの関数を関数ポインタで渡し、Cから、狭い整数を渡して呼ぶ
- `ask`: Cmの関数を関数ポインタで渡し、Cから呼んで、狭い整数を受け取る
- `row`: 12個を並べて渡す（レジスタで渡る位置と、スタックで渡る位置）

渡す値は、上位のビットに関係の無い値が残っている `long` から、`as` で切り詰めて作る。
渡す側が拡張していないと、残っていた値が、Cの側の `int64_t` の値に現れる。
-/

namespace CmVerify.Items.Nat.Abi03

open CmVerify.Gen CmVerify.Gen.Generic CmVerify.Gen.Foreign

/-- `int` より狭い整数の型 -/
structure Narrow where
  leaf : Leaf
  width : Nat
  signed : Bool
  deriving Inhabited

namespace Narrow

def tag (n : Narrow) : String := n.leaf.kind.tag
def ty (n : Narrow) : String := n.leaf.kind.ty

/-- 値の数 -/
def count (n : Narrow) : Nat := if n.tag == "bool" then 2 else 2 ^ n.width

/-- 下位のビットが `v` の整数を、この型に切り詰めた値 -/
def wrap (n : Narrow) (v : Nat) : Int :=
  let low := v % n.count
  if n.signed && low ≥ n.count / 2 then (low : Int) - n.count else low

/-- `long` の式から切り詰めるCmの式（`bool` への `as` は、`0` でない値を全て真にするので、最下位のビットで決める） -/
def cut (n : Narrow) (e : String) : String := if n.tag == "bool" then s!"((({e}) & 1) != 0)" else s!"(({e}) as {n.ty})"

/-- `long` に広げるCmの式 -/
def widen (n : Narrow) (e : String) : String := if n.tag == "bool" then s!"(({e} ? 1 : 0) as long)" else s!"({e} as long)"

/-- `int64_t` の式から切り詰めるCの式 -/
def cutC (n : Narrow) (e : String) : String := if n.tag == "bool" then s!"(bool)(({e}) & 1)" else s!"({n.leaf.c})({e})"

end Narrow

def narrows : List Narrow := [⟨tiny, 8, true⟩, ⟨utiny, 8, false⟩, ⟨short, 16, true⟩, ⟨ushort, 16, false⟩, ⟨char, 8, false⟩, ⟨bool, 8, false⟩]

/-- 上位のビットに残す値（下位の16ビットは `0`） -/
def dirt : Int := 0x5A3C7E9D12F0000

/-- 12個の仮引数 -/
def twelve (f : Nat → String) : String := ", ".intercalate ((List.range 12).map f)

/-- 型の混ざった並び（この型の値は `b`、`e`、`h`、`j`） -/
def mixedC (n : Narrow) : String := s!"int64_t a, {n.leaf.c} b, double c, const char* d, {n.leaf.c} e, float f, int32_t g, {n.leaf.c} h, int64_t i, {n.leaf.c} j"
def mixedCm (n : Narrow) : String := s!"long a, {n.ty} b, double c, string d, {n.ty} e, float f, int g, {n.ty} h, long i, {n.ty} j"

/-- Cのソース -/
def cSource : String × String := ("narrow.c", "\n".intercalate (Foreign.prelude ++ narrows.flatMap (fun n =>
    let c := n.leaf.c
    let t := n.tag
    [s!"int64_t take_{t}({c} v) \{ return (int64_t)v; }",
     s!"int64_t used_{t}({c} v) \{ return (int64_t)v; }",
     s!"{c} give_{t}(int64_t v) \{ return {n.cutC "v"}; }",
     s!"int64_t call_{t}(int64_t (*f)({c}), int64_t v) \{ return f({n.cutC "v"}); }",
     s!"int64_t ask_{t}({c} (*f)(int64_t), int64_t v) \{ return (int64_t)f(v); }",
     s!"void row_{t}({twelve fun i => s!"{c} p{i}"}) \{ {" ".intercalate ((List.range 12).map fun i => s!"note((int64_t)p{i});")} }",
     s!"void mixed_{t}({mixedC n}) \{ note(a); note((int64_t)b); note((int64_t)(c * 2.0)); note(text_code(d)); note((int64_t)e); note((int64_t)(f * 2.0f)); note(g); note((int64_t)h); note(i); note((int64_t)j); }"])
  ++ ["int32_t c_sum(signed char a, short b, unsigned char c, unsigned short d) { return a + b + c + d; }", ""]))

/-- Cmの側の宣言 -/
def externs (n : Narrow) : List String :=
  let t := n.tag
  let T := n.ty
  Foreign.decls ++ [s!"extern \"C\" long take_{t}({T} v);", "\n".intercalate ["use libc {", s!"    long used_{t}({T} v);", "}"], s!"extern \"C\" {T} give_{t}(long v);", s!"extern \"C\" long call_{t}(long*({T}) f, long v);",
    s!"extern \"C\" long ask_{t}({T}*(long) f, long v);", s!"extern \"C\" void row_{t}({twelve fun i => s!"{T} p{i}"});", s!"extern \"C\" void mixed_{t}({mixedCm n});",
    -- Cへ渡すCmの関数
    fn s!"long taken_{t}({T} v)" [s!"return {n.widen "v"};"], fn s!"{T} given_{t}(long v)" [s!"return {n.cut "v"};"]]

def one (name : String) (n : Narrow) (decls body want : List String) : ExecCase :=
  { name := s!"{name}_{n.tag}", decls := externs n ++ decls, body, expect := lines want }

/-! ## 全ての値 -/

/-- 64ビットの符号付き整数に折り返す -/
def fold (h : Int) (v : Int) : Int := (BitVec.ofInt 64 (h * 31 + v)).toInt

/-- 全ての値で呼んだ結果の検査値 -/
def total (n : Narrow) : Int := (List.range n.count).foldl (fun h v => fold h (n.wrap v)) 7

/-- 全ての値について、`e`（変数 `x` は、上位のビットに値の残った `long`）の結果をまとめる -/
def every (name : String) (n : Narrow) (decls : List String) (e : String) : ExecCase :=
  one name n (decls ++ [fn s!"long {name}_all_{n.tag}()" ["long h = 7;", s!"long base = {dirt};", s!"for (int i = 0; i < {n.count}; i++) \{", "    long x = base + (i as long);", s!"    h = h * 31 + {e};", "}", "return h;"]])
    [say (hole s!"{name}_all_{n.tag}()")] [toString (total n)]

def everything (n : Narrow) : List ExecCase :=
  let t := n.tag
  [every "take" n [] s!"take_{t}({n.cut "x"})", every "used" n [] s!"used_{t}({n.cut "x"})", every "give" n [] (n.widen s!"give_{t}(x)"), every "pass" n [] s!"take_{t}(give_{t}(x))",
   every "call" n [] s!"call_{t}(taken_{t}, x)", every "ask" n [] s!"ask_{t}(given_{t}, x)",
   every "pointer" n [fn s!"long through_{t}(long*({n.ty}) f, {n.ty} v)" ["return f(v);"]] s!"through_{t}(take_{t}, {n.cut "x"})",
   every "generic" n [fn "<U> long make_and_take(U*(long) make, long*(U) taker, long v)" ["return taker(make(v));"]] s!"make_and_take<{n.ty}>(given_{t}, take_{t}, x)"]

/-! ## 位置と、渡す値の書き方 -/

/-- 位置ごとに違う値（符号のビットが立つ値と、立たない値が混ざる） -/
def spread (i : Nat) : Nat := i * 40503 + 0x80

def placed (n : Narrow) : List ExecCase :=
  let t := n.tag
  let base := s!"long base = {dirt};"
  let at_ := fun (i : Nat) => n.cut s!"base + {spread i}"
  let v := fun (i : Nat) => toString (n.wrap (spread i))
  [one "row" n [] [base, s!"row_{t}({twelve at_});", "show_seen();"] ((List.range 12).map v),
   one "mixed" n [] [base, s!"mixed_{t}(5000000001, {at_ 1}, 2.5, \"abc\", {at_ 2}, 1.5 as float, -7, {at_ 3}, -9, {at_ 5});", "show_seen();"] ["5000000001", v 1, "5", toString (textCode "abc"), v 2, "3", "-7", v 3, "-9", v 5],
   one "place" n [s!"struct Store_{t} \{ long before; {n.ty} v; long after_; }", s!"{n.ty} shared_{t} = {n.leaf.kind.lit 7};"]
     [base, s!"Store_{t} s = Store_{t}\{before: base, v: {at_ 1}, after_: base};", say (hole s!"take_{t}(s.v)"), s!"{n.ty}[3] cells = [{at_ 2}, {at_ 3}, {at_ 4}];", "for (int i = 0; i < 3; i++) { " ++ say (hole s!"take_{t}(cells[i])") ++ " }",
      s!"{n.ty}* p = &cells[1];", say (hole s!"take_{t}(*p)"), s!"shared_{t} = {at_ 5};", say (hole s!"take_{t}(shared_{t})"), say (hole s!"take_{t}({n.leaf.kind.lit 7})")]
     [v 1, v 2, v 3, v 4, v 3, v 5, toString (n.leaf.code 7)]]

/-- チュートリアルの例 -/
def tutorial : ExecCase :=
  { name := "tutorial", decls := ["extern \"C\" int c_sum(tiny a, short b, utiny c, ushort d);"]
    body := ["tiny a = -100;", "short b = -30000;", "utiny c = 200;", "ushort d = 60000;", "println(\"c_sum = {c_sum(a, b, c, d)}\");"], expect := lines ["c_sum = 30100"] }

#guard (narrows[0]!).wrap 0x19c == -100 && (narrows[1]!).wrap 0x19c == 156 && (narrows[5]!).wrap 3 == 1
-- 切り詰める前の値は、どの型でも、切り詰めた値と違う
#guard narrows.all fun n => (List.range 12).all fun i => dirt + (spread i : Int) != n.wrap (spread i)

end CmVerify.Items.Nat.Abi03
