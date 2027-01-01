import CmVerify.Item

/-!
# NAT-PANIC-01 への追加: `Err` の値に `unwrap()` を呼んだときの文面

`docs/architecture/codegen/enums-unions/result-option.md` は、`Err` の値に `unwrap()` を呼ぶと、`called unwrap on an Err value` という文面で異常終了すると定めている。
元の `NAT-PANIC-01` は、文面が `panic: ` で始まることだけを確かめている。
-/

namespace CmVerify.Items.Nat.Panic01Unwrap

/-- `Result` の型の組（名前、宣言、型、`Ok` の値、`Err` の値、中身を出す式、その出力） -/
def kinds : List (String × List String × String × String × String × (String → String) × String) := [
  ("int_string", [], "Result<int, string>", "n", "\"bad\"", id, "4"),
  ("string_int", [], "Result<string, int>", "\"good\"", "n", id, "good"),
  ("struct_enum", ["struct Spot { int x; int y; }", "enum Fault { Small, Large }"], "Result<Spot, Fault>", "Spot{x: n, y: 2}", "Fault::Large", fun e => s!"({e}).x", "4") ]

def cases : List ExecCase :=
  kinds.map fun (n, ds, ty, good, bad, view, shown) =>
    { name := s!"unwrap_text_{n}", decls := ds ++ [s!"{ty} make_{n}(int n) \{ if (n > 0) \{ return Result::Ok({good}); } return Result::Err({bad}); }"]
      body := [s!"auto kept = make_{n}(4).unwrap();", s!"println(\"\{{view "kept"}}\");", s!"auto lost = make_{n}(0).unwrap();", s!"println(\"never \{{view "lost"}}\");"]
      expect := [.exact shown "`Ok` の値の `unwrap()`"], ending := .abort ["panic: called unwrap on an Err value"] }

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [{ name := "unwrap-text", cases := cases }]

def item : Item := { id := "NAT-PANIC-01", minCases := 3, exec := batches }

#guard item.minCases == cases.length

end CmVerify.Items.Nat.Panic01Unwrap
