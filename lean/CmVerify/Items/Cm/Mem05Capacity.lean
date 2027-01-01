import CmVerify.Item

/-!
# CM-MEM-05 への追加: スライスの容量の増え方

`docs/architecture/codegen/strings-slices/slice-ops.md` と `docs/architecture/slices/runtime-representation.md` は、次のように定めている。

- 要素を書いたリテラルの容量は、要素の数になる（空のリテラルは、既定の `4`）
- `push` で足りなくなると、容量は2倍（少なくとも `4`）になる
- `clear` は長さだけを `0` にし、容量は変わらない

元の `CM-MEM-05` は、容量が長さより小さくならないことだけを確かめている。
-/

namespace CmVerify.Items.Cm.Mem05Capacity

/-- 要素の型（名前、宣言、型、`i` 番目の要素の式） -/
def elems : List (String × List String × String × (Nat → String)) := [
  ("utiny", [], "utiny", toString), ("int", [], "int", toString), ("long", [], "long", toString), ("double", [], "double", fun i => s!"{i}.5"), ("string", [], "string", fun i => s!"\"s{i}\""),
  ("struct", ["struct Trio { long a; long b; int c; }"], "Trio", fun i => s!"Trio\{a: {i}, b: 2, c: 3}") ]

/-- 初めの要素の数 -/
def counts : List Nat := [0, 1, 2, 3, 5, 8]

/-- `n` 個から始めて、`k` 個を足した後の長さと容量 -/
def grown (n : Nat) : Nat → Nat × Nat
  | 0 => (n, if n == 0 then 4 else n)
  | k + 1 => let (len, cap) := grown n k; (len + 1, if len == cap then max 4 (cap * 2) else cap)

#guard (grown 5 1, grown 5 6, grown 1 1, grown 0 5) == ((6, 10), (11, 20), (2, 4), (5, 8))

/-- 足す個数（2回以上、容量が増える） -/
def added (n : Nat) : Nat := n * 3 + 5

def case (e : String × List String × String × (Nat → String)) (n : Nat) : ExecCase :=
  let (name, ds, ty, at') := e
  { name := s!"capacity_{name}_{n}", decls := ds
    body := [s!"{ty}[] xs = [{", ".intercalate ((List.range n).map at')}];", "println(\"{xs.len()} {xs.cap()}\");", s!"{ty} extra = {at' 9};", s!"for (int i = 0; i < {added n}; i++) \{", "    xs.push(extra);", "    println(\"{xs.len()} {xs.cap()}\");", "}", "xs.clear();", "println(\"{xs.len()} {xs.cap()}\");"]
    expect := ((List.range (added n + 1)).map fun k => let (len, cap) := grown n k; .exact s!"{len} {cap}" s!"{n} 個のリテラルに {k} 個を足した後の長さと容量") ++
      [.exact s!"0 {(grown n (added n)).2}" "`clear` の後の長さと容量"] }

def batches (_ : Gen.Level) (_ : Nat) : List Batch :=
  elems.map fun e => { name := s!"capacity-{e.1}", cases := counts.map (case e) }

def item : Item := { id := "CM-MEM-05", minCases := 36, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Mem05Capacity
