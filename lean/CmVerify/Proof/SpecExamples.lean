import CmVerify.Spec.Int

/-!
# Cmの意味論が仕様書の例を再現すること

`docs/design/CANONICAL_SPEC.md` に書かれた例を、`Spec` の定義で計算して確かめる。
意味論の定義の誤りを、仕様書との食い違いとして見つけるためのものである。
-/

namespace CmVerify.Proof.SpecExamples

open CmVerify.Spec

/-- 符号付きの値を作る -/
abbrev s (w : Nat) (x : Int) : BitVec w := BitVec.ofInt w x

-- 10.1節: シフト量は演算の幅で割った余りを使う（`int` の `1 << 32` は `1`、`long` の `1 << 65` は `2`）
example : (Spec.Int.binop .shl true (s 32 1) (s 32 32)).val = s 32 1 := by decide
example : (Spec.Int.binop .shl true (s 64 1) (s 64 65)).val = s 64 2 := by decide
-- 10.1節: 符号付きの右シフトは算術シフト、符号なしは論理シフト
example : (Spec.Int.binop .shr true (s 32 (-16)) (s 32 2)).val = s 32 (-4) := by decide
example : (Spec.Int.binop .shr false (s 32 (-16)) (s 32 2)).val = s 32 1073741820 := by decide

-- 10.8節: `char` は符号なし8ビット（`(128 as char) as int` は `128`、`322 as char` は `66`）
example : Spec.Int.cast false 32 (Spec.Int.cast true 8 (s 32 128)) = s 32 128 := by decide
example : Spec.Int.cast true 8 (s 32 322) = s 8 66 := by decide
-- 10.8節: `char` の比較は符号なし（`(128 as char) < 'a'` は `false`）
example : Spec.Int.cmp .lt false (s 8 128) (s 8 97) = false := by decide

-- 10.10節: 最小値を `-1` で割ると、商は被除数、余りは `0`
example : (Spec.Int.binop .div true (s 32 (-2147483648)) (s 32 (-1))).val = s 32 (-2147483648) := by decide
example : (Spec.Int.binop .mod true (s 32 (-2147483648)) (s 32 (-1))).val = s 32 0 := by decide
example : (Spec.Int.binop .div true (s 64 (-9223372036854775808)) (s 64 (-1))).val = s 64 (-9223372036854775808) := by decide
-- 10.10節: 最小値以外の `-1` での除算は符号の反転
example : (Spec.Int.binop .div true (s 32 7) (s 32 (-1))).val = s 32 (-7) := by decide
example : (Spec.Int.binop .div true (s 32 (-2147483647)) (s 32 (-1))).val = s 32 2147483647 := by decide
-- 10.10節: ゼロ除算は実行時エラー
example : (Spec.Int.binop .div true (s 32 1) (s 32 0)).panic = true := by decide
example : (Spec.Int.binop .mod false (s 32 1) (s 32 0)).panic = true := by decide

-- 10.11節: 単項の `-` と `~` は型の幅で折り返す
example : Spec.Int.unop .neg (s 32 (-2147483648)) = s 32 (-2147483648) := by decide
example : Spec.Int.unop .neg (s 32 5) = s 32 4294967291 := by decide
example : Spec.Int.unop .bnot (s 32 5) = s 32 4294967290 := by decide
example : Spec.Int.unop .bnot (s 32 0) = s 32 4294967295 := by decide
example : Spec.Int.unop .bnot (s 64 5000000000) = s 64 (-5000000001) := by decide

-- 10.12節: `x as bool` は `x != 0`（`256 as bool` と `4294967296 as bool` は `true`）
example : Spec.Int.toBool (s 32 256) = true := by decide
example : Spec.Int.toBool (s 64 4294967296) = true := by decide
-- 10.12節: `bool` から数値は `false` が `0`、`true` が `1`（`(5 as bool) as int` は `1`）
example : Spec.Int.ofBool 32 (Spec.Int.toBool (s 32 5)) = s 32 1 := by decide

-- 規定しない動作: `+`、`-`、`*` のあふれ、負のシフト量
example : (Spec.Int.binop .add true (s 32 2147483647) (s 32 1)).unspec = true := by decide
example : (Spec.Int.binop .add false (s 32 4294967295) (s 32 1)).unspec = true := by decide
example : (Spec.Int.binop .sub false (s 32 0) (s 32 1)).unspec = true := by decide
example : (Spec.Int.binop .mul true (s 64 4294967296) (s 64 4294967296)).unspec = true := by decide
example : (Spec.Int.binop .shl true (s 32 1) (s 32 (-1))).unspec = true := by decide
example : (Spec.Int.binop .add true (s 32 2147483646) (s 32 1)).unspec = false := by decide

end CmVerify.Proof.SpecExamples
