import CmVerify.Items.Cm.Op13.Examples
import CmVerify.Items.Cm.Op13.Floats
import CmVerify.Items.Cm.Op13.Rejects
import CmVerify.Items.Cm.Op13.Undecided
import CmVerify.Spec.Sequence.Test

/-!
# CM-OP-13: 配列とスライスの `==`、`!=`（要素の型ごと）

固定長の配列どうしと、スライスどうしの `==` と `!=` の結果を、要素の型ごとに確かめる。
意味論の定義は `CmVerify/Spec/Sequence.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-op-13.md` にある。

方法は、実行の照合だけである（比較は、ランタイムの関数の呼び出しになるので、証明の対象にしない）。

- 実行時の値での検査（要素の型は、整数の8つの型、`char`、`bool`、浮動小数の4つの型、`string`、整数のフィールドだけの構造体）
  - スライスどうし、固定長の配列どうし、構造体のフィールドに置いた固定長の配列どうし
  - 仮引数で受け取って比べる形と、ローカル変数どうしを比べる形
- 定数の経路の検査（配列リテラルで初期化したローカル変数、ローカルの `const`、グローバルの `const`、グローバル変数）
- 浮動小数の特別な値（`NaN`、符号つきの零、無限大、非正規化数）を要素にした検査
- 作り方の違う値どうしの検査（`push`、`pop`、`filter`、関数の戻り値、仮引数、要素への書き込み）
- チュートリアルの例
- インターフェース値を要素に持つ配列とスライスの比較が、コンパイルエラーになることの検査
- 順序の比較の検査（`Op13/Undecided.lean`。拒否しても、受理して `==` と矛盾しない結果になってもよい）

まとまりは、要素の型の種類ごとに分ける。
64ビットの整数の配列を値で受け取る関数と、`string` の配列を値で受け取る同じ形の関数を1つのプログラムに並べると、`-O2` 以上でコンパイラが異常終了するので、整数と `string` を同じまとまりに入れない。
-/

namespace CmVerify.Items.Cm.Op13

open CmVerify.Gen
open CmVerify.Spec

/-- 実行の照合のまとまり（検査は、検査の量と種によらない） -/
def batches (_ : Level) (_ : Nat) : List Batch := [
  -- 整数、`char`、`bool` の要素
  { name := "ints-const", cases := Elem.ints.flatMap constCases },
  { name := "ints-array", cases := Elem.ints.flatMap arrayCases },
  { name := "ints-slice", cases := Elem.ints.flatMap sliceCases },
  { name := "ints-field", cases := Elem.ints.flatMap fieldCases },
  -- 浮動小数の要素
  { name := "floats", cases := Elem.floats.flatMap fun e => sliceCases e ++ arrayCases e ++ fieldCases e },
  { name := "floats-const", cases := Elem.floats.flatMap constCases },
  { name := "floats-special", cases := specialCases },
  -- `string` の要素
  { name := "text", cases := sliceCases .text ++ arrayCases .text ++ fieldCases .text },
  { name := "text-const", cases := constCases .text },
  -- 構造体の要素
  { name := "records", cases := Elem.recs.flatMap fun e => sliceCases e ++ arrayCases e ++ fieldCases e },
  -- 作り方の違う値どうしと、チュートリアルの例
  { name := "builds", cases := buildCases ++ exampleCases },
  -- コンパイラが拒否する比較
  { name := "rejects", cases := rejectCases },
  -- 順序の比較
  { name := "undecided", cases := undecidedCases } ]

/-- `quick` の検査の数 -/
def quickCount : Nat := ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

def item : Item :=
  { id := "CM-OP-13"
    minCases := 370
    exec := batches }

-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard item.minCases == quickCount
-- 検査の数は、検査の量と種によらない
#guard [2, 3, 20261222].all fun seed =>
  ((batches .full seed).map (·.cases.length)).foldl (· + ·) 0 == quickCount
-- 検査の名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length
-- まとまりの名前は重ならない
#guard
  let names := (batches .quick 1).map (·.name)
  (dedup names).length == names.length
-- 生成するCmの名前に、`__` は無い
#guard (batches .quick 1).all fun b => b.cases.all fun c =>
  (c.decls ++ c.body).all fun s => (s.splitOn "__").length == 1
-- 検査の出力に、`#` で始まる行は無い
#guard (batches .quick 1).all fun b => b.cases.all fun c => c.expect.all fun l => !l.text.startsWith "#"
-- `string` の配列を値で受け取る関数は、64ビットの整数の配列を値で受け取る関数と同じまとまりに無い
#guard (batches .quick 1).all fun b =>
  let decls := b.cases.flatMap (·.decls)
  let hasText := decls.any fun d => (d.splitOn "(string[").length > 1 || (d.splitOn "Hold_string p").length > 1
  let hasLong := decls.any fun d => (d.splitOn "(long[").length > 1 || (d.splitOn "(ulong[").length > 1 || (d.splitOn "Hold_long p").length > 1
  !(hasText && hasLong)

end CmVerify.Items.Cm.Op13
