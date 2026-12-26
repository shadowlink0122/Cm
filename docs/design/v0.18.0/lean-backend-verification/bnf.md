# BNFの形式と配置

[Leanによるバックエンドの検証](../lean-backend-verification.html)の設計のうち、構文を書くBNFの置き場所、記法、検査を示す。

## 配置

```text
docs/bnf/
  README.md              形式の説明と更新の手順
  common/                Cmの構文（全バックエンドで共通）
    lexical.bnf
    type.bnf
    expr.bnf
    stmt.bnf
    decl.bnf
  llvm/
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

- `native` から `uefi` までの各ディレクトリにも、`jit` と同じ2つのファイルを置く
- `docs/design/cm_grammar.md` のBNFは `docs/bnf/common/` から生成し、同じ文法を2か所で管理しない
- `scripts/validate_bnf.py` は使われていないので削除し、検査をLean側の1つの実装にまとめる

## 記法

`docs/design/cm_grammar.md` と同じ記法（`::=`、`|`、`*`、`+`、`?`、`( )`、`'x'`、`[ ]`、`#`）に、次の指示を加える。

| 指示 | 意味 |
|---|---|
| `@grammar 名前` | 文法の名前（ファイルの先頭に1回だけ書く） |
| `@import 名前` | 別の文法の規則を全て取り込む |
| `@start 規則` | 開始の規則 |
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
- 非終端記号1つだけの選択肢は、構文木に節を作らないので、名前を省略できる
- `@reject` の診断には、エラーコード（`SV004` など）か、コードの無い診断ではメッセージの識別子（`NostdForbiddenCall` など）を書く
- `@reject` からは、コンパイルが失敗して診断が一致することを確かめるテストを生成する
- 出力する構文は、先読みで選択肢を1つに決められる形に書き、決められない箇所は検査でエラーにする

## 検査

`make verify-bnf` で次を検査する。

- 書式の誤り、未定義の規則、開始の規則から届かない規則、名前の重複
- 出力する構文の、先読みで決められない選択肢
- `docs/bnf/` から生成したファイル（Leanの規則の一覧、`cm_grammar.md` のBNF）が最新であること
- `docs/design/backend_support_matrix.md` の対応の有無と、`@reject` の有無が食い違わないこと
