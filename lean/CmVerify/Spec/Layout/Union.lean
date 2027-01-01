import CmVerify.Spec.Layout.Enum
import CmVerify.Witness

/-!
# typedefユニオンの配置と、値のバイトの並びの意味論

ユニオンの宣言（変種の並び）から、`Spec/Layout.lean` の型を表す値と、値を置いた領域のバイトの並びを求める。
バイトの並びの表し方（`Image`、`bytes`、`encode` など）は、`Spec/Layout/Enum.lean` の定義を使う。
対象は、ポインタが64ビットで、バイトの順がリトルエンディアンのターゲット（nativeバックエンドのarm64とx86-64）である。

根拠にした文書は次のとおりである。

- `docs/design/CANONICAL_SPEC.md` の10.17節
  - typedefユニオンの大きさは `4 + N`、アライメントは `4` である
  - 「レイアウトは`{i32 tag, [N x i8] payload}`であり、`N`は最大のペイロードのサイズを最低8へ切り上げた値である」
  - 例: `typedef IL = int | long;` は `12`
- `docs/tutorials/ja/basics/variables.md` の「型のサイズ」
  - 「4バイトのタグの後ろに、最大のペイロードを最低8バイトへ切り上げた領域が続きます」
  - 例: `typedef IntOrChar = int | char;` は `12`
- `docs/architecture/types/union-types.md` の「実行時の値表現」
  - 「ペイロードサイズは全変種の最大サイズ（最低8バイト）」で、「タグは変種リスト内のインデックス（`int | string`なら int=0、string=1）である」
  - 「構造体/ネストunion変種は`DataLayout`の実サイズを使う」
- `docs/tutorials/ja/types/typedef.md` の「ユニオン型」
  - 値を `as` で入れ、同じ変種の型の `as` で取り出すと、入れた値になる

規則は次のとおりである。

1. ユニオンの配置は、全ての変種の型をペイロードに持つタグ付きの配置である（変種に書いたユニオンとenumは、その配置の全体がペイロードになる）
2. `null` の変種は、ペイロードを持たない（大きさに影響しない）
3. タグは、先頭の4バイトに置く。値は、変種を宣言に書いた順の番号（0始まり。`null` の変種も数える）である
4. ペイロードは、4バイト目から、変種の型の配置のまま置く
5. 他のバイト（詰め物と、小さい変種が使わない領域）の値は規定しない

型の位置へ直接書いたユニオン（`int | null`）には、10.17節の規則が及ぶと書いた文が無いので、大きさを規定しない（このファイルの定義は、typedefユニオンだけに使う）。
値を入れて取り出すと同じ値になることは、どのユニオンでも成り立つ（`payload_image`）。
-/

namespace CmVerify.Spec.Layout.Union

open CmVerify.Spec.Layout.Enum (Image)

/-- ユニオンの宣言（それぞれの変種の型。`null` の変種は `none`） -/
abbrev Variants := List (Option Ty)

/-- ユニオンの宣言を表す型（規則1と規則2） -/
@[cm_spec] def ty (vs : Variants) : Ty := .tagged (Enum.payloads vs)

/-- 型を表すLeanの式（`open CmVerify` をした定理のファイルに、宣言のとおりの変種の並びで書く） -/
def term (vs : Variants) : String :=
  let one : Option Ty → String
    | some t => s!"some {t.term}"
    | none => "none"
  s!"(Spec.Layout.Union.ty [{", ".intercalate (vs.map one)}])"

/-- `i` 番目の変種の値を置いた領域（規則3から規則5。大きさを規定しないユニオンでは、ペイロードの終わりまで） -/
def image (vs : Variants) (i : Nat) (payload : Image) : Image :=
  Enum.encode ((sizeOf (ty vs)).getD (tagSize + payload.length)) i payload

/-- 変種の値が1つでもあるユニオンの配置は、同じペイロードを持つenumの配置と同じである（10.17節は、両方に同じ規則を定めている） -/
theorem ty_eq_enum (vs : Variants) (h : Enum.payloads vs ≠ []) : ty vs = Enum.ty vs := by
  unfold ty Enum.ty
  cases hp : Enum.payloads vs with
  | nil => exact absurd hp h
  | cons p ps => rfl

witness ty_eq_enum [some .pointer] (List.cons_ne_nil _ _)

/-- 置いた値から読んだタグは、変種の番号である -/
theorem tag_image (vs : Variants) (i : Nat) (p : Image) : Enum.tagOf (image vs i p) = Enum.bytes tagSize i :=
  Enum.tag_encode _ _ _

/-- 置いた値から読んだペイロードは、置いたペイロードである（前にどの変種が入っていても変わらない） -/
theorem payload_image (vs : Variants) (i : Nat) (p : Image) : Enum.payloadOf p.length (image vs i p) = p :=
  Enum.payload_encode _ _ _

/-- ペイロードの大きさの最大は、始めの値と、どのペイロードの大きさよりも小さくない -/
theorem le_maxPayload (ps : List Ty) (m r : Nat) (h : maxPayload ps m = some r) :
    m ≤ r ∧ ∀ t ∈ ps, ∀ n, sizeOf t = some n → n ≤ r := by
  induction ps generalizing m with
  | nil => simp [maxPayload] at h; simp [h]
  | cons p ps ih =>
    simp only [maxPayload] at h
    cases hs : sizeOf p with
    | none => simp [hs] at h
    | some s =>
      simp only [hs] at h
      have ⟨h1, h2⟩ := ih _ h
      have hm : m ≤ larger m s ∧ s ≤ larger m s := by unfold larger; split <;> omega
      refine ⟨by omega, fun t ht n hn => ?_⟩
      cases ht with
      | head => rw [hs] at hn; cases hn; omega
      | tail _ ht => exact h2 t ht n hn

witness le_maxPayload [.pointer] 0 _ rfl

/-- 大きさの決まるユニオンでは、どの変種のペイロードも、領域に収まる（隣のデータへはみ出さない） -/
theorem fits (vs : Variants) (size n : Nat) (t : Ty) (hs : sizeOf (ty vs) = some size) (ht : t ∈ Enum.payloads vs)
    (hn : sizeOf t = some n) : tagSize + n ≤ size := by
  simp only [ty, sizeOf] at hs
  cases hm : maxPayload (Enum.payloads vs) 0 with
  | none => simp [hm] at hs
  | some m =>
    have hle := (le_maxPayload _ _ _ hm).2 t ht n hn
    simp only [hm, taggedSize] at hs
    split at hs
    · cases hs
    · cases hs
      have : m ≤ larger m minPayload := by unfold larger; split <;> omega
      omega

witness fits [some .pointer] _ _ .pointer rfl (.head _) rfl

end CmVerify.Spec.Layout.Union
