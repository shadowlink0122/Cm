import CmVerify.Items.Cm.Op17.Base

/-!
# CM-OP-17 の、部分ビットを持つ値の置き場所

部分ビットの読み書きを、ローカル変数でない場所にも行う。

- `place_<置き場所>_<型>`: 3つの書き方（`x[hi:lo]`、`x[base +: w]`、`x[base -: w]`）で読んでから、3つの書き方で書く
  - 書くたびに、対象の値を読み直す
  - 最後に、前後に置いた値が変わっていないことを確かめる
- `method_<型>`: メソッドの中で、`self` のフィールドの部分ビットを読み書きする
- `parameter_<型>`: 仮引数の部分ビットへ直接書く（呼び出し側の変数は変わらない）

ポインタの添字（`p[1][7:4] = v`）は、ポインタの添字への書き込みが `-O1` 以上で消える不具合があり、部分ビットを使わなくても失敗するので、入れていない。
-/

namespace CmVerify.Items.Cm.Op17

open CmVerify.Gen
open CmVerify.Spec

/-- 部分ビットを持つ値の置き場所（関数は、型の名前を受け取る） -/
structure Place where
  name : String
  /-- トップレベルの宣言 -/
  decls : String → List String := fun _ => []
  /-- 値を用意する文（2つ目の引数は、対象の値の表記） -/
  setup : String → String → List String
  /-- 対象の式 -/
  target : String → String
  /-- 書いた後に、対象の値を読む式（ポインタ越しに書くときは、指す先の変数を直接読む） -/
  seen : String → String
  /-- 前後に置いた値の式 -/
  around : String → List String
  /-- 基点を、変数でなくリテラルで書く（括弧で始まる文の添字が変数の名前で始まると、別の不具合で構文エラーになる） -/
  literal : Bool := false
  deriving Inhabited

/-- 前後に値を置いた構造体の宣言 -/
def trio (t : String) : String := s!"struct Trio_{t} \{ {t} before; {t} value; {t} after; }"

/-- 前後に値を置いた構造体の値 -/
def trioValue (t x : String) : String := s!"Trio_{t}\{before: 17, value: {x}, after: 23}"

/-- 前後に値を置いた配列の値 -/
def three (x : String) : String := s!"[17, {x}, 23]"

/-- 置き場所の全て -/
def places : List Place := [
  { name := "local"
    setup := fun t x => [s!"{t} before = 17;", s!"{t} value = {x};", s!"{t} after = 23;"]
    target := fun _ => "value", seen := fun _ => "value", around := fun _ => ["before", "after"] },
  { name := "global"
    decls := fun t => [s!"{t} kept_before_{t} = 17;", s!"{t} kept_value_{t} = 0;", s!"{t} kept_after_{t} = 23;"]
    setup := fun t x => [s!"kept_value_{t} = {x};"]
    target := fun t => s!"kept_value_{t}", seen := fun t => s!"kept_value_{t}"
    around := fun t => [s!"kept_before_{t}", s!"kept_after_{t}"] },
  { name := "static"
    setup := fun t x => [s!"static {t} before = 17;", s!"static {t} value = {x};", s!"static {t} after = 23;"]
    target := fun _ => "value", seen := fun _ => "value", around := fun _ => ["before", "after"] },
  { name := "field"
    decls := fun t => [trio t]
    setup := fun t x => [s!"Trio_{t} p = {trioValue t x};"]
    target := fun _ => "p.value", seen := fun _ => "p.value", around := fun _ => ["p.before", "p.after"] },
  { name := "nested_field"
    decls := fun t => [trio t, s!"struct Holder_{t} \{ int id; Trio_{t} inner; int tail; }"]
    setup := fun t x => [s!"Holder_{t} h = Holder_{t}\{id: 5, inner: {trioValue t x}, tail: 6};"]
    target := fun _ => "h.inner.value", seen := fun _ => "h.inner.value"
    around := fun _ => ["h.inner.before", "h.inner.after"] },
  { name := "generic_field"
    decls := fun _ => ["struct Crate<V> { V before; V value; V after; }"]
    setup := fun t x => [s!"Crate<{t}> c = Crate<{t}>\{before: 17, value: {x}, after: 23};"]
    target := fun _ => "c.value", seen := fun _ => "c.value", around := fun _ => ["c.before", "c.after"] },
  { name := "element"
    setup := fun t x => [s!"{t}[3] a = {three x};", "int i = 1;"]
    target := fun _ => "a[i]", seen := fun _ => "a[1]", around := fun _ => ["a[0]", "a[2]"] },
  { name := "matrix"
    setup := fun t x => [s!"{t}[3][2] m = [[1, 2, 3], {three x}];", "int i = 1;"]
    target := fun _ => "m[i][1]", seen := fun _ => "m[1][1]", around := fun _ => ["m[1][0]", "m[1][2]"] },
  { name := "slice"
    setup := fun t x => [s!"{t}[] s = {three x};", "int i = 1;"]
    target := fun _ => "s[i]", seen := fun _ => "s[1]", around := fun _ => ["s[0]", "s[2]"] },
  { name := "element_field"
    decls := fun t => [trio t]
    setup := fun t x => [s!"Trio_{t}[2] ps = [{trioValue t "1"}, {trioValue t x}];", "int i = 1;"]
    target := fun _ => "ps[i].value", seen := fun _ => "ps[1].value", around := fun _ => ["ps[1].before", "ps[1].after"] },
  { name := "field_element"
    decls := fun t => [s!"struct Row_{t} \{ {t}[3] items; }"]
    setup := fun t x => [s!"Row_{t} r = Row_{t}\{items: {three x}};", "int i = 1;"]
    target := fun _ => "r.items[i]", seen := fun _ => "r.items[1]", around := fun _ => ["r.items[0]", "r.items[2]"] },
  { name := "pointer"
    setup := fun t x => [s!"{t} before = 17;", s!"{t} value = {x};", s!"{t} after = 23;", s!"{t}* q = &value;"]
    target := fun _ => "(*q)", seen := fun _ => "value", around := fun _ => ["before", "after"], literal := true },
  { name := "arrow"
    decls := fun t => [trio t]
    setup := fun t x => [s!"Trio_{t} p = {trioValue t x};", s!"Trio_{t}* q = &p;"]
    target := fun _ => "q->value", seen := fun _ => "p.value", around := fun _ => ["p.before", "p.after"] } ]

/-- 値の行（空白で区切って並べる） -/
def valuesLine (es : List String) : String := s!"println(\"{" ".intercalate (es.map fun e => "{" ++ e ++ "}")}\");"

/-- 置き場所の検査で使うビットの数（`isize` と `usize` の、31ビット目以上への書き込みは、`Functions.lean` の関数で確かめる） -/
def placeWidth (t : IntTy) : Nat := if IntTy.sized.contains t then 31 else t.width

/-- 置き場所の検査で使う、読む範囲と、書く範囲 -/
def placeSels (t : IntTy) : List Sel × List Sel :=
  let n := placeWidth t
  ([.range (n - 2) 1, .up 3, .down 2], [.range (n / 2 - 1) 1, .up 3, .down 2])

/-- 置き場所の検査で使う、範囲ごとの基点（真ん中と、一番上） -/
def placeBase (t : IntTy) : Sel → Nat
  | .down _ => placeWidth t - 1
  | _ => placeWidth t / 2

/-- 置き場所の検査で使う、もとの値と、書く値 -/
def placeValues (t : IntTy) : Int × Int := (wrap t (0xA5C396F00F1E2D4B % 2 ^ t.width), wrap t 0x33)

/-- 書く範囲を順に当てはめて、書くたびの値を並べる -/
def writeAll (t : IntTy) (x v : Int) : List Sel → List Int
  | [] => []
  | sel :: rest =>
    let y := setValue t t sel x (placeBase t sel) v
    y :: writeAll t y v rest

/-- 1つの置き場所と型の検査 -/
def placeCase (p : Place) (t : IntTy) : ExecCase :=
  let ty := t.name
  let (gets, sets) := placeSels t
  let (x, v) := placeValues t
  let baseName : Sel → String := fun sel => if p.literal then toString (placeBase t sel) else match sel with | .down _ => "high" | _ => "middle"
  let text := fun (sel : Sel) => sel.text (p.target ty) (baseName sel)
  { name := s!"place_{p.name}_{ty}"
    decls := p.decls ty
    body := p.setup ty (toString x) ++ (if p.literal then [] else [s!"uint middle = {placeBase t (.up 3)};", s!"uint high = {placeBase t (.down 2)};"]) ++ [s!"{ty} v = {v};"] ++
      gets.zipIdx.map (fun (sel, i) => s!"{ty} r{i} = {text sel};") ++ [valuesLine ["r0", "r1", "r2"]] ++
      sets.flatMap (fun sel => [s!"{text sel} = v;", valuesLine [p.seen ty]]) ++ [valuesLine (p.around ty)]
    expect := [.exact (" ".intercalate (gets.map fun sel => toString (getValue t t sel x (placeBase t sel)))) "読んだ値"] ++
      (writeAll t x v sets).map (line · "書いた後の値") ++ [.exact "17 23" "前後の値"] }

/-- メソッドの中で、`self` のフィールドの部分ビットを読み書きする検査 -/
def methodCase (t : IntTy) : ExecCase :=
  let ty := t.name
  let (x, v) := placeValues t
  let get := Sel.range (t.width - 2) 1
  let set := Sel.up 3
  { name := s!"method_{ty}"
    decls := [s!"struct Part_{ty} \{ {ty} before; {ty} value; {ty} after; }",
      s!"impl Part_{ty} \{ {ty} pick() \{ return {get.text "self.value" ""}; } void put(uint b, {ty} v) \{ {set.text "self.value" "b"} = v; } }"]
    body := [s!"Part_{ty} p = Part_{ty}\{before: 17, value: {x}, after: 23};", "println(\"{p.pick()}\");",
      s!"p.put({placeBase t set}, {v});", valuesLine ["p.before", "p.value", "p.after"]]
    expect := [line (getValue t t get x 0) "読んだ値", .exact s!"17 {setValue t t set x (placeBase t set) v} 23" "書いた後の値"] }

/-- 仮引数の部分ビットへ直接書く検査 -/
def parameterCase (t : IntTy) : ExecCase :=
  let ty := t.name
  let (x, v) := placeValues t
  let set := Sel.range (placeWidth t / 2) 1
  { name := s!"parameter_{ty}"
    decls := [s!"{ty} replaced_{ty}({ty} x, {ty} v) \{ {set.text "x" ""} = v; return x; }"]
    body := [s!"{ty} x = {x};", s!"{ty} y = replaced_{ty}(x, {v});", valuesLine ["y", "x"]]
    expect := [.exact s!"{setValue t t set x 0 v} {x}" "書いた後の値と、呼び出し側の値"] }

/-- 置き場所の検査の全て -/
def placeCases : List ExecCase :=
  (places.flatMap fun p => types.map (placeCase p)) ++ types.map methodCase ++ types.map parameterCase

#guard (placeCase (places.headD default) .uint).body.take 9 == ["uint before = 17;", "uint value = 253635915;", "uint after = 23;",
  "uint middle = 16;", "uint high = 31;", "uint v = 51;", "uint r0 = value[30:1];", "uint r1 = value[middle +: 3];", "uint r2 = value[high -: 2];"]
-- 読む値と書いた後の値は、もとの値とも、互いとも違う
#guard types.all fun t =>
  let (x, v) := placeValues t
  let ys := x :: writeAll t x v (placeSels t).2
  (dedup ys).length == ys.length

end CmVerify.Items.Cm.Op17
