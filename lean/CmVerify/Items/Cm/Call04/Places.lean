import CmVerify.Items.Cm.Call04.Base

/-!
# CM-CALL-04 の、置き場所と値の書き方の検査

上から順に動くだけの文の列で、置き場所と、代入する値の書き方の組を確かめる。

- `place_…`: 実行のときに決まる値を入れた場所へ、2回代入し、代入のたびに呼び出す
- `after_name_…`: 関数の名前を入れた変数へ、関数の名前でない値を代入する
- `copy_…`: 場所の値を別の変数へ複製してから、元の場所へ代入する
-/

namespace CmVerify.Items.Cm.Call04

open CmVerify.Spec.FnPtr

/-- 番号の関数を代入して、呼び出す -/
def putAndUse (p : Place) (w : Writing) (id path : String) (n : Nat) : List String := [p.put id (w.expr n)] ++ p.use id path

/-- 場所 `p` へ、書き方 `w` の値を2回代入する検査（最初の値は、関数の戻り値で入れる） -/
def placeCase (p : Place) (w : Writing) : ExecCase :=
  let id := s!"place_{p.tag}_{w.tag}"
  runCase id p [.result, w] (Writing.result.expr 3, 3) [0]
    (p.use id "a" ++ putAndUse p w id "b" 1 ++ putAndUse p w id "c" 2)
    (block [.call 0, to 1, .call 0, to 2, .call 0])

/-- 全ての場所と、関数の名前と仮引数。4つの場所と、残りの書き方 -/
def placeCases : List ExecCase :=
  (places.flatMap fun p => [Writing.name, .param].map (placeCase p)) ++
  ((placesOf ["local", "field", "element", "global"]).flatMap fun p => (writings.filter fun w => !["name", "param"].contains w.tag).map (placeCase p))

/-- 関数の名前を入れたローカル変数や仮引数へ、続けて、関数の名前でない値を代入する検査 -/
def afterNameCase (p : Place) (w : Writing) : ExecCase :=
  let id := s!"after_name_{p.tag}_{w.tag}"
  runCase id p [.name, w] (Writing.name.expr 3, 3) [0]
    (p.use id "a" ++ [p.put id (Writing.name.expr 1)] ++ p.use id "b" ++ putAndUse p w id "c" 2)
    (block [.call 0, to 1, .call 0, to 2, .call 0])

def afterNameCases : List ExecCase :=
  (writings.filter fun w => !w.isName).map (afterNameCase .local') ++ [afterNameCase .param .element, afterNameCase .param .result]

/-- 関数の名前だけを、続けて代入する検査（`place_…` は、最初の値を関数の戻り値にしている） -/
def namesOnlyCases : List ExecCase :=
  (placesOf ["local", "aliased", "param"]).flatMap fun p => (writings.filter (·.isName)).map fun w =>
    let id := s!"names_{p.tag}_{w.tag}"
    runCase id p [w] (Writing.name.expr 3, 3) [0] (p.use id "a" ++ putAndUse p w id "b" 1 ++ putAndUse p w id "c" 2) (block [.call 0, to 1, .call 0, to 2, .call 0])

/-- 場所 `p` の値を変数 `copied` へ複製してから、元の場所へ別の関数を代入する検査 -/
def copyCase (p : Place) (w : Writing) : ExecCase :=
  let id := s!"copy_{p.tag}_{w.tag}"
  runCase id p [.result, w] (Writing.result.expr 1, 1) [0]
    ([s!"int*(int) copied = {p.expr id};", p.put id (w.expr 2), "acc = copied(acc);"] ++ p.use id "a" ++ ["acc = copied(acc);"])
    (block [.assign 1 (.place 0), to 2, .call 1, .call 0, .call 1])

def copyCases : List ExecCase := places.flatMap fun p => [copyCase p .name, copyCase p .param]

def straight : List ExecCase := placeCases ++ namesOnlyCases ++ copyCases

end CmVerify.Items.Cm.Call04
