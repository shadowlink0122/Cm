# 型の決まり方の規則の追加の検査

[検証の項目の一覧](../lean-verification-items.md) のうち、7つの項目に、nativeバックエンドについて足した検査をまとめて書く。
枠組みは [nativeバックエンドの検証の実装](../lean-native.md) にある。

## 対象

コンパイラの構成の文書（`docs/architecture/`）が、式や変数の型の決まり方を定めているのに、元の項目が確かめていなかった規則を扱う。
検査のソースは `lean/CmVerify/Items/Cm/` にあり、件数は1つの最適化レベルのものである。

| 項目 | 確かめる規則 | ソース | 件数 |
|---|---|---|---|
| `CM-CONV-06` | 型を書かない場所の整数リテラルは、値と書き方で `int`、`long`、`ulong` に決まる。初期化子の無い `auto` は、コンパイルエラーになる | `Conv06Infer.lean` | 370 |
| `CM-CONV-06` | `for-in` のループ変数に型を書くと、要素の値がその型へ変換される。合わない型は、コンパイルエラーになる | `Conv06Loop.lean` | 250 |
| `CM-CONV-06` | 数値、`bool`、`char` の値を、`as` で `string` と `cstring` へ変換すると、コンパイルエラーになる | `Conv06Text.lean` | 59 |
| `CM-OP-11` | 枝の型が違う三項演算子の型は、整数なら幅の広い方（同じ幅なら符号なし）、`float` と `double` なら `double` になる | `Op11Mixed.lean` | 242 |
| `CM-OP-12` | `+` の片方が `string` なら、もう片方の数値、`bool`、`char` を文字列にしてつなぐ | `Op12Mixed.lean` | 276 |
| `CM-FLOW-04` | `match` のガードが `bool` でなければ、コンパイルエラーになる | `Flow04Guard.lean` | 61 |
| `CM-FLOW-05` | ブロックのアームを持つ `match` は `void` なので、値として使うとコンパイルエラーになる | `Flow05Void.lean` | 69 |
| `CM-CONV-11` | `is` で確かめた後でも、ユニオンの変数の型は絞り込まれない | `Conv11Narrow.lean` | 83 |
| `CM-CALL-05` | 本体がブロックのラムダの戻り値の型は、最初の `return` の値の型になる | `Call05Return.lean` | 96 |

検査の名前と形は、それぞれのソースの先頭にある。
わざと壊した出力は `lean/mutants/native/` の、既知の失敗は `lean/known-failures/native/` の、`<項目>.<名前>.json` にある（名前は、上の表の順に `infer`、`loop`、`text`、`mixed`、`concat`、`guard`、`void`、`narrow`、`return`）。

## 期待値の根拠

| 文書 | 使った規則 |
|---|---|
| `docs/architecture/types/inference.md` | リテラル、`auto`、三項演算子、`match`、`for-in`、ラムダの型の決まり方、`+` の連結 |
| `docs/architecture/types/casts.md` | 数値から `string` と `cstring` への `as` は、型エラーになる |
| `docs/architecture/types/union-types.md` | `is` による自動的な型の絞り込みは行わない |
| `docs/architecture/lowering/enums-and-match.md` | ガードの型の誤りは、診断 `match-guard-type-error` になる |
| `docs/architecture/lowering/method-chains.md` | 3つ以上の連結は、文字列でない値を文字列にしてから、まとめてつなぐ |
| `docs/design/CANONICAL_SPEC.md` | 10.3節（数値の暗黙の変換の値）、10.15節（アームの選び方）、10.16節（値enumと `int` の互換） |

### 仕様に明記が無く、定義で決めた点

- 連結で文字列にした値の表記は、補間（`"{v}"`）と同じとした
- `string` の変数への、文字列でない値の `+=` は、連結と同じ値になるか、コンパイルエラーになればよいとした
- `void` の式を書ける場所（別の `match` のアーム、ラムダの本体など）に、ブロックのアームの `match` を書いた形は、選ばれたアームの文が実行されるか、コンパイルエラーになればよいとした

## 対象にしないもの

- 規則が読み取れないもの
  - 整数と浮動小数の枝を混ぜた三項演算子と、数値の型の違うアームを持つ値の形の `match`（文書とissueで、型の決め方が違う。#724）
  - 先頭の要素と型の違う要素を持つ、`auto` の配列リテラル
  - `-2147483648` の型（リテラルの範囲として読むか、`long` の値の符号の反転として読むかが決まっていない）
- 他の項目で扱うもの
  - ジェネリクスの型引数の推論（`CM-GEN-01`）、型を書いた場所の数値の変換（`CM-CONV-06` の元の検査）

## 既知の失敗

| issue | 件数 | 内容 |
|---|---|---|
| #1507 | 10 | ブロックのアームを持つ `match` を式の位置に書くと、選ばれたアームの文が消え、`println` は `0` を出力する（`CM-FLOW-05`） |
| #465 | 8 | 構造体リテラルのフィールドの値の型が、検査されない（`CM-CONV-11`、`CM-FLOW-05`） |
| #460 | 8 | `Option` のペイロードの値の型が、検査されない（`CM-CONV-11`、`CM-FLOW-05`） |
| #1129 | 8 | `ufloat` と `udouble` の値を文字列とつなぐと、コンパイルできない（`CM-OP-12`。全ての形で起きるので、代表の4つの形だけを検査にした） |
| #1074 | 1 | ユニオンの変数への `+=` が受理される（`CM-CONV-11`） |
| #1253 | 1 | 型の名前を書いた構造体リテラルを、別の構造体の値として受理する（`CM-CALL-05`） |
