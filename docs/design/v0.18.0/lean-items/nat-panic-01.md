# NAT-PANIC-01 異常終了の終了コードと出力先

[検証の項目の一覧](../lean-verification-items.md) の `NAT-PANIC-01` を、nativeバックエンドについて実装した内容を書く。
枠組みは [nativeバックエンドの検証の実装](../lean-native.md) にある。

## 対象

- 実行時エラーで止まるプログラムの、文面、文面の出力先、終了コードが、全てのバックエンドに共通の規則のとおりであること
- 止まる前の出力が残り、止まった後の文が実行されないこと
- 止まらない値では、値が正しく、余分な出力が無いこと

一覧にある「jit、wasmと一致する」は、次の形で確かめる。

- 共通の規則を、1つの定義 `lean/CmVerify/Spec/Stop.lean` に書く
- この項目では、nativeの動作だけを定義と照合する（jitとwasmは動かさない）

方法は、実行の照合だけである。
検査の作り方は `lean/CmVerify/Items/Nat/Panic01/` の各ファイルの先頭に、わざと壊した出力は `lean/mutants/native/NAT-PANIC-01.json` にある。

## 期待値の根拠

| 止まる原因 | 文面 | 出力先 | 根拠 |
|---|---|---|---|
| `panic(msg)`、`expect(msg)` | `panic: <msg>` | 標準エラー出力 | `docs/releases/v0.15.1.md`、`docs/tutorials/ja/types/enums.md` |
| `unwrap()`、`unwrap_err()` | `panic: ` で始まる（`Err` の値の `unwrap()` の全文は、[足した検査](call-memory-rules.md)で確かめる） | 標準エラー出力 | `docs/releases/v0.16.0.md`、`docs/tutorials/ja/types/enums.md` |
| `assert(cond, msg)` | `assertion failed: <msg>` | 標準出力 | `docs/tutorials/ja/compiler/sv/state-sim.md` |
| 整数の `/` と `%` の右辺の `0` | `integer division by zero` | 標準出力 | `docs/design/CANONICAL_SPEC.md` の10.10節 |
| ユニオンの変種の不一致 | `invalid union cast` で始まる | 標準出力 | `docs/architecture/codegen/enums-unions/union-types.md` |
| `--sanitize=undefined` の検出 | `panic: runtime error: ` で始まる | 標準エラー出力 | `docs/tutorials/ja/compiler/common/sanitizer.md` |
| `--sanitize=bounds` の検出（スライス） | `error: index out of bounds: …` | 標準出力 | `docs/architecture/slices/bounds-checking.md` |

### 仕様に明記が無く、定義で決めた点

- 終了コードは、原因によらず `1` である
  - 文書に値があるのは、`panic`、`assert`、整数の除算、ユニオン、`--sanitize=bounds` である
- 文面の出力先は、今のnativeと同じにした（jsとwasmは、`panic` の文面も標準出力へ書く。#372）
- 止まる前の出力は、改行していないものも残り、標準出力と標準エラー出力を同じ出力先にしたときは、文面より前に現れる
- `map`、`filter`、`reduce`、`forEach` は、先頭の要素から順にコールバックを呼ぶ（`CM-BUILTIN-02` と同じ）

## 組み合わせ

1つの最適化レベルで798件である。
原因は11個で、`0` を渡すと止まり、ほかの値では止まらない式で表す。

| 検査の名前 | 件数 | 変えるもの |
|---|---|---|
| `kind_<原因>`、`code_<原因>` | 21 | 1回だけ止まるプログラム。`code_` は、終了コードの値を確かめる |
| `at_<場所>_<原因>` | 411 | 39個の場所（関数、メソッド、演算子、ラムダ、`map` などのコールバック、ループ、`&&`、三項演算子、`match`、リテラル、`defer`、デストラクタ、`static` 変数など）と、原因の組 |
| `global_`、`unused_`、`merged_`、`operator_direct` | 34 | グローバル変数の初期化子、使わない変数に入れる値、2つの出力を同じ出力先にした場合、演算子の本体に直接書いた `unwrap()` |
| `message_` | 18 | `panic` と `expect` の9個の文面（空、`%`、波括弧、改行、非ASCII、6000文字など） |
| `import_core_`、`value_` | 11 | `std::core::panic` の7通りの取り込み方と、関数の値にした `panic` |
| `null_` | 68 | `--sanitize=undefined`。15個の型の読み書きと、38個のポインタの使い方 |
| `zero_`、`checked_` | 53 | 同上。10個の整数の型の除算と剰余と、ほかの原因の止まり方が変わらないこと |
| `bounds_`、`both_` | 8 | `--sanitize=bounds` と、`--sanitize=bounds,undefined` |
| `pass_`、`guard_`、`end_` | 24 | 止まらないプログラムと、`exit` と `main` の戻り値 |
| `random_`、`random_checked_` | 150 | 擬似乱数で作る、分岐、ループ、関数の呼び出しの組み合わせ。約半分が途中で止まる |

## 対象にしないもの

- 規則を定めた文書が無いもの
  - 止まるときに、実行を待っている `defer` とデストラクタが動くかどうか
  - `126` 以上の値を返す `main` と `exit`
  - `--sanitize=undefined` での、nullポインタの計算だけをする式（`&p->x`、`p + 1`）
  - Cの `puts` などで書いて、まだ出力されていない内容が、`panic` で残るかどうか
- 他の項目で扱うもの
  - `assert` の条件の式と文面、`assert_eq`、`std::debug` の取り込み方（`CM-BUILTIN-06`）
  - 型ごとの除算（`CM-OP-02` など）、ユニオンの変種ごとの取り出し（`CM-CONV-11`）、`--sanitize=bounds` の書き方ごとの検出（`CM-MEM-04`）
  - 利用者が定義した `panic`（`CM-CALL-08`）
- 別のissueがあるもの
  - `&&` の右辺、三項演算子、`while` の条件などに直接書いた `f(k).unwrap()`（未初期化の値を読む。#601）。これらの場所では、関数で包んで確かめる
  - グローバル変数の初期化子とデフォルト引数に直接書いた `f(k).unwrap()`（同じく、未初期化の値を読む。#1316）
  - ラムダの中の関数の呼び出し（コンパイルできない。#387）

## 既知の失敗

| issue | 件数 | 内容 |
|---|---|---|
| #372 | 10 | `panic` の系統と `--sanitize=undefined` の検出の終了コードが、`1` でない（シグナルで止まる。macOSのarm64では `133`） |
| #1314 | 4 | `--sanitize=undefined` が、`p[i] = v` や `n->next->value = v` の形のnullを見つけない |
| #960 | 3 | `std::core::panic` に別名を付けるか、関数の値にすると、リンクできない |
| #960 | 48 | Linuxだけ。`std::core::panic` を取り込むと、呼ばないプログラムも、リンクできない |
| #1032 | 3 | 使わない変数に入れる除算、剰余、ユニオンの取り出しが、`-O3` では止まらない |
| #1300 | 2 | 関数の値にした `panic` が、文面を標準出力へ書く |
| #1316 | 1 | 演算子の本体に直接書いた `f(k).unwrap()` が、コンパイルできない |
