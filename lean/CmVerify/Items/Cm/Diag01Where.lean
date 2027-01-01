import CmVerify.Gen.Basic
import CmVerify.Items.Cm.Diag01.Places
import CmVerify.Items.Cm.Diag01.Rules
import CmVerify.Items.Cm.Diag01Where.Spread
import CmVerify.Items.Cm.Diag01Where.Values

/-!
# CM-DIAG-01 のうち、拒否の診断が、誤りのある行を指すことの検査

- `where_rule_<検査の名前>`: 決まりに反する形（`Names.lean` と `Rules.lean`）と、合わない値を書いた形（`Places.lean`）の診断
- `where_value_<誤りの種類>_<式の形>`: 型の合わない値を、いろいろな形の式で書いたときの診断（`Values.lean`）
- `where_spread_<形>_<誤り>`: 複数の行に分けて書いた宣言と式の、途中の行に書いた誤りの診断（`Spread.lean`）
- `open_value_<誤りの種類>` と `open_spread_<形>`: 誤りの無い形。受理されて動く

指すはずの行は、正しい形と最初に違う行である。
`const` の変数への代入は、代入の行を、`for-in` で反復する構造体のメソッドの誤りは、`for` の行を指す。

根拠は `docs/design/error_handling_policy.md` の「エラーの分類と扱い」（利用者の入力が原因のエラーには、必ず位置を付ける）と、`docs/tutorials/ja/basics/setup.md` の `cm check` の出力例（誤りのある行を示す）である。
-/

namespace CmVerify.Items.Cm.Diag01Where

open CmVerify.Gen CmVerify.Gen.Lines CmVerify.Items.Cm.Diag01

/-- 反する形を、直前にある正しい形と組にする -/
def pairUp (cs : List ExecCase) : List (ExecCase × ExecCase) :=
  (cs.foldl (init := ((none : Option ExecCase), ([] : List (ExecCase × ExecCase)))) fun (last, out) c =>
    if c.ending == .normal then (some c, out)
    else match last with
      | some a => (last, (a, c) :: out)
      | none => (last, out)).2.reverse

/-- 名前の `reject_` の後 -/
def rest (c : ExecCase) : String := (c.name.drop 7).toString

def ruled (cs : List ExecCase) (line : ExecCase → ExecCase → Nat := firstChange) : List ExecCase :=
  (pairUp cs).map fun (a, c) => pointing s!"where_rule_{rest c}" c (line a c)

/-- `const` の変数への代入の行 -/
def writeLine (_ c : ExecCase) : Nat :=
  lineOf c fun l =>
    let t := l.trimAscii.toString
    [" = ", " += ", " *= "].any fun op => match t.splitOn op with
      | [left, _] => left == "a" || left.startsWith "g_"
      | _ => false

def forLine (_ c : ExecCase) : Nat := lineOf c fun l => l.trimAscii.toString.startsWith "for ("

def ruleCases : List ExecCase :=
  ruled againCases ++ ruled (nested.flatMap fun i => (leaving i).take 2) ++ ruled twiceCases ++
  ruled (constRules.flatMap (·.cases "const")) writeLine ++ ruled (compareRules.flatMap (·.cases "compare")) ++ ruled (payloadRules.flatMap (·.cases "payload")) ++
  ruled literalCases ++ ruled (fieldRules.flatMap (·.cases "field")) ++ ruled (iteratorRules.flatMap (·.cases "iterator")) forLine ++ ruled (constexprRules.flatMap (·.cases "constexpr"))

/-- 合わない値を書ける場所（`int` の場所に `string` を、`string` の場所に `int` を書く） -/
def placeCases : List ExecCase :=
  (targets.filter fun t => t.tag == "int" || t.tag == "string").flatMap fun t => (t.bads.take 1).flatMap fun b => places.map fun p =>
    let c := placeRefused p t b
    pointing s!"where_rule_{rest c}" c (firstChange (placeAccepted p t) c)

def batches (_ : Level) (_ : Nat) : List Batch := [
  { name := "where-rule", cases := ruleCases ++ placeCases },
  { name := "where-value", cases := valueCases },
  { name := "where-spread", cases := spreadCases },
  { name := "open-value", cases := openValueCases },
  { name := "open-spread", cases := openSpreadCases }]

def item : Item :=
  { id := "CM-DIAG-01"
    minCases := 1120
    exec := batches }

-- 最低の組み合わせの数は、検査の数と同じである
#guard ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == item.minCases
-- 検査の名前は重ならない
#guard
  let names := (batches .quick 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length
-- 拒否の検査では、指すはずの行がプログラムの中にある
#guard (batches .quick 1).all (·.cases.all fun c => match c.ending with
  | .reject diags => !(diags.any fun d => contains d ".cm:0:")
  | _ => c.name.startsWith "open_")

end CmVerify.Items.Cm.Diag01Where
