import CmVerify.Spec.Format

/-!
# 標準出力への出力の意味論

`print` と `println` の呼び出しの並びが、標準出力へ書くバイトの並びを定める。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/stdlib/io.md` の「コンソール出力」（`print` は改行なし、`println` は改行つき。`eprint` と `eprintln` は標準エラー出力へ書き、引数の無い `eprintln()` は改行だけを出力する）
- `docs/tutorials/ja/basics/string-interpolation.md` の「整形できる型」（`print` と `println` の直接の引数に書けるのは、数値、`bool`、`char`、`string`、enumの値、ユニオン）
- `docs/tutorials/ja/advanced/strings.md` の「trim()・first()/last()・埋め込みNULの規則」（出力は、NULで打ち切られない）
- 値の文字列は、補間と同じ規則で決まる（`CmVerify/Spec/Format.lean`）

仕様に明記が無く、次のように決めた（人が確認する点）。

- 引数の無い `println()` は、`eprintln()` と同じく、改行だけを出力する
- 改行は、1バイトの `\n` である
- 呼び出しは、呼んだ順に、欠けずに出力へ並ぶ（プログラムが途中で止まるときも、それまでの出力は残る）
-/

namespace CmVerify.Spec.Print

/-- 1回の出力 -/
inductive Out where
  /-- `print` へ渡した値の文字列 -/
  | text (s : String)
  /-- `println` へ渡した値の文字列 -/
  | line (s : String)
  /-- 引数の無い `println()` -/
  | blank
  deriving Repr, DecidableEq, Inhabited

/-- 1回の出力が書く文字列 -/
def Out.written : Out → String
  | .text s => s
  | .line s => s ++ "\n"
  | .blank => "\n"

/-- 出力の並びが書く文字列 -/
def run : List Out → String
  | [] => ""
  | o :: os => o.written ++ run os

/-- 出力の並びが書くバイトの並び -/
def bytes (os : List Out) : List Nat := Text.utf8 (run os)

/-- 出力の並びが書く行の並び（最後の改行の後の空の行は除く） -/
def rows (os : List Out) : List String :=
  let ls := (run os).splitOn "\n"
  if ls.getLast? == some "" then ls.dropLast else ls

/-- 出力の並びを分けて実行しても、続けて実行したものと同じ文字列になる -/
theorem run_append (a b : List Out) : run (a ++ b) = run a ++ run b := by
  induction a with
  | nil => simp [run]
  | cons o os ih => simp [run, ih, String.append_assoc]

/-- `print(a); println(b)` は、つないだ文字列の `println` と同じ出力になる -/
theorem text_line (a b : String) : run [.text a, .line b] = run [.line (a ++ b)] := by
  simp [run, Out.written, String.append_assoc]

/-- `println()` は、空の文字列の `println` と同じ出力になる -/
theorem blank_line : run [.blank] = run [.line ""] := by
  simp [run, Out.written]

end CmVerify.Spec.Print
