# CM-SYN-01: 構文の別の書き方

[検証の項目の一覧](../lean-verification-items.md) の `CM-SYN-01` を、nativeバックエンドについて確かめる検査である。
枠組みは [nativeバックエンドの検証の実装](../lean-native.md) にある。

## 対象

文法（`docs/bnf/common/`）は、同じ意味の書き方を、いくつも許している。
ほかの項目の検査は、ふつうの書き方だけを使うので、残りの書き方を、ここで1つずつ動かす。

```cm
[int; 3] a = [5, 6, 7];     // int[3] a と同じ
*int p = &a[0];             // int* p と同じ
var total = 0;              // auto total と同じ
match a[1] {                // match (a[1]) と同じ
    6 => { println("six"); }
    _ => { println("other"); }
}
```

ソースは `lean/CmVerify/Items/Cm/Syn01.lean` と `Syn01/` にある。
1つの最適化レベルあたり436件で、全て実行の照合である。

| 名前の始まり | 件数 | 確かめること |
|---|---|---|
| `prefix_` | 37 | 前に `*` を書くポインタの型（`*int p`）を、型を書ける場所ごとに使う |
| `slice_`、`array_` | 80 | `[T]` と `[T; N]` の型を、要素の型20個と、型を書ける場所ごとに使う |
| `paren_`、`typeof_`、`plain_` | 24 | `( )` で囲んだ型、`typeof(式)` の型、型引数の `const`、`Box<int>[2] bs;` |
| `subject_`、`base_` | 105 | かっこで包まない `match` の対象24個と、比べるための、かっこで包んだ形 |
| `range_`、`attribute_switch_`、`attribute_match_` | 12 | 負の数の範囲のパターンと、`switch` と `match` の前の属性 |
| `var_` | 22 | `auto` の別名の `var`（ローカル変数、ループの変数、グローバル変数） |
| `modifier_` | 35 | 関数の前の `static`、`inline`、`constexpr`、`export` の組み合わせ |
| `attribute_declaration_`、`port_` | 24 | 宣言の前の属性と、ポートの宣言（`#[…]` と `@[…]`、引数の全ての形） |
| `namespace_`、`enum_`、`declarator_`、`literal_` | 11 | 基本の型の名前の名前空間、文字の値のenum、宣言と一緒に書く変数、小数のリテラル型 |
| `module_`、`export_`、`use_`、`extern_` | 14 | `import` の区切りの記号、`export` の一覧、中身の無い `use`、`extern struct` |
| `word_` | 44 | SystemVerilogだけの予約語11個を、ふつうの名前として使う |
| `operator_` | 13 | 演算子の戻り値の型の書き方 |
| `reject_` | 15 | 文法は読むが、文書が使えないと書いている書き方 |

## 期待値の根拠

| 文書 | 使った規則 |
|---|---|
| `docs/bnf/common/` の5つのファイル | どの書き方が、どの場所に書けるか |
| `docs/tutorials/ja/basics/variables.md` | `var` は `auto` の別名で、初期化式から型を推論する |
| `docs/architecture/pipeline/attributes.md` | `@[…]` は `#[…]` と同じ、`#[target(…)]` は宣言を選ぶ、`#[test]` の関数は取り除く、SystemVerilogの属性はnativeでは無視する |
| `docs/design/backend_support_matrix.md` | SystemVerilogだけの予約語は、ほかのバックエンドではふつうの識別子である |
| `docs/design/CANONICAL_SPEC.md` の3章 | 参照型（`T&`）は未実装である |
| `docs/tutorials/ja/advanced/const.md` | `constexpr` の変数は使えず、`constexpr` の関数はふつうの関数として動く |
| `docs/tutorials/ja/advanced/operators.md` | 単項の演算子は、構造体に実装できない |

- 書き方の違いで意味が変わると書いた文書は無いので、ふつうの書き方と同じ結果になるとした
- 使えない書き方の診断の文面は文書に無いので、エラーになることだけを見る

## 対象にしないもの

- 参照型を、値を作らずに書く形（`sizeof(int&)`、使わない構造体のフィールド）— 文書に、どうなるかの決まりが無い
- 型引数の `null`（`same<null>()`）— 文法の選択肢にはあるが、構文エラーになり、文書に意味が無い
- ほかのファイルを読む形（`CM-CALL-10`）
- 条件付きコンパイル（`#ifdef` など。文法の外で処理する）

## 既知の失敗

| issue | 件数 | 内容 |
|---|---|---|
| #556 | 9 | 演算子の結果の型が、宣言した戻り値の型でなく、左辺の型になる |
| #1497 | 8 | `auto` か `var` で宣言したグローバル変数の型が決まらず、値が黙って変わるか、コンパイルできない |
| #1496 | 6 | 2段以上の添字を対象にした値の `match` で、コンパイラが異常終了する |
| #1406 | 4 | かっこで包まない `match` の対象のメソッドの呼び出しを、フィールドの読み出しと解釈する |
| #386 | 1 | スライスの型引数へ直接渡した配列リテラルが、スライスへ変換されない |
| #741 | 1 | スライスの固定長配列の要素を、2段の添字で読めない |
| #766 | 1 | リテラル型の値を、元の型の変数へ入れられない |
| #1085 | 1 | スライスの `__alignof__` が、要素のアライメントになる |
| #1262 | 1 | ジェネリック関数に、ポインタの型引数を明示できない |
| #1463 | 1 | パターンに書いた `typeof(式)` の型が決まらない |
