import CmVerify.Item
import CmVerify.Spec.Construct.Test

/-!
# CM-CONV-12 の、検査に共通の部品

コンストラクタの呼び出しの形と、検査が出力する行の書き方を定める。

呼び出しの形は、次の3つである。

- 宣言の形: `T x(args);`（`docs/tutorials/ja/types/structs.md` の「引数付きコンストラクタ」）
- 初期化子の形: `T x = T(args);`
- `auto` の形: `auto x = T(args);`

式の形の `T(args)` は、`docs/tutorials/ja/types/ownership.md` が「コンストラクタ呼び出し」を「コピー元が残らない一時値」と書いていることから、宣言の形と同じコンストラクタを同じ実引数で呼んで作った値になる式として扱う。
-/

namespace CmVerify.Items.Cm.Conv12

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Construct

/-- 文字列 `s` が `sub` を含むかどうか -/
def hasText (s sub : String) : Bool := (s.splitOn sub).length > 1

/-- 呼び出しの形 -/
inductive Form where
  /-- 宣言の形 `T x(args);` -/
  | decl
  /-- 初期化子の形 `T x = T(args);` -/
  | init
  /-- `auto` の形 `auto x = T(args);` -/
  | auto
  deriving Repr, DecidableEq, BEq

namespace Form

/-- 検査の名前に使う名前 -/
def name : Form → String
  | .decl => "decl"
  | .init => "init"
  | .auto => "auto"

/-- 全ての形 -/
def all : List Form := [.decl, .init, .auto]

/-- 型 `ty` のコンストラクタを実引数 `args` で呼んで、変数 `x` を作る文 -/
def stmt (f : Form) (ty x : String) (args : List String) : String :=
  let a := ", ".intercalate args
  match f with
  | .decl => s!"{ty} {x}({a});"
  | .init => s!"{ty} {x} = {ty}({a});"
  | .auto => s!"auto {x} = {ty}({a});"

end Form

/-- 仮引数の並び（`int a0, long a1`） -/
def paramList (tys : List String) : String :=
  ", ".intercalate (tys.zipIdx.map fun (t, i) => s!"{t} a{i}")

/-- 補間の中に式 `e` を書く（`{e}`） -/
def hole (e : String) : String := "{" ++ e ++ "}"

/-- 式の並びを、空白で区切って1行に出力する文 -/
def printAll (exprs : List String) : String :=
  "println(\"" ++ " ".intercalate (exprs.map hole) ++ "\");"

/--
コンパイルエラーを期待する検査で、コンパイラの出力に含まれるはずの文字列。

- `error: ` は、エラーの診断の先頭である
- ` --> ` は、型検査の診断が、ソースの位置を示す行に出す（リンクエラーとコード生成のエラーの出力には無い）

コンストラクタの実引数の診断の文面を定めた文書は無いので、文面は照合しない。
-/
def rejectDiags : List String := ["error: ", " --> "]

#guard Form.decl.stmt "Res" "a" ["7"] == "Res a(7);"
#guard Form.decl.stmt "Res" "a" [] == "Res a();"
#guard Form.init.stmt "Res" "a" ["7", "8"] == "Res a = Res(7, 8);"
#guard Form.auto.stmt "Res" "r" ["8"] == "auto r = Res(8);"
#guard paramList ["int", "long"] == "int a0, long a1"
#guard paramList [] == ""
#guard printAll ["x.a", "x.b"] == "println(\"{x.a} {x.b}\");"

end CmVerify.Items.Cm.Conv12
