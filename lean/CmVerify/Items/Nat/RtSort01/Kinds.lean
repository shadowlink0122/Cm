import CmVerify.Item
import CmVerify.Items.Cm.Op12.Values
import CmVerify.Spec.Float
import CmVerify.Spec.SliceOps.Test
import CmVerify.Spec.Text

/-!
# NAT-RT-SORT-01 の、列の形と要素の型

列は、次の2つから作る。

- 列の形: 位置 `i` の要素の順位（`0` から、長さ `n` まで）を決める式
- 要素の型: 順位から値を作る式。整数と浮動小数は、最小の値から最大の値までの全体に、順位の順に広げる

同じ式を、Cmのプログラムと、Leanの両方で計算する。
並べた結果は、`Spec/SliceOps.lean` の `sort` で求める。
要素の大小は、同じ型の値の `<` と同じである。
-/

namespace CmVerify.Items.Nat.RtSort01

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.SliceOps (Elem)

/-- 完全に一致する行の並び -/
def exacts (ls : List String) : List Line := ls.map (Line.exact ·)

/-! ## 列の形 -/

/-- 列の形（`expr` は、`i`、`n`、`half`（`n` の半分）を使う、`int` の式） -/
structure Shape where
  tag : String
  expr : String
  rank : (i n : Nat) → Nat
  deriving Inhabited

/-- 順位を散らばらせる式 -/
def scatter (i n : Nat) : Nat := i * 40503 % 65537 % (n + 1)

/-- 列の形の表（並べ替えの手順が苦手にしやすい形を含む） -/
def shapes : List Shape := [
  ⟨"up", "i", fun i _ => i⟩,
  ⟨"down", "n - 1 - i", fun i n => n - 1 - i⟩,
  ⟨"same", "half", fun _ n => n / 2⟩,
  ⟨"two", "i % 2 == 0 ? n : 0", fun i n => if i % 2 == 0 then n else 0⟩,
  ⟨"few", "i * 7 % 5 * n / 4", fun i n => i * 7 % 5 * n / 4⟩,
  ⟨"mountain", "i < half ? 2 * i : 2 * (n - 1 - i)", fun i n => if i < n / 2 then 2 * i else 2 * (n - 1 - i)⟩,
  ⟨"valley", "i < half ? n - 2 * i : 2 * (i - half)", fun i n => if i < n / 2 then n - 2 * i else 2 * (i - n / 2)⟩,
  ⟨"saw", "i % 7 * n / 7", fun i n => i % 7 * n / 7⟩,
  ⟨"moved", "i == n / 3 ? n : i", fun i n => if i == n / 3 then n else i⟩,
  ⟨"least_last", "i == n - 1 ? 0 : i + 1", fun i n => if i == n - 1 then 0 else i + 1⟩,
  ⟨"most_first", "i == 0 ? n : i", fun i n => if i == 0 then n else i⟩,
  ⟨"ends", "i == 0 ? n : (i == n - 1 ? 0 : i)", fun i n => if i == 0 then n else if i == n - 1 then 0 else i⟩,
  ⟨"halves", "i < half ? 2 * i : 2 * (i - half) + 1", fun i n => if i < n / 2 then 2 * i else 2 * (i - n / 2) + 1⟩,
  -- 3つの要素の中央の値で分ける方法で、いつも端のほうの値が選ばれる並び
  ⟨"skewed", "i < half ? (i % 2 == 0 ? i : n) : 2 * (i - half) + 1", fun i n => if i < n / 2 then (if i % 2 == 0 then i else n) else 2 * (i - n / 2) + 1⟩,
  ⟨"tail", "i < n - n / 8 ? i : i * 40503 % 65537 % (n + 1)", fun i n => if i < n - n / 8 then i else scatter i n⟩,
  ⟨"mixed", "i * 40503 % 65537 % (n + 1)", scatter⟩,
  ⟨"mixed_few", "i * 40503 % 65537 % 4 * n / 3", fun i n => i * 40503 % 65537 % 4 * n / 3⟩ ]

/-- 順位を返す関数（`i * 40503` は、確かめる長さの範囲であふれない） -/
def rankDecl : String :=
  "int rank_of(int shape, int i, int n) {\n    int half = n / 2;\n    switch (shape) {\n" ++
  String.join (shapes.zipIdx.map fun (s, k) => s!"        case({k}) \{\n            return {s.expr};\n        }\n") ++
  "        else {\n            return 0;\n        }\n    }\n}"

-- 順位は、`0` 以上で、長さ以下である
#guard shapes.all fun s => (List.range 40).all fun n => (List.range n).all fun i => s.rank i n ≤ n
#guard (dedup (shapes.map (·.tag))).length == 17

/-! ## 要素の型 -/

/-- 要素の型 -/
structure Kind where
  tag : String
  ty : String
  imports : List String := []
  /-- 値を作る関数 `make_<tag>(ulong rank, ulong n)` と、値を数にする関数 `code_<tag>(<型> v)` -/
  decls : List String
  /-- 順位の並びから作った列の数と、並べた列の数 -/
  codes : (ranks : List Nat) → (n : Nat) → List Nat × List Nat
  /-- 比較関数を渡す `sortBy` を使えるか -/
  sortBy : Bool := true
  /-- ラムダの1つ目の仮引数の型に書けるか -/
  lambda : Bool := true
  deriving Inhabited

/-- `sort` の結果を、`Spec/SliceOps.lean` で求める -/
def codesOf (e : Elem α) (make : (rank n : Nat) → α) (code : α → Nat) (ranks : List Nat) (n : Nat) : List Nat × List Nat :=
  let xs := ranks.map (make · n)
  (xs.map code, (SliceOps.sort e xs).map code)

def makeDecl (tag ty : String) (body : List String) : String := s!"{ty} make_{tag}(ulong rank, ulong n) \{\n" ++ String.join (body.map fun l => s!"    {l}\n") ++ "}"
def codeDecl (tag ty : String) (body : List String) : String := s!"ulong code_{tag}({ty} v) \{\n" ++ String.join (body.map fun l => s!"    {l}\n") ++ "}"

/-- 整数の型の値を、同じビットの並びの符号なしの整数から求める -/
def decode (w : Nat) (signed : Bool) (code : Nat) : Int := let c := code % 2 ^ w; if signed && c ≥ 2 ^ (w - 1) then (c : Int) - (2 ^ w : Nat) else c

/-- 整数の型（順位 `0` が最小の値で、順位 `n` が最大の値の近くになる） -/
def intKind (ty : String) (w : Nat) (signed : Bool) (lambda : Bool := true) : Kind :=
  let top := 2 ^ w - 1
  let shift := if signed then 2 ^ (w - 1) else 0
  let make (rank n : Nat) : Nat := ((if w ≤ 32 then rank * top / n else rank * (top / n)) + shift) % 2 ^ w
  { tag := ty, ty, lambda
    decls := [
      makeDecl ty ty [if w ≤ 32 then s!"ulong u = rank * ({top} as ulong) / n;" else s!"ulong u = rank * (({top} as ulong) / n);", s!"return (u + ({shift} as ulong)) as {ty};"],
      codeDecl ty ty [if w ≤ 32 then s!"return (v as ulong) & ({top} as ulong);" else "return v as ulong;"]]
    codes := codesOf { eq := (· == ·), lt := fun a b => decode w signed a < decode w signed b, zero := none } make id }

/-- 浮動小数の型（負の無限大から正の無限大まで。`-0.0` とNaNは作らない） -/
def floatKind (ty carrier : String) (f : Float.Format) (signed : Bool) : Kind :=
  let top := f.expAll * 2 ^ f.fw
  let span := if signed then 2 * top else top
  let sign := 2 ^ (f.ew + f.fw)
  let make (rank n : Nat) : Nat := let u := if f.fw < 30 then rank * span / n else rank * (span / n); if !signed then u else if u < top then sign + (top - u) else u - top
  { tag := ty, ty, lambda := signed
    decls := [
      makeDecl ty ty ([if f.fw < 30 then s!"ulong u = rank * ({span} as ulong) / n;" else s!"ulong u = rank * (({span} as ulong) / n);", s!"ulong top = ({top} as ulong);"] ++
        [if signed then s!"{carrier} b = (u < top ? ({sign} as ulong) + (top - u) : u - top) as {carrier};" else s!"{carrier} b = u as {carrier};", s!"{ty}* p = (&b) as {ty}*;", "return *p;"]),
      codeDecl ty ty [s!"{ty} x = v;", s!"{carrier}* p = (&x) as {carrier}*;", "return (*p) as ulong;"]]
    codes := codesOf { eq := Spec.Float.eq f, lt := Spec.Float.lt f, zero := none } make id }

/-- 文字列の検査値 -/
def textCode (s : String) : Nat := (Text.utf8 s).foldl (fun h b => (h * 131 + b + 1) % 2 ^ 64) 5

def textKind (tag : String) (imports : List String) (decls body : List String) (make : (rank n : Nat) → String) : Kind :=
  { tag, ty := "string", imports, sortBy := false
    decls := decls ++ [makeDecl tag "string" body,
      codeDecl tag "string" ["ulong h = 5;", "int n = v.byte_len() as int;", "for (int i = 0; i < n; i++) {", "    h = h * (131 as ulong) + (v.byte_at(i) as ulong) + (1 as ulong);", "}", "return h;"]]
    codes := codesOf { eq := Text.eq, lt := Text.lt, zero := none } make textCode }

/-- 文字列の先頭に置く語（空、共通の接頭辞、符号化のバイト数の違う文字、NUL） -/
def words : List String := ["", "a", "ab", "Z", "é", "あ", "😀", "a\x00"]

def kinds : List Kind := [
  intKind "tiny" 8 true, intKind "utiny" 8 false, intKind "short" 16 true, intKind "ushort" 16 false, intKind "int" 32 true, intKind "uint" 32 false,
  intKind "long" 64 true, intKind "ulong" 64 false, intKind "isize" 64 true false, intKind "usize" 64 false false,
  floatKind "float" "uint" Float.binary32 true, floatKind "double" "ulong" Float.binary64 true, floatKind "ufloat" "uint" Float.binary32 false, floatKind "udouble" "ulong" Float.binary64 false,
  { tag := "bool", ty := "bool"
    decls := [makeDecl "bool" "bool" ["return rank * (2 as ulong) > n;"], codeDecl "bool" "bool" ["return v ? (1 as ulong) : (0 as ulong);"]]
    codes := codesOf { eq := (· == ·), lt := (· < ·), zero := none } (fun rank n => if rank * 2 > n then 1 else 0) id },
  -- `char` は、ASCIIの範囲だけを使う
  { tag := "char", ty := "char"
    decls := [makeDecl "char" "char" ["return (rank * (127 as ulong) / n) as char;"], codeDecl "char" "char" ["return v as ulong;"]]
    codes := codesOf { eq := (· == ·), lt := (· < ·), zero := none } (fun rank n => rank * 127 / n) id },
  -- 値だけのenumは、割り当てた値の順に並ぶ
  { tag := "tone", ty := "Tone"
    decls := ["enum Tone { Loud = 100000, Calm = 0, Deep = -7, Soft = 3 }",
      makeDecl "tone" "Tone" ["switch ((rank * (3 as ulong) / n) as int) {", "    case(0) {", "        return Tone::Deep;", "    }", "    case(1) {", "        return Tone::Calm;", "    }", "    case(2) {", "        return Tone::Soft;", "    }", "    else {", "        return Tone::Loud;", "    }", "}"],
      codeDecl "tone" "Tone" ["return ((v as int) as ulong) & (4294967295 as ulong);"]]
    codes := codesOf { eq := (· == ·), lt := fun a b => decode 32 true a < decode 32 true b, zero := none } (fun rank n => [2 ^ 32 - 7, 0, 3, 100000][rank * 3 / n]!) id },
  textKind "text" [] [] ["return \"{rank:07}\";"] (fun rank _ => let t := toString rank; "".pushn '0' (7 - t.length) ++ t),
  textKind "word" [Cm.Op12.fromBytesImport]
    ["string word_of(int k) {\n    switch (k) {\n" ++ String.join (words.zipIdx.map fun (w, k) => let b := Cm.Op12.build "raw" [w]; s!"        case({k}) \{\n" ++ String.join (b.prelude.map fun l => s!"            {l}\n") ++ s!"            return {b.exprs.head!};\n        }\n") ++ "        else {\n            return \"\";\n        }\n    }\n}"]
    ["int k = (rank % (8 as ulong)) as int;", "return word_of(k) + (rank / (8 as ulong));"] (fun rank _ => words[rank % 8]! ++ toString (rank / 8)) ]

#guard (dedup (kinds.map (·.tag))).length == 19
#guard ((kinds.map fun k => k.codes [0, 5, 10] 10).take 4) == [([128, 255, 127], [128, 255, 127]), ([0, 127, 255], [0, 127, 255]), ([32768, 65535, 32767], [32768, 65535, 32767]), ([0, 32767, 65535], [0, 32767, 65535])]

/-- 1つの型の検査に要る宣言 -/
def Kind.all (k : Kind) : List String := rankDecl :: k.decls

/-- 数の並びの検査値 -/
def mix (codes : List Nat) : Nat := codes.foldl (fun h c => (h * 31 + c) % 2 ^ 64) 7

end CmVerify.Items.Nat.RtSort01
