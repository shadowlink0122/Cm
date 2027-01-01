import CmVerify.Item

/-!
# NAT-LIMIT-01 への追加: 最適化レベルの指定の範囲

`docs/architecture/codegen-native/llvm-optimization.md` は、`-O<n>` は `0` から `3` だけを受け付けると定めている。
範囲の外の指定は、範囲を書いた診断を出して、コンパイルを止めることを確かめる（検証が付ける正しい指定の後ろに、もう1つ書く）。
-/

namespace CmVerify.Items.Nat.Limit01Level

def wrong : List (String × String) := [
  ("four", "-O4"), ("nine", "-O9"), ("ten", "-O10"), ("letter", "-O3x"), ("negative", "-O-1"), ("size", "-Os"), ("smallest", "-Oz"), ("fast", "-Ofast") ]

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  wrong.map fun (n, flag) =>
    { name := s!"level-{n}", flags := [flag]
      cases := [{ name := s!"refused_level_{n}", body := ["println(\"ran\");"], expect := [], ending := .reject ["optimization level"] }] }

def item : Item := { id := "NAT-LIMIT-01", minCases := 8, exec := batches }

#guard item.minCases == wrong.length

end CmVerify.Items.Nat.Limit01Level
