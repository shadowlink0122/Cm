import CmVerify.Items.Cm.Conv06.Places

/-!
# CM-CONV-06 の検査の組み立て

- 宣言の初期化、実引数、`return` は、型の全ての組（12 × 12）で確かめる
- 他の場所は、分類ごとに選んだ代表の組で確かめる
- `isize` と `usize` は、どちらの場所も、代表の組で確かめる
- 検査は、形ごとに1つのプログラムにまとめる（型の全ての組で確かめる形は、変換元の型ごとに分ける）
- 今の `cm` でコンパイルできなくなる検査は、検査ごとに別のプログラムにする（同じプログラムの他の検査を巻き込まないため）
-/

namespace CmVerify.Items.Cm.Conv06

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Float (FloatTy)

/--
代表の型の組。

- 整数どうし
  - 拡大: `int→long`、`uint→long`、`short→int`
  - 縮小: `long→int`、`int→short`、`long→utiny`、`long→uint`
  - 符号解釈の変化: `int→uint`、`int→ulong`
  - 符号なしから符号付き: `uint→int`
- 整数から浮動小数: `int→double`、`long→float`、`uint→double`、`ulong→float`
- 浮動小数から整数: `double→int`、`float→long`、`double→uint`
- 浮動小数どうし: `float→double`、`double→float`、`float→udouble`
-/
def repPairs : List (NumTy × NumTy) := [
  (.int .int, .int .long), (.int .uint, .int .long), (.int .short, .int .int),
  (.int .long, .int .int), (.int .int, .int .short), (.int .long, .int .utiny), (.int .long, .int .uint),
  (.int .int, .int .uint), (.int .int, .int .ulong),
  (.int .uint, .int .int),
  (.int .int, .flt .double), (.int .long, .flt .float), (.int .uint, .flt .double), (.int .ulong, .flt .float),
  (.flt .double, .int .int), (.flt .float, .int .long), (.flt .double, .int .uint),
  (.flt .float, .flt .double), (.flt .double, .flt .float), (.flt .float, .flt .udouble) ]

-- 代表の組は、受理される分類の全てを含む
#guard [Implicit.Kind.widen, .narrow, .signChange, .toSigned].all fun k =>
  repPairs.any fun (s, d) => Implicit.classify s.spec d.spec == some k

/-- 宣言の初期化、実引数、`return` で確かめる、`isize` か `usize` を含む整数どうしの組 -/
def sizedIntPairs : List (IntTy × IntTy) := [
  (.isize, .int), (.int, .isize), (.isize, .long), (.long, .isize), (.isize, .usize), (.usize, .isize),
  (.usize, .ulong), (.ulong, .usize), (.usize, .uint), (.uint, .usize), (.usize, .int), (.int, .usize),
  (.isize, .short), (.usize, .utiny), (.tiny, .isize) ]

/-- 宣言の初期化、実引数、`return` で確かめる、`isize` か `usize` を含む組の全て（同じ型の組と、浮動小数との組を足す） -/
def sizedPairs : List (NumTy × NumTy) :=
  sizedIntPairs.map (fun (s, d) => (.int s, .int d)) ++
  [ (.int .isize, .int .isize), (.int .usize, .int .usize),
    (.int .isize, .flt .double), (.flt .double, .int .isize), (.int .usize, .flt .float), (.flt .float, .int .usize) ]

/-- 他の場所で確かめる、`isize` か `usize` を含む組（拡大、縮小、符号解釈の変化） -/
def sizedPlacePairs : List (NumTy × NumTy) := [(.int .int, .int .isize), (.int .isize, .int .int), (.int .int, .int .usize)]

/-- 続けて変換する形で確かめる組（符号だけが違う整数の型の間の変換と、符号付きから広い符号なしへの変換） -/
def chainPairs : List (NumTy × NumTy) := [
  (.int .int, .int .uint), (.int .uint, .int .int), (.int .long, .int .ulong), (.int .ulong, .int .long),
  (.int .tiny, .int .utiny), (.int .ushort, .int .short), (.int .int, .int .ulong) ]

/-- 複合代入で確かめる組 -/
def compoundPairs : List (NumTy × NumTy) :=
  [(.int .int, .int .long), (.int .long, .int .short), (.int .int, .flt .double), (.flt .double, .int .int)]

/-- 整数どうしの、幅が狭くなる組かどうか -/
def narrowsInt (s d : NumTy) : Bool :=
  match s, d with
  | .int st, .int dt => dt.width < st.width
  | _, _ => false

/-- 負の値を入れない浮動小数の型かどうか -/
def nonNegFloat : NumTy → Bool
  | .flt t => t.nonNeg
  | .int _ => false

/--
形と型の組を、検査に入れるかどうか。

- グローバル変数と `static` 変数（構造体のフィールドと配列の要素は除く）への、整数どうしの幅が狭くなる代入と初期化は外す
  - 今の `cm` は、変換元の幅のまま書き込むので、変数の外のメモリを壊す。壊れる場所は変数の配置で変わり、結果を固定できない
  - 同じ変換は、後ろに番兵を置いたグローバル変数の構造体のフィールドで確かめる（`global_field_assign`）
-/
def Shape.covers (sh : Shape) (s d : NumTy) : Bool :=
  if sh.tag == "global_assign" || sh.tag == "static_assign" || sh.tag == "static_init" then !narrowsInt s d
  else true

/--
今の `cm` でコンパイルできなくなる検査かどうか（検査ごとに別のプログラムにする）。

- 静的メソッドの第1引数とコンストラクタの実引数へ、浮動小数の値を整数の仮引数へ渡す組（LLVMの検証エラー）
- 関数ポインタの仮引数を経由した呼び出しへ、幅の違う整数を渡す組（LLVMの検証エラー）
- グローバル変数を、整数のリテラルで浮動小数の型に、小数のリテラルで整数の型に初期化する組（LLVMの検証エラーと、コンパイラの異常終了）
- 型引数に `ufloat` か `udouble` を明示したジェネリック関数へ、他の数値の型の値を渡す組（型エラー）
- ラムダの仮引数の型に `ufloat` か `udouble` を書く組（構文エラー）
-/
def Shape.breaks (sh : Shape) (s d : NumTy) : Bool :=
  let floatToInt := s.isFlt && !d.isFlt
  let widthDiffers :=
    match s, d with
    | .int st, .int dt => st.width != dt.width
    | _, _ => false
  if ["static_arg1", "ctor_arg1", "ctor_arg2", "ctor_expr"].contains sh.tag then floatToInt
  else if sh.tag == "fnptr_param_arg" then widthDiffers
  else if sh.tag == "global_init" then
    [((NumTy.int .int), (NumTy.flt .double)), (.int .long, .flt .float), (.flt .double, .int .int), (.flt .double, .int .uint)].contains (s, d)
  else if sh.tag == "generic_explicit" then nonNegFloat d && s != d
  else if sh.tag == "lambda_arg" then nonNegFloat d
  else false

/-- 形1つのまとまり（コンパイルできなくなる検査は、検査ごとに別のまとまりにする） -/
def shapeBatches (sh : Shape) (name : String) (pairs : List (NumTy × NumTy)) (level : Level) (seed : Nat) : List Batch :=
  let ok := pairs.filter fun (s, d) => sh.covers s d
  let together := ok.filter fun (s, d) => !sh.breaks s d
  let apart := ok.filter fun (s, d) => sh.breaks s d
  (if together.isEmpty then [] else
    [({ name, cases := together.flatMap fun (s, d) => sh.cases s d level seed } : Batch)]) ++
  apart.flatMap fun (s, d) => (sh.cases s d level seed).map fun c => ({ name := c.name, cases := [c] } : Batch)

/-- 型の全ての組で確かめる形のまとまり（変換元の型ごと） -/
def matrixBatches (level : Level) (seed : Nat) : List Batch :=
  matrixShapes.flatMap fun sh => NumTy.all.flatMap fun s =>
    shapeBatches sh s!"{sh.tag}-{s.name}" (NumTy.all.map fun d => (s, d)) level seed

/-- `isize` と `usize` のまとまり（使う場所の形ごと） -/
def sizedBatches (level : Level) (seed : Nat) : List Batch :=
  matrixShapes.flatMap (fun sh => shapeBatches sh s!"{sh.tag}-sized" sizedPairs level seed) ++
  placeShapes.flatMap fun sh => shapeBatches sh s!"{sh.tag}-sized" sizedPlacePairs level seed

/-- 代表の組で確かめる形のまとまり -/
def placeBatches (level : Level) (seed : Nat) : List Batch :=
  shapeBatches compoundShape compoundShape.tag compoundPairs level seed ++
  shapeBatches chainShape chainShape.tag chainPairs level seed ++
  placeShapes.flatMap fun sh => shapeBatches sh sh.tag repPairs level seed

end CmVerify.Items.Cm.Conv06
