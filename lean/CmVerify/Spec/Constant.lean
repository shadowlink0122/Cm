import CmVerify.Spec.Mixed
import CmVerify.Spec.Logic
import CmVerify.Spec.Float.Cast

/-!
# 定数だけで決まる式の意味論

リテラルと `const` の参照だけから作った式（定数の式）の値を書く。
式を書く場所（グローバル変数の初期化子、`const` の初期化子、配列の大きさ、ローカル変数の初期化子、仮引数で受け取った値での計算）によらず、値は1つに決まる。
値は、演算ごとの定義（`Spec/Int.lean`、`Spec/Mixed.lean`、`Spec/Logic.lean`、`Spec/Float.lean`、`Spec/Float/Cast.lean`）を、式の木に沿って当てはめて求める。

根拠にした文書は次のとおりである。

- `docs/design/CANONICAL_SPEC.md` の10.19節
  - 定数だけで決まる初期化子はコンパイル時に評価し、データ領域の初期値にする
  - 対象は、リテラルと `const` の参照、整数と浮動小数と `bool` と `char` の単項演算、二項演算、比較、論理演算、条件が定数の三項演算子、`as` による変換である
  - 単項演算、二項演算、比較、論理演算は「値は実行時に計算した場合と同じになる」
  - `as` による変換は「値は実行時に変換した場合と同じになる」
  - 宣言順に評価する初期化子の項目に「整数の値は宣言型の幅と符号へ変換してから格納する（10.3節の折り返しと同じ値になり、宣言型より広い値が後ろの変数を上書きしない）」とある
  - 配列と構造体の外のスカラの初期化子と `const` の値を64ビットの整数で計算し、宣言型の幅での折り返しと符号なしの演算をしない動作は、同じ節が「既知の問題」と書いている（ここでは、規則の側の「実行時に計算した場合と同じ」を値にする）
- `docs/design/CANONICAL_SPEC.md` の10.1節: シフト量は演算の幅で割った余りを使い、「グローバル`const`の初期化式のコンパイル時評価も同じ規則に従う（`const int K = 1 << 32;` は `1`）」
- `docs/design/CANONICAL_SPEC.md` の10.10節: 最小値を `-1` で割る除算は「定数畳み込みとコード生成の両方が同じラップ値へ確定させる」
- `docs/design/CANONICAL_SPEC.md` の10.11節: 単項の `-` と `~` は、定数の畳み込み、`const` の初期化式のコンパイル時の評価、コード生成のどれでも、型の幅で折り返した同じ値になる
- `docs/design/CANONICAL_SPEC.md` の10.3節: 代入の文脈の数値の変換（拡大、縮小、符号の解釈の変化は受理し、`int` と `char`、`int` と `bool` の間は `as` が必須）
- `docs/tutorials/ja/advanced/const.md` の「定数式」: 「コンパイル時に評価される式を定数式と呼びます」。書ける演算は、算術、ビット演算、比較、論理演算、三項演算子である（`const int SUM = A + B;` は `30`、`const int SHIFTED = A << 2;` は `40`、`const int MAX = A > B ? A : B;` は `20`）
- `docs/tutorials/ja/advanced/const.md` の「配列サイズにconstを使用」: `const int DOUBLE_SIZE = SIZE * 2;` を大きさにした `int[DOUBLE_SIZE] arr2;` は `int[20]` になる
- `docs/tutorials/ja/basics/arrays.md`: 「配列サイズにはコンパイル時定数の整数式も書けます（コンパイル時に畳まれます）。const名や `sizeof` を含む式も使えます」
- `docs/tutorials/ja/basics/variables.md` の「グローバル変数の初期化」
  - 「定数だけで決まる初期化子は、コンパイル時に評価されてプログラムのデータの初期値になります」
  - 「整数の0での除算と、結果がNaNになる浮動小数の演算」は「定数どうしの式でも実行時に評価されます」
  - `const` の値と、配列や構造体の外のスカラの初期化子を64ビットの整数で計算する動作は「実行時と異なる値になることがあります」と書いている（既知の問題としての説明であり、ここでは値の根拠にしない）

規則は次のとおりである。

1. リテラルと `const` の参照の値は、その型の値である（`const` の値は、初期化子の値を宣言の型へ変換したもの）
2. 単項演算、二項演算、比較、論理演算、三項演算子、`as` の値は、被演算子の値に、演算ごとの定義を当てはめたものである
3. 初期化子の値は、宣言の型へ変換してから格納する（整数どうしは2の補数で切り詰めるか拡張する）
4. 配列の大きさは、大きさに書いた式の値である

仕様に明記が無く、次のように決めた（人が確認する点）。

- 定数だけで決まる初期化子の値も、宣言の型へ変換してから格納する
  - 10.19節は、宣言の型へ変換する文を、宣言順に評価する初期化子の項目に書いている
  - 定数だけで決まる初期化子については、同じ節が、宣言型の幅で折り返さない動作を「既知の問題」と書き、10.3節が、整数どうしの幅の違いを2の補数の折り返しで合わせると書いているので、変換するのが規則であると読んだ
- 型の違う整数どうしの二項演算と比較は、`Spec/Mixed.lean` の決まり方に従う（演算の幅は広い方、結果の型は広い方の型）
  - 幅が同じで符号の有無だけが違う組の結果は、型の符号が決まらない値として持つ
  - 符号が決まらない値を次の演算、変換、比較に使うときは、符号付きとして扱っても符号なしとして扱っても同じ結果になるときだけ、値を規定する
- `+`、`-`、`*` のあふれと、符号付きの負のシフト量は、`Spec/Int.lean` と同じく値を規定しない。途中の値を規定しない式は、全体の値も規定しない
  - 10.19節は、既知の問題の例で、`long g = 2147483647 + 1;` の実行時の値を `-2147483648` と書いている（あふれの値を定めた節は無いので、この例を値の根拠にはしていない）
- `&&`、`||`、三項演算子は、全ての被演算子と枝の値が決まるときだけ、値を規定する（評価されない側の値が決まらない式は扱わない）
- 三項演算子の2つの枝は、同じ型の場合だけを扱う（`Spec/Logic.lean` と同じ）
- 浮動小数の二項演算と比較は、両方が同じ型の場合だけを扱う。結果がNaNになる演算と、負の値を入れない型（`ufloat`、`udouble`）に負の値が現れる演算は、値を規定しない
- `bool` と浮動小数の間の変換と、`char` の算術は、ここでは扱わない（型の合わない式として扱う）
- ゼロ除算は、実行時エラーになる式として区別する（10.19節は、実行時のパニックになる除算を、定数だけの初期化子に含めていない）
-/

namespace CmVerify.Spec.Constant

open CmVerify.Spec.Mixed (Sign)

/-- 定数の式と宣言の型 -/
inductive Ty where
  /-- 整数の8つの型と `char` -/
  | int (t : IntTy)
  | bool
  /-- 浮動小数の4つの型 -/
  | flt (t : Float.FloatTy)
  deriving Repr, BEq, Inhabited

namespace Ty

/-- Cmのソースでの型の名前 -/
def name : Ty → String
  | .int t => t.name
  | .bool => "bool"
  | .flt t => t.name

end Ty

/-- 計算の途中の整数の型 -/
inductive NumTy where
  /-- 型が決まっている -/
  | known (t : IntTy)
  /-- 幅だけが決まっている（幅が同じで符号の有無だけが違う組の演算の結果） -/
  | loose (width : Nat)
  deriving Repr, BEq, Inhabited

namespace NumTy

/-- 幅（ビット数） -/
@[cm_spec] def width : NumTy → Nat
  | .known t => t.width
  | .loose w => w

/-- 符号の扱いとしてありうるもの（決まっていなければ、符号付きと符号なしの両方） -/
@[cm_spec] def signs : NumTy → List Bool
  | .known t => [t.signed]
  | .loose _ => [true, false]

end NumTy

/-- 定数の式の値 -/
inductive Val where
  /-- 整数の値（型と、型の幅のビット列） -/
  | num (t : NumTy) (bits : Nat)
  | bool (b : Bool)
  /-- 浮動小数の値（型と、ビット列） -/
  | flt (t : Float.FloatTy) (bits : Nat)
  deriving Repr, BEq, Inhabited

/-- 式を評価した結果 -/
inductive Out where
  /-- 値が決まる -/
  | val (v : Val)
  /-- 値を規定しない -/
  | unspec
  /-- 実行時エラー（ゼロ除算）になる -/
  | panic
  /-- 型の合わない式である（この定義が扱わない式を含む） -/
  | invalid
  deriving Repr, BEq, Inhabited

namespace Out

/-- 値が決まったときだけ、続きを計算する -/
@[cm_spec] def bind (o : Out) (f : Val → Out) : Out :=
  match o with
  | .val v => f v
  | .unspec => .unspec
  | .panic => .panic
  | .invalid => .invalid

/-- 2つの値が両方とも決まったときだけ、続きを計算する（決まらないときは、型の合わない式、実行時エラー、規定しない、の順に優先する） -/
@[cm_spec] def bind2 (a b : Out) (f : Val → Val → Out) : Out :=
  match a, b with
  | .val x, .val y => f x y
  | .invalid, _ => .invalid
  | _, .invalid => .invalid
  | .panic, _ => .panic
  | _, .panic => .panic
  | _, _ => .unspec

end Out

/-- 定数の式 -/
inductive Expr where
  /-- 整数の値（型 `t` の値 `v`。リテラル、`as` を付けたリテラル、文字リテラルのどれで書くかは問わない） -/
  | num (t : IntTy) (v : Int)
  /-- `true` と `false` -/
  | bool (b : Bool)
  /-- 浮動小数の値（型と、ビット列） -/
  | flt (t : Float.FloatTy) (bits : Nat)
  /-- 先に宣言した `const` の参照 -/
  | ref (name : String)
  /-- 単項の `-` と `~` -/
  | un (op : UnOp) (a : Expr)
  /-- `!a` -/
  | lnot (a : Expr)
  /-- 二項演算（算術、ビット演算、シフト） -/
  | bin (op : BinOp) (a b : Expr)
  /-- 比較 -/
  | cmp (op : CmpOp) (a b : Expr)
  /-- `a && b` -/
  | land (a b : Expr)
  /-- `a || b` -/
  | lor (a b : Expr)
  /-- `c ? x : y` -/
  | cond (c x y : Expr)
  /-- `a as 型` -/
  | cast (to : Ty) (a : Expr)
  deriving Repr, BEq, Inhabited

/-- 先に宣言した `const` の、名前と値の対応 -/
abbrev Env := List (String × Val)

/-- 数を、型の幅のビット列にする（2の補数） -/
@[cm_spec] def bitsOf (w : Nat) (v : Int) : Nat := (BitVec.ofInt w v).toNat

/--
整数の値を、数として読む。
符号の扱いが決まっていない値は、符号付きで読んでも符号なしで読んでも同じ数になるとき（最上位のビットが立っていないとき）だけ決まる。
-/
@[cm_spec] def numValue (t : NumTy) (bits : Nat) : Option Int :=
  match t with
  | .known k => some (if k.signed then (BitVec.ofNat k.width bits).toInt else (bits : Int))
  | .loose w => if (BitVec.ofNat w bits).msb then none else some (bits : Int)

/-- 全ての要素が同じ値なら、その値 -/
@[cm_spec] def agree [BEq α] : List α → Option α
  | [] => none
  | x :: rest => if rest.all (· == x) then some x else none

/--
二項演算の結果の型。

- 幅が違えば、広い方の型である（10.2節）
- 幅が同じで、型も同じなら、その型である
- 幅が同じで、符号の有無も同じなら、左の型である（`char` と `utiny` の組）
- 幅が同じで、符号の有無が違うか、どちらかの符号が決まっていなければ、符号は決まらない
-/
@[cm_spec] def binTy (ta tb : NumTy) : NumTy :=
  if ta.width > tb.width then ta
  else if tb.width > ta.width then tb
  else
    match ta, tb with
    | .known x, .known y => if x.signed == y.signed then ta else .loose ta.width
    | _, _ => .loose ta.width

/-- 符号を決めたときの、結果の型の符号（`Mixed.intRule` の `result` と同じ決め方） -/
@[cm_spec] def resultSign (wa wb : Nat) (sa sb : Bool) : Sign :=
  if wa == wb && sa != sb then .undecided else Sign.ofBool (if wa ≥ wb then sa else sb)

/-- 符号を決めたときの、除算と剰余と比較の符号（`Mixed.intRule` の `eval` と同じ決め方） -/
@[cm_spec] def evalSign (sa sb : Bool) : Sign := if sa == sb then Sign.ofBool sa else .undecided

/-- 両方の符号を決めたときの二項演算（`Mixed.intBinop` を、広い方の幅で当てはめる） -/
@[cm_spec] def binOne (op : BinOp) (wa wb : Nat) (a b : Nat) (sa sb : Bool) : Res Nat :=
  let r := Mixed.intBinop op sa sb (resultSign wa wb sa sb) (evalSign sa sb) (max wa wb)
    (BitVec.ofNat wa a) (BitVec.ofNat wb b)
  { panic := r.panic, unspec := r.unspec, val := r.val.toNat }

/-- 両方の符号を決めたときの比較（`Mixed.intCmp` を、広い方の幅で当てはめる） -/
@[cm_spec] def cmpOne (op : CmpOp) (wa wb : Nat) (a b : Nat) (sa sb : Bool) : Res Bool :=
  Mixed.intCmp op sa sb (evalSign sa sb) (max wa wb) (BitVec.ofNat wa a) (BitVec.ofNat wb b)

/-- 符号の扱いとしてありうる全ての組に、`f` を当てはめる -/
@[cm_spec] def overSigns (ta tb : NumTy) (f : Bool → Bool → α) : List α :=
  ta.signs.flatMap fun sa => tb.signs.map fun sb => f sa sb

/-- 算術ができる型かどうか（`char` は比較と変換だけができる） -/
@[cm_spec] def arithOk : NumTy → Bool
  | .known .char => false
  | _ => true

/--
整数どうしの二項演算。
符号の扱いが決まっていない被演算子は、符号付きとしても符号なしとしても計算し、全ての結果が同じときだけ値を規定する。
-/
@[cm_spec] def intBinary (op : BinOp) (ta tb : NumTy) (a b : Nat) : Out :=
  if !(arithOk ta && arithOk tb) then .invalid
  else
    let rs := overSigns ta tb (binOne op ta.width tb.width a b)
    if rs.any (·.panic) then .panic
    else if rs.any (·.unspec) then .unspec
    else
      match agree (rs.map (·.val)) with
      | some v => .val (.num (binTy ta tb) v)
      | none => .unspec

/-- 整数どうしの比較（符号の扱いが決まっていない被演算子の扱いは、二項演算と同じ） -/
@[cm_spec] def intCompare (op : CmpOp) (ta tb : NumTy) (a b : Nat) : Out :=
  let rs := overSigns ta tb (cmpOne op ta.width tb.width a b)
  if rs.any (·.unspec) then .unspec
  else
    match agree (rs.map (·.val)) with
    | some v => .val (.bool v)
    | none => .unspec

/--
浮動小数の結果を値にする。
結果がNaNのときと、負の値を入れない型（`ufloat`、`udouble`）で被演算子か結果が負のときは、値を規定しない。
-/
@[cm_spec] def floatOut (t : Float.FloatTy) (operands : List Nat) (bits : Nat) : Out :=
  if Float.isNaN t.fmt bits then .unspec
  else if t.nonNeg && (operands.any (Float.isNegative t.fmt) || Float.isNegative t.fmt bits) then .unspec
  else .val (.flt t bits)

/-- 単項の `-` と `~`（整数は型の幅で折り返す、10.11節。浮動小数の `-` は符号のビットを反転する） -/
@[cm_spec] def unary (op : UnOp) : Val → Out
  | .num t a =>
    if arithOk t then .val (.num t (Int.unop op (BitVec.ofNat t.width a)).toNat) else .invalid
  | .flt t a =>
    match op with
    | .neg => floatOut t [a] (Float.neg t.fmt a)
    | .bnot => .invalid
  | .bool _ => .invalid

/-- 二項演算（整数どうしか、同じ型の浮動小数どうし） -/
@[cm_spec] def binary (op : BinOp) : Val → Val → Out
  | .num ta a, .num tb b => intBinary op ta tb a b
  | .flt ta a, .flt tb b =>
    if ta != tb then .invalid
    else
      match op with
      | .add => floatOut ta [a, b] (Float.add ta.fmt a b)
      | .sub => floatOut ta [a, b] (Float.sub ta.fmt a b)
      | .mul => floatOut ta [a, b] (Float.mul ta.fmt a b)
      | .div => floatOut ta [a, b] (Float.div ta.fmt a b)
      | _ => .invalid
  | _, _ => .invalid

/-- 浮動小数の比較 -/
@[cm_spec] def floatCmp (op : CmpOp) (f : Float.Format) (a b : Nat) : Bool :=
  match op with
  | .eq => Float.eq f a b
  | .ne => Float.ne f a b
  | .lt => Float.lt f a b
  | .le => Float.le f a b
  | .gt => Float.gt f a b
  | .ge => Float.ge f a b

/-- 比較（整数どうし、同じ型の浮動小数どうし、`bool` どうしの `==` と `!=`） -/
@[cm_spec] def compare (op : CmpOp) : Val → Val → Out
  | .num ta a, .num tb b => intCompare op ta tb a b
  | .flt ta a, .flt tb b =>
    if ta != tb then .invalid
    else if ta.nonNeg && (Float.isNegative ta.fmt a || Float.isNegative ta.fmt b) then .unspec
    else .val (.bool (floatCmp op ta.fmt a b))
  | .bool x, .bool y =>
    match op with
    | .eq => .val (.bool (x == y))
    | .ne => .val (.bool (x != y))
    | _ => .invalid
  | _, _ => .invalid

/--
`as` による変換。

- 整数から整数は、元の型が符号付きなら符号拡張、符号なしならゼロ拡張し、狭くなる場合は切り詰める（10.3節、10.8節）
- 整数から `bool` は `0` との比較で、`bool` から整数は `false` が `0`、`true` が `1` である（10.12節）
- 整数と浮動小数の間、浮動小数どうしは、`Spec/Float/Cast.lean` の定義に従う
- 符号の扱いが決まっていない整数は、どちらの符号で変換しても同じ結果になるときだけ値を規定する
-/
@[cm_spec] def convert (to : Ty) : Val → Out
  | .num t a =>
    match to with
    | .int d =>
      match agree (t.signs.map fun s => (Int.cast s d.width (BitVec.ofNat t.width a)).toNat) with
      | some v => .val (.num (.known d) v)
      | none => .unspec
    | .bool => .val (.bool (Int.toBool (BitVec.ofNat t.width a)))
    | .flt d =>
      match t with
      | .known s =>
        let r := Float.castFromInt s d (if s.signed then (BitVec.ofNat s.width a).toInt else (a : Int))
        if r.unspec then .unspec else .val (.flt d r.val)
      | .loose _ => .unspec
  | .bool b =>
    match to with
    | .int d => .val (.num (.known d) (Int.ofBool d.width b).toNat)
    | .bool => .val (.bool b)
    | .flt _ => .invalid
  | .flt t a =>
    match to with
    | .int d =>
      let r := Float.castToInt t d a
      if r.unspec then .unspec else .val (.num (.known d) (bitsOf d.width r.val))
    | .flt d =>
      let r := Float.castFloat t d a
      if r.unspec || Float.isNaN d.fmt r.val then .unspec else .val (.flt d r.val)
    | .bool => .invalid

/-- 2つの値の型が同じかどうか -/
@[cm_spec] def sameTy : Val → Val → Bool
  | .num ta _, .num tb _ => ta == tb
  | .bool _, .bool _ => true
  | .flt ta _, .flt tb _ => ta == tb
  | _, _ => false

/-- 式の値 -/
@[cm_spec] def eval (env : Env) : Expr → Out
  | .num t v => .val (.num (.known t) (bitsOf t.width v))
  | .bool b => .val (.bool b)
  | .flt t bits => .val (.flt t bits)
  | .ref name =>
    match env.lookup name with
    | some v => .val v
    | none => .invalid
  | .un op a => (eval env a).bind (unary op)
  | .lnot a =>
    (eval env a).bind fun v =>
      match v with
      | .bool b => .val (.bool (!b))
      | _ => .invalid
  | .bin op a b => Out.bind2 (eval env a) (eval env b) (binary op)
  | .cmp op a b => Out.bind2 (eval env a) (eval env b) (compare op)
  | .land a b =>
    Out.bind2 (eval env a) (eval env b) fun x y =>
      match x, y with
      | .bool p, .bool q => .val (.bool (Logic.land p q))
      | _, _ => .invalid
  | .lor a b =>
    Out.bind2 (eval env a) (eval env b) fun x y =>
      match x, y with
      | .bool p, .bool q => .val (.bool (Logic.lor p q))
      | _, _ => .invalid
  | .cond c x y =>
    (eval env c).bind fun cv =>
      Out.bind2 (eval env x) (eval env y) fun xv yv =>
        match cv with
        | .bool p => if sameTy xv yv then .val (Logic.cond p xv yv) else .invalid
        | _ => .invalid
  | .cast to a => (eval env a).bind (convert to)

/--
初期化子の値を、宣言の型へ変換する（10.3節と10.19節）。

- 整数から整数は、宣言の型の幅と符号へ変換する（`as` と同じ値になる）
- 整数と浮動小数の間、浮動小数どうしも、`as` と同じ値になる
- `bool` は `bool` の宣言へ、`char` は `char` の宣言へだけ入れられる（`int` と `char`、`int` と `bool` の間は `as` が必須）
-/
@[cm_spec] def store (to : Ty) (v : Val) : Out :=
  match to, v with
  | .bool, .bool _ => .val v
  | .bool, _ => .invalid
  | _, .bool _ => .invalid
  | .int .char, .num (.known .char) _ => .val v
  | .int .char, _ => .invalid
  | _, .num (.known .char) _ => .invalid
  | _, _ => convert to v

/-- `const` と変数の宣言 -/
structure Decl where
  name : String
  /-- 宣言の型 -/
  ty : Ty
  /-- 初期化子 -/
  init : Expr
  deriving Repr, BEq, Inhabited

/-- 宣言した名前の値（初期化子の値を、宣言の型へ変換したもの） -/
@[cm_spec] def declValue (env : Env) (d : Decl) : Out := (eval env d.init).bind (store d.ty)

/-- 宣言を順に評価して、それぞれの値を求める（値が決まらなかった名前は、後の宣言から参照できない） -/
@[cm_spec] def declare (env : Env) : List Decl → List (String × Out)
  | [] => []
  | d :: rest =>
    let o := declValue env d
    let env' := match o with
      | .val v => (d.name, v) :: env
      | _ => env
    (d.name, o) :: declare env' rest

/-- 宣言を順に評価した後の、名前と値の対応 -/
@[cm_spec] def envOf (decls : List Decl) : Env :=
  (declare [] decls).filterMap fun (name, o) =>
    match o with
    | .val v => some (name, v)
    | _ => none

/-- 式を、型 `ty` の宣言の初期化子に書いたときの値 -/
@[cm_spec] def initValue (decls : List Decl) (ty : Ty) (e : Expr) : Out := (eval (envOf decls) e).bind (store ty)

/--
配列の大きさ（大きさに書いた式の値）。
式の値が正の整数のときだけ決まる。
-/
@[cm_spec] def arraySize (decls : List Decl) (e : Expr) : Option Nat :=
  match eval (envOf decls) e with
  | .val (.num t bits) =>
    match numValue t bits with
    | some v => if v > 0 then some v.toNat else none
    | none => none
  | _ => none

end CmVerify.Spec.Constant
