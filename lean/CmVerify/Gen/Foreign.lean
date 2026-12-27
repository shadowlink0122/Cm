import CmVerify.Gen.Generic

/-!
# Cの関数との、値の受け渡し

Cmの型ごとに、Cでの型と、番号で決まる値（`CmVerify/Gen/Generic.lean` の表と同じ値）のCの式を、1つの表（`Leaf`）にする。

Cの側では、受け取った値を、64ビットの整数にして記録する。
Cmの側は、記録された整数を1行に1つずつ出力するので、どの値が違うかが分かる。

- 整数、`bool`、`char` は、その値
- 浮動小数は、ビット列
- `string` は、文字列のバイトから計算した検査値
- ポインタは、指す先の値
-/

namespace CmVerify.Gen.Foreign

open CmVerify.Spec CmVerify.Gen.Generic

/-- Cの関数へ渡せる値の型 -/
structure Leaf where
  /-- Cmの側の表 -/
  kind : Kind
  /-- Cでの型 -/
  c : String
  /-- Cの式を、記録する整数にするCの式 -/
  note : String → String
  /-- 番号の値を記録した整数 -/
  code : Nat → Int
  /-- 番号の値を作るCの式 -/
  make : Nat → String
  deriving Inhabited

/-- 64ビットの符号付き整数としての値 -/
def signed (v : Int) : Int := if v ≥ 2 ^ 63 then v - 2 ^ 64 else v

def integer (n : Num) (c : String) : Leaf :=
  { kind := n.kind, c, note := fun e => s!"(int64_t)({e})", code := fun k => signed (n.value k)
    make := fun k => if n.value k > IntTy.long.maxVal then s!"({c})UINT64_C({n.value k})" else s!"({c})INT64_C({n.value k})" }

def tiny : Leaf := integer nums[0]! "int8_t"
def utiny : Leaf := integer nums[1]! "uint8_t"
def short : Leaf := integer nums[2]! "int16_t"
def ushort : Leaf := integer nums[3]! "uint16_t"
def int : Leaf := integer nums[4]! "int32_t"
def uint : Leaf := integer nums[5]! "uint32_t"
def long : Leaf := integer nums[6]! "int64_t"
def ulong : Leaf := integer nums[7]! "uint64_t"
def isize : Leaf := integer nums[8]! "int64_t"
def usize : Leaf := integer nums[9]! "uint64_t"

def bool : Leaf :=
  { kind := Generic.bool, c := "bool", note := fun e => s!"(int64_t)({e})", code := fun k => if k % 2 == 0 then 1 else 0, make := fun k => toString (k % 2 == 0) }

def char : Leaf :=
  { kind := Generic.char, c := "unsigned char", note := fun e => s!"(int64_t)({e})", code := fun k => (charValue k).toNat, make := fun k => toString (charValue k).toNat }

def float : Leaf :=
  { kind := Generic.float, c := "float", note := fun e => s!"float_bits({e})", code := fun k => ((Float.ofRat Float.binary32 (floatNum false false k) 8 false : Nat) : Int)
    make := fun k => floatLit (floatNum false false k) ++ "f" }

def double : Leaf :=
  { kind := Generic.double, c := "double", note := fun e => s!"double_bits({e})", code := fun k => signed ((Float.ofRat Float.binary64 (floatNum true false k) 8 false : Nat) : Int)
    make := fun k => floatLit (floatNum true false k) }

/-- 文字列の検査値（バイトの位置で重みを変える） -/
def textCode (s : String) : Int := (s.toUTF8.toList.foldl (fun (h : Nat) b => (h * 31 + b.toNat) % 1000003) 7 : Nat)

def text : Leaf :=
  { kind := Generic.text, c := "const char*", note := fun e => s!"text_code({e})", code := fun k => textCode (word k), make := fun k => "\"" ++ word k ++ "\"" }

/-- `int` のポインタ（Cmとの間で、別の配列の要素を指す） -/
def ref : Leaf :=
  { kind := Generic.ref, c := "int32_t*", note := fun e => s!"(int64_t)*({e})", code := fun k => 5000 + k % 32 * 3, make := fun k => s!"&cells[{k % 32}]" }

/-! ## 記録と出力 -/

/-- Cのソースの最初の部分（`note` で記録する。`cells` は、ポインタの値の指す先） -/
def prelude : List String := [
  "#include <stdarg.h>", "#include <stdbool.h>", "#include <stdint.h>", "#include <string.h>",
  "static int64_t seen[128];", "static int count;",
  "static void note(int64_t v) { if (count < 128) seen[count] = v; count++; }",
  "static inline int64_t float_bits(float v) { uint32_t b; memcpy(&b, &v, 4); return (int64_t)b; }",
  "static inline int64_t double_bits(double v) { int64_t b; memcpy(&b, &v, 8); return b; }",
  "static inline int64_t text_code(const char* s) { int64_t h = 7; for (; *s; s++) h = (h * 31 + (unsigned char)*s) % 1000003; return h; }",
  "static int32_t cells[32] = {" ++ ", ".intercalate ((List.range 32).map fun i => toString (5000 + i * 3)) ++ "};",
  "int32_t foreign_count(void) { return count; }", "int64_t foreign_seen(int32_t i) { return seen[i]; }", "void foreign_clear(void) { count = 0; }"]

/-- 記録を読む関数の宣言と、記録を1行に1つずつ出力して空にする関数 -/
def decls : List String := ["extern \"C\" int foreign_count();", "extern \"C\" long foreign_seen(int i);", "extern \"C\" void foreign_clear();",
  fn "void show_seen()" ["int n = foreign_count();", "for (int i = 0; i < n; i++) { println(\"{foreign_seen(i)}\"); }", "foreign_clear();"]]

-- 記録する整数は、64ビットに収まる
#guard [tiny, utiny, short, ushort, int, uint, long, ulong, isize, usize, bool, char, float, double, text, ref].all fun l => (List.range 24).all fun k => -(2 ^ 63) ≤ l.code k && l.code k < 2 ^ 63
#guard ulong.code 1 == -1 && long.code 0 == -(2 ^ 63) && textCode "" == 7

end CmVerify.Gen.Foreign
