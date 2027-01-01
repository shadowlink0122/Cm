import CmVerify.Item

/-!
# CM-LIFE-06 への追加: 入れ子の `Vector` の要素のデストラクタ

`docs/architecture/memory/drop-and-ownership.md` は、`Vector` を破棄すると要素のデストラクタも実行し、入れ子が何段あっても、一番内側の要素まで実行すると定めている。
一番内側の要素の型にデストラクタを付けて、実行した回数と、番号の合計を数える。

| 名前の始まり | 形 |
|---|---|
| `vector_<段数>_` | 1段から4段の入れ子を、関数の終わり、ブロックの終わり、ループの反復の終わり、途中の `return` で破棄する |
| `vector_wide_` | 2段の入れ子で、要素の数を変える |
| `vector_field_` | 構造体のフィールドに置いた `Vector` |
-/

namespace CmVerify.Items.Cm.Life06Vector

/-- 検査の名前ごとに別の、デストラクタを持つ型と、数える変数 -/
def tracked (n : String) : List String := [
  s!"int closed_{n} = 0;", s!"int closed_sum_{n} = 0;", s!"struct Res{n} \{ int id; }", s!"impl Res{n} \{ self(int id) \{ self.id = id; } ~self() \{ closed_{n} = closed_{n} + 1; closed_sum_{n} = closed_sum_{n} + self.id; } }" ]

/-- `d` 段の `Vector` の型 -/
def vecTy (n : String) : Nat → String
  | 0 => s!"Res{n}"
  | d + 1 => s!"Vector<{vecTy n d}>"

/-- `d` 段の `Vector` を `v<d>` に作る文（各段の要素の数は `w`、番号は位置を10進で並べたもの） -/
def fill (n : String) (w : Nat → Nat) : Nat → String → List String
  | 0, _ => []
  | 1, code => [s!"{vecTy n 1} v1();", s!"for (int i1 = 0; i1 < {w 1}; i1++) \{", s!"    Res{n} r({code} * 10 + i1);", "    v1.push(move r);", "}"]
  | d + 2, code =>
    let i := s!"i{d + 2}"
    [s!"{vecTy n (d + 2)} v{d + 2}();", s!"for (int {i} = 0; {i} < {w (d + 2)}; {i}++) \{"] ++ (fill n w (d + 1) s!"({code} * 10 + {i})").map ("    " ++ ·) ++ [s!"    v{d + 2}.push(move v{d + 1});", "}"]

/-- 番号の全て -/
def codes (w : Nat → Nat) : Nat → Nat → List Nat
  | 0, code => [code]
  | d + 1, code => (List.range (w (d + 1))).flatMap fun i => codes w d (code * 10 + i)

def total (ns : List Nat) : Nat := ns.foldl (· + ·) 0

#guard codes (fun _ => 2) 2 1 == [100, 101, 110, 111]

/-- 途中で破棄された数を確かめる行 -/
def alive (n : String) (d : Nat) : String := s!"println(\"\{v{d}.len()} \{closed_{n}}\");"

def report (n : String) : String := s!"println(\"\{closed_{n}} \{closed_sum_{n}}\");"

def vecImport : List String := ["std::collections::vector::Vector"]

def depthCases (d : Nat) : List ExecCase :=
  let w := fun (_ : Nat) => 2
  let all := codes w d 1
  let mk := fun (place : String) (k : Nat) (ds : String → List String) (body : String → List String) (before : List Nat) =>
    let n := s!"{place}{d}"
    ({ name := s!"vector_{d}_{place}", imports := vecImport, decls := tracked n ++ ds n, body := body n ++ [report n]
       expect := before.map (fun c => .exact s!"2 {c}" "要素の数と、破棄する前の回数") ++ [.exact s!"{k * all.length} {k * total all}" "実行したデストラクタの回数と、番号の合計"] } : ExecCase)
  [ mk "function" 1 (fun n => ["\n".intercalate ([s!"void build_{n}() \{"] ++ (fill n w d "1" ++ [alive n d]).map ("    " ++ ·) ++ ["}"])]) (fun n => [s!"build_{n}();"]) [0],
    mk "block" 1 (fun _ => []) (fun n => ["{"] ++ (fill n w d "1" ++ [alive n d]).map ("    " ++ ·) ++ ["}"]) [0],
    mk "loop" 3 (fun _ => []) (fun n => ["for (int turn = 0; turn < 3; turn++) {"] ++ (fill n w d "1" ++ [alive n d]).map ("    " ++ ·) ++ ["}"]) [0, all.length, 2 * all.length],
    mk "early" 1 (fun n => ["\n".intercalate ([s!"int build_{n}(int k) \{"] ++ (fill n w d "1" ++ [alive n d, s!"if (k > 0) \{ return v{d}.len(); }", "println(\"late\");", "return 0;"]).map ("    " ++ ·) ++ ["}"])]) (fun n => [s!"int got = build_{n}(1);"]) [0] ]

def wideCases : List ExecCase :=
  ([0, 1, 3, 5].flatMap fun (a : Nat) => [0, 1, 5].map fun (b : Nat) => (a, b)).map fun (a, b) =>
    let w := fun (d : Nat) => if d == 2 then a else b
    let n := s!"wide{a}{b}"
    let all := codes w 2 1
    { name := s!"vector_wide_{a}_{b}", imports := vecImport, decls := tracked n, body := ["{"] ++ (fill n w 2 "1" ++ [alive n 2]).map ("    " ++ ·) ++ ["}", report n]
      expect := [.exact s!"{a} 0" "要素の数と、破棄する前の回数", .exact s!"{all.length} {total all}" "実行したデストラクタの回数と、番号の合計"] }

def fieldCases : List ExecCase := [1, 2, 3].map fun d =>
  let n := s!"field{d}"
  let w := fun (_ : Nat) => 2
  let all := codes w d 1
  { name := s!"vector_field_{d}", imports := vecImport, decls := tracked n ++ [s!"struct Shelf{n} \{ int id; {vecTy n d} rows; }"]
    body := ["{"] ++ (fill n w d "1" ++ [s!"Shelf{n} s = Shelf{n}\{id: 4, rows: move v{d}};", s!"println(\"\{s.id} \{s.rows.len()} \{closed_{n}}\");"]).map ("    " ++ ·) ++ ["}", report n]
    expect := [.exact "4 2 0" "フィールドの値と、破棄する前の回数", .exact s!"{all.length} {total all}" "実行したデストラクタの回数と、番号の合計"] }

def cases : List ExecCase := ([1, 2, 3, 4].flatMap depthCases) ++ wideCases ++ fieldCases

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [{ name := "vector", cases }]

def item : Item := { id := "CM-LIFE-06", minCases := 31, exec := batches }

#guard item.minCases == cases.length

end CmVerify.Items.Cm.Life06Vector
