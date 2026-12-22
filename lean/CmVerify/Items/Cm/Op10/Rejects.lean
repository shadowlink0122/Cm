import CmVerify.Item
import CmVerify.Spec.Step

/-!
# CM-OP-10 の、コンパイラが拒否する `++` と `--`

`docs/tutorials/ja/basics/variables.md` の「const修飾子」と「constの変更」は、`const` の変数を変更できない（`MAX = 200;` は「エラー: const変数は変更不可」）と定めている。
`++` と `--` は対象の変数を書き換えるので、`const` の変数を対象にした `++` と `--` を、コンパイラが拒否することを確かめる。

- `reject_<前置か後置>_<向き>_const_<型>`: `const` のローカル変数を対象にする
- `reject_<前置か後置>_<向き>_const_global_<型>`: `const` のグローバル変数を対象にする

`char`、`bool`、`string`、ポインタを対象にした `++` と `--` は、受理するかどうかを定めた文書が無いので、確かめない。
-/

namespace CmVerify.Items.Cm.Op10

open CmVerify.Spec
open CmVerify.Spec.Step (Dir Fix)

/-- 診断に含まれるはずの文字列（`const` の変数を変更できないというエラー） -/
def constDiag : List String := ["error: ", "Cannot modify const variable"]

/-- `const` のローカル変数を対象にした演算が拒否されることを確かめる検査（`useValue` が真のときは、演算を式として使う） -/
def rejectLocalCase (f : Fix) (d : Dir) (ty init : String) (useValue : Bool) : ExecCase :=
  let e := Step.expr f d "k"
  { name := s!"reject_{f.name}_{d.name}_const_{ty}"
    body := [s!"const {ty} k = {init};"] ++
      (if useValue then [s!"{ty} y = {e};", "println(\"{y}\");"] else [s!"{e};", "println(\"{k}\");"])
    expect := []
    ending := .reject constDiag }

/-- `const` のグローバル変数を対象にした演算が拒否されることを確かめる検査 -/
def rejectGlobalCase (f : Fix) (d : Dir) (ty init : String) : ExecCase :=
  let g := s!"STEP_LIMIT_{ty}"
  { name := s!"reject_{f.name}_{d.name}_const_global_{ty}"
    decls := [s!"const {ty} {g} = {init};"]
    body := [s!"{Step.expr f d g};", s!"println(\"\{{g}}\");"]
    expect := []
    ending := .reject constDiag }

/-- コンパイラが拒否することを確かめる検査の全て -/
def rejectCases : List ExecCase := [
  rejectLocalCase .post .inc "int" "5" false,
  rejectLocalCase .pre .inc "long" "5" true,
  rejectLocalCase .post .dec "utiny" "5" true,
  rejectLocalCase .pre .dec "short" "5" false,
  rejectLocalCase .post .inc "double" "1.5" false,
  rejectGlobalCase .pre .inc "int" "5",
  rejectGlobalCase .post .dec "ulong" "5" ]

#guard (rejectLocalCase .post .inc "int" "5" false).body == ["const int k = 5;", "k++;", "println(\"{k}\");"]
#guard (rejectLocalCase .pre .inc "long" "5" true).body == ["const long k = 5;", "long y = ++k;", "println(\"{y}\");"]
#guard (rejectGlobalCase .post .dec "ulong" "5").decls == ["const ulong STEP_LIMIT_ulong = 5;"]

end CmVerify.Items.Cm.Op10
