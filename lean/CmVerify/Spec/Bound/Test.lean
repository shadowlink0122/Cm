import CmVerify.Spec.Bound
import CmVerify.Spec.Int

/-! `Spec/Bound.lean` の定義を、`docs/design/CANONICAL_SPEC.md` の2.1節とチュートリアルの例で確かめる。 -/

namespace CmVerify.Spec.Bound.Test

open CmVerify.Spec

private def hash : Bound := .one "Hash"
private def eq : Bound := .one "Eq"
private def ord : Bound := .one "Ord"
private def having (is : List String) : String → Bool := fun i => is.contains i

-- 2.1節の3つの例
#guard (Bound.all eq ord).text == "Eq + Ord" && (Bound.any eq hash).text == "Eq | Hash"
#guard eq.holds (having ["Eq"]) && !eq.holds (having ["Ord"])
#guard (Bound.all eq ord).holds (having ["Ord", "Eq"]) && !(Bound.all eq ord).holds (having ["Ord"]) && !(Bound.all eq ord).holds (having ["Eq"])
#guard (Bound.any eq hash).holds (having ["Hash"]) && (Bound.any eq hash).holds (having ["Eq"]) && !(Bound.any eq hash).holds (having ["Ord"])

/-- 2つのインターフェースの宣言 -/
private def declares (i m : String) : Bool := [("Probe", "tell"), ("Rank", "rank"), ("Rank", "tell")].contains (i, m)

#guard (Bound.all (.one "Probe") (.one "Rank")).provides declares "rank" && !(Bound.any (.one "Probe") (.one "Rank")).provides declares "rank"
#guard (Bound.any (.one "Probe") (.one "Rank")).provides declares "tell" && !(Bound.one "Probe").provides declares "rank"

/-- 同じ名前のメソッドを持つ、2つの型の実装 -/
private def impls : List (Impl Nat) := [⟨"A", "Probe", [("tell", 1), ("mark", 2)]⟩, ⟨"B", "Probe", [("tell", 3), ("mark", 4)]⟩, ⟨"A", "Rank", [("rank", 5)]⟩]

#guard select impls "A" "tell" == some 1 && select impls "B" "tell" == some 3 && select impls "A" "rank" == some 5
#guard select impls "B" "rank" == none && select impls "C" "tell" == none
#guard implements impls "A" "Rank" && !implements impls "B" "Rank"

-- 単項演算子の境界（チュートリアルの表と、エラーになる例）
#guard ["int", "uint", "long", "double", "float"].all (unary · "Neg") && !["string", "bool", "char", "V"].any (unary · "Neg")
#guard ["int", "uint", "long", "tiny"].all (unary · "BitNot") && !["double", "float", "string", "bool"].any (unary · "BitNot")

-- `negate` と `invert` の値（チュートリアルの例）
#guard (Int.unop .neg (5 : BitVec 32)).toInt == -5 && (Int.unop .bnot (5 : BitVec 32)).toInt == -6
#guard (Int.unop .neg (BitVec.ofInt 32 (-2147483648))).toInt == -2147483648
#guard (Int.unop .neg (5 : BitVec 32)).toNat == 4294967291 && (Int.unop .bnot (5 : BitVec 32)).toNat == 4294967290

end CmVerify.Spec.Bound.Test
