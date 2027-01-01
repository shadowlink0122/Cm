import CmVerify.Spec.Layout
import CmVerify.Witness

/-!
# ペイロード付きenumの配置と、値のバイトの並びの意味論

enumの宣言（バリアントの並び）から、`Spec/Layout.lean` の型を表す値と、値を置いた領域のバイトの並びを求める。
文書が定めていないバイト（詰め物と、小さいバリアントが使わない領域）は、`none` で表す。
対象は、ポインタが64ビットで、バイトの順がリトルエンディアンのターゲット（nativeバックエンドのarm64とx86-64）である。

根拠にした文書は次のとおりである。

- `docs/design/CANONICAL_SPEC.md` の10.17節
  - ペイロード無しのenumは、大きさもアライメントも `4`（「`int`と同じ」）である
  - ペイロード付きenumのレイアウトは「`{i32 tag, [N x i8] payload}`であり、`N`は最大のペイロードのサイズを最低8へ切り上げた値である」
  - 大きさは `4 + N`、アライメントは `4` で、「コード生成の実レイアウトと一致し、全バックエンドで共通」である
  - 「ジェネリックenumの具体化（`Option<T>`など）には、この規則を適用しない。」
- `docs/architecture/lowering/enums-and-match.md` の「メモリレイアウト」
  - 「タグは常に `i32` でオフセット0、ペイロードは `i8` 配列で全バリアントが同じ領域を共有する。」
- `docs/architecture/types/union-types.md` の「Result/Option・enumタグ付きunionとの関係と違い」
  - タグの意味は「enum宣言のバリアント順のタグ値」である
- `docs/tutorials/ja/types/enums.md` の「関連データ付きEnum（Tagged Union）」と「matchでの分解」
  - 「各バリアントが持てるフィールドは **1つだけ** です。」
  - `match` で、バリアントを作ったときの値を取り出せる

規則は次のとおりである。

1. ペイロードを持つバリアントが1つも無いenumは、ペイロードの無いenumの配置になる
2. ペイロードを持つバリアントがあるenumは、全てのペイロードの型を持つタグ付きの配置になる（入れ子のenumは、内側のenumの配置の全体が、外側のペイロードになる）
3. タグは、先頭の4バイトに置く。値を明示したバリアント（`A = 5`）が無いenumでは、タグの値は、バリアントの宣言での番号（0始まり）である
4. ペイロードは、4バイト目から、ペイロードの型の配置のまま置く
5. 他のバイトの値は規定しない

値を明示したバリアントを持つペイロード付きenum（`enum Mx { A = 5, B(int) }`）のタグの値は、宣言での番号とも、明示した値とも読めるので、規定しない（`Variants` は、明示した値を表さない）。

ジェネリックenumの具体化は、大きさも、バイトの並びも規定しない（`Ty.unspecified`）。
値を入れて取り出すと同じ値になることは、配置によらないので、どのenumでも成り立つ（`payload_encode` と `tag_encode`）。
-/

namespace CmVerify.Spec.Layout.Enum

/-- enumの宣言（それぞれのバリアントの、ペイロードの型。明示した値は表さないので、値を明示したバリアントを持つペイロード付きenumのタグは扱わない） -/
abbrev Variants := List (Option Ty)

/-- ペイロードを持つバリアントの、ペイロードの型の並び -/
@[cm_spec] def payloads : Variants → List Ty
  | [] => []
  | some t :: rest => t :: payloads rest
  | none :: rest => payloads rest

/-- enumの宣言を表す型（規則1と規則2） -/
@[cm_spec] def ty (vs : Variants) : Ty :=
  match payloads vs with
  | [] => .plainEnum
  | p :: ps => .tagged (p :: ps)

/-- 型を表すLeanの式（`open CmVerify` をした定理のファイルに、宣言のとおりのバリアントの並びで書く） -/
def term (vs : Variants) : String :=
  let one : Option Ty → String
    | some t => s!"some {t.term}"
    | none => "none"
  s!"(Spec.Layout.Enum.ty [{", ".intercalate (vs.map one)}])"

/-- 領域のバイトの並び（値を規定しないバイトは `none`） -/
abbrev Image := List (Option Nat)

/-- 数 `v` の下位の `n` バイト（リトルエンディアン） -/
def bytes : Nat → Nat → Image
  | 0, _ => []
  | n + 1, v => some (v % 256) :: bytes n (v / 256)

/-- 値を規定しない `n` バイト -/
def hidden (n : Nat) : Image := List.replicate n none

/-- ペイロードの位置（タグの直後） -/
def payloadOffset : Nat := tagSize

/-- タグの値が `tag` で、ペイロードのバイトの並びが `payload` の値を置いた、`size` バイトの領域（規則3から規則5） -/
def encode (size tag : Nat) (payload : Image) : Image :=
  bytes tagSize tag ++ payload ++ hidden (size - tagSize - payload.length)

/-- 領域から読んだタグのバイト -/
def tagOf (im : Image) : Image := im.take tagSize

/-- 領域から読んだ `n` バイトのペイロード -/
def payloadOf (n : Nat) (im : Image) : Image := (im.drop payloadOffset).take n

/-- フィールドの値のバイトの並びから、構造体のバイトの並びを作る（フィールドの間と、末尾の詰め物は規定しない） -/
def structImage (fields : List (Ty × Image)) : Option Image :=
  match offsets (fields.map (·.1)), sizeOf (.struct (fields.map (·.1))) with
  | some os, some size =>
    let body := (os.zip (fields.map (·.2))).foldl (fun acc (o, im) => acc ++ hidden (o - acc.length) ++ im) []
    some (body ++ hidden (size - body.length))
  | _, _ => none

/-- 値を規定するバイトの、続いている範囲の並び（位置と長さ） -/
def runs (im : Image) : List (Nat × Nat) :=
  let (done, cur) := im.zipIdx.foldl (init := (([] : List (Nat × Nat)), (none : Option (Nat × Nat)))) fun (done, cur) (b, i) =>
    match b, cur with
    | some _, some (s, n) => (done, some (s, n + 1))
    | some _, none => (done, some (i, 1))
    | none, some r => (done ++ [r], none)
    | none, none => (done, none)
  done ++ cur.toList

@[simp] theorem length_bytes (n v : Nat) : (bytes n v).length = n := by
  induction n generalizing v with
  | zero => rfl
  | succ n ih => simp [bytes, ih]

/-- 置いた値から読んだタグは、置いたタグである -/
theorem tag_encode (size tag : Nat) (p : Image) : tagOf (encode size tag p) = bytes tagSize tag := by
  simp [tagOf, encode, List.append_assoc]

/-- 置いた値から読んだペイロードは、置いたペイロードである（前に何が入っていても変わらない） -/
theorem payload_encode (size tag : Nat) (p : Image) : payloadOf p.length (encode size tag p) = p := by
  simp [payloadOf, payloadOffset, encode, List.append_assoc]

/-- 領域に収まるペイロードを置いた値は、領域の大きさを超えない（隣のデータへはみ出さない） -/
theorem length_encode (size tag : Nat) (p : Image) (h : tagSize + p.length ≤ size) :
    (encode size tag p).length = size := by
  simp [encode, hidden]; omega

witness length_encode 8 0 [] (by decide)

end CmVerify.Spec.Layout.Enum
