import CmVerify.Spec.Float.Cast

/-!
# コンストラクタの呼び出しで呼ばれるコンストラクタと、実引数の検査の意味論

構造体に定義されたコンストラクタの一覧（それぞれの仮引数の型の並び）と、実引数の型の並びから、呼ばれるコンストラクタか、コンパイルエラーかを決める。
文書が定めている規則だけを書き、文書に規則が無い組は、結果を規定しない（`none`）。

根拠にした文書は次のとおりである。

- `docs/design/CANONICAL_SPEC.md` の3.1節
  - 「コンストラクタのみ `overload` キーワードによる多重定義が可能」
  - 例は、`self()`（「デフォルトコンストラクタ（overload不要）」）と、`overload self(int v)`（「追加コンストラクタ（overload必須）」）である
  - 「引数の数が同じで型だけが違うコンストラクタの多重定義…は未対応である」
  - 「多重定義は引数の数で区別するか、型ごとに別の名前の`static`メソッドで値を作る。」
- `docs/tutorials/ja/types/structs.md` の「コンストラクタ」
  - 「デフォルトコンストラクタ」: `self()` を持つ `Point` の `Point origin;` は「(0, 0)で初期化」である
  - 「引数付きコンストラクタ」: `Point p1;` は「デフォルト: (0, 0)」、`Point p2(10, 20);` は「引数付き: (10, 20)」である
  - 「複数のコンストラクタ」: `Rectangle r1;` は「1x1」、`Rectangle r2(5);` は「5x5」、`Rectangle r3(3, 4);` は「3x4」である
  - 「複数のコンストラクタは引数の数で区別します。」
  - `self(long n)` を持つ `Value` の `Value a(5);` で、`a.number` は `5` と出力される
- `docs/tutorials/ja/types/generics.md` の「ジェネリックコレクションのRAII」
  - 「初期化子なしの宣言（`Vector<int> v;`）でも、引数なしコンストラクタ`self()`が暗黙に呼ばれます」
  - 「括弧形（`Vector<int> v();`）と同じ結果になります。」
- `docs/design/CANONICAL_SPEC.md` の10.6節
  - 「初期化子なしで宣言されたローカル変数は型ごとのゼロ値で初期化される」
  - 「構造体・ユニオン・固定長配列はフィールド/要素が再帰的にゼロ初期化され」
  - ジェネリック関数とジェネリックimplのメソッドの中で、型パラメータ `T` そのものを型にした、初期化子の無い宣言（`T z;`）は、「`T`が引数なしコンストラクタを持つ構造体であってもコンストラクタは呼ばれない」
- `docs/tutorials/ja/types/ownership.md` の「代入による旧値の破棄」
  - 「初期化子なしで宣言した変数やフィールドはゼロ値を保持しており」
  - コンストラクタが `self(int id)` だけの `Res` の `Res c;` に「ゼロ値（id=0）」の注釈がある
- `docs/design/CANONICAL_SPEC.md` の10.3節
  - 数値の変換の表の「拡大（値を保存）」の行: `int→long`、`short→int`、`uint→long`、`int→float/double`、`float→double` は「暗黙可・無診断」である
  - 「意味変化」の行: `int↔char`、`int↔bool`、`数値↔string` は「`as`必須（従来どおり型エラー）」である
  - 「宛先に適合するリテラル（`short s = 5;`・`uint u = 7;`・`float f = 2.5;`・`ulong u = 0xFFFFFFFFFFFFFFFF;`）は縮小・符号変化に該当しても診断しない」
  - 変換の入る文脈に「引数」が挙がっている
- `docs/design/CANONICAL_SPEC.md` の10.16節
  - ペイロード付きenumのユニットバリアントは、「`int`の変数や引数へ渡すと、型不一致のコンパイルエラーになる」

規則は次のとおりである。

1. 構造体の型を書いた、初期化子の無い宣言 `T x;` は、引数なしのコンストラクタがあれば、それを呼ぶ。無ければ、全てのフィールドがゼロ値になる
2. 型パラメータそのものを型にした宣言（ジェネリック関数の中の `T z;`）は、引数なしのコンストラクタがあっても、コンストラクタを呼ばず、ゼロ値になる（10.6節）
3. 実引数を書いた呼び出し（`T x(args);` と、式の形の `T(args)`）は、実引数の個数と仮引数の個数が同じコンストラクタを呼ぶ
4. 個数の合うコンストラクタが無い呼び出しは、コンパイルエラーになる
5. 個数の合うコンストラクタの仮引数の型と、実引数の型が合わない呼び出しは、コンパイルエラーになる
6. 型が同じ実引数と、10.3節の表の「拡大（値を保存）」の行に書かれた組の実引数は、値を変えずに仮引数へ入る

仕様に明記が無く、次のように決めた（人が確認する点）。

- 個数の合うコンストラクタが無い呼び出し
  - 「引数の数で区別します」は、個数の合うコンストラクタが呼ばれることを定めている
  - 個数の合うコンストラクタが無いときの結果を、直接に書いた文は無い
  - 呼ぶコンストラクタが決まらないので、コンパイルエラーとした
- 実引数の型の検査
  - コンストラクタの実引数を名指しして、型の検査を定めた文は無い
  - 10.3節が変換の入る文脈に「引数」を挙げていること、10.16節が「変数や引数」への型不一致をコンパイルエラーとしていること、設計文書 `docs/design/v0.18.0/lean-backend-verification.md` の「使う場所の一覧」に「静的メソッドとコンストラクタの実引数」があることから、関数の実引数と同じ規則が当たるとした
- 型エラーになる組
  - 10.3節の「意味変化」の行に書かれたとおりの組（`int` と `char`、`int` と `bool`、数値と `string`）と、10.16節の組（`int` の仮引数へ、ペイロード付きenumの値）だけを、型エラーとした
  - 「数値」は、`char` を除く整数の8つの型と、浮動小数の4つの型とした
- 式の形の `T(args)`
  - 式の形を説明した節は無い
  - `docs/tutorials/ja/types/ownership.md` が「コンストラクタ呼び出しやメソッドの戻り値など、コピー元が残らない一時値」と書いているので、`T x(args);` と同じコンストラクタを同じ実引数で呼んで作った値になる式とした

次の組は、結果を規定しない（`none`）。

- コンストラクタを持たない構造体への、実引数を書いた呼び出し
  - `docs/tutorials/ja/basics/pointers.md` と `docs/tutorials/ja/compiler/wasm/index.md` に、コンストラクタの無い `Point` へ `Point pt = Point(10, 20);` と書く例があり、「引数の数で区別します」と合わない
- 引数なしのコンストラクタが無い構造体への、括弧だけの呼び出し（`T x();`、`T()`）
  - 個数の規則ではコンパイルエラーになり、「括弧形…と同じ結果」を広げるとゼロ値になる
- 個数が同じコンストラクタが2つ以上ある構造体の、その個数の呼び出し（3.1節が未対応としている）
- 上に書いた組のほかの、型の違う実引数（「拡大」の行に書かれていない数値の組、配列、スライス、ポインタ、インターフェース、ユニオンが関わる組など）
  - 数値の暗黙の変換の分類と値、配列からスライスへの変換などは、別の検証項目が扱う
-/

namespace CmVerify.Spec.Construct

open CmVerify.Spec
open CmVerify.Spec.Float (FloatTy)

/-- 仮引数と実引数の型 -/
inductive Ty where
  /-- 整数の型（`char` は `IntTy.char`） -/
  | int (t : IntTy)
  /-- 浮動小数の型 -/
  | float (t : FloatTy)
  /-- `bool` -/
  | bool
  /-- `string` -/
  | string
  /-- 構造体（名前で区別する） -/
  | record (name : String)
  /-- ペイロード付きenum（名前で区別する） -/
  | tagged (name : String)
  /-- そのほかの型（配列、スライス、ポインタ、値enumなど。型の表記で区別する） -/
  | other (text : String)
  deriving Repr, DecidableEq, BEq

namespace Ty

/-- 数値の型かどうか（`char` を除く整数の8つの型と、浮動小数の4つの型） -/
def isNumber : Ty → Bool
  | .int t => t != .char
  | .float _ => true
  | _ => false

end Ty

/-- 実引数の型が、仮引数の型に合うかどうか -/
inductive Fit where
  /-- 同じ型（実引数の値が、そのまま仮引数に入る） -/
  | same
  /-- 10.3節の表の「拡大（値を保存）」の行に書かれた組（実引数の値が、値を変えずに仮引数に入る） -/
  | widen
  /-- 型エラー -/
  | mismatch
  deriving Repr, DecidableEq, BEq

/-- 10.3節の表の「拡大（値を保存）」の行に、例として書かれた組（仮引数の型、実引数の型） -/
def widenPairs : List (Ty × Ty) := [
  (.int .long, .int .int),
  (.int .int, .int .short),
  (.int .long, .int .uint),
  (.float .float, .int .int),
  (.float .double, .int .int),
  (.float .double, .float .float) ]

/-- 10.3節の表の「意味変化」の行に書かれた組かどうか（`int` と `char`、`int` と `bool`、数値と `string`） -/
def meaningChange (a b : Ty) : Bool :=
  (a == .int .int && b == .int .char) || (a == .int .char && b == .int .int) ||
  (a == .int .int && b == .bool) || (a == .bool && b == .int .int) ||
  (a.isNumber && b == .string) || (a == .string && b.isNumber)

/--
実引数の型 `arg` が、仮引数の型 `param` に合うかどうか。
文書に規則が無い組は `none` にする。
-/
def fit (param arg : Ty) : Option Fit :=
  if param == arg then some .same
  else if widenPairs.contains (param, arg) then some .widen
  else if meaningChange param arg then some .mismatch
  else
    match param, arg with
    -- 10.16節: ペイロード付きenumの値を `int` の引数へ渡すと、型不一致のコンパイルエラーになる
    | .int .int, .tagged _ => some .mismatch
    | _, _ => none

/--
整数のリテラル（符号の無い数値 `v`）を実引数に書いたときの、実引数の型。

- 仮引数が整数の型で、値がその型に収まるときは、仮引数の型の値として扱う（10.3節の「宛先に適合するリテラル」）
- それ以外で、値が `int` に収まるときは、`int` の値として扱う
- どちらでもないときは、規定しない
-/
def intLitTy (param : Ty) (v : Nat) : Option Ty :=
  let asInt : Option Ty := if (v : Int) ≤ IntTy.int.maxVal then some (.int .int) else none
  match param with
  | .int t => if t != .char && (v : Int) ≤ t.maxVal then some param else asInt
  | _ => asInt

/--
小数のリテラルを実引数に書いたときの、実引数の型。
仮引数が浮動小数の型のときは、仮引数の型の値として扱う（10.3節の「宛先に適合するリテラル」の `float f = 2.5;`）。
それ以外は、`double` の値として扱う。
-/
def floatLitTy (param : Ty) : Ty :=
  match param with
  | .float _ => param
  | _ => .float .double

/-- 構造体に定義されたコンストラクタの一覧（定義の順。それぞれ、仮引数の型の並び） -/
abbrev Ctors := List (List Ty)

/-- コンストラクタの呼び出しの結果 -/
inductive Outcome where
  /-- 定義の順で `index` 番目（`0` から数える）のコンストラクタが呼ばれる -/
  | calls (index : Nat)
  /-- コンストラクタは呼ばれず、全てのフィールドがゼロ値になる -/
  | zero
  /-- コンパイルエラー -/
  | reject
  deriving Repr, DecidableEq, BEq

/-- 仮引数の個数が `n` のコンストラクタ（定義の順の番号と、仮引数の型の並び） -/
def withArity (ctors : Ctors) (n : Nat) : List (Nat × List Ty) :=
  (ctors.zipIdx.filter (·.1.length == n)).map fun (ps, i) => (i, ps)

/--
初期化子の無い宣言 `T x;` の結果。
引数なしのコンストラクタがあれば、それを呼ぶ。
無ければ、ゼロ値になる。
-/
def bare (ctors : Ctors) : Option Outcome :=
  match withArity ctors 0 with
  | [] => some .zero
  | [(i, _)] => some (.calls i)
  | _ => none

/--
ジェネリック関数とジェネリックimplのメソッドの中で、型パラメータそのものを型にした、初期化子の無い宣言 `T z;` の結果。
`ctors` は、型パラメータに当てはめた構造体のコンストラクタの一覧である。
10.6節が「`T`が引数なしコンストラクタを持つ構造体であってもコンストラクタは呼ばれない」と定めているので、コンストラクタの一覧によらず、ゼロ値になる。
-/
def bareParam (_ : Ctors) : Outcome := .zero

/-- 仮引数の型の並びと、実引数の型の並び（個数は同じ）の、それぞれの組の合い方 -/
def fits (params args : List Ty) : List (Option Fit) := (params.zip args).map fun (p, a) => fit p a

/--
実引数を書いた呼び出し（`T x(args);` と、式の形の `T(args)`）の結果。
`args` は、実引数の型の並びである。
文書に規則が無い呼び出しは `none` にする。
-/
def call (ctors : Ctors) (args : List Ty) : Option Outcome :=
  if ctors.isEmpty then none
  else
    match withArity ctors args.length with
    | [] => if args.isEmpty then none else some .reject
    | [(i, ps)] =>
      let fs := fits ps args
      if fs.contains (some .mismatch) then some .reject
      else if fs.all (·.isSome) then some (.calls i)
      else none
    | _ => none

/--
整数どうしの「拡大」の変換の後の値。
`v` は、変換元の型 `src` の値である（元の型が符号付きなら符号拡張、符号なしならゼロ拡張）。
-/
def widenInt (src dst : IntTy) (v : Int) : Int :=
  let b := CmVerify.Spec.Int.cast src.signed dst.width (BitVec.ofInt src.width v)
  if dst.signed then b.toInt else (b.toNat : Int)

end CmVerify.Spec.Construct
