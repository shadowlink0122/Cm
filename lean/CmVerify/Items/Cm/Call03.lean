import CmVerify.Items.Cm.Call03.Aliases
import CmVerify.Items.Cm.Call03.Defaults

/-!
# CM-CALL-03: インスタンスメソッドと静的メソッド（プリミティブ型への実装を含む）

インスタンスメソッドと静的メソッドの呼び出しで、レシーバと引数が正しく届き、戻り値が正しく返ることを確かめる。
意味論の定義は `CmVerify/Spec/Method.lean` にあり、検証項目の説明は `docs/design/v0.18.0/lean-items/cm-call-03.md` にある。

方法は、実行の照合だけである。

- 型ごと、引数の並びごと、レシーバの大きさごとの検査は、`Call03/Members.lean` にある
- プリミティブ型への実装の検査は、`Call03/Primitives.lean` と `Call03/Direct.lean` にある
- レシーバの形、enum、ネストした型、ジェネリック構造体、デフォルト引数、文書の例、コンパイルエラーの検査は、`Call03/Extras.lean` にある
- `typedef` の別名を通した検査は、`Call03/Aliases.lean` にある
-/

namespace CmVerify.Items.Cm.Call03

open CmVerify.Gen

/-- `n` 個ずつのまとまりに分ける -/
def chunk (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i}", cases := (cs.drop (i * n)).take n }

/--
別のプログラムにする型。
arm64の `-O2` 以上では、フィールドが `long` の構造体と `string` の構造体を受け取る同じ形のメソッドが1つにまとめられ、大きい構造体の戻り値が別の番地へ書かれるので、`li` と `sti` を分ける。
-/
def apart (k : Kind) : Bool := k.tag == "sti"

def batches (_ : Level) (_ : Nat) : List Batch :=
  chunk "kind" 32 ((kinds.filter (!apart ·)).flatMap kindCases) ++ [{ name := "kind-apart", cases := (kinds.filter apart).flatMap kindCases }] ++ chunk "arity" 15 (rows.flatMap fun r => [rowCase false r, rowCase true r]) ++
  [{ name := "shape", cases := receivers.map receiverCase }] ++ chunk "primitive" 36 primitiveCases ++ [{ name := "primitive-mix", cases := primMixCases ++ placeCases ++ [printInt "int" [-70001, 7], primRow indexOther] },
    { name := "form", cases := formCases }, { name := "call", cases := callRows.map Row.case },
    { name := "type", cases := typeRows.map Row.case ++ boxKinds.map boxCase }, { name := "default", cases := defaultCases ++ staticDefaultCases true ++ selfDefaultCases },
    { name := "example", cases := exampleRows.map Row.case }, { name := "reject", cases := rejects.map rejectCase }, { name := "alias", cases := aliasRows.map Row.case }] ++
  misreadBatches.map (fun (name, cases) => { name := name, cases := cases }) ++ chunk "default-value" 36 soundValueCases ++ argumentCases.map (fun c => { name := c.name.replace "_" "-", cases := [c] }) ++ (brokenCases ++ aliasOddRows.map Row.case).map fun c => { name := c.name.replace "_" "-", cases := [c] }

/-- 全ての検査 -/
def allCases : List ExecCase := (batches .quick 1).flatMap (·.cases)

def item : Item := { id := "CM-CALL-03", minCases := 516, exec := batches }

/-- 検査のソースの全ての行 -/
def sourceLines (c : ExecCase) : List String := (c.decls ++ c.body).flatMap (·.splitOn "\n")

-- 最低の組み合わせの数は、検査の数と同じである
#guard item.minCases == allCases.length
-- 検査の名前と、まとまりの名前は重ならない
#guard (dedup (allCases.map (·.name))).length == allCases.length
#guard (dedup ((batches .quick 1).map (·.name))).length == (batches .quick 1).length
-- 生成するソースの名前は、連続したアンダースコアを含まない
#guard allCases.all fun c => (sourceLines c).all fun l => !Str.hasSub l "__"
-- 出力されるはずの行は、検査の区切りの目印と紛れず、値の決まらない呼び出しを含まない
#guard allCases.all fun c => c.expect.all fun l => !l.text.startsWith "#" && !Str.hasSub l.text "規定しない" && !Str.hasSub l.text "決まらない"
-- コンパイルエラーを期待する検査は、名前が `reject_` で始まり、照合する診断を持つ。ほかの検査は、1行以上を出力する
#guard allCases.all fun c =>
  match c.ending with
  | .reject diags => c.name.startsWith "reject_" && !diags.isEmpty && c.expect.isEmpty
  | _ => !c.name.startsWith "reject_" && !c.expect.isEmpty

end CmVerify.Items.Cm.Call03
