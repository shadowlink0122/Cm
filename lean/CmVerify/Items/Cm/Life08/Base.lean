import CmVerify.Item
import CmVerify.Spec.Static
import CmVerify.Spec.Static.Test

/-!
# CM-LIFE-08 の検査の組み立て

関数の動き（`Spec/Static.lean` の `Fn`）と、Cmの宣言と、呼び出しの列から、検査を作る。
呼び出しは1つの文に1つずつ書き、1回ごとに結果を1行で出力する。
-/

namespace CmVerify.Items.Cm.Life08

open CmVerify.Gen
open CmVerify.Spec

/-- 完全に一致する行の並び -/
def exacts (ls : List String) : List Line := ls.map (Line.exact ·)

/-- 文字列の補間の穴（`"{式}"` の形の式） -/
def hole (e : String) : String := "\"{" ++ e ++ "}\""

/-- 結果を `string` の式で出力する文 -/
def out (e : String) : String := s!"println({e});"

/-- 1つの関数を、実引数の並びの順に呼び出す検査（`call` は、実引数から、結果の文字列の式を作る） -/
def seqCase (name : String) (decls : List String) (call : α → String) (f : Static.Fn σ α String) (args : List α) : ExecCase :=
  { name, decls
    body := args.map fun a => out (call a)
    expect := exacts (Static.run f args) }

/-- 幾つかの関数を、番号と実引数の並びの順に呼び出す検査（`calls` の番号は、`fs` の位置） -/
def multiCase (name : String) (decls : List String) (fs : List ((Int → String) × Static.Fn Int Int String)) (calls : List (Nat × Int)) : ExecCase :=
  let get := fun i => fs.getD i (fun _ => "", fun _ => .skip "")
  { name, decls
    body := calls.map fun (i, a) => out ((get i).1 a)
    expect := exacts (Static.runAll (fun i => (get i).2) calls) }

/-- 番号から値を返す関数の本体（最後の値は、条件を付けずに返す） -/
def pick (exprs : List String) : String :=
  " ".intercalate (exprs.zipIdx.map fun (e, i) => if i + 1 == exprs.length then s!"return {e};" else s!"if (k == {i}) \{ return {e}; }")

end CmVerify.Items.Cm.Life08
