import CmVerify.Backend.Native

/-!
# 実行ファイルの動かし方と、診断の表示の確認

ビルドのときに、次のことを確かめる。

- `boundedStack` が、スタックの上限を決めてから動かし、終了コードを変えない
- `withoutDir` が、作業用のフォルダのパスだけを除く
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

-- ファイルの名前と位置は残り、ほかのフォルダのパスは変わらない
#guard withoutDir "/tmp/work" "error: x\n  --> /tmp/work/util/shop.cm:3:1" == "error: x\n  --> util/shop.cm:3:1"
#guard withoutDir "/tmp/work" "error: x\n  --> /tmp/other/shop.cm:3:1" == "error: x\n  --> /tmp/other/shop.cm:3:1"

end CmVerify.Backend.Native.Test
