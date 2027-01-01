/-!
# `async` と `await` の検査のプログラムの形

プログラムと、`cm compile` に期待する終わり方を持つ型と、プログラムを組み立てる関数を置く。
-/

namespace CmVerify.Items.Nat.Async01

/-- `cm compile` に期待する終わり方 -/
inductive Want where
  /-- `async` と `await` の診断で拒否する -/
  | refuse
  /--
  拒否する（どの診断かは決めない）。
  `async` と `await` の診断のほかに、位置の付いた診断（構文エラーと、型検査のエラー）も受け付ける。
  どの出力先でも書けない形とみなすか、nativeだけが拒否する形とみなすかを、文書から決められない形に使う。
  -/
  | stop
  /-- 受理し、実行ファイルがこの行を出力して、終了コード `0` で終わる -/
  | runs (lines : List String)
  deriving Inhabited, Repr, BEq

/-- 検査の1つのプログラム（`files` は、`main.cm` と同じフォルダに置く、ほかのファイルの名前と中身） -/
structure Program where
  tag : String
  source : String
  want : Want
  files : List (String × String) := []
  deriving Inhabited

/-- 宣言を並べたプログラム（`main` も `decls` に書く） -/
def whole (tag : String) (decls : List String) (want : Want := .refuse) : Program :=
  { tag, want, source := "import std::io::println;\n\n" ++ "\n\n".intercalate decls ++ "\n" }

/-- `main` の本体の文 -/
def mainOf (body : List String) : String :=
  "int main() {\n" ++ String.join ((body ++ ["return 0;"]).map fun l => s!"    {l}\n") ++ "}"

/-- 宣言と、`main` の本体の文から作るプログラム -/
def program (tag : String) (decls body : List String) (want : Want := .refuse) : Program :=
  whole tag (decls ++ [mainOf body]) want

/-- 式の値を出力する文 -/
def out (e : String) : String := "println(\"{" ++ e ++ "}\");"

/-- 呼ばれる、普通の関数 -/
def four : String := "int four() {\n    return 4;\n}"

/-- 呼ばれる、`async` の関数 -/
def soon : String := "async int soon() {\n    return 4;\n}"

/-- 値をそのまま返す、普通の関数 -/
def echo : String := "int echo(int v) {\n    return v;\n}"

/-- 静的メソッドとメソッドを持つ構造体（ラムダの本体からも呼べる） -/
def cell : List String := [
  "struct Cell {\n    int v;\n}",
  "impl Cell {\n    int get() {\n        return self.v;\n    }\n    static int twice(int v) {\n        return v * 2;\n    }\n}"]

end CmVerify.Items.Nat.Async01
