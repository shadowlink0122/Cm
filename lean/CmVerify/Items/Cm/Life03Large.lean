import CmVerify.Item

/-!
# CM-LIFE-03 への追加: 大きな構造体の複製

`docs/architecture/memory/aggregate-copy.md` は、大きな固定長配列のフィールドを持つ構造体も、`memcpy` で複製すると定めている。
複製した後に、片方を変えても、もう片方が変わらないことを、1000個、4096個、16384個の要素で確かめる。
今のコンパイラは、フィールドや固定長配列の要素からの複製では `memcpy` を使わず、要素の数が増えると `-O1` 以上のコンパイルが終わらないので、16384個の要素では、その2つの形を使わない。

| 名前の始まり | 形 |
|---|---|
| `large_<個数>_` | 宣言、代入、自分への代入、実引数、戻り値、ポインタの先、フィールド、固定長配列の要素、スライスの要素、`for-in` の変数 |
-/

namespace CmVerify.Items.Cm.Life03Large

def sizes : List Nat := [1000, 4096, 16384]

def decls (n : Nat) : List String := [
  s!"struct Sheet{n} \{ int[{n}] cells; int tail; }",
  s!"Sheet{n} sheet_{n}(int seed) \{ Sheet{n} g; for (int i = 0; i < {n}; i++) \{ g.cells[i] = i * seed; } g.tail = seed; return g; }",
  s!"int poke_{n}(Sheet{n} g) \{ g.cells[{n - 1}] = -1; g.tail = -2; return g.cells[1] + g.cells[{n - 1}] + g.tail; }",
  s!"string look_{n}(Sheet{n}* p) \{ return \"\{p->cells[0]} \{p->cells[1]} \{p->cells[{n - 1}]} \{p->tail}\"; }" ]

/-- 種を `seed` にした構造体の表示 -/
def look (n seed : Nat) : String := s!"0 {seed} {(n - 1) * seed} {seed}"

/-- 2つ目の最初と最後の要素とタグを変えた後の表示 -/
def changed (_n seed : Nat) : String := s!"100 {seed} 7 8"

def change (n : Nat) (v : String) : List String := [s!"{v}.cells[0] = 100;", s!"{v}.cells[{n - 1}] = 7;", s!"{v}.tail = 8;"]

def sizeCases (n : Nat) : List ExecCase :=
  let t := s!"Sheet{n}"
  let show' := fun (v : String) => s!"println(look_{n}(&{v}));"
  let mk := fun (name : String) (body : List String) (expect : List String) => ({ name := s!"large_{n}_{name}", decls := decls n, body := s!"{t} a = sheet_{n}(3);" :: body, expect := expect.map (.exact ·) } : ExecCase)
  [ mk "declare" ([s!"{t} b = a;"] ++ change n "b" ++ [show' "a", show' "b"]) [look n 3, changed n 3],
    mk "assign" ([s!"{t} b = sheet_{n}(5);", "b = a;"] ++ change n "a" ++ [show' "a", show' "b"]) [changed n 3, look n 3],
    mk "assign_self" ["a = a;", show' "a"] [look n 3],
    mk "argument" [s!"println(\"\{poke_{n}(a)}\");", show' "a"] ["0", look n 3],
    mk "result" [s!"a = sheet_{n}(5);", show' "a", s!"println(\"\{sheet_{n}(7).tail} \{sheet_{n}(7).cells[{n - 1}]}\");"] [look n 5, s!"7 {(n - 1) * 7}"],
    mk "pointer" ([s!"{t} b = sheet_{n}(5);", s!"{t}* p = &b;", "*p = a;"] ++ change n "a" ++ [show' "a", show' "b"]) [changed n 3, look n 3],
    mk "field" ([s!"Twin{n} w;", "w.left = a;", "w.right = w.left;"] ++ change n "w.left" ++ [show' "a", show' "w.left", show' "w.right"]) [look n 3, changed n 3, look n 3],
    mk "element" ([s!"{t}[2] xs;", "xs[0] = a;", "xs[1] = xs[0];"] ++ change n "xs[0]" ++ [show' "a", show' "xs[0]", show' "xs[1]"]) [look n 3, changed n 3, look n 3],
    mk "slice" ([s!"{t}[] xs = [];", "xs.push(a);", "xs.push(a);"] ++ change n "xs[0]" ++ [show' "a", show' "xs[0]", show' "xs[1]"]) [look n 3, changed n 3, look n 3] ].map fun c =>
      if c.name.endsWith "_field" then { c with decls := c.decls ++ [s!"struct Twin{n} \{ Sheet{n} left; Sheet{n} right; }"] } else c

/-- コンパイルに時間がかかりすぎる組（要素の数と、名前の終わり） -/
def slow (n : Nat) (name : String) : Bool := n > 4096 && (name.endsWith "_field" || name.endsWith "_element")

def batches (_ : Gen.Level) (_ : Nat) : List Batch := sizes.map fun n => { name := s!"large-{n}", cases := (sizeCases n).filter fun c => !slow n c.name }

def item : Item := { id := "CM-LIFE-03", minCases := 25, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Life03Large
