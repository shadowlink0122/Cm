# CM-FLOW-02 ループと、`break`、`continue`、途中の `return`

[検証の項目の一覧](../lean-verification-items.md) の `CM-FLOW-02` を、nativeバックエンドについて実装した内容を書く。
枠組みは [nativeバックエンドの検証の実装](../lean-native.md) にある。

## 対象

- `while`、C風の `for`、`for-in` が、決まった回数だけ、決まった順に、本体を実行すること
  - 条件と更新の式の評価の時機と回数も確かめ、`for-in` の対象の式は、開始時の1回だけとする
- `break` と `continue` がいちばん内側のループに働き、`return` が何段のループの中でも関数を終えること
- 終わらないループ（`while (true)` など）と、回数の多いループが、最適化しても同じ動きをすること

方法は、実行の照合だけである。
検査の作り方は `lean/CmVerify/Items/Cm/Flow02.lean` と `lean/CmVerify/Items/Cm/Flow02/Text.lean` の先頭に、わざと壊した出力は `lean/mutants/native/CM-FLOW-02.json` にある。

## 期待値の根拠

期待値は `lean/CmVerify/Spec/Flow.lean` の評価器で求める（文字列、構造体、いろいろな整数の型を使う検査は、期待する行を直接書く）。

| 文書 | 使った規則 |
|---|---|
| `docs/tutorials/ja/basics/control-flow.md` の「while文」、「for文」、「break/continue」、「breakでネストを抜ける」 | 例と注釈の出力、初期化で宣言した変数の範囲、`break` は内側のループを抜けること |
| `docs/tutorials/ja/basics/control-flow.md` の「範囲ベースfor（for-in）」 | 対象の式は開始時に1回だけ評価する、文字列はバイト単位で反復する |
| `docs/tutorials/ja/basics/control-flow.md` の「独自イテレータ（iter()プロトコル）」 | `iter()` を持つ構造体の反復 |
| `docs/tutorials/ja/stdlib/core-utils.md` の「std::iter — 範囲とイテレータ」 | `range` と `range_to` |
| `docs/architecture/codegen/control-flow/loops.md` | `break` は出口へ、`continue` は更新（`while` では条件）へ進む |
| `docs/architecture/codegen/control-flow/for-in.md` | 長さは反復ごとに読み直す、束縛する変数は要素のコピーである、`has_next()` と `next()` への展開 |

`docs/design/CANONICAL_SPEC.md` には、ループの実行の規則を定めた節が無い。

### 仕様に明記が無く、定義で決めた点

- `for` の条件を省くと、条件はいつも真であるとした
  - チュートリアルにあるのは初期化を省いた例だけだが、見出しが「C風のforループ」なので、Cと同じに決めた
- `for` の更新の式を省くと、何もせずに次の条件を調べるとした（理由は同じ）
- `continue` は、`break` と同じく、いちばん内側のループに働くとした
  - チュートリアルの注釈は `break` についてだけ書いている（ラベルの付いた `break` と `continue` は無い。#366）
- 回数の多いループに、回数の上限は無いとした

## 組み合わせ

1つの最適化レベルで391件である（`LEVEL=full` では、`random_` が300件になる）。

| 検査の名前 | 件数 | 変えるもの |
|---|---|---|
| `example_` | 17 | チュートリアルの例 |
| `<ループ>_<本体>` | 168 | ループの14の書き方と、本体の12の形の、全ての組み合わせ |
| `<外側>_<内側>_<抜け方>` | 54 | 2段のループの9通りの組み合わせと、6つの抜け方 |
| `count_` | 9 | 条件、更新、対象の式、独自イテレータのメソッドの、評価の回数 |
| `elem_`、`place_` | 40 | `for-in` の要素の型と、対象を置く場所 |
| `counter_` | 24 | 数える変数の整数の型 |
| `change_`、`follow_` | 5 | 本体で、反復に使う値やスライスの長さを変えるループ |
| `long_` | 8 | 65536回から100万回のループ |
| `event_`、`extern_` | 6 | `exit` を呼ぶまで終わらないループ |
| `random_` | 60 | 疑似乱数で作った関数 |

## 対象にしないもの

- 規則を定めた文書が無いもの
  - `for-in` の途中で、対象の変数を代入し直す形と、まだ反復していない要素を書き換える形
    - 「開始時に1回だけ評価」が変数の代入し直しにも当たるかは、文書から決められない（今のnativeでは、変えた後の値が次の反復から見える）
  - `switch` の `case` の中の `break`（`switch` とループのどちらを抜けるか）
- 他の項目で扱うもの
  - `for-in` の変数の型が、要素の型と違うときの変換（`CM-CONV-06` から後の変換の項目）
  - デストラクタを持つ構造体の `for-in`（#180）と、ループの中で宣言した変数の解放（`CM-LIFE` の項目）
  - ループの本体の `defer`（`CM-FLOW-08`）と、整数のあふれる計算（`CM-OP-01` など）
- 別の不具合を避けて外したもの
  - 刻みが `0` の `Range`（#178）と、終わりが `int` の最大値に近い `Range`（#594）
  - ラムダの本体に書いた `break` と `continue`（#152）
  - 長い関数と、段の多い連鎖（コンパイルの時間が長い。#663、#668）

## 既知の失敗

| issue | 件数 | 内容 |
|---|---|---|
| #495 | 3 | 本体に分岐が無い、終わらないループ（`extern_`）が、`Infinite loop risk detected` でコンパイルできない（`-O3` だけで失敗する） |
