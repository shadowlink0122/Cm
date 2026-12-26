import CmVerify.Spec.Float.Cast

/-!
# 値からユニオンへの変換の意味論

ユニオン（`typedef Value = string | int | bool;` の形の型と、型の位置へ直接書いた `int | null` の形の型）へ値を入れたときに、どの変種が有効になり、どの値が入るかを書く。
有効な変種を調べる `is` と、変種の値を取り出す `as` の結果も書く。

- ユニオンの型は、変種の型を宣言に書いた順に並べたもの（`UnionTy`）で表す
- ユニオンの値は、有効な変種の番号と、その変種の型の値の組（`Value`）で表す
- 値をユニオンへ入れる変換は `wrap` で、結果を規定しない組は `none` になる

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/types/typedef.md` の「ユニオン型」
  - 「`typedef` で複数の型を `|` で結合すると、**ユニオン型**を定義できます。」「ユニオン型は、異なる型の値を一つの変数に格納できる型です。」
  - 例: `typedef Value = string | int | bool;` の `Value v1 = "hello" as Value;`、`Value v2 = 42 as Value;`、`Value v3 = true as Value;` を、`v1 as string`、`v2 as int`、`v3 as bool` で取り出すと `s=hello, n=42, b=true` になる
  - 「値をユニオン型に格納するには `as Value`、取り出すには `as string` のようにキャストします。取り出し時はタグ検査が行われ、アクティブな変種と異なる型で取り出すと実行時パニックになります。」
  - 「ユニオン型の関数引数へは変種の値を直接渡せます（`take_union(9)`。v0.17.0で`as`不要に）。」
  - 「`null` を変種に持つユニオン（`int | null`）は `null as NU` で構築し `n is null` で判別できます。固定長配列をスライス変種（`int[]`）へ格納すると自動でスライスへ実体化されます」
- `docs/tutorials/ja/types/typedef.md` の「実行時型判別: `is` 演算子とmatch型パターン」
  - 例: `typedef Value = int | string;` の `Value v = 42;` は `v is int` が真で、`v as int` は `42` になる。続けて `v = "hello";` を実行すると、`v is string` が `true` になる
  - 「`is` の対象型はユニオンの変種のいずれかである必要があります（変種にない型はコンパイルエラー）。」
- `docs/tutorials/ja/types/typedef.md` の「インラインユニオン型」
  - 例: `int | null a = null;`、`int | string | null c = null;`
- `docs/tutorials/ja/types/enums.md` の「ユニオン型配列によるタプル風パターン」
  - 例: `typedef Value = int | long;` の `point[0] = 10 as Value;` を `pt[0] as int` で取り出すと `10` になる（`int` の値は、`long` の変種があっても `int` の変種へ入る）
  - 「ユニオン型の値は `as` キャストで代入・取り出しを行います。」
- `docs/design/CANONICAL_SPEC.md` の10.3節
  - `int→long`、`short→int`、`uint→long`、`int→float/double`、`float→double` は「拡大（値を保存）」で、「暗黙可・無診断」である
  - `int↔char`、`int↔bool`、`数値↔string` は「意味変化」で、「`as`必須」である
  - 「整数同士の幅違いは従来どおりコード生成の幅合わせ（2の補数ラップ）による。」
- `docs/design/CANONICAL_SPEC.md` の10.8節
  - `char` は符号なし8ビットである
- `docs/tutorials/ja/basics/variables.md` の「よくある間違い」
  - 「型の不一致」の例: `int x = "Hello";  // エラー: 型が一致しない`
- `docs/design/CANONICAL_SPEC.md` の10.18節
  - 「同一インターフェースへの`as`と、そのインターフェースを変種に持つユニオンへの`as`は受理する。」
- `docs/architecture/types/union-types.md`（構成の文書。補助の根拠）
  - 「タグは変種リスト内のインデックス（`int | string`なら int=0、string=1）である。」
  - 構築は「ソースのHIR型を変種リストと照合してタグ値を決め（kind一致、構造体は名前も一致…）」る
  - 「nullリテラル（Void型）は`Null`変種を持つユニオンにのみ代入できる」

規則は次のとおりである。

1. 値の型と同じ型の変種があれば、その変種が有効になり、値はそのまま入る（構造体、enum、インターフェースは、名前が同じときに同じ型である）
2. 規則1に当たらず、値が固定長の配列で、要素の型が同じスライスの変種がちょうど1つあれば、その変種が有効になり、配列の要素を同じ順に持つスライスが入る
3. 規則1に当たらず、値が数値で、数値の変種がちょうど1つあり、値の型からその変種の型への変換が10.3節の「拡大（値を保存）」であれば、その変種が有効になり、変換した値が入る
4. `x is T` は、`T` と同じ型の変種が有効なときに真になる
5. `x as T` は、`T` と同じ型の変種が有効なときに、その変種の値になり、有効でないときは実行時パニックになる
6. `as` を書かない格納は、次の値では型エラーになる（`refuses`）
   - `null` の変種を持たないユニオンへ入れる `null`（構成の文書）
   - 値の型と同じ型の変種が無く、どの変種の型への変換も、10.3節の「意味変化」（`as` が必須で、書かなければ型エラー）に当たる値

仕様に明記が無く、次のように決めた（人が確認する点）。

- 規則3（型が完全には一致しない数値の値の扱い）
  - チュートリアルは「変種の値を直接渡せます」と書くだけで、変種と型が完全には一致しない値を定めていない
  - 10.3節が暗黙に受理する「拡大」の変換を、ただ1つの数値の変種への変換として当てはめた（`long | string` へ入れた `int` の `-7` は、`long` の `-7` になる）
  - 別の読み方は、「変種と型が一致しない値は、コンパイルエラーが正しい」である（この読み方では、規則3に当たる検査は、どれもコンパイルエラーを期待する検査に変わる）
- 規則3に当たらない数値の値は、規定しない（`none`）
  - 数値の変種が2つ以上あり、どれとも型が一致しない値（`float | double` へ入れた `int`、`tiny | long` へ入れた `int`）
  - ただ1つの数値の変種への変換が、10.3節の「縮小」か「符号解釈の変化」に当たる値（`int | string` へ入れた `long`、`ulong | string` へ入れた `int`）
  - `ufloat` と `udouble` の変種への変換
- `as` を書いた格納（`v as U`）と、書かない格納（`U u = v;`、実引数、`return` など）は、同じ結果になるとした（チュートリアルの例は、初期化と代入と実引数が `as` を書かない形で、それ以外の場所は `as` を書いた形である）
- どの変種とも型が一致せず、規則2と規則3にも当たらない値（`int | string` へ入れた `bool`、`null` の変種が無いユニオンへ入れた `null`、変種に無い構造体）は、入る値を規定しない（`none`）
  - `as` を書かない形のうち、規則6に当たる組は、型エラーになるとした（`null` は構成の文書の文から、それ以外は10.3節の「意味変化」の行から読んだ）
  - 規則6は、10.3節の表の `int↔char`、`int↔bool`、`数値↔string` を、整数の8つの型と浮動小数の型の全てに当てはめた（表は `int` を例に書いている。検査に使うのは、`int` と `string` の値だけである）
  - 規則6に当たらない組（`int | string` へ入れた `bool` は、`bool` から `string` への変換が10.3節の表に無い。変種に無い構造体）は、型エラーになるかどうかも規定しない
  - `as` を書いた形（`true as U`、`null as U`）を定めた文は無い（規定しない）
- 同じ型の変種を2つ以上書いたユニオンは、先に書いた変種だけを使う（その形のユニオンは、検査しない）
- 変種の番号は、宣言に書いた順に0から数える（構成の文書による。プログラムから観測できるのは、`is` と `as` の結果だけである）
- `x as T` で、`T` が変種に無いときは、規定しない（`none`）
- ユニオンを変種に持つユニオンへ、内側のユニオンの変種の値を直接入れる変換は、規則に無い（`none`。内側のユニオンの値を入れる形は、規則1に当たる）
- インターフェースを変種に持つユニオンへ、そのインターフェースを実装した構造体の値を直接入れる変換は、規則に無い（`none`。10.18節が定めているのは、インターフェース値を入れる形である）
-/

namespace CmVerify.Spec.Union

open CmVerify.Spec.Float (FloatTy)

/-- 変種に書ける型と、ユニオンへ入れる値の型 -/
inductive Ty where
  /-- 整数の8つの型と `char` -/
  | int (t : IntTy)
  /-- `bool` -/
  | bool
  /-- 浮動小数の型 -/
  | float (t : FloatTy)
  /-- `string` -/
  | text
  /-- `null` -/
  | null
  /-- 構造体（名前で区別する） -/
  | record (name : String)
  /-- enum（名前で区別する） -/
  | choice (name : String)
  /-- インターフェース（名前で区別する） -/
  | face (name : String)
  /-- スライス -/
  | slice (elem : Ty)
  /-- 固定長の配列 -/
  | array (elem : Ty) (len : Nat)
  /-- ポインタ -/
  | pointer (to : Ty)
  deriving Repr, BEq, Inhabited

namespace Ty

/-- 数値の型かどうか（10.3節。`char` と `bool` は、数値の型ではない） -/
@[cm_spec] def numeric : Ty → Bool
  | .int t => t != .char
  | .float _ => true
  | _ => false

/--
型 `src` から型 `dst` への変換が、10.3節の「拡大（値を保存）」に当たるかどうか。

- 整数から整数は、変換元の型の全ての値が、変換先の型の範囲に収まる組（`int→long`、`short→int`、`uint→long`）
- 整数から `float` と `double`（`int→float/double`）
- `float` から `double`
-/
@[cm_spec] def widens (src dst : Ty) : Bool :=
  match src, dst with
  | .int s, .int d =>
    s != .char && d != .char && s != d && decide (d.minVal ≤ s.minVal) && decide (s.maxVal ≤ d.maxVal)
  | .int s, .float d => s != .char && !d.nonNeg
  | .float .float, .float .double => true
  | _, _ => false

end Ty

/-- 変種の値と、ユニオンへ入れる値 -/
inductive Val where
  /-- 整数と `char` の値（値は、型の範囲の中にある） -/
  | int (t : IntTy) (v : Int)
  /-- `bool` の値 -/
  | bool (b : Bool)
  /-- 浮動小数の値（型の形式のビット列） -/
  | float (t : FloatTy) (bits : Nat)
  /-- `string` の値 -/
  | text (s : String)
  /-- `null` -/
  | null
  /-- 構造体の値（フィールドの値を、宣言の順に並べたもの） -/
  | record (name : String) (fields : List Val)
  /-- enumの値（バリアントの番号と、ペイロード） -/
  | choice (name : String) (arm : Nat) (payload : List Val)
  /-- インターフェース値（包んでいる構造体の値） -/
  | face (name : String) (inner : Val)
  /-- スライスの値 -/
  | slice (elem : Ty) (items : List Val)
  /-- 固定長の配列の値 -/
  | array (elem : Ty) (items : List Val)
  /-- ポインタの値（指す先の番号。同じ番号は、同じ場所である） -/
  | pointer (to : Ty) (cell : Nat)
  deriving Repr, BEq, Inhabited

/-- 値の型 -/
@[cm_spec] def Val.ty : Val → Ty
  | .int t _ => .int t
  | .bool _ => .bool
  | .float t _ => .float t
  | .text _ => .text
  | .null => .null
  | .record n _ => .record n
  | .choice n _ _ => .choice n
  | .face n _ => .face n
  | .slice e _ => .slice e
  | .array e xs => .array e xs.length
  | .pointer t _ => .pointer t

/-- ユニオンの型（変種の型を、宣言に書いた順に並べたもの） -/
structure UnionTy where
  arms : List Ty
  deriving Repr, BEq, Inhabited

/-- ユニオンの値 -/
structure Value where
  /-- 有効な変種の番号（宣言に書いた順に、0から数える） -/
  tag : Nat
  /-- 有効な変種の値 -/
  payload : Val
  deriving Repr, BEq, Inhabited

namespace UnionTy

/-- 型 `t` と同じ型の変種の番号（同じ型の変種が2つ以上あれば、先に書いた方） -/
@[cm_spec] def find (u : UnionTy) (t : Ty) : Option Nat := u.arms.findIdx? (· == t)

/-- 条件に合う変種の番号の全て -/
@[cm_spec] def armsWhere (u : UnionTy) (p : Ty → Bool) : List Nat :=
  (List.range u.arms.length).filter fun i => (u.arms[i]?.map p).getD false

/-- 数値の変種の番号の全て -/
@[cm_spec] def numericArms (u : UnionTy) : List Nat := u.armsWhere Ty.numeric

/-- 要素の型が `e` のスライスの変種の番号の全て -/
@[cm_spec] def sliceArms (u : UnionTy) (e : Ty) : List Nat := u.armsWhere (· == .slice e)

end UnionTy

/-- 整数の型 `t` の幅のビット列を、その型の値として読む -/
@[cm_spec] def intOf (t : IntTy) (b : BitVec t.width) : Int := if t.signed then b.toInt else b.toNat

/--
数値の値を、数値の型 `dst` へ、10.3節の「拡大（値を保存）」の変換で変える。
拡大に当たらない組は、規定しない（`none`）。

- 整数から整数は、`CmVerify.Spec.Int.cast`（符号付きの型は符号拡張、符号なしの型はゼロ拡張）
- 整数から浮動小数は、`CmVerify.Spec.Float.castFromInt`（変換先の形式へ丸める）
- `float` から `double` は、`CmVerify.Spec.Float.castFloat`（値を変えない）
-/
@[cm_spec] def widen (dst : Ty) (v : Val) : Option Val :=
  if !Ty.widens v.ty dst then none
  else
    match v, dst with
    | .int s x, .int d =>
      some (.int d (intOf d (CmVerify.Spec.Int.cast s.signed d.width (BitVec.ofInt s.width x))))
    | .int s x, .float d => some (.float d (Float.castFromInt s d x).val)
    | .float .float bits, .float .double => some (.float .double (Float.castFloat .float .double bits).val)
    | _, _ => none

/--
値をユニオンへ入れる（`v as U` と、ユニオンの型が期待される場所へ書いた `v`）。

1. 値の型と同じ型の変種があれば、その変種が有効になり、値はそのまま入る
2. 無ければ、値が固定長の配列で、要素の型が同じスライスの変種がちょうど1つあれば、その変種が有効になり、配列の要素を同じ順に持つスライスが入る
3. 無ければ、値が数値で、数値の変種がちょうど1つあり、その変種の型への変換が「拡大」であれば、その変種が有効になり、変換した値が入る
4. どれにも当たらなければ、規定しない（`none`）
-/
@[cm_spec] def wrap (u : UnionTy) (v : Val) : Option Value :=
  match u.find v.ty with
  | some i => some { tag := i, payload := v }
  | none =>
    match v with
    | .array e xs =>
      match u.sliceArms e with
      | [i] => some { tag := i, payload := .slice e xs }
      | _ => none
    | _ =>
      match u.numericArms with
      | [i] => (u.arms[i]?.bind fun t => widen t v).map fun w => { tag := i, payload := w }
      | _ => none

/--
型 `src` から型 `dst` への変換が、10.3節の「意味変化」（`as` が必須で、書かなければ型エラー）に当たるかどうか。

- 整数と `char`（`int↔char`）
- 整数と `bool`（`int↔bool`）
- 数値と `string`（`数値↔string`）
-/
@[cm_spec] def Ty.changesMeaning (src dst : Ty) : Bool :=
  match src, dst with
  | .int a, .int b => (a == .char) != (b == .char)
  | .int a, .bool => a != .char
  | .bool, .int b => b != .char
  | .int a, .text => a != .char
  | .text, .int b => b != .char
  | .float _, .text => true
  | .text, .float _ => true
  | _, _ => false

/--
`as` を書かない格納（ユニオンの型が期待される場所へ書いた、型 `t` の値）が、型エラーになると文書から決まるかどうか。

- `null` は、`null` の変種を持つユニオンにだけ入れられる
- 値の型と同じ型の変種が無く、どの変種の型への変換も「意味変化」に当たる値は、入れられない
-/
@[cm_spec] def refuses (u : UnionTy) (t : Ty) : Bool :=
  (u.find t).isNone &&
    (t == .null || (!u.arms.isEmpty && u.arms.all fun a => Ty.changesMeaning t a))

/-- 有効な変種の型 -/
@[cm_spec] def active (u : UnionTy) (x : Value) : Option Ty := u.arms[x.tag]?

/-- 値が、ユニオンの型に合っているかどうか（番号が変種の数より小さく、中身の型が、その変種の型と同じ） -/
@[cm_spec] def fits (u : UnionTy) (x : Value) : Bool := active u x == some x.payload.ty

/-- `x is T`。`T` が変種に無ければ、コンパイルエラーである（`none`） -/
@[cm_spec] def holds (u : UnionTy) (x : Value) (t : Ty) : Option Bool :=
  (u.find t).map fun i => i == x.tag

/-- 変種を取り出した結果 -/
inductive Taken where
  /-- 有効な変種の値 -/
  | value (v : Val)
  /-- 実行時パニック（有効でない変種を取り出した） -/
  | panic
  deriving Repr, BEq, Inhabited

/-- `x as T`。`T` が変種に無ければ、規定しない（`none`） -/
@[cm_spec] def take (u : UnionTy) (x : Value) (t : Ty) : Option Taken :=
  (u.find t).map fun i => if i == x.tag then .value x.payload else .panic

end CmVerify.Spec.Union
