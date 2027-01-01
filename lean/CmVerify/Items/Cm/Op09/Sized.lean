import CmVerify.Items.Cm.Op09.Constants

/-!
# CM-OP-09 の `isize` と `usize`

`isize` と `usize` の複合代入を、代表の型の組で確かめる。
検査の形と名前は、他の型の組（`Cases.lean` と `Constants.lean`）と同じである。

- 整数どうしの14組（左右の型が同じ組、互いの組、左辺か右辺が他の整数の型の組）は、証明と実行の照合の両方で確かめる
- 浮動小数との4組は、実行の照合で確かめる
-/

namespace CmVerify.Items.Cm.Op09

open CmVerify.Gen
open CmVerify.Spec

/-- 整数どうしの、代表の型の組（左辺の型と右辺の型） -/
def sizedIntPairs : List (IntTy × IntTy) := [
  (.isize, .isize), (.usize, .usize), (.isize, .usize), (.usize, .isize),
  (.isize, .int), (.isize, .long), (.usize, .int), (.usize, .uint), (.usize, .ulong),
  (.int, .isize), (.long, .isize), (.uint, .usize), (.ulong, .usize), (.tiny, .usize) ]

/-- 浮動小数との、代表の型の組（左辺の型と右辺の型） -/
def sizedFloatPairs : List (NumTy × NumTy) :=
  [(.int .isize, .flt .double), (.int .usize, .flt .float), (.flt .double, .int .isize), (.flt .float, .int .usize)]

/-- 代表の型の組の全て -/
def sizedPairs : List (NumTy × NumTy) := sizedIntPairs.map (fun (a, b) => (.int a, .int b)) ++ sizedFloatPairs

/-- 右辺が `0` の検査（左右の型が同じ組は `/=` と `%=` の両方、違う組は、組ごとに交互） -/
def sizedZeroCases : List ExecCase :=
  sizedIntPairs.zipIdx.flatMap fun ((a, b), i) =>
    if a == b then [zeroCase .div a b, zeroCase .mod a b] else [zeroCase (if i % 2 == 0 then .div else .mod) a b]

/-- 1つの型の組の、値の配列を回す検査と、定数だけで決まる検査 -/
def sizedCases (level : Level) (seed : Nat) (a b : NumTy) : List ExecCase :=
  (opsOf a b).flatMap fun op =>
    [loopCase .var op a b (leftValues a level seed) (rightValues a b level seed),
      constCase .lit op a b (litPairs a b), constCase .const op a b (litPairs a b)]

/-- `isize` と `usize` のまとまり（左辺の型が `isize` のもの、`usize` のもの、他の型のもの） -/
def sizedBatches (level : Level) (seed : Nat) : List Batch :=
  let of := fun (ok : NumTy → Bool) => (sizedPairs.filter (ok ·.1)).flatMap fun (a, b) => sizedCases level seed a b
  [ { name := "isize", cases := of (· == .int .isize) ++ directCases (.int .isize) },
    { name := "usize", cases := of (· == .int .usize) ++ directCases (.int .usize) },
    { name := "sized-right", cases := of (fun a => a != .int .isize && a != .int .usize) },
    { name := "sized-zero", cases := sizedZeroCases } ]

/-- 全ての入力についての証明の対象（整数どうしの組 × 全ての演算子） -/
def sizedProofs : List ProofCase := sizedIntPairs.flatMap fun (a, b) => allOps.map fun op => proofCase op a b

-- 組は重ならず、どの組にも `isize` か `usize` がある
#guard (dedup sizedPairs).length == sizedPairs.length &&
  sizedPairs.all fun (a, b) => [a, b].any fun t => t == .int .isize || t == .int .usize
-- 検査の数（証明140個。値の配列158個、定数だけの検査316個、直接書くリテラル50個、ゼロ除算16個）
#guard sizedProofs.length == 140
#guard ((sizedBatches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == 158 + 316 + 50 + 16

end CmVerify.Items.Cm.Op09
