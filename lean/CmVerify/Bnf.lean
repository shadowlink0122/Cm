import CmVerify.Bnf.Grammar
import CmVerify.Bnf.Read
import CmVerify.Bnf.Read.Test
import CmVerify.Bnf.Load
import CmVerify.Bnf.Automaton
import CmVerify.Bnf.Lex
import CmVerify.Bnf.Lex.Test
import CmVerify.Bnf.Parse.Table
import CmVerify.Bnf.Output.Table
import CmVerify.Bnf.Output.Lookahead
import CmVerify.Bnf.Check
import CmVerify.Bnf.Broken
import CmVerify.Bnf.Check.Test
import CmVerify.Bnf.Keyword
import CmVerify.Bnf.Keyword.Test
import CmVerify.Bnf.Corpus
import CmVerify.Bnf.Corpus.Test
import CmVerify.Bnf.Example
import CmVerify.Bnf.Parse.Earley
import CmVerify.Bnf.Parse.Test
import CmVerify.Bnf.Parse.Sample
import CmVerify.Bnf.Prepare
import CmVerify.Bnf.Prepare.Test
import CmVerify.Bnf.Parse.Corpus
import CmVerify.Bnf.Parse.Corpus.Test
import CmVerify.Bnf.Program
import CmVerify.Bnf.Program.Test
import CmVerify.Bnf.Program.Run
import CmVerify.Bnf.Output.Parse
import CmVerify.Bnf.Output.Usage
import CmVerify.Bnf.Output.Test
import CmVerify.Bnf.Output.Sample
import CmVerify.Bnf.Matrix
import CmVerify.Bnf.Matrix.Test
import CmVerify.Bnf.Run
import CmVerify.Bnf.Output.Run
import CmVerify.Bnf.Diagnostic
import CmVerify.Bnf.Diagnostic.Test
import CmVerify.Bnf.Source
import CmVerify.Bnf.Source.Test
import CmVerify.Bnf.Source.Run
import CmVerify.Bnf.Cli

/-!
# `docs/bnf/` の文法の読み込み、検査、構文解析

BNFのモジュールと、その確認（`…/Test.lean` の `#guard`）の一覧である。
検証項目のモジュールを取り込まないので、`lake build +CmVerify.Bnf` で、これだけをビルドできる（`make verify-bnf`）。
-/
