# CM-COND-01: 条件付きコンパイル

[検証の項目の一覧](../lean-verification-items.md) の `CM-COND-01` を、nativeバックエンドについて確かめる検査である。
枠組みは [nativeバックエンドの検証の実装](../lean-native.md) にある。

## 対象

条件によって残るソースを変える3つの書き方が、残すはずの行と宣言だけを残すことを確かめる。

```cm
#ifdef CMV_ON                   // -D で定義したシンボルと、組み込みのシンボル
    println("kept");
#else
    この行は、読めない文でもよい
#end

#[target(native)]               // 宣言ごとの条件（一致しない版は、型検査より前に取り除かれる）
int version() { return 1; }
#[target(js, wasm)]
string version() { return document_title(); }
```

ソースは `lean/CmVerify/Items/Cm/Cond01.lean` と `Cond01/` にあり、全て実行の照合である。
1つの最適化レベルあたり、`LEVEL=quick` は981件、`LEVEL=full` は4,941件（`tree_` の、3個のブロックの条件を全て調べる）になる。

| 名前の始まり | 確かめること | ソース | 件数 |
|---|---|---|---|
| `tree_` | `#ifdef`、`#ifndef`、`#else`、`#end` の入れ子（ブロックが2個までの全てと、3個の全ての形） | `Trees.lean` | 432 |
| `place_` | 関数の本体のほかの場所に書いたディレクティブ（フィールド、仮引数、リテラルの要素、式の途中など34か所） | `Places.lean` | 68 |
| `drop_` | 捨てる行には、プログラムとして読めない文字の並びも書ける | `Places.lean` | 46 |
| `form_` | 空白、コメント、CRLFの改行、ファイルの先頭と末尾の行、200段の入れ子 | `Forms.lean` | 17 |
| `symbol_`、`define_` | 組み込みのシンボルどうしの関係と、`-D` の3つの書き方 | `Symbols.lean` | 34 |
| `refused_`、`reject_line_` | 対応しないディレクティブの診断と、捨てた行の後ろの診断の行番号 | `Errors.lean` | 23 |
| `target_` | `#[target(…)]` の全ての名前と、OR、AND、否定の組 | `Targets.lean` | 175 |
| `kind_`、`reject_kind_` | `#[target(…)]` と `#[test]` を付ける宣言の種類（29種類） | `Kinds.lean` | 107 |
| `platform_`、`reject_platform_` | `//! platform:` の全ての名前、一覧、否定、書く行 | `Platform.lean` | 79 |

わざと壊した出力は `lean/mutants/native/CM-COND-01.json` にある。

## 意味の定義

`lean/CmVerify/Spec/Conditional.lean` で、残る行を2つの方法で定め、どの入れ子でも同じになることを証明した。

- 入れ子の上で、外側の条件が全て成り立つ行だけを残す（`Doc.kept`）
- 文書が説明する手順のとおりに、3つの印を積んだスタックで、行を1つずつ読む（`run`）

残した後の行の数が元と同じになること（`kept_length`）と、外側の条件が成り立たなければ内側の条件によらず何も残らないこと（`kept_off`）も、証明した。

## 期待値の根拠

| 文書 | 使った規則 |
|---|---|
| `docs/tutorials/ja/compiler/common/preprocessor.md` | ディレクティブ、入れ子、組み込みのシンボル、名前の一覧、`#[target(…)]` の条件の規則、行番号、閉じ忘れのエラー |
| `docs/architecture/pipeline/conditional-compilation.md` | 読む手順、シンボルに使える字、`-D` の書き方、捨てる行の中身、`//! platform:` の判定 |
| `docs/architecture/pipeline/attributes.md` | `@[…]` の書き方、属性を付けられる宣言、`#[test]` |
| `docs/tutorials/ja/advanced/inline-asm.md` | `#end` の代わりの `#endif` |

### 仕様に明記が無く、定義で決めた点

- 対応する `#ifdef` の無い `#end` と `#else` は、エラーになるとした（チュートリアルは、必ず対応させるとしている。`docs/architecture/` は診断しないと書いていて、今の `cm` と違う。#879）
- `import` を囲んだ `#ifdef` は、捨てる側の `import` を読まないとした

## 対象にしないもの

- `__DEBUG__`（`cm` を作ったときの設定で決まる。#665）
- 未対応の `#if` と `#elif`（#667）と、複数行の文字列とコメントの中のディレクティブ（#666）
- 取り込んだファイルの中の条件（`import` に付けた `#[target(…)]` は #1519、使わない関数の属性は #1526、別名で取り込む関数は #1527、`//! platform:` は #862）
- native以外のターゲットで残る宣言

## 既知の失敗

| issue | 件数 | 内容 |
|---|---|---|
| #1525 | 15 | `macro`、`constexpr`、`namespace`、`impl` の中の演算子、宣言と同時に作る変数に付けた `#[target(…)]` が効かない |
| #1520 | 4 | `extern "C" { … }` と `use libc { … }` の中の宣言に、`#[target(…)]` を付けられない |
