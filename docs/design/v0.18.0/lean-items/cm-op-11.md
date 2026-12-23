# CM-OP-11 `&&`、`||`、三項演算子の値

[検証の項目の一覧](../lean-verification-items.md) の `CM-OP-11` を、nativeバックエンドについて実装した内容を書く。
枠組みは [nativeバックエンドの検証の実装](../lean-native.md) にある。

## 対象

- 演算子は、`&&`、`||`、三項演算子（`条件 ? 値 : 値`）である（`docs/design/cm_grammar.md` の `logical_and_expr`、`logical_or_expr`、`conditional_expr`）
- 確かめるのは、式としての値である
  - `&&` と `||` の値（真理値表、3つ以上をつないだ式、優先順位、括弧、`!` や `==` との組み合わせ）
  - 三項演算子が選ぶ値（条件が真なら2番目の値、偽なら3番目の値）と、入れ子の結び付き方
- `&&` と `||` の被演算子と、三項演算子の条件は、`bool` の値である
  - 変数、仮引数、リテラル、`const`
  - 比較の式（整数8種と `char`）
  - グローバル変数、構造体のフィールド、配列の要素、ポインタの指す先
  - 副作用の無い関数とメソッドの呼び出し
- 三項演算子が選ぶ値の型は、次のとおりである
  - `bool`
  - 整数8種（`tiny`、`utiny`、`short`、`ushort`、`int`、`uint`、`long`、`ulong`）と `char`
  - 浮動小数4種（`float`、`double`、`ufloat`、`udouble`）
  - 文字列
  - 構造体6種、配列2種、ポインタ2種、enum2種
- 値の経路は、実行時の値（仮引数、配列とループ）と、定数（リテラル、`const`、グローバル変数の初期化子、リテラルで初期化したローカル変数）の両方を通す
- 式の値を使う場所は、次のとおりである
  - `return`、変数の初期化、代入、実引数
  - `if` と `while` と `for` の条件
  - `switch` と `match` の判別式、配列の添字
  - 構造体のフィールドと配列の要素の初期化と代入
  - 文字列の補間、ラムダの本体
- 方法は、証明と実行の照合である
  - 証明の対象は、`bool`、整数8種、`char` の関数145個である
  - 浮動小数、文字列、構造体、配列、ポインタ、グローバル変数、ループを含むIRは、証明の仕組みが読めないので、実行の照合だけで確かめる
- 右側の被演算子と、選ばれなかった枝が評価されるかどうか（副作用の有無）は、`CM-FLOW-06` が扱う
  - この項目の被演算子と枝には、副作用のある式を書かない

## 期待値の根拠

期待値は `lean/CmVerify/Spec/Logic.lean` の定義で求める。

| 定義 | 内容 |
|---|---|
| `land` | `a && b` の値（両方が真のときだけ真） |
| `lor` | `a \|\| b` の値（少なくとも一方が真のときに真） |
| `cond` | `c ? x : y` の値（`c` が真なら `x`、偽なら `y`） |

- 被演算子と条件に書く整数の比較には、`lean/CmVerify/Spec/Int.lean` の `cmp` を使う
- `!` と、`bool` どうしの `==` と `!=` は、真偽の否定と一致として求める（`CM-OP-06` と `CM-OP-05` が扱う演算を、道具として使う）
- 式の意味は、括弧を全て補った形の木（`lean/CmVerify/Items/Cm/Op11/Types.lean` の `Term`）で書き、木の値を上の定義で求める

根拠にした文書は次のとおりである。

- `docs/design/cm_grammar.md` の「演算子の優先順位（低→高）」
  - `conditional_expr ::= logical_or_expr | logical_or_expr '?' expression ':' conditional_expr`
  - `logical_or_expr ::= logical_and_expr | logical_or_expr '||' logical_and_expr`
  - `logical_and_expr ::= inclusive_or_expr | logical_and_expr '&&' inclusive_or_expr`
  - `equality_expr` と `relational_expr` は、`logical_and_expr` より強く結び付く段にある
- `docs/tutorials/ja/basics/operators.md` の「論理演算子」
  - 「AND (&&)」: `bool a = true; bool b = false;` のとき、`a && b` は `false` である
  - 「AND (&&)」: `int x = 5;` のとき、`x > 0 && x < 10` は成り立つ（「xは1から9の間」）
  - 「OR (||)」: 同じ `a` と `b` で、`a || b` は `true` である
  - 「OR (||)」: `int x = 150;` のとき、`x < 0 || x > 100` は成り立つ（「範囲外」）
- `docs/tutorials/ja/basics/operators.md` の「演算子の優先順位」
  - 優先度の高い方から、6番が比較、7番が等価、11番が「`&&` - 論理AND」、12番が「`||` - 論理OR」、13番が「`? :` - 三項演算子」、14番が代入である
  - `5 > 3 && 10 < 20` は `true` である
  - `5 > 3 || false && true` は `true` である（`&&` が先）
- `docs/tutorials/ja/basics/operators.md` の「三項演算子」
  - 「条件式 `?` 真の値 `:` 偽の値」
  - `int max = (a > b) ? a : b;`
  - `string status = (age >= 20) ? "Adult" : "Minor";`
  - `int sign = (x > 0) ? 1 : (x < 0) ? -1 : 0;`（ネスト可能）
- `docs/tutorials/ja/basics/control-flow.md` の「三項演算子」
  - 同じ形の3つの例を、ローカルの `const` で書いている
  - 両方の枝に無名の構造体リテラルを書ける（宣言、代入、引数などの期待する型から、型の名前が補われる）
- `docs/tutorials/ja/advanced/const.md` の「定数式」
  - 定数式に `&&`、`||`、`!`、`? :` を書ける
  - `const int A = 10; const int B = 20;` のとき、`const int MAX = A > B ? A : B;` は `20` である
  - `const` を配列の大きさに使える
- `docs/tutorials/ja/basics/string-interpolation.md`: `bool ok = true;` のとき、`println("{ok ? 1 : 0}");` は `1` を出力する
- `docs/tutorials/ja/types/enums.md`: `bool has = false;` のとき、`Opt t = has ? Opt::Some(9) : Opt::None;` の後の `unwrap_or(t, 0)` は `0` である
- `docs/tutorials/ja/basics/pointers.md` の「高階関数」: `a > b ? a : b` を返す関数と `a < b ? a : b` を返す関数に `10` と `5` を渡すと、`10` と `5` になる
- `docs/tutorials/ja/basics/variables.md` の「グローバル変数の初期化」: 条件が定数の三項演算子は、定数だけで決まる初期化子になる

`docs/design/CANONICAL_SPEC.md` には、`&&`、`||`、三項演算子の値と型を直接定める節が無い。
これらの演算子に触れているのは、次の3箇所だけである。

- 10.16節: ペイロードの無いバリアントを、三項演算子の枝に直接書ける
- 10.19節: 定数だけで決まるグローバル変数の初期化子に論理演算を書け、「値は実行時に計算した場合と同じになる」
- 10.19節: 条件が定数の三項演算子は、定数だけで決まる初期化子になる（選ぶ値が配列、構造体、ポインタの場合を含む）

### 規則

1. `a && b` は、`a` と `b` の両方が真のときだけ真になる
2. `a || b` は、`a` と `b` の少なくとも一方が真のときに真になる
3. `c ? x : y` は、`c` が真なら `x` の値、偽なら `y` の値になる
4. 優先順位は、高い方から、比較、等価、`&&`、`||`、三項演算子の順である
5. `&&` と `||` は、左から順に結び付く
6. 三項演算子の条件には `||` までの式を、真の枝には全ての式を、偽の枝には三項演算子までの式を、括弧なしで書ける（`c1 ? x : c2 ? y : z` は `c1 ? x : (c2 ? y : z)` である）
7. 定数だけの式の値は、同じ式を実行時に計算した値と同じになる

### 仕様に明記が無く、定義で決めた点

次の点は、定義を人が確認するときに見てほしい点である。

- 真理値表の行
  - チュートリアルに値が書かれているのは、`true && false` と `true || false` と、比較の式を被演算子にした幾つかの例だけである
  - 残りの行は、「論理AND」「論理OR」という名前から、通常の論理積と論理和とした
  - 実装を説明する `docs/architecture/codegen/operators/comparison-logical.md` の「短絡評価 `&&` `||`」は、`&&` を「左辺が真なら右辺を評価し、偽なら `false` を格納する」形、`||` を真偽が逆の形と説明していて、どの行もこの定義と同じ値になる
- 三項演算子が選んだ値
  - 枝の値そのものとした（`cond` は、選んだ値を変えずに返す）
  - 2つの枝の型が同じ場合だけを扱う（型が違う場合は「対象にしないもの」に書く）
- 被演算子と条件の型
  - `bool` の値だけを扱う（`bool` でない被演算子と条件は「対象にしないもの」に書く）
- `bool` の値の表し方
  - 証明では、`bool` の仮引数を、LLVM IRの `i8` の `0` か `1` として渡す
  - `bool` の変数に `0` と `1` 以外のビット列が入っている場合（ポインタの変換で作った値など）は扱わない
- 浮動小数のNaNを選ぶ場合
  - 選ばれた値がNaNであることだけを確かめ、符号とペイロードは規定しない（`CM-OP-08` と同じ扱いにした）
  - 選んだ値は枝の値そのものなので、ビット列まで同じになる、と読むこともできる
  - 2つの読み方で結果が分かれるのは、枝の値がNaNの場合だけである
  - 今のnativeは、試したNaN（仮数部の最上位のビットだけが立ったものと、シグナルを出す種類のもの）を、どちらの最適化レベルでも同じビット列のまま返す（期待値にはしていない）
- 定数だけの式
  - 10.19節が「値は実行時に計算した場合と同じになる」と定めているのは、グローバル変数の初期化子である
  - グローバルの `const`、ローカルの `const`、リテラルだけの式も、同じ値になるものとした（チュートリアルの「定数式」の `MAX` の例と合う）
- 式の値を使う場所
  - 式の値は、使う場所によらず同じものとした（`if` の条件に書いた `a && b` は、変数に入れた `a && b` と同じ真偽で分岐する）

### 定義の確認

`lean/CmVerify/Spec/Logic/Test.lean` が、ビルドのときに定義を確かめる。

- チュートリアルに書かれた例（「論理演算子」「演算子の優先順位」「三項演算子」「定数式」の例）
- 真理値表の全ての行
- 優先順位と結び付き方の、読み方で値が分かれる例
  - `true || false && false` は、`&&` を先に結び付けると `true`、`||` を先に結び付けると `false` になる
  - `true ? true : false ? false : false` は、偽の枝を右へ結び付けると `true`、左へ結び付けると `false` になる
- 三項演算子が、選んだ枝の値をそのまま返すこと（整数、`bool`、ビット列、リスト）
- 全ての真偽の組についての、次の関係
  - `a && b` と `b && a`、`a || b` と `b || a` が同じである
  - `a && b` が `!(!a || !b)` と同じである
  - `c ? x : y` が `(c && x) || (!c && y)` と同じである

ソースに書く式と、その意味の対応は、`lean/CmVerify/Items/Cm/Op11/Shapes.lean` が、ビルドのときに確かめる。

- 式を1つだけ返す形は、ソースの式（`src`）と、括弧を全て補った意味（`meaning`）を、文法の規則から別々に書く
- 意味から、文法の規則で要る括弧だけを付けて作った式が、ソースの式と同じであることを確かめる
  - 要らない括弧を書いた形は、`sign`、`max`、`pick_paren` の3つだけである（括弧を除けば同じ式になる）
- 意味に現れる変数と仮引数が合うこと、型の種類（`bool` か、選ぶ値の型か）が合うことを確かめる

## 値の受け渡し

式を1つだけ持つ関数を作り、引数で値を渡す。

```cm
bool and_bool(bool a, bool b) { return a && b; }
int select_int(bool c, int a, int b) { return c ? a : b; }
bool and_range_uint(uint x, uint lo, uint hi) { return x > lo && x < hi; }
bool and_call_int(int x, int y) { return is_pos(x) && is_pos(y); }
int use_index_int(bool c, int a, int b) { int[2] xs = [a, b]; return xs[c ? 0 : 1]; }
double select_double_core(bool c, double a, double b) { return c ? a : b; }
ulong select_double(bool c, ulong a, ulong b) { return bits_of_double(select_double_core(c, double_of_bits(a), double_of_bits(b))); }
string select_string(bool c, string a, string b) { return c ? a : b; }
```

- `bool` は、`true` か `false` として出力する
- 整数は、その型の値として渡し、結果を10進で出力する（`char` は、`as int` で数にして出力する）
- 浮動小数は、ビット列で受け渡す（浮動小数の演算はしない）
  - 入力は、整数の引数に入れたビット列を、ポインタの変換で浮動小数として読む
  - 三項演算子を持つ関数（`_core`）は、浮動小数の型の値を受け取って返す
  - 結果は、同じ方法でビット列に戻し、10進の整数として出力する
- 文字列、構造体、配列、ポインタ、enumは、選んだ値の中身（フィールド、要素、指す先、バリアント）を出力して見分ける
- 実行時の値の検査は、値の配列をループで回して、仮引数の値の全ての組を渡す

```cm
bool[2] cs = [true, false];
int[5] vs = [-2147483648, -1, 0, 1, 2147483647];
for (int i0 = 0; i0 < 2; i0++) {
    for (int i1 = 0; i1 < 5; i1++) {
        for (int i2 = 0; i2 < 5; i2++) {
            println("{select_int(cs[i0], vs[i1], vs[i2])}");
        }
    }
}
```

この方法は、ポインタの変換と、整数と `bool` と文字列の出力が正しいことを前提にしている。

## 組み合わせ

検査は、次の5種類である。

| 種類 | 内容 | 方法 |
|---|---|---|
| 仮引数の値で計算する関数 | 関数の形を型に当てはめ、値の配列をループで回す | 証明、実行 |
| 定数だけの式 | 関数の形の仮引数を定数に置き換え、コンパイル時に値が決まる場所に書く | 実行 |
| 数でない値を選ぶ三項演算子 | 文字列、構造体、配列、ポインタ、enumを選ぶ | 実行 |
| チュートリアルの例 | チュートリアルに書かれたとおりの式 | 実行 |
| 疑似乱数で作る式 | 演算子を疑似乱数で組み合わせた式 | 実行 |

### 証明

- 証明の対象は、関数の形を `bool`、整数8種、`char` に当てはめた関数である
- `bool` の仮引数は真と偽の両方で、整数の仮引数は型の幅のビット列の全ての値で量化する
- 定理は、関数が実行時エラーで止まらないことと、戻り値が、`Spec.Logic` の定義で書いた式の値と一致することを述べる
- 証明が通らないときは、反例の値で関数を実行し、実行でも値が違うことを確かめる
- 次の形は、IRを読む部分（`lean/CmVerify/Target/Llvm/Translate.lean`）が扱えないIRになるので、証明の対象にしない（実行の照合で確かめる）

| 形 | 理由 |
|---|---|
| `or8` | `-O3` のIRに `freeze` 命令が現れる |
| `max`、`min`、`clamp` | `-O3` のIRが `llvm.smax` と `llvm.smin` の呼び出しになる |
| 名前を付けた `const` を読む形（`and_const_left` など6つ） | `-O0` のIRが、グローバルの定数からの `load` になる |
| 被演算子、条件、枝を、変数でない場所から読む形 | グローバル変数、構造体、配列、ポインタを通した読み書きになる |
| 式の値を使う場所の形のうち、構造体、配列、ポインタ、グローバル変数、ループを使うもの | 同上（`while` と `for` は、ループになる） |
| メソッドの呼び出しの形 | 構造体を通した読み書きになる |
| 真の枝が `*`、`&`、`self` で始まる形と、その括弧つきの形 | ポインタと構造体を通した読み書きになる |
| 浮動小数の型に当てはめた関数 | 浮動小数の命令になる |

- 条件がリテラルの `select_true` と `select_false` は、`bool` と `int` だけを証明の対象にする（他の型は、実行の照合で確かめる）
- 疑似乱数で作る式は、種で式が変わるので、実行の照合だけで確かめる

### 関数の形

関数の形は150個で、`lean/CmVerify/Items/Cm/Op11/Shapes.lean` にある。
関数の名前は、形の名前に型を付けたものである（`and_bool`、`select_int`、`and_range_uint`）。
表の「方法」は、証明の対象になるかどうかを示す。

`bool` の被演算子だけの `&&` と `||`（31個）は、次のとおりである。

| 名前 | `return` に書く式 | 当てはめる型 | 方法 |
|---|---|---|---|
| `and` | `a && b` | `bool` | 証明、実行 |
| `or` | `a \|\| b` | `bool` | 証明、実行 |
| `and3` | `a && b && c` | `bool` | 証明、実行 |
| `or3` | `a \|\| b \|\| c` | `bool` | 証明、実行 |
| `and4` | `a && b && c && d` | `bool` | 証明、実行 |
| `or4` | `a \|\| b \|\| c \|\| d` | `bool` | 証明、実行 |
| `and8` | `a && b && c && d && e && f && g && h` | `bool` | 証明、実行 |
| `or8` | `a \|\| b \|\| c \|\| d \|\| e \|\| f \|\| g \|\| h` | `bool` | 実行 |
| `or_and` | `a \|\| b && c` | `bool` | 証明、実行 |
| `and_or` | `a && b \|\| c` | `bool` | 証明、実行 |
| `and_or_and` | `a && b \|\| c && d` | `bool` | 証明、実行 |
| `or_and_or` | `a \|\| b && c \|\| d` | `bool` | 証明、実行 |
| `paren_or_and` | `(a \|\| b) && c` | `bool` | 証明、実行 |
| `and_paren_or` | `a && (b \|\| c)` | `bool` | 証明、実行 |
| `paren_or_and_paren_or` | `(a \|\| b) && (c \|\| d)` | `bool` | 証明、実行 |
| `and_paren_and` | `a && (b && c)` | `bool` | 証明、実行 |
| `or_paren_or` | `a \|\| (b \|\| c)` | `bool` | 証明、実行 |
| `not_and` | `!a && b` | `bool` | 証明、実行 |
| `not_or` | `!a \|\| b` | `bool` | 証明、実行 |
| `and_not` | `a && !b` | `bool` | 証明、実行 |
| `or_not` | `a \|\| !b` | `bool` | 証明、実行 |
| `not_paren_and` | `!(a && b)` | `bool` | 証明、実行 |
| `not_paren_or` | `!(a \|\| b)` | `bool` | 証明、実行 |
| `eq_and` | `a == b && c` | `bool` | 証明、実行 |
| `and_eq` | `a && b == c` | `bool` | 証明、実行 |
| `ne_or` | `a != b \|\| c` | `bool` | 証明、実行 |
| `or_ne` | `a \|\| b != c` | `bool` | 証明、実行 |
| `and_self` | `a && a` | `bool` | 証明、実行 |
| `or_self` | `a \|\| a` | `bool` | 証明、実行 |
| `and_not_self` | `a && !a` | `bool` | 証明、実行 |
| `or_not_self` | `a \|\| !a` | `bool` | 証明、実行 |

`bool` の値だけの三項演算子と、`&&` や `||` を組み合わせた形（12個）は、次のとおりである。

| 名前 | `return` に書く式 | 当てはめる型 | 方法 |
|---|---|---|---|
| `paren_cond` | `(a ? b : c) ? d : e` | `bool` | 証明、実行 |
| `cond_or` | `a ? b : c \|\| d` | `bool` | 証明、実行 |
| `cond_and` | `a ? b : c && d` | `bool` | 証明、実行 |
| `cond_then_or` | `a ? b \|\| c : d` | `bool` | 証明、実行 |
| `cond_then_and` | `a ? b && c : d` | `bool` | 証明、実行 |
| `cond_then_not` | `c ? !a : b` | `bool` | 証明、実行 |
| `paren_cond_and` | `(a ? b : c) && d` | `bool` | 証明、実行 |
| `or_paren_cond` | `a \|\| (b ? c : d)` | `bool` | 証明、実行 |
| `to_bool` | `c ? true : false` | `bool` | 証明、実行 |
| `to_not` | `c ? false : true` | `bool` | 証明、実行 |
| `cond_else_false` | `a ? b : false` | `bool` | 証明、実行 |
| `cond_then_true` | `a ? true : b` | `bool` | 証明、実行 |

値を選ぶ三項演算子（8個）は、次のとおりである。
「全ての型」は、`bool`、整数8種、`char`、浮動小数4種である。

| 名前 | `return` に書く式 | 当てはめる型 | 方法 |
|---|---|---|---|
| `select` | `c ? a : b` | 全ての型 | 証明、実行 |
| `nest_else` | `c ? x : d ? y : z` | 全ての型 | 証明、実行 |
| `nest_then` | `c ? d ? x : y : z` | `bool`、`int` | 証明、実行 |
| `nest_both` | `c ? d ? x : y : e ? z : w` | `bool`、`int` | 証明、実行 |
| `chain3` | `c ? x : d ? y : e ? z : w` | `bool`、`int` | 証明、実行 |
| `select_and` | `p && q ? a : b` | `bool`、`int` | 証明、実行 |
| `select_or` | `p \|\| q ? a : b` | `bool`、`int` | 証明、実行 |
| `select_not` | `!c ? a : b` | `bool`、`int` | 証明、実行 |

比較の式を被演算子と条件にした形（12個）は、次のとおりである。

| 名前 | `return` に書く式 | 当てはめる型 | 方法 |
|---|---|---|---|
| `and_range` | `x > lo && x < hi` | 整数8種と `char` | 証明、実行 |
| `or_range` | `x < lo \|\| x > hi` | 整数8種と `char` | 証明、実行 |
| `pick_gt` | `x > y ? a : b` | 整数8種と `char` | 証明、実行 |
| `between` | `x >= lo && x <= hi` | `int` | 証明、実行 |
| `eq_or` | `x == a \|\| x == b` | `int` | 証明、実行 |
| `ne_and` | `x != a && x != b` | `int` | 証明、実行 |
| `select_range` | `x > lo && x < hi ? a : b` | `int` | 証明、実行 |
| `sign` | `(x > 0) ? 1 : (x < 0) ? -1 : 0` | `int` | 証明、実行 |
| `sign_plain` | `x > 0 ? 1 : x < 0 ? -1 : 0` | `int` | 証明、実行 |
| `max` | `(a > b) ? a : b` | `int` | 実行 |
| `min` | `a < b ? a : b` | `int` | 実行 |
| `clamp` | `x < lo ? lo : x > hi ? hi : x` | `int` | 実行 |

被演算子、条件、枝の一部が定数の形（21個）は、次のとおりである。
`K_T` と `K_F` は、`const bool K_T = true;` と `const bool K_F = false;` である。

| 名前 | `return` に書く式 | 当てはめる型 | 方法 |
|---|---|---|---|
| `and_true_left` | `true && x` | `bool` | 証明、実行 |
| `and_true_right` | `x && true` | `bool` | 証明、実行 |
| `and_false_left` | `false && x` | `bool` | 証明、実行 |
| `and_false_right` | `x && false` | `bool` | 証明、実行 |
| `or_true_left` | `true \|\| x` | `bool` | 証明、実行 |
| `or_true_right` | `x \|\| true` | `bool` | 証明、実行 |
| `or_false_left` | `false \|\| x` | `bool` | 証明、実行 |
| `or_false_right` | `x \|\| false` | `bool` | 証明、実行 |
| `and_const_left` | `K_T && x` | `bool` | 実行 |
| `and_const_right` | `x && K_F` | `bool` | 実行 |
| `or_const_left` | `K_F \|\| x` | `bool` | 実行 |
| `or_const_right` | `x \|\| K_T` | `bool` | 実行 |
| `select_true` | `true ? a : b` | 全ての型 | 証明（`bool`、`int`）、実行 |
| `select_false` | `false ? a : b` | 全ての型 | 証明（`bool`、`int`）、実行 |
| `select_const_true` | `K_T ? a : b` | `int` | 実行 |
| `select_const_false` | `K_F ? a : b` | `int` | 実行 |
| `select_cmp_true` | `1 < 2 ? a : b` | `int` | 証明、実行 |
| `select_cmp_false` | `2 < 1 ? a : b` | `int` | 証明、実行 |
| `pick_lit` | `c ? 7 : 8` | `int` | 証明、実行 |
| `pick_neg_lit` | `c ? -1 : a` | `int` | 証明、実行 |
| `pick_paren` | `c ? (a) : (b)` | `int` | 証明、実行 |

被演算子、条件、枝を、変数でない場所から読む形（16個）は、次のとおりである。

| 名前 | 関数の本体 | 当てはめる型 | 方法 |
|---|---|---|---|
| `and_global` | `g_and_p = a; g_and_q = b; return g_and_p && g_and_q;` | `bool` | 実行 |
| `or_global` | `g_or_p = a; g_or_q = b; return g_or_p \|\| g_or_q;` | `bool` | 実行 |
| `and_field` | `Flags f = Flags { p: a, pad: 7, q: b }; return f.p && f.q;` | `bool` | 実行 |
| `or_field` | `Flags f = Flags { p: a, pad: 7, q: b }; return f.p \|\| f.q;` | `bool` | 実行 |
| `and_elem` | `bool[3] xs = [a, true, b]; return xs[0] && xs[2];` | `bool` | 実行 |
| `or_elem` | `bool[3] xs = [a, false, b]; return xs[0] \|\| xs[2];` | `bool` | 実行 |
| `and_ptr` | `bool u = a; bool v = b; bool* p = &u; bool* q = &v; return *p && *q;` | `bool` | 実行 |
| `or_ptr` | `bool u = a; bool v = b; bool* p = &u; bool* q = &v; return *p \|\| *q;` | `bool` | 実行 |
| `cond_global` | `g_cond = c; return g_cond ? a : b;` | `int` | 実行 |
| `cond_field` | `Flags f = Flags { p: c, pad: 7, q: !c }; return f.p ? a : b;` | `int` | 実行 |
| `cond_elem` | `bool[2] xs = [!c, c]; return xs[1] ? a : b;` | `int` | 実行 |
| `cond_ptr` | `bool k = c; bool* p = &k; return *p ? a : b;` | `int` | 実行 |
| `branch_global` | `g_branch_a = a; g_branch_b = b; return c ? g_branch_a : g_branch_b;` | `int` | 実行 |
| `branch_field` | `Pair s = Pair { x: a, y: b }; return c ? s.x : s.y;` | `int` | 実行 |
| `branch_elem` | `int[2] xs = [a, b]; return c ? xs[0] : xs[1];` | `int` | 実行 |
| `branch_ptr` | `int u = a; int v = b; int* p = &u; int* q = &v; return c ? (*p) : (*q);` | `int` | 実行 |

式の値を、いろいろな場所で使う形（33個）は、次のとおりである。

| 名前 | 関数の本体 | 当てはめる型 | 方法 |
|---|---|---|---|
| `use_init_and` | `bool r = a && b; return r;` | `bool` | 証明、実行 |
| `use_assign_or` | `bool r = false; r = a \|\| b; return r;` | `bool` | 証明、実行 |
| `use_arg_and` | `return id_bool(a && b);` | `bool` | 証明、実行 |
| `use_if_and` | `if (a && b) { return true; } return false;` | `bool` | 証明、実行 |
| `use_if_or` | `if (a \|\| b) { return true; } return false;` | `bool` | 証明、実行 |
| `use_if_not_and` | `if (!(a && b)) { return true; } return false;` | `bool` | 証明、実行 |
| `use_while_and` | `bool hit = false; while (a && b && !hit) { hit = true; } return hit;` | `bool` | 実行 |
| `use_for_or` | `bool hit = false; for (int i = 0; (a \|\| b) && i < 1; i++) { hit = true; } return hit;` | `bool` | 実行 |
| `use_field_and` | `Flag s = Flag { v: a && b }; return s.v;` | `bool` | 実行 |
| `use_elem_or` | `bool[2] xs = [a \|\| b, false]; return xs[0];` | `bool` | 実行 |
| `use_global_and` | `g_use_and = a && b; return g_use_and;` | `bool` | 実行 |
| `use_eq_and` | `return (a && b) == c;` | `bool` | 証明、実行 |
| `use_if_cond` | `if (c ? p : q) { return true; } return false;` | `bool` | 証明、実行 |
| `use_init` | `int r = c ? a : b; return r;` | `int` | 証明、実行 |
| `use_assign` | `int r = 0; r = c ? a : b; return r;` | `int` | 証明、実行 |
| `use_xor_assign` | `int r = 0; r ^= c ? a : b; return r;` | `int` | 証明、実行 |
| `use_const` | `const int m = c ? a : b; return m;` | `int` | 証明、実行 |
| `use_arg` | `return id_int(c ? a : b);` | `int` | 証明、実行 |
| `use_operand` | `return (c ? a : b) ^ 0;` | `int` | 証明、実行 |
| `use_index` | `int[2] xs = [a, b]; return xs[c ? 0 : 1];` | `int` | 実行 |
| `use_field_init` | `Pair s = Pair { x: c ? a : b, y: 0 }; return s.x;` | `int` | 実行 |
| `use_elem_init` | `int[2] xs = [c ? a : b, 0]; return xs[0];` | `int` | 実行 |
| `use_global_store` | `g_use = c ? a : b; return g_use;` | `int` | 実行 |
| `use_ptr_store` | `int r = 0; int* p = &r; *p = c ? a : b; return r;` | `int` | 実行 |
| `use_field_store` | `Pair s = Pair { x: 0, y: 0 }; s.y = c ? a : b; return s.y;` | `int` | 実行 |
| `use_elem_store` | `int[2] xs = [0, 0]; xs[1] = c ? a : b; return xs[1];` | `int` | 実行 |
| `use_member` | `Pair s = Pair { x: a, y: 0 }; Pair t = Pair { x: b, y: 0 }; return (c ? s : t).x;` | `int` | 実行 |
| `use_index_of` | `int[2] xs = [a, 0]; int[2] ys = [b, 0]; return (c ? xs : ys)[0];` | `int` | 実行 |
| `use_deref_of` | `int u = a; int v = b; int* p = &u; int* q = &v; return *(c ? p : q);` | `int` | 実行 |
| `use_switch` | `switch (c ? 1 : 2) { case (1) { return a; } case (2) { return b; } else { return -1; } } return -2;` | `int` | 証明、実行 |
| `use_match_stmt` | `int r = 0; match (c ? 1 : 2) { 1 => { r = a; } 2 => { r = b; } _ => { r = -1; } } return r;` | `int` | 証明、実行 |
| `use_match_expr` | `return match (c ? 1 : 2) { 1 => a, 2 => b, _ => -1, };` | `int` | 実行 |
| `use_lambda` | `int*(bool, int, int) pick = (bool k, int u, int v) => k ? u : v; return pick(c, a, b);` | `int` | 証明、実行 |

被演算子、条件、枝が、関数かメソッドの呼び出しである形（8個）は、次のとおりである。
`is_pos` は `v > 0` を返し、`id_int` は引数をそのまま返す。
`Gate` は `bool open` と `int level` を持つ構造体で、`is_open()` と `get()` はフィールドの値を返す。

| 名前 | 関数の本体 | 当てはめる型 | 方法 |
|---|---|---|---|
| `and_call` | `return is_pos(x) && is_pos(y);` | `int` | 証明、実行 |
| `or_call` | `return is_pos(x) \|\| is_pos(y);` | `int` | 証明、実行 |
| `cond_call` | `return is_pos(x) ? a : b;` | `int` | 証明、実行 |
| `branch_call` | `return c ? id_int(a) : id_int(b);` | `int` | 証明、実行 |
| `and_method` | `Gate g = Gate { open: a, level: 1 }; Gate h = Gate { open: b, level: 2 }; return g.is_open() && h.is_open();` | `bool` | 実行 |
| `or_method` | `Gate g = Gate { open: a, level: 1 }; Gate h = Gate { open: b, level: 2 }; return g.is_open() \|\| h.is_open();` | `bool` | 実行 |
| `cond_method` | `Gate g = Gate { open: c, level: 0 }; return g.is_open() ? a : b;` | `int` | 実行 |
| `branch_method` | `Gate g = Gate { open: true, level: a }; Gate h = Gate { open: false, level: b }; return c ? g.get() : h.get();` | `int` | 実行 |

真の枝が、識別子でもリテラルでもない字句で始まる形（9個）は、次のとおりである。
`conditional_expr` の真の枝は `expression` なので、括弧が無くても書ける。

| 名前 | 関数の本体 | 当てはめる型 | 方法 |
|---|---|---|---|
| `then_deref` | `int u = a; int* p = &u; return c ? *p : b;` | `int` | 実行 |
| `then_paren_deref` | `int u = a; int* p = &u; return c ? (*p) : b;` | `int` | 実行 |
| `else_deref` | `int u = a; int* p = &u; return c ? b : *p;` | `int` | 実行 |
| `then_addr` | `int u = a; int v = b; int* r = c ? &u : &v; return *r;` | `int` | 実行 |
| `then_paren_addr` | `int u = a; int v = b; int* r = c ? (&u) : (&v); return *r;` | `int` | 実行 |
| `else_addr` | `int u = a; int v = b; int* p = &u; int* r = c ? p : &v; return *r;` | `int` | 実行 |
| `then_self` | `BoxThen k = BoxThen { v: a }; return k.pick(c, b);` | `int` | 実行 |
| `then_paren_self` | `BoxParen k = BoxParen { v: a }; return k.pick(c, b);` | `int` | 実行 |
| `else_self` | `BoxElse k = BoxElse { v: a }; return k.pick(c, b);` | `int` | 実行 |

`then_self`、`then_paren_self`、`else_self` の三項演算子は、呼び出すメソッド `pick` の中にある。

```cm
struct BoxThen { int v; }
impl BoxThen { int pick(bool c, int b) { return c ? self.v : b; } }
struct BoxParen { int v; }
impl BoxParen { int pick(bool c, int b) { return c ? (self.v) : b; } }
struct BoxElse { int v; }
impl BoxElse { int pick(bool c, int b) { return c ? b : self.v; } }
```

### 定数だけの式

関数の形の仮引数を定数に置き換えた式を、コンパイル時に値が決まる場所に書く。
期待値は、仮引数の値で計算する関数と同じ意味から求める。
被演算子の書き方と、式を書く場所の組を「経路」と呼び、検査の名前の先頭に経路の名前を付ける（`lit_or_and_bool`）。

| 経路 | 被演算子の書き方 | 式を書く場所 | 生成する文の例 |
|---|---|---|---|
| `lit` | リテラル | 出力する文の中 | `println("{true \|\| true && false}");` |
| `named` | 名前を付けたグローバルの `const` | グローバルの `const` の初期化子 | `const bool named_and_bool_1 = K_T && K_F;` |
| `global` | リテラル | グローバル変数の初期化子 | `int global_select_int_0 = true ? -7 : 0;` |
| `gnamed` | 名前を付けたグローバルの `const` | グローバル変数の初期化子 | `bool gnamed_and_bool_1 = K_T && K_F;` |
| `local` | リテラルで初期化したローカル変数 | 出力する文の中 | `bool a0 = true; bool b0 = true; println("{a0 && b0}");` |
| `lconst` | リテラルで初期化したローカルの `const` | ローカルの `const` の初期化子 | `const bool r0 = a0 && b0;` |
| `litconst` | リテラル | グローバルの `const` の初期化子 | `const bool litconst_and_bool_1 = true && false;` |
| `litinit` | リテラル | ローカル変数の初期化子 | `bool r1 = true && false;` |
| `ninit` | 名前を付けたグローバルの `const` | ローカル変数の初期化子 | `ulong r1 = K_ulong_0 > K_ulong_1 ? K_ulong_0 : K_ulong_1;` |
| `size` | 名前を付けたグローバルの `const` | 配列の大きさに使う `const` の初期化子 | `const int size_and_bool_n0 = size_and_bool_0 ? 3 : 5;` |

- `bool` だけの式（51個）は、`bool` の被演算子だけの形31個、`bool` の値だけの三項演算子の形12個、値を選ぶ形8個を `bool` に当てはめたものである
  - `lit`、`named`、`global`、`local`、`ninit` の5つの経路で、51個の全てを確かめる
  - `gnamed`、`lconst`、`litconst`、`litinit`、`size` の5つの経路では、10個（`and`、`or`、`or_and`、`and_or`、`not_and`、`or_not`、`eq_and`、`select`、`nest_else`、`cond_or`）を確かめる
- 型のある式（56個）は、次の3つである
  - `select` を、`bool` と `int` を除く12の型に当てはめたもの（12個）
  - `and_range`、`or_range`、`pick_gt` を、`int` を除く整数7種と `char` に当てはめたもの（24個）
  - 値を選ぶ形8個と、比較の式を被演算子と条件にした形12個を、`int` に当てはめたもの（20個）
- 型のある式は、`named`、`gnamed`、`local`、`lconst`、`ninit` の5つの経路で、56個の全てを確かめる
- `int` に当てはめた20個は、リテラルを式に直接書く4つの経路（`lit`、`global`、`litconst`、`litinit`）でも確かめる
- `size` の経路は、`bool` の定数の式の値で三項演算子が `3` か `5` を選び、その定数を大きさにした配列の `size()` を出力する

定数に入れる値は、次のとおりである。

- `bool` の仮引数は、真と偽
- 比較の被演算子になる仮引数は、小さい順の3つの値
  - リテラルを式に直接書く経路では、`-7`、`0`、`9`
  - 他の経路では、符号付きの型は最小値、`0`、最大値で、符号なしの型と `char` は `0`、最上位のビットだけが立った値、最大値
- 枝にだけ現れる仮引数は、仮引数ごとに違う1つの値（どの枝が選ばれたかが、値で分かる）
- 浮動小数の枝は、`1.5` と `2.5`（どの型でも正確に表せ、結果はビット列に戻して出力する）

値の組は、次のように絞る。

- `bool` だけの式は、32組までなら全ての組を使う
  - それより多い式（`and8`、`or8`、`nest_both`、`chain3`）は、全てが真の組、全てが偽の組、1つだけが偽の組、1つだけが真の組にする
  - 被演算子の多い定数の式は、`-O3` のコンパイルに時間がかかるためである（仮引数の値で計算する検査は、全ての組を通る）
- 型のある式は、16組までなら全ての組を使い、それより多ければ、式の中の全ての部分式の値の並びが同じになる組を1つにする

### 数でない値を選ぶ三項演算子

次の13の型の値を、三項演算子で選ぶ（`lean/CmVerify/Items/Cm/Op11/Objects.lean`）。

| 名前 | 型 | 見分け方 |
|---|---|---|
| `string` | `string` | 文字列を出力する（空の文字列を含む） |
| `point` | `struct Point { int x; int y; }` | 2つのフィールドを出力する |
| `wide` | `struct Wide { tiny head; long v; tiny tail; }` | 間に詰め物が入る構造体の、3つのフィールドを出力する |
| `big` | `struct Big { long a; long b; long c; long d; long e; }` | レジスタに載らない大きさの構造体の、5つのフィールドを出力する |
| `named` | `struct Named { string name; int id; }` | 文字列のフィールドを持つ構造体の、2つのフィールドを出力する |
| `outer` | `struct Outer { Point p; bool flag; }` | 構造体のフィールドを持つ構造体の、中のフィールドまで出力する |
| `holder` | `struct Holder { int[3] xs; int n; }` | 配列のフィールドを持つ構造体の、要素とフィールドを出力する |
| `array` | `int[3]` | 3つの要素を出力する |
| `longs` | `long[2]` | 2つの要素を出力する |
| `ptr` | `int*` | 指す先の値を出力する |
| `point_ptr` | `Point*` | 指す先の構造体のフィールドを出力する |
| `color` | `enum Color { Red, Green, Blue }` | `as int` で数にして出力する |
| `opt` | `enum Opt { None, Some(int) }` | `match` で中の値を取り出して出力する（`Opt::None` は `-1`） |

型ごとに、次の6つの書き方を確かめる。

| 組み合わせ | 書き方 |
|---|---|
| `select_<名前>` | 仮引数を選んで返す関数（`T select(bool c, T a, T b) { return c ? a : b; }`）を、実行時の条件で呼ぶ |
| `nest_else_<名前>` | 入れ子の三項演算子（`c ? x : d ? y : z`）で、仮引数を選んで返す関数 |
| `local_<名前>` | ローカル変数を選ぶ（入れ子を含む） |
| `branch_<名前>` | 枝に、値を作る式（リテラル、アドレスを取る式）を直接書く |
| `fixed_<名前>` | 条件が定数（`true`、`false`、`K_T`、`K_F`） |
| `global_<名前>` | グローバル変数の初期化子に、条件が定数の三項演算子を書く |

- 枝に書くアドレスを取る式は、括弧で囲む（括弧の無い形は、関数の形の `then_addr` で確かめる）
- ポインタの型の `global_<名前>` は、グローバル変数のアドレスを枝に書く

型によらない検査は、次の6つである。

| 組み合わせ | 確かめること |
|---|---|
| `anon_point` | 両方の枝に無名の構造体リテラルを書いた三項演算子を、宣言、代入、実引数に書く |
| `snapshot` | `&&`、`||`、三項演算子の値を変数に入れた後で、被演算子と枝の変数を書き換えても、入れた値は変わらない |
| `concat_string` | 枝の中で文字列を連結する（`c ? a + "-big" : b + "-small"`） |
| `call_string` | 枝の中で、文字列を返す関数を呼ぶ（`c ? greet(a) : greet(b)`） |
| `nest_concat_string` | 入れ子の三項演算子の、3つの枝の中で文字列を連結する |
| `local_concat_string` | ローカル変数の初期化子の三項演算子の、枝の中で文字列を連結する |

文字列の連結（`CM-OP-12`）は、枝の中で値を作るための道具として使う。

### チュートリアルの例

チュートリアルに載っている例を、書かれたとおりの式で確かめる（`lean/CmVerify/Items/Cm/Op11/Examples.lean`）。
注釈に値が書いてある例は、その値を期待値にし、値が書いていない例は、同じ式を `Spec.Logic` の定義で計算した値を期待値にする。

| 組み合わせ | 文書 | 期待する出力 |
|---|---|---|
| `tutorial_and` | `operators.md` の「AND (&&)」 | `false` と、`x = 5` のときの「xは1から9の間」 |
| `tutorial_or` | `operators.md` の「OR (\|\|)」 | `true` と、`x = 150` のときの「範囲外」 |
| `tutorial_precedence` | `operators.md` の「演算子の優先順位」 | `true true` |
| `tutorial_ternary` | `operators.md` の「三項演算子」 | `20 Adult 1` |
| `tutorial_const_ternary` | `control-flow.md` の「三項演算子」 | `20 Adult 1` |
| `tutorial_anon_struct` | `control-flow.md` の、無名の構造体リテラルの例 | `1 2`（条件が偽なら `3 4`） |
| `tutorial_const_max` | `const.md` の「定数式」 | `20` と、`MAX` を大きさにした配列の `size()` の `20` |
| `tutorial_interpolation` | `string-interpolation.md` | `1`（条件が偽なら `0`） |
| `tutorial_enum_branch` | `enums.md` | `0`（条件が真なら `9`） |
| `tutorial_higher_order` | `pointers.md` の「高階関数」 | `10 5` |
| `tutorial_leap_year` | `operators.md` の練習問題「閏年判定」の解答例 | 10個の年の判定（`2025` は閏年でなく、`2024` と `2000` は閏年で、`1900` は閏年でない） |

- `tutorial_higher_order` の関数の名前は、他の例のローカル変数 `max` と重ならないように、`max_of` と `min_of` に変えた
- `tutorial_leap_year` の式は `(year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)` である

### 疑似乱数で作る式

`&&`、`||`、`!`、`bool` どうしの `==` と `!=`、三項演算子を、疑似乱数で組み合わせた式を作る（`lean/CmVerify/Items/Cm/Op11/Random.lean`）。

- 式の木（意味）を先に作り、ソースの式は、木から文法の規則で要る括弧だけを付けて作る
- 木の値は `Spec.Logic` の定義で求めるので、優先順位や結び付き方の解釈がコンパイラと食い違えば、値が変わる
- `bool` の式（`random<番号>_bool`）は、`bool` の変数4つの全ての組（16組）で確かめる
- 整数を選ぶ式（`random_pick<番号>_int`）は、条件に整数の比較も混ぜ、`bool` の変数4つの全ての組と、整数の変数3つの値（`-7` と `9`）の全ての組（128組）で確かめる
- 式の数は、`LEVEL=quick` が24個（`bool` の式が16個、整数を選ぶ式が8個）、`LEVEL=full` が144個（96個と48個）である
- 式の数は種によらず、種が変わると式が変わる

種が `1` のときの式の例は、次のとおりである。

```cm
(b || c ? c || a : c ? a : c) ? c && a && (d || c) : c && c && (a && c)
!((c || a || b == d) && d)
(a != b && !a) != (a && b && c != b)
```

### 値

仮引数の値で計算する関数に渡す値は、次のとおりである。

- `bool` の仮引数は、真と偽の両方
- 整数の仮引数
  - 値の仮引数が3つまでの関数では、符号付きの型は最小値、`-1`、`0`、`1`、最大値
  - 同じく、符号なしの型と `char` は `0`、`1`、最上位のビットをまたぐ2つの値、最大値
  - 値の仮引数が4つ以上の関数では、3つに絞る（符号付きの型は最小値、`-1`、最大値）
  - `LEVEL=full` では、種から作る疑似乱数の値を足す（値の仮引数が2つまでなら7個、3つなら3個、4つ以上なら2個）
- 浮動小数の仮引数（ビット列）
  - 正と負のゼロ、`1.5`、`-2.5`、正と負の無限大、有限の最大の値、正の最小の値（非正規化数）、NaN
  - `ufloat` と `udouble` には、符号のビットが立った値を入れない（`-2.5` の代わりに `2.5` を使う）
  - 値の仮引数が3つ以上の関数では、4つに絞る
  - `LEVEL=full` では、種から作る疑似乱数のビット列を足す
- 関数は、仮引数の値の全ての組で呼ぶ

### 件数

`LEVEL=quick` では、1つの最適化レベルで1161件である。

- 証明は145件
  - `bool` の関数が68件
  - `int` の関数が37件
  - 他の整数7種と `char` の関数が5件ずつで、40件（`select`、`nest_else`、`and_range`、`or_range`、`pick_gt`）
- 実行の照合は1016件
  - 仮引数の値で計算する関数が232件
    - `bool` の被演算子だけの形と、`bool` の値だけの三項演算子の形が43件
    - 値を選ぶ形が40件（浮動小数の8件を含む）
    - 比較の式を被演算子と条件にした形が36件
    - 一部が定数の形が47件
    - 変数でない場所から読む形が16件
    - 式の値を使う場所の形が33件
    - 関数かメソッドの呼び出しの形が8件
    - 真の枝の字句の形が9件
  - 定数だけの式が665件
    - `lit` が71件、`named` が107件、`global` が71件、`gnamed` が66件、`local` が107件
    - `lconst` が66件、`litconst` が30件、`litinit` が30件、`ninit` が107件、`size` が10件
  - 数でない値を選ぶ三項演算子が84件（13の型 × 6つの書き方と、型によらない6件）
  - チュートリアルの例が11件
  - 疑似乱数で作る式が24件

- 検査は、20個のまとまりに分け、まとまりごとに1つのプログラムにして実行する
  - 既知の失敗として登録した検査は、同じまとまりの他の検査と分けたプログラムにする
- `LEVEL=quick` では、期待する結果が、1つの最適化レベルで23535行あり、そのうち384行が、値を規定しない結果である
- `LEVEL=full` では、疑似乱数で作る式が144件になり、実行の照合は1136件になる

## 規定しない動作

次の結果は、出力の形（その型のNaNのビット列であること）だけを確かめる。

- 浮動小数の値を選ぶ三項演算子が、NaNの枝を選んだときの、符号とペイロード

## 対象にしないもの

- `bool` でない被演算子（`int && int` など）
  - 受理するかどうかを定めた文書が無い
  - `docs/design/CANONICAL_SPEC.md` の10.3節は、`int` と `bool` の間の変換を「`as`必須（従来どおり型エラー）」としているが、対象は代入的な文脈（初期化、代入、複合代入、`return`）である
  - 今のnativeは、`Logical operators require bool operands` のエラーで拒否する（`int`、`long`、`double`、`char` どうしと、`bool` と整数の組で確かめた。期待値にはしていない）
- `bool` でない条件を書いた三項演算子（`n ? a : b`）
  - 受理するかどうかと、受理する場合の真偽の決め方を定めた文書が無い
  - 今のnativeは、条件が `int` の式を受理し、値が `1` のときだけ真の枝を選ぶ（`2`、`-1`、`256` では偽の枝を選ぶ。#1015）
  - 条件が `uint`、`long`、`tiny`、`short`、`ulong`、`char`、`double` の式は、`Ternary condition must be bool or int` のエラーで拒否する
  - 同じ `int` の値を `if`、`while`、`!`、`&&` に書くと型エラーになり、10.12節は `x as bool` を `x != 0` と定めているので、今の動作はどちらの扱いとも合わない
  - 型エラーにするか、`0` 以外を真にするかが決まれば、検査を足せる
- 2つの枝の型が違う三項演算子（`int` と `long`、`int` と `double` など）
  - 結果の型と値を定めた節が、`docs/design/CANONICAL_SPEC.md`、文法、チュートリアルに無い（10.2節が定めているのは、二項演算だけである）
  - 実装を説明する `docs/architecture/types/inference.md` の「分岐合流の型決定」は、整数どうしは幅の広い方（同じ幅なら符号なし）、`float` と `double` は `double`、他は真の枝の型になると説明している
  - 今のnativeは、整数どうしの組と、`float` と `double` の組では、この説明のとおりの型へ変換した値になる（`int` と `long`、`int` と `uint`、`tiny` と `short`、`tiny` と `ulong` で確かめた。期待値にはしていない）
  - `int` と `double` の組は、変換されずに誤った値になる（#724。検証の項目の一覧では、`CM-CONV-06` の既知の問題である）
  - `CANONICAL_SPEC.md` へ規則を足せば、枝の値を結果の型へ変換した値を期待値にして、検査を足せる
- 右側の被演算子と、選ばれなかった枝の副作用（`CM-FLOW-06`）
- 浮動小数の比較と、文字列の比較を被演算子や条件にした式（比較の値は `CM-OP-08` と `CM-OP-12` が扱う）
- 浮動小数のリテラルを枝に直接書く式（リテラルの型と暗黙の変換は `CM-CONV-06` が扱う。浮動小数の定数の枝は、型を書いた `const` とローカル変数で確かめる）
- `int` に収まらない整数のリテラルを、式に直接書く経路（リテラルの型は、この項目で決めない。型の境界の値は、型を書いた `const` とローカル変数で確かめる）
- 関数ポインタを選ぶ三項演算子（`CM-CALL-04` が扱う）
  - 今のnativeは、`c ? inc : dec` のように関数の名前を選ぶと、条件によらず偽の枝の関数を呼ぶ（#402）
- キャプチャ付きのクロージャを枝に書いた三項演算子（`docs/tutorials/ja/advanced/lambda.md` がコンパイルエラーと定めている。`CM-CALL-05` が扱う）
- 真の枝が `move`、`sizeof`、前置の `++` で始まる三項演算子（#415 が挙げている残りの形。`move` と `++` は、枝が副作用を持つ）
- 式形式の `match` の判別式や、`Option` と `Result` のメソッドのレシーバに、enumを選ぶ三項演算子を書く形（`CM-FLOW-05` が扱う。#725）
- インターフェースの値、`null` を含むユニオン、スライスを選ぶ三項演算子（#225、#527）
- ジェネリック関数の中の、型パラメータの値を選ぶ三項演算子
- `isize` と `usize`（整数の意味論の定義 `lean/CmVerify/Spec/Int.lean` の型の一覧に無い）
- 浮動小数を文字列にした結果（`CM-BUILTIN-04`、`CM-BUILTIN-05`、`NAT-RT-FMT-02` で扱う）

## わざと壊した出力

`lean/mutants/native/CM-OP-11.json` に、8件を登録した。
IRを壊す変異は証明で、生成したソースを壊す変異は実行の照合で検出する。

| 名前 | 対象 | 壊し方 | 検出する理由 |
|---|---|---|---|
| `and-true-when-left-false` | IR | `and_bool` の `i8 0` を `i8 1` にする | 左の被演算子が偽のときに、`&&` が真になる |
| `unsigned-range-compared-as-signed` | IR | `and_range_uint` の `icmp ugt i32` を `icmp sgt i32` にする | 被演算子の符号なしの比較が、符号付きの比較になる |
| `ternary-condition-inverted` | IR | `pick_gt_long` の `icmp sgt i64` を `icmp sle i64` にする | 条件の真偽が逆になり、選ぶ枝が入れ替わる |
| `or-binds-before-and` | ソース | `or_and_bool` の `a \|\| b && c` を `(a \|\| b) && c` にする | `\|\|` が `&&` より先に結び付く |
| `nested-ternary-binds-left` | ソース | `nest_else_bool` の `c ? x : d ? y : z` を `(c ? x : d) ? y : z` にする | 入れ子の三項演算子が、左へ結び付く |
| `float-branches-swapped` | ソース | `select_double` の `c ? a : b` を `c ? b : a` にする | 浮動小数を選ぶ三項演算子が、枝を取り違える（証明の対象でない型） |
| `const-and-folded-as-or` | ソース | `named_and_bool` の `K_T && K_F` を `K_T \|\| K_F` にする | グローバルの `const` の初期化子の `&&` が、`\|\|` として計算される |
| `string-inner-branches-swapped` | ソース | `nest_else_string` の `d ? y : z` を `d ? z : y` にする | 文字列を選ぶ入れ子の三項演算子が、内側の枝を取り違える |

## 既知の失敗

`lean/known-failures/native/CM-OP-11.json` に、4件を登録した。

| 組み合わせ | issue | 最適化 |
|---|---|---|
| `then_deref_int` | #415 | `-O0`、`-O3` |
| `then_addr_int` | #415 | `-O0`、`-O3` |
| `then_self_int` | #415 | `-O0`、`-O3` |
| `use_match_expr_int` | #725 | `-O0`、`-O3` |

### #415 の3件

三項演算子の真の枝を、`*`、`&`、`self` で始めると、構文エラーになる。

**観測**:
- `return c ? *p : b;` と `int* r = c ? &u : &v;` は、`syntax error` の `Expected ';'` でコンパイルできない（エラーの位置は `:`）
- メソッドの中の `return c ? self.v : b;` も、同じ `Expected ';'` でコンパイルできない（エラーの位置は `self`）
- 真の枝を括弧で囲んだ形（`then_paren_deref_int`、`then_paren_addr_int`、`then_paren_self_int`）と、同じ式を偽の枝に書いた形（`else_deref_int`、`else_addr_int`、`else_self_int`）は、どちらの最適化レベルでも一致する

**期待**:
- `docs/design/cm_grammar.md` の `conditional_expr ::= logical_or_expr '?' expression ':' conditional_expr` のとおり、真の枝には任意の式を書けるのが正しい（#415 の「期待」と同じ）

#415 と合うと判断した理由は、次のとおりである。

- issueの本文が、同じ3つの書き方（`c ? self.v : 0`、`c ? &x : &y`、`c ? *q : x`）と、同じ診断（`Expected ';'`）を観測として挙げている
- エラーの位置（`*` と `&` では `:`、`self` では `self`）が、issueの本文と同じである
- issueの本文が、括弧で囲めば正しく動くと書いていて、括弧つきの形の検査が一致する
- 構文解析の段階の失敗なので、最適化レベルによらない

#415 が直ったら、この登録を消す。

### #725 の1件

式形式の `match` の判別式に三項演算子を書くと、判別式が `0` として扱われる。

**観測**:
- `return match (c ? 1 : 2) { 1 => a, 2 => b, _ => -1, };` が、`c`、`a`、`b` の値によらず `-1` を返す（50組の全てで `-1` になる）
- 同じ判別式を、文形式の `match`（`use_match_stmt_int`）と `switch`（`use_switch_int`）に書いた形は、どちらの最適化レベルでも一致し、証明も通る

**期待**:
- 判別式の値は、三項演算子が選んだ `1` か `2` であり、`c` が真なら `a`、偽なら `b` を返すのが正しい

#725 と合うと判断した理由は、次のとおりである。

- issueの本文が、整数の `match (first ? k : 0) { 7 => 70, 0 => 1, _ => -1, }` で、`k` が `7` なのに `0` のアームが選ばれる、という観測を挙げている
- issueの本文の原因の説明（式形式の `match` の展開が、複製できない三項演算子を整数リテラルの `0` に置き換える）のとおり、判別式が `0` になると、検査の式では `1` にも `2` にも一致せず、`_` のアームの `-1` になる
- issueの本文が、文形式の `match` は正しく動くと書いていて、文形式の検査が一致する
- issueの本文が、nativeの `-O0` と `-O3` で同じ出力になると書いている

#725 が直ったら、この登録を消す。

## 結果

macOS（arm64）での結果は、次のとおりである。

- `-O0`
  - 証明は、145件の全てが通った
  - 実行の照合は、1016件のうち1012件が一致し、4件が既知の失敗（#415 が3件、#725 が1件）だった
- `-O3`
  - 証明は、145件の全てが通った
  - 実行の照合は、1016件のうち1012件が一致し、4件が既知の失敗（#415 が3件、#725 が1件）だった
- 新しい失敗は無く、検証は成功した
- わざと壊した出力は、8件の全てを、両方の最適化レベルで検出した
- 種を変えた実行の照合と、`LEVEL=full` の実行の照合（1136件）でも、同じ結果になった
