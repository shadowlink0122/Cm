import CmVerify.Items.Cm.Mem07.Checks

/-!
# CM-MEM-07 の、ポインタへのポインタの検査

4個の要素の配列を3つ作り、それぞれの先頭を指すポインタを、3個の要素のポインタの表に入れる。
期待する行は、`Spec/Pointer.lean` の `index2` と `storeAt2` で求める（表は、ポインタを要素とする並びである）。
-/

namespace CmVerify.Items.Cm.Mem07

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Pointer (Ptr Memory)

/-- 3つの配列の、書き込む前の値の番号 -/
def rows3 : Memory Nat := [[0, 1, 2, 3], [10, 11, 12, 13], [20, 21, 22, 23]]

/-- 3つの配列の先頭を指すポインタの表 -/
def table3 : Memory Ptr := [[⟨0, 0⟩, ⟨1, 0⟩, ⟨2, 0⟩]]

/-- `T*` の別名（構造体へのポインタの配列を、ローカル変数に書くのに使う） -/
def Kind.refName (k : Kind) : String := "Ref_" ++ k.tag

/-- 表を使う検査の宣言 -/
def refDecls (k : Kind) : List String := k.base ++ [s!"typedef {k.refName} = {k.ptr};"]

/-- 3つの配列と、表と、表の先頭を指すポインタ `pp` を作る文 -/
def refSetup (k : Kind) : List String :=
  ["a", "b", "c"].zipIdx.map (fun (v, i) => declare k v (rows3.getD i [])) ++
    [s!"{k.refName}[3] t = [&a[0], &b[0], &c[0]];", s!"{k.refName}* pp = &t[0];"]

/-- 3つの配列の全ての要素を、ポインタを使わずに出力する文 -/
def refDump (k : Kind) (tag : String) : List String :=
  ["a", "b", "c"].flatMap fun v => collect s!"{tag}{v}" s!"i_{tag}{v}" "0" "4" (k.text s!"{v}[i_{tag}{v}]")

/-- `refDump` の行 -/
def refDumped (k : Kind) (m : Memory Nat) : List String := m.map fun row => collected (row.map k.shown)

/-- 読み出しの関数（`i` 番目のポインタの、`j` 番目の要素） -/
def refReaders (k : Kind) : List String :=
  let f := fun (name e : String) => s!"string {name}_{k.tag}({k.refName}* pp, int i, int j) \{\n    {k.ty} v = {e};\n    return show_{k.tag}(v);\n}"
  [f "both" "pp[i][j]", f "stars" "*(*(pp + i) + j)", f "mixed" "*(pp[i] + j)", f "moved" "(*(pp + i))[j]"]

/-- `pp[i][j]` と、同じ意味の3つの形を、全ての位置で読む -/
def refReadCase (k : Kind) : ExecCase :=
  let line := collected ((List.range 12).map fun (n : Nat) => seen k (Pointer.index2 table3 rows3 ⟨0, 0⟩ (n / 4 : Nat) (n % 4 : Nat)))
  let one := fun (i j : Int) => seen k (Pointer.index2 table3 rows3 ⟨0, 0⟩ i j)
  { name := s!"refread_{k.tag}", decls := refDecls k ++ refReaders k
    body := refSetup k ++ (["both", "stars", "mixed", "moved"].flatMap fun f => collect s!"s_{f}" s!"i_{f}" "0" "12" s!"{f}_{k.tag}(pp, i_{f} / 4, i_{f} % 4)") ++
      ["**pp", "*pp[2]", "**(pp + 1)", "(*pp)[3]", "pp[2][1]", "*(*(pp + 1) + 2)"].map fun e => s!"println({k.text e});"
    expect := exacts (List.replicate 4 line ++ [one 0 0, one 2 0, one 1 0, one 0 3, one 2 1, one 1 2]) }

/-- `refwrite_…` の、書き込む前の番号が `old` の要素へ書く番号 -/
def refNo (k : Kind) (start old : Nat) : Nat := pick k start [old]

/-- ポインタへのポインタを通して書き、3つの配列を読む -/
def refWriteCase (k : Kind) : ExecCase :=
  let ws : List (String × Int × Int × Nat) := [("pp[i][j]", 1, 3, refNo k 30 13), ("*(*(pp + i) + j)", 2, 1, refNo k 31 21), ("*(pp[i] + j)", 0, 2, refNo k 32 2)]
  let (v3, v4) := (refNo k 33 10, refNo k 34 20)
  let m := ws.foldlM (fun (acc : Memory Nat) (w : String × Int × Int × Nat) => Pointer.storeAt2 table3 acc ⟨0, 0⟩ w.2.1 w.2.2.1 w.2.2.2) rows3
  let m' := (m.bind fun m => Pointer.storeAt2 table3 m ⟨0, 0⟩ 1 0 v3).bind fun m => Pointer.storeAt2 table3 m ⟨0, 0⟩ 2 0 v4
  { name := s!"refwrite_{k.tag}"
    decls := refDecls k ++ ws.zipIdx.map fun ((l, _), n) => s!"void fill{n}_{k.tag}({k.refName}* pp, int i, int j, {k.ty} v) \{\n    {l} = v;\n}"
    body := refSetup k ++ ws.zipIdx.map (fun ((_, i, j, v), n) => s!"fill{n}_{k.tag}(pp, {i}, {j}, {k.make v});") ++ refDump k "x" ++
      [s!"*pp[1] = {k.make v3};", s!"**(pp + 2) = {k.make v4};"] ++ refDump k "y"
    expect := exacts (refDumped k (m.getD []) ++ refDumped k (m'.getD [])) }

/-- 表の中のポインタを書き換え、ポインタへのポインタの差と比較を求め、ループで動かす -/
def refMoveCase (k : Kind) : ExecCase :=
  let t := ((Pointer.storeAt table3 ⟨0, 0⟩ 1 ⟨2, 1⟩).bind fun t => Pointer.storeAt t ⟨0, 0⟩ 2 (Pointer.add ⟨0, 0⟩ 3)).getD []
  let line := collected ((List.range 3).map fun (n : Nat) => seen k (Pointer.index2 t rows3 ⟨0, 0⟩ n 0))
  let d := fun (q p : Ptr) => ((Pointer.diff q p).map (toString ·)).getD "@"
  let e := fun (q p : Ptr) => ((Pointer.same q p).map (toString ·)).getD "@"
  let r := (Pointer.index t ⟨0, 0⟩ 1).getD default
  { name := s!"refmove_{k.tag}", decls := refDecls k
    body := refSetup k ++ ["pp[1] = &c[1];", "*(pp + 2) = pp[0] + 3;", "string s = \"\";",
      s!"for ({k.refName}* it = pp; it != pp + 3; it = it + 1) \{ s = s + \" \" + {k.text "**it"}; }", "println(s);",
      s!"{k.refName}* last = pp + 2;", s!"{k.ptr} r = pp[1];", "println(\"{last - pp} {pp - last} {r - &c[0]} {pp[2] - pp[0]}\");",
      "bool e1 = last == &t[2];", "bool e2 = last - 1 == pp;", "bool e3 = r == &c[1];", "println(\"{e1} {e2} {e3}\");",
      "r = r + 2;", s!"println({k.text "*r"});", s!"println({k.text "*pp[1]"});"]
    expect := exacts [line, spaced [d (at_ 2) (at_ 0), d (at_ 0) (at_ 2), d r ⟨2, 0⟩, d ((Pointer.index t ⟨0, 0⟩ 2).getD default) ⟨0, 0⟩],
      spaced [e (at_ 2) (at_ 2), e (at_ 1) (at_ 0), e r ⟨2, 1⟩], seen k (Pointer.load rows3 (Pointer.add r 2)), seen k (Pointer.load rows3 r)] }

/-- 3段のポインタ（`T***`） -/
def refDeepCase (k : Kind) : ExecCase :=
  let tables : Memory Ptr := [[⟨0, 0⟩, ⟨1, 0⟩], [⟨2, 0⟩, ⟨0, 2⟩]]
  let tops : Memory Ptr := [[⟨0, 0⟩, ⟨1, 0⟩]]
  let rd := fun (h i j : Int) => seen k ((Pointer.index tops ⟨0, 0⟩ h).bind fun pp => Pointer.index2 tables rows3 pp i j)
  { name := s!"refdeep_{k.tag}"
    decls := refDecls k ++ [s!"typedef Top_{k.tag} = {k.refName}*;", s!"string deep_{k.tag}({k.refName}** ppp, int h, int i, int j) \{\n    {k.ty} v = ppp[h][i][j];\n    return show_{k.tag}(v);\n}",
      s!"string plus_{k.tag}({k.refName}** ppp, int h, int i, int j) \{\n    {k.ty} v = *(*(*(ppp + h) + i) + j);\n    return show_{k.tag}(v);\n}"]
    body := (refSetup k).take 3 ++ [s!"{k.refName}[2] t = [&a[0], &b[0]];", s!"{k.refName}[2] u = [&c[0], &a[2]];",
      s!"Top_{k.tag}[2] w = [&t[0], &u[0]];", s!"Top_{k.tag}* ppp = &w[0];"] ++
      collect "s1" "i1" "0" "8" s!"deep_{k.tag}(ppp, i1 / 4, i1 / 2 % 2, i1 % 2)" ++ collect "s2" "i2" "0" "8" s!"plus_{k.tag}(ppp, i2 / 4, i2 / 2 % 2, i2 % 2)" ++
      [s!"println({k.text "***(ppp + 1)"});", s!"println({k.text "*ppp[0][1]"});", "println(\"{(ppp + 1) - ppp}\");"]
    expect := exacts (List.replicate 2 (collected ((List.range 8).map fun (n : Nat) => rd (n / 4 : Nat) (n / 2 % 2 : Nat) (n % 2 : Nat))) ++ [rd 1 0 0, rd 0 1 0, "1"]) }

/-- ポインタへのポインタを確かめる型（大きさの違うものを1つずつ選ぶ） -/
def refKinds : List Kind := kinds.filter fun k => ["tiny", "short", "int", "ulong", "bool", "float", "double", "string", "rgb", "tri", "vast", "opt", "pair", "ref"].contains k.tag

/-- ポインタへのポインタの検査のまとまり -/
def refBatches : List Batch :=
  refKinds.map fun k => { name := s!"ref-{k.tag}", cases := [refReadCase k, refWriteCase k, refMoveCase k] ++ if ["tiny", "ulong", "tri"].contains k.tag then [refDeepCase k] else [] }

#guard refKinds.length == 14
-- どの型でも、書き込みは要素の値を変える
#guard refKinds.all fun k => [(30, 13), (31, 21), (32, 2), (33, 10), (34, 20)].all fun (start, old) => k.shown (refNo k start old) != k.shown old
#guard (refReadCase tone).expect.map (·.text) |>.drop 4 |> (· == [tone.shown 0, tone.shown 20, tone.shown 10, tone.shown 3, tone.shown 21, tone.shown 12])

end CmVerify.Items.Cm.Mem07
