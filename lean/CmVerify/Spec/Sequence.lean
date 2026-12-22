import CmVerify.Spec.Int

/-!
# 配列とスライスの `==` と `!=` の意味論

固定長の配列どうしと、スライスどうしの `==` と `!=` の値を書く。
配列とスライスの値は、要素の並び（Leanの `List`）で表し、並びが等しいかどうかを、要素どうしの比較から決める。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/advanced/slices.md` の「スライスの比較」
  - 「数値や `string` を要素とするスライスどうしの `==` / `!=` は、長さと各要素の内容で比較します。」
  - 「空スライスどうしは、作り方（空リテラル、高階関数の結果、`pop()` で空になったものなど）に依らず全バックエンドで等しくなります。」
  - 例: `int[] a = [1, 2, 3]; int[] b = [1, 2, 3]; int[] c = [1, 2];` のとき、`{a == b} {a == c} {a != c}` は `true false true` である
- `docs/tutorials/ja/advanced/with-keyword.md` の「Eq - 等価比較」
  - 「固定長1次元配列フィールドは要素ごとに比較されます」
  - 「動的スライスのフィールド（`int[]` など）は、長さが同じで全ての要素が等しいときに等しくなります」
  - 「要素は要素型の `==` で比べるため、`string` の要素は文字列の内容で比較されます。」
  - 例の注釈「true（全フィールドの比較）」「false（!= は == から自動導出）」
- `docs/design/CANONICAL_SPEC.md` の10.7節
  - 構造体どうしの `==` と `!=` は `Eq` の実装が要る
  - 「`string`のペイロードはポインタではなく内容で比較する」
  - 「浮動小数のペイロード（`NaN`同士、`0.0`と`-0.0`）と、`string`を要素とする動的スライスのペイロードは、LLVM系がバイト列の一致で、jsが値の一致で判定するため結果が分かれる（未解決の差異であり、この2つの場合の結果は規定しない）」
  - 組込みの比較がインターフェース値へ到達する値の `==` と `!=` はコンパイルエラーになり、その例に「インターフェース値を要素に持つ配列とスライス」が挙がっている
- `docs/design/CANONICAL_SPEC.md` の10.8節
  - `char` は符号なし8ビットである
- `docs/design/v0.18.1/lean-backend-verification.md` の「先に決める仕様」
  - 規則がまだ無い動作として、「浮動小数の配列とスライスの `==` でのNaNと `-0.0`（今のLLVM系はバイト列、jsは値で比べる）」が挙がっている

規則は次のとおりである。

1. スライスどうしの `a == b` は、長さが同じで、対応する位置の要素が全て等しいときに真になる（空のスライスどうしは等しい）
2. 固定長の配列どうしの `a == b` は、対応する位置の要素が全て等しいときに真になる（同じ型の配列は長さが同じなので、規則1と同じ形になる）
3. `a != b` は、`a == b` の否定である
4. 要素どうしは、要素の型の `==` で比べる
   - 整数、`char`、`bool` は、値が同じときに等しい
   - `string` は、内容が同じときに等しい（作り方によらない）
   - 浮動小数は、値が同じときに等しい（`NaN` どうしと、`0.0` と `-0.0` の組は、結果を規定しない）

仕様に明記が無く、次のように決めた（人が確認する点）。

- 固定長の配列どうしの `==`
  - 固定長の配列どうしの `==` を直接に定めた文は無い（`docs/tutorials/ja/basics/arrays.md` に比較の説明は無い）
  - `with-keyword.md` の「固定長1次元配列フィールドは要素ごとに比較されます」と、10.7節が組込みの比較の届く先に「インターフェース値を要素に持つ配列とスライス」を挙げていることから、スライスと同じ規則とした
- `!=` の値
  - チュートリアルの例（`{a != c}` が `true`）と `with-keyword.md` の注釈から、`==` の否定とした
- `bool` と `char` の要素
  - 「スライスの比較」の文は「数値や `string`」としか書いていない
  - `with-keyword.md` の「要素は要素型の `==` で比べる」と同じく、値が同じときに等しいとした
- 浮動小数の要素
  - 10.7節の「規定しない」は、enumのペイロードについての文である
  - 配列とスライスの要素も、同じ仕組み（バイトの並びの一致か、値の一致か）で結果が分かれ、設計文書の「先に決める仕様」にも挙がっているので、`NaN` どうしの組と、`0.0` と `-0.0` の組の結果は規定しないとした
  - `NaN` どうしの組は、ビット列が同じでも違っても、規定しないとした（10.7節は「`NaN`同士」としか書いていない）
  - `NaN` と、`NaN` でない値の組は、等しくないとした（値で比べても、バイトの並びで比べても等しくない）
  - それ以外の値（無限大と非正規化数を含む）は、ビット列が同じときに等しいとした（`NaN` と零を除けば、値が同じこととビット列が同じことは一致する）
- 結果を規定しない要素の組を含む並び
  - 長さが違うか、等しくない要素の組が他にあれば、等しくないとした
  - それ以外は、並びの比較の結果も規定しないとした
- 構造体の要素
  - 構造体を要素とする配列とスライスの `==` を定めた文は無い
  - `with Eq` を付けた、整数のフィールドだけの構造体は、全てのフィールドが等しいときに等しいとした（要素の `==` を使う読み方でも、フィールドの値を順に比べる読み方でも、同じ結果になる）
  - 利用者が `operator ==` を定義した構造体、`Eq` の無い構造体、`string` や浮動小数のフィールドを持つ構造体は、扱わない
- 入れ子のスライス、多次元の配列、enumの要素、ポインタの要素、型の違う配列やスライスどうしの比較は、規則を定めた文が無いので、扱わない
-/

namespace CmVerify.Spec.Sequence

open CmVerify.Spec

/-- 結果が決まる比較 -/
@[cm_spec] def decided (b : Bool) : Res Bool := { panic := false, unspec := false, val := b }

/-- 結果を規定しない比較 -/
@[cm_spec] def undecided : Res Bool := { panic := false, unspec := true, val := false }

/--
要素の並びどうしの `==`（規則1と規則2）。

- 長さが違えば、等しくない
- 長さが同じなら、対応する位置の要素を `elem` で比べ、等しくない組が1つでもあれば、等しくない
- 等しくない組が無く、結果を規定しない組があれば、並びの比較の結果も規定しない
- 全ての組が等しければ、等しい（空の並びどうしは等しい）
-/
@[cm_spec] def eq (elem : α → α → Res Bool) (xs ys : List α) : Res Bool :=
  if xs.length != ys.length then decided false
  else
    let rs := List.zipWith elem xs ys
    if rs.any (fun r => !r.unspec && !r.val) then decided false
    else if rs.any (·.unspec) then undecided
    else decided true

/-- 要素の並びどうしの `!=`（規則3。`==` の否定） -/
@[cm_spec] def ne (elem : α → α → Res Bool) (xs ys : List α) : Res Bool :=
  let r := eq elem xs ys
  { r with val := !r.val }

/-- 整数と `char` の要素（型の幅 `w` のビット列にした値が同じときに等しい） -/
@[cm_spec] def intElem (w : Nat) (a b : Int) : Res Bool :=
  decided (Int.cmp .eq false (BitVec.ofInt w a) (BitVec.ofInt w b))

/-- `bool` の要素 -/
@[cm_spec] def boolElem (a b : Bool) : Res Bool := decided (a == b)

/-- `string` の要素（コードポイントの並びが同じときに等しい。作り方によらない） -/
@[cm_spec] def textElem (a b : String) : Res Bool := decided (a.toList == b.toList)

/-- 浮動小数の形式（指数部と仮数部のビット数） -/
structure Format where
  expBits : Nat
  fracBits : Nat
  deriving Repr, BEq, DecidableEq, Inhabited

/-- `float` と `ufloat` の形式（IEEE 754 の binary32） -/
def binary32 : Format := { expBits := 8, fracBits := 23 }

/-- `double` と `udouble` の形式（IEEE 754 の binary64） -/
def binary64 : Format := { expBits := 11, fracBits := 52 }

namespace Format

/-- 全体のビット数 -/
def width (f : Format) : Nat := 1 + f.expBits + f.fracBits

/-- 仮数部のビット -/
@[cm_spec] def frac (f : Format) (bits : Nat) : Nat := bits % 2 ^ f.fracBits

/-- 指数部のビット -/
@[cm_spec] def expo (f : Format) (bits : Nat) : Nat := (bits / 2 ^ f.fracBits) % 2 ^ f.expBits

end Format

/-- 浮動小数の値の種類（等しいかどうかの決め方が変わるものだけを分ける） -/
inductive Kind where
  /-- `NaN`（指数部のビットが全て1で、仮数部が0でない） -/
  | nan
  /-- 零（指数部と仮数部が0。符号のビットで `0.0` と `-0.0` に分かれる） -/
  | zero
  /-- それ以外の値（正規化数、非正規化数、無限大） -/
  | other
  deriving Repr, BEq, DecidableEq, Inhabited

/-- ビット列の表す値の種類 -/
@[cm_spec] def kind (f : Format) (bits : Nat) : Kind :=
  if f.expo bits == 2 ^ f.expBits - 1 && f.frac bits != 0 then .nan
  else if f.expo bits == 0 && f.frac bits == 0 then .zero
  else .other

/--
浮動小数の要素（値はビット列で受け取る）。

- `NaN` どうしは、結果を規定しない
- `NaN` と、`NaN` でない値は、等しくない
- 零どうしは、符号が同じなら等しく、符号が違えば（`0.0` と `-0.0`）結果を規定しない
- それ以外は、ビット列が同じときに等しい
-/
@[cm_spec] def floatElem (f : Format) (a b : Nat) : Res Bool :=
  match kind f a, kind f b with
  | .nan, .nan => undecided
  | .nan, _ => decided false
  | _, .nan => decided false
  | .zero, .zero => if a == b then decided true else undecided
  | _, _ => decided (a == b)

/-- `with Eq` を付けた、幅 `w` の整数のフィールドだけの構造体の要素（全てのフィールドが等しいときに等しい） -/
@[cm_spec] def recordElem (w : Nat) (a b : List Int) : Res Bool := eq (intElem w) a b

end CmVerify.Spec.Sequence
