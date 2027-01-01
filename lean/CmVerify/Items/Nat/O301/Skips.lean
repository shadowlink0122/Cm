import CmVerify.Str

/-!
# テストのスイートの、スキップの指定

`tests/` の `.skip` のファイルを読む（書式は `tests/runner/execute.sh` の `match_skip_pattern` に合わせる）。
1行に1つの条件を `backend[-o<n>][:os[:arch]]` の形で書き、`#` から後ろは注釈である。
-/

namespace CmVerify.Items.Nat.O301

/-- スキップの条件（書いていない部分は、どれにも当てはまる） -/
structure Condition where
  backend : String
  opt : Option Nat := none
  os : Option String := none
  arch : Option String := none
  deriving BEq, Repr, Inhabited

/-- 1つの条件を読む -/
def conditionOf (text : String) : Condition :=
  let parts := text.splitOn ":"
  let head := parts.headD ""
  let level := ["0", "1", "2", "3"].find? fun n => head.endsWith ("-o" ++ n)
  { backend := if level.isSome then Str.dropLast head 3 else head, opt := level.bind (·.toNat?), os := parts[1]?, arch := parts[2]? }

/-- ファイルにある条件（注釈だけのファイルでは、空になる） -/
def conditionsOf (text : String) : List Condition :=
  ((text.splitOn "\n").map fun l => Str.trim ((l.splitOn "#").headD "")).filter (!·.isEmpty) |>.map conditionOf

/-- nativeのテストを、機械の種類を限ってスキップする条件か -/
def Condition.limited (c : Condition) : Bool := c.backend == "llvm" && c.os.isSome

#guard conditionsOf "# 理由\nllvm-o3:linux:x86_64\n" == [{ backend := "llvm", opt := some 3, os := some "linux", arch := some "x86_64" }]
#guard conditionsOf "interpreter\njit\nllvm  # 全ての機械\nllvm-wasm:linux\n" == [{ backend := "interpreter" }, { backend := "jit" }, { backend := "llvm" }, { backend := "llvm-wasm", os := some "linux" }]
#guard conditionsOf "# 理由だけ\n" == []
#guard (conditionsOf "llvm\nllvm-wasm:linux\nllvm-o3:linux:x86_64\nllvm:darwin\n").map (·.limited) == [false, false, true, true]

end CmVerify.Items.Nat.O301
