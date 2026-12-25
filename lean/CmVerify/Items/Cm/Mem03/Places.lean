import CmVerify.Items.Cm.Mem03.Pointers
import CmVerify.Items.Cm.Mem03.Slices

/-!
# CM-MEM-03 の、添字の値を置く場所

添字とずらす量に、ローカル変数でない式を書いて、配列、スライス、ポインタを読み書きする。
式の型は、どれも整数の型 `T` である（`widen` と `sum` だけは、式の型が `T` と違う）。

| 場所 | 添字に書く式 |
|---|---|
| `global` | グローバル変数 |
| `static` | 関数の中の `static` 変数 |
| `field` | 構造体のフィールド `k.at` |
| `arrow` | ポインタ越しの、構造体のフィールド `kp->at` |
| `element` | 配列の要素 `ks[one]`（内側の添字の型も `T`） |
| `list` | スライスの要素 `ks[one]` |
| `deref` | ポインタの指す値 `*r` |
| `call` | 関数の戻り値 |
| `alias` | `typedef` で付けた別名の型の変数 |
| `choice` | 三項演算子の値 |
| `narrow` | `long` の値を `as` で `T` へ変換した値 |
| `widen` | `T` の値を `as` で `long` へ変換した値 |
| `sum` | 式 `n + 1` |

- `place_get_<場所>_<整数>`: `a[x]`、`xs[x]`、`p[x]`、`*(p + x)`、`*(x + p)`、`*(q - x)` を読む
- `place_put_<場所>_<整数>`: `a[x]`、`xs[x]`、`p[x]`、`*(p + x)`、`*(q - x)` へ書いた後で、全ての要素を調べる（5つの書き込みの位置が、どれも違うように起点を決める）
- `place_self_<整数>`: メソッドの中の `self` のフィールド `p[self.at]`
- `step_<整数>`: 値の変わる式 `a[n++]`、`p[--n]` など
- `char_<整数>`: `char` の値を、`as` で整数の型へ変換した値
- `generic_<要素>_<整数>`: 要素の型を型パラメータにした、ジェネリック関数

要素の型は、`generic` のほかは `long` である。
配列に収まらない大きい値は、`CmVerify/Items/Cm/Mem03/Far.lean` の検査で、同じ場所に置いて使う。

`sum` の `n + 1` は、`int` のリテラルとの加算で、型は広い方になる（`docs/design/CANONICAL_SPEC.md` の10.2節の「整数同士の幅混在（`int × long` 等）は従来どおりコード生成の幅合わせによる（結果型はより広い方）。」）。
そのため、`ushort` の `65535 + 1` は、`int` の `65536` になる（16ビットで折り返さない）。
幅が同じで符号の違う `uint` と `int` の加算の型は、どの文書にも決まりが無いので、`uint` では、`int` に収まる値だけを使う（どちらの型でも、同じ値になる）。
-/

namespace CmVerify.Items.Cm.Mem03

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Index (IndexTy)
open CmVerify.Spec.Decay (Pointer elemAddr)

/-- 添字の値を置く場所 -/
inductive Place where
  | global
  | static
  | field
  | arrow
  | element
  | list
  | deref
  | call
  | alias
  | choice
  | narrow
  | widen
  | sum
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Place

def all : List Place :=
  [.global, .static, .field, .arrow, .element, .list, .deref, .call, .alias, .choice, .narrow, .widen, .sum]

/-- 検査の名前に使う名前 -/
def tag : Place → String
  | .global => "global"
  | .static => "static"
  | .field => "field"
  | .arrow => "arrow"
  | .element => "element"
  | .list => "list"
  | .deref => "deref"
  | .call => "call"
  | .alias => "alias"
  | .choice => "choice"
  | .narrow => "narrow"
  | .widen => "widen"
  | .sum => "sum"

/-- 添字をフィールドに持つ構造体の名前 -/
def keyName (t : IndexTy) : String := s!"Key{t.name.capitalize}"

/-- 添字をフィールドに持つ構造体の宣言（前後に、別の値のフィールドを置く） -/
def keyDecl (t : IndexTy) : String := s!"struct {keyName t} \{ {t.name} lead; {t.name} at; {t.name} trail; }"

/-- 検査に要る宣言 -/
def decls (l : Place) (t : IndexTy) : List String :=
  match l with
  | .global => [s!"{t.name} g_at_{t.name} = 0;"]
  | .field | .arrow => [keyDecl t]
  | .call => [s!"{t.name} echo_{t.name}({t.name} x) \{ return x; }"]
  | .alias => [s!"typedef Step{t.name.capitalize} = {t.name};"]
  | _ => []

/-- ループの前に置く文（`v` は、値の変数の名前） -/
def before (l : Place) (t : IndexTy) (v : String) : List String :=
  match l with
  | .static => [s!"static {t.name} {v}_kept = 0;"]
  | _ => []

/-- 変数 `v` の値を、場所へ入れる文 -/
def setup (l : Place) (t : IndexTy) (v : String) : List String :=
  match l with
  | .global => [s!"g_at_{t.name} = {v};"]
  | .static => [s!"{v}_kept = {v};"]
  | .field => [s!"{keyName t} {v}_key = {keyName t} \{ lead: 1, at: {v}, trail: 2 };"]
  | .arrow => [
      s!"{keyName t} {v}_key = {keyName t} \{ lead: 1, at: {v}, trail: 2 };",
      s!"{keyName t}* {v}_ref = &{v}_key;" ]
  | .element => [s!"{t.name}[3] {v}_keys = [0, {v}, 2];", s!"{t.name} {v}_one = 1;"]
  | .list => [s!"{t.name}[] {v}_keys = [0, {v}, 2];", s!"{t.name} {v}_one = 1;"]
  | .deref => [s!"{t.name}* {v}_ref = &{v};"]
  | .alias => [s!"Step{t.name.capitalize} {v}_step = {v};"]
  | .choice => [s!"{t.name} {v}_other = 1;"]
  | .narrow => [s!"long {v}_wide = {v} as long;"]
  | _ => []

/-- 添字に書く式 -/
def expr (l : Place) (t : IndexTy) (v : String) : String :=
  match l with
  | .global => s!"g_at_{t.name}"
  | .static => s!"{v}_kept"
  | .field => s!"{v}_key.at"
  | .arrow => s!"{v}_ref->at"
  | .element | .list => s!"{v}_keys[{v}_one]"
  | .deref => s!"*{v}_ref"
  | .call => s!"echo_{t.name}({v})"
  | .alias => s!"{v}_step"
  | .choice => s!"({v} != {v}_other) ? ({v}) : ({v}_other)"
  | .narrow => s!"{v}_wide as {t.name}"
  | .widen => s!"{v} as long"
  | .sum => s!"{v} + 1"

/-- 変数の値が `v` のときの、式の値 -/
def value (l : Place) (v : Int) : Int :=
  match l with
  | .sum => v + 1
  | _ => v

end Place

/-- 配列の長さ（16ビットの型は、最上位のビットが立った値が届く長さ） -/
def placeLen (t : IndexTy) : Nat := if t.width == 16 then longLen else 300

/-- 配列とスライスの両方に使う、変数の値（0以上） -/
def placeAhead (t : IndexTy) : List Int :=
  match t with
  | .tiny => [0, 1, 100, 126]
  | .short => [0, 1, 200, 32766]
  | .ushort => [0, 1, 200, 32768, 40000, 65535]
  | _ => if t.signed then [0, 1, 100, 140] else [0, 1, 128, 200, 254]

/-- ポインタとスライスに使う、負の値 -/
def placeBehind (t : IndexTy) : List Int :=
  match t with
  | .tiny => [-1, -100, -128]
  | .short => [-1, -200, -32768]
  | _ => if t.signed then [-1, -100, -140] else []

#guard IndexTy.all.all fun t => (placeAhead t ++ placeBehind t).all t.holds
-- `n + 1` が型の範囲を超えるのは、`ushort` の最大値だけである
#guard IndexTy.all.all fun t => (placeAhead t).all fun v => t.holds (v + 1) || (t == .ushort && v == 65535)
-- `uint` の値は、`int` に収まる
#guard (placeAhead .uint).all fun v => IndexTy.int.holds (v + 1)

/-- 配列、スライス、ポインタを用意する文 -/
def placeSetup (n base back : Nat) : List String :=
  let keyword := if n == longLen then "static " else ""
  [s!"{keyword}long[{n}] a;"] ++ fill .long "a" n ++
  ["long[] xs = [];"] ++ pushAll .long "xs" n "u" ++
  [s!"long* p = &a[{base}];", s!"long* q = &a[{back}];"]

/-- 場所を変えて読む検査 -/
def placeGetCase (l : Place) (t : IndexTy) : ExecCase :=
  let n := placeLen t
  let base := forwardBase t n
  let back := backwardBase t n
  let ahead := (placeAhead t).filter fun v => t.holds (l.value v) || l == .sum
  let behind := placeBehind t
  let p := elemAddr base
  let q := elemAddr back
  let x := fun v => l.expr t v
  let e := Elem.long
  let pointers := fun (v : String) => [
    e.showStmt s!"xs[{x v}]", e.showStmt s!"p[{x v}]", e.showStmt s!"*(p + ({x v}))",
    e.showStmt s!"*(({x v}) + p)", e.showStmt s!"*(q - ({x v}))" ]
  let lines := fun (v : Int) =>
    let i := l.value v
    let what := fun s => s!"{t.name} の値が {i} のときの {s}"
    [ Line.exact (e.shown (Index.readSlice .zero (cells n) i)) (what "xs[x]"),
      cellLine e (Index.load (cells n) p i) (what s!"p[x]（p = &a[{base}]）"),
      cellLine e (Index.load (cells n) p i) (what "*(p + x)"),
      cellLine e (Index.load (cells n) p i) (what "*(x + p)"),
      cellLine e ((Index.minus q i).bind (Decay.deref (cells n))) (what s!"*(q - x)（q = &a[{back}]）") ]
  { name := s!"place_get_{l.tag}_{t.name}"
    decls := e.readDecls ++ l.decls t
    body := placeSetup n base back ++ l.before t "n" ++
      eachValue t "n" ahead (l.setup t "n" ++ [e.showStmt s!"a[{x "n"}]"] ++ pointers "n") ++
      (if behind.isEmpty then [] else l.before t "m" ++ eachValue t "m" behind (l.setup t "m" ++ pointers "m"))
    expect :=
      (ahead.flatMap fun v =>
        cellLine e (Index.readArray (cells n) (l.value v)) s!"{t.name} の値が {l.value v} のときの a[x]" :: lines v) ++
      (behind.flatMap lines) }

/-- 書き込みの起点の位置（5つの書き込みの位置が重ならないように、少しずつずらす） -/
def placePutBases (t : IndexTy) (n : Nat) : Nat × Nat × Nat :=
  let base := forwardBase t n
  let back := backwardBase t n
  if t.signed then (base + 3, base + 6, back - 4) else (base + 3, base + 6, back)

/-- 場所を変えて書く検査 -/
def placePutCase (l : Place) (t : IndexTy) : ExecCase :=
  let n := placeLen t
  let (b1, b2, b3) := placePutBases t n
  let e := Elem.long
  let x := l.expr t "n"
  -- 0以上と負の値を1つずつ使う
  let ahead := match t with
    | .tiny => 100
    | .short => 32000
    | .ushort => 40000
    | _ => if t.signed then 100 else 200
  let vs := if t.signed then [ahead, -ahead] else [ahead]
  let value := fun (k : Nat) => e.gen s!"{fresh 0} + ni * 10 + {k}"
  let targets : List (Bool × (List Cell → Int → Cell → Option (List Cell))) := [
    (true, fun c i v => Index.writeArray c i v),
    (false, fun c i v => Index.store c (elemAddr b1) i v),
    (false, fun c i v => Index.store c (elemAddr b2) i v),
    (false, fun c i v => Index.store c (elemAddr b3) (-i) v) ]
  let after := vs.zipIdx.foldlM (fun cells (v, i) =>
    let at_ := l.value v
    targets.zipIdx.foldlM (fun cells ((guarded, write), k) =>
      if guarded && at_ < 0 then some cells else write cells at_ (.num (fresh (i * 10 + k)))) cells) (cells n)
  let list := vs.zipIdx.foldl (fun cells (v, i) => Index.writeSlice cells (l.value v) (.num (fresh (i * 10 + 4)))) (cells n)
  { name := s!"place_put_{l.tag}_{t.name}"
    decls := e.writeDecls ++ l.decls t
    body := placeSetup n b1 b3 ++ [s!"long* r = &a[{b2}];"] ++ l.before t "n" ++
      eachValue t "n" vs (l.setup t "n" ++ [
        s!"if (ni == 0) \{ a[{x}] = {value 0}; }",
        s!"p[{x}] = {value 1};",
        s!"*(r + ({x})) = {value 2};",
        s!"*(q - ({x})) = {value 3};",
        s!"xs[{x}] = {value 4};" ]) ++
      scan e "a" n ++ [printLine "list"] ++ scan e "xs" n "z" ++ [printLine "end"]
    expect := putLines e (cells n) after s!"{t.name} の値 {vs} による a、p、r、q の書き込み" ++ [Line.exact "list" "区切りの行"] ++
      scanLines e (cells n) list s!"{t.name} の値 {vs} による xs の書き込み" ++ [Line.exact "end" "最後の行"] }

-- 書き込みの検査では、変わる要素の数が、書き込みの数と同じになる（0以上の値は5個、負の値は、配列とスライスの分を除く3個）
#guard [IndexTy.utiny, .int, .tiny].all fun t =>
  (placePutCase .field t).expect.length == (if t.signed then 5 + 3 else 5) + 2

/-- メソッドの中の `self` のフィールドを、添字に使う検査 -/
def placeSelfCase (t : IndexTy) : ExecCase :=
  let n := placeLen t
  let base := forwardBase t n
  let back := backwardBase t n
  let name := Place.keyName t
  let e := Elem.long
  let vs := placeAhead t ++ placeBehind t
  { name := s!"place_self_{t.name}"
    decls := e.readDecls ++ [Place.keyDecl t,
      s!"impl {name} \{ long look(long* p) \{ return p[self.at]; } long ahead(long* p) \{ return *(p + self.at); } long behind(long* p) \{ return *(p - self.at); } }"]
    body := placeSetup n base back ++ eachValue t "n" vs [
      s!"{name} k = {name} \{ lead: 1, at: n, trail: 2 };",
      e.showStmt "k.look(p)", e.showStmt "k.ahead(p)", e.showStmt "k.behind(q)" ]
    expect := vs.flatMap fun v =>
      let c := Index.load (cells n) (elemAddr base) v
      [ cellLine e c s!"self.at = {v} のときの p[self.at]（p = &a[{base}]）",
        cellLine e c s!"self.at = {v} のときの *(p + self.at)",
        cellLine e ((Index.minus (elemAddr back) v).bind (Decay.deref (cells n)))
          s!"self.at = {v} のときの *(p - self.at)（p = &a[{back}]）" ] }

/-- 値の変わる式を添字に使う検査（後置は変わる前の値、前置は変わった後の値を使う） -/
def stepCase (t : IndexTy) : ExecCase :=
  let n := placeLen t
  let e := Elem.long
  -- 符号なしの型は、最上位のビットが立つ境目をまたぐ
  let v : Int := match t with
    | .tiny => 100
    | .short => 32000
    | .ushort => 32767
    | _ => if t.signed then 100 else 127
  let uses : List (String × Int) := [
    ("a[n++]", v), ("a[n]", v + 1), ("a[++n]", v + 2), ("p[n--]", v + 2), ("p[n]", v + 1), ("p[--n]", v),
    ("xs[n++]", v), ("xs[++n]", v + 2), ("*(p + n--)", v + 2), ("*(p + n)", v + 1) ]
  { name := s!"step_{t.name}"
    decls := e.readDecls
    body := placeSetup n 0 0 ++ [s!"{t.name} n = {v};"] ++ uses.map fun (x, _) => e.showStmt x
    expect := uses.map fun (x, i) => cellLine e (Index.readArray (cells n) i) s!"{t.name} の n で書いた {x}（添字の値は {i}）" }

/-- `char` の値を、整数の型へ変換して添字に使う検査に使う値（文字リテラルと、最上位のビットが立った値） -/
def charValues : List (String × Nat) := [("'A'", 65), ("'z'", 122), ("200 as char", 200)]

/-- `char` の値を、`as` で整数の型へ変換して添字に使う検査 -/
def charCase (t : IndexTy) : ExecCase :=
  let e := Elem.long
  let vs := charValues.filter fun (_, k) => t.holds k
  { name := s!"char_{t.name}"
    decls := e.readDecls
    body := placeSetup 300 0 299 ++ [s!"char[{vs.length}] cs = [{", ".intercalate (vs.map (·.1))}];"] ++
      loop "i" vs.length [
        "char c = cs[i];",
        e.showStmt s!"a[c as {t.name}]", e.showStmt s!"p[c as {t.name}]", e.showStmt s!"*(p + (c as {t.name}))",
        e.showStmt s!"*(q - (c as {t.name}))", e.showStmt s!"xs[c as {t.name}]" ]
    expect := vs.flatMap fun (x, k) =>
      let c := Index.readArray (cells 300) k
      [ cellLine e c s!"c が {x} のときの a[c as {t.name}]",
        cellLine e (Index.load (cells 300) (elemAddr 0) k) s!"c が {x} のときの p[c as {t.name}]",
        cellLine e (Index.load (cells 300) (elemAddr 0) k) s!"c が {x} のときの *(p + (c as {t.name}))",
        cellLine e ((Index.minus (elemAddr 299) k).bind (Decay.deref (cells 300))) s!"c が {x} のときの *(q - (c as {t.name}))",
        cellLine e c s!"c が {x} のときの xs[c as {t.name}]" ] }

/-- 要素の型を型パラメータにして、ポインタを整数の型 `t` の値で動かす関数 -/
def genericDecls (t : IndexTy) : List String := [
  s!"<T> T item_at_{t.name}(T* p, {t.name} n) \{ return p[n]; }",
  s!"<T> T item_ahead_{t.name}(T* p, {t.name} n) \{ return *(p + n); }",
  s!"<T> T item_behind_{t.name}(T* p, {t.name} n) \{ return *(p - n); }",
  s!"<T> void put_at_{t.name}(T* p, {t.name} n, T v) \{ p[n] = v; }",
  s!"<T> long gap_after_{t.name}(T* p, {t.name} n) \{ return (p + n) - p; }"]

/-- 要素の型を型パラメータにした関数の検査 -/
def genericCase (e : Elem) (t : IndexTy) : ExecCase :=
  let n := shortLen t
  let vs := Reach.index.values t n
  let ms := Reach.minus.values t n
  let p := elemAddr (Reach.index.base t n)
  let q := elemAddr (Reach.minus.base t n)
  let after := vs.zipIdx.foldlM (fun cells (v, i) => Index.store cells p v (.num (fresh i))) (cells n)
  { name := s!"generic_{e.tag}_{t.name}"
    decls := e.writeDecls ++ [e.showDecl] ++ genericDecls t
    body := [s!"{e.ty}[{n}] a;"] ++ fill e "a" n ++
      [s!"{e.ty}* p = &a[{p.offset}];", s!"{e.ty}* q = &a[{q.offset}];"] ++
      eachValue t "n" vs [
        e.showStmt s!"item_at_{t.name}(p, n)", e.showStmt s!"item_ahead_{t.name}(p, n)", printAll [s!"gap_after_{t.name}(p, n)"]] ++
      eachValue t "m" ms [e.showStmt s!"item_behind_{t.name}(q, m)"] ++
      eachValue t "k" vs [s!"put_at_{t.name}(p, k, {e.gen s!"{fresh 0} + ki"});"] ++ scan e "a" n ++ [printLine "end"]
    expect :=
      (vs.flatMap fun v =>
        let c := Index.load (cells n) p v
        [ cellLine e c s!"T が {e.ty}、{t.name} の n = {v} のときの p[n]",
          cellLine e c s!"T が {e.ty}、{t.name} の n = {v} のときの *(p + n)",
          Line.exact (((Index.plus p v).map fun r => toString (Index.gap r p)).getD undefinedText)
            s!"T が {e.ty}、{t.name} の n = {v} のときの (p + n) - p" ]) ++
      (ms.map fun v =>
        cellLine e ((Index.minus q v).bind (Decay.deref (cells n))) s!"T が {e.ty}、{t.name} の n = {v} のときの *(p - n)") ++
      putLines e (cells n) after s!"T が {e.ty}、{t.name} の n による p[n] への書き込み" ++ [Line.exact "end" "最後の行"] }

/-- 場所を変えて読む検査 -/
def placeGetCases : List ExecCase := Place.all.flatMap fun l => IndexTy.all.map fun t => placeGetCase l t

/-- 場所を変えて書く検査に使う整数の型 -/
def placePutTypes : List IndexTy := [.tiny, .utiny, .ushort, .uint, .long]

/-- 場所を変えて書く検査 -/
def placePutCases : List ExecCase := Place.all.flatMap fun l => placePutTypes.map fun t => placePutCase l t

/-- `self`、値の変わる式、`char`、ジェネリック関数の検査 -/
def placeRestCases : List ExecCase :=
  IndexTy.all.map placeSelfCase ++ IndexTy.all.map stepCase ++
  ([IndexTy.utiny, .int, .uint, .long, .usize].map charCase) ++
  ((elemIndexPairs [.tiny, .long, .tri]).map fun (e, t) => genericCase e t)

end CmVerify.Items.Cm.Mem03
