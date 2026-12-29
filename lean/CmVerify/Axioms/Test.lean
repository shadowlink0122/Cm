import CmVerify.Axioms

/-!
# 宣言が使う公理の確認の確認

ビルドのときに、標準の3つの公理以外を使う宣言を、`Axioms.problems` が見つけることを確かめる。
確認に使う宣言は、試しに足すだけで、残さない（公理に頼る宣言を残すと、このライブラリが検査に通らなくなる）。
-/

open Lean Elab Command in
/--
`#expect_axiom_problems [説明, …]`: 次の3つの定理を試しに足し、見つかる宣言が、書いたとおりであることを確かめる。

- `AxiomsTest.classical`: 標準の公理（`Classical.choice` など）だけを使う定理
- `AxiomsTest.cheat`: 証明の無い値（`sorryAx`）で証明した定理
- `AxiomsTest.user`: `AxiomsTest.cheat` を使う定理

足す前には、1つも見つからないことも確かめる。
-/
elab "#expect_axiom_problems " "[" expected:str,* "]" : command => do
  let (_, before) ← CmVerify.Axioms.problems `CmVerify
  unless before.isEmpty do throwError "足す前から見つかる: {before}"
  let found ← withoutModifyingEnv do
    let em ← getConstInfo ``Classical.em
    liftCoreM <| addDecl (.thmDecl { name := `AxiomsTest.classical, levelParams := [], type := em.type, value := mkConst ``Classical.em })
    let cheat := mkApp2 (mkConst ``sorryAx [Level.zero]) (mkConst ``False) (mkConst ``Bool.false)
    liftCoreM <| addDecl (.thmDecl { name := `AxiomsTest.cheat, levelParams := [], type := mkConst ``False, value := cheat })
    let user := mkApp2 (mkConst ``False.elim [Level.zero]) (mkConst ``True) (mkConst `AxiomsTest.cheat)
    liftCoreM <| addDecl (.thmDecl { name := `AxiomsTest.user, levelParams := [], type := mkConst ``True, value := user })
    return (← CmVerify.Axioms.problems `CmVerify).2
  unless found.toList == expected.getElems.toList.map (·.getString) do
    throwError "期待と違う: {found}"

-- 公理に頼る定理と、その定理を使う定理の両方を見つける（標準の公理だけを使う定理は、見つけない）
#guard_msgs (drop warning) in
#expect_axiom_problems [
  "AxiomsTest.cheat: 使ってはいけない公理を使っている: [sorryAx]",
  "AxiomsTest.user: 使ってはいけない公理を使っている: [sorryAx]"]
