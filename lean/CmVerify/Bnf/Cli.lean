import CmVerify.Bnf.Run
import CmVerify.Bnf.Program.Run
import CmVerify.Bnf.Output.Run
import CmVerify.Bnf.Source.Run

/-!
# `cmbnf` コマンドのサブコマンド

`docs/bnf/` の文法の検査を動かす。
`cmverify` と分けてあるのは、検証項目のモジュールを取り込まずに、すぐ始められるようにするためである（`cmverify` は、始まるまでに十数秒かかる）。

- `cmbnf check [オプション]`: 文法を検査し、文法でリポジトリの `.cm` を字句に分け、構文解析できることを確かめる
- `cmbnf programs [オプション]`: 文法の選択肢ごとの最小のプログラムを作り、`cm` が構文エラーにしないことを確かめる
- `cmbnf output [オプション]`: `cm` が出力するLLVM IRが出力の文法に合い、文法の形が全て出力に現れることを確かめる
- `cmbnf source [オプション]`: バックエンドの文法の `@reject` の選択肢を、`cm` が、書いてある診断で拒否することを確かめる

`lean/` を作業ディレクトリにして `./.lake/build/bin/cmbnf ...` で動かす（`make verify-bnf`、`make verify-bnf-programs`、`make verify-bnf-output` から呼ぶ）。
終了コードは、成功が0、検査の失敗が1、使い方の誤りが2である。

実行ファイルの入口（`lean/BnfMain.lean`）には `main` だけを置き、中身はここに書く（ライブラリの中にあれば、証明の検査の対象になる）。
-/

namespace CmVerify.Bnf.Cli

def usage : String :=
  "使い方:\n" ++ Run.usage ++ "\n" ++ Program.Run.usage ++ "\n" ++ Output.Run.usage ++ "\n" ++ Source.Run.usage

/-- サブコマンドを選んで動かす -/
def dispatch : List String → IO UInt32
  | "check" :: rest =>
    match Run.parseArgs rest {} with
    | .ok c => Run.run c
    | .error e => do
      IO.eprintln s!"{e}\n{usage}"
      pure 2
  | "programs" :: rest =>
    match Program.Run.parseArgs rest {} with
    | .ok c => Program.Run.run c
    | .error e => do
      IO.eprintln s!"{e}\n{usage}"
      pure 2
  | "output" :: rest =>
    match Output.Run.parseArgs rest {} with
    | .ok c => Output.Run.run c
    | .error e => do
      IO.eprintln s!"{e}\n{usage}"
      pure 2
  | "source" :: rest =>
    match Source.Run.parseArgs rest {} with
    | .ok c => Source.Run.run c
    | .error e => do
      IO.eprintln s!"{e}\n{usage}"
      pure 2
  | _ => do
    IO.eprintln usage
    pure 2

end CmVerify.Bnf.Cli
