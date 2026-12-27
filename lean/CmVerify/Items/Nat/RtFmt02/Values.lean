import CmVerify.Item
import CmVerify.Spec.Format.Test
import CmVerify.Str

/-!
# NAT-RT-FMT-02 の、型、値、書式の指定

浮動小数の値は、ビットの並びから作る（10進のリテラルの読み取りに頼らない）。
期待する文字列は、ビットの並びの表す正確な値から、`Spec/Format.lean` で求める。

次の値の既定の表記は、文書から1つに決まらないので、`textOf` が `none` を返す。

- `Spec/Format.lean` が規定しないもの（`-0.0` への精度の指定、NaNと無限大のゼロ埋め、`float` の大きい整数の値の一部）
- 元の値に戻る最も少ない桁数の10進数が、正確な値を丸めたものと違うもの（`2^-24` など、2のべき乗の一部だけにある）
  - 桁数を1つずつ増やして丸める方法（`docs/architecture/codegen-native/numeric-and-casts.md`）では、1桁多くなる
-/

namespace CmVerify.Items.Nat.RtFmt02

open CmVerify.Gen
open CmVerify.Spec

/-- 浮動小数の型 -/
structure Ty where
  name : String
  format : Float.Format
  /-- ビットの並びを入れる整数の型 -/
  carrier : String
  signed : Bool
  deriving Inhabited

def tys : List Ty := [⟨"double", Float.binary64, "ulong", true⟩, ⟨"float", Float.binary32, "uint", true⟩, ⟨"udouble", Float.binary64, "ulong", false⟩, ⟨"ufloat", Float.binary32, "uint", false⟩]
def double : Ty := tys[0]!
def float : Ty := tys[1]!

/-- 完全に一致する行の並び -/
def exacts (ls : List String) : List Line := ls.map (Line.exact ·)

def written (name : String) (decls body expect : List String) : ExecCase :=
  { name, imports := [], decls, body, expect := exacts expect }

/-- プレースホルダ -/
def hole (e : String) (s : Format.Spec) : String := let t := s.text; "{" ++ e ++ (if t == "" then "" else ":" ++ t) ++ "}"

/-- ビットの並びから値を作る関数 -/
def Ty.ofBits (t : Ty) : String := s!"{t.name} {t.name}_of({t.carrier} b) \{\n    {t.name}* p = (&b) as {t.name}*;\n    return *p;\n}"

/-- 値を作る式 -/
def Ty.lit (t : Ty) (bits : Nat) : String := s!"{t.name}_of(({bits}) as {t.carrier})"

/-- `num / den` に近い、有効桁が `p` 桁の10進数（下と上） -/
def around (num den p : Nat) : List (Nat × Int) :=
  let e := Format.exponent num den
  let shift : Int := (p : Int) - 1 - e
  let n := if shift ≥ 0 then num * 10 ^ shift.toNat / den else num / (den * 10 ^ (-shift).toNat)
  [(n, -shift), (n + 1, -shift)]

/-- 正確な値を丸めた表記より少ない桁数で、元の値に戻る10進数があるか -/
def shorter (f : Float.Format) (bits : Nat) : Bool := match Float.decode f bits with
  | .fin _ m e =>
    let (num, den) := Float.toRat false m e
    let (_, p, _) := Format.shortest f (bits % 2 ^ (f.ew + f.fw)) num.natAbs den
    m != 0 && p > 1 && (around num.natAbs den (p - 1)).any fun (n, k) => Format.bitsOf f n k == bits % 2 ^ (f.ew + f.fw)
  | _ => false

/-- 値の文字列（文書から1つに決まらなければ `none`） -/
def Ty.textOf (t : Ty) (s : Format.Spec) (bits : Nat) : Option String :=
  if s.prec.isNone && s.kind.isNone && shorter t.format bits then none else Format.float s t.format bits

#guard shorter Float.binary64 (Float.ofRat Float.binary64 1 (2 ^ 24) false) && !shorter Float.binary64 (Float.ofRat Float.binary64 1 (2 ^ 23) false)
#guard double.textOf {} (Float.ofRat Float.binary64 1 10 false) == some "0.1" && float.textOf {} (Float.ofRat Float.binary32 1 10 false) == some "0.1"

/-! ## 書式の指定 -/

/-- 小数点以下の桁数 -/
def fixed (p : Nat) : Format.Spec := { prec := some p }
/-- 科学記法 -/
def sci (p : Nat) : Format.Spec := { prec := some p, kind := some .scientific }

def precisions : List Format.Spec := [0, 1, 2, 3, 6, 10, 15, 17, 20].map fixed ++ [{ kind := some .scientific }] ++ [0, 1, 2, 10, 16, 20].map sci

def layouts : List Format.Spec := [
  { width := 12, prec := some 3 }, { width := 12, align := some (' ', .left), prec := some 3 }, { width := 13, align := some ('*', .center), prec := some 1 }, { width := 14, zero := true, prec := some 2 },
  { width := 18, align := some ('_', .right), prec := some 3, kind := some .scientific }, { width := 19, zero := true, prec := some 4, kind := some .scientific }, { width := 28 }, { width := 28, align := some (' ', .left) }, { width := 29, align := some ('#', .center) }]

/-- 1つの値に使う、全ての書式の指定 -/
def specs : List Format.Spec := {} :: precisions ++ layouts

/-! ## 文字列の検査値 -/

/-- 文字列の全てのバイトを、検査値 `h` に混ぜる関数 -/
def mixDecl : String :=
  "uint mix(uint h, string s) {\n    uint r = h;\n    int n = s.byte_len();\n    for (int i = 0; i < n; i++) {\n        r = r * 31 + (s.byte_at(i) as uint);\n    }\n    return r * 31 + 10;\n}"

/-- `mix` の値 -/
def mix (h : UInt32) (s : String) : UInt32 := s.toUTF8.foldl (fun r b => r * 31 + b.toUInt32) h * 31 + 10

/-! ## 値 -/

/-- 有理数に最も近い値のビットの並び -/
def Ty.near (t : Ty) (num : Int) (den : Nat := 1) : Nat := Float.ofRat t.format num den false

/-- 名前を付けた値（端の値、丸めの境目、表記の切り替わる値） -/
def Ty.named (t : Ty) : List (String × Nat) :=
  let f := t.format
  let top := f.expAll * 2 ^ f.fw
  let all : List (String × Nat) := [
    ("zero", 0), ("below_zero", Float.signBit f true), ("infinity", top), ("minus_infinity", Float.signBit f true + top),
    ("nan", Float.nanBits f), ("nan_payload", top + 5), ("nan_minus", Float.signBit f true + Float.nanBits f + 1),
    ("least", 1), ("subnormal", 2 ^ f.fw - 1), ("normal", 2 ^ f.fw), ("largest", top - 1), ("minus_largest", Float.signBit f true + top - 1),
    ("one", t.near 1), ("after_one", t.near 1 + 1), ("before_one", t.near 1 - 1), ("third", t.near 1 3), ("minus_third", t.near (-1) 3), ("tenth", t.near 1 10),
    ("carry", t.near 99999 10000), ("nines", t.near 9995 10), ("half", t.near 1 2), ("minus_half", t.near (-1) 2), ("tie", t.near 5 2), ("cent", t.near 2675 1000),
    ("tiny_minus", t.near (-1) (10 ^ 30)), ("million", t.near (10 ^ 6)), ("fraction", t.near 123456789 1000), ("integer", t.near 9007199254740993), ("minus_integer", t.near (-300))]
  all.filter fun (_, b) => t.signed || !Float.isNeg f b

/-- 1つの値の、全ての書式の表記を、1行ずつ出力する検査 -/
def valueCase (t : Ty) (tag : String) (bits : Nat) : ExecCase :=
  let name := s!"value_{t.name}_{tag}"
  let used := specs.filterMap fun s => (t.textOf s bits).map (s, ·)
  written name [t.ofBits, s!"void {name}({t.name} v) \{\n" ++ String.join (used.zipIdx.map fun ((s, _), i) =>
      if i % 2 == 0 then s!"    println(\"[{hole "v" s}]\");\n" else s!"    string s{i} = \"[{hole "v" s}]\";\n    println(s{i});\n") ++ "}"]
    [s!"{name}({t.lit bits});"] (used.map fun (_, x) => "[" ++ x ++ "]")

def valueCases : List ExecCase := tys.flatMap fun t => t.named.map fun (tag, b) => valueCase t tag b

end CmVerify.Items.Nat.RtFmt02
