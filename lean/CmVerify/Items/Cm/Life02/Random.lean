import CmVerify.Gen.Zero.Forms
import CmVerify.Items.Cm.Life02.Loops

/-!
# CM-LIFE-02 のうち、疑似乱数で作った型

構造体と固定長配列を入れ子にした型を、疑似乱数で作る（`CmVerify/Gen/Zero/Forms.lean`）。
ループの本体の中で、全てのフィールドと要素を書いたリテラルで初期化し、いくつかの葉へゼロ値を書く。
次の反復で、また全ての葉が、リテラルの値で始まることを確かめる。
-/

namespace CmVerify.Items.Cm.Life02

open CmVerify.Gen
open CmVerify.Gen.Zero

/-- ループの書き方と型の検査（`bits` の立っている桁の葉に、ゼロ値を書く） -/
def formCase (l : Loop) (index bits : Nat) (f : Form) : ExecCase :=
  let leaves := (List.range (f.leaves "v").length).zip (f.leaves "v")
  let chosen := leaves.filter fun (i, _) => bits.testBit i
  let before := " ".intercalate (leaves.map fun (_, _, k) => k.given)
  let after := " ".intercalate (leaves.map fun (i, _, k) => if bits.testBit i then k.zero else k.given)
  let show_ := s!"r = r + {textOf (f.leaves "v")} + \" / \";"
  looped s!"random_{l.name}_{index}" f.decls (chosen.map (fun (i, _, k) => s!"{k.type} z{i};") ++
      l.around ([s!"{f.type} v = {f.source};", show_] ++ chosen.map (fun (i, p, _) => s!"{p} = z{i};") ++ [show_]))
    (String.join (l.order.map fun _ => s!"{before} / {after} / ") ++ l.rest)

/-- 疑似乱数で作った型の検査（`quick` では、いつも同じ型を使う） -/
def randomCases (level : Level) (seed : Nat) : List ExecCase :=
  let (s, n) := match level with
    | .quick => (20261227, 18)
    | .full => (20261227 + seed, 120)
  let fs := forms s n
  ((List.range fs.length).zip fs).map fun (i, f) => formCase (loops.getD (i % loops.length) default) i (lcgNext (s + 31 * i) >>> 40) f

end CmVerify.Items.Cm.Life02
