import CmVerify.Items.Cm.Gen07.Base

/-!
# CM-GEN-07 で使う、手で書いたプログラムの表

表の1行は、宣言、`main` の文、期待する行の組である。

- `@` は、検査の名前に置き換える（1つのプログラムに並べる検査の、宣言の名前が重ならないようにする）
- `‹5›` は、マクロの初期化子の値で、書き方（`Form`）に合わせて、リテラルか、同じ値を作る式に置き換える
-/

namespace CmVerify.Items.Cm.Gen07

open CmVerify.Gen
open CmVerify.Gen.Constant

/-- 手で書いた検査 -/
structure Row where
  name : String
  decls : List String := []
  body : List String
  expect : List String
  /-- 初期化子の書き方（`‹…›` を使わない行は、1つにする） -/
  forms : List Form := [.bare]
  deriving Inhabited

/-- 値の初期化子（整数、`bool`、文字のほかは、そのまま書く） -/
def fillValue (f : Form) (s : String) : String :=
  match f with
  | .bare => s
  | .made =>
    match s.toInt? with
    | some v => s!"{v - 1} + 1"
    | none =>
      if s == "true" then "1 < 2" else if s == "false" then "2 < 1"
      else match s.toList with
        | ['\'', c, '\''] => s!"{c.toNat} as char"
        | _ => s

/-- `‹…›` と `@` を置き換える -/
def fill (f : Form) (name : String) (s : String) : String :=
  let parts := s.splitOn "‹"
  let rest := (parts.drop 1).map fun p =>
    match p.splitOn "›" with
    | v :: tail => fillValue f v ++ "›".intercalate tail
    | [] => ""
  (parts.headD "" ++ String.join rest).replace "@" name

/-- 表の1行から検査を作る（書き方が2つあるときは、名前の後ろに書き方を付ける） -/
def Row.cases (tag : String) (r : Row) : List ExecCase := r.forms.map fun f =>
  let name := s!"{tag}_{r.name}" ++ (if r.forms.length > 1 then s!"_{f.tag}" else "")
  let id := r.name ++ (if f == .made then "_m" else "")
  { name, decls := r.decls.map (fill f id), body := r.body.map (fill f id), expect := r.expect.map (.exact ·) }

/-- 2通りの書き方で書く行 -/
def both (name : String) (decls body expect : List String) : Row := { name, decls, body, expect, forms := Form.all }

/-- 1通りの書き方で書く行 -/
def once (name : String) (decls body expect : List String) : Row := { name, decls, body, expect }

#guard fill .made "x" "macro int N_@ = ‹5›;" == "macro int N_x = 4 + 1;"
#guard fill .bare "x" "macro int N_@ = ‹-5›; macro bool B_@ = ‹true›;" == "macro int N_x = -5; macro bool B_x = true;"
#guard fill .made "x" "macro char L_@ = ‹'b'›; macro bool B_@ = ‹false›;" == "macro char L_x = 98 as char; macro bool B_x = 2 < 1;"

end CmVerify.Items.Cm.Gen07
