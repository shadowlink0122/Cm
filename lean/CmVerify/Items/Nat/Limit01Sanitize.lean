import CmVerify.Item

/-!
# NAT-LIMIT-01 への追加: サニタイザの名前の範囲

`docs/architecture/slices/bounds-checking.md` は、`--sanitize=` に書ける値は `address`、`thread`、`memory`、`bounds`、`undefined` だけであると定めている。
それ以外の値を含む指定は、診断を出して、コンパイルを止めることを確かめる。
-/

namespace CmVerify.Items.Nat.Limit01Sanitize

def wrong : List (String × String) := [
  ("unknown", "foo"), ("empty", ""), ("leak", "leak"), ("upper", "ADDRESS"), ("short", "addr"), ("longer", "addresses"), ("bound", "bound"), ("second", "bounds,foo"), ("first", "foo,bounds"),
  ("trailing", "bounds,"), ("leading", ",bounds"), ("space", " bounds"), ("number", "1"), ("all", "all"), ("star", "*") ]

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  wrong.map fun (n, value) =>
    { name := s!"sanitizer-{n}", flags := [s!"--sanitize={value}"]
      cases := [{ name := s!"refused_sanitizer_{n}", body := ["println(\"ran\");"], expect := [], ending := .reject ["sanitizer"] }] }

def item : Item := { id := "NAT-LIMIT-01", minCases := 15, exec := batches }

#guard item.minCases == wrong.length

end CmVerify.Items.Nat.Limit01Sanitize
