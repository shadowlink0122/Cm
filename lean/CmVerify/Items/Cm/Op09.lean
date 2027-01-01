import CmVerify.Items.Cm.Op09.Cases
import CmVerify.Items.Cm.Op09.Places
import CmVerify.Items.Cm.Op09.Constants
import CmVerify.Items.Cm.Op09.Rejects
import CmVerify.Items.Cm.Op09.Sized
import CmVerify.Spec.Compound.Test

/-!
# CM-OP-09 複合代入の全ての演算子 × 型

複合代入（`+=`、`-=`、`*=`、`/=`、`%=`、`&=`、`|=`、`^=`、`<<=`、`>>=`）で左辺に入る値を、全ての型の組について確かめる。
意味論は `CmVerify/Spec/Compound.lean` にあり、`docs/design/CANONICAL_SPEC.md` の10.1節、10.2節、10.3節、10.10節と、`docs/tutorials/ja/basics/operators.md` から書き起こしている。

- ローカル変数への複合代入（`CmVerify/Items/Cm/Op09/Cases.lean`）
  - 整数の型8種と浮動小数の型4種の、全ての組（左右の型が同じ組を含む）
  - 整数どうしの組は、複合代入1つだけの関数を、全ての入力についての証明と、実行の照合の両方で確かめる
  - 浮動小数を含む組は、実行の照合で確かめる（浮動小数のIRは、証明の仕組みが扱えない）
- ローカル変数でない左辺（`CmVerify/Items/Cm/Op09/Places.lean`）
  - グローバル変数、構造体のフィールド、配列の要素、ポインタ越し
- 定数だけで決まる複合代入（`CmVerify/Items/Cm/Op09/Constants.lean`）
  - リテラルで初期化した変数、`const` の変数、右辺に直接書いたリテラル
- 型エラーになる複合代入（`CmVerify/Items/Cm/Op09/Rejects.lean`）
  - 整数と `char`、整数と `bool` の組
- `isize` と `usize`（`CmVerify/Items/Cm/Op09/Sized.lean`）
  - 代表の18組

検査は、左辺の型ごとに1つのプログラムにまとめる。
-/

namespace CmVerify.Items.Cm.Op09

open CmVerify.Gen
open CmVerify.Spec

/-- 左辺の型が `a` の検査 -/
def casesOf (a : NumTy) (level : Level) (seed : Nat) : List ExecCase :=
  let zeros := match a with
    | .int t => intZeroCases t ++ floatZeroCases t
    | .flt _ => []
  loopCases a level seed ++ zeros ++ litCases a ++ directCases a

/-- 左辺の型ごとのまとまりと、左辺の形、型エラーのまとまり -/
def batches (level : Level) (seed : Nat) : List Batch :=
  (NumTy.all.map fun a => ({ name := a.name, cases := casesOf a level seed } : Batch)) ++
  [ { name := "alignzero", cases := alignZeroCases },
    { name := "places", cases := placeCases },
    { name := "neighbor", cases := neighborCases },
    { name := "reject", cases := rejectCases } ] ++
  sizedBatches level seed

/--
件数の下限は、証明する関数780個と、実行で照合する検査3856個の合計である。

- 証明: 整数の型の組64組 × 演算子10個
- 実行（値の配列を回す検査）: 整数どうし640個、左辺が整数で右辺が浮動小数160個、左辺が浮動小数192個
- 実行（ゼロ除算）: 整数どうし30個、左辺が整数で右辺が浮動小数8個、左辺の型へ変換した右辺が `0` になる検査4個
- 実行（定数）: `lit_*` と `const_*` が992個ずつ、`direct_*` が248個
- 実行（左辺の形）: 38個と、後ろの値を書き換えないことの検査4個
- 実行（型エラー）: 8個
- `isize` と `usize`: 証明140個、実行540個
-/
def item : Item :=
  { id := "CM-OP-09"
    minCases := 4636
    proof := proofs ++ sizedProofs
    exec := batches }

end CmVerify.Items.Cm.Op09
