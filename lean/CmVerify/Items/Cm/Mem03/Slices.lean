import CmVerify.Items.Cm.Mem03.Arrays

/-!
# CM-MEM-03 の、スライスの添字と部分スライス

整数の型 `T` の変数 `n` を添字にして、スライスを読み書きする。
スライスは、範囲の外と負の添字にも規則がある（読み出しは要素の型のゼロ値、書き込みは何もしない）ので、型の最小値と最大値も使う。

- `slice_get_<場所>_<要素>_<整数>`: `xs[n]` を読む
- `slice_put_<場所>_<要素>_<整数>`: `xs[n]` へ書いた後で、長さと、全ての要素を調べる
- `slice_param_<要素>_<整数>`: 仮引数で受け取ったスライスの `s[n]` を、仮引数の添字で読み書きする
- `slice_self_<要素>_<整数>`: メソッドの中の、`self` のフィールドのスライスを読み書きする
- `slice_member_<要素>_<整数>`: 構造体のスライスの要素のフィールドを読み書きする（`xs[n].b`、`xs[n].c += v`、`xs[n].a++`）
- `part_slice_<要素>_<整数>`: スライスの部分スライス `xs[a:b]`
- `part_array_<要素>_<整数>`: 固定長配列の部分スライス `a[a:b]`（範囲の中の添字だけ）

場所は、`local`（ローカル変数）、`field`（構造体のフィールド）、`arrow`（ポインタ越しの、構造体のフィールド）、`global`（グローバル変数）である。

上位のビットを捨てる誤りがあると、`4294967301`（`2^32 + 5`）の添字が `xs[5]` を読むので、ゼロ値と違う出力になる。
範囲の外の要素への `++` と `--` は、他の検査を巻き込むので、`CmVerify/Items/Cm/Mem03/Compound.lean` の、別のまとまりの検査で確かめる。
部分スライスの添字は、文書が挙げている `int` と `long` だけで確かめる。
-/

namespace CmVerify.Items.Cm.Mem03

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Index (IndexTy)
open CmVerify.Spec.Decay (Pointer elemAddr)

/-- スライスの長さ（8ビットと16ビットの型は、範囲の中と外の両方の値を持つ長さにする） -/
def sliceLen (t : IndexTy) : Nat :=
  if t.width == 8 then 220 else if t.width == 16 then 50000 else 300

/-- 要素の型 `e` のスライスの長さ（`string` は、長いスライスを作らない） -/
def sliceLenOf (e : Elem) (t : IndexTy) : Nat := if e == .text then min (sliceLen t) 300 else sliceLen t

/-- スライスの添字だけに使う、範囲の外の値の候補 -/
def sliceExtra : List Int :=
  [-100000000000000000, -4294967297, -4294967291, -2147483649, 219, 220, 300, 49999, 50000, 2147483653, 3000000000,
   4294967296, 4294967301, 100000000000000000, 9223372036854775813]

/-- スライスの添字に使う、型 `t` の値（範囲の外の値も入れる） -/
def sliceIndexes (t : IndexTy) : List Int :=
  dedup ((candidates ++ sliceExtra).filter t.holds ++ [t.minVal, t.maxVal])

/--
要素の型 `e` のスライスを読む添字。
`string` のスライスの範囲の外の読み出しは、文書が規約の対象外としている。
`char` のゼロ値は、出力すると目に見えない文字になる。
どちらも、範囲の中だけを読む。
-/
def sliceReads (e : Elem) (t : IndexTy) : List Int :=
  if e == .text || e == .char then (sliceIndexes t).filter fun v => (Index.position (sliceLenOf e t) v).isSome
  else sliceIndexes t

#guard (sliceIndexes .utiny).contains 255 && (sliceIndexes .long).contains (-9223372036854775808)
#guard (sliceIndexes .usize).contains 18446744073709551615 && !(sliceIndexes .int).contains 4294967301

/-- スライスを置く場所 -/
inductive Holder where
  | local
  | field
  | arrow
  | global
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Holder

/-- 検査の名前に使う名前 -/
def tag : Holder → String
  | .local => "local"
  | .field => "field"
  | .arrow => "arrow"
  | .global => "global"

end Holder

/-- スライスの末尾へ、位置から決まる値を足していく文 -/
def pushAll (e : Elem) (slice : String) (n : Nat) (var : String := "w") : List String :=
  [s!"for (int {var} = 0; {var} < {n}; {var}++) \{ {slice}.push({e.gen var}); }"]

/-- スライスをフィールドに持つ構造体の名前 -/
def bagName (e : Elem) : String := s!"Bag{e.tag.capitalize}"

/-- スライスをフィールドに持つ構造体の宣言 -/
def bagDecl (e : Elem) : String := s!"struct {bagName e} \{ int mark; {e.ty}[] xs; }"

/-- スライスをフィールドに持つ構造体の変数 `h` の宣言 -/
def bagLocal (e : Elem) : String := s!"{bagName e} h = {bagName e} \{ mark: 1, xs: [] };"

/-- 場所ごとの、スライスを用意する文 -/
def Holder.setup (h : Holder) (e : Elem) (n : Nat) : Setup :=
  match h with
  | .local => { body := [s!"{e.ty}[] xs = [];"] ++ pushAll e "xs" n, path := "xs" }
  | .field => { decls := [bagDecl e], body := [bagLocal e] ++ pushAll e "h.xs" n, path := "h.xs" }
  | .arrow =>
    { decls := [bagDecl e], body := [bagLocal e, s!"{bagName e}* hp = &h;"] ++ pushAll e "hp->xs" n, path := "hp->xs" }
  | .global =>
    let name := s!"g_list_{e.tag}"
    -- 同じプログラムの他の検査が入れた要素が残らないように、空にしてから使う
    { decls := [s!"{e.ty}[] {name} = [];"], body := [s!"{name}.clear();"] ++ pushAll e name n, path := name }

/-- `xs[n]` を読む検査 -/
def sliceGetCase (h : Holder) (e : Elem) (t : IndexTy) : ExecCase :=
  let n := sliceLenOf e t
  let vs := sliceReads e t
  let u := h.setup e n
  { name := s!"slice_get_{h.tag}_{e.tag}_{t.name}"
    decls := e.readDecls ++ u.decls
    body := u.body ++ eachValue t "n" vs [e.showStmt s!"{u.path}[n]"]
    expect := vs.map fun v =>
      Line.exact (e.shown (Index.readSlice .zero (cells n) v)) s!"{t.name} の n = {v} のときの xs[n]" }

/-- 値の並びの順に、添字の要素へ書いた後のスライスの中身 -/
def slicePutAll (before : List Cell) (vs : List Int) : List Cell :=
  vs.zipIdx.foldl (fun cells (v, i) => Index.writeSlice cells v (.num (fresh i))) before

/-- `xs[n]` へ書く検査（範囲の外の書き込みは何もしない） -/
def slicePutCase (h : Holder) (e : Elem) (t : IndexTy) : ExecCase :=
  let n := sliceLenOf e t
  let vs := sliceIndexes t
  let u := h.setup e n
  let after := slicePutAll (cells n) vs
  { name := s!"slice_put_{h.tag}_{e.tag}_{t.name}"
    decls := e.writeDecls ++ u.decls
    body := u.body ++ eachValue t "n" vs [s!"{u.path}[n] = {e.gen s!"{fresh 0} + ni"};"] ++
      [printLine ("len " ++ hole s!"{u.path}.len()")] ++ scan e u.path n
    expect := [Line.exact s!"len {after.length}" "書き込みの後の長さ"] ++
      scanLines e (cells n) after s!"{t.name} の添字の書き込み" }

/--
仮引数で受け取ったスライスを、仮引数の添字で読み書きする検査。
仮引数のスライスが、渡したスライスと要素を共有するかどうかを定めた文書が無いので、呼び出すごとに要素を入れ直し、書いた後の要素は、呼ばれた関数の中で調べる。
-/
def sliceParamCase (e : Elem) (t : IndexTy) : ExecCase :=
  let n := sliceLenOf e t
  let vs := sliceIndexes t
  let fn := s!"take_list_{e.tag}_{t.name}"
  let what := fun (v : Int) => s!"{t.name} の n = {v} の、仮引数の s[n]"
  { name := s!"slice_param_{e.tag}_{t.name}"
    decls := e.writeDecls ++ [e.showDecl,
      s!"void {fn}({e.ty}[] s, {t.name} n, int k) \{ {e.showStmt "s[n]"} s[n] = {e.gen "k"}; for (int i = 0; i < {n}; i++) \{ if (!same_{e.tag}(s[i], i)) \{ show_at_{e.tag}(i, s[i]); } } {printLine ("len " ++ hole "s.len()")} }"]
    body := [s!"{e.ty}[] xs = [];"] ++
      eachValue t "n" vs (["xs.clear();"] ++ pushAll e "xs" n ++ [s!"{fn}(xs, n, {fresh 0} + ni);"])
    expect := vs.zipIdx.flatMap fun (v, i) =>
      let after := Index.writeSlice (cells n) v (.num (fresh i))
      [Line.exact (e.shown (Index.readSlice .zero (cells n) v)) s!"{what v}"] ++
      scanLines e (cells n) after s!"{what v} への書き込み" ++ [Line.exact s!"len {after.length}" s!"{what v} への書き込みの後の長さ"] }

/-- メソッドの中の、`self` のフィールドのスライスを、仮引数の添字で読み書きする検査 -/
def sliceSelfCase (e : Elem) (t : IndexTy) : ExecCase :=
  let n := sliceLenOf e t
  let vs := sliceIndexes t
  let shelf := s!"Shelf{e.tag.capitalize}{t.name.capitalize}"
  let after := slicePutAll (cells n) vs
  { name := s!"slice_self_{e.tag}_{t.name}"
    decls := e.writeDecls ++ [e.showDecl, s!"struct {shelf} \{ int lead; {e.ty}[] xs; }",
      s!"impl {shelf} \{ {e.ty} look({t.name} n) \{ return self.xs[n]; } void mark({t.name} n, {e.ty} v) \{ self.xs[n] = v; } }"]
    body := [s!"{shelf} h = {shelf} \{ lead: 1, xs: [] };"] ++ pushAll e "h.xs" n ++
      eachValue t "n" vs [e.showStmt "h.look(n)"] ++
      eachValue t "k" vs [s!"h.mark(k, {e.gen s!"{fresh 0} + ki"});"] ++
      [printLine ("len " ++ hole "h.xs.len()")] ++ scan e "h.xs" n
    expect := (vs.map fun v =>
        Line.exact (e.shown (Index.readSlice .zero (cells n) v)) s!"{t.name} の n = {v} のときの self.xs[n]") ++
      [Line.exact s!"len {after.length}" "書き込みの後の長さ"] ++
      scanLines e (cells n) after s!"{t.name} の添字の self.xs[n] への書き込み" }

/--
構造体のスライスの、要素のフィールドの検査。
範囲の外の要素のフィールドは、読み出しがゼロ値になり、代入（`xs[n].b = v`）と複合代入（`xs[n].c += v`）は何もしない。
`++` は、範囲の中の要素だけで使う。
-/
def sliceMemberCase (e : Elem) (t : IndexTy) : ExecCase :=
  let n := sliceLen t
  let vs := sliceIndexes t
  let set := if e == .wide then "(500000 + mi) as long" else "500000 + mi"
  let parts := fun (v : Int) => match Index.readSlice .zero (cells n) v with
    | .zero => [0, 0, 0]
    | .num k => e.values k
  let inside := fun (v : Int) => (Index.position n v).isSome
  let written := vs.zipIdx.filter fun (v, _) => inside v
  { name := s!"slice_member_{e.tag}_{t.name}"
    decls := e.writeDecls
    body := [s!"{e.ty}[] xs = [];"] ++ pushAll e "xs" n ++
      eachValue t "n" vs [printAll ["xs[n].a", "xs[n].b", "xs[n].c"]] ++
      eachValue t "m" vs [s!"xs[m].b = {set};", "xs[m].c += 7;"] ++ eachValue t "k" (vs.filter inside) ["xs[k].a++;"] ++
      [printLine ("len " ++ hole "xs.len()")] ++ scan e "xs" n
    expect :=
      (vs.map fun v =>
        Line.exact (" ".intercalate ((parts v).map toString)) s!"{t.name} の n = {v} のときの xs[n].a、xs[n].b、xs[n].c") ++
      [Line.exact s!"len {n}" "書き込みの後の長さ"] ++
      ((written.mergeSort fun x y => x.1 ≤ y.1).map fun (v, i) =>
        let old := parts v
        Line.exact s!"{v} {Elem.join [old.getD 0 0 + 1, 500000 + i, old.getD 2 0 + 7]}" s!"{t.name} の n = {v} の xs[n].a、xs[n].b、xs[n].c への書き込みの後の要素") }

/-! ## 部分スライス -/

/-- 部分スライスの検査に使う長さ -/
def partLen : Nat := 300

/-- 部分スライスの、開始と終端の組（範囲の中） -/
def partInside : List (Int × Int) :=
  [(0, 300), (0, 0), (0, 1), (1, 3), (149, 151), (200, 299), (299, 300), (300, 300)]

/-- 部分スライスの、開始と終端の組（長さに合わせて切り詰められる範囲と、負の開始） -/
def partOutside : List (Int × Int) :=
  [(10, 5), (-2, 300), (-300, 2), (-301, 3), (-2147483648, 4), (0, 301), (290, 2147483647), (2147483647, 2147483647)]

/-- 部分スライスの、`int` に収まらない開始と終端の組（下位の32ビットは、どれも範囲の中の別の位置になる） -/
def partLong : List (Int × Int) :=
  [(0, 4294967301), (4294967301, 300), (-4294967291, 7), (297, 9223372036854775807), (-9223372036854775808, 3),
   (4294967296, 4294967301)]

/-- 部分スライスの出力（長さ、先頭の2個、真ん中、末尾の要素。空のスライスの読み出しは、ゼロ値になる） -/
def partText (e : Elem) (part : Option (List Cell)) : String :=
  match part with
  | none => undefinedText
  | some ys =>
    let c : Int := ys.length
    let read := fun i => e.shown (Index.readSlice .zero ys i)
    s!"{ys.length} {read 0} {read 1} {read (c / 2)} {read (c - 1)}"

/-- 部分スライス `ys` の、長さと4個の要素を1行に出力する関数 -/
def showPartDecl (e : Elem) : String :=
  let reads := ["0", "1", "c / 2", "c - 1"].map fun i => e.pattern s!"ys[{i}]"
  s!"void show_part_{e.tag}({e.ty}[] ys) \{ int c = ys.len() as int; {printLine (" ".intercalate (hole "c" :: reads))} }"

/-- 開始と終端の組を順に使って、部分スライスを出力する文 -/
def partBody (e : Elem) (t : IndexTy) (source : String) (pairs : List (Int × Int)) : List String :=
  [valuesDecl t "los" (pairs.map (·.1)), valuesDecl t "his" (pairs.map (·.2))] ++
  loop "i" pairs.length [
    s!"{t.name} lo = los[i];",
    s!"{t.name} hi = his[i];",
    s!"{e.ty}[] both = {source}[lo:hi];",
    s!"{e.ty}[] tail = {source}[lo:];",
    s!"{e.ty}[] head = {source}[:hi];",
    s!"show_part_{e.tag}(both);", s!"show_part_{e.tag}(tail);", s!"show_part_{e.tag}(head);" ]

/-- 部分スライスの期待する行 -/
def partLines (e : Elem) (what : String) (pairs : List (Int × Int)) : List Line :=
  let source := cells partLen
  pairs.flatMap fun (a, b) => [
    Line.exact (partText e (Index.slicePart source (some a) (some b))) s!"{what}[{a}:{b}] の長さと要素",
    Line.exact (partText e (Index.slicePart source (some a) none)) s!"{what}[{a}:] の長さと要素",
    Line.exact (partText e (Index.slicePart source none (some b))) s!"{what}[:{b}] の長さと要素" ]

/-- 部分スライスの検査の宣言 -/
def partDecls (e : Elem) : List String := e.structDecls ++ [e.genDecl, showPartDecl e]

/-- スライスの部分スライスの検査 -/
def partSliceCase (e : Elem) (t : IndexTy) : ExecCase :=
  let pairs := partInside ++ partOutside ++ (if t.width == 64 then partLong else [])
  { name := s!"part_slice_{e.tag}_{t.name}"
    decls := partDecls e
    body := [s!"{e.ty}[] xs = [];"] ++ pushAll e "xs" partLen ++ partBody e t "xs" pairs
    expect := partLines e s!"{t.name} の添字の xs" pairs }

/-- 固定長配列の部分スライスの検査（範囲の外の規則は、スライスについてだけ書かれているので、範囲の中だけ） -/
def partArrayCase (e : Elem) (t : IndexTy) : ExecCase :=
  { name := s!"part_array_{e.tag}_{t.name}"
    decls := partDecls e
    body := [s!"{e.ty}[{partLen}] a;"] ++ fill e "a" partLen ++ partBody e t "a" partInside
    expect := partLines e s!"{t.name} の添字の a" partInside }

/-- 部分スライスの添字に使える、文書が挙げている型 -/
def partTypes : List IndexTy := [.int, .long]

#guard partText .long (Index.slicePart (cellsOf 300) (some (-2)) none) ==
  s!"2 {Elem.longValue 298} {Elem.longValue 299} {Elem.longValue 299} {Elem.longValue 299}"
#guard partText .int (Index.slicePart (cellsOf 300) (some 10) (some 5)) == "0 0 0 0 0"
-- 範囲の中だけの組である
#guard partInside.all fun (a, b) => 0 ≤ a && a ≤ b && b ≤ (partLen : Int)
-- 使う組では、終端が負にならない（負の終端の意味は、文書に無い）
#guard (partOutside ++ partLong).all fun (_, b) => 0 ≤ b
#guard partOutside.all fun (a, b) => IndexTy.int.holds a && IndexTy.int.holds b

/-! ## 組み合わせの一覧 -/

/-- ローカル変数のスライスの検査 -/
def sliceLocalCases : List ExecCase :=
  elemIndexPairs.flatMap fun (e, t) => [sliceGetCase .local e t, slicePutCase .local e t]

/-- 場所を変えた検査と、フィールドの検査 -/
def sliceSpotCases : List ExecCase :=
  ((elemIndexPairs spotElems).flatMap fun (e, t) =>
    ([Holder.field, .arrow, .global].flatMap fun h => [sliceGetCase h e t, slicePutCase h e t]) ++
    [sliceParamCase e t, sliceSelfCase e t]) ++
  ((elemIndexPairs [.tri, .wide]).map fun (e, t) => sliceMemberCase e t)

/-- その他の要素の型の検査（要素の型ごとに、読み書きに使うランタイムの関数が違う） -/
def sliceKindCases : List ExecCase :=
  (elemIndexPairs Elem.others kindTypes).flatMap fun (e, t) => [sliceGetCase .local e t, slicePutCase .local e t]

/-- 部分スライスの検査 -/
def partCases : List ExecCase :=
  (elemIndexPairs Elem.all partTypes).flatMap fun (e, t) => [partSliceCase e t, partArrayCase e t]

/-! ## 符号なしの大きい開始と終端 -/

/-- 部分スライスの開始と終端に、最上位のビットが立つ符号なしの値を書く検査（負の数として扱うと、末尾から数えた別の要素になる。値が位置と同じになる配列を使う） -/
def partUnsignedCases : List ExecCase :=
  let mk (name : String) (setup : List String) (part : String) (len first : Nat) : ExecCase :=
    { name := s!"part_unsigned_{name}", body := setup ++ [s!"long[] p = xs[{part}];", "println(\"{p.len()} {p[0]}\");"], expect := [.exact s!"{len} {first}"] }
  let array (n : Nat) (place : String := "") := [s!"{place}long[{n}] xs;", s!"for (int i = 0; i < {n}; i++) \{ xs[i] = i as long; }"]
  let slice := ["long[] xs;", "for (int i = 0; i < 300; i++) { xs.push(i as long); }"]
  [ mk "utiny_start" (array 300 ++ ["utiny n = 200;"]) "n:" 100 200,
    mk "utiny_end" (array 300 ++ ["utiny n = 250;"]) ":n" 250 0,
    mk "utiny_both" (array 300 ++ ["utiny n = 200;", "utiny m = 250;"]) "n:m" 50 200,
    mk "ushort_start" (array 70000 "static " ++ ["ushort n = 40000;"]) "n:" 30000 40000,
    mk "slice_start" (slice ++ ["utiny n = 200;"]) "n:" 100 200,
    -- 範囲の外の終端は、スライスの長さに切り詰める
    mk "slice_end" (slice ++ ["uint n = 3000000000;"]) ":n" 300 0 ]

end CmVerify.Items.Cm.Mem03
