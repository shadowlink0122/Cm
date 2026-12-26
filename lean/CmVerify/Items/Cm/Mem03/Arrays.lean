import CmVerify.Items.Cm.Mem03.Base

/-!
# CM-MEM-03 の、固定長配列の添字

整数の型 `T` の変数 `n` を添字にして、固定長配列を読み書きする。

- `array_get_<場所>_<要素>_<整数>`: `a[n]` を読む
- `array_put_<場所>_<要素>_<整数>`: `a[n]` へ書いた後で、配列の全ての要素を調べる（書いた要素だけが変わっている）
- `array_addr_<要素>_<整数>`: `&a[n]` の位置と、指す先の要素を確かめる
- `array_member_<要素>_<整数>`: 構造体の配列の `a[n].b` を読み書きする

場所は、次のとおりである。

- `local`: ローカル変数（長さは、8ビットの型で256個、`ushort` で35000個、他の型で300個）
- `long`: `static` 変数の長い配列（長さは70000個。16ビット以上の型だけで確かめる）
- `global`: グローバル変数
- `field`: 構造体のフィールド（手前にも、同じ大きさの配列のフィールドを置く）
- `arrow`: ポインタ越しの、構造体のフィールド
- `nested`: 構造体の配列の要素のフィールド（構造体の配列の添字の型も `T`）
- `self`: メソッドの中の、`self` のフィールド
- `param`: 値渡しの仮引数（書いた値は、呼び出した側の配列に届かない）

`global`、`field`、`arrow`、`nested`、`self` の長さは、`ushort` で35000個、他の型で300個である。

手前のフィールドの配列には、違う値を入れておく。
添字が負の数と取り違えられると、手前のフィールドの要素を読み書きするので、出力が変わる。
-/

namespace CmVerify.Items.Cm.Mem03

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Index (IndexTy)
open CmVerify.Spec.Decay (Pointer elemAddr)

/-- 値の並びの順に、添字の要素へ書いた後の配列の中身（番号は `fresh 0` から順に使う） -/
def putAll (before : List Cell) (vs : List Int) : Option (List Cell) :=
  vs.zipIdx.foldlM (fun cells (v, i) => Index.writeArray cells v (.num (fresh i))) before

/-- 配列へ書いた後に、最初の値と違う要素を出力する行 -/
def putLines (e : Elem) (before : List Cell) (after : Option (List Cell)) (what : String) : List Line :=
  match after with
  | some after => scanLines e before after what
  | none => [Line.exact undefinedText what]

/-- 配列を置く場所 -/
inductive Spot where
  | local
  | long
  | global
  | field
  | arrow
  | nested
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Spot

/-- 検査の名前に使う名前 -/
def tag : Spot → String
  | .local => "local"
  | .long => "long"
  | .global => "global"
  | .field => "field"
  | .arrow => "arrow"
  | .nested => "nested"

/-- 配列の長さ（ローカル変数のほかの場所では、8ビットの型の配列も300個にして、型の最大値の先にも要素を置く） -/
def len (s : Spot) (t : IndexTy) : Nat :=
  match s with
  | .local => shortLen t
  | .long => longLen
  | _ => max 300 (shortLen t)

end Spot

/-- 同じ大きさの配列を2つ並べた構造体の名前 -/
def tablesName (e : Elem) (n : Nat) : String := s!"Tables{e.tag.capitalize}{n}"

/-- 同じ大きさの配列を2つ並べた構造体の宣言 -/
def tablesDecl (e : Elem) (n : Nat) : String :=
  s!"struct {tablesName e n} \{ {e.ty}[{n}] lo; {e.ty}[{n}] hi; }"

/-- グローバル変数の配列の名前 -/
def globalName (e : Elem) (n : Nat) : String := s!"g_cells_{e.tag}_{n}"

/-- 要素のゼロ値の式 -/
def zeroExpr : Elem → String
  | .tri => "Tri { a: 0, b: 0, c: 0 }"
  | .wide => "Wide { a: 0, b: 0, c: 0 }"
  | _ => "0"

/-- グローバル変数の配列の宣言（初期化子には1つの要素だけを書き、検査の始めに、全ての要素へ値を書く） -/
def globalDecl (e : Elem) (n : Nat) : String := s!"{e.ty}[{n}] {globalName e n} = [{zeroExpr e}];"

/-- 手前の配列の、先頭の要素に入れる値の番号（調べる配列の番号と重ならない） -/
def neighborBase : Nat := 60007

/-- 手前の配列の全ての要素へ値を書く文 -/
def fillNeighbor (e : Elem) (array : String) (n : Nat) : List String :=
  [s!"for (int l = 0; l < {n}; l++) \{ {array}[l] = {e.gen s!"{neighborBase} + l"}; }"]

/-- 手前の配列の、最初に入れた値と違う要素を出力する文 -/
def scanNeighbor (e : Elem) (array : String) (n : Nat) : List String :=
  loop "m" n [s!"if (!same_{e.tag}({array}[m], {neighborBase} + m)) \{ show_at_{e.tag}(m, {array}[m]); }"]

/-- 配列を用意する文と、配列を指す式 -/
structure Setup where
  decls : List String := []
  body : List String
  /-- 配列を指す式 -/
  path : String
  /-- 手前の配列を指す式（無ければ `none`） -/
  neighbor : Option String := none
  deriving Inhabited

/-- 場所ごとの、配列を用意する文（`t` は、添字の型） -/
def Spot.setup (s : Spot) (e : Elem) (t : IndexTy) (n : Nat) : Setup :=
  match s with
  | .local => { body := [s!"{e.ty}[{n}] a;"] ++ fill e "a" n, path := "a" }
  | .long => { body := [s!"static {e.ty}[{n}] a;"] ++ fill e "a" n, path := "a" }
  | .global =>
    let g := globalName e n
    { decls := [globalDecl e n], body := fill e g n, path := g }
  | .field =>
    { decls := [tablesDecl e n]
      body := [s!"{tablesName e n} h;"] ++ fillNeighbor e "h.lo" n ++ fill e "h.hi" n
      path := "h.hi", neighbor := some "h.lo" }
  | .arrow =>
    { decls := [tablesDecl e n]
      body := [s!"{tablesName e n} h;", s!"{tablesName e n}* hp = &h;"] ++ fillNeighbor e "hp->lo" n ++ fill e "hp->hi" n
      path := "hp->hi", neighbor := some "hp->lo" }
  | .nested =>
    { decls := [tablesDecl e n]
      body := [s!"{tablesName e n}[3] hs;", s!"{t.name} one = 1;"] ++ fillNeighbor e "hs[one].lo" n ++ fill e "hs[one].hi" n
      path := "hs[one].hi", neighbor := some "hs[one].lo" }

/-- `a[n]` を読む検査 -/
def arrayGetCase (s : Spot) (e : Elem) (t : IndexTy) : ExecCase :=
  let n := s.len t
  let vs := indexes t n
  let u := s.setup e t n
  { name := s!"array_get_{s.tag}_{e.tag}_{t.name}"
    decls := e.readDecls ++ u.decls
    body := u.body ++ eachValue t "n" vs [e.showStmt s!"{u.path}[n]"]
    expect := vs.map fun v => cellLine e (Index.readArray (cells n) v) s!"{t.name} の n = {v} のときの a[n]" }

/-- `a[n]` へ書く検査 -/
def arrayPutCase (s : Spot) (e : Elem) (t : IndexTy) : ExecCase :=
  let n := s.len t
  let vs := indexes t n
  let u := s.setup e t n
  let before := cells n
  { name := s!"array_put_{s.tag}_{e.tag}_{t.name}"
    decls := e.writeDecls ++ u.decls
    body := u.body ++ eachValue t "n" vs [s!"{u.path}[n] = {e.gen s!"{fresh 0} + ni"};"] ++ scan e u.path n ++
      (match u.neighbor with
       | some lo => scanNeighbor e lo n
       | none => []) ++ [printLine "end"]
    expect := putLines e before (putAll before vs) s!"{t.name} の添字の書き込み" ++ [Line.exact "end" "最後の行"] }

/-- `&a[n]` の検査 -/
def arrayAddrCase (e : Elem) (t : IndexTy) : ExecCase :=
  let n := shortLen t
  let vs := indexes t n
  { name := s!"array_addr_{e.tag}_{t.name}"
    decls := e.readDecls
    body := [s!"{e.ty}[{n}] a;"] ++ fill e "a" n ++
      eachValue t "n" vs [s!"{e.ty}* p = &a[n];", printAll ["p - &a[0]", "&a[n] == p"], e.showStmt "*p"]
    expect := vs.flatMap fun v =>
      let q := Index.plus (elemAddr 0) v
      [ Line.exact s!"{((q.map fun q => toString (Index.gap q (elemAddr 0))).getD undefinedText)} true"
          s!"{t.name} の n = {v} のときの &a[n] の位置",
        cellLine e (q.bind (Decay.deref (cells n))) s!"{t.name} の n = {v} のときの *(&a[n])" ] }

/-- 構造体の配列の、要素のフィールド `a[n].b` の検査（書いたフィールドだけが変わる） -/
def arrayMemberCase (e : Elem) (t : IndexTy) : ExecCase :=
  let n := shortLen t
  let vs := indexes t n
  -- フィールド `b` の型の値にする
  let set := if e == .wide then "(500000 + ni) as long" else "500000 + ni"
  let old := fun (v : Int) => (e.values v.toNat)
  { name := s!"array_member_{e.tag}_{t.name}"
    decls := e.writeDecls
    body := [s!"{e.ty}[{n}] a;"] ++ fill e "a" n ++
      eachValue t "n" vs [printAll ["a[n].a", "a[n].b", "a[n].c"], s!"a[n].b = {set};"] ++ scan e "a" n
    expect :=
      (vs.map fun v =>
        Line.exact (" ".intercalate ((old v).map toString)) s!"{t.name} の n = {v} のときの a[n].a、a[n].b、a[n].c") ++
      (vs.zipIdx.map fun (v, i) =>
        Line.exact s!"{v} {Elem.join ((old v).set 1 (500000 + i))}" s!"{t.name} の n = {v} の a[n].b への書き込みの後の要素") }

/--
値渡しの仮引数の配列を、仮引数の添字で読み書きする検査。
配列を値で渡す関数は、要素の数に応じて `-O3` のコンパイルに時間がかかるので、`ushort` の配列も300個にする。
-/
def arrayParamCase (e : Elem) (t : IndexTy) : ExecCase :=
  let n := min 300 (shortLen t)
  let vs := indexes t n
  let fn := s!"take_{e.tag}_{t.name}"
  { name := s!"array_param_{e.tag}_{t.name}"
    decls := e.structDecls ++ [e.genDecl, e.showDecl, e.sameDecl, e.showAtDecl,
      s!"void {fn}({e.ty}[{n}] m, {t.name} n, int k) \{ {e.showStmt "m[n]"} m[n] = {e.gen "k"}; for (int s = 0; s < {n}; s++) \{ if (!same_{e.tag}(m[s], s)) \{ show_at_{e.tag}(s, m[s]); } } }"]
    body := [s!"{e.ty}[{n}] a;"] ++ fill e "a" n ++
      eachValue t "n" vs [s!"{fn}(a, n, {fresh 0} + ni);"] ++ scan e "a" n ++ [printLine "end"]
    expect := (vs.zipIdx.flatMap fun (v, i) =>
        [cellLine e (Index.readArray (cells n) v) s!"{t.name} の n = {v} のときの、仮引数の m[n]"] ++
        putLines e (cells n) (Index.writeArray (cells n) v (.num (fresh i))) s!"{t.name} の n = {v} の、仮引数の m[n] への書き込み") ++
      [Line.exact "end" "呼び出した側の配列は変わらない"] }

/-- メソッドの中の `self` のフィールドの配列を、仮引数の添字で読み書きする検査 -/
def arraySelfCase (e : Elem) (t : IndexTy) : ExecCase :=
  let n := Spot.field.len t
  let vs := indexes t n
  let desk := s!"Desk{e.tag.capitalize}{t.name.capitalize}"
  { name := s!"array_self_{e.tag}_{t.name}"
    decls := e.writeDecls ++ [e.showDecl, s!"struct {desk} \{ {e.ty}[{n}] lo; {e.ty}[{n}] hi; }",
      s!"impl {desk} \{ {e.ty} look({t.name} n) \{ return self.hi[n]; } void mark({t.name} n, {e.ty} v) \{ self.hi[n] = v; } }"]
    body := [s!"{desk} h;"] ++ fillNeighbor e "h.lo" n ++ fill e "h.hi" n ++
      eachValue t "n" vs [e.showStmt "h.look(n)"] ++
      eachValue t "k" vs [s!"h.mark(k, {e.gen s!"{fresh 0} + ki"});"] ++
      scan e "h.hi" n ++ scanNeighbor e "h.lo" n ++ [printLine "end"]
    expect := (vs.map fun v => cellLine e (Index.readArray (cells n) v) s!"{t.name} の n = {v} のときの self.hi[n]") ++
      putLines e (cells n) (putAll (cells n) vs) s!"{t.name} の添字の self.hi[n] への書き込み" ++ [Line.exact "end" "最後の行"] }

/-- 要素の型と整数の型の、全ての組 -/
def elemIndexPairs (es : List Elem := Elem.all) (ts : List IndexTy := IndexTy.all) : List (Elem × IndexTy) :=
  es.flatMap fun e => ts.map fun t => (e, t)

/-- 16ビット以上の型 -/
def wideTypes : List IndexTy := IndexTy.all.filter (·.width ≥ 16)

/-- 場所を変えた検査に使う要素の型 -/
def spotElems : List Elem := [.int, .tri]

/-- ローカル変数の検査 -/
def arrayLocalCases : List ExecCase :=
  elemIndexPairs.flatMap fun (e, t) => [arrayGetCase .local e t, arrayPutCase .local e t]

/-- 長い配列の検査 -/
def arrayLongCases : List ExecCase :=
  (elemIndexPairs Elem.all wideTypes).flatMap fun (e, t) => [arrayGetCase .long e t, arrayPutCase .long e t]

/-- 場所を変えた検査 -/
def arraySpotCases : List ExecCase :=
  (elemIndexPairs spotElems).flatMap fun (e, t) =>
    ([Spot.global, .field, .arrow, .nested].flatMap fun s => [arrayGetCase s e t, arrayPutCase s e t]) ++ [arraySelfCase e t]

/-- 値渡しの仮引数の検査に使う、幅と符号の違う整数の型 -/
def paramTypes : List IndexTy := [.tiny, .utiny, .ushort, .uint, .long, .usize]

/-- 値渡しの仮引数の検査 -/
def arrayParamCases : List ExecCase := paramTypes.map fun t => arrayParamCase .int t

/-- 大きさの違う6個の型のほかの要素の型で確かめる、整数の型 -/
def kindTypes : List IndexTy := [.tiny, .utiny, .uint, .long]

/-- その他の要素の型の検査 -/
def arrayKindCases : List ExecCase :=
  (elemIndexPairs Elem.others kindTypes).flatMap fun (e, t) => [arrayGetCase .local e t, arrayPutCase .local e t]

/-- アドレスと、フィールドの検査 -/
def arrayPlaceCases : List ExecCase :=
  (elemIndexPairs.map fun (e, t) => arrayAddrCase e t) ++
  ((elemIndexPairs [.tri, .wide]).map fun (e, t) => arrayMemberCase e t)

end CmVerify.Items.Cm.Mem03
