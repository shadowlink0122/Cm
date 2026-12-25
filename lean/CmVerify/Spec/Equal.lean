import CmVerify.Spec.Int

/-!
# 構造体とenumの `==` と `!=` の意味論

構造体どうしと、enumどうしの `==` と `!=` の値を書く。
比べる値は、小さな木（`Value`）で表し、等しいかどうかを、木の形に沿って決める。

根拠にした文書は次のとおりである。

- `docs/design/CANONICAL_SPEC.md` の10.7節
  - 「構造体同士の `==` / `!=` は `Eq` 実装（`with Eq`・`#[derive(Eq)]`・`impl ... for Eq`）が必須であり、未実装の構造体比較は型検査段のコンパイルエラーになる」
  - 「ペイロード付きenum（タグ付きユニオン）同士の `==` / `!=` は言語組込みの構造比較であり、タグとペイロードの内容の両方を比較する（`Opt::Some(5) == Opt::Some(6)` は `false`）」
  - 「`string`のペイロードはポインタではなく内容で比較する（`S::Txt("abc")` と、連結で作った同じ内容の `S::Txt(a + b)` は等しい）」
  - 「enum値とバリアント名定数の比較（`opt == Option::Some`）は従来どおりタグのみの比較である」
  - 「`#[derive(Eq)]` / `with Eq` が合成する比較本体では、`Eq` 未実装のネスト構造体フィールドも構造比較として扱われ、その中の`string`フィールドは内容で比較する（フィールド型が `Eq` を実装していればその `operator==` が使われる）」
  - 「浮動小数のペイロード（`NaN`同士、`0.0`と`-0.0`）と、`string`を要素とする動的スライスのペイロードは、LLVM系がバイト列の一致で、jsが値の一致で判定するため結果が分かれる（未解決の差異であり、この2つの場合の結果は規定しない）」
- `docs/design/CANONICAL_SPEC.md` の3.2節と4.2節
  - 演算子は、インターフェースの中で宣言し、`with` か `impl ... for` で実装する
  - 「比較演算子は自動導出の規則に従い、`!=` は `==` の実装で、`>`・`<=`・`>=` は `<` の実装で要求を満たす」
- `docs/design/CANONICAL_SPEC.md` の10.16節
  - 「同じenumの値との`==`/`!=`の被演算子に書いた裸名（`s == Opt::Some`）は、10.7節のタグだけの比較として受理する」
- `docs/design/CANONICAL_SPEC.md` の10.8節
  - `char` は符号なし8ビットである
- `docs/tutorials/ja/advanced/with-keyword.md` の「Eq - 等価比較」と「フィールド型の対応範囲」
  - 例の注釈「true（全フィールドの比較）」「false（!= は == から自動導出）」
  - 「ネストした構造体フィールドは再帰的に比較されます。」
  - 「固定長1次元配列フィールドは要素ごとに比較されます」
  - 「動的スライスのフィールド（`int[]` など）は、長さが同じで全ての要素が等しいときに等しくなります」
  - 「要素は要素型の `==` で比べるため、`string` の要素は文字列の内容で比較されます。」
  - 表では、整数、`bool`、`char`、`float`、`double`、`string`、入れ子の構造体、値だけのenum、固定長の1次元の配列、スライスのフィールドに `Eq` を導出できる
- `docs/tutorials/ja/advanced/operators.md`
  - 「`==`, `!=` | `operator bool ==(T other)` | 等価比較（`!=`は自動導出）」
- `docs/tutorials/ja/types/enums.md` の「等値比較（==）」
  - 「ペイロードは、バリアントごとの型に従って内容で比較されます。」
  - 「`string` のペイロードは文字列の内容で比べます（別々に作った文字列でも、内容が同じなら等しくなります）。」
  - 「構造体のペイロードはフィールドごとに、数値を要素とする動的スライス（`int[]` など）のペイロードは長さと要素で比べます。」
- `docs/tutorials/ja/basics/operators.md` の「比較の規則」
  - 「浮動小数の `!=` はIEEE 754のunordered比較で、`NaN != NaN` は `true` になります（`==`/`<` 系はNaNを含むと `false`）」
- `docs/design/CANONICAL_SPEC.md` の10.12節
  - 浮動小数の `as bool` は `!=` と同じ比較で、`-0.0` は `false` になる（`-0.0` は `0.0` と等しい）

規則は次のとおりである。

1. 派生した実装（`with Eq`、`#[derive(Eq)]`）の `a == b` は、全てのフィールドが等しいときに真になる
2. 利用者が書いた実装（`impl ... for Eq` の `operator ==`）の `a == b` は、その本体の値になる（この定義では、決まった番号のフィールドだけを比べる実装を表す）
3. `a != b` は、`a == b` の否定である（派生した実装でも、利用者が書いた実装でも、enumでも同じ）
4. フィールドどうしは、フィールドの型ごとに比べる
   - 整数、`char`、`bool` は、値が同じときに等しい
   - `string` は、内容が同じときに等しい（作り方によらない）
   - 浮動小数は、スカラーの `==` と同じ規則で比べる（`NaN` はどの値とも等しくなく、`0.0` と `-0.0` は等しい）
   - `Eq` を実装した構造体は、その `==` で比べる
   - `Eq` を実装していない構造体は、全てのフィールドを同じ規則で比べる（構造比較）
   - 値だけのenumは、同じバリアントのときに等しい
   - 固定長の配列は、対応する位置の要素が全て等しいときに等しい
   - スライスは、長さが同じで、対応する位置の要素が全て等しいときに等しい
5. enumどうしの `a == b` は、タグが同じで、ペイロードの内容が等しいときに真になる（ペイロードの無いバリアントどうしは、タグが同じときに真になる）
   - `string` のペイロードは内容で、構造体のペイロードはフィールドごとに、数値を要素とするスライスのペイロードは長さと要素で比べる
   - 浮動小数のペイロードの、`NaN` どうしの組と、`0.0` と `-0.0` の組は、結果を規定しない
   - `string` を要素とするスライスのペイロードは、結果を規定しない（タグが同じなら、長さと内容によらない）
6. enumの値と、バリアントの名前の比較（`x == E::A`）は、タグだけを比べる

仕様に明記が無く、次のように決めた（人が確認する点）。

- 派生した実装の、浮動小数のフィールド
  - 「全フィールドの比較」と、対応する型の表の `float/double` の行だけがあり、`NaN` と `-0.0` に触れた文は無い
  - フィールドは、その型の `==` で比べるものとし、スカラーの `==` と同じ規則にした
- 派生した実装の、配列とスライスのフィールドの中の浮動小数の要素
  - スライスについては「要素は要素型の `==` で比べる」とあり、配列については「要素ごとに比較されます」とあるので、要素もスカラーの `==` と同じ規則にした
  - 配列やスライスどうしを直接 `==` で比べるときの `NaN` と `-0.0` は、設計文書の「先に決める仕様」が規則の無い動作に挙げているが、この定義が扱うのは、派生した実装がフィールドを比べるときだけである
  - 「先に決める仕様」の文を、派生した実装が配列やスライスのフィールドを比べるときにも当てはめると、要素の `NaN` どうしと、`0.0` と `-0.0` の結果も規定しないことになる（そう読むなら、`eqAt` の並びの分岐で、浮動小数の要素を `.payload` と同じ扱いで比べる）
- 派生した実装の、`Eq` を実装していない入れ子の構造体の中の浮動小数のフィールド
  - 10.7節は「構造比較として扱われ」としか書かず、チュートリアルは「ネストした構造体フィールドは再帰的に比較されます」と書いている
  - 再帰的に、同じ規則（スカラーの `==`）で比べるものとした
  - 10.7節の「規定しない」は「浮動小数のペイロード」についての文なので、構造体のフィールドには当てはめなかった
  - 「規定しない」を、組込みの構造比較が届く全ての浮動小数についての文と読むと、この場合の `NaN` どうしと、`0.0` と `-0.0` の結果も規定しないことになる（そう読むなら、`eqAt` の `.inner` での浮動小数の比べ方を、`.payload` と同じにする）
- 派生した実装の、`Eq` を実装していない入れ子の構造体の中の配列とスライス
  - 再帰的に、直接のフィールドと同じ規則（配列は要素ごと、スライスは長さと要素、`string` の要素は内容）で比べるものとした
  - 10.7節の「規定しない」は「`string`を要素とする動的スライスのペイロード」についての文なので、構造体のフィールドには当てはめなかった
  - 「規定しない」を、組込みの構造比較が届く全ての `string` のスライスについての文と読むと、この場合の結果も規定しないことになる（そう読むなら、`eqAt` の並びの比べ方で、`.inner` を `.payload` と同じに扱う）
- enumのペイロードの中の構造体が持つ浮動小数のフィールド
  - ペイロードから届く浮動小数は、構造体の中にあっても、`NaN` どうしと、`0.0` と `-0.0` の結果を規定しないとした
- `NaN` と、`NaN` でない値のペイロード
  - 等しくないとした（値で比べても、バイトの並びで比べても等しくない）
  - ビット列の違う `NaN` どうしも、「`NaN`同士」に含めて、規定しないとした
- 入れ子のenumのペイロード
  - 「バリアントごとの型に従って内容で比較されます」から、内側のenumも規則5で比べるものとした
- 利用者が `operator ==` を定義した構造体が、enumのペイロードの中か、`Eq` を実装していない構造体の中にある場合
  - 10.7節の括弧の中の「フィールド型が `Eq` を実装していればその `operator==` が使われる」は、派生した実装が比べる、直接のフィールドについての文と読んだ
  - もう1段内側のフィールドと、ペイロードについては、利用者の `operator ==` を使うのか、フィールドごとに比べるのかを定めた文が無いので、結果を規定しないとした
  - 括弧の中の文を、入れ子の構造体の中のフィールドにも当てはめると、`Eq` を実装していない構造体の中では、利用者の `operator ==` で比べることになる（そう読むなら、`eqAt` の `.custom` の分岐で、`.inner` を `.field` と同じに扱う）
- `string` を要素とするスライスのペイロード
  - 10.7節は、場合を分けずに「規定しない」としているので、タグが同じなら、長さや内容が違っても、規定しないとした
  - この定義は、並びの要素に `string` があるかどうかで見分けるので、`string` のスライスの空の値は表せない（検査にも使わない）
- 形の違う値どうし（型の違う値、フィールドの数の違う構造体）は、比べることが無いので、規定しないとした
-/

namespace CmVerify.Spec.Equal

open CmVerify.Spec

/-- 結果が決まる比較 -/
@[cm_spec] def decided (b : Bool) : Res Bool := { panic := false, unspec := false, val := b }

/-- 結果を規定しない比較 -/
@[cm_spec] def undecided : Res Bool := { panic := false, unspec := true, val := false }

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
inductive FloatKind where
  /-- `NaN`（指数部のビットが全て1で、仮数部が0でない） -/
  | nan
  /-- 零（指数部と仮数部が0。符号のビットで `0.0` と `-0.0` に分かれる） -/
  | zero
  /-- それ以外の値（正規化数、非正規化数、無限大） -/
  | other
  deriving Repr, BEq, DecidableEq, Inhabited

/-- ビット列の表す値の種類 -/
@[cm_spec] def floatKind (f : Format) (bits : Nat) : FloatKind :=
  if f.expo bits == 2 ^ f.expBits - 1 && f.frac bits != 0 then .nan
  else if f.expo bits == 0 && f.frac bits == 0 then .zero
  else .other

/-- 構造体の `==` の決まり方 -/
inductive How where
  /-- 派生した実装（`with Eq`、`#[derive(Eq)]`）。全てのフィールドを比べる -/
  | derived
  /-- 利用者が書いた `operator ==`。番号が `keys` にあるフィールドだけを比べる -/
  | custom (keys : List Nat)
  /-- `Eq` を実装していない（他の値の中にあるときだけ、構造比較で比べられる） -/
  | plain
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 比べている値のある場所（浮動小数と、利用者が `==` を定義した構造体の扱いが変わる） -/
inductive Place where
  /-- `Eq` を実装した構造体の `==` が比べるフィールド（配列とスライスのフィールドの要素を含む） -/
  | field
  /-- `Eq` を実装していない構造体の中（構造比較） -/
  | inner
  /-- enumのペイロードの中 -/
  | payload
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 比べる値 -/
inductive Value where
  /-- 整数と `char`（型の幅と値） -/
  | int (width : Nat) (v : Int)
  | bool (b : Bool)
  /-- `string`（内容） -/
  | text (s : String)
  /-- 浮動小数（形式とビット列） -/
  | float (f : Format) (bits : Nat)
  /-- 構造体（`==` の決まり方と、フィールドの値の並び） -/
  | record (how : How) (fields : List Value)
  /-- 固定長の配列かスライス（要素の値の並び） -/
  | seq (elems : List Value)
  /-- enumの値（タグと、あればペイロード） -/
  | variant (tag : Nat) (payload : Option Value)
  deriving Repr, BEq, Inhabited

/--
比べた結果の並びをまとめる（規則1、規則4、規則5で、全ての組が等しいことを求めるときに使う）。

- 等しくない組が1つでもあれば、等しくない
- 等しくない組が無く、結果を規定しない組があれば、規定しない
- 全ての組が等しければ、等しい（組が1つも無いときも等しい）
-/
@[cm_spec] def allEqual (rs : List (Res Bool)) : Res Bool :=
  if rs.any (fun r => !r.unspec && !r.val) then decided false
  else if rs.any (·.unspec) then undecided
  else decided true

/-- 整数と `char`（型の幅 `w` のビット列にした値が同じときに等しい） -/
@[cm_spec] def intEq (w : Nat) (a b : Int) : Res Bool :=
  decided (Int.cmp .eq false (BitVec.ofInt w a) (BitVec.ofInt w b))

/--
浮動小数（値はビット列で受け取る）。

- `NaN` と、`NaN` でない値は、等しくない
- 零でも `NaN` でもない値は、ビット列が同じときに等しい
- 符号の同じ零どうしは、等しい
- `NaN` どうしと、符号の違う零どうし（`0.0` と `-0.0`）は、場所で分かれる
  - enumのペイロードの中では、結果を規定しない（10.7節）
  - それ以外では、スカラーの `==` と同じく、`NaN` どうしは等しくなく、`0.0` と `-0.0` は等しい
-/
@[cm_spec] def floatEq (p : Place) (f : Format) (a b : Nat) : Res Bool :=
  match floatKind f a, floatKind f b with
  | .nan, .nan => if p == .payload then undecided else decided false
  | .nan, _ => decided false
  | _, .nan => decided false
  | .zero, .zero => if a == b then decided true else if p == .payload then undecided else decided true
  | _, _ => decided (a == b)

/-- `string` の値かどうか（スライスのペイロードの扱いを決めるのに使う） -/
def Value.isText : Value → Bool
  | .text _ => true
  | _ => false

mutual

/--
場所 `p` にある2つの値が等しいかどうか（規則4と規則5）。

構造体は、`==` の決まり方で分ける。

- 派生した実装は、全てのフィールドを比べる
- `Eq` を実装していない構造体は、全てのフィールドを、構造比較の中として比べる
- 利用者が書いた実装は、`Eq` を実装した構造体のフィールドとして比べるときだけ、決まった番号のフィールドを比べる（それ以外の場所では、結果を規定しない）

enumのペイロードの中へ入ると、その中の値は全て、ペイロードの中として比べる。
-/
@[cm_spec] def eqAt : Place → Value → Value → Res Bool
  | _, .int w a, .int w' b => if w == w' then intEq w a b else undecided
  | _, .bool a, .bool b => decided (a == b)
  | _, .text a, .text b => decided (a.toList == b.toList)
  | p, .float f a, .float f' b => if f == f' then floatEq p f a b else undecided
  | p, .record ha fa, .record hb fb =>
    if ha != hb || fa.length != fb.length then undecided
    else
      match ha with
      | .derived => allEqual (eqList (if p == .payload then .payload else .field) fa fb)
      | .plain => allEqual (eqList (if p == .payload then .payload else .inner) fa fb)
      | .custom keys =>
        if p == .field then
          let rs := eqList .field fa fb
          allEqual (keys.map fun i => rs.getD i undecided)
        else undecided
  | p, .seq xs, .seq ys =>
    if p == .payload && (xs.any (·.isText) || ys.any (·.isText)) then undecided
    else if xs.length != ys.length then decided false
    else allEqual (eqList p xs ys)
  | _, .variant ta pa, .variant tb pb =>
    if ta != tb then decided false
    else
      match pa, pb with
      | none, none => decided true
      | some a, some b => eqAt .payload a b
      | _, _ => undecided
  | _, _, _ => undecided

/-- 対応する位置の値どうしを比べた結果の並び（長さの違いは、呼ぶ側で調べる） -/
@[cm_spec] def eqList : Place → List Value → List Value → List (Res Bool)
  | p, a :: as, b :: bs => eqAt p a b :: eqList p as bs
  | _, _, _ => []

end

/--
`a == b` の値（規則1、規則2、規則5）。

`Eq` を実装していない構造体どうしの `==` は、コンパイルエラーになる（10.7節）ので、値を持たない（この定義は、規定しないとして返す）。
-/
@[cm_spec] def eq (a b : Value) : Res Bool :=
  match a, b with
  | .record .plain _, _ => undecided
  | _, .record .plain _ => undecided
  | _, _ => eqAt .field a b

/-- `a != b` の値（規則3。`==` の否定） -/
@[cm_spec] def ne (a b : Value) : Res Bool :=
  let r := eq a b
  { r with val := !r.val }

/-- enumの値と、タグが `tag` のバリアントの名前との `==`（規則6。タグだけを比べる） -/
@[cm_spec] def tagIs (a : Value) (tag : Nat) : Res Bool :=
  match a with
  | .variant t _ => decided (t == tag)
  | _ => undecided

/-- enumの値と、タグが `tag` のバリアントの名前との `!=`（規則3と規則6） -/
@[cm_spec] def tagIsNot (a : Value) (tag : Nat) : Res Bool :=
  let r := tagIs a tag
  { r with val := !r.val }

end CmVerify.Spec.Equal
