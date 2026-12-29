import CmVerify.Bnf.Grammar
import CmVerify.Bnf.Read
import CmVerify.Bnf.Read.Test
import CmVerify.Bnf.Load
import CmVerify.Bnf.Automaton
import CmVerify.Bnf.Lex
import CmVerify.Bnf.Lex.Test
import CmVerify.Bnf.Check
import CmVerify.Bnf.Broken
import CmVerify.Bnf.Check.Test
import CmVerify.Bnf.Keyword
import CmVerify.Bnf.Keyword.Test
import CmVerify.Bnf.Corpus
import CmVerify.Bnf.Corpus.Test
import CmVerify.Bnf.Example
import CmVerify.Bnf.Run
import CmVerify.Bnf.Cli

/-!
# `docs/bnf/` の文法の読み込みと検査

BNFのモジュールと、その確認（`…/Test.lean` の `#guard`）の一覧である。
検証項目のモジュールを取り込まないので、`lake build +CmVerify.Bnf` で、これだけをビルドできる（`make verify-bnf`）。
-/
