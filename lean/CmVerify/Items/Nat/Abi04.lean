import CmVerify.Gen.Generic.Build
import CmVerify.Items.Nat.Abi04.Args

/-!
# NAT-ABI-04: 可変長引数へ渡す値

`use` のブロックで `...` を付けて宣言したCの関数へ、可変長の部分で渡した値が、Cの規則のとおりに昇格されて、Cの側で正しく読めることを、Cで書いた相手側の関数とリンクして確かめる。
検証項目の説明は `docs/design/v0.18.0/lean-items/nat-abi-04.md` にある。
-/

namespace CmVerify.Items.Nat.Abi04

open CmVerify.Gen CmVerify.Gen.Generic

/-- 可変長の部分に `args`（型と番号）を渡す1つの検査（値は、変数に入れてから渡す） -/
def pass (name : String) (args : List (Vararg × Nat)) (before : String := "va_one(") (codes : List String := []) : ExecCase :=
  let vars := args.zipIdx.map fun ((v, k), j) => s!"{v.ty} x{j} = {v.lit k};"
  let kinds := String.ofList (args.map (·.1.read))
  { name, decls := Gen.dedup (args.flatMap fun (v, _) => v.leaf.kind.uses) ++ decls
    body := vars ++ [before ++ "\"" ++ kinds ++ "\"" ++ String.join (args.zipIdx.map fun (_, j) => s!", x{j}") ++ ");", "show_seen();"]
    expect := lines (codes ++ args.map fun (v, k) => toString (v.code k)) }

/-- 1つだけ渡す（型 × 値） -/
def ones (vs : List Vararg) (ks : List Nat) : List ExecCase := vs.flatMap fun v => ks.map fun k => pass s!"one_{v.tag}_{pickName k}" [(v, k)]

/-- 同じ型を並べる（レジスタで渡る数を超える位置まで） -/
def rows (vs : List Vararg) (n : Nat) : List ExecCase := vs.map fun v => pass s!"row_{v.tag}" ((List.range n).map fun i => (v, i + 5))

/-- 型を混ぜて並べる -/
def mixes : List ExecCase :=
  let int := plain[0]!
  let double := plain[2]!
  [pass "mixed_int_double" ((List.range 20).map fun i => (if i % 2 == 0 then int else double, i % 15 + 5)),
   pass "mixed_all" ((List.range 27).map fun i => (plain[i * 4 % 9]!, i % 15 + 5)),
   pass "fixed_two" [(int, 5), (double, 6), (plain[7]!, 7)] "va_two(-77, " ["-77"],
   pass "fixed_many" ((List.range 12).map fun i => (plain[i % 9]!, i + 5)) s!"va_many({leading}, " leadingCodes,
   pass "empty" [], pass "empty_many" [] s!"va_many({leading}, " leadingCodes]

/-- 渡す値の書き方 -/
def sources : List ExecCase :=
  let int := plain[0]!
  let double := plain[2]!
  let text := plain[7]!
  let one := fun (name : String) (extra body : List String) (v : Vararg) (arg : String) (k : Nat) =>
    { name := s!"source_{name}", decls := v.leaf.kind.uses ++ decls ++ extra, body := body ++ ["va_one(\"" ++ v.read.toString ++ "\", " ++ arg ++ ");", "show_seen();"], expect := lines [toString (v.code k)] : ExecCase }
  [one "literal_int" [] [] int (int.lit 7) 7, one "literal_double" [] [] double (double.lit 7) 7, one "literal_text" [] [] text (text.lit 7) 7,
   one "field" ["struct FieldPair { int left; double right; }"] [s!"FieldPair p = FieldPair\{left: {int.lit 8}, right: {double.lit 8}};"] double "p.right" 8,
   one "element" [] [s!"int[3] cells = [{int.lit 5}, {int.lit 6}, {int.lit 7}];", "int i = 1;"] int "cells[i]" 6,
   one "global" [s!"int va_global = {int.lit 9};"] [] int "va_global" 9,
   one "pointer" [] [s!"double x = {double.lit 9};", "double* p = &x;"] double "*p" 9,
   one "result" [s!"int va_give(int k) \{ if (k == 0) \{ return 0; } return {int.lit 10}; }"] [] int "va_give(1)" 10,
   one "expression" [] [s!"int x = {int.lit 11};", "int y = 7;"] int "(x - y) + 7" 11]

/-- Cライブラリの関数（書式の結果を、Cの側で検査値にする） -/
def library : List ExecCase :=
  let one := fun (name form args want : String) =>
    { name := s!"library_{name}", decls := decls
      body := ["utiny[64] room;", "utiny* p = &room[0];", s!"int n = snprintf(p as void*, 64, \"{form}\", {args});", "va_text(p as void*);", "println(\"{n}\");", "show_seen();"]
      expect := lines [toString want.length, toString (Foreign.textCode want)] : ExecCase }
  [one "int" "%d/%u/%x" "-7, 3000000000 as uint, 255" "-7/3000000000/ff", one "text" "%s-%c" "\"abc\", 'z'" "abc-z", one "double" "%.3f %g" "2.125, 0.5" "2.125 0.5"]

/-- `extern "C"` の宣言には、`...` を書けない -/
def refused : ExecCase :=
  { name := "extern_variadic", whole := some "extern \"C\" {\n    int dprintf(int fd, string form, ...);\n}\nint main() { return 0; }\n", expect := [], ending := .reject ["syntax error", "Expected type"] }

def randomCases (level : Level) (seed : Nat) : List ExecCase :=
  let n := match level with | .quick => 30 | .full => 300
  let rs := randoms (seed + 680) (n * 24)
  (List.range n).map fun i =>
    let mine := (rs.drop (i * 24)).take 24
    pass s!"random_{i}" (((mine.drop 1).take (1 + mine.headD 0 % 22)).map fun r => (plain[r % 9]!, r / 9 % 16))

/-- 1つのプログラムにまとめる検査 -/
def single (name : String) (cases : List ExecCase) : Batch := { name, cases }

def batches (level : Level) (seed : Nat) : List Batch :=
  let mine := grouped "ones" 40 (ones plain (List.range 8)) ++
    -- `isize` と `usize` は、`long` と `ulong` と同じ型として渡されるので、並べる検査だけにする
    [single "narrow" (ones narrow (List.range 5)), single "wide" (ones (wide.take 2) (List.range 5)), single "float" (ones [promoted] [1, 5]),
     single "rows" (rows plain 15), single "rows-other" (rows (narrow ++ wide ++ [promoted]) 12), single "mixes" (mixes ++ sources ++ library)] ++
    grouped "random" 15 (randomCases level seed)
  mine.map (fun b => { b with cSources := [cSource] }) ++ [single "refused" [refused]]

/-- 検証項目 -/
def item : Item := { id := "NAT-ABI-04", minCases := 159, exec := batches }

#guard ((batches .quick 1).map (·.cases.length)).sum == item.minCases

end CmVerify.Items.Nat.Abi04
