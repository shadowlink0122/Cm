import CmVerify.Item
import CmVerify.Spec.Assert.Test

/-!
# CM-BUILTIN-06 の、検査の作り方

プログラムの動作の並び（`Spec/Assert.lean` の `Act`）から、標準出力の行、終了コード、標準エラー出力の文面の期待値を求める。

- `assert` が失敗する検査は、終了コードが `1` であることを確かめる
- `panic` で止まる検査は、終了コードが `0` でないことと、標準エラー出力の文面を確かめる
- 止まる検査は、1つずつ別のプログラムにする（枠組みが行う）
-/

namespace CmVerify.Items.Cm.Builtin06

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Assert (Act)

def exacts (ls : List String) : List Line := ls.map (Line.exact ·)

/-- 動作の並びから求めた、標準出力の行 -/
def expected (acts : List Act) : List Line := exacts (Assert.rows (Assert.run acts).1)

/-- 動作の並びから求めた、終わり方 -/
def ending (acts : List Act) : Ending :=
  match (Assert.run acts).2 with
  | .done => .normal
  | .failed => .stop 1
  | .panicked text => .abort [text]

/-- 検査を作る（`uses` は、`std::debug` から取り込む名前） -/
def script (name : String) (decls body : List String) (acts : List Act) (uses : List String := ["assert", "panic"]) : ExecCase :=
  { name, imports := "std::io::print" :: uses.map ("std::debug::" ++ ·), decls, body, expect := expected acts, ending := ending acts }

/-- 出力の並びを、動作の並びにする -/
def outs (ls : List String) : List Act := ls.map Act.out

/-- 行を並べて、1つの文字列にする -/
def text (ls : List String) : String := "\n".intercalate ls

/-- 関数の宣言（`head` は、本体の前まで） -/
def fnOf (head : String) (body : List String) : String := text ([head ++ " {"] ++ body.map ("    " ++ ·) ++ ["}"])

#guard expected [.out "a\n", .assert false "m", .out "b\n"] |>.map (·.text) |> (· == ["a", "assertion failed: m"])
#guard ending [.assert false "m"] == .stop 1 && ending [.panic "m"] == .abort ["panic: m"] && ending [.assert true "m"] == .normal

end CmVerify.Items.Cm.Builtin06
