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

-- カーネルの検査を止める設定
#guard violations other "set_option debug.skipKernelTC true in\ntheorem t : True := trivial" == [s!"{other}: `debug.skipKernelTC` を書いてはいけない"]
#guard count other "set_option debug.«skipKernelTC» true" == 1

-- 命令や項の処理を足す書き方は、検査の命令を定義するファイルにだけ書ける
#guard violations other "elab \"#x\" : command => pure ()" == [s!"{other}: `elab` を書いてはいけない"]
#guard count other "macro \"x\" : term => `(1)" == 1
#guard count other "run_cmd pure ()" == 1
#guard count other "initialize pure ()" == 1
-- 属性は、書ける一覧にあるものだけを書ける（取り込んだときに処理を動かす `init` は、`initialize` と同じ働きをする）
#guard violations other "@[init] def setup : IO Unit := pure ()" ==
  [s!"{other}: `@[init]` を書いてはいけない（書ける属性は、`lean/README.md` の規則にある）"]
#guard count other "@[inline, init setup] opaque x : Nat" == 1
#guard count other "attribute [init] setup" == 1
#guard count other "attribute\n  [init] setup" == 1
#guard count other "@[«init»] def setup : IO Unit := pure ()" == 1
#guard count other "def a : Nat := b@[init] def setup : IO Unit := pure ()" == 1
#guard count "CmVerify/Witness.lean" "@[init] def setup : IO Unit := pure ()" == 1
-- 命令、項、作戦の処理を足す属性
#guard count other "@[builtin_command_elab kind] def f : Nat := 0" == 1
#guard count other "@[tactic kind] def f : Nat := 0" == 1
#guard count other "@[specialize, app_unexpander f] def g : Nat := 0" == 1
#guard count other "@[tactic a] def f : Nat := 0\n@[tactic b] def g : Nat := 0" == 1
-- 単語として違反にした名前は、属性としては重ねて出さない
#guard count other "@[command_elab kind] def f : Nat := 0" == 1
#guard count "CmVerify/Witness.lean" "@[command_elab kind] def f : Nat := 0" == 0
-- 書ける属性
#guard count other "@[simp, cm_spec, inline] def f : Nat := 0" == 0
#guard count other "@[simp ←, grind =] theorem t : True := trivial" == 0
#guard count other "@[deprecated f (since := \"2026-12-29\"), reducible] def g : Nat := 0" == 0
#guard count other "attribute [simp] f" == 0
#guard count other "attribute [local simp] f" == 0
#guard count other "attribute [-simp] f" == 0
#guard count other "attribute [cm_spec_proc] Nat.reduceAdd" == 0
-- `init` という名前の変数と、名前付きの引数は、属性にしない
#guard count other "def f (init : Nat) : List Nat := [init]" == 0
#guard count other "def f (xs : List Nat) : Nat := xs.foldl (init := 0) (· + ·)" == 0
-- `simp` の中で動く処理を足す書き方は、証明の道具を定義するファイルにだけ書ける
#guard count other "simproc_decl p (_) := fun _ => pure .continue" == 1
#guard count other "simproc_pattern% _ => p" == 1
#guard count "CmVerify/Proof/Norm.lean" "simproc_decl p (_) := fun _ => pure .continue" == 0
-- `#eval` は、`Test.lean` という名前のファイルにだけ書ける
#guard violations other "#eval 1" == [s!"{other}: `#eval` を書いてはいけない（`Test.lean` という名前のファイルにだけ書ける）"]
#guard count other "#guard_msgs in #eval! f" == 1
#guard count "CmVerify/Backend/X/Test.lean" "#eval 1" == 0
#guard count other "def evalAll : Nat := 0" == 0
-- 項や作戦の中で処理を動かす書き方も同じ
#guard count other "def t : Nat := by_elab pure (Lean.mkNatLit 1)" == 1
#guard count other "theorem t : True := by run_tac pure ()" == 1
#guard count "CmVerify/Witness.lean" "elab \"#x\" : command => pure ()" == 0
#guard count other "def f := Lean.Elab.Command.elabCommand" == 0

/-- 命題のファイルの違反から、パスを除いたもの -/
def shape (text : String) : List String := (violations challenge text).map fun v => (v.drop (challenge.length + 2)).toString

-- 命題のファイルに書ける形
#guard shape "import CmVerify.Spec.X\n\nnamespace A\n\nvariable {α : Type}\n\ntheorem t.stmt (n : Nat) :\n    n = n := sorry\n\nend A\n" == []
#guard shape "-- 注釈\ntheorem t.stmt : \"x := sorry\" = \"x := sorry\" := sorry" == []
-- 命題でない定理と、`:= sorry` で終わらない命題
#guard shape "theorem t : True := sorry" == ["1 行: 命題の名前（t）は、`.stmt` で終える"]
#guard shape "theorem t.stmt : True := by sorry" ==
  ["`sorry` を書いてはいけない", "`by` を書いてはいけない", "最後の命題が `:= sorry` で終わっていない"]
#guard shape "theorem t.stmt : True :=\n  sorry" == ["`sorry` を書いてはいけない", "最後の命題が `:= sorry` で終わっていない"]
#guard shape "theorem t.stmt : True := trivial\ntheorem u.stmt : True := sorry" == ["2 行: 前の命題が `:= sorry` で終わっていない"]
-- 命題を文面に書かずに作る書き方
#guard shape "theorem t.stmt : type_of% @t := sorry" == ["名前の直後に `%` を付けた書き方（`type_of%` など）を書いてはいけない（剰余は、`%` の前に空白を入れる）"]
#guard shape "theorem t.stmt : value_of% t := sorry" == ["名前の直後に `%` を付けた書き方（`type_of%` など）を書いてはいけない（剰余は、`%` の前に空白を入れる）"]
#guard shape "theorem t.stmt : by_elab pure (Lean.mkConst `True) := sorry" == ["`by_elab` を書いてはいけない"]
-- 剰余は、`%` の前に空白を入れれば書ける
#guard shape "theorem t.stmt (n : Nat) : n % 2 = n % 2 := sorry" == []
-- 命題のほかの宣言（字下げした行から始める書き方を含む）
#guard shape "axiom t : False" == ["`axiom` を書いてはいけない", "1 行: 命題のファイルに書けない行（`axiom`）"]
#guard shape "def helper : Prop := True" == ["1 行: 命題のファイルに書けない行（`def`）"]
#guard shape "run_cmd pure ()" == ["`run_cmd` を書いてはいけない", "1 行: 命題のファイルに書けない行（`run_cmd`）"]
#guard shape "theorem t.stmt : True := sorry\n  alias u.stmt := u" == ["2 行: 字下げした行は、命題の中にだけ書ける"]
#guard shape "variable (h : True := sorry)" == ["`sorry` を書いてはいけない"]
#guard shape "theorem t.stmt (h : True := sorry) : True := sorry" == ["`sorry` を書いてはいけない"]
#guard shape "open A in theorem t : True := sorry" == ["1 行: 命題は、行の初めの `theorem` で始める"]

-- 命題を取り込めるのは、命題のファイルだけ
#guard violations spec "import Challenge.Spec.X" == [s!"{spec}: `Challenge` を取り込んではいけない"]
#guard count "Solution.lean" "import Challenge" == 1
#guard count "Challenge.lean" "import Challenge.Spec.X" == 0
#guard count spec "import CmVerify.Spec.Challenge" == 0
-- `import` の後で改行する書き方、1行に2つ書く書き方、`«»` で囲んだ名前も見つける
#guard count spec "import\n  Challenge.Spec.X" == 1
#guard count spec "import CmVerify.Str import Challenge.Spec.X" == 1
#guard count spec "import «Challenge».Spec.X" == 1
#guard count spec "import all Challenge.Spec.X" == 1
-- 名前に `Challenge` を含むだけのファイルは、命題のファイルにしない
#guard count "CmVerify/Spec/Challenge.lean" "theorem t : True := sorry" == 1

end CmVerify.Meta.Test
