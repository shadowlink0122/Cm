import CmVerify.Items.Cm.Mem07.Kinds

/-!
# CM-MEM-07 の、指す型ごとの検査

7個の要素の並びを作り、`i` 番目の要素に番号 `i` の値を入れて、ポインタを通して読み書きする。
期待する行は、`Spec/Pointer.lean` の定義で、番号の並びに対して求める。
-/

namespace CmVerify.Items.Cm.Mem07

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Pointer (Ptr Memory)

/-- 並びの要素の数 -/
def size : Nat := 7

/-- 書き込む前の並び -/
def block : Memory Nat := [List.range size]

/-- 並びの `i` 番目の要素を指すポインタ -/
def at_ (i : Int) : Ptr := ⟨0, i⟩

/-- 完全に一致する行の並び -/
def exacts (ls : List String) : List Line := ls.map (Line.exact ·)

/-- 空白で区切った1行 -/
def spaced (xs : List String) : String := " ".intercalate xs

/-- 読んだ値の表記（値を定めないときは、目印の `@` にする） -/
def seen (k : Kind) (v : Option Nat) : String := (v.map k.shown).getD "@"

/-- 書き込みの列（位置と、値の番号）の後の並び -/
def written (m : Memory Nat) (ws : List (Int × Nat)) : Memory Nat :=
  (ws.foldlM (fun (acc : Memory Nat) (w : Int × Nat) => Pointer.store acc (at_ w.1) w.2) m).getD []

/-- 書く値の番号（`start` から順に探し、番号 `avoid` のどの値とも違う値になるもの。書き込みが消えたことが見えるようにする） -/
def pick (k : Kind) (start : Nat) (avoid : List Nat) : Nat :=
  (((List.range 10).map (start + ·)).find? fun n => avoid.all fun a => k.shown a != k.shown n).getD start

/-- 書き込みの列のどれもが、書く前と違う値を書くか -/
def changing (k : Kind) (m : Memory Nat) (ws : List (Int × Nat)) : Bool :=
  (ws.foldl (fun (acc : Memory Nat × Bool) w => (written acc.1 [w], acc.2 && seen k (Pointer.load acc.1 (at_ w.1)) != k.shown w.2)) (m, true)).2

/-- 式の並びを1つずつ文字列にして、1行に出力する文（`v` は変数の名前） -/
def collect (v var from' to' : String) (e : String) : List String :=
  [s!"string {v} = \"\";", s!"for (int {var} = {from'}; {var} < {to'}; {var}++) \{ {v} = {v} + \" \" + {e}; }", s!"println({v});"]

/-- `collect` の行の表記（先頭に空白が付く） -/
def collected (xs : List String) : String := String.join (xs.map (" " ++ ·))

/-- 並び（`elem i` は `i` 番目の要素の式）を、ポインタを使わずに1行に出力する文 -/
def dump (k : Kind) (v : String) (elem : String → String) : List String := collect v s!"i_{v}" "0" (toString size) (k.text (elem s!"i_{v}"))

/-- 書き込みの列の後の、`dump` の行 -/
def dumped (k : Kind) (m : Memory Nat) : String := collected ((List.range size).map fun (i : Nat) => seen k (Pointer.load m (at_ i)))

/-- 初期化した配列の宣言 -/
def declare (k : Kind) (name : String) (ns : List Nat := List.range size) : String := s!"{k.ty}[{ns.length}] {name} = {k.arr ns};"

/-- `T*` の表記 -/
def Kind.ptr (k : Kind) : String := k.ty ++ "*"

/-! ## 補助の関数 -/

/-- 仮引数のポインタを通して読む関数 -/
def readers (k : Kind) : List String :=
  let f := fun (name e : String) => s!"string {name}_{k.tag}({k.ptr} p, int n) \{\n    {k.ty} v = {e};\n    return show_{k.tag}(v);\n}"
  [f "ahead" "*(p + n)", f "swapped" "*(n + p)", f "behind" "*(p - n)", s!"string direct_{k.tag}({k.ptr} p, int n) \{\n    return show_{k.tag}(*(p + n));\n}"] ++
    if k.index then [f "nth" "p[n]"] else []

/-- 仮引数のポインタを通して書く関数 -/
def writers (k : Kind) : List String :=
  let f := fun (name l : String) => s!"void {name}_{k.tag}({k.ptr} p, int n, {k.ty} v) \{\n    {l} = v;\n}"
  [f "put" "*(p + n)", f "putback" "*(p - n)", f "assign" "p[n]"]

/-- 仮引数のポインタを1つずつ動かして、全ての要素を読む関数 -/
def walkers (k : Kind) : List String :=
  let t := k.tag
  [s!"string forward_{t}({k.ptr} first, {k.ptr} end, int step) \{\n    string s = \"\";\n    for ({k.ptr} it = first; it != end; it = it + step) \{\n        s = s + \" \" + show_{t}(*it);\n    }\n    return s;\n}",
    s!"string backward_{t}({k.ptr} first, {k.ptr} end) \{\n    string s = \"\";\n    {k.ptr} it = end;\n    while (it != first) \{\n        it = it - 1;\n        s = s + \" \" + show_{t}(*it);\n    }\n    return s;\n}"]

/-- 2つのポインタの差と比較を文字列にする関数 -/
def gapDecl (k : Kind) : String :=
  "string gap_" ++ k.tag ++ s!"({k.ptr} p, {k.ptr} q) \{\n    long d = q - p;\n    bool e = q == p;\n    bool n = q != p;\n    return \"\{d},\{e},\{n}\";\n}"

/-- `gap_…` の、位置 `i` と `j` のポインタに対する表記 -/
def gapped (i j : Int) : String :=
  match Pointer.diff (at_ j) (at_ i), Pointer.same (at_ j) (at_ i) with
  | some d, some e => s!"{d},{e},{!e}"
  | _, _ => "@"

/-! ## 指す型ごとの検査 -/

/-- ローカル変数のポインタを、定数だけ動かして読む -/
def readCase (k : Kind) : ExecCase :=
  let rd := fun (p : Ptr) (n : Int) => seen k (Pointer.index block p n)
  let q := Pointer.sub (Pointer.add (at_ 0) 6) 4
  { name := s!"read_{k.tag}", decls := k.base
    body := [declare k "a", s!"{k.ptr} p = &a[0];"] ++
      ["*p", "*(p + 1)", "*(2 + p)"].map (fun e => s!"println({k.text e});") ++
      (if k.index then [s!"println({k.text "p[3]"});", s!"println({k.text "(p + 1)[4]"});"] else []) ++
      [s!"{k.ptr} q = p + 6;", s!"println({k.text "*q"});", s!"println({k.text "*(q - 5)"});", "q = q - 4;", s!"println({k.text "*q"});",
        s!"{k.ty} v = *(q + 2);", s!"println({k.text "v"});"] ++
      (if k.index then [s!"println({k.text "q[0]"});", s!"println({k.text "q[-1]"});"] else [])
    expect := exacts ([rd (at_ 0) 0, rd (at_ 0) 1, rd (at_ 0) 2] ++ (if k.index then [rd (at_ 0) 3, rd (at_ 1) 4] else []) ++
      [rd (at_ 6) 0, rd (at_ 6) (-5), rd q 0, rd q 2] ++ if k.index then [rd q 0, rd q (-1)] else []) }

/-- 仮引数のポインタを、ループの変数だけ動かして読む -/
def paramCase (k : Kind) : ExecCase :=
  let t := k.tag
  let row := fun (f : Nat → Ptr) => collected ((List.range size).map fun (i : Nat) => seen k (Pointer.load block (f i)))
  { name := s!"param_{t}", decls := k.base ++ readers k
    body := [declare k "a", s!"{k.ptr} p = &a[0];"] ++ collect "s1" "i1" "0" "7" s!"ahead_{t}(p, i1)" ++ collect "s2" "i2" "0" "7" s!"swapped_{t}(p, i2)" ++
      collect "s3" "i3" "0" "7" s!"behind_{t}(p + 6, i3)" ++ collect "s4" "i4" "0" "7" s!"direct_{t}(p + i4, 6 - i4 - i4)" ++
      (if k.index then collect "s5" "i5" "0" "7" s!"nth_{t}(p, i5)" ++ collect "s6" "i6" "0" "7" s!"nth_{t}(p + 3, i6 - 3)" else [])
    expect := exacts ([row fun i => Pointer.add (at_ 0) i, row fun i => Pointer.add (at_ 0) i, row fun i => Pointer.sub (at_ 6) i,
      row fun i => Pointer.add (Pointer.add (at_ 0) i) (6 - 2 * i)] ++
      if k.index then [row fun i => Pointer.add (at_ 0) i, row fun i => Pointer.add (at_ 3) ((i : Int) - 3)] else []) }

/-- `store_…` の書き込みの文と、書く位置と値の番号 -/
def storeSteps (k : Kind) : List (List String × List (Int × Nat)) :=
  let t := k.tag
  let last := pick k 24 [6, 4]
  let one := fun (start pos : Nat) => pick k start [pos]
  [([s!"put_{t}(p, 2, {k.make (one 20 2)});"], [(2, one 20 2)]),
    ([s!"assign_{t}(p, 5, {k.make (one 21 5)});"], [(5, one 21 5)]),
    ([s!"putback_{t}(p + 6, 6, {k.make (one 22 0)});"], [(0, one 22 0)]),
    ([s!"{k.ty} v = {k.make (one 23 3)};", "*(p + 3) = v;", s!"{k.ptr} q = p + 6;", s!"*q = {k.make last};"], [(3, one 23 3), (6, last)]),
    (["q = q - 2;", s!"*(q - 3) = {k.lit (one 25 1)};", "*q = *(p + 6);"], [(1, one 25 1), (4, last)])]

/-- ポインタを通して1つの要素へ書き、全ての要素を読む -/
def storeCase (k : Kind) : ExecCase :=
  let t := k.tag
  let elem := fun (i : String) => s!"a[{i}]"
  let steps := storeSteps k
  let mems := (steps.foldl (fun (acc : List (Memory Nat)) (_, ws) => acc ++ [written (acc.getLast?.getD []) ws]) [block]).drop 1
  { name := s!"store_{t}", decls := k.base ++ writers k
    body := [declare k "a", s!"{k.ptr} p = &a[0];"] ++ steps.zipIdx.flatMap fun ((stmts, _), i) => stmts ++ dump k s!"s{i}" elem
    expect := exacts (mems.map (dumped k)) }

/-- ポインタの変数を動かして、全ての要素を読む -/
def walkCase (k : Kind) : ExecCase :=
  let t := k.tag
  let run := fun (first stop step : Int) => ((Pointer.walk (at_ stop) step 20 (at_ first)).map fun ps => collected (ps.map fun p => seen k (Pointer.load block p))).getD "@"
  { name := s!"walk_{t}", decls := k.base ++ walkers k
    body := [declare k "a", s!"{k.ptr} p = &a[0];", s!"println(forward_{t}(p, p + 7, 1));", s!"println(backward_{t}(p, p + 7));",
      s!"println(forward_{t}(p + 1, p + 7, 2));", s!"println(forward_{t}(p + 6, p, -3));", s!"println(\"[\" + forward_{t}(p + 7, p + 7, 1) + \"]\");"]
    expect := exacts [run 0 7 1, run 6 (-1) (-1), run 1 7 2, run 6 0 (-3), "[" ++ run 7 7 1 ++ "]"] }

/-- 位置の組（先頭、末尾の1つ先、隣、逆の向き、同じ位置） -/
def gaps : List (Nat × Nat) := [(0, 7), (7, 0), (3, 4), (5, 2), (6, 6), (1, 6)]

/-- ポインタどうしの差と比較、往復 -/
def gapCase (k : Kind) : ExecCase :=
  { name := s!"gap_{k.tag}", decls := k.base ++ [gapDecl k]
    body := [declare k "a", s!"{k.ptr} p = &a[0];"] ++ gaps.map (fun (i, j) => s!"println(gap_{k.tag}(p + {i}, p + {j}));") ++
      ["long d = &a[5] - &a[1];", s!"{k.ptr} q = p + 4;", "bool same = q == &a[4];", "bool back = (q - 4) == p;", "println(\"{d} {same} {back} {q - p} {p - q}\");",
        "int bad = 0;", "for (int i = 0; i <= 7; i++) { if (((p + i) - i) != p || ((p + i) - p) != i) { bad++; } }", "println(\"{bad}\");"]
    expect := exacts (gaps.map (fun (i, j) => gapped i j) ++ ["4 true true 4 -4", "0"]) }

/-- 1つの型の検査 -/
def kindCases (k : Kind) : List ExecCase := [readCase k, paramCase k, storeCase k, walkCase k, gapCase k]

#guard (gapCase int).expect.map (·.text) == ["7,false,true", "-7,false,true", "1,false,true", "-3,false,true", "0,true,false", "5,false,true", "4 true true 4 -4", "0"]
-- どの型でも、書き込みは要素の値を変える
#guard kinds.all fun k => changing k block ((storeSteps k).flatMap (·.2))
#guard dumped tone block == " 3 -10 70000 2000000000 200 3 -10"
#guard (walkCase tone).expect.map (·.text) == [" 3 -10 70000 2000000000 200 3 -10", " -10 3 200 2000000000 70000 -10 3", " -10 2000000000 3", " -10 2000000000", "[]"]

end CmVerify.Items.Cm.Mem07
