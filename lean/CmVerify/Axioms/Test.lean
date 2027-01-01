import CmVerify.Axioms

/-!
# 宣言が使う公理と、実装の差し替えの確認の確認

ビルドのときに、標準の3つの公理以外を使う宣言と、実装を差し替えた宣言を、`Axioms.problems` が見つけることを確かめる。
確認に使う宣言は、試しに足すだけで、残さない（問題のある宣言を残すと、このライブラリが検査に通らなくなる）。
-/

open Lean Elab Command in
/--
`#expect_axiom_problems [説明, …]`: 次の宣言を試しに足し、見つかる宣言が、書いたとおりであることを確かめる。

- `AxiomsTest.classical`: 標準の公理（`Classical.choice` など）だけを使う定理
- `AxiomsTest.cheat`: 証明の無い値（`sorryAx`）で証明した定理
- `AxiomsTest.user`: `AxiomsTest.cheat` を使う定理
- `AxiomsTest.swapped`: 実装を、別の定義（`AxiomsTest.other`）に差し替えた定義（属性を、文面に書かずに付ける）
- `AxiomsTest.risky`: `unsafe` の定義

足す前には、1つも見つからないことも確かめる。
-/
elab "#expect_axiom_problems " "[" expected:str,* "]" : command => do
  let (_, before) ← CmVerify.Axioms.problems
  unless before.isEmpty do throwError "足す前から見つかる: {before}"
  let found ← withoutModifyingEnv do
    let em ← getConstInfo ``Classical.em
    liftCoreM <| addDecl (.thmDecl { name := `AxiomsTest.classical, levelParams := [], type := em.type, value := mkConst ``Classical.em })
    let cheat := mkApp2 (mkConst ``sorryAx [Level.zero]) (mkConst ``False) (mkConst ``Bool.false)
    liftCoreM <| addDecl (.thmDecl { name := `AxiomsTest.cheat, levelParams := [], type := mkConst ``False, value := cheat })
    let user := mkApp2 (mkConst ``False.elim [Level.zero]) (mkConst ``True) (mkConst `AxiomsTest.cheat)
    liftCoreM <| addDecl (.thmDecl { name := `AxiomsTest.user, levelParams := [], type := mkConst ``True, value := user })
    let nat := mkConst ``Nat
    for (name, value, safety) in [(`AxiomsTest.swapped, 1, DefinitionSafety.safe), (`AxiomsTest.other, 2, DefinitionSafety.safe), (`AxiomsTest.risky, 3, DefinitionSafety.unsafe)] do
      liftCoreM <| addDecl (.defnDecl { name, levelParams := [], type := nat, value := mkNatLit value, hints := .abbrev, safety })
    match Compiler.implementedByAttr.setParam (← getEnv) `AxiomsTest.swapped `AxiomsTest.other with
    | .ok env => setEnv env
    | .error e => throwError e
    return (← CmVerify.Axioms.problems).2
  unless found.toList == expected.getElems.toList.map (·.getString) do
    throwError "期待と違う: {found}"

-- 公理に頼る定理と、その定理を使う定理の両方を見つける（標準の公理だけを使う定理は、見つけない）
-- 実装を差し替えた定義と、`unsafe` の定義も見つける
#guard_msgs (drop warning) in
#expect_axiom_problems [
  "AxiomsTest.cheat: 使ってはいけない公理を使っている: [sorryAx]",
  "AxiomsTest.risky: `unsafe` で書いている",
  "AxiomsTest.swapped: `implemented_by` で、実装を AxiomsTest.other に差し替えている",
  "AxiomsTest.user: 使ってはいけない公理を使っている: [sorryAx]"]
