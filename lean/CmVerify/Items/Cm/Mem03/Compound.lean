import CmVerify.Items.Cm.Mem03.Slices
import CmVerify.Items.Cm.Mem03.Pointers

/-!
# CM-MEM-03 の、複合代入と増減の左辺の添字

複合代入と `++`、`--` の左辺に、整数の型 `T` の添字とずらす量を書く。

- `compound_array_<整数>`: 固定長配列（`a[n] += 5`、`a[n]++`、`--a[n]`、`a[n] *= 2`、`a[n] -= 3`）
- `compound_slice_<整数>`: スライス（範囲の中の要素は、固定長配列と同じ5つの文。範囲の外の要素は `xs[m] += 5`、`xs[m] *= 2`、`xs[m] -= 3`）
- `compound_pointer_<整数>`: ポインタ（`p[n] += 5`、`p[n]++`、`*(p + n) *= 2`、`*(n + p) -= 3`、`*(q - m) += 1000`）
- `compound_field_<整数>`: ポインタの指す構造体のフィールド（`p[n].b += 1000`、`p[n].b++`、`(p + n)->c -= 7`）
- `compound_star_<整数>`: ずらしたポインタの指す先の増減（`++*(p + n)`、`(*(n + p))++`、`--*(q - m)`）
- `compound_arrow_<整数>`: ずらしたポインタの指す先のフィールドの増減（`(p + n)->b++`、`--(n + p)->c`）

スライスの範囲の外の要素への `++` と `--` は、何もしない。
次の検査は、書き方ごとに別のプログラムにする。

- `outside_<書き方>`: 領域の外へ大きく離れた添字の要素への増減（スライスの中身と長さが変わらない）
- `outside_value_<整数>`: 長さと同じ値の添字の要素への、後置の増減の式の値（ゼロ値になる）

演算の結果そのもの（`CM-OP-07` と `CM-OP-09`）ではなく、読んで書き戻す要素が、添字の指す要素であることを確かめる。
そのため、同じ要素へ、全ての書き方を順に使い、最後に、配列の全ての要素を調べる。
左辺の式には、値の変わる式を書かない。
-/

namespace CmVerify.Items.Cm.Mem03

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Index (IndexTy)
open CmVerify.Spec.Decay (Pointer elemAddr)

/-- `long` の要素の、最初の中身 -/
def longValues (n : Nat) : List Int := (List.range n).map fun k => (Elem.longValue k : Int)

/-- 添字の要素を、関数 `f` で書き換えた後の配列の中身 -/
def updateArray (array : List Int) (i : Int) (f : Int → Int) : Option (List Int) :=
  (Index.readArray array i).bind fun v => Index.writeArray array i (f v)

/-- スライスの要素を、関数 `f` で書き換えた後の中身（範囲の外の要素は、読み出しがゼロ値で、書き込みは何もしない） -/
def updateSlice (xs : List Int) (i : Int) (f : Int → Int) : List Int := Index.writeSlice xs i (f (Index.readSlice 0 xs i))

/-- ポインタの指す先の要素を、関数 `f` で書き換えた後の配列の中身 -/
def updatePointer (array : List Int) (p : Pointer) (n : Int) (f : Int → Int) : Option (List Int) :=
  (Index.load array p n).bind fun v => Index.store array p n (f v)

/-- 最初の中身と違う要素を、位置を付けて並べた行 -/
def changedLines (before : List Int) (after : Option (List Int)) (what : String) : List Line :=
  match after with
  | none => [Line.exact undefinedText what]
  | some after => ((before.zip after).zipIdx.filter fun ((b, a), _) => b != a).map fun ((_, a), i) =>
      Line.exact s!"{i} {a}" s!"{what}の後の、位置 {i} の要素"

/-- 固定長配列の複合代入と増減の検査 -/
def compoundArrayCase (t : IndexTy) : ExecCase :=
  let n := shortLen t
  let vs := (indexes t n).filter (· != 0)
  let before := longValues n
  -- 5を足し、1を足し、1を引き、2倍にして、3を引く
  let after := vs.foldlM (fun cells v => updateArray cells v fun x => (x + 5 + 1 - 1) * 2 - 3) before
  { name := s!"compound_array_{t.name}"
    decls := Elem.long.writeDecls
    body := [s!"long[{n}] a;"] ++ fill .long "a" n ++
      eachValue t "n" vs ["a[n] += 5;", "a[n]++;", "--a[n];", "a[n] *= 2;", "a[n] -= 3;"] ++ scan .long "a" n ++ [printLine "end"]
    expect := changedLines before after s!"{t.name} の添字の複合代入" ++ [Line.exact "end" "最後の行"] }

/-- スライスの複合代入と増減の検査（範囲の外の要素への複合代入も使う） -/
def compoundSliceCase (t : IndexTy) : ExecCase :=
  let n := sliceLen t
  let (inside, outside) := (sliceIndexes t).partition fun v => (Index.position n v).isSome
  let before := longValues n
  let changed := inside.foldl (fun xs v => updateSlice xs v fun x => (x + 5 + 1 - 1) * 2 - 3) before
  let after := outside.foldl (fun xs v => updateSlice xs v fun x => (x + 5) * 2 - 3) changed
  { name := s!"compound_slice_{t.name}"
    decls := Elem.long.writeDecls
    body := ["long[] xs = [];"] ++ pushAll .long "xs" n ++
      eachValue t "n" inside ["xs[n] += 5;", "xs[n]++;", "--xs[n];", "xs[n] *= 2;", "xs[n] -= 3;"] ++
      eachValue t "m" outside ["xs[m] += 5;", "xs[m] *= 2;", "xs[m] -= 3;"] ++ scan .long "xs" n ++
      [printLine ("end " ++ hole "xs.len()")]
    expect := changedLines before (some after) s!"{t.name} の添字の複合代入" ++
      [Line.exact s!"end {after.length}" "スライスの長さ"] }

-- どの型でも、範囲の中と外の両方の添字を使う
#guard IndexTy.all.all fun t => [true, false].all fun inside =>
  (sliceIndexes t).any fun v => (Index.position (sliceLen t) v).isSome == inside

/-- ポインタの指す先の複合代入と増減の検査 -/
def compoundPointerCase (t : IndexTy) : ExecCase :=
  let n := shortLen t
  let vs := (Reach.index.values t n).filter (· != 0)
  let ms := (Reach.minus.values t n).filter (· != 0)
  let p := elemAddr (Reach.index.base t n)
  let q := elemAddr (Reach.minus.base t n)
  let before := longValues n
  let after := do
    let ahead ← vs.foldlM (fun cells v => updatePointer cells p v fun x => (x + 5 + 1) * 2 - 3) before
    ms.foldlM (fun cells v => updatePointer cells q (-v) fun x => x + 1000) ahead
  { name := s!"compound_pointer_{t.name}"
    decls := Elem.long.writeDecls
    body := [s!"long[{n}] a;"] ++ fill .long "a" n ++
      [s!"long* p = &a[{p.offset}];", s!"long* q = &a[{q.offset}];"] ++
      eachValue t "n" vs ["p[n] += 5;", "p[n]++;", "*(p + n) *= 2;", "*(n + p) -= 3;"] ++
      eachValue t "m" ms ["*(q - m) += 1000;"] ++ scan .long "a" n ++ [printLine "end"]
    expect := changedLines before after s!"{t.name} の値によるポインタの複合代入" ++ [Line.exact "end" "最後の行"] }

/-- 構造体の配列の要素のフィールドの複合代入と増減の検査 -/
def compoundFieldCase (t : IndexTy) : ExecCase :=
  let n := shortLen t
  let vs := (Reach.index.values t n).filter (· != 0)
  let p := elemAddr (Reach.index.base t n)
  let spots := (vs.map fun v => ((Index.plus p v).map (·.offset)).getD n).mergeSort (· ≤ ·)
  let e := Elem.tri
  { name := s!"compound_field_{t.name}"
    decls := e.writeDecls
    body := [s!"Tri[{n}] a;"] ++ fill e "a" n ++ [s!"Tri* p = &a[{p.offset}];"] ++
      eachValue t "n" vs ["p[n].b += 1000;", "p[n].b++;", "(p + n)->c -= 7;"] ++ scan e "a" n ++ [printLine "end"]
    expect := (spots.map fun k =>
        let vs := e.values k
        Line.exact s!"{k} {vs.getD 0 0}/{vs.getD 1 0 + 1001}/{(vs.getD 2 0 : Int) - 7}"
          s!"{t.name} の値による、フィールドの複合代入の後の、位置 {k} の要素") ++ [Line.exact "end" "最後の行"] }

/-! ## ずらしたポインタの指す先の増減 -/

/-- ずらしたポインタの指す先の、増減の検査 -/
def compoundStarCase (t : IndexTy) : ExecCase :=
  let n := shortLen t
  let vs := (Reach.index.values t n).filter (· != 0)
  let ms := (Reach.minus.values t n).filter (· != 0)
  let p := elemAddr (Reach.index.base t n)
  let q := elemAddr (Reach.minus.base t n)
  let before := longValues n
  let after := do
    let ahead ← vs.foldlM (fun cells v => updatePointer cells p v fun x => x + 1 + 1) before
    ms.foldlM (fun cells v => updatePointer cells q (-v) fun x => x - 1) ahead
  { name := s!"compound_star_{t.name}"
    decls := Elem.long.writeDecls
    body := [s!"long[{n}] a;"] ++ fill .long "a" n ++
      [s!"long* p = &a[{p.offset}];", s!"long* q = &a[{q.offset}];"] ++
      eachValue t "n" vs ["++*(p + n);", "(*(n + p))++;"] ++ eachValue t "m" ms ["--*(q - m);"] ++
      scan .long "a" n ++ [printLine "end"]
    expect := changedLines before after s!"{t.name} の値による、*(p + n) と *(q - m) の増減" ++ [Line.exact "end" "最後の行"] }

/-- ずらしたポインタの指す先の、フィールドの増減の検査 -/
def compoundArrowCase (t : IndexTy) : ExecCase :=
  let n := shortLen t
  let vs := (Reach.index.values t n).filter (· != 0)
  let p := elemAddr (Reach.index.base t n)
  let spots := (vs.map fun v => ((Index.plus p v).map (·.offset)).getD n).mergeSort (· ≤ ·)
  let e := Elem.tri
  { name := s!"compound_arrow_{t.name}"
    decls := e.writeDecls
    body := [s!"Tri[{n}] a;"] ++ fill e "a" n ++ [s!"Tri* p = &a[{p.offset}];"] ++
      eachValue t "n" vs ["(p + n)->b++;", "--(n + p)->c;"] ++ scan e "a" n ++ [printLine "end"]
    expect := (spots.map fun k =>
        let vs := e.values k
        Line.exact s!"{k} {vs.getD 0 0}/{vs.getD 1 0 + 1}/{(vs.getD 2 0 : Int) - 1}"
          s!"{t.name} の値による、(p + n)->b++ と --(n + p)->c の後の、位置 {k} の要素") ++ [Line.exact "end" "最後の行"] }

/-! ## スライスの範囲の外の要素への増減 -/

/--
領域の外へ大きく離れた添字（正の値と負の値）。

- 下位の32ビットは `5` なので、上位のビットを捨てると、範囲の中の `xs[5]` になる
- 要素の大きさ（8バイト以上）を掛けると `2^50` 以上になり、64ビットの機械のプログラムが使えるアドレスの範囲から出る
- そのため、範囲を調べずに読み書きすると、どの機械でも、必ず異常終了する（別のデータを壊したまま、検査に合格することは無い）
-/
def wildIndexes : List Int := [2 ^ 47 + 5, -(2 ^ 47) + 5]

#guard wildIndexes == [140737488355333, -140737488355323]
#guard wildIndexes.all fun v => (BitVec.ofInt 32 v).toInt == 5 && IndexTy.long.holds v

/-- スライスの要素への増減の書き方 -/
structure OutsideForm where
  /-- 検査の名前に使う名前 -/
  name : String
  /-- 要素の型 -/
  elem : Elem := .long
  /-- 増減の文（`xs` はスライス、`n` は添字） -/
  stmt : String
  /-- 添字 -/
  index : Int := 2 ^ 47 + 5

/-- 範囲の外の要素への、増減の書き方（スライスの要素と、構造体の要素のフィールド） -/
def outsideForms : List OutsideForm :=
  [ { name := "post_inc", stmt := "xs[n]++;" },
    { name := "post_dec", stmt := "xs[n]--;" },
    { name := "pre_inc", stmt := "++xs[n];" },
    { name := "pre_dec", stmt := "--xs[n];" },
    { name := "field", elem := .wide, stmt := "xs[n].b++;" },
    { name := "behind", stmt := "xs[n]++;", index := -(2 ^ 47) + 5 } ]

#guard outsideForms.all fun f => wildIndexes.contains f.index && f.elem.size ≥ 8

/-- 領域の外へ大きく離れた添字の要素への、増減の検査（何もしないので、全ての要素と長さが変わらない） -/
def outsideCase (f : OutsideForm) : ExecCase :=
  let n : Nat := 8
  let after := Index.writeSlice (cells n) f.index (.num (fresh 0))
  { name := s!"outside_{f.name}"
    decls := f.elem.writeDecls
    body := [s!"{f.elem.ty}[] xs = [];"] ++ pushAll f.elem "xs" n ++ [s!"long n = {f.index};", f.stmt] ++
      scan f.elem "xs" n ++ [printLine ("end " ++ hole "xs.len()")]
    expect := scanLines f.elem (cells n) after f.stmt ++ [Line.exact s!"end {after.length}" s!"n が {f.index} の {f.stmt} の後の長さ"] }

/--
長さと同じ値の添字の要素への、後置の増減の式の値の検査。
`pop` で取り除いた要素の場所を指すので、範囲を調べずに読むと、取り除いた要素の値になる（領域の外は読まないので、値は毎回同じになる）。
-/
def outsideValueCase (t : IndexTy) : ExecCase :=
  let n : Nat := 3
  let value := fun (xs : List Cell) => Elem.long.shown (Index.readSlice .zero xs n)
  { name := s!"outside_value_{t.name}"
    decls := Elem.long.writeDecls
    body := ["long[] xs = [];"] ++ pushAll .long "xs" (n + 1) ++
      [ "long last = xs.pop();", s!"{t.name} n = {n};", "long first = xs[n]++;", "long second = xs[n]--;",
        printAll ["last", "first", "second", "xs[n]"] ] ++ scan .long "xs" n ++ [printLine ("end " ++ hole "xs.len()")]
    expect := [
      Line.exact s!"{Elem.longValue n} {value (cells n)} {value (cells n)} {value (cells n)}"
        s!"pop の値と、長さ {n} のスライスの、{t.name} の n = {n} のときの xs[n]++、xs[n]--、xs[n] の値",
      Line.exact s!"end {n}" "スライスの長さ" ] }

/-! ## 組み合わせの一覧 -/

/-- 複合代入と増減の検査 -/
def compoundCases : List ExecCase :=
  IndexTy.all.flatMap fun t => [compoundArrayCase t, compoundSliceCase t, compoundPointerCase t, compoundFieldCase t]

/-- ずらしたポインタの指す先の増減の検査 -/
def compoundStepCases : List ExecCase := IndexTy.all.flatMap fun t => [compoundStarCase t, compoundArrowCase t]

/-- スライスの範囲の外の要素への増減の検査（異常終了すると、同じプログラムの後の検査が動かないので、1つずつ別のプログラムにする） -/
def outsideCases : List ExecCase := outsideForms.map outsideCase

/-- スライスの範囲の外の要素への、増減の式の値の検査 -/
def outsideValueCases : List ExecCase := IndexTy.all.map outsideValueCase

end CmVerify.Items.Cm.Mem03
