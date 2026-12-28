import CmVerify.Items.Cm.Op12.NulLiteral
import CmVerify.Items.Cm.Op12.Rejects
import CmVerify.Spec.Text.Test

/-!
# CM-OP-12: 文字列の連結と比較

`string` の `+` による連結の結果と、`==`、`!=`、`<`、`<=`、`>`、`>=` による比較の結果を確かめる。
意味論の定義は `CmVerify/Spec/Text.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-op-12.md` にある。

確かめる方法は、実行の照合だけである（文字列の演算はランタイムの関数の呼び出しになり、IRを読む部分が対応していないので、証明の対象にしない）。

- 実行時の値で計算する関数（値の配列をループで回す）
  - 連結の式の形、文の形、長い文字列
  - 6つの比較、被演算子の場所、比較どうしの関係、比較の結果の使い方
- 定数だけの式（リテラル、`const`、グローバル変数の初期化子、ローカル変数、関数の戻り値、定数の実引数）
- 文字列のリテラル型の値
- チュートリアルの例
- 埋め込みのNULを含むリテラル（置き場所によらずに確かめられるように、多数のリテラルを並べる）
- 文字列と、文字列でない値の比較が、コンパイルエラーになること（`Op12/Rejects.lean`）

結果の文字列は、値の表記のほかに、長さ（`len()` と `byte_len()`）と、全てのバイトの値（`byte_at(i)`）で確かめる。
-/

namespace CmVerify.Items.Cm.Op12

open CmVerify.Gen
open CmVerify.Spec

/-- まとまりの名前に入れる、経路の名前 -/
def Path.file (p : Path) : String := "-".intercalate (p.name.splitOn "_")

/-- 埋め込みのNULを含むリテラルを書く検査の、まとまりの名前 -/
def nulBatch : String := "nul-literal"

/--
実行の照合のまとまり。
定数だけの式は、経路ごとに分ける（文の多い関数は `-O3` のコンパイルに時間がかかるので、同時に動かす組の中で、かかる時間を揃える）。
-/
def batches (level : Level) (seed : Nat) : List Batch :=
  -- 定数だけの式
  Path.all.map (fun p => ({ name := s!"const-{p.file}", cases := constCases p } : Batch)) ++
  [ -- 実行時の値で計算する関数
    { name := "concat", cases := shapeCases level seed },
    { name := "compare", cases := compareCases level seed },
    { name := "forms", cases := formCases },
    { name := "place", cases := placeCases },
    { name := "law", cases := lawCases level seed ++ usageCases level seed },
    { name := "long", cases := longCases ++ longCompareCases },
    -- 文字列のリテラル型の値
    { name := "literal-type", cases := literalCompareCases ++ literalConcatCases },
    -- チュートリアルの例
    { name := "examples", cases := exampleCases },
    -- 埋め込みのNULを含むリテラル
    { name := nulBatch, cases := nulLiteralCases },
    -- 文字列と、文字列でない値の比較
    { name := "mixed", cases := rejectCases ++ acceptCases } ]

/-- `quick` の検査の数（種によらない） -/
def quickCount : Nat := ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

def item : Item :=
  { id := "CM-OP-12"
    minCases := 348
    exec := batches }

-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard item.minCases == quickCount
-- 検査の数は、種と量によらない
#guard [2, 3, 20261222].all fun seed =>
  ((batches .quick seed).map (·.cases.length)).foldl (· + ·) 0 == quickCount &&
  ((batches .full seed).map (·.cases.length)).foldl (· + ·) 0 == quickCount
-- 検査の名前と、まとまりの名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length && (dedup ((batches .quick 1).map (·.name))).length == (batches .quick 1).length
-- 期待する行は、検査の区切りの目印（`#` で始まる行）と紛れず、改行を含まない
#guard (batches .full 1).all fun b => b.cases.all fun c => c.expect.all fun l =>
  !l.text.startsWith "#" && !l.text.contains '\n' && !l.text.contains '\r'
-- 埋め込みのNULを含むリテラルは、専用のまとまりにだけ書く（他の検査の結果が、リテラルの置き場所で変わらないようにする）
#guard (batches .full 1).all fun b => b.name == nulBatch || b.cases.all fun c => (c.decls ++ c.body).all fun s => (s.splitOn "\\0").length == 1
-- 生成するプログラムの名前に、`__` を含めない
#guard (batches .quick 1).all fun b => b.cases.all fun c => (c.decls ++ c.body).all fun s => (s.splitOn "__").length == 1

end CmVerify.Items.Cm.Op12
