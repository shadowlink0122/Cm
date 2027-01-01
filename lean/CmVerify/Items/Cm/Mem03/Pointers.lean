import CmVerify.Items.Cm.Mem03.Arrays
import CmVerify.Items.Cm.Mem03.Moves

/-!
# CM-MEM-03 の、ポインタの添字と加減算による読み書き

整数の型 `T` の変数 `n` で、ポインタの指す先を動かして、要素を読み書きする。
符号付きの型では、配列の途中を指すポインタを起点にして、負の値で手前の要素を読み書きする。
符号なしの型では、加算は配列の先頭、減算は配列の末尾を起点にする。

- `ptr_get_<場所>_<要素>_<整数>`: `p[n]`、`*(p + n)`、`*(n + p)`、`*(p - n)` を読む
- `ptr_put_<書き方>_<場所>_<要素>_<整数>`: 上の4つの書き方で書いた後に、配列の全ての要素を調べる
- `ptr_member_<要素>_<整数>`: `p[n].b`、`(p + n)->b`、`(p - n)->c` を読み、`p[n].b` へ書く
- `trip_<要素>_<整数>`: 配列に収まらない大きい値の、往復（`(p + n) - n`）と差（`(p + n) - p`）
- `size_<要素>`: 1つ進めたときのアドレスの差と、`sizeof`

場所は、次のとおりである。

- `local`: 配列とポインタが、同じ関数のローカル変数
- `param`: ポインタと整数を、関数の仮引数で受け取る（配列は、16ビット以上の型では、長さが70000の `static` 変数）
-/

namespace CmVerify.Items.Cm.Mem03

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Index (IndexTy)
open CmVerify.Spec.Decay (Pointer elemAddr)

/-- ポインタの指す先を書く書き方 -/
inductive Reach where
  | index
  | plus
  | left
  | minus
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Reach

def all : List Reach := [.index, .plus, .left, .minus]

/-- 検査の名前に使う名前 -/
def tag : Reach → String
  | .index => "index"
  | .plus => "plus"
  | .left => "left"
  | .minus => "minus"

/-- 要素を読み書きする式 -/
def expr (r : Reach) (p n : String) : String :=
  match r with
  | .index => s!"{p}[{n}]"
  | .plus => s!"*({p} + {n})"
  | .left => s!"*({n} + {p})"
  | .minus => s!"*({p} - {n})"

/-- 手前へ動かすかどうか -/
def backward : Reach → Bool
  | .minus => true
  | _ => false

/-- 読んだ値 -/
def read (r : Reach) (array : List Cell) (p : Pointer) (n : Int) : Option Cell :=
  if r.backward then Index.load array p (-n) else Index.load array p n

/-- 書いた後の配列の中身 -/
def write (r : Reach) (array : List Cell) (p : Pointer) (n : Int) (v : Cell) : Option (List Cell) :=
  if r.backward then Index.store array p (-n) v else Index.store array p n v

/-- 起点の位置 -/
def base (r : Reach) : IndexTy → Nat → Nat := moveBase r.backward

/-- 配列の中を指す値 -/
def values (r : Reach) : IndexTy → Nat → List Int := moveValues r.backward

end Reach

/-- ポインタと整数を置く場所 -/
inductive Site where
  | local
  | param
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Site

/-- 検査の名前に使う名前 -/
def tag : Site → String
  | .local => "local"
  | .param => "param"

/-- 配列の長さ -/
def len (s : Site) (t : IndexTy) : Nat :=
  match s with
  | .local => shortLen t
  | .param => if t.width == 8 then 256 else longLen

/-- 配列の宣言（長い配列は `static` 変数にする） -/
def array (s : Site) (e : Elem) (t : IndexTy) : String :=
  let keyword := if s.len t == longLen then "static " else ""
  s!"{keyword}{e.ty}[{s.len t}] a;"

end Site

/-- 仮引数で読む関数の名前 -/
def lookName (r : Reach) (e : Elem) (t : IndexTy) : String := s!"look_{r.tag}_{e.tag}_{t.name}"

/-- 仮引数で読む関数の定義 -/
def lookSource (r : Reach) (e : Elem) (t : IndexTy) : String :=
  s!"{e.ty} {lookName r e t}({e.ty}* p, {t.name} n) \{ return {r.expr "p" "n"}; }"

/-- 仮引数で書く関数の名前 -/
def markName (r : Reach) (e : Elem) (t : IndexTy) : String := s!"mark_{r.tag}_{e.tag}_{t.name}"

/-- 仮引数で書く関数の定義 -/
def markSource (r : Reach) (e : Elem) (t : IndexTy) : String :=
  s!"void {markName r e t}({e.ty}* p, {t.name} n, {e.ty} v) \{ {r.expr "p" "n"} = v; }"

#guard lookSource .minus .long .utiny == "long look_minus_long_utiny(long* p, utiny n) { return *(p - n); }"
#guard markSource .index .tri .short == "void mark_index_tri_short(Tri* p, short n, Tri v) { p[n] = v; }"

/-- 要素を読む検査 -/
def ptrGetCase (s : Site) (e : Elem) (t : IndexTy) : ExecCase :=
  let n := s.len t
  let ahead := [Reach.index, .plus, .left]
  let vs := Reach.index.values t n
  let ms := Reach.minus.values t n
  let p := elemAddr (Reach.index.base t n)
  let q := elemAddr (Reach.minus.base t n)
  let read := fun (r : Reach) (p n : String) =>
    match s with
    | .local => r.expr p n
    | .param => s!"{lookName r e t}({p}, {n})"
  let lines := fun (r : Reach) (p : Pointer) (v : Int) =>
    cellLine e (r.read (cells n) p v) s!"p = &a[{p.offset}]、{t.name} の n = {v} のときの {r.expr "p" "n"}"
  { name := s!"ptr_get_{s.tag}_{e.tag}_{t.name}"
    decls := e.readDecls ++ (if s == .param then Reach.all.map (lookSource · e t) else [])
    body := [s.array e t] ++ fill e "a" n ++
      [s!"{e.ty}* p = &a[{p.offset}];"] ++ eachValue t "n" vs (ahead.map fun r => e.showStmt (read r "p" "n")) ++
      [s!"{e.ty}* q = &a[{q.offset}];"] ++ eachValue t "m" ms [e.showStmt (read .minus "q" "m")]
    expect := (vs.flatMap fun v => ahead.map fun r => lines r p v) ++ (ms.map fun v => lines .minus q v) }

/-- 要素へ書く検査 -/
def ptrPutCase (r : Reach) (s : Site) (e : Elem) (t : IndexTy) : ExecCase :=
  let n := s.len t
  let vs := r.values t n
  let p := elemAddr (r.base t n)
  let value := e.gen s!"{fresh 0} + ni"
  let write :=
    match s with
    | .local => s!"{r.expr "p" "n"} = {value};"
    | .param => s!"{markName r e t}(p, n, {value});"
  let after := vs.zipIdx.foldlM (fun cells (v, i) => r.write cells p v (.num (fresh i))) (cells n)
  { name := s!"ptr_put_{r.tag}_{s.tag}_{e.tag}_{t.name}"
    decls := e.writeDecls ++ (if s == .param then [markSource r e t] else [])
    body := [s.array e t] ++ fill e "a" n ++ [s!"{e.ty}* p = &a[{p.offset}];"] ++ eachValue t "n" vs [write] ++
      scan e "a" n ++ [printLine "end"]
    expect := putLines e (cells n) after s!"{t.name} の n による {r.expr "p" "n"} への書き込み" ++ [Line.exact "end" "最後の行"] }

/-- 構造体の要素のフィールドの検査 -/
def ptrMemberCase (e : Elem) (t : IndexTy) : ExecCase :=
  let n := shortLen t
  let vs := Reach.index.values t n
  let ms := Reach.minus.values t n
  let p := elemAddr (Reach.index.base t n)
  let q := elemAddr (Reach.minus.base t n)
  let set := if e == .wide then "(500000 + ki) as long" else "500000 + ki"
  let field := fun (c : Option Cell) (i : Nat) => match c with
    | some (.num k) => toString ((e.values k).getD i 0)
    | _ => undefinedText
  let written := vs.zipIdx.map fun (v, i) => (((Index.plus p v).map (·.offset)).getD n, i)
  { name := s!"ptr_member_{e.tag}_{t.name}"
    decls := e.writeDecls
    body := [s!"{e.ty}[{n}] a;"] ++ fill e "a" n ++
      [s!"{e.ty}* p = &a[{p.offset}];"] ++ eachValue t "n" vs [printAll ["p[n].a", "p[n].b", "(p + n)->b", "(n + p)->c"]] ++
      [s!"{e.ty}* q = &a[{q.offset}];"] ++ eachValue t "m" ms [printAll ["(q - m)->a", "(q - m)->c"]] ++
      eachValue t "k" vs [s!"p[k].b = {set};"] ++ scan e "a" n
    expect :=
      (vs.map fun v =>
        let c := Reach.index.read (cells n) p v
        Line.exact (" ".intercalate [field c 0, field c 1, field c 1, field c 2])
          s!"p = &a[{p.offset}]、{t.name} の n = {v} のときの p[n].a、p[n].b、(p + n)->b、(n + p)->c") ++
      (ms.map fun v =>
        let c := Reach.minus.read (cells n) q v
        Line.exact (" ".intercalate [field c 0, field c 2])
          s!"q = &a[{q.offset}]、{t.name} の m = {v} のときの (q - m)->a、(q - m)->c") ++
      ((written.mergeSort fun x y => x.1 ≤ y.1).map fun (at_, i) =>
        Line.exact s!"{at_} {Elem.join ((e.values at_).set 1 (500000 + i))}" s!"p[k].b への書き込みの後の、位置 {at_} の要素") }

/-! ## 往復と差 -/

/--
往復と差に使う、型 `t` の値。
進めた先と戻した先のアドレスが64ビットに収まり、差が `long` に収まる値だけを使う。
-/
def tripValues (e : Elem) (t : IndexTy) : List Int :=
  (dedup (candidates ++ farCandidates)).filter fun v =>
    let bytes := v * e.size
    t.holds v && (farOffset .add e v).isSome && (farOffset .sub e v).isSome && -(2 ^ 63 : Int) ≤ bytes && bytes < 2 ^ 63

/-- 往復と差の検査（アドレスの計算だけで、読み書きはしない） -/
def tripCase (e : Elem) (t : IndexTy) : ExecCase :=
  let vs := tripValues e t
  let p := farPointer e
  let gap := fun (q : Option Pointer) => (q.map fun q => Index.gap q p)
  let show_ := fun (d : Option Int) => (d.map toString).getD undefinedText
  { name := s!"trip_{e.tag}_{t.name}"
    decls := e.structDecls
    body := [farDecl e "p"] ++ eachValue t "n" vs [
      printAll ["(p + n) - p", "(n + p) - p", "&p[n] - p", "p - (p - n)", "p - (p + n)"],
      printAll ["((p + n) - n) - p", "((p - n) + n) - p"] ]
    expect := vs.flatMap fun v =>
      let ahead := gap (Index.plus p v)
      let behind := gap (Index.minus p v)
      [ Line.exact (" ".intercalate [show_ ahead, show_ ahead, show_ ahead, show_ (behind.map (- ·)), show_ (ahead.map (- ·))])
          s!"{t.name} の n = {v} のときの (p + n) - p、(n + p) - p、&p[n] - p、p - (p - n)、p - (p + n)",
        Line.exact (" ".intercalate [
            show_ (gap ((Index.plus p v).bind (Index.minus · v))), show_ (gap ((Index.minus p v).bind (Index.plus · v)))])
          s!"{t.name} の n = {v} のときの ((p + n) - n) - p、((p - n) + n) - p" ] }

#guard (tripValues .long .ulong).contains 100000000000000000 && (tripValues .wide .long).contains (-100000000000000000)
#guard (tripValues .tiny .uint).contains 4294967295 && !(tripValues .tiny .usize).contains 9223372036854775813

/-- 要素の大きさの検査（1つ進めたときのアドレスの差が、`sizeof` と同じになる） -/
def sizeCase (e : Elem) : ExecCase :=
  { name := s!"size_{e.tag}"
    decls := e.structDecls
    body := [
      s!"{e.ty}[3] a;",
      s!"{e.ty}* p = &a[1];",
      printAll [s!"sizeof({e.ty})", "(&a[1] as long) - (&a[0] as long)", "((p + 1) as long) - (p as long)",
        "((p - 1) as long) - (p as long)"] ]
    expect := [Line.exact s!"{e.size} {e.size} {e.size} -{e.size}" "要素の大きさと、アドレスの差"] }

/-! ## 組み合わせの一覧 -/

/-- 読み出しの検査 -/
def ptrGetCases : List ExecCase :=
  elemIndexPairs.flatMap fun (e, t) => [ptrGetCase .local e t, ptrGetCase .param e t]

/-- その他の要素の型の検査 -/
def ptrKindCases : List ExecCase :=
  (elemIndexPairs Elem.others [.utiny, .long]).flatMap fun (e, t) =>
    [ptrGetCase .local e t, ptrPutCase .index .local e t, ptrPutCase .minus .local e t]

/-- 場所ごとの、書き込みの検査に使う書き方（`*(n + p)` への書き込みは、ローカル変数だけで確かめる） -/
def ptrPutForms : Site → List Reach
  | .local => Reach.all
  | .param => [.index, .plus, .minus]

/-- 書き込みの検査 -/
def ptrPutCases (s : Site) : List ExecCase :=
  elemIndexPairs.flatMap fun (e, t) => (ptrPutForms s).map fun r => ptrPutCase r s e t

/-- フィールド、往復、大きさの検査 -/
def ptrRestCases : List ExecCase :=
  ((elemIndexPairs [.tri, .wide]).map fun (e, t) => ptrMemberCase e t) ++
  (elemIndexPairs.map fun (e, t) => tripCase e t) ++ Elem.all.map sizeCase

end CmVerify.Items.Cm.Mem03
