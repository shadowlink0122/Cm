import CmVerify
import Solution.Restate

/-!
# 命題の照合で、証明の側になるモジュール

`CmVerify` の全ての定理を、照合のための名前（定理の名前の後ろに `.stmt` を付けたもの）で宣言し直す。
`lake comparator` は、ここの定理の命題が、`Challenge/` に書いた命題と同じであることを確かめる（`scripts/lean/gate/compare.sh`）。
-/

restate_all CmVerify
