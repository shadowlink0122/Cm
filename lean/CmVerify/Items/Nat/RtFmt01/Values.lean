import CmVerify.Item
import CmVerify.Spec.Format.Test
import CmVerify.Spec.Index
import CmVerify.Str

/-!
# NAT-RT-FMT-01 の、型、値、書式の指定

整数の10個の型と、書式の指定ごとに、期待する文字列を `Spec/Format.lean` で求める。

値は、次の並びから作る。

- 8ビットと16ビットの型は、全ての値
- 32ビットと64ビットの型は、`pick` の並び（全ての桁数と、両方の符号の値が、同じ数ずつ現れる）
- 端の値（2のべき乗と10のべき乗と、その前後）
-/

namespace CmVerify.Items.Nat.RtFmt01

open CmVerify.Gen
open CmVerify.Spec

/-- 整数の型 -/
abbrev Ty := Index.IndexTy

/-- 完全に一致する行の並び -/
def exacts (ls : List String) : List Line := ls.map (Line.exact ·)

def written (name : String) (decls body expect : List String) : ExecCase :=
  { name, imports := [], decls, body, expect := exacts expect }

/-- プレースホルダ -/
def hole (e : String) (s : Format.Spec) : String := let t := s.text; "{" ++ e ++ (if t == "" then "" else ":" ++ t) ++ "}"

/-- 値の文字列 -/
def textOf (ty : Ty) (s : Format.Spec) (v : Int) : String := Format.int s (Format.radixBits ty.width) v

/-- 値を作る式 -/
def lit (ty : Ty) (v : Int) : String :=
  if v == ty.minVal && v < 0 then s!"((({v + 1}) as {ty.name}) - (1 as {ty.name}))" else s!"(({v}) as {ty.name})"

/-- 書式の指定と、検査の名前に使う名前 -/
def forms : List (String × Format.Spec) := [
  ("decimal", {}), ("hex", { kind := some .hex }), ("upper", { kind := some .hexUpper }), ("octal", { kind := some .octal }), ("binary", { kind := some .binary }),
  ("zero", { width := 7, zero := true }), ("center", { width := 9, align := some ('*', .center), kind := some .hex })]

/-- 並びを `n` 個ずつに分ける -/
def rows (n : Nat) (xs : List α) : List (List α) := (List.range ((xs.length + n - 1) / n)).map fun i => (xs.drop (i * n)).take n

/-! ## 文字列の検査値 -/

/-- 文字列の全てのバイトを、検査値 `h` に混ぜる関数 -/
def mixDecl : String :=
  "uint mix(uint h, string s) {\n    uint r = h;\n    int n = s.byte_len();\n    for (int i = 0; i < n; i++) {\n        r = r * 31 + (s.byte_at(i) as uint);\n    }\n    return r * 31 + 10;\n}"

/-- `mix` の値 -/
def mix (h : UInt32) (s : String) : UInt32 := s.toUTF8.foldl (fun r b => r * 31 + b.toUInt32) h * 31 + 10

#guard mix 7 "" == 227
#guard mix 7 "a" == (7 * 31 + 97) * 31 + 10
#guard mix 7 "é" == ((7 * 31 + 195) * 31 + 169) * 31 + 10

/-! ## 値の並び -/

/-- `ulong` の計算で使う奇数（掛けると、値が型の範囲の全体に散らばる） -/
def step : Nat := 11400714819323198485

/-- `i` 番目の値（桁数を `i / 2` で、符号を `i` の偶奇で変える） -/
def pick (ty : Ty) (i : Nat) : Int :=
  let raw := i * step % 2 ^ 64
  let short := raw >>> (64 - ty.width + i / 2 % ty.width)
  let word := if i % 2 == 1 then (2 ^ 64 - short) % 2 ^ ty.width else short
  if ty.signed && word ≥ 2 ^ (ty.width - 1) then (word : Int) - (2 ^ ty.width : Nat) else (word : Int)

/-- `pick` と同じ値を返す関数 -/
def pickDecl (ty : Ty) : String :=
  s!"{ty.name} pick_{ty.name}(int i) \{\n    ulong raw = (i as ulong) * ({step} as ulong);\n    ulong word = raw >> ({64 - ty.width} + i / 2 % {ty.width});\n    if (i % 2 == 1) \{\n        word = (0 as ulong) - word;\n    }\n    return word as {ty.name};\n}"

/-- 型の範囲にある、2のべき乗と10のべき乗と、その前後の値 -/
def edges (ty : Ty) : List Int :=
  let powers := (List.range (ty.width + 1)).map (2 ^ ·) ++ ((List.range 20).map (10 ^ ·))
  let near := powers.flatMap fun (p : Nat) => [(p : Int) - 1, (p : Int), (p : Int) + 1]
  (dedup (0 :: near ++ near.map (0 - ·))).filter fun v => ty.minVal ≤ v && v ≤ ty.maxVal

#guard Index.IndexTy.all.all fun ty => (edges ty).contains ty.minVal && (edges ty).contains ty.maxVal
#guard Index.IndexTy.all.all fun ty => (List.range 512).all fun i => let v := pick ty i; ty.minVal ≤ v && v ≤ ty.maxVal
-- 全ての桁数の値が現れる
#guard Index.IndexTy.all.all fun ty => (List.range (if ty.signed then ty.width - 1 else ty.width)).all fun k => (List.range 1024).any fun i => (pick ty i).natAbs.log2 == k

end CmVerify.Items.Nat.RtFmt01
