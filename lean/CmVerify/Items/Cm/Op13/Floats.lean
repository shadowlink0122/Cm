import CmVerify.Items.Cm.Op13.Runs

/-!
# CM-OP-13 の、浮動小数の特別な値の検査

`NaN`、符号つきの零、無限大、非正規化数、隣り合う値を要素にした配列とスライスを比べる検査を置く。

- 値は、ビット列を整数の表に入れ、ポインタの変換で読み替える（リテラルには書かない）
- 表の全ての値の組 `(x, y)` について、次の2つの形を比べる
  - `[x, 2.5]` と `[y, 2.5]`（結果は、`x` と `y` が等しいかどうかで決まる）
  - `[1.5, x]` と `[2.5, y]`（先頭の要素が違うので、`x` と `y` によらず等しくない）
- `NaN` どうしの組と、`0.0` と `-0.0` の組は、結果を規定しないので、`true` か `false` であることだけを確かめる
- 負の値を入れない型（`ufloat` と `udouble`）には、符号のビットが1の値を入れない
- `ufloat` の固定長の配列は、同じ内容どうしの比較を検査として固定できないので、スライスだけで確かめる（`Elem.arraySame` の説明を参照）
-/

namespace CmVerify.Items.Cm.Op13

open CmVerify.Gen
open CmVerify.Spec

/-- `1.5` のビット列 -/
def oneBits (t : FTy) : Nat := dyadicBits t.fmt false 3 (-1)

/-- `2.5` のビット列 -/
def twoBits (t : FTy) : Nat := dyadicBits t.fmt false 5 (-1)

/-- 特別な値を含む、ビット列の集まり（値の説明と、ビット列） -/
def specialBits (t : FTy) : List (String × Nat) :=
  let f := t.fmt
  let sign := 2 ^ (f.width - 1)
  let inf := (2 ^ f.expBits - 1) * 2 ^ f.fracBits
  let nan := inf + 2 ^ (f.fracBits - 1)
  let common := [
    ("1.5", oneBits t), ("1.5 の隣の値", oneBits t + 1), ("NaN", nan), ("別のビット列の NaN", nan + 1),
    ("0.0", 0), ("無限大", inf), ("最小の正の値", 1), ("最大の有限の値", inf - 1) ]
  if t.nonNeg then common
  else common ++ [("-0.0", sign), ("負の無限大", sign + inf), ("符号のビットが1の NaN", sign + nan)]

/-- 特別な値（説明を、値の表示に使う） -/
def specialAtoms (t : FTy) : List Atom := (specialBits t).map fun (label, bits) => .f bits label

#guard (specialBits .double).map (·.2) == [
  0x3FF8000000000000, 0x3FF8000000000001, 0x7FF8000000000000, 0x7FF8000000000001, 0, 0x7FF0000000000000, 1, 0x7FEFFFFFFFFFFFFF,
  0x8000000000000000, 0xFFF0000000000000, 0xFFF8000000000000 ]
#guard (specialBits .ufloat).map (·.2) == [0x3FC00000, 0x3FC00001, 0x7FC00000, 0x7FC00001, 0, 0x7F800000, 1, 0x7F7FFFFF]
-- 値の種類ごとに、少なくとも2つの値がある
#guard FTy.all.all fun t => ((specialBits t).filter fun (_, b) => Sequence.kind t.fmt b == .nan).length ≥ 2
#guard [FTy.double, FTy.float].all fun t => ((specialBits t).filter fun (_, b) => Sequence.kind t.fmt b == .zero).length == 2
-- 負の値を入れない型の値は、符号のビットが0である
#guard [FTy.udouble, FTy.ufloat].all fun t => (specialBits t).all fun (_, b) => b < 2 ^ (t.fmt.width - 1)
-- 同じ値は無い
#guard FTy.all.all fun t => (dedup ((specialBits t).map (·.2))).length == (specialBits t).length

/-- 1組の値について、2つの形の比較の期待を作る -/
def specialLines (t : FTy) (rel : Rel) (x y : Atom) : List Line :=
  let e := Elem.float t
  let one : Atom := .f (oneBits t) "1.5"
  let two : Atom := .f (twoBits t) "2.5"
  [ resultLine (rel.eval e [x, two] [y, two]) 2 (explain e rel [x, two] [y, two]),
    resultLine (rel.eval e [one, x] [two, y]) 2 (explain e rel [one, x] [two, y]) ]

/-- 特別な値の全ての組を、長さ2の値（`isSlice` が真ならスライス、偽なら固定長の配列）にして比べる検査 -/
def specialCase (t : FTy) (rel : Rel) (isSlice : Bool) : ExecCase :=
  let e := Elem.float t
  let atoms := specialAtoms t
  let n := atoms.length
  let ty := if isSlice then s!"{t.name}[]" else s!"{t.name}[2]"
  let fn := if isSlice then sliceFn e rel else arrayFn e rel 2
  let fnDecl := if isSlice then sliceFnDecl e rel else arrayFnDecl e rel 2
  let table := (specialBits t).map (·.2) ++ [oneBits t, twoBits t]
  { name := s!"special_{if isSlice then "slice" else "array"}_{rel.name}_{t.name}"
    decls := e.decls ++ [fnDecl]
    body := [
      s!"{t.bitsTy}[{table.length}] bits = [{", ".intercalate (table.map toString)}];",
      s!"{t.name} one = {t.ofBits}(bits[{n}]);",
      s!"{t.name} two = {t.ofBits}(bits[{n + 1}]);",
      s!"for (int i = 0; i < {n}; i++) \{",
      s!"    for (int j = 0; j < {n}; j++) \{",
      s!"        {t.name} x = {t.ofBits}(bits[i]);",
      s!"        {t.name} y = {t.ofBits}(bits[j]);",
      s!"        {ty} xa = [x, two];",
      s!"        {ty} ya = [y, two];",
      s!"        {printTwo s!"{fn}(xa, ya)" s!"xa {rel.symbol} ya"}",
      s!"        {ty} xb = [one, x];",
      s!"        {ty} yb = [two, y];",
      s!"        {printTwo s!"{fn}(xb, yb)" s!"xb {rel.symbol} yb"}",
      "    }",
      "}" ]
    expect := atoms.flatMap fun x => atoms.flatMap fun y => specialLines t rel x y }

/-- 特別な値の検査 -/
def specialCases : List ExecCase :=
  FTy.all.flatMap fun t => Rel.all.flatMap fun rel =>
    [specialCase t rel true] ++ (if (Elem.float t).arraySame then [specialCase t rel false] else [])

-- 検査の形
#guard (specialCase .float .eq true).body == [
  "uint[13] bits = [1069547520, 1069547521, 2143289344, 2143289345, 0, 2139095040, 1, 2139095039, 2147483648, 4286578688, 4290772992, 1069547520, 1075838976];",
  "float one = float_of_bits(bits[11]);",
  "float two = float_of_bits(bits[12]);",
  "for (int i = 0; i < 11; i++) {",
  "    for (int j = 0; j < 11; j++) {",
  "        float x = float_of_bits(bits[i]);",
  "        float y = float_of_bits(bits[j]);",
  "        float[] xa = [x, two];",
  "        float[] ya = [y, two];",
  "        println(\"{slice_eq_float(xa, ya)} {xa == ya}\");",
  "        float[] xb = [one, x];",
  "        float[] yb = [two, y];",
  "        println(\"{slice_eq_float(xb, yb)} {xb == yb}\");",
  "    }",
  "}" ]
#guard (specialCase .double .ne false).name == "special_array_ne_double"
#guard ((specialCase .double .ne false).body.getD 7 "") == "        double[2] xa = [x, two];"
-- `[1.5, x]` と `[2.5, y]` は、どの組でも等しくない
#guard FTy.all.all fun t => (specialAtoms t).all fun x => (specialAtoms t).all fun y =>
  ((specialLines t .eq x y).getD 1 default).text == "false false" && ((specialLines t .ne x y).getD 1 default).text == "true true"
-- 結果を規定しない行は、`NaN` どうしの組と、`0.0` と `-0.0` の組だけである
#guard FTy.all.all fun t => (specialBits t).all fun (lx, bx) => (specialBits t).all fun (ly, b_y) =>
  let line := (specialLines t .eq (.f bx lx) (.f b_y ly)).getD 0 default
  let bothNan := Sequence.kind t.fmt bx == .nan && Sequence.kind t.fmt b_y == .nan
  let zeros := Sequence.kind t.fmt bx == .zero && Sequence.kind t.fmt b_y == .zero && bx != b_y
  line.isUnspec == (bothNan || zeros)
-- 結果の決まる行のうち、等しいのは、同じビット列の組だけである
#guard FTy.all.all fun t => (specialBits t).all fun (lx, bx) => (specialBits t).all fun (ly, b_y) =>
  let line := (specialLines t .eq (.f bx lx) (.f b_y ly)).getD 0 default
  line.isUnspec || (line.text == "true true") == (bx == b_y)
-- 行の数と、検査の数
#guard (specialCase .double .eq true).expect.length == 11 * 11 * 2 && (specialCase .udouble .eq true).expect.length == 8 * 8 * 2
#guard ((specialCase .double .eq true).expect.filter (·.isUnspec)).length == 3 * 3 + 2
#guard specialCases.length == 14

end CmVerify.Items.Cm.Op13
