import CmVerify.Items.Cm.Call06.Base

/-!
# CM-CALL-06 の、置き場所ごとの検査

- `value_` — インターフェース値の置き場所ごとに、別の型の値を入れ直しながら、3つのメソッドを呼ぶ
- `pointer_` — インターフェースへのポインタの置き場所ごとに、別の型の変数のアドレスを入れ直しながら、3つのメソッドを呼ぶ

どの検査も、同じ文の並びを使い、期待する行は、意味論から求める。
-/

namespace CmVerify.Items.Cm.Call06

open CmVerify.Gen
open CmVerify.Spec

/-- インターフェース値やポインタの置き場所 -/
structure Place where
  tag : String
  /-- トップレベルの宣言（`id` は、検査ごとに違う語） -/
  decls : (id : String) → List String := fun _ => []
  /-- 値を実引数で渡す場所（仮引数）かどうか -/
  given : Bool := false
  /-- 指す変数を、グローバル変数にするかどうか（関数より長く残る場所と、仮引数） -/
  outside : Bool := given
  /-- `i` 番目の場所を作って、式 `e` の値を入れる文 -/
  start : (id : String) → (i : Nat) → (e : String) → List String := fun _ _ _ => []
  /-- `i` 番目の場所を通した呼び出しの書き方 -/
  callee : (id : String) → (i : Nat) → Callee
  /-- 場所の値を、式 `e` の値へ入れ替える文（`none` なら、入れ替えずに、新しい場所を作る） -/
  put : Option ((id e : String) → List String) := none
  /-- 両隣の値を出力する文と、期待する行（最初の場所のもの） -/
  around : (id : String) → List String × List String := fun _ => ([], [])
  deriving Inhabited

/-- 場所の左右に置く値 -/
def left : Obj := { kind := 1, n := 61 }
def right : Obj := { kind := 2, n := 62 }

/-- 両隣のインターフェース値を通して読む文と、期待する行 -/
def elementsAround (l r : Callee) : List String × List String :=
  ([say (hole (l "read" ++ "(7)") ++ " " ++ hole (r "read" ++ "(8)"))], [s!"{(wideRead left 7)} {(textRead right 8)}"])
where
  wideRead (o : Obj) (k : Int) : String := ((wide.method "read").map fun m => (m o k).1).getD ""
  textRead (o : Obj) (k : Int) : String := ((text.method "read").map fun m => (m o k).1).getD ""

/-- 両隣のフィールドを出力する文と、期待する行 -/
def fieldsAround (p : String) (l r : Int) : List String × List String := ([say (hole s!"{p}.before" ++ " " ++ hole s!"{p}.after")], [s!"{l} {r}"])

/-- インターフェース値の場所（型の名前 `ty` は `Meter`）と、ポインタの場所（`ty` は `Meter*`）で、違う部分 -/
structure Flavor where
  /-- 宣言に書く型 -/
  ty : String
  /-- 配列の要素に書く型（ポインタは、別名を使う） -/
  elem : String := ty
  /-- 場所を表す式からの、呼び出しの書き方 -/
  via : String → Callee
  /-- 左右に置く値の宣言 -/
  sides : (id : String) → List String := fun _ => []
  /-- 左右に置く値の式（`left` と `right`） -/
  leftExpr : (id : String) → String
  rightExpr : (id : String) → String
  /-- グローバル変数の、最初の値の式と、`static` 変数の最初の値の式と、その宣言 -/
  initial : (id : String) → String
  initialStatic : (id : String) → String := initial
  initialDecls : (id : String) → List String := fun _ => []
  /-- 構造体の名前に付ける語 -/
  word : String

/-- インターフェース値 -/
def byValue : Flavor :=
  { ty := "Meter", via := dot, leftExpr := fun _ => Source.expr (.made left), rightExpr := fun _ => Source.expr (.made right)
    initial := fun id => s!"first_{id}", initialDecls := fun id => [s!"Small first_{id} = Small\{n: 1};"], word := "V" }

/-- インターフェースへのポインタ -/
def byPointer : Flavor :=
  { ty := "Meter*", elem := "MeterRef", via := arrow, sides := fun id => ["typedef MeterRef = Meter*;", s!"Wide left_{id} = {left.lit};", s!"Text right_{id} = {right.lit};"]
    leftExpr := fun id => s!"&left_{id}", rightExpr := fun id => s!"&right_{id}", initial := fun _ => "null", initialStatic := fun id => s!"&first_{id}"
    initialDecls := fun id => [s!"Small first_{id} = Small\{n: 1};"], word := "P" }

namespace Flavor

/-- `ty` のフィールドを、ほかのフィールドで挟んだ構造体 -/
def host (f : Flavor) : String := s!"struct Host{f.word} \{ long before; {f.ty} m; long after; }"

def hostLit (f : Flavor) (e : String) (l r : Int) : String := s!"Host{f.word}\{before: {l}, m: {e}, after: {r}}"

/-- ローカル変数 -/
def local' (f : Flavor) : Place :=
  { tag := "local", start := fun _ i e => [s!"{f.ty} m{i} = {e};"], callee := fun _ i => f.via s!"m{i}", put := some fun _ e => [s!"m0 = {e};"] }

/-- 仮引数 -/
def param (f : Flavor) : Place :=
  { tag := "param", given := true, callee := fun _ _ => f.via "m0", put := some fun _ e => [s!"m0 = {e};"] }

/-- 関数の戻り値（束ねずに呼ぶ） -/
def result (f : Flavor) : Place :=
  { tag := "result", decls := fun id => [block s!"{f.ty} keep_{id}(int deep, {f.ty} kept)" [s!"if (deep > 99) \{ return keep_{id}(deep - 100, kept); }", "return kept;"]]
    start := fun _ i e => [s!"{f.ty} m{i} = {e};"], callee := fun id i => f.via s!"keep_{id}(0, m{i})", put := some fun _ e => [s!"m0 = {e};"] }

/-- 構造体のフィールド -/
def field (f : Flavor) : Place :=
  { tag := "field", decls := fun _ => [f.host], start := fun _ i e => [s!"Host{f.word} h{i} = {f.hostLit e 71 72};"], callee := fun _ i => f.via s!"h{i}.m"
    put := some fun _ e => [s!"h0.m = {e};"], around := fun _ => fieldsAround "h0" 71 72 }

/-- 入れ子の構造体のフィールド -/
def nested (f : Flavor) : Place :=
  { tag := "nested", decls := fun _ => [f.host, s!"struct Outer{f.word} \{ long first; Host{f.word} h; long last; }"]
    start := fun _ i e => [s!"Outer{f.word} o{i} = Outer{f.word}\{first: 73, h: {f.hostLit e 71 72}, last: 74};"], callee := fun _ i => f.via s!"o{i}.h.m"
    put := some fun _ e => [s!"o0.h.m = {e};"], around := fun _ => ([say "{o0.first} {o0.h.before} {o0.h.after} {o0.last}"], ["73 71 72 74"]) }

/-- 構造体へのポインタを通したフィールド -/
def through (f : Flavor) : Place :=
  { tag := "through", decls := fun _ => [f.host], start := fun _ i e => [s!"Host{f.word} h{i} = {f.hostLit e 71 72};", s!"Host{f.word}* p{i} = &h{i};"]
    callee := fun _ i => f.via s!"p{i}->m", put := some fun _ e => [s!"p0->m = {e};"], around := fun _ => fieldsAround "h0" 71 72 }

/-- `self` のフィールド（構造体のメソッドの中から呼ぶ） -/
def self (f : Flavor) : Place :=
  { tag := "self"
    decls := fun _ => [s!"struct Owner{f.word} \{ long before; {f.ty} m; long after; }",
      block s!"impl Owner{f.word}" [block "long read(int k)" [s!"return {f.via "self.m" "read"}(k);"], block "void add(int d)" [f.via "self.m" "add" ++ "(d);"],
        block "string label()" [s!"return {f.via "self.m" "label"}();"], block s!"void put({f.ty} v)" ["self.m = v;"]]]
    start := fun _ i e => [s!"Owner{f.word} o{i} = Owner{f.word}\{before: 71, m: {e}, after: 72};"], callee := fun _ i => dot s!"o{i}"
    put := some fun _ e => [s!"o0.put({e});"], around := fun _ => fieldsAround "o0" 71 72 }

/-- 固定長配列の要素（`index` は、添字の式） -/
def elementAt (f : Flavor) (tag : String) (before : List String) (index : Int → String) : Place :=
  { tag, decls := f.sides
    start := fun id i e => (if i == 0 then before else []) ++ [s!"{f.elem}[3] xs{i} = [{f.leftExpr id}, {e}, {f.rightExpr id}];"]
    callee := fun _ i => f.via s!"xs{i}[{index 1}]", put := some fun _ e => [s!"xs0[{index 1}] = {e};"]
    around := fun _ => elementsAround (f.via s!"xs0[{index 0}]") (f.via s!"xs0[{index 2}]") }

/-- 固定長配列の要素（定数の添字） -/
def element (f : Flavor) : Place := f.elementAt "element" [] toString

/-- 固定長配列の要素（変数の添字） -/
def indexed (f : Flavor) : Place := f.elementAt "indexed" ["int at_m = 1;"] fun i => if i == 1 then "at_m" else if i == 0 then "at_m - 1" else "at_m + 1"

/-- 構造体の配列の、要素のフィールド -/
def elementField (f : Flavor) : Place :=
  { tag := "element_field", decls := fun id => f.sides id ++ [f.host]
    start := fun id i e => [s!"int at{i} = 1;", s!"Host{f.word}[2] hs{i} = [{f.hostLit (f.leftExpr id) 75 76}, {f.hostLit e 71 72}];"], callee := fun _ i => f.via s!"hs{i}[at{i}].m"
    put := some fun _ e => [s!"hs0[at0].m = {e};"], around := fun _ => ([say "{hs0[0].before} {hs0[0].after} {hs0[1].before} {hs0[1].after}"], ["75 76 71 72"]) }

/-- 構造体の中の、固定長配列の要素 -/
def fieldElement (f : Flavor) : Place :=
  { tag := "field_element", decls := fun id => f.sides id ++ [s!"struct Rack{f.word} \{ long before; {f.ty}[3] ms; long after; }"]
    start := fun id i e => [s!"int at{i} = 1;", s!"Rack{f.word} r{i} = Rack{f.word}\{before: 71, ms: [{f.leftExpr id}, {e}, {f.rightExpr id}], after: 72};"]
    callee := fun _ i => f.via s!"r{i}.ms[at{i}]", put := some fun _ e => [s!"r0.ms[at0] = {e};"]
    around := fun _ => let (a, b) := elementsAround (f.via "r0.ms[0]") (f.via "r0.ms[2]"); let (c, d) := fieldsAround "r0" 71 72; (a ++ c, b ++ d) }

/-- スライスの要素 -/
def sliceElement (f : Flavor) : Place :=
  { tag := "slice_element", decls := f.sides
    start := fun id i e => [s!"int at{i} = 1;", s!"{f.elem}[] xs{i};", s!"xs{i}.push({f.leftExpr id});", s!"xs{i}.push({e});", s!"xs{i}.push({f.rightExpr id});"]
    callee := fun _ i => f.via s!"xs{i}[at{i}]", put := some fun _ e => [s!"xs0[at0] = {e};"], around := fun _ => elementsAround (f.via "xs0[0]") (f.via "xs0[2]") }

/-- 構造体のスライスの、要素のフィールド -/
def sliceField (f : Flavor) : Place :=
  { tag := "slice_field", decls := fun id => f.sides id ++ [f.host]
    start := fun id i e => [s!"int at{i} = 1;", s!"Host{f.word}[] hs{i};", s!"hs{i}.push({f.hostLit (f.leftExpr id) 75 76});", s!"hs{i}.push({f.hostLit e 71 72});"]
    callee := fun _ i => f.via s!"hs{i}[at{i}].m", put := some fun _ e => [s!"hs0[at0].m = {e};"]
    around := fun _ => ([say "{hs0[0].before} {hs0[0].after} {hs0[1].before} {hs0[1].after}"], ["75 76 71 72"]) }

/-- 構造体の中の、スライスの要素 -/
def fieldSlice (f : Flavor) : Place :=
  { tag := "field_slice", decls := fun id => f.sides id ++ [s!"struct Bag{f.word} \{ long before; {f.ty}[] ms; long after; }"]
    start := fun id i e => [s!"int at{i} = 1;", s!"Bag{f.word} b{i} = Bag{f.word}\{before: 71, ms: [], after: 72};", s!"b{i}.ms.push({f.leftExpr id});", s!"b{i}.ms.push({e});", s!"b{i}.ms.push({f.rightExpr id});"]
    callee := fun _ i => f.via s!"b{i}.ms[at{i}]", put := some fun _ e => [s!"b0.ms[at0] = {e};"]
    around := fun _ => let (a, b) := elementsAround (f.via "b0.ms[0]") (f.via "b0.ms[2]"); let (c, d) := fieldsAround "b0" 71 72; (a ++ c, b ++ d) }

/-- ジェネリック構造体のフィールド -/
def generic (f : Flavor) : Place :=
  { tag := "generic", decls := fun _ => ["struct Box<T> { long before; T v; long after; }"]
    start := fun _ i e => [s!"{f.ty} v{i} = {e};", s!"Box<{f.ty}> b{i} = Box<{f.ty}>\{before: 71, v: v{i}, after: 72};"], callee := fun _ i => f.via s!"b{i}.v"
    put := some fun _ e => [s!"b0.v = {e};"], around := fun _ => fieldsAround "b0" 71 72 }

/-- グローバル変数 -/
def global (f : Flavor) : Place :=
  { tag := "global", outside := true, decls := fun id => f.initialDecls id ++ [s!"{f.ty} g_{id} = {f.initial id};"], start := fun id _ e => [s!"g_{id} = {e};"], callee := fun id _ => f.via s!"g_{id}"
    put := some fun id e => [s!"g_{id} = {e};"] }

/-- グローバルの構造体のフィールド -/
def globalField (f : Flavor) : Place :=
  { tag := "global_field", outside := true, decls := fun id => f.initialDecls id ++ [f.host, s!"Host{f.word} g_{id} = {f.hostLit (f.initial id) 71 72};"], start := fun id _ e => [s!"g_{id}.m = {e};"]
    callee := fun id _ => f.via s!"g_{id}.m", put := some fun id e => [s!"g_{id}.m = {e};"], around := fun id => fieldsAround s!"g_{id}" 71 72 }

/-- グローバルの固定長配列の要素 -/
def globalElement (f : Flavor) : Place :=
  { tag := "global_element", outside := true, decls := fun id => f.sides id ++ f.initialDecls id ++ [s!"{f.elem}[3] g_{id} = [{f.initial id}, {f.initial id}, {f.initial id}];"]
    start := fun id _ e => ["int at_m = 1;", s!"g_{id}[0] = {f.leftExpr id};", s!"g_{id}[at_m] = {e};", s!"g_{id}[2] = {f.rightExpr id};"], callee := fun id _ => f.via s!"g_{id}[at_m]"
    put := some fun id e => [s!"g_{id}[at_m] = {e};"], around := fun id => elementsAround (f.via s!"g_{id}[0]") (f.via s!"g_{id}[2]") }

/-- `static` 変数（宣言の初期化子は1回しか動かないので、最初の値は代入で入れる） -/
def static (f : Flavor) : Place :=
  { tag := "static", outside := true, decls := f.initialDecls, start := fun id _ e => [s!"static {f.ty} kept_{id} = {f.initialStatic id};", s!"kept_{id} = {e};"], callee := fun id _ => f.via s!"kept_{id}"
    put := some fun id e => [s!"kept_{id} = {e};"] }

/-- 値とポインタに共通の置き場所 -/
def places (f : Flavor) : List Place := [
  f.local', f.param, f.result, f.field, f.nested, f.through, f.self, f.element, f.indexed, f.elementField, f.fieldElement, f.sliceElement, f.sliceField, f.fieldSlice, f.generic,
  f.global, f.globalField, f.globalElement, f.static]

end Flavor

/-- ポインタを `*` でたどってから呼ぶ書き方 -/
def deref : Place :=
  { tag := "deref", start := fun _ i e => [s!"Meter* m{i} = {e};"], callee := fun _ i => dot s!"(*m{i})", put := some fun _ e => [s!"m0 = {e};"] }

/-! ## 文の並び -/

/-- 場所 `i` を作り直すか、場所 `0` の値を入れ替えて、使う場所の番号を返す -/
def Place.set (p : Place) (id : String) (i : Nat) (s : Source) : Build Nat := do
  match p.put with
  | some put =>
    Build.code (put id s.expr)
    Build.replace "place0" s
    pure 0
  | none =>
    Build.code (p.start id i s.expr)
    Build.attach s!"place{i}" s
    pure i

/-- 場所 `i` の値を読む -/
def Place.read (p : Place) (id : String) (i : Nat) (k : Int) : Item' := .read (p.callee id i) s!"place{i}" k

def Place.label (p : Place) (id : String) (i : Nat) : Item' := .label (p.callee id i) s!"place{i}"

/-- 仮引数の場所のときは、作った文を関数にして、最初の値を実引数で渡す -/
def Place.finish (p : Place) (name params args : String) (before : List String) (b : Build Unit) (decls : List String) : ExecCase :=
  let c := b.case name (p.decls name ++ decls)
  if p.given then { c with decls := c.decls ++ [block s!"void run_{name}({params})" c.body], body := before ++ [s!"run_{name}({args});"] } else { c with body := before ++ c.body }

/--
インターフェース値の置き場所の検査。

- 別のインターフェース値 `src` のコピー、`make_meter` の結果、構造体の変数からの変換を、順に入れる
- 入れるたびに、`read` と `label` で型と中身を確かめ、`add` の変更が、共有する値には見えて、変換元の変数には見えないことを確かめる
-/
def valueCase (p : Place) : ExecCase :=
  let name := "value_" ++ p.tag
  let src := dot "src"
  let init : Source := .made { kind := 0, n := 3 }
  p.finish name "Meter src, Meter m0" "src, src" [s!"Meter src = {init.expr};"] (decls := []) do
    Build.attach "src" init
    if !p.given then Build.code (p.start name 0 "src")
    Build.attach "place0" (.value "src")
    Build.show' [p.read name 0 1, p.label name 0]
    Build.add (p.callee name 0) "place0" 4
    Build.show' [p.read name 0 2, .read src "src" 2]
    let i ← p.set name 1 (.made { kind := 1, n := 5 })
    Build.show' [p.read name i 3, p.label name i, .read src "src" 3]
    Build.add (p.callee name i) s!"place{i}" 6
    Build.show' [p.read name i 4, .read src "src" 4]
    Build.declare "given" { kind := 2, n := 9 }
    let i ← p.set name 2 (.cell "given")
    Build.add (p.callee name i) s!"place{i}" 2
    Build.show' [p.read name i 5, p.label name i, .obj "given"]
    Build.write "given" 50
    Build.show' [p.read name i 6, .obj "given"]
    let i ← p.set name 3 (.value "src")
    Build.add (p.callee name i) s!"place{i}" 1
    Build.show' [p.read name i 7, p.label name i, .read src "src" 7]
    let (seen, out) := p.around name
    Build.code seen
    Build.expect out

/--
インターフェースへのポインタの置き場所の検査。

- 3つの型の変数のアドレスと、別のポインタのコピーを、順に入れる
- 入れるたびに、`read` と `label` で型と中身を確かめ、`add` の変更が元の変数に見えることと、元の変数の変更がポインタから見えることを確かめる
-/
def pointerCase (p : Place) : ExecCase :=
  let name := "pointer_" ++ p.tag
  let v := fun (n : String) => if p.outside then s!"to_{n}_{name}" else n
  let objs : List (String × Obj) := [(v "sm", { kind := 0, n := 3 }), (v "wi", { kind := 1, n := 5 }), (v "te", { kind := 2, n := 9 })]
  let globals := if p.outside then objs.map fun (n, o) => s!"{o.type} {n} = {o.lit};" else []
  p.finish name "Meter* m0" ("&" ++ v "sm") [] (decls := globals) do
    for (n, o) in objs do Build.declare n o (global := p.outside)
    if !p.given then Build.code (p.start name 0 ("&" ++ v "sm"))
    Build.attach "place0" (.addr (v "sm"))
    Build.show' [p.read name 0 1, p.label name 0]
    Build.add (p.callee name 0) "place0" 4
    Build.show' [p.read name 0 2, .obj (v "sm")]
    Build.write (v "sm") 50
    Build.show' [p.read name 0 3, p.label name 0]
    let i ← p.set name 1 (.addr (v "wi"))
    Build.show' [p.read name i 4, p.label name i, .obj (v "sm")]
    Build.add (p.callee name i) s!"place{i}" 6
    Build.show' [p.read name i 5, .obj (v "wi"), .obj (v "sm")]
    Build.code [s!"Meter* other = &{v "te"};"]
    Build.attach "other" (.addr (v "te"))
    let i ← p.set name 2 (.value "other")
    Build.add (p.callee name i) s!"place{i}" 2
    Build.show' [p.read name i 6, p.label name i, .obj (v "te"), .read (arrow "other") "other" 6]
    let (seen, out) := p.around name
    Build.code seen
    Build.expect out

/-- インターフェース値の置き場所の検査の全て -/
def valueCases : List ExecCase := byValue.places.map valueCase

/-- インターフェースへのポインタの置き場所の検査の全て -/
def pointerCases : List ExecCase := (byPointer.places ++ [deref]).map pointerCase

end CmVerify.Items.Cm.Call06
