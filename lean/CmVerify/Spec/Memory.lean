import CmVerify.Witness

/-!
# 文字列とスライスの領域の解放の意味論

ループの1回の反復で確保した領域が、反復の終わりまでに解放されるかどうかと、反復の回数を増やしたときに、使用中のヒープの量が増え続けるかどうかを書く。
領域の大きさは、アロケータと機械によって変わるので、定めない。

根拠にした文書は次のとおりである。

- `docs/architecture/strings/representation.md` の「解放と所有」
  - 「文一時や再代入で不要になった文字列は`cm_string_free`で解放する」
  - 新規に確保した領域を返す関数として、連結（`cm_string_concat*`）、文字列への変換（`*_to_string`）、補間の書式化（`cm_format_*`）を挙げている
- `docs/architecture/strings/representation.md` の「リテラルの発行」
  - 文字列リテラルは、グローバル定数である（ヒープの領域を確保しない）
- `docs/architecture/memory/drop-and-ownership.md` の「コンパイラ一時オブジェクトのdrop（文スコープ）」
  - 宣言、代入、式の文の中で確保した無名の中間結果（連結、文字列への変換、`map` と `filter` の結果など）のうち、所有権が移動しなかったものを、文の終わりで解放する
  - 引数を保持しない関数（print系、format系、文字列比較など）へ渡っただけの一時の値は、所有権が移動しないので、解放してよい
  - 変数への束縛、コンテナへの格納、戻り値、保持しうる呼び出しへの引き渡しは、所有権が移動する
- `docs/architecture/memory/drop-and-ownership.md` の「条件式内一時（三項演算子・短絡評価）」
  - 腕の中で完結した一時の値を、腕の中で解放する（文の種類は書いていない）
  - 三項演算子の両方の腕が新しい領域を返したときは、結果を、外側の文が所有する一時の値として解放する
  - 片方の腕が借用した値なら、解放しない側へ倒す
- `docs/architecture/memory/drop-and-ownership.md` の「変数上書き時の旧バッファ解放（StringReassignFree）」
  - 全ての定義が新しい領域で、別名の無い文字列の変数へ代入すると、代入の直前に旧い領域を解放する（`-O0` でも行う）
- `docs/architecture/memory/drop-and-ownership.md` の「スコープデストラクタの発行」と概要の表
  - デストラクタを持つ型の変数は、ブロックの終わり、ループの毎周期の終わり、`break`、`continue`、`return`、関数の終わりで破棄する
- `docs/design/CANONICAL_SPEC.md` の10.5節
  - スコープ内の変数は、`defer` の実行後に、宣言の逆順で破棄される
  - 関数が返した、デストラクタを持つ構造体の一時オブジェクトを破棄する時点を定めている（文字列とスライスの一時の値については書いていない）
- `docs/tutorials/ja/types/enums.md` の「?演算子（エラー伝播）」
  - `?` による早期の `return` でも、通常の `return` と同じ順序で、`defer` とデストラクタが実行される
- `docs/architecture/strings/stringbuilder.md` の「RAII」
  - `StringBuilder` の領域は、スコープの終わりで解放する
  - `to_string()` の戻り値は、「既存の文字列drop規則（再代入時解放・一時解放）にそのまま乗る」
- `docs/architecture/slices/runtime-representation.md` の「操作関数群」
  - `clear` は、長さを `0` にするだけで、領域を保持する（容量が足りる間の `push` は、新しい領域を確保しない）
- `docs/releases/v0.17.0.md` の「ハイライト」
  - 「コンパイラ一時・ループ内RAII・文字列再代入・wasmアロケータまで、リークしていた全系統を解放するようになった。」

規則は次のとおりである。

1. 反復の中で確保した領域は、`released` が真を返す扱いなら、反復の終わりまでに解放される
2. 使用中のヒープの量は、解放されずに残る領域の数と、反復の回数の積だけ増える
3. 残る領域が無ければ、反復の回数を増やしても、使用中のヒープの量は増えない

仕様に明記が無く、次のように決めた（人が確認する点）。

- 名前を付けた文字列のローカル変数（`named`）と、リテラルで初期化した変数の旧い値（`overwrittenMixed`）
  - アーキテクチャの文書には、名前を付けた文字列の変数を、スコープの終わりで解放する規則が無い
  - 「変数上書き時の旧バッファ解放」の節は、到達する定義にリテラルを含む変数を、対象から除いている
  - 「文字列再代入（中略）まで、リークしていた全系統を解放する」（v0.17.0のリリースノート）と、「再代入で不要になった文字列は`cm_string_free`で解放する」（文字列の表現の文書）の、条件の無い文から、解放されるものとした
- `for` の更新式の中の一時の値（`update`）
  - 「コンパイラ一時オブジェクトのdrop（文スコープ）」の節は、対象に、宣言、代入、式の文を挙げていて、`for` の更新式を挙げていない
  - 更新式は、反復ごとに評価して値を捨てる代入か式で、例外にする説明がどの文書にも無いので、代入と式の文と同じく解放されるものとした
- 補間の途中の領域（`interp`）
  - 補間の結果と、補間の途中で作る文字列は、どちらも、文の終わりで不要になる一時の値とした
-/

namespace CmVerify.Spec.Memory

/-- 1回の反復の中で確保した1つの領域の扱い -/
inductive Fate where
  /-- 宣言、代入、式の文の中の、連結と文字列への変換と `map` と `filter` の一時の値 -/
  | temp
  /-- 宣言、代入、式の文の中の、補間の結果と、補間の途中で作る文字列 -/
  | interp
  /-- 宣言、代入、式の文の中の、三項演算子、`&&`、`||` の腕の中の一時の値と、両方の腕が新しい領域を返した三項演算子の結果 -/
  | arm
  /-- `for` の更新式の中の一時の値 -/
  | update
  /-- 全ての定義が新しい領域で、別名の無い文字列の変数の、旧い値 -/
  | overwritten
  /-- 新しい領域のほかにリテラルも入る、別名の無い文字列の変数の、旧い値 -/
  | overwrittenMixed
  /-- 名前を付けた文字列のローカル変数の値（関数の戻り値を入れたものを含む） -/
  | named
  /-- デストラクタを持つ型の変数が所有する領域 -/
  | owned
  /-- 反復の後も使うコンテナへ入れた値 -/
  | stored
  /-- 名前を付けたスライスのローカル変数と、スライスの変数の旧い値 -/
  | namedSlice
  /-- 構造体のフィールド、配列とスライスの要素、ペイロードに入れて、スコープの終わりで使えなくなる値 -/
  | contained
  /-- `if` などの条件と `return` の式の中の一時の値（その中の、三項演算子、`&&`、`||` の腕の中のものを含む） -/
  | condition
  /-- 利用者が書いた関数へ渡した一時の値と、利用者が書いた関数の戻り値のうち、変数に入れずに使うものと、変数の旧い値になるもの -/
  | passed
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 領域が、反復の終わりまでに解放されるかどうか（文書が定めていない扱いは `none`） -/
def released : Fate → Option Bool
  | .temp | .interp | .arm | .update | .overwritten | .overwrittenMixed | .named | .owned => some true
  | .stored => some false
  | .namedSlice | .contained | .condition | .passed => none

/-- 1回の反復の後に残る領域の数（文書が定めていない扱いを含むときは `none`） -/
def left (fates : List Fate) : Option Nat :=
  (fates.mapM released).map fun rs => (rs.filter (!·)).length

/-- 小さい回数、大きい回数の順に2回呼んだときの、増え方の差（3つの使用量は、呼ぶ前、間、呼んだ後） -/
def growth (before between after : Int) : Int := (after - between) - (between - before)

/-- 1回の反復あたりに許す、増え方の上限（バイト数。領域の大きさの下限より小さい値） -/
def slack : Nat := 8

/-- ヒープの領域の大きさの下限（バイト数。macOSとglibcのアロケータの、最小の割り当ての単位以下の値） -/
def minRegion : Nat := 16

/-- 判定の結果の表記（`span` は、2回の呼び出しの、反復の回数の差） -/
def verdict (before between after : Int) (span : Nat) : String :=
  if growth before between after < (slack * span : Nat) then "ok" else "grow"

/-- 呼ぶたびに `fixed`、反復ごとに `per` だけ使用量が増えるプログラムの、反復の回数を `small`、`large` としたときの判定 -/
def verdictOf (start fixed per small large : Nat) : String :=
  let between : Nat := start + fixed + per * small
  let after : Nat := between + fixed + per * large
  verdict start between after (large - small)

/-- 反復ごとに確保する領域の扱いから決まる、判定の結果（文書が定めていないときは `none`） -/
def expected (fates : List Fate) (small large : Nat) : Option String :=
  (left fates).map fun n => verdictOf 0 0 (n * minRegion) small large

/-- 増え方の差は、反復ごとに残る量と、反復の回数の差の積である（呼ぶ前の使用量と、呼ぶたびに決まって残る量によらない） -/
theorem growth_linear (start fixed per small large : Int) :
    growth start (start + fixed + per * small) (start + fixed + per * small + fixed + per * large) = per * (large - small) := by
  unfold growth
  rw [Int.mul_sub]
  omega

/-- 反復ごとに残る領域が無ければ、呼ぶたびに決まって残る量があっても、増え続けないと判定する -/
theorem verdict_ok (start fixed small large : Nat) (h : small < large) :
    verdictOf start fixed 0 small large = "ok" := by
  have hg : growth start (start + fixed + 0 * small : Nat) ((start + fixed + 0 * small : Nat) + fixed + 0 * large : Nat) < (slack * (large - small) : Nat) := by
    unfold growth slack
    omega
  exact ite_eq_left hg

witness verdict_ok 0 0 1 2 (by decide)

/-- 反復ごとに、大きさの下限以上の領域が残れば、増え続けると判定する -/
theorem verdict_grow (start fixed per small large : Nat) (h : small < large) (hp : minRegion ≤ per) :
    verdictOf start fixed per small large = "grow" := by
  have hl : large = small + (large - small) := by omega
  have hm : slack * (large - small) ≤ per * (large - small) :=
    Nat.mul_le_mul_right _ (Nat.le_trans (by decide) hp)
  have hs : per * large = per * small + per * (large - small) := by
    rw [← Nat.mul_add, ← hl]
  have hg : ¬ growth start (start + fixed + per * small : Nat) ((start + fixed + per * small : Nat) + fixed + per * large : Nat) < (slack * (large - small) : Nat) := by
    unfold growth
    omega
  exact ite_eq_right hg

witness verdict_grow 0 0 minRegion 1 2 (by decide) (Nat.le_refl _)

end CmVerify.Spec.Memory
