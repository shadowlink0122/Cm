# BNFの文法

Cmの構文と、バックエンドが出力する言語の構文を、同じ記法のBNFで書く場所である。
[Leanによるバックエンドの検証](../design/v0.18.0/lean-backend-verification.html)が、文法としてこのディレクトリのファイルを読む（設計は [BNFの形式と配置](../design/v0.18.0/lean-backend-verification/bnf.html)）。

## 置き場所

| ファイル | 内容 |
|---|---|
| [`notation.md`](notation.html) | 記法、字句への分け方、リテラルの意味、文法の検査が報告する誤り |
| `common/` | Cmの字句と構文の文法（全てのバックエンドで共通）。ファイルの分け方と選択肢の名前は [`common/README.md`](common/README.html)、実装との違いは [`common/limits.md`](common/limits.html) |
| `corpus-exclude.txt` | 字句に分けられないことが分かっている `.cm` の一覧（1行に、リポジトリの直下からのパスと理由） |
| `parse-exclude.txt` | 構文解析できないことが分かっている `.cm` の一覧（同じ形） |
| `programs-exclude.txt` | 最小のプログラムを実装が受け付けないことが分かっている選択肢の一覧（1行に、`規則.名前` と理由） |
| `llvm/output.bnf`、`native/output.bnf` | `cm` が最適化なしで出力するLLVM IRの文法（共通の形と、nativeだけの形）。決まりと確認は [`llvm/README.md`](llvm/README.html) |
| `output-unused.txt` | 出力に現れないことが分かっている形の一覧（1行に、`規則.名前` と理由） |
| `native/source.bnf`、`native/reject/`、`native/parse-exclude.txt` | nativeバックエンドが受け付ける構文の文法（`common.decl` を取り込み、受け付けない選択肢を `@reject` で書く）、`@reject` の選択肢の例、nativeでは動かさないテストのうち、この文法で読めないものの一覧。書き方と確認は [`native/README.md`](native/README.html) |
| `support-matrix.txt` | [バックエンドの対応表](../design/backend_support_matrix.html)の行と、文法の選択肢の対応づけ（書き方は [`native/README.md`](native/README.html)） |

- 文法の名前は、このディレクトリからのパスの `/` を `.` に替えて、`.bnf` を除いたものにする（`common/lexical.bnf` は `common.lexical`。ファイルとディレクトリの名前に `.` は使えない）
- native以外の、バックエンドが受け付ける構文の文法と、出力の文法は、まだ無い（受け付ける構文の文法は、`common.decl` を取り込み、違いを `@extend` と `@reject` で書く）

## 構文解析

合成した文法（取り込んだ規則と `@extend` を合わせたもの）と字句の並びから、入力が開始の規則に一致するかどうかを決める（`lean/CmVerify/Bnf/Parse/`。Earleyの方法）。

- 左再帰、曖昧な文法、`*`、`+`、`?`、`( )`、空に導出できる規則を、そのまま扱う（`@reject` された選択肢は使わない）
- 一致しないときは、一番先まで読めた字句の位置（ファイル、行、列、字句）と、そこに書ける字句（多いときは、初めの8個）を報告する
- 一致したときは、導出を1つ取り出して、使った選択肢を数える（入力に別の導出もあるかどうかも分かる）
- 繰り返しは、入力と文法の大きさで決まる回数で止まり、再帰の深さは、入力の大きさで増えない
- 時間と記憶は、ほぼ入力の大きさに比例するが、右に入れ子になる形（`a = b = c = …` や、条件式の連なり）では、入れ子の深さの2乗になる

## 検査

`cmbnf check`（`lean/CmVerify/Bnf/`）が、次の10個を確かめる（`cm` は使わない）。

1. 文法の検査: 書式、規則の参照、開始の規則から届かない規則、選択肢の名前、`@extend` と `@reject`、字句の規則、構文の規則のリテラル、出力の文法の先読み
2. 予約語の照合: `src/internal/syntax/lexer/lexer.cpp` の予約語の表と、`common.lexical` の `keyword` が一致する
3. 字句の例の確認: 結果を決めてある入力（`lean/CmVerify/Bnf/Example.lean`）が、決めた通りの字句に分かれるか、決めた位置で止まる
4. 字句のコーパスでの確認: `tests/`、`libs/`、`examples/` の下の `.cm`（同じ場所に同じ名前の `.error` があるものを除く）を、`common.lexical` で全て字句に分けられる（`corpus-exclude.txt` のファイルは、分けられないことを確かめる）
5. 構文の例の確認: 結果を決めてある入力（`lean/CmVerify/Bnf/Parse/Sample.lean`）を `common.decl` で構文解析し、読めるかどうか、止まる位置、使う選択肢が、決めた通りになる
6. 構文のコーパスでの確認: 4と同じ `.cm` を、`common.decl` で全て構文解析できる（文法が、実装より狭くないこと）
7. 出力の例の確認: 結果を決めてあるIR（`lean/CmVerify/Bnf/Output/Sample.lean`）を `native.output` で読み、読めるかどうか、止まる位置、使う選択肢が、決めた通りになる
8. 誤りを検出できることの確認: 誤りを含む小さい文法（`lean/CmVerify/Bnf/Broken.lean`）の誤りを、1の検査が、決めたファイルと行に報告する
9. 対応表との照合: バックエンドの対応表（`docs/design/backend_support_matrix.md`）の欄と、バックエンドの文法の `@reject` が、`support-matrix.txt` の対応づけで食い違わない（[`native/README.md`](native/README.html)）
10. バックエンドのテストの確認: nativeで動かすテスト（4で集めた `.cm` のうち、`tests/common/` と `tests/llvm/` のもの）を、`native.source` で全て構文解析できる（`@reject` が、実装が受け付ける構文に掛かっていないこと）

`cmbnf programs` が、最小のプログラムを確かめる（文法が、実装より広くないこと。`cm` を使う）。
`cmbnf source` が、バックエンドの文法の `@reject` を確かめる（`@reject` の選択肢を使うプログラムを、実装が診断を出して拒否し、ほかの選択肢のプログラムを、同じ診断で拒否しないこと。`cm` を使う。[`native/README.md`](native/README.html)）。
`cmbnf output` が、`cm` が出力するLLVM IRを確かめる（出力の文法が、出力より狭くも広くもないこと。`cm` を使う。[`llvm/README.md`](llvm/README.html)）。

### 構文のコーパスでの確認

- 字句に分ける前に、実装と同じ書き換えをする（条件付きコンパイルの名前は、定義されている、いないの組み合わせごとに構文解析する。[`common/README.md`](common/README.html) の「文法の外の書き換え」）
- 対象から外すディレクトリは、`Makefile` の `BNF_SYNTAX_SKIP` に書く（`--syntax-skip` で渡す。`tests/common/`、`libs/`、`examples/` の下は外せない）
  - `tests/sv/` と `tests/regression/cases/sv/`: SystemVerilog向けのテストで、実装がSystemVerilogのときだけ読む構文（`always`、`assign`、`initial`、属性の無い変数の初めの値の省略、`{ }` の連接）を使うファイルがあり、共通の文法では読めない
- 構文解析できないファイルが1つでもあれば、失敗にする
  - 実装も構文エラーにするファイルだけを、理由と一緒に `parse-exclude.txt` に書く（構文エラーの診断を確かめるテストなど）
  - 一覧にあるのに構文解析できたファイルと、対象の中に無いファイルは、失敗にする
- ディレクトリごとのファイルと字句の数、構文解析の回数、除外したファイル、かかった時間を出す
- 1回も使われなかった選択肢と、入力に2通りの導出があった所も出す（失敗にはしない）

### 最小のプログラム

- `common.decl` の全ての選択肢（名前の無いものも含む）について、その選択肢を使う一番短い入力を、開始の規則から作る
  - 選択肢の中の `?`、`*`、`+`、`( )` の分かれ方にも、それを使う入力を作る（除外の一覧では、`規則.名前#番号` と書く）
  - 字句の規則の名前には、種類ごとに決めた例を当てる（`lean/CmVerify/Bnf/Program.lean` の `examples`。その種類の字句1つになることを確かめる）
- 作った入力ごとに、この構文解析で読めることと、`cm check` が構文エラーにしないことを確かめる
  - 後の段階の診断（型の誤りなど）は、失敗にしない（`cm check` の出力に、構文エラーの行が無く、ファイルを最後まで調べたことを表す行がある）
  - シグナルでの異常終了、`internal error`、時間切れ（30秒）は、失敗にする
- `cm check` が構文エラーにしたら、文法が広すぎるので、文法を直す
  - 文法で表せない条件か、実装の不具合で通らない選択肢だけを、理由と一緒に `programs-exclude.txt` に書く（一覧にあるのに通る選択肢と、文法に無い選択肢は、失敗にする）
- 選択肢の数、作ったプログラムの数、構文エラーにならなかった数、除外した選択肢と理由を出す（`--work` を渡すと、作ったプログラムと結果の一覧 `programs.txt` を残す）
- `--pairs` を渡すと、選択肢の中の規則を別の選択肢にした入力も作って、実装に読ませる（文法を変えたときの探索に使う。通らない入力は、一覧に出すだけで、失敗にしない）

## 動かし方

リポジトリの直下で実行する（Leanの準備は `lean/README.md` にある）。

```sh
make verify-bnf
make verify-bnf-programs
make verify-bnf-output
```

- `make verify-bnf` は、BNFのモジュールと実行ファイル `cmbnf` をビルドしてから、`cmbnf check` を動かす（検証項目のビルドを待たない）
- `make verify-bnf-programs` は、ビルドをせずに `cmbnf programs` と `cmbnf source` を動かす（先に `make build` と `make verify-bnf` が要る。作ったプログラムは `.tmp/verify/bnf-programs/` と `.tmp/verify/bnf-source/` に残る）
- `make verify-bnf-output` は、ビルドをせずに `cmbnf output` を動かす（先に `make build` と `make verify-bnf` が要る。作ったIRは `.tmp/verify/bnf-output/ir/` に残る）
- どれも、合格した対象を件数と一緒に出し、問題があれば、全て出してから失敗で終わる

## 文法を変えるときの手順

出力の文法（`llvm/output.bnf`、`native/output.bnf`）を変えるときの手順は [`llvm/README.md`](llvm/README.html) に、バックエンドが受け付ける構文の文法（`native/source.bnf`）を変えるときの手順は [`native/README.md`](native/README.html) にある。

1. `.bnf` を変える（新しいファイルは、`@grammar` の名前をパスに合わせる。選択肢の名前の付け方は [`common/README.md`](common/README.html)）
   - 選択肢の名前を変えたときと、選択肢を分け直したときは、その選択肢を指す `@reject` と、`support-matrix.txt` も直す
2. 変えた字句の例を `lean/CmVerify/Bnf/Example.lean` に、変えた構文の例を `lean/CmVerify/Bnf/Parse/Sample.lean` に足す
   - 実装が字句をどう分けるかは、`./cm check -d=trace <ファイル>` の `[LEXER]` の行で確かめる
3. 実装の予約語の表（`lexer.cpp` の `init_keywords`）を変えたときは、`common/lexical.bnf` の `keyword` も同じにする（表の書き方を変えて、照合が表を読めなくなったときは、`lean/CmVerify/Bnf/Keyword.lean` の読み方を直す）
4. 文法の検査を足したときは、その誤りを含む文法を `lean/CmVerify/Bnf/Broken.lean` に足す（例の無い誤りの種類があると、失敗する）
5. `make verify-bnf` を動かす
   - 字句に分けられない、構文解析できない `.cm` は、`./cm check <ファイル>` で確かめ、実装が受け付けるなら、文法を直す
   - 実装も誤りにするファイルだけを、理由と一緒に `corpus-exclude.txt` か `parse-exclude.txt` に書く
6. `make verify-bnf-programs` を動かす（構文の規則を変えたときは、`cd lean && ./.lake/build/bin/cmbnf programs --pairs` でも、実装が受け付けない形を探す。2分ほどかかる）

## 表せないものと、確かめていないもの

- 実装が字句に分ける前にする書き換えと、導出が2通りある所は [`common/README.md`](common/README.html) に、文法で表せないもの（先読みで読み方を決める所など）と、文法に入れていない形は [`common/limits.md`](common/limits.html) にある
- 文法が実装より狭くないことは、リポジトリの `.cm` でだけ確かめる（`.cm` に現れない構文を、文法が読めないことは、検出できない）
- 文法が実装より広くないことは、選択肢ごとの最小のプログラムでだけ確かめる（選択肢を組み合わせたときにだけ実装が受け付けない形は、`--pairs` で探して、[`common/limits.md`](common/limits.html) に書く）
- `cm check` は、SystemVerilogでないときの読み方で確かめる
- バックエンドが、構文でない理由（コマンドの引数など）で拒否するものと、`@reject` で確かめていないものは、[`native/README.md`](native/README.html) にある
