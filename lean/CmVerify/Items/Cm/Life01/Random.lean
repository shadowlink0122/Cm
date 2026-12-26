import CmVerify.Gen.Zero.Forms
import CmVerify.Gen.Zero.Source

/-!
# CM-LIFE-01 のうち、疑似乱数で作った型

構造体と固定長配列を入れ子にした型を、疑似乱数で作る（`CmVerify/Gen/Zero/Forms.lean`）。
初期化子を書かずに宣言して、全ての葉（一番内側のフィールドと要素）がゼロ値であることを確かめ、いくつかの葉にだけ値を書いて、残りの葉が変わらないことを確かめる。

- 宣言の場所は、ローカル変数、`static` 変数、宣言子で宣言したグローバルの構造体の、3つである
- 値を書いた後に、内側のブロックで同じ型の変数をもう1つ宣言して、ゼロ値で始まることを確かめる
-/

namespace CmVerify.Items.Cm.Life01

open CmVerify.Gen
open CmVerify.Gen.Zero

/-- 宣言の場所と型の検査（`bits` の立っている桁の葉に、値を書く） -/
def formCase (place : String) (index bits : Nat) (f : Form) : ExecCase :=
  let name := s!"random_{place}_{index}"
  let (outer, setup, v) := match place with
    | "static" => ([], [s!"static {f.type} v;"], "v")
    | "global" => ([s!"struct \{ tiny front; {f.type} v; tiny back; } g_{name};"], [], s!"g_{name}.v")
    | _ => ([], [s!"{f.type} v;"], "v")
  let leaves := f.leaves v
  let numbered := (List.range leaves.length).zip leaves
  let chosen := fun (i : Nat) => bits.testBit i
  let zeros := " ".intercalate (leaves.map (·.2.zero))
  let after := " ".intercalate (numbered.map fun (i, _, k) => if chosen i then k.given else k.zero)
  { name
    decls := [dirty] ++ f.decls ++ outer ++ [fn s!"string {name}()" (setup ++ [s!"string r = {textOf leaves};"] ++
      (numbered.filter (chosen ·.1)).flatMap (fun (i, p, k) => [s!"{k.type} n{i} = {k.source};", s!"{p} = n{i};"]) ++
      ["{", s!"    {f.type} w;", s!"    r = r + \" / \" + {textOf (f.leaves "w")};", "}", s!"return r + \" / \" + {textOf leaves};"])]
    body := ["dirty(5);", s!"println({name}());"]
    expect := [.exact s!"{zeros} / {zeros} / {after}" "ゼロ値 / 内側のブロックの変数 / 値を書いた後"] }

/-- 疑似乱数で作った型の検査（`quick` では、いつも同じ型を使う） -/
def randomCases (level : Level) (seed : Nat) : List ExecCase :=
  let (s, n) := match level with
    | .quick => (20261226, 12)
    | .full => (20261226 + seed, 80)
  let fs := forms s n
  ["local", "static", "global"].flatMap fun place =>
    ((List.range fs.length).zip fs).map fun (i, f) => formCase place i (lcgNext (s + 31 * i + place.length) >>> 40) f

end CmVerify.Items.Cm.Life01
