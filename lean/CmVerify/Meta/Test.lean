import CmVerify.Meta

/-!
# 検証の仕組み自体の規則の検査の確認

ビルドのときに、禁止した書き方を1つずつ含むソースが、違反になることを確かめる。
-/

namespace CmVerify.Meta.Test

open CmVerify.Meta

/-- 意味論でも命題でもないファイルの名前 -/
def other : String := "CmVerify/Gen/X.lean"

/-- 意味論のファイルの名前 -/
def spec : String := "CmVerify/Spec/X.lean"

/-- 命題のファイルの名前 -/
def challenge : String := "Challenge/Spec/X.lean"

/-- 違反の数 -/
def count (path text : String) : Nat := (violations path text).length

-- 禁止した書き方が無ければ、違反は無い
#guard count other "theorem t : True := trivial" == 0

-- 証明を素通りさせる書き方
#guard violations other "theorem t : True := sorry" == [s!"{other}: `sorry` を書いてはいけない"]
#guard count other "theorem t : True := by admit" == 1
#guard count other "axiom t : False" == 1

-- カーネルが確かめない計算
#guard count other "theorem t : 1 = 1 := by native_decide" == 1
#guard count other "theorem t : 1 = 1 := by decide +native" == 1

-- Leanの外の実装へ差し替える書き方
#guard count other "unsafe def f : Nat := 0" == 1
#guard count other "@[implemented_by g] def f : Nat := 0" == 1
#guard count other "@[extern \"f\"] def f : Nat := 0" == 1

-- 停止しない定義は、意味論にだけ書けない
#guard count spec "partial def f (n : Nat) : Nat := f n" == 1
#guard count "CmVerify/Target/X.lean" "partial def f (n : Nat) : Nat := f n" == 1
#guard count other "partial def f (n : Nat) : Nat := f n" == 0

-- 注釈と文字列の中身は調べない
#guard count other "-- sorry\n/- axiom -/\ndef s := \"native_decide\"" == 0
-- 名前の一部は、禁止した単語にしない
#guard count other "def sorryCount : Nat := 0" == 0

-- 命題のファイルは、定理の証明としての `:= sorry` だけを許す
#guard count challenge "theorem t.stmt : True := sorry" == 0
#guard count challenge "theorem t.stmt : True := by sorry" == 1
#guard count challenge "theorem t.stmt : True :=\n  sorry" == 1
#guard count challenge "axiom t : False" == 1

-- 命題を取り込めるのは、命題のファイルだけ
#guard violations spec "import Challenge.Spec.X" == [s!"{spec}: `Challenge` を取り込んではいけない"]
#guard count "Solution.lean" "import Challenge" == 1
#guard count "Challenge.lean" "import Challenge.Spec.X" == 0
#guard count spec "import CmVerify.Spec.Challenge" == 0
-- 名前に `Challenge` を含むだけのファイルは、命題のファイルにしない
#guard count "CmVerify/Spec/Challenge.lean" "theorem t : True := sorry" == 1

end CmVerify.Meta.Test
