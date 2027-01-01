# 最適化の追加の検査

[検証の項目の一覧](../lean-verification-items.md) の `CM-OP-07`、`CM-OP-08`、`CM-FLOW-01`、`CM-FLOW-02` に、nativeバックエンドについて足した検査をまとめて書く。
枠組みは [nativeバックエンドの検証の実装](../lean-native.md) に、ループの展開の検査は [ループの最適化の追加の検査](loop-rules.md) にある。

## 対象

最適化は、同じ計算を1回にまとめ、変わらない計算をループの外へ移し、分岐の後の値を定数に置き換える。
「同じ」と「変わらない」の判断を誤ると、診断なしに、値が変わる。

| 項目 | 確かめる規則 | ソース | 件数 |
|---|---|---|---|
| `CM-OP-07` | よく似た2つの整数の式は、それぞれの型の幅で計算した値になり、変数を変えた後の同じ式は、計算し直した値になる | `Op07Same.lean` | 620 |
| `CM-OP-08` | 値の近い2つの定数との小数の式は、それぞれの定数で計算した値になる | `Op08Near.lean` | 155 |
| `CM-FLOW-02` | ループの本体の先頭の代入は、毎回動く | `Flow02Head.lean` | 152 |
| `CM-FLOW-01` | 分岐で入れ分けた値は、合流した後も、通った道の値である | `Flow01Merge.lean` | 176 |

```cm
int n = seconds();                        // 3000000
const long SCALE = 1000;
int low = n * 1000;
long full = n * SCALE;
println("{low} {full}");                  // -1294967296 3000000000

for (int k = 0; ; k++) {
    string state = "waiting";
    if (k == 1) { state = "started"; }
    println("{k} {state}");               // 0 waiting、1 started、2 waiting
    if (k == 2) { break; }
}
```

わざと壊した出力は `lean/mutants/native/` の、既知の失敗は `lean/known-failures/native/` の、`CM-OP-07.same.json`、`CM-OP-08.near.json`、`CM-FLOW-02.head.json`、`CM-FLOW-01.merge.json` にある。

## 期待値の根拠

| 文書 | 使った規則 |
|---|---|
| `docs/architecture/pipeline/mir-optimization-passes.md` の `GVN` | 同じ式かどうかを決めるキーには、演算子、定数の値、場所の全てを含める |
| 同じ文書の `LoopInvariantCodeMotion` | 外へ移すのは、ループの中で値が変わらない計算だけである |
| 同じ文書の `SparseConditionalConstantPropagation` | 合流した後の値は、通りうる道の値を合わせて決める |
| `docs/design/CANONICAL_SPEC.md` の10.1節と10.2節 | 整数の演算の幅と結果の型は、広い方の型である |
| `docs/tutorials/ja/basics/variables.md` | `float` と `double` は、IEEE 754 の単精度と倍精度である（`0.0` と `-0.0` は、別の値である） |

- 整数の値は `lean/CmVerify/Spec/Mixed.lean` の、小数の値は `lean/CmVerify/Spec/Float.lean` の定義で求め、小数はビット列で比べる
- 条件を省いた `for` の条件は、いつも真であるとした（[CM-FLOW-02](cm-flow-02.md) と同じ）

## 組み合わせ

1つの最適化レベルの件数である。

| 検査の名前 | 件数 | 変えるもの |
|---|---|---|
| `same_<演算>_<3つの型>` | 416 | 変数の型と、2つの定数の型の組（結果の幅が変わる全ての組）、7つの演算、2つの式の順序 |
| `same_literal_` | 48 | `int` より狭い型の変数と、同じ型の定数か、`int` のリテラル |
| `same_from_`、`same_const_` | 84 | 変数の作り方（22種類）と、定数の書き方（10種類） |
| `same_with_`、`same_in_` | 21 | 2つの式の間に書く文と、式を書く場所 |
| `same_again_`、`same_around_`、`same_spot_` | 51 | 変数、フィールド、要素、ポインタの先などの変え方 |
| `near_double_`、`near_float_` | 140 | 有効数字6桁まで同じ定数の組と、そうでない組、四則と6つの比較、定数の左右 |
| `near_form_` | 15 | 定数の書き方と、式を書く場所 |
| `head_<値>_<ループ>` | 124 | 代入する値の27の形と、ループの12の書き方 |
| `head_body_` | 28 | 値の変え方、読む順序、入れ子のループ |
| `merge_` | 176 | 入れ分ける値の16の組と、分岐、ループ、`switch`、`match` など18の形 |

## 対象にしないもの

- 型の変換の式を、同じ式と見なす誤り（`CM-CONV-02` と `CM-CONV-10` の検査で確かめる。#1005、#1031）
- ループの外へ移すと、途中で止まる計算（[ループの最適化の追加の検査](loop-rules.md) の `motion_zero_`）
- NaNの定数（NaNを表すリテラルが無い）

## 既知の失敗

どれも、`-O0` では正しく動き、`-O1` から `-O3` までで失敗する。

| issue | 件数 | 内容 |
|---|---|---|
| #1553 | 507 | 同じ変数と、値が同じで幅の違う整数の定数か、有効数字6桁まで同じ小数の定数との式が続くと、後の式が、先の式の値になる |
| #1554 | 69 | 条件を省いた `for` の本体の先頭の代入が、1回目にだけ動く |
| #1556 | 34 | `0.0` と `-0.0` だけが合流すると、通らなかった道の値になることがある |
