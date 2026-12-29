import CmVerify.Bnf.Cli

/-!
# `cmbnf` コマンドの入口

中身は `lean/CmVerify/Bnf/Cli.lean` にある。
このファイルは、既定のビルドに入れない（`lake check` は、既定のビルドの全てのモジュールを1つの環境に取り込むので、`main` を持つファイルが2つあると失敗する）。
-/

def main (args : List String) : IO UInt32 := CmVerify.Bnf.Cli.dispatch args
