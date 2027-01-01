import CmVerify.Items.Cm.Call08Underscore.Same

/-!
# CM-CALL-08 の、1つの `_` を含む名前の検査

予約されている名前は `__` を含むものだけなので（`docs/design/CANONICAL_SPEC.md` の「識別子の予約」）、1つの `_` は、どの名前の先頭、途中、末尾にも書ける。
コンパイラは、型とメソッドなどの名前を `__` でつないで関数の名前を作るので、端の `_` によって区切りを取り違えないことを確かめる。

- `Roles.lean`: 宣言の役割ごとに、`_` を書く場所だけを変えた名前
- `Pairs.lean`: `_` の有無だけが違う2つの名前と、つないだ文字列が同じになる組
- `Same.lean`: リンクでの名前が本当に同じになる2つの定義
-/

namespace CmVerify.Items.Cm.Call08Underscore

/-- `size` 件ずつのまとまりに分ける -/
def grouped (name : String) (size : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + size - 1) / size)).map fun i => { name := s!"{name}-{i}", cases := (cs.drop (i * size)).take size }

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  grouped "underscore" 35 roleCases ++ grouped "underscore-pair" 25 pairCases ++ grouped "underscore-join" 9 joinCases ++ grouped "underscore-operator" 11 operatorCases ++ grouped "underscore-same" 14 (sameCases ++ openCases ++ apartCases)

def item : Item := { id := "CM-CALL-08", minCases := 512, exec := batches }

private def all : List ExecCase := (batches .quick 1).flatMap (·.cases)

#guard item.minCases == all.length
#guard (all.map (·.name)).eraseDups.length == all.length
-- 予約された名前（`__` を含む名前）は使わない
#guard all.all fun c => (c.decls ++ c.body).all fun l => (l.splitOn "__").length == 1

end CmVerify.Items.Cm.Call08Underscore
