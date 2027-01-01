# CM-BUILTIN-06 `assert` と `panic` の終了コード

[検証の項目の一覧](../lean-verification-items.md) の `CM-BUILTIN-06` を、nativeバックエンドについて実装した内容を書く。
枠組みは [nativeバックエンドの検証の実装](../lean-native.md) にある。

## 対象

- `std::debug` の `assert`、`assert_eq`、`assert_ne`、`panic` が、条件のとおりにプログラムを止めること
- 止まるときの終了コードと文面
- 止まる前の出力が残り、止まった後の文が実行されないこと
- 値の無い `Result` と `Option` の `unwrap`、`expect`、`unwrap_err` が、`panic` と同じように止まること
- 引数の型や数の誤りが、コンパイルエラーになること

方法は、実行の照合だけである。
検査の作り方は `lean/CmVerify/Items/Cm/Builtin06/` の各ファイルの先頭に、わざと壊した出力は `lean/mutants/native/CM-BUILTIN-06.json` にある。

## 期待値の根拠

出力、`assert`、`panic` の並びから、標準出力の内容と終わり方を求める規則を、`lean/CmVerify/Spec/Assert.lean` に定義する。

| 文書 | 使った規則 |
|---|---|
| `docs/tutorials/ja/stdlib/core-utils.md` | 4つの関数の動作、使える型、成功したときに何も出力しないこと |
| `docs/tutorials/ja/compiler/sv/state-sim.md` | `assert` の失敗は `assertion failed: <msg>` を出力し、終了コードは `1` である |
| `docs/tutorials/ja/types/enums.md` | `unwrap()` と `expect(msg)` の失敗は、`panic: <メッセージ>` を出力して異常終了する |

### 仕様に明記が無く、定義で決めた点

- `assert` の文面は標準出力へ、`panic` の文面は標準エラー出力へ書く
- `panic(msg)` の文面は、`unwrap()` と同じ `panic: <メッセージ>` である
- `panic` の終了コードは、`0` でないことだけを定める（シグナルで止まるので、機械によって違う。macOSでは `133` である）
- 止まる前の出力は、改行していないものも残る
- `assert_eq` と `assert_ne` の失敗の表示は5行で、3行目と5行目に、左と右の値をそれぞれ出力する（`shown_` だけで確かめる）

## 組み合わせ

1つの最適化レベルで404件である。
止まる検査は、1件ずつ別のプログラムにする。

| 検査の名前 | 件数 | 変えるもの |
|---|---|---|
| `pass_if_`、`fail_if_`、`pass_once` | 113 | 56個の条件の式と、その否定。条件の式を評価する回数 |
| `fail_text_`、`panic_text_` | 34 | 17個のメッセージ（空、非ASCII、補間、改行、1万文字、raw文字列など） |
| `pass_at_`、`fail_at_`、`panic_at_` | 85 | 28個の場所（関数、再帰、ループ、`match`、メソッド、デストラクタ、`defer`、ジェネリックの本体など）と、ラムダ |
| `pass_eq_`、`fail_eq_`、`pass_ne_`、`fail_ne_` | 72 | 17組の型と値（整数、`bool`、`char`、`string`、enum、型の別名、`with Eq` の構造体）と、今は使えない4つの型 |
| `shown_` | 7 | 失敗したときに表示される値 |
| `panic_unwrap_` | 4 | `Result` と `Option` のメソッド |
| `pass_whole_`、`pass_import_` など | 26 | プログラムの終了コードと、6通りの取り込み方 |
| `reject_`、`accept_` | 32 | コンパイルエラーになる形と、同じ宣言を使う正しい形 |
| `example_` | 7 | 文書の例と、その値を変えたもの |
| `random_` | 24 | 擬似乱数で作る、ループ、分岐、`assert`、`panic` の組み合わせ |

## 対象にしないもの

- 規則を定めた文書が無いもの
  - 止まるときに、実行を待っている `defer` とデストラクタが動くかどうか（今は動かない）
  - 成功する `assert` のメッセージの式を評価するかどうか（今は評価する）
  - NULを含むメッセージ（今の `panic` は、NULで切れる）
- 他の項目で扱うもの
  - ゼロ除算（`CM-OP-02` など）、配列の範囲外（`CM-MEM-04`）、ユニオンの変種の不一致（`CM-CONV-11`）
  - 利用者が定義した `panic`（`CM-CALL-08`）、使われない `Result` の検査（`CM-FLOW-11`）
  - `std::core::panic` と、他のバックエンドとの一致（`NAT-PANIC-01`）

## 既知の失敗

| issue | 件数 | 内容 |
|---|---|---|
| #1131 | 5 | 浮動小数の `assert_eq` と `assert_ne` がコンパイルできず、失敗したときに表示される `long`、`bool`、`string` の値が誤る |
| #933 | 2 | `isize` と `usize` が `Eq` を満たさず、`assert_eq` へ渡せない |
| #1300 | 2 | 別名を付けて取り込んだ `panic` が、文面を標準出力へ書いて、終了コード `1` で終わる |
| #387 | 1 | ラムダの中で `assert` を呼ぶと、コンパイルできない |
