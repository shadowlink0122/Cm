import CmVerify.Items.Cm.Conv05.Values
import CmVerify.Items.Cm.Conv05.FromInt

/-!
# CM-CONV-05 の、疑似乱数で作る値enum

種から値enumの宣言を作り、バリアントに割り当てられる値と、変換の結果を確かめる。
宣言は、バリアントごとに、値を書くか省くかと、書く値を、疑似乱数で決める。

- 値は、小さい値、`int` の範囲の両端の近く、狭い型の範囲の境目、中くらいの値から選ぶ
- 同じ値のバリアントができないように、使った値を避ける（省いた値が、使った値に当たるか、`int` に収まらないときは、値を書く）

期待値は、作った宣言に書いた値の並びから、`CmVerify/Spec/Enum.lean` の定義で求める（宣言を作るときに選んだ値は、期待値に使わない）。

宣言ごとに、次の検査を作る。

- `value_name_rnd<番号>`: バリアントの名前を `as int` で変換する
- `to_long_rnd<番号>`、`to_uint_rnd<番号>`、`to_short_rnd<番号>`、`to_utiny_rnd<番号>`: 仮引数で受けた値を変換する
- `from_int_rnd<番号>`: バリアントの値と同じ `int` の値を、enumへ変換して戻す
- `which_match_rnd<番号>`: 変換した値を、式形式の `match` で、バリアントの番号にする
-/

namespace CmVerify.Items.Cm.Conv05

open CmVerify.Gen
open CmVerify.Spec

/-- 狭い型の範囲の境目の値 -/
def boundaries : List Int := [127, 128, 255, 256, 32767, 32768, 65535, 65536, -128, -129, -32768, -32769]

/-- 乱数から、バリアントに書く値の候補を選ぶ -/
def candidate (pick : Nat) : Int :=
  let k := pick / 8
  match pick % 8 with
  | 0 | 1 | 2 => Int.ofNat (k % 2001) - 1000
  | 3 => IntTy.int.maxVal - Int.ofNat (k % 40)
  | 4 => IntTy.int.minVal + Int.ofNat (k % 40)
  | 5 => (boundaries.drop (k % boundaries.length)).headD 0
  | _ => Int.ofNat (k % 2000001) - 1000000

/-- 候補に近い値のうち、まだ使っていなくて、`int` に収まる値を選ぶ -/
def fresh (used : List Int) (c : Int) : Int :=
  let near := (List.range 60).flatMap fun k => [c + Int.ofNat k, c - Int.ofNat k]
  (near.find? fun v => Spec.Enum.fits v && !used.contains v).getD 0

/-- 種と番号から、バリアントの名前と、宣言に書く値を作る -/
def randomVariants (seed i : Nat) : List (String × Option Int) :=
  let rs := randoms (seed * 131 + i * 7919 + 17) 20
  let count := 2 + rs.headD 0 % 7
  let step := fun (acc : List (String × Option Int) × List Int × Option Int) (j : Nat) =>
    let (out, used, prev) := acc
    let r := (rs.drop (1 + 2 * j)).headD 0
    let q := (rs.drop (2 + 2 * j)).headD 0
    -- 値を省いたときに割り当てられる値
    let auto : Int := match prev with
      | some p => p + 1
      | none => 0
    if r % 3 == 0 && Spec.Enum.fits auto && !used.contains auto then
      (out ++ [(s!"V{j}", none)], used ++ [auto], some auto)
    else
      let v := fresh used (candidate q)
      (out ++ [(s!"V{j}", some v)], used ++ [v], some v)
  ((List.range count).foldl step ([], [], none)).1

/-- 種と番号から作る値enum -/
def randomEnum (seed i : Nat) : EnumDecl := plain s!"rnd{i}" s!"Rnd{i}" (randomVariants seed i)

/-- 作る宣言の数 -/
def randomCount (level : Level) : Nat :=
  match level with
  | .quick => 4
  | .full => 24

/-- 1つの宣言の検査 -/
def randomEnumCases (e : EnumDecl) : List ExecCase :=
  [valueNameCase e, (toFn e .long).execCase, (toFn e .uint).execCase, (toFn e .short).execCase, (toFn e .utiny).execCase,
    (fromFn e .int).execCase, whichMatchCase e]

/-- 疑似乱数で作る値enumの検査の全て -/
def randomCases (level : Level) (seed : Nat) : List ExecCase :=
  (List.range (randomCount level)).flatMap fun i => randomEnumCases (randomEnum seed i)

/-- 確かめる種 -/
def sampleSeeds : List Nat := [0, 1, 2, 3, 7, 20261223]

-- 作った宣言は、どの種でも検査に使える（値が `int` に収まり、同じ値のバリアントが無い）
#guard sampleSeeds.all fun seed => (List.range 24).all fun i => (randomEnum seed i).valid
-- バリアントは2つから8つである
#guard sampleSeeds.all fun seed => (List.range 24).all fun i =>
  let n := (randomEnum seed i).size
  2 ≤ n && n ≤ 8
-- 値を省いたバリアントと、値を書いたバリアントの両方が出る
#guard sampleSeeds.all fun seed =>
  let vs := (List.range 24).flatMap fun i => (randomEnum seed i).variants
  vs.any (·.2.isNone) && vs.any (·.2.isSome)
-- 負の値と、16ビットに収まらない値が出る
#guard sampleSeeds.all fun seed =>
  let vs := (List.range 24).flatMap fun i => (randomEnum seed i).values
  vs.any (· < 0) && vs.any (· > 65535)
-- 検査の数は、種によらない
#guard sampleSeeds.all fun seed => (randomCases .quick seed).length == 28 && (randomCases .full seed).length == 168
-- 検査には、値を規定しない行が無い
#guard sampleSeeds.all fun seed => (randomCases .full seed).all fun c => c.expect.all (!·.isUnspec)
-- 使った値を避ける
#guard fresh [5, 6, 4] 5 == 7
#guard fresh [] 2147483647 == 2147483647
#guard fresh [2147483647] 2147483647 == 2147483646

end CmVerify.Items.Cm.Conv05
