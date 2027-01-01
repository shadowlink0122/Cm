import CmVerify.Spec.Sequence

/-!
# ユニオン、`null`、関数ポインタの `==` と `!=` の意味論

ユニオン（`typedef IU = int | string;` の形の型）の値どうしと、ユニオンの値と変種の値の `==` と `!=` の値を書く。
ポインタと関数ポインタの、`null` との比較と、値どうしの比較の値も書く。

- ユニオンの値は、どの変種か（変種の番号）と、その中身（`Payload`）の組（`Value`）で表す
- ポインタと関数ポインタの値は、`null` か、指す先（`Ref`）で表す

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/types/typedef.md` の「ユニオンの等値比較」
  - 「ユニオン同士・ユニオンと変種値の `==`/`!=` は、**タグ一致＋アクティブな変種のペイロード比較**で判定されます（文字列変種は内容比較）」
  - 例: `typedef IU = int | string;` の `a = 1`、`b = 1`、`c = 2`、`s = "hello"` について、`a == b` は `true`（同変種・同値）、`a == c` は `false`（同変種・値不一致）、`a == s` は `false`（変種違い）、`a == 1` は `true`（変種値との直接比較）、`a != c` は `true` である
- `docs/tutorials/ja/types/typedef.md` の「ユニオン型」
  - 「`null` を変種に持つユニオン（`int | null`）は `null as NU` で構築し `n is null` で判別できます。」
  - 「スライス変種の判別・取り出し（`v is int[]`・`v as int[]`）もv0.17.0から書けます」
  - 「ユニオン型の関数引数へは変種の値を直接渡せます（`take_union(9)`。v0.17.0で`as`不要に）。」
- `docs/tutorials/ja/advanced/with-keyword.md` の「ユニオン・動的スライスの型引数」と「フィールド型の対応範囲」
  - 「ユニオンの等値はタグ一致＋アクティブな変種のペイロード比較、スライスの等値は内容比較（長さ＋要素）で判定されます。」
  - 表の「ユニオン型」の行は、`Eq` の欄が「タグ+ペイロード比較」である
- `docs/tutorials/ja/advanced/with-keyword.md` の「Eq - 等価比較」
  - 例の注釈「true（全フィールドの比較）」「false（!= は == から自動導出）」
- `docs/tutorials/ja/advanced/slices.md` の「スライスの比較」
  - 「数値や `string` を要素とするスライスどうしの `==` / `!=` は、長さと各要素の内容で比較します。」
- `docs/tutorials/ja/basics/pointers.md` の「Null ポインタ」「ポインタ演算」「関数ポインタ」
  - 例: `int* p = null;` の後の `if (p == null)` が「Nullチェック」である
  - 例: `for (int* iter = arr; iter != end; iter++)` が、終わりの位置に着くまでのループである
- `docs/design/CANONICAL_SPEC.md` の10.3節
  - `int→long`、`short→int`、`uint→long` は「拡大（値を保存）」で、「暗黙可・無診断」である
- `docs/design/CANONICAL_SPEC.md` の10.6節
  - 「ゼロ値は…ポインタ・関数ポインタが`null`である。」
  - 「構造体・ユニオン・固定長配列はフィールド/要素が再帰的にゼロ初期化され」
- `docs/design/CANONICAL_SPEC.md` の10.7節
  - 組込みの比較がインターフェース値へ到達する値の `==` と `!=` はコンパイルエラーになり、その例に「インターフェースを変種に持つユニオン」が挙がっている
- `docs/design/CANONICAL_SPEC.md` の10.8節
  - `char` は符号なし8ビットである
- `docs/design/CANONICAL_SPEC.md` の10.20節（インラインアセンブリのオペランドが渡す値）
  - 「関数ポインタの変数は関数のアドレスを渡す」
- `docs/architecture/codegen/pointers-ffi/pointers.md` の「null比較」
  - 「`null` リテラルとの比較はLLVMのnullポインタ定数との `icmp eq`/`icmp ne` になり」

規則は次のとおりである。

1. ユニオンどうしの `a == b` は、アクティブな変種が同じで（タグの一致）、その変種の中身が等しいときに真になる
2. 変種の中身は、変種の型ごとに比べる
   - 整数、`char`、`bool` は、値が同じときに等しい
   - `string` は、内容が同じときに等しい（作り方によらない）
   - `null` の変種は中身を持たないので、タグが同じなら等しい
   - `Eq` を導出した構造体は、全てのフィールドが等しいときに等しい
   - スライスは、長さが同じで、対応する位置の要素が全て等しいときに等しい
3. `a != b` は、`a == b` の否定である（ユニオンでも、ポインタでも、関数ポインタでも同じ）
4. ユニオンの値と変種の値の `a == v`（左右を入れ替えた `v == a` も同じ）は、`v` を、その型の変種として包んだユニオンの値と `a` を、規則1で比べた結果である
5. ポインタどうしと、関数ポインタどうしの `p == q` は、両方が `null` のときと、両方が同じ先を指すときに真になる（`p == null` は、`p` が `null` のときに真になる）

仕様に明記が無く、次のように決めた（人が確認する点）。

- `!=` の値
  - チュートリアルの例（`a != c` が `true`）と、`with-keyword.md` の注釈「!= は == から自動導出」から、`==` の否定とした
- 構造体の変種
  - チュートリアルは「アクティブな変種のペイロード比較」としか書いていない
  - `Eq` を導出した構造体は、その構造体の `==`（全フィールドの比較）で比べる読み方でも、フィールドの値を順に比べる読み方でも、同じ結果になるので、全てのフィールドが等しいときに等しいとした
  - 利用者が `operator ==` を書いた構造体と、`Eq` を実装していない構造体を変種にしたときの比べ方（受理されるかどうかを含む）を定めた文は無いので、扱わない
- スライスの変種
  - スライスの変種の比べ方を直接定めた文は無い
  - 「アクティブな変種のペイロード比較」のペイロードがスライスなので、スライスの `==`（長さと要素）と同じ規則とした
  - 同じ実体を指すかどうかで比べる読み方を採ると、別々に作った同じ内容のスライスは等しくなくなる（そう読むなら、`payloadEq` の `.seq` の分岐を変える）
  - `string` を要素とするスライスの変種は、扱わない（10.7節は、enumのペイロードについて、結果を規定しないとしている）
- 浮動小数の変種
  - `NaN` どうしと、`0.0` と `-0.0` の比べ方を定めた文が無いので、扱わない（10.7節は、enumのペイロードについて、結果を規定しないとしている）
- 値の型が、どの変種の型とも完全には同じでない値との比較
  - チュートリアルの「ユニオンと変種値の `==`」は、値の型が変種の型と同じ場合の例（`a == 1`）だけを載せている
  - 10.3節の拡大の変換（`int→long`、`short→int`、`uint→long`）で、ただ1つの変種の型へ値を保って変換できる値は、ユニオンへの代入や実引数と同じく、その変種の値へ変換してから規則4で比べるとした（`long | string` の値と `int` の `5`）
  - 10.3節の表は「代入的文脈」についての規則なので、比較では変換せず、型の合わない値との比較をコンパイルエラーにする読み方もある（そう読むなら、この比較の検査は、コンパイルが拒否されることを確かめる検査になる）
  - 2つ以上の変種の型へ変換できる値と、縮小や符号の変化を伴う値との比較は、扱わない
- `null` を変種に持つユニオンの値と、`null` のリテラルの比較
  - チュートリアルは、判別の方法として `n is null` を挙げていて、`n == null` の例は無い
  - `null` を、`null` の変種の値として、規則4で比べるとした（`null` を持つ値と `null` の `==` は真になる）
  - `null` のリテラルとの `==` を認めず、コンパイルエラーにして `is null` を使わせる読み方もある（そう読むなら、この比較の検査は、コンパイルが拒否されることを確かめる検査になる）
- ポインタどうしの比較
  - `p == null` と `iter != end` の例があるだけで、規則を定めた文は無い
  - ポインタの値（指す先のアドレスか `null`）が同じかどうかとした
- 関数ポインタどうしの比較
  - 関数ポインタの `==` と `!=` を定めた文は無い
  - 10.6節（ゼロ値は `null`）と10.20節（レジスタのオペランドに書いた関数ポインタの変数は、関数のアドレスを渡す）から、関数ポインタの値を、`null` か関数のアドレスであるものとして、ポインタと同じく、指す関数が同じかどうかとした
  - 同じ関数を指す値どうしが等しいことは、どの読み方でも変わらない
  - 別の関数を指す値どうしは、動作の違う関数どうしであれば、アドレスで比べる読み方でも、同じ関数かどうかで比べる読み方でも、等しくない（本体が全く同じ2つの関数は、1つにまとめる実装がありうるので、扱わない）
- ゼロ値のユニオン
  - 10.6節は「再帰的にゼロ初期化」とだけ定めていて、どの変種がアクティブになるかを定めていない
  - ゼロ値どうしの比較（同じ値どうしなので、どの変種がアクティブでも等しい）だけを扱い、ゼロ値と、明示して作った値の比較は、扱わない
- 形の違う中身どうし（同じ番号の変種なのに、型の幅やフィールドの数が違う）は、比べることが無いので、規定しないとした
-/

namespace CmVerify.Spec.Variant

open CmVerify.Spec

/-- 結果が決まる比較 -/
@[cm_spec] def decided (b : Bool) : Res Bool := { panic := false, unspec := false, val := b }

/-- 結果を規定しない比較 -/
@[cm_spec] def undecided : Res Bool := { panic := false, unspec := true, val := false }

/-- 変種の中身 -/
inductive Payload where
  /-- 整数と `char`（型の幅と値） -/
  | int (width : Nat) (v : Int)
  | bool (b : Bool)
  /-- `string`（内容） -/
  | text (s : String)
  /-- `null` の変種（中身を持たない） -/
  | none
  /-- `Eq` を導出した構造体（フィールドの値の並び） -/
  | record (fields : List Payload)
  /-- スライス（要素の値の並び） -/
  | seq (elems : List Payload)
  deriving Repr, BEq, Inhabited

/-- ユニオンの値（アクティブな変種の番号と、その中身） -/
structure Value where
  /-- 変種の番号（型の宣言に書いた順に、`0` から数える） -/
  tag : Nat
  payload : Payload
  deriving Repr, BEq, Inhabited

/--
比べた結果の並びをまとめる（全ての組が等しいことを求めるときに使う）。

- 等しくない組が1つでもあれば、等しくない
- 等しくない組が無く、結果を規定しない組があれば、規定しない
- 全ての組が等しければ、等しい（組が1つも無いときも等しい）
-/
@[cm_spec] def allEqual (rs : List (Res Bool)) : Res Bool :=
  if rs.any (fun r => !r.unspec && !r.val) then decided false
  else if rs.any (·.unspec) then undecided
  else decided true

mutual

/-- 同じ変種の中身どうしが等しいかどうか（規則2） -/
@[cm_spec] def payloadEq : Payload → Payload → Res Bool
  | .int w a, .int w' b => if w == w' then Sequence.intElem w a b else undecided
  | .bool a, .bool b => decided (a == b)
  | .text a, .text b => decided (a.toList == b.toList)
  | .none, .none => decided true
  | .record fa, .record fb =>
    if fa.length != fb.length then undecided else allEqual (payloadEqList fa fb)
  | .seq xs, .seq ys =>
    if xs.length != ys.length then decided false else allEqual (payloadEqList xs ys)
  | _, _ => undecided

/-- 対応する位置の中身どうしを比べた結果の並び（長さの違いは、呼ぶ側で調べる） -/
@[cm_spec] def payloadEqList : List Payload → List Payload → List (Res Bool)
  | a :: as, b :: bs => payloadEq a b :: payloadEqList as bs
  | _, _ => []

end

/-- ユニオンの値どうしの `a == b`（規則1。タグが違えば等しくなく、同じなら中身を比べる） -/
@[cm_spec] def eq (a b : Value) : Res Bool :=
  if a.tag != b.tag then decided false else payloadEq a.payload b.payload

/-- ユニオンの値どうしの `a != b`（規則3。`==` の否定） -/
@[cm_spec] def ne (a b : Value) : Res Bool :=
  let r := eq a b
  { r with val := !r.val }

/--
ユニオンの値 `a` と、変種の値の `a == v`（規則4）。

`v` は、変種の番号 `tag` と中身 `p` で受け取る（`v` を、その型の変種として包んだ値である）。
`null` のリテラルは、`null` の変種の番号と `Payload.none` で渡す。
拡大の変換で変種の型へ届く値は、届く先の変種の番号と、変換した後の値で渡す（拡大の変換は値を変えない）。
-/
@[cm_spec] def eqWith (a : Value) (tag : Nat) (p : Payload) : Res Bool := eq a { tag, payload := p }

/-- ユニオンの値と、変種の値の `a != v`（規則3と規則4） -/
@[cm_spec] def neWith (a : Value) (tag : Nat) (p : Payload) : Res Bool := ne a { tag, payload := p }

/-- ポインタと関数ポインタの値 -/
inductive Ref where
  /-- `null` -/
  | null
  /-- 何かを指す（指す先の変数や関数を、番号で区別する） -/
  | to (target : Nat)
  deriving Repr, BEq, DecidableEq, Inhabited

/-- ポインタどうしと、関数ポインタどうしの `p == q`（規則5。`p == null` は、`q` に `Ref.null` を渡す） -/
@[cm_spec] def refEq (p q : Ref) : Res Bool := decided (p == q)

/-- ポインタどうしと、関数ポインタどうしの `p != q`（規則3と規則5） -/
@[cm_spec] def refNe (p q : Ref) : Res Bool :=
  let r := refEq p q
  { r with val := !r.val }

end CmVerify.Spec.Variant
