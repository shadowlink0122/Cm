import CmVerify.Items.Cm.Lit01.Places
import CmVerify.Items.Cm.Lit01.Reals
import CmVerify.Items.Cm.Lit01.Rejects

/-!
# CM-LIT-01: 数値のリテラルの値と型

ソースに書いた数値のリテラルが、文書の定める値と型になることを確かめる。
値と型は、書いた文字の並びを `lean/CmVerify/Spec/Literal.lean` で読んで求める。

- `Forms.lean`: 整数の基数と桁の区切り、型の境の値、整数の定数を書く場所
- `Places.lean`: `int`、`long`、`ulong` になるリテラルを書く場所
- `Reals.lean`: 小数の書き方、丸め、書く場所
- `Rejects.lean`: 数値として書けない形
-/

namespace CmVerify.Items.Cm.Lit01

/-- `size` 件ずつのまとまりに分ける -/
def grouped (name : String) (size : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + size - 1) / size)).map fun i => { name := s!"{name}-{i}", cases := (cs.drop (i * size)).take size }

/-- 値を持つenumの大きさは、同じプログラムのほかの型引数で変わるので、型ごとに分ける -/
def payloads (name : String) (cs : List ExecCase) (types : List String) : List Batch :=
  types.map fun t => { name := s!"{name}-{t}", cases := cs.filter fun c => (c.name.splitOn s!"_{t}").length > 1 }

def batches (level : Gen.Level) (seed : Nat) : List Batch :=
  let isPayload (c : ExecCase) : Bool := (c.name.splitOn "_payload_").length > 1
  grouped "plain" 140 plainCases ++ grouped "typed" 140 typedCases ++ grouped "small" 60 smallCases ++ grouped "random" 140 (randomCases level seed) ++
  grouped "place" 120 (placeCases.filter (!isPayload ·)) ++ payloads "payload" (placeCases.filter isPayload) ["int", "long", "ulong"] ++
  grouped "real" 140 realCases ++ grouped "random-real" 140 (randomReals level seed) ++
  grouped "spot" 120 (realPlaces.filter (!isPayload ·)) ++ payloads "real-payload" (realPlaces.filter isPayload) ["double", "float"] ++
  grouped "reject" 20 rejectCases

def item : Item := { id := "CM-LIT-01", minCases := 2559, exec := batches }

private def all : List ExecCase := (batches .quick 1).flatMap (·.cases)

#guard item.minCases == all.length
#guard (all.map (·.name)).eraseDups.length == all.length

end CmVerify.Items.Cm.Lit01
