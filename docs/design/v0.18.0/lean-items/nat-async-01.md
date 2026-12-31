# NAT-ASYNC-01 `async` と `await` の拒否

[検証の項目の一覧](../lean-verification-items.md) の `NAT-ASYNC-01` を、nativeバックエンドについて実装した内容を書く。
枠組みは [nativeバックエンドの検証の実装](../lean-native.md) にある。

## 対象

- `async` の関数か `await` の式を使うプログラムを、`cm compile` が、どの最適化レベルでも、`async/await is only supported on the JS target` の診断で拒否し、実行ファイルを作らないこと
- `async` と `await` を使わないプログラムを拒否せず、期待どおりに動かすこと

方法は、道具を使う検査だけである。
検査の作り方は `lean/CmVerify/Items/Nat/Async01.lean` の先頭に、プログラムは `lean/CmVerify/Items/Nat/Async01/` の `Refused.lean` と `Accepted.lean` にある。

## 期待値の根拠

- [nativeの文法](../../../bnf/native/README.md) の「受け付けない選択肢」は、`async` を書いた修飾子（`modifiers.Async`）と `await` の式（`unary.Await`）を、この診断で拒否すると書いている
- [非同期イベントループ](../../../architecture/codegen-native/async-event-loop.md) は、非同期の実行を実装しているのはJavaScriptへの出力だけで、nativeは明示のエラーで拒否すると書いている
- `async` を書ける場所は、共通の文法（`docs/bnf/common/decl.bnf`）の `modifiers` で決まる
- `async` と `await` は、つづり全体が一致したときだけ予約語になる（`docs/bnf/common/lexical.bnf`）

### 仕様に明記が無く、定義で決めた点

- 「使う」は、ソースに書いてあることとする。呼ばれない関数、実行されない文、値を求めない式（`typeof` の中など）に書いたものも、拒否するのが正しい
- 条件付きコンパイルで外れる行と、`#[target(js)]` を付けた宣言は、nativeのプログラムに含まれないので、拒否しないのが正しい
- 関数でない宣言の `async`、呼び出しでない式の `await`、文法で書けない場所の `async` は、この診断のほかに、位置の付いた別の診断（構文エラーなど）で拒否してもよい

## 組み合わせ

1つの最適化レベルで229件である。

| 検査の名前 | 件数 | 確かめること |
|---|---|---|
| `call_`、`main_`、`modifier_`、`export_`、`scope_` | 31 | `async` の関数の呼び方、修飾子、名前空間、モジュール |
| `return_`、`result_` | 20 | 戻り値の型と仮引数。`return_` は `async` だけを、`result_` は `await` だけを書く |
| `callee_`、`builtin_` | 24 | `await` する相手（関数、メソッド、関数ポインタ、外部関数、組み込みの関数とメソッドなど） |
| `place_` | 44 | `await` を書く場所（初期化、実引数、条件、`match`、`defer`、文字列の補間、ラムダなど） |
| `level_` | 13 | 最適化が、呼び出しか参照を取り除けるかもしれない形 |
| `generic_`、`inner_` | 15 | ジェネリクスの関数の `async` と、ジェネリクスの本体の中の `await` |
| `uncalled_`、`kept_` | 14 | `main` から呼ばれない関数 |
| `dropped_` | 12 | `return` や `break` の後と、値を求めない式 |
| `value_`、`decl_`、`grammar_` | 42 | 呼び出しでない式の `await`、関数でない宣言の `async`、`async` を書けない場所 |
| `plain_`、`word_`、`removed_` | 14 | 拒否しないプログラム（普通のプログラム、つづりを含む名前と文字列、条件付きコンパイル） |

- `-O0`、`-O1`、`-O2`、`-O3` の全てで動かした。`level_` の4件だけは、`-O0` と、`-O1` 以上で結果が違う
- 検査が誤りを見つけられることは、15件の壊した出力（受理、終了コード `0` の診断、残った実行ファイル、構文エラー、リンクエラー、異常終了など）で確かめる

## 対象にしないもの

- JavaScriptなど、native以外への出力での `async` と `await` の動作
- 診断の続きの行（見つかった関数の名前）とヒントの文面
- `#[test]` を付けた `async` の関数（`cm compile` が含めるかどうかが、文書に無い）
- 取り込んだモジュールの、使わない `async` の関数のうち、次のもの（取り込んだことになるかどうかが、文書で決まらない）
  - 名前を選ぶ `import` で選ばなかった関数
  - `import ./lib::*;` で取り込んだ関数（チュートリアルは「全シンボル」を取り込むと書くが、実装は、使う名前だけを取り込む）
- nativeのランタイムにあるFutureとイベントループの関数（`async` と `await` の構文からは呼ばれない、別の仕組みである）

## 既知の失敗

どれも、プログラムを診断なしに受理する。

| issue | 件数 | 内容 |
|---|---|---|
| #1392 | 17 | `main` から呼ばれない関数の `async` と `await`、参照が消えて残らない `async` の関数（`level_pointer` で始まる4件は `-O1` 以上） |
| #1395 | 33 | 呼び出しでない式の `await` と、関数でない宣言と `constexpr` の関数の `async` |
| #1398 | 6 | ジェネリック関数の `async` |
| #1409 | 6 | ジェネリクスの本体の中の `await`（`inner_`） |
| #1410 | 17 | 確認の前に消えるもの（組み込みの関数とメソッドの `await`、`return` などの後、使わない既定の引数、値を求めない式、呼ばれないジェネリクスの関数） |
