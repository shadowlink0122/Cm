import CmVerify.Spec.Int
import CmVerify.Spec.Float

/-!
# `++` と `--` の意味論

前置と後置の `++` と `--` について、次の2つを書く。

- 演算の後に、対象の変数へ入っている値
- 式としての値

対象の式（変数、フィールド、配列の要素、ポインタの指す先）は、副作用を持たないものとする（対象の式の評価の回数は、ここでは扱わない）。

根拠にした文書は次のとおりである。

- `docs/design/cm_grammar.md` の `unary_expr`: 前置は `'++' unary_expr` と `'--' unary_expr` である
- `docs/design/cm_grammar.md` の `postfix_expr`: 後置は `postfix_expr '++'`（後置インクリメント）と `postfix_expr '--'`（後置デクリメント）である
- `docs/tutorials/ja/basics/operators.md` の「インクリメント/デクリメント」
  - 後置演算子: `int i = 5;` の後の `int a = i++;` は `a = 5, i = 6`（使用後に加算）、続く `int b = i--;` は `b = 6, i = 5`（使用後に減算）である
  - 前置演算子: `int i = 5;` の後の `int a = ++i;` は `a = 6, i = 6`（加算後に使用）、続く `int b = --i;` は `b = 5, i = 5`（減算後に使用）である
  - ループでの使用: `for` の更新式に書いた `i++` と `++i` は、同じ結果になる
- `docs/tutorials/ja/basics/control-flow.md` の「基本的なwhile」と「C風のforループ」
  - `int i = 0; while (i < 5) { println("{i}"); i++; }` の出力は `0, 1, 2, 3, 4` である
  - 同じ繰り返しを、`for (int i = 0; i < 5; i++) { println("{i}"); }` の形で書く
- `docs/tutorials/ja/basics/variables.md` の「型のサイズ」: `float` はIEEE 754単精度、`double` はIEEE 754倍精度、`ufloat` は非負単精度、`udouble` は非負倍精度である
- `docs/design/CANONICAL_SPEC.md` には、`++` と `--` を直接定める節が無い

規則は次のとおりである。

1. `++` は対象の値に `1` を足し、`--` は対象の値から `1` を引いて、結果を対象へ書き込む
2. 前置の式の値は、演算の後の値である（加算後に使用、減算後に使用）
3. 後置の式の値は、演算の前の値である（使用後に加算、使用後に減算）
4. 整数では、対象と同じ型の `1` との `+` と `-` として求める（`Spec.Int.binop`）
5. 浮動小数では、対象と同じ形式の `1.0` との `+` と `-` として求める（`Spec.Float.add` と `Spec.Float.sub`）

チュートリアルの例は `int` だけなので、他の型については、次のように決めた（人が確認する点）。

- 足す値と引く値は、対象と同じ型の `1`（浮動小数は `1.0`）とした
- 整数の型の最大値への `++` と、最小値への `--` は、`Spec.Int.binop` の `+` と `-` のあふれと同じく、値を規定しない
- 後置の式の値は、演算があふれる場合でも、演算の前の値に決まるものとした
- `ufloat` と `udouble` は、負でない値を `float` と `double` と同じ形式の値として演算し、演算の前の値か結果の符号のビットが立つ場合は規定しない
- 結果がNaNのとき、符号とペイロードは規定しない（`Spec.Float` と同じ）
- `for` は、条件を調べ、真なら本体を実行してから更新式を実行して、条件へ戻るものとした
-/

namespace CmVerify.Spec.Step

/-- 演算の向き（`++` か `--`） -/
inductive Dir where
  | inc
  | dec
  deriving Repr, DecidableEq, BEq, Inhabited

/-- 演算子を書く位置（前置か後置） -/
inductive Fix where
  | pre
  | post
  deriving Repr, DecidableEq, BEq, Inhabited

namespace Dir

/-- Cmのソースでの演算子 -/
def symbol : Dir → String
  | .inc => "++"
  | .dec => "--"

/-- 名前（生成する関数の名前に使う） -/
def name : Dir → String
  | .inc => "inc"
  | .dec => "dec"

/-- 向きの全て -/
def all : List Dir := [.inc, .dec]

end Dir

namespace Fix

/-- 名前（生成する関数の名前に使う） -/
def name : Fix → String
  | .pre => "pre"
  | .post => "post"

/-- 位置の全て -/
def all : List Fix := [.pre, .post]

end Fix

/-- Cmのソースでの式（前置は `++x`、後置は `x++` の形。`target` は対象の式） -/
def expr (f : Fix) (d : Dir) (target : String) : String :=
  match f with
  | .pre => d.symbol ++ target
  | .post => target ++ d.symbol

/--
整数の `++` と `--` の後に、対象の変数へ入っている値。
`s` は符号付きかどうかを表す。

- 対象と同じ型の `1` を足す、または引く（`Spec.Int.binop` の `+` と `-`）
- 型の最大値への `++` と、最小値への `--` は、`+` と `-` のあふれと同じく規定しない（値は2の補数で折り返したものを入れておく）
-/
@[cm_spec] def intStored (d : Dir) (s : Bool) (a : BitVec w) : Res (BitVec w) :=
  match d with
  | .inc => Int.binop .add s a 1#w
  | .dec => Int.binop .sub s a 1#w

/--
整数の `++` と `--` の、式としての値。

- 前置は、演算の後の値である（加算後に使用）
- 後置は、演算の前の値である（使用後に加算）。演算があふれる場合でも、演算の前の値に決まる
-/
@[cm_spec] def intValue (f : Fix) (d : Dir) (s : Bool) (a : BitVec w) : Res (BitVec w) :=
  match f with
  | .pre => intStored d s a
  | .post => { panic := false, unspec := false, val := a }

/-- ビット列を、型の符号で数として読む -/
def valueOf (s : Bool) (a : BitVec w) : Int := if s then a.toInt else a.toNat

/-- 整数の `++` と `--` の後に、対象の変数へ入っている値を、型と、数としての値で求める -/
def intStoredOf (d : Dir) (t : IntTy) (x : Int) : Res Int :=
  let r := intStored d t.signed (BitVec.ofInt t.width x)
  { panic := r.panic, unspec := r.unspec, val := valueOf t.signed r.val }

/-- 整数の `++` と `--` の式としての値を、型と、数としての値で求める -/
def intValueOf (f : Fix) (d : Dir) (t : IntTy) (x : Int) : Res Int :=
  let r := intValue f d t.signed (BitVec.ofInt t.width x)
  { panic := r.panic, unspec := r.unspec, val := valueOf t.signed r.val }

/-- 形式 `f` の `1.0` のビット列 -/
def floatOne (f : Float.Format) : Nat := Float.ofRat f 1 1 false

/--
浮動小数の `++` と `--` の後に、対象の変数へ入っている値（ビット列）。
`nonNeg` は、負の値を入れない型（`ufloat` と `udouble`）かどうかを表す。

- 対象と同じ形式の `1.0` を足す、または引く（丸めは `Spec.Float` と同じ）
- 結果がNaNのとき、符号とペイロードは規定しない（`val` は代表のビット列なので、比べるときは `Spec.Float.isNaN` を使う）
- `nonNeg` の型で、演算の前の値か結果の符号のビットが立つときは、規定しない
-/
def floatStored (d : Dir) (f : Float.Format) (nonNeg : Bool) (a : Nat) : Res Nat :=
  let r := match d with
    | .inc => Float.add f a (floatOne f)
    | .dec => Float.sub f a (floatOne f)
  { panic := false, unspec := nonNeg && (Float.isNeg f a || Float.isNeg f r), val := r }

/--
浮動小数の `++` と `--` の、式としての値（ビット列）。

- 前置は、演算の後の値である
- 後置は、演算の前の値である（`nonNeg` の型で、演算の前の値の符号のビットが立つときは、規定しない）
-/
def floatValue (fx : Fix) (d : Dir) (f : Float.Format) (nonNeg : Bool) (a : Nat) : Res Nat :=
  match fx with
  | .pre => floatStored d f nonNeg a
  | .post => { panic := false, unspec := nonNeg && Float.isNeg f a, val := a }

/--
`for (T i = 初期値; 条件; 更新式) { 本体 }` で、本体が実行されるときの `i` の値の並び。
`cond` は条件、`step` は更新式の後に `i` へ入っている値である（本体は `i` を書き換えないものとする）。

1. 条件が偽なら、本体を実行せずに終わる
2. 条件が真なら、本体を実行してから更新式を実行し、条件へ戻る

`fuel` は条件を調べる回数の上限である。
上限までに終わらない場合と、更新式の結果を規定しない場合は、並びが決まらないので `none` にする。
-/
def forValues (cond : α → Bool) (step : α → Res α) : Nat → α → Option (List α)
  | 0, _ => none
  | fuel + 1, i =>
    if !cond i then some []
    else
      let r := step i
      if r.panic || r.unspec then none
      else (forValues cond step fuel r.val).map (i :: ·)

end CmVerify.Spec.Step
