import CmVerify.Item
import CmVerify.Spec.Closure.Test

/-!
# CM-CALL-05 の検査を作る部品

生成するCmのソースの、小さな書き方の関数を置く。
-/

namespace CmVerify.Items.Cm.Call05

open CmVerify.Gen

/-- 文の並びを1段下げる -/
def indent (ls : List String) : List String := ls.map ("    " ++ ·)

/-- 波括弧で囲んだ文 -/
def braces (head : String) (body : List String) (tail : String := "") : List String := [head ++ " {"] ++ indent body ++ ["}" ++ tail]

/-- 関数の定義 -/
def fn (head : String) (body : List String) : String := "\n".intercalate (braces head body)

/-- 補間の中に式 `e` を書く -/
def hole (e : String) : String := "{" ++ e ++ "}"

/-- 1行を出力する文（`text` は、補間を含むCmの文字列の中身） -/
def say (text : String) : String := "println(\"" ++ text ++ "\");"

/-- 本体と、期待する行を並べた検査 -/
def plain (name : String) (body expect : List String) (decls : List String := []) : ExecCase :=
  { name, decls, body, expect := expect.map (Line.exact ·) }

/-- 型検査のエラーで拒否される検査（`diags` は、診断に含まれるはずの文字列） -/
def reject (name : String) (diags : List String) (body : List String) (decls : List String := []) : ExecCase :=
  { name, decls, body, expect := [], ending := .reject diags }

/-- 文面を定めた文書が無いときに照合する文字列（エラーの診断の先頭と、型検査の診断がソースの位置を示す行の印） -/
def anyDiag : List String := ["error: ", " --> "]

end CmVerify.Items.Cm.Call05
