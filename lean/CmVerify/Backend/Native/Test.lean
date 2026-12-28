import CmVerify.Backend.Native

/-!
# 実行ファイルの動かし方の確認

ビルドのときに、`boundedStack` が、スタックの上限を決めてから動かし、終了コードを変えないことを確かめる。
-/

namespace CmVerify.Backend.Native.Test

open CmVerify.Backend

/-- `sh` で `script` を動かした結果の、終了コードと標準出力 -/
def shell (script : String) : IO (Option UInt32 × String) := do
  let (cmd, args) := boundedStack "/bin/sh" #["-c", script]
  let r ← run cmd args
  pure (r.code, r.stdout)

/-- info: (some 3, "8192\n") -/
#guard_msgs in #eval shell "ulimit -s; exit 3"
-- シグナルで終わったときの終了コード（128 + シグナルの番号）も、そのまま返る
/-- info: (some 143, "") -/
#guard_msgs in #eval shell "kill -TERM $$"

end CmVerify.Backend.Native.Test
