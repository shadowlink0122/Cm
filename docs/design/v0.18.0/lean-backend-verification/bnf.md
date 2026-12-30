# BNFの形式と配置

[Leanによるバックエンドの検証](../lean-backend-verification.html)の設計のうち、構文を書くBNFの置き場所、記法、検査を示す。

## 配置

```text
docs/bnf/
  README.md              検査の説明と更新の手順
  notation.md            記法の説明
  corpus-exclude.txt     字句に分けられないことが分かっている .cm の一覧
  parse-exclude.txt      構文解析できないことが分かっている .cm の一覧
  programs-exclude.txt   最小のプログラムを実装が受け付けないことが分かっている選択肢の一覧
  output-unused.txt      出力に現れないことが分かっている形の一覧
  support-matrix.txt     バックエンドの対応表の行と、文法の選択肢の対応づけ
  common/                Cmの構文（全バックエンドで共通）
    README.md            文法の分け方、選択肢の名前、導出が2通りある所
    limits.md            実装との違い（文法で表せないものと、文法に入れていない形）
    lexical.bnf
    type.bnf
    expr.bnf
    stmt.bnf
    decl.bnf
  llvm/
    README.md            出力の文法の決まりと、出力での確認
    output.bnf           共通の生成処理が出すLLVM IR
  jit/
    source.bnf           受け付ける構文
    output.bnf           出力する構文
  native/
  wasm/
  js/
  sv/
  baremetal/
  uefi/
```

- `native` から `uefi` までの各ディレクトリにも、`jit` と同じ2つのファイルを置く（`@reject` の選択肢の例は、同じディレクトリの `reject/規則/名前.cm` に、そのバックエンドでは動かさないテストのうち、`@reject` した構文を使うものの一覧は、同じディレクトリの `parse-exclude.txt` に置く）
- `docs/design/cm_grammar.md` のBNFは `docs/bnf/common/` から生成し、同じ文法を2か所で管理しない
- `scripts/validate_bnf.py` は使われていないので削除し、検査をLean側の1つの実装にまとめる
- 今あるのは、説明の文書、4つの一覧、対応表との対応づけ、`common/` の5つの文法、`llvm/output.bnf`、`native/source.bnf`（と、その `reject/` の例、`parse-exclude.txt`）、`native/output.bnf` で、検査の詳しい説明は [`docs/bnf/README.md`](../../../bnf/README.html) に、記法の詳しい説明は [`docs/bnf/notation.md`](../../../bnf/notation.html) に、出力の文法の説明は [`docs/bnf/llvm/README.md`](../../../bnf/llvm/README.html) に、nativeが受け付ける構文の文法の説明は [`docs/bnf/native/README.md`](../../../bnf/native/README.html) にある
  - native以外のバックエンドのディレクトリは、まだ無く、`cm_grammar.md` のBNFも、まだ生成していない（`scripts/validate_bnf.py` も、まだ消していない）

## 記法

`docs/design/cm_grammar.md` と同じ記法（`::=`、`|`、`*`、`+`、`?`、`( )`、`'x'`、`[ ]`、`#`）に、次の指示を加える。

| 指示 | 意味 |
|---|---|
| `@grammar 名前` | 文法の名前（ファイルの先頭に1回だけ書く。`docs/bnf/` からのパスと一致させ、`common/lexical.bnf` なら `common.lexical`） |
| `@import 名前` | 別の文法の規則を全て取り込む（取り込みの取り込みも含む） |
| `@start 規則` | 開始の規則（字句だけの文法では書かない） |
| `@token 規則 ::= ...` | 字句の規則 |
| `@skip 規則 ::= ...` | 読み飛ばす字句（空白、注釈） |
| `@fragment 規則 ::= ...` | 字句の規則の部品（それだけでは字句にならない） |
| `@extend 規則 ::= ...` | 取り込んだ規則に選択肢を足す |
| `@reject 規則.名前 診断` | 取り込んだ選択肢を受け付けない。コンパイルが指定の診断で失敗することを表す |
| 選択肢の先頭の `@名前` | 選択肢の名前。規則の中で重複しない |

共通の式の文法は次のように書く。

```bnf
@grammar common.expr
@import common.type
@start expr

additive_expr ::= @Add additive_expr '+' multiplicative_expr
                | @Sub additive_expr '-' multiplicative_expr
                | multiplicative_expr
```

svの受け付ける構文は、共通の文法との差分だけを書く。

```bnf
@grammar sv.source
@import common.decl
@start program

@reject type.Float SV004
@reject type.Pointer SV002
@extend type ::= @BitVector 'bit' '[' const_expr ']'
```

- 選択肢の名前は、型付けの規則、意味論、検証項目、報告のすべてで同じものを使う（例: `additive_expr.Add`）
- 規則の名前が1つだけの選択肢（非終端記号か、字句の規則の名前）は、構文木に節を作らないので、名前を省略できる
- 規則と指示は行の先頭から書き、続きの行は字下げする
- 字句の規則の右辺は正規表現で、`@fragment` の規則だけを参照でき、`[ ]` は字句の規則の中だけで使える
- `@reject` の診断には、エラーコード（`SV004` など）か、コードの無い診断ではメッセージの識別子（`NostdForbiddenCall` など）を書く
- `@reject` ごとに、その選択肢を使うプログラム（手で書いた例か、文法から作る最小のプログラム）のコンパイルが失敗して、診断が一致することを確かめる
- 出力する構文は、先読みで選択肢を1つに決められる形に書き、決められない箇所は検査でエラーにする

## 字句への分け方

- 入力の先頭から、`@token` と `@skip` の全ての規則のうち、最も長く一致するものを選ぶ（同じ長さなら、先に書かれた規則で、取り込んだ文法の規則が先）
- 字句は、種類（規則の名前）、文字列、位置、前の字句とくっついているかどうか（間に読み飛ばした字句が無いこと）を持つ
- 演算子と区切りの記号は、1文字ずつの字句にする（入れ子のジェネリクスの `>>` を、2つの `>` として読めるようにするため）
- 予約語は、識別子の規則より前に書いた字句の規則にして、識別子と区別する

## リテラルの意味

- 構文の規則の中の `'x'` は、同じ字句の規則で字句に分ける（読み飛ばす字句を挟まずに、1つ以上の字句に分けられなければ、BNFの誤りにする）
- 入力の側では、その字句の並びと種類も文字列も一致し、2つ目からの字句が前の字句とくっついているときに一致する（`'>>'` は、くっついた2つの `>` に一致する）
- 構文の規則の中の、字句の規則の名前は、その種類の字句1つに一致する

## 検査

`make verify-bnf` で次を検査する。

- 書式の誤り、未定義の規則、開始の規則から届かない規則、名前の重複
- 字句の規則の誤り（再帰、空の文字列との一致）と、構文の規則のリテラルを字句に分けられること
- Cmの字句の文法が、実装の予約語の表と一致し、リポジトリの `.cm` を全て字句に分けられること
- Cmの構文の文法で、リポジトリの `.cm` を全て構文解析できること（文法が、実装より狭くないこと）
- Cmの構文の文法の選択肢ごとに作った最小のプログラムを、`cm check` が構文エラーにしないこと（文法が、実装より広くないこと）
- 出力する構文の、先読みで決められない選択肢
- nativeが最適化なしで出力するLLVM IRを、出力の文法で全て読めることと、文法の形が全て出力に現れること（文法が、出力より狭くも広くもないこと）
- `@reject` が、実装（その選択肢を使うプログラムを、書いた診断を出して拒否し、ほかの選択肢の最小のプログラムを、同じ診断で拒否せず、バックエンドで動かすテストを、`@reject` を付けたままの文法で全て読める）と、`docs/design/backend_support_matrix.md` の対応の有無の、どちらとも食い違わないこと
- `docs/bnf/` から生成したファイル（Leanの規則の一覧、`cm_grammar.md` のBNF）が最新であること

今あるのは初めの8つで、最後の1つは、まだ無い（`@reject` は、nativeの文法の分だけを確かめる）。
最小のプログラムの検査、`@reject` を実装と比べる検査、出力の検査は、`cm` が要るので、`make verify-bnf-programs` と `make verify-bnf-output` に分けてある。
