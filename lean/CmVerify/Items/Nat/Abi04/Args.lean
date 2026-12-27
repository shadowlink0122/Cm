import CmVerify.Gen.Foreign

/-!
# 可変長の部分へ渡す値

Cの既定の実引数の昇格は、次の2つである。

- `int` より狭い整数、`bool`、`char` は、値を保って `int` になる
- `float` は、値を保って `double` になる

Cの側は、昇格の後の型で、`va_arg` を使って読む（狭い型で読むのは、Cの未定義の動作である）。
読む型の並びは、文字列（`kinds`）で渡す。
-/

namespace CmVerify.Items.Nat.Abi04

open CmVerify.Spec CmVerify.Gen CmVerify.Gen.Generic CmVerify.Gen.Foreign

/-- 可変長の部分へ渡す型 -/
structure Vararg where
  leaf : Leaf
  /-- Cの側で読む型（`i` は `int`、`u` は `unsigned`、`l` は `int64_t`、`m` は `uint64_t`、`d` は `double`、`s` は `const char*`、`p` は `int32_t*`） -/
  read : Char
  /-- 番号の値を、昇格してから記録した整数 -/
  code : Nat → Int
  deriving Inhabited

namespace Vararg

def ty (v : Vararg) : String := v.leaf.kind.ty
def tag (v : Vararg) : String := v.leaf.kind.tag
def lit (v : Vararg) (k : Nat) : String := v.leaf.kind.lit k

end Vararg

def direct (l : Leaf) (read : Char) : Vararg := { leaf := l, read, code := l.code }

/-- `float` は、`double` に昇格した値のビット列になる -/
def promoted : Vararg := { leaf := float, read := 'd', code := fun k => signed ((Float.ofRat Float.binary64 (floatNum false false k) 8 false : Nat) : Int) }

/-- 昇格が要らないか、ゼロ拡張だけで値が変わらない型 -/
def plain : List Vararg := [direct int 'i', direct uint 'u', direct double 'd', direct utiny 'i', direct ushort 'i', direct char 'i', direct bool 'i', direct text 's', direct ref 'p']

/-- 符号拡張が要る型 -/
def narrow : List Vararg := [direct tiny 'i', direct short 'i']

/-- 64ビットの整数の型 -/
def wide : List Vararg := [direct long 'l', direct ulong 'm', direct isize 'l', direct usize 'm']

def types : List Vararg := plain ++ narrow ++ wide ++ [promoted]

/-- 番号の名前（番号 `0` から `4` の整数は、`CmVerify/Gen/Generic.lean` の表の決まった値になる） -/
def pickName (k : Nat) : String := (["low", "high", "edge", "zero", "one"][k]?).getD s!"v{k}"

/-! ## Cの側 -/

/-- Cのソース（`va_one` は固定の引数が1つ、`va_two` は2つ、`va_many` は整数と浮動小数のレジスタを使い切る数） -/
def cSource : String × String := ("va.c", "\n".intercalate (Foreign.prelude ++ [
  "static void take(const char* kinds, va_list* ap) {",
  "  for (; *kinds; kinds++) switch (*kinds) {",
  "    case 'i': note(va_arg(*ap, int)); break;",
  "    case 'u': note(va_arg(*ap, unsigned)); break;",
  "    case 'l': note(va_arg(*ap, int64_t)); break;",
  "    case 'm': note((int64_t)va_arg(*ap, uint64_t)); break;",
  "    case 'd': note(double_bits(va_arg(*ap, double))); break;",
  "    case 's': note(text_code(va_arg(*ap, const char*))); break;",
  "    case 'p': note(*va_arg(*ap, int32_t*)); break;",
  "  }",
  "}",
  "void va_one(const char* kinds, ...) { va_list ap; va_start(ap, kinds); take(kinds, &ap); va_end(ap); }",
  "void va_two(int32_t a, const char* kinds, ...) { note(a); va_list ap; va_start(ap, kinds); take(kinds, &ap); va_end(ap); }",
  s!"void va_many({", ".intercalate ((List.range 8).map fun i => s!"int64_t p{i}, double d{i}")}, const char* kinds, ...) \{",
  "  " ++ " ".intercalate ((List.range 8).map fun i => s!"note(p{i}); note(double_bits(d{i}));"),
  "  va_list ap; va_start(ap, kinds); take(kinds, &ap); va_end(ap);", "}",
  "void va_text(const char* s) { note(text_code(s)); }", ""]))

/-- Cmの側の宣言（`...` は、`use` のブロックの宣言だけで書ける） -/
def decls : List String := Foreign.decls ++ ["\n".intercalate ["use libc {", "    void va_one(string kinds, ...);", "    void va_two(int a, string kinds, ...);",
  s!"    void va_many({", ".intercalate ((List.range 8).map fun i => s!"long p{i}, double d{i}")}, string kinds, ...);", "    int snprintf(void* to, int size, string form, ...);", "}"],
  "extern \"C\" void va_text(void* s);"]

/-- `va_many` の固定の実引数と、記録される整数 -/
def leading : String := ", ".intercalate ((List.range 8).map fun i => s!"({i + 21} as long), {double.kind.lit i}")
def leadingCodes : List String := (List.range 8).flatMap fun i => [toString (i + 21), toString (double.code i)]

#guard promoted.code 3 != float.code 3
-- `float` のビット列は、昇格した値の下位32ビットと違う（昇格しないまま渡した値を、`double` として読んでも、期待と一致しない）
#guard (List.range 16).all fun k => float.code k % 2 ^ 32 != promoted.code k % 2 ^ 32

end CmVerify.Items.Nat.Abi04
