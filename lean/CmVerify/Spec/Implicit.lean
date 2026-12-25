import CmVerify.Spec.Float.Cast

/-!
# 数値の暗黙の変換の意味論

`as` を書かずに、数値の値を別の数値の型が期待される位置へ書いたときの、受理と拒否の分け方と、受理された変換の後の値を書く。

根拠にした文書は次のとおりである。

- `docs/design/CANONICAL_SPEC.md` の10.3節
  - 代入的文脈（let初期化、代入、複合代入、return）の数値変換は、分類表で扱いを決める
  - 拡大（値を保存）: `int→long`、`short→int`、`uint→long`、`int→float/double`、`float→double` は、暗黙に行えて、診断が出ない
  - 縮小（情報を失いうる）: `long→int`、`int→short`、`double→float`、`double/float→int` は、受理するが警告を出す
  - 符号解釈の変化: `int→uint`、`int→ulong` は、受理するが警告を出す
  - 符号なし→符号付き整数: `uint→int`、`usize→int` は、暗黙に行えて、診断が出ない
  - 意味変化: `int↔char`、`int↔bool`、`数値↔string` は、`as` が必須で、型エラーになる
  - 宛先に適合するリテラル（`short s = 5;`、`uint u = 7;`、`float f = 2.5;`、`ulong u = 0xFFFFFFFFFFFFFFFF;`）は、縮小や符号変化に当たっても診断しない
  - 受理された変換のうち浮動小数が絡むもの（整数→浮動小数、浮動小数幅違い、浮動小数→整数）は、let、代入、引数、デフォルト引数、return、構造体フィールドの各文脈で、変換（sitofp、fptrunc、fptosi相当）が入り、「受理したのに未変換」のビット再解釈を排除する
  - 整数どうしの幅の違いは、コード生成の幅合わせ（2の補数ラップ）による
- `docs/design/CANONICAL_SPEC.md` の10.2節: 複合代入は、宛先（左辺）の型へ右辺を揃える（`double += int` はsitofp、`int += double` はfptosi切り詰め）
- `docs/design/CANONICAL_SPEC.md` の10.9節: ジェネリック関数の型パラメータそのもの（`T`）の位置では、非ジェネリック関数の引数と同じく、10.3節の規則で実引数を束縛型へ暗黙変換する
- `docs/design/CANONICAL_SPEC.md` の10.16節: ペイロードの無いバリアントだけを持つenum（値enum）は、`int` と互換である
- `docs/design/CANONICAL_SPEC.md` の10.19節: 実行時に評価するグローバル変数の初期化子は、整数の値を宣言型の幅と符号へ変換してから格納する（10.3節の折り返しと同じ値になり、宣言型より広い値が後ろの変数を上書きしない）
- `docs/tutorials/ja/basics/variables.md` の「暗黙的な型変換」
  - 拡大変換は暗黙に行える（`int i = 10;` のとき、`double d = i;` と `long l = i;` が書ける）
  - 縮小と符号解釈の変化の診断は、変数宣言、代入、returnに加え、関数引数、配列要素リテラル、構造体フィールド初期化でも、同じ規則で出る
- `docs/tutorials/ja/basics/arrays.md` の「要素の型検査」: 配列リテラルの各要素には、変数宣言と同じ規則が適用される

規則は次のとおりである。

1. 変換元と変換先の型の組は、10.3節の分類表で、拡大、縮小、符号解釈の変化、符号なしから符号付き、意味変化のどれかに分かれる
2. 意味変化の組は、`as` を書かないと型エラーになる
3. それ以外の組は受理され、変換の後の値は、同じ値に `as <期待される型>` を書いたときの値と同じである
   - 整数どうしは、2の補数で切り詰めるか拡張する（`Spec/Int.lean` の `cast`）
   - 浮動小数が絡む変換は、`Spec/Float/Cast.lean` の `castFromInt`、`castToInt`、`castFloat` の値になる
4. 値を規定しない場合も、`as` と同じである（浮動小数から整数への範囲外の値とNaN、`ufloat` と `udouble` の負の値）

仕様に明記が無く、次のように決めた（人が確認する点）。

- 受理された暗黙の変換の後の値を、`as` の値と同じとした
  - 10.3節は、浮動小数が絡む変換を「sitofp、fptrunc、fptosi相当」、整数どうしを「2の補数ラップ」と書いていて、`Spec/Int.lean` と `Spec/Float/Cast.lean` が `as` の値の根拠にした言葉と同じである
  - 10.19節も、グローバル変数の初期化子の値を「10.3節の折り返しと同じ値」と書いている
- 分類表に例の無い組は、次のように分けた（どの分け方でも受理されるので、変換の後の値は変わらない）
  - 符号付きの整数から、幅の狭い符号なしの整数（`int→utiny`）は、縮小とした
  - 符号付きの整数から、幅が同じか広い符号なしの整数（`tiny→ushort`）は、符号解釈の変化とした（表の例は `int→uint` と `int→ulong`）
  - 符号なしの整数から、幅の広い符号付きの整数（`utiny→int`）は、拡大とした（表の例は `uint→long`）
  - 符号なしの整数から、幅が同じか狭い符号付きの整数（`uint→short`）は、符号なしから符号付きとした（表の例の `usize→int` は、幅が狭くなる組である）
  - 整数から浮動小数は、全て拡大とした（表の例は `int→float/double` だけである。`long→float` のように値が丸められる組も、同じ行に入れた）
  - 浮動小数から整数は、全て縮小とした（表の例は `double/float→int` だけである）
  - `ufloat` と `udouble` は、表に例が無いので、形式（単精度か倍精度か）だけで分けた
    - 形式が同じ組（`float` と `ufloat`、`double` と `udouble`）は、ビット列を変えないので、同じ型と同じ区分（`same`）に入れた
    - 符号解釈の変化に入れる読み方もできるが、値は変わらない
  - `int` 以外の数値の型と `char`、`bool` の間も、意味変化とした（表の例は `int↔char` と `int↔bool` だけである）
  - `char` と `bool`、`char` と `string`、`bool` と `string` の間は、表に行が無いので、分類しない
-/

namespace CmVerify.Spec.Implicit

open CmVerify.Spec.Float

/-- 変換元と変換先になる型（`char` は `IntTy` に含まれる） -/
inductive Ty where
  | int (t : IntTy)
  | flt (t : FloatTy)
  | bool
  | string
  deriving Repr, DecidableEq, BEq, Inhabited

/-- 10.3節の分類 -/
inductive Kind where
  /-- 同じ型か、形式が同じ浮動小数の型どうし（値を変えない） -/
  | same
  /-- 拡大（値を保存）。暗黙に行えて、診断が出ない -/
  | widen
  /-- 縮小（情報を失いうる）。受理するが警告を出す -/
  | narrow
  /-- 符号解釈の変化。受理するが警告を出す -/
  | signChange
  /-- 符号なしから符号付きの整数。暗黙に行えて、診断が出ない -/
  | toSigned
  /-- 意味変化。`as` が必須で、型エラーになる -/
  | meaning
  deriving Repr, DecidableEq, BEq, Inhabited

namespace Kind

/-- `as` を書かずに受理されるかどうか -/
def accepted : Kind → Bool
  | .meaning => false
  | _ => true

/-- 文書での呼び名 -/
def label : Kind → String
  | .same => "同じ型"
  | .widen => "拡大"
  | .narrow => "縮小"
  | .signChange => "符号解釈の変化"
  | .toSigned => "符号なしから符号付き"
  | .meaning => "意味変化"

end Kind

/-- 整数どうしの組の分類（`char` は数値として扱わない） -/
def classifyInt (s d : IntTy) : Kind :=
  if s == d then .same
  else if s == .char || d == .char then .meaning
  else if s.signed == d.signed then
    if d.width > s.width then .widen else .narrow
  else if s.signed then
    -- 符号付きから符号なしへ
    if d.width ≥ s.width then .signChange else .narrow
  else
    -- 符号なしから符号付きへ
    if d.width > s.width then .widen else .toSigned

/-- 浮動小数どうしの組の分類（形式の幅だけで分ける） -/
def classifyFloat (s d : FloatTy) : Kind :=
  if s.fmt.width < d.fmt.width then .widen
  else if s.fmt.width > d.fmt.width then .narrow
  else .same

/-- 型の組の分類（分類表に行が無い組は `none`） -/
def classify : Ty → Ty → Option Kind
  | .int s, .int d => some (classifyInt s d)
  | .int s, .flt _ => some (if s == .char then .meaning else .widen)
  | .flt _, .int d => some (if d == .char then .meaning else .narrow)
  | .flt s, .flt d => some (classifyFloat s d)
  | .bool, .bool => some .same
  | .string, .string => some .same
  | .int s, .bool => if s == .char then none else some .meaning
  | .bool, .int d => if d == .char then none else some .meaning
  | .flt _, .bool => some .meaning
  | .bool, .flt _ => some .meaning
  | .int s, .string => if s == .char then none else some .meaning
  | .string, .int d => if d == .char then none else some .meaning
  | .flt _, .string => some .meaning
  | .string, .flt _ => some .meaning
  | .bool, .string => none
  | .string, .bool => none

/-- `as` を書かずに受理される組かどうか（分類表に行が無い組は、受理されるとは言えない） -/
def accepts (s d : Ty) : Bool :=
  match classify s d with
  | some k => k.accepted
  | none => false

/-- 整数の値を、型の幅のビット列にする -/
def bitsOf (t : IntTy) (v : Int) : BitVec t.width := BitVec.ofInt t.width v

/-- ビット列を、型の値として読む（符号付きの型は2の補数、符号なしの型は符号なしの数） -/
def valueOf (t : IntTy) (b : BitVec t.width) : Int := if t.signed then b.toInt else (b.toNat : Int)

/--
整数どうしの暗黙の変換の後のビット列。
同じ値に `as` を書いたときのビット列（`Spec.Int.cast`）と同じである。
-/
@[cm_spec] def intBits (srcSigned : Bool) (wd : Nat) (a : BitVec ws) : BitVec wd :=
  CmVerify.Spec.Int.cast srcSigned wd a

/-- 整数どうしの暗黙の変換の後の値（10.3節の2の補数ラップ） -/
def intToInt (src dst : IntTy) (v : Int) : Res Int :=
  { panic := false
    unspec := false
    val := valueOf dst (intBits src.signed dst.width (bitsOf src v)) }

/-- 整数から浮動小数への暗黙の変換の後のビット列（10.3節のsitofp相当。`as` と同じ） -/
def intToFloat (src : IntTy) (dst : FloatTy) (v : Int) : Res Nat := castFromInt src dst v

/-- 浮動小数から整数への暗黙の変換の後の値（10.3節のfptosi相当。`as` と同じ） -/
def floatToInt (src : FloatTy) (dst : IntTy) (bits : Nat) : Res Int := castToInt src dst bits

/-- 浮動小数どうしの暗黙の変換の後のビット列（10.3節のfptrunc相当と、値を変えない拡大。`as` と同じ） -/
def floatToFloat (src dst : FloatTy) (bits : Nat) : Res Nat := castFloat src dst bits

/-- 値enumの値を数値の型の位置に書いたときに、変換元として扱う型（10.16節の「`int` と互換」） -/
def enumSource : IntTy := .int

end CmVerify.Spec.Implicit
