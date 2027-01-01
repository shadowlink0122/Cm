import CmVerify.Attr

/-!
# `&&`、`||`、三項演算子の意味論

`&&`、`||`、三項演算子（`条件 ? 値 : 値`）の、式としての値を書く。
被演算子と枝は、副作用を持たないものとする（右側の被演算子と、選ばれなかった枝が評価されるかどうかは、ここでは扱わない）。

根拠にした文書は次のとおりである。

- `docs/design/cm_grammar.md` の「演算子の優先順位（低→高）」
  - `conditional_expr ::= logical_or_expr | logical_or_expr '?' expression ':' conditional_expr`
  - `logical_or_expr ::= logical_and_expr | logical_or_expr '||' logical_and_expr`
  - `logical_and_expr ::= inclusive_or_expr | logical_and_expr '&&' inclusive_or_expr`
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
  - `int a = 10; int b = 20;` のとき、`int max = (a > b) ? a : b;` と書く
  - `int age = 20;` のとき、`(age >= 20) ? "Adult" : "Minor"` と書く
  - `int x = 5;` のとき、`(x > 0) ? 1 : (x < 0) ? -1 : 0` と書く（ネスト可能）
- `docs/tutorials/ja/basics/control-flow.md` の「三項演算子」: 同じ例と、両方の枝に無名の構造体リテラルを書く例がある
- `docs/tutorials/ja/advanced/const.md`: 定数式に `&&`、`||`、`!`、`? :` を書ける。`const int A = 10; const int B = 20;` のとき、`A > B ? A : B` は `20` である
- `docs/design/CANONICAL_SPEC.md` の10.19節
  - 定数だけで決まるグローバル変数の初期化子に、論理演算を書ける（値は実行時に計算した場合と同じになる）
  - 同じく、条件が定数の三項演算子を書ける（選ぶ値が配列、構造体、ポインタの場合を含む）
- `docs/design/CANONICAL_SPEC.md` には、`&&`、`||`、三項演算子の値と型を直接定める節が無い

規則は次のとおりである。

1. `a && b` は、`a` と `b` の両方が真のときだけ真になる
2. `a || b` は、`a` と `b` の少なくとも一方が真のときに真になる
3. `c ? x : y` は、`c` が真なら `x` の値、偽なら `y` の値になる
4. 優先順位は、高い方から、比較、等価、`&&`、`||`、三項演算子の順である
5. `&&` と `||` は、左から順に結び付く
6. 三項演算子の条件には `||` までの式を、真の枝には全ての式を、偽の枝には三項演算子までの式を、括弧なしで書ける（`c1 ? x : c2 ? y : z` は `c1 ? x : (c2 ? y : z)` である）

優先順位と結び付き方は、検証項目の側で、ソースの式と、括弧を全て補った意味の組として使う（`CmVerify/Items/Cm/Op11/Shapes.lean`）。

仕様に明記が無く、次のように決めた（人が確認する点）。

- 真理値表の行のうち、チュートリアルに値が書かれているのは、`true && false` と `true || false` と、比較の式を被演算子にした幾つかの例だけである
  - 残りの行は、「論理AND」「論理OR」という名前から、通常の論理積と論理和とした
  - 実装を説明する `docs/architecture/codegen/operators/comparison-logical.md` の「短絡評価 `&&` `||`」は、`&&` を「左辺が真なら右辺を評価し、偽なら `false` を格納する」形、`||` を真偽が逆の形と説明していて、どの行もこの定義と同じ値になる
- 三項演算子が選んだ値は、枝の値そのものとした
  - 2つの枝の型が同じ場合だけを扱う
  - 型が違う枝の結果の型と値を定めた節は、`docs/design/CANONICAL_SPEC.md`、文法、チュートリアルに無い
  - 実装を説明する `docs/architecture/types/inference.md` の「分岐合流の型決定」は、整数どうしは幅の広い方（同じ幅なら符号なし）、`float` と `double` は `double`、他は真の枝の型になると説明している（期待値の根拠にはしていない）
- 被演算子と条件は、`bool` の値だけを扱う（`bool` でない被演算子と条件を定めた文書は無い）
-/

namespace CmVerify.Spec.Logic

/-- `a && b` の値（両方が真のときだけ真） -/
@[cm_spec] def land (a b : Bool) : Bool := a && b

/-- `a || b` の値（少なくとも一方が真のときに真） -/
@[cm_spec] def lor (a b : Bool) : Bool := a || b

/-- `c ? x : y` の値（`c` が真なら `x`、偽なら `y`） -/
@[cm_spec] def cond (c : Bool) (x y : α) : α := if c then x else y

end CmVerify.Spec.Logic
