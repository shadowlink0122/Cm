import CmVerify.Items.Cm.Mem03.Base

/-!
# CM-MEM-03 の、ポインタを動かす関数

ポインタと整数を受け取って、動かしたポインタを返すだけの関数と、2つのポインタの差を返すだけの関数を作る。
同じ関数を、全ての入力についての証明と、実行の照合の両方で確かめる。

| 関数 | 本体 |
|---|---|
| `add_<要素>_<整数>` | `return p + n;` |
| `radd_<要素>_<整数>` | `return n + p;` |
| `sub_<要素>_<整数>` | `return p - n;` |
| `idx_<要素>_<整数>` | `return &p[n];` |
| `diff_<要素>` | `return q - p;` |

- 証明: 全てのアドレスと、全ての整数の値について、戻り値のアドレスが、意味論の定義のアドレスと同じになる（64ビットに収まらないアドレスは、値を規定しない）
- 実行の照合
  - 配列の中を指す値では、戻り値の位置（`r - &a[0]`）と、指す先の要素の値を確かめる
  - 配列に収まらない大きい値と小さい値では、実在しないアドレスを起点にして、アドレスの差だけを確かめる（読み書きはしない）
-/

namespace CmVerify.Items.Cm.Mem03

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Index (IndexTy)
open CmVerify.Spec.Decay (Pointer elemAddr)

/-- ポインタを動かす書き方 -/
inductive Move where
  | add
  | radd
  | sub
  | idx
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Move

def all : List Move := [.add, .radd, .sub, .idx]

/-- 関数の名前の先頭 -/
def name : Move → String
  | .add => "add"
  | .radd => "radd"
  | .sub => "sub"
  | .idx => "idx"

/-- ポインタ `p` を整数 `n` だけ動かす式 -/
def expr (m : Move) (p n : String) : String :=
  match m with
  | .add => s!"{p} + {n}"
  | .radd => s!"{n} + {p}"
  | .sub => s!"{p} - {n}"
  | .idx => s!"&{p}[{n}]"

/-- 手前へ動かすかどうか -/
def backward : Move → Bool
  | .sub => true
  | _ => false

/-- 動かした後の位置 -/
def apply (m : Move) (p : Pointer) (n : Int) : Option Pointer :=
  if m.backward then Index.minus p n else Index.plus p n

end Move

/-- 関数の名前 -/
def moveName (m : Move) (e : Elem) (t : IndexTy) : String := s!"{m.name}_{e.tag}_{t.name}"

/-- ポインタを動かす関数の定義 -/
def moveSource (m : Move) (e : Elem) (t : IndexTy) : String :=
  s!"{e.ty}* {moveName m e t}({e.ty}* p, {t.name} n) \{ return {m.expr "p" "n"}; }"

/-- 差を返す関数の名前 -/
def diffName (e : Elem) : String := s!"diff_{e.tag}"

/-- 差を返す関数の定義 -/
def diffSource (e : Elem) : String := s!"long {diffName e}({e.ty}* q, {e.ty}* p) \{ return q - p; }"

#guard moveSource .add .long .utiny == "long* add_long_utiny(long* p, utiny n) { return p + n; }"
#guard moveSource .radd .tri .int == "Tri* radd_tri_int(Tri* p, int n) { return n + p; }"
#guard moveSource .sub .tiny .usize == "tiny* sub_tiny_usize(tiny* p, usize n) { return p - n; }"
#guard moveSource .idx .wide .short == "Wide* idx_wide_short(Wide* p, short n) { return &p[n]; }"
#guard diffSource .long == "long diff_long(long* q, long* p) { return q - p; }"

/-! ## 実在しないアドレスを起点にした、アドレスの計算 -/

/-- 起点のアドレス（`2^62` の近くの、全ての要素の大きさの倍数） -/
def farBase : Nat := 4611686018427387888

#guard Elem.all.all fun e => farBase % e.size == 0

/-- 起点を、アドレス `0` を先頭とする並びの、要素の位置で表したもの -/
def farPointer (e : Elem) : Pointer := elemAddr (farBase / e.size)

/-- 配列に収まらない値の候補（型の境目と、上位のビットを捨てると別の値になる値） -/
def farCandidates : List Int :=
  [-100000000000000000, -4294967297, -4294967291, -2147483649, -2147483648, -32768, -128, 127, 255, 32767, 40000, 65535,
   2147483647, 2147483648, 3000000000, 4294967295, 4294967296, 4294967301, 100000000000000000, 9223372036854775813]

/-- 動かした後のアドレスと、起点のアドレスの差（バイト数。アドレスが64ビットに収まらない値は `none`） -/
def farOffset (m : Move) (e : Elem) (v : Int) : Option Int :=
  (m.apply (farPointer e) v).bind fun q =>
    let address := q.offset * e.size
    if address < 2 ^ 64 then some ((address : Int) - farBase) else none

/-- 型 `t` の値のうち、動かした後のアドレスが64ビットに収まり、差を `long` か `ulong` で出力できるもの -/
def farValues (m : Move) (e : Elem) (t : IndexTy) : List Int :=
  farCandidates.filter fun v =>
    t.holds v && match farOffset m e v with
      | some d => if t.signed then -(2 ^ 63 : Int) ≤ d && d < 2 ^ 63 else true
      | none => false

/--
アドレスの差を出力する式。
符号付きの型は `long` で、符号なしの型は `ulong` で出力する（符号なしの型では、差が `long` に収まらない値も使う）。
-/
def farExpr (t : IndexTy) (r q : String) : String :=
  if t.signed then s!"({r} as long) - ({q} as long)" else s!"({r} as ulong) - ({q} as ulong)"

/-- アドレスの差の出力（符号なしの型で手前へ動かしたときは、64ビットで折り返す） -/
def farText (t : IndexTy) (d : Int) : String := toString (if t.signed then d else d % (2 ^ 64 : Int))

/-- 起点のポインタの宣言 -/
def farDecl (e : Elem) (q : String) : String := s!"{e.ty}* {q} = {farBase} as {e.ty}*;"

/-! ## 実行の照合 -/

/-- ポインタを動かす関数の検査 -/
def moveCase (m : Move) (e : Elem) (t : IndexTy) : ExecCase :=
  let fn := moveName m e t
  let n := shortLen t
  let base := moveBase m.backward t n
  let near := moveValues m.backward t n
  let far := farValues m e t
  let p := elemAddr base
  { name := fn
    decls := e.readDecls ++ [moveSource m e t]
    body :=
      [s!"{e.ty}[{n}] a;"] ++ fill e "a" n ++ [s!"{e.ty}* p = &a[{base}];"] ++
      eachValue t "n" near [s!"{e.ty}* r = {fn}(p, n);", printAll ["r - &a[0]"], e.showStmt "*r"] ++
      [farDecl e "q"] ++
      eachValue t "f" far [printAll [farExpr t s!"{fn}(q, f)" "q"]]
    expect :=
      (near.flatMap fun v =>
        let r := m.apply p v
        [ Line.exact ((r.map fun q => toString (Index.gap q (elemAddr 0))).getD undefinedText)
            s!"p = &a[{base}]、n = {v} のときの {m.expr "p" "n"} の位置",
          cellLine e (r.bind (Decay.deref (cells n))) s!"p = &a[{base}]、n = {v} のときの {m.expr "p" "n"} の指す要素" ]) ++
      (far.map fun v =>
        Line.exact (((farOffset m e v).map (farText t)).getD undefinedText)
          s!"n = {v} のときの {m.expr "p" "n"} と p のアドレスの差（バイト数）") }

/-- 差の検査に使う、位置の組（`q` の位置と、`p` の位置） -/
def diffPairs : List (Nat × Nat) := [(0, 0), (1, 0), (0, 1), (299, 0), (0, 299), (200, 45), (45, 200), (299, 299)]

/-- 差を返す関数の検査 -/
def diffCase (e : Elem) : ExecCase :=
  { name := diffName e
    decls := e.structDecls ++ [diffSource e]
    body := [
      s!"{e.ty}[300] a;",
      s!"int[{diffPairs.length}] qs = [{", ".intercalate (diffPairs.map fun (q, _) => toString q)}];",
      s!"int[{diffPairs.length}] ps = [{", ".intercalate (diffPairs.map fun (_, p) => toString p)}];" ] ++
      loop "i" diffPairs.length [printAll [s!"{diffName e}(&a[qs[i]], &a[ps[i]])", "&a[qs[i]] - &a[ps[i]]"]]
    expect := diffPairs.map fun (q, p) =>
      let d := Index.gap (elemAddr q) (elemAddr p)
      Line.exact s!"{d} {d}" s!"&a[{q}] - &a[{p}]（関数の戻り値と、式の値）" }

/-- `n + p` と `&p[n]` を確かめる要素の型（掛け算の要らない1バイト、2の累乗、2の累乗でない大きさ） -/
def otherMoveElems : List Elem := [.tiny, .long, .tri]

/-- ポインタを動かす関数の組（`p + n` と `p - n` は、要素の型と整数の型の全ての組。`n + p` と `&p[n]` は、要素の型を絞る） -/
def moves : List (Move × Elem × IndexTy) :=
  Elem.all.flatMap fun e => IndexTy.all.flatMap fun t =>
    (Move.all.filter fun m => m == .add || m == .sub || otherMoveElems.contains e).map fun m => (m, e, t)

/-- 要素の型 `e` の、ポインタを動かす関数の検査 -/
def moveCases (e : Elem) : List ExecCase :=
  ((moves.filter fun (_, e', _) => e' == e).map fun (m, e, t) => moveCase m e t) ++ [diffCase e]

/-! ## 全ての入力についての証明 -/

/-- 反例の割り当てから、型 `t` の値を読む -/
def counterValue (t : IndexTy) (assign : List (String × String)) (name : String) : Option Int :=
  (counterNat assign name).map fun x => Index.elems t.signed (BitVec.ofNat t.width x)

#guard counterValue .tiny [("x1", "200#8")] "x1" == some (-56)
#guard counterValue .utiny [("x1", "200#8")] "x1" == some 200
#guard counterValue .isize [("x1", "18446744073709551615#64")] "x1" == some (-1)

/--
反例の値で関数を呼び、アドレスの差だけを出力する検査。
反例のアドレスは、配列の外を指すことがあるので、読み書きしない。
-/
def moveConfirm (m : Move) (e : Elem) (t : IndexTy) (p : Nat) (v : Int) : ExecCase :=
  let fn := moveName m e t
  let d := (if m.backward then -v else v) * e.size
  { name := fn
    decls := e.structDecls ++ [moveSource m e t]
    body := [
      s!"ulong base = {literal p};",
      s!"{t.name} n = {literal v};",
      s!"{e.ty}* p = base as {e.ty}*;",
      printAll [s!"({fn}(p, n) as ulong) - base"] ]
    expect := [Line.exact (toString (d % (2 ^ 64 : Int))) s!"p = {p}、n = {v} のときの {m.expr "p" "n"} と p のアドレスの差"] }

/-- ポインタを動かす関数の証明の対象 -/
def moveProof (m : Move) (e : Elem) (t : IndexTy) : ProofCase :=
  let fn := moveName m e t
  let (escapes, address) :=
    if m.backward then ("Spec.Index.minusEscapes", "Spec.Index.addressMinus")
    else ("Spec.Index.plusEscapes", "Spec.Index.addressPlus")
  { name := fn
    decls := e.structDecls ++ [moveSource m e t]
    call := printAll [s!"{fn}(4096 as {e.ty}*, 3) as ulong"]
    binders := [("x0", "BitVec 64"), ("x1", s!"BitVec {t.width}")]
    irArgs := ["x0", "x1"]
    unspec := s!"({escapes} {e.size} x0 {t.signed} x1)"
    val := s!"({address} {e.size} x0 {t.signed} x1)"
    imports := ["CmVerify.Spec.Index"]
    confirm := fun assign =>
      match counterNat assign "x0", counterValue t assign "x1" with
      | some p, some v => some (moveConfirm m e t p v)
      | _, _ => none }

/-- 差を返す関数の、反例の値での検査（`q` は `p` の `k` 要素先） -/
def diffConfirm (e : Elem) (p k : Nat) : ExecCase :=
  let q : Nat := (p + k * e.size) % 2 ^ 64
  { name := diffName e
    decls := e.structDecls ++ [diffSource e]
    body := [
      s!"ulong base = {literal p};",
      s!"ulong other = {literal q};",
      printAll [s!"{diffName e}(other as {e.ty}*, base as {e.ty}*)"] ]
    expect := [Line.exact (toString (Index.elems true (BitVec.ofNat 64 k))) s!"p = {p}、q = {q} のときの q - p"] }

/--
差を返す関数の証明の対象。
`p` のアドレスが `x0`、`q` が `p` の `x1` 要素先を指すとき、差は `x1` になる。
-/
def diffProof (e : Elem) : ProofCase :=
  { name := diffName e
    decls := e.structDecls ++ [diffSource e]
    call := printAll [s!"{diffName e}({4096 + 3 * e.size} as {e.ty}*, 4096 as {e.ty}*)"]
    binders := [("x0", "BitVec 64"), ("x1", "BitVec 64")]
    irArgs := [s!"(Spec.Index.addressPlus {e.size} x0 true x1)", "x0"]
    unspec := s!"(Spec.Index.gapEscapes {e.size} x1)"
    val := "x1"
    imports := ["CmVerify.Spec.Index"]
    confirm := fun assign =>
      match counterNat assign "x0", counterNat assign "x1" with
      | some p, some k => some (diffConfirm e p k)
      | _, _ => none }

/--
証明の対象の全て（要素の型ごとに並べる）。
12バイトと24バイトの要素の差の証明は、他の証明より時間がかかるので、離れた位置に置いて、別のファイルで動くようにする。
-/
def proofs : List ProofCase :=
  Elem.all.flatMap fun e =>
    ((moves.filter fun (_, e', _) => e' == e).map fun (m, e, t) => moveProof m e t) ++ [diffProof e]

#guard proofs.length == (6 * 2 + 3 * 2) * 10 + 6
#guard (moveProof .sub .tri .utiny).val == "(Spec.Index.addressMinus 12 x0 false x1)"
#guard (moveProof .idx .long .isize).unspec == "(Spec.Index.plusEscapes 8 x0 true x1)"

end CmVerify.Items.Cm.Mem03
