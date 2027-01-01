import CmVerify.Items.Cm.Op17.Base

/-!
# CM-OP-17 の、部分ビットの読み書き1つだけの関数

型と範囲ごとに、読み書き1つだけの関数を作り、全ての入力についての証明と、実行の照合の両方で確かめる。

- `get_<変数の型>_<範囲>_<戻り値の型>`: 部分ビットを読んで、戻り値の型で受け取る
  - 戻り値の型は、変数と同じ型と、広い型（`long`、`ulong`）、狭い型（`tiny`）である
- `set_<変数の型>_<範囲>_<値の型>`: 部分ビットへ、引数の値を書く
  - 値の型は、変数と同じ型と、狭い符号付きの型（`tiny`）、広い符号なしの型（`ulong`）である（64ビットの変数では、`int` と `uint` も使う）
- `get_<変数の型>_<up か down><幅>_<基点の型>` と `set_<変数の型>_<up か down><幅>_<基点の型>`: 基点を引数で受け取る
  - 基点の型は `uint` で、変数の型が `uint` と `ulong` で幅が4ビットのものは、全ての整数の型で確かめる
  - 選ぶ範囲が変数の幅に収まらない基点では、値を比べない（異常終了と未定義の動作は許さない）
-/

namespace CmVerify.Items.Cm.Op17

open CmVerify.Gen
open CmVerify.Spec

/-- 部分ビットの読み書き1つだけの関数 -/
inductive Fn where
  /-- 定数の範囲を読む（変数の型、戻り値の型、範囲） -/
  | get (t r : IntTy) (sel : Sel)
  /-- 定数の範囲へ書く（変数の型、値の型、範囲） -/
  | set (t v : IntTy) (sel : Sel)
  /-- 引数の基点から読む（変数の型、基点の型、範囲） -/
  | getAt (t b : IntTy) (sel : Sel)
  /-- 引数の基点へ書く（変数の型、基点の型、範囲） -/
  | setAt (t b : IntTy) (sel : Sel)
  deriving Repr, BEq, Inhabited

namespace Fn

/-- 関数の名前（検査の名前と同じ） -/
def name : Fn → String
  | .get t r sel => s!"get_{t.name}_{sel.tag}_{r.name}"
  | .set t v sel => s!"set_{t.name}_{sel.tag}_{v.name}"
  | .getAt t b sel => s!"get_{t.name}_{sel.tag}_{b.name}"
  | .setAt t b sel => s!"set_{t.name}_{sel.tag}_{b.name}"

/-- 変数の型 -/
def obj : Fn → IntTy
  | .get t _ _ | .set t _ _ | .getAt t _ _ | .setAt t _ _ => t

/-- 関数の定義 -/
def decl (f : Fn) : String :=
  match f with
  | .get t r sel => s!"{r.name} {f.name}({t.name} x) \{ return {sel.text "x" ""}; }"
  | .set t v sel => s!"{t.name} {f.name}({t.name} x, {v.name} v) \{ {t.name} r = x; {sel.text "r" ""} = v; return r; }"
  | .getAt t b sel => s!"{t.name} {f.name}({t.name} x, {b.name} b) \{ return {sel.text "x" "b"}; }"
  | .setAt t b sel =>
    s!"{t.name} {f.name}({t.name} x, {b.name} b, {t.name} v) \{ {t.name} r = x; {sel.text "r" "b"} = v; return r; }"

/-- 全ての入力についての証明の対象 -/
def proof (f : Fn) : ProofCase :=
  let bv (t : IntTy) := s!"BitVec {t.width}"
  let lowTerm (sel : Sel) := match sel with
    | .range _ lo => s!"{lo}#32"
    | .up _ => "x1"
    | .down w => s!"(Spec.BitSlice.downLow {w} x1)"
  let outside (t : IntTy) (sel : Sel) := match sel with
    | .range _ _ => "false"
    | .up w => s!"(!Spec.BitSlice.upInside {t.width} {w} x1)"
    | .down w => s!"(!Spec.BitSlice.downInside {t.width} {w} x1)"
  let base : ProofCase :=
    { name := f.name, decls := [f.decl], call := "", binders := [], irArgs := [], val := "", imports := ["CmVerify.Spec.BitSlice"] }
  match f with
  | .get t r sel =>
    { base with
      call := s!"println(\"\{{f.name}(3)}\");"
      binders := [("x0", bv t)], irArgs := ["x0"]
      val := s!"(Spec.BitSlice.read {sel.width} {r.width} x0 {lowTerm sel})" }
  | .set t v sel =>
    { base with
      call := s!"println(\"\{{f.name}(3, 4)}\");"
      binders := [("x0", bv t), ("x1", bv v)], irArgs := ["x0", "x1"]
      val := s!"(Spec.BitSlice.write {sel.width} {v.signed} x0 {lowTerm sel} x1)" }
  | .getAt t b sel =>
    { base with
      call := s!"println(\"\{{f.name}(3, 4)}\");"
      binders := [("x0", bv t), ("x1", bv b)], irArgs := ["x0", "x1"]
      unspec := outside t sel
      val := s!"(Spec.BitSlice.read {sel.width} {t.width} x0 {lowTerm sel})" }
  | .setAt t b sel =>
    { base with
      call := s!"println(\"\{{f.name}(3, 4, 5)}\");"
      binders := [("x0", bv t), ("x1", bv b), ("x2", bv t)], irArgs := ["x0", "x1", "x2"]
      unspec := outside t sel
      val := s!"(Spec.BitSlice.write {sel.width} {t.signed} x0 {lowTerm sel} x2)" }

/-- 対象の値 `xs`、書く値 `vs`、基点 `bs` の組ごとに、関数を呼ぶ検査 -/
def call (f : Fn) (xs vs : List Int) (bs : List Nat) : ExecCase :=
  let t := f.obj
  let loop (i : String) (n : Nat) (inner : List String) :=
    [s!"for (int {i} = 0; {i} < {n}; {i}++) \{"] ++ inner.map ("    " ++ ·) ++ ["}"]
  let arr (ty : IntTy) (a : String) (vs : List Int) := s!"{ty.name}[{vs.length}] {a} = {array vs};"
  let show' (args : String) := [s!"println(\"\{{f.name}({args})}\");"]
  let c := fun (body : List String) (expect : List Line) => ({ name := f.name, decls := [f.decl], body, expect } : ExecCase)
  match f with
  | .get _ r sel =>
    c ([arr t "xs" xs] ++ loop "i" xs.length (show' "xs[i]"))
      (xs.map fun x => line (getValue t r sel x 0) s!"{f.name}({x})")
  | .set _ v sel =>
    c ([arr t "xs" xs, arr v "vs" vs] ++ loop "i" xs.length (loop "j" vs.length (show' "xs[i], vs[j]")))
      (xs.flatMap fun x => vs.map fun y => line (setValue t v sel x 0 y) s!"{f.name}({x}, {y})")
  | .getAt _ b sel =>
    c ([arr t "xs" xs, arr b "bs" (bs.map Int.ofNat)] ++
        loop "i" xs.length (loop "j" bs.length (show' "xs[i], bs[j]")))
      (xs.flatMap fun x => bs.map fun p => line (getValue t t sel x p) s!"{f.name}({x}, {p})")
  | .setAt _ b sel =>
    c ([arr t "xs" xs, arr b "bs" (bs.map Int.ofNat), arr t "vs" vs] ++
        loop "i" xs.length (loop "j" bs.length (loop "k" vs.length (show' "xs[i], bs[j], vs[k]"))))
      (xs.flatMap fun x => bs.flatMap fun p => vs.map fun y => line (setValue t t sel x p y) s!"{f.name}({x}, {p}, {y})")

/-- 値の配列を回して呼ぶ検査 -/
def exec (f : Fn) (level : Level) (seed : Nat) : ExecCase :=
  let t := f.obj
  let xs := values t level seed
  match f with
  | .get _ _ _ => f.call xs [] []
  | .set _ v _ => f.call xs (written v level seed) []
  | .getAt _ _ sel => f.call xs [] (someBases sel t.width level)
  | .setAt _ _ sel => f.call ((xs.drop 1).take 5) ((written t level seed).drop 1) (someBases sel t.width level)

/-- 反例の割り当てから、型 `t` の変数の値を読む -/
def counterValue (t : IntTy) (assign : List (String × String)) (name : String) : Option Int :=
  (counterNat assign name).map fun x => wrap t (Int.ofNat x)

/-- 反例の値で関数を呼ぶ検査 -/
def confirm (f : Fn) (assign : List (String × String)) : Option ExecCase := do
  let x ← counterValue f.obj assign "x0"
  match f with
  | .get _ _ _ => return f.call [x] [] []
  | .set _ v _ => return f.call [x] [← counterValue v assign "x1"] []
  | .getAt _ _ _ => return f.call [x] [] [← counterNat assign "x1"]
  | .setAt t _ _ => return f.call [x] [← counterValue t assign "x2"] [← counterNat assign "x1"]

end Fn

/-- 読んだ値を受け取る型 -/
def results (t : IntTy) : List IntTy := dedup [t, .long, .ulong, .tiny]

/-- 書く値の型 -/
def sources (t : IntTy) : List IntTy := dedup ([t, .tiny, .ulong] ++ if t.width == 64 then [.int, .uint] else [])

/-- 基点の型（`uint` と `ulong` の4ビットの範囲だけ、全ての型にする） -/
def baseTypes (t : IntTy) (w : Nat) : List IntTy := if (t == .uint || t == .ulong) && w == 4 then types else [.uint]

/-- 変数の型が `t` の関数の全て -/
def functionsOf (t : IntTy) : List Fn :=
  let sels := (widths t).flatMap fun w => [Sel.up w, Sel.down w]
  ((ranges t).flatMap fun sel => (results t).map fun r => .get t r sel) ++
  ((ranges t).flatMap fun sel => (sources t).map fun v => .set t v sel) ++
  (sels.flatMap fun sel => (baseTypes t sel.width).flatMap fun b => [.getAt t b sel, .setAt t b sel])

/-- 証明の対象の全て -/
def proofs : List ProofCase := (types.flatMap functionsOf).map fun f => { f.proof with confirm := f.confirm }

/-- 変数の型ごとのまとまり -/
def functionBatches (level : Level) (seed : Nat) : List Batch :=
  types.map fun t => { name := t.name, cases := (functionsOf t).map (·.exec level seed) }

#guard (Fn.get .int .long (.range 7 4)).decl == "long get_int_7_4_long(int x) { return x[7:4]; }"
#guard (Fn.set .utiny .tiny (.range 3 0)).decl == "utiny set_utiny_3_0_tiny(utiny x, tiny v) { utiny r = x; r[3:0] = v; return r; }"
#guard (Fn.getAt .uint .isize (.down 4)).decl == "uint get_uint_down4_isize(uint x, isize b) { return x[b -: 4]; }"
#guard (Fn.setAt .uint .uint (.up 4)).decl == "uint set_uint_up4_uint(uint x, uint b, uint v) { uint r = x; r[b +: 4] = v; return r; }"
#guard (dedup (proofs.map (·.name))).length == proofs.length
#guard ((Fn.set .tiny .int (.range 7 4)).confirm [("x0", "255#8"), ("x1", "4294967293#32")]).map (·.expect.map (·.text)) == some ["-33"]
#guard ((Fn.getAt .uint .uint (.down 4)).confirm [("x0", "0xABCD#32"), ("x1", "7#32")]).map (·.expect.map (·.text)) == some ["12"]

end CmVerify.Items.Cm.Op17
