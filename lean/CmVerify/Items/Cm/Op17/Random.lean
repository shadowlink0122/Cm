import CmVerify.Items.Cm.Op17.Places

/-!
# CM-OP-17 の、疑似乱数で作る読み書きの並び

型の違う6つの変数に、部分ビットの読み、書き、ループでの写し、部分ビットを条件にした分岐を、疑似乱数で並べる。
期待値は、同じ並びを `CmVerify/Spec/BitSlice.lean` の定義で計算して求める。

- `random_<番号>`: 1つの操作のたびに、変わった変数を出力し、最後に全ての変数を出力する

別の検査で失敗する形（`docs/design/v0.18.0/lean-items/cm-op-17.md` の「既知の失敗」）は、作らないようにする。

- 符号付きの変数の全てのビットを読んで、広い型で受け取るか、比べる形
- `isize` と `usize` の変数の、31ビット目以上にかかる範囲への書き込み
- 部分ビットの演算と、部分ビットから部分ビットへの代入（変数を1つ間に置く）
-/

namespace CmVerify.Items.Cm.Op17.Random

open CmVerify.Gen
open CmVerify.Spec

/-- 作っているプログラムと、変数の今の値 -/
structure St where
  rng : Nat
  vars : List (IntTy × Int) := []
  code : List String := []
  out : List Line := []

abbrev G := StateM St

/-- `0` 以上 `n` 未満の数 -/
def below (n : Nat) : G Nat := do
  let s := lcgNext (← get).rng
  modify ({ · with rng := s })
  pure (s / 2 ^ 20 % n)

/-- 変数の型と値 -/
def var (i : Nat) : G (IntTy × Int) := do pure ((← get).vars.getD i (.int, 0))

/-- 変数の値を変える -/
def setVar (i : Nat) (x : Int) : G Unit := modify fun s => { s with vars := s.vars.zipIdx.map fun ((t, y), j) => (t, if i == j then x else y) }

def emit (lines : List String) : G Unit := modify fun s => { s with code := s.code ++ lines }

/-- 変数の値の行を出力する -/
def showVar (i : Nat) : G Unit := do
  let (_, x) ← var i
  emit [s!"println(\"v{i} = \{v{i}}\");"]
  modify fun s => { s with out := s.out ++ [.exact s!"v{i} = {x}"] }

/-- 幅 `n` の値の、幅と一番下の位置 -/
def range (n : Nat) : G (Nat × Nat) := do
  let w := 1 + (← below n)
  pure (w, ← below (n - w + 1))

/-- 書いてもよい範囲に直す（`isize` と `usize` では、30ビット目までにする） -/
def writable (t : IntTy) (w lo : Nat) : Nat × Nat := if IntTy.sized.contains t then (min w 31, min lo (31 - min w 31)) else (w, lo)

/-- 部分ビットの式を、3つの書き方のどれかで書く（基点の変数 `k` へ入れる文も返す） -/
def slice (x : String) (w lo : Nat) : G (List String × String) := do
  match ← below 4 with
  | 0 => pure ([s!"k = {lo};"], s!"{x}[k +: {w}]")
  | 1 => pure ([s!"k = {lo + w - 1};"], s!"{x}[k -: {w}]")
  | 2 => pure ([s!"k = {lo / 2};"], s!"{x}[k * 2 + {lo % 2} +: {w}]")
  | _ => pure ([], s!"{x}[{lo + w - 1}:{lo}]")

/-- 部分ビットを読んで、別の変数へ入れる -/
def stepGet : G Unit := do
  let (d, s) := (← below 6, ← below 6)
  let (td, _) ← var d
  let (ts, x) ← var s
  let (w, lo) ← range ts.width
  let w := if ts.signed && w == ts.width && td.width > w then w - 1 else w
  let (pre, e) ← slice s!"v{s}" w lo
  emit (pre ++ [s!"v{d} = {e};"])
  setVar d (getValue ts td (.range (lo + w - 1) lo) x 0)
  showVar d

/-- 部分ビットへ、別の変数かリテラルを書く -/
def stepSet : G Unit := do
  let (d, s) := (← below 6, ← below 6)
  let (td, x) ← var d
  let (ts, y) ← var s
  let (w, lo) ← range td.width
  let (w, lo) := writable td w lo
  let (pre, e) ← slice s!"v{d}" w lo
  let sel := Sel.range (lo + w - 1) lo
  if (← below 3) == 0 then
    let c := (← below 1000)
    emit (pre ++ [s!"{e} = {c};"])
    setVar d (setValue td .int sel x 0 c)
  else
    emit (pre ++ [s!"{e} = v{s};"])
    setVar d (setValue td ts sel x 0 y)
  showVar d

/-- ループで、部分ビットを逆の順に写す -/
def stepLoop : G Unit := do
  let d ← below 6
  let s := (d + 1 + (← below 5)) % 6
  let (td, x) ← var d
  let (ts, y) ← var s
  let w := 1 + (← below 4)
  let n := (min (if IntTy.sized.contains td then 31 else td.width) ts.width) / w
  emit [s!"for (int i = 0; i < {n}; i++) \{", s!"    uint part = v{s}[i * {w} +: {w}];", s!"    v{d}[({n} - 1 - i) * {w} +: {w}] = part;", "}"]
  let copy := fun (acc : Int) (i : Nat) =>
    setValue td .uint (.range ((n - 1 - i) * w + w - 1) ((n - 1 - i) * w)) acc 0 (getValue ts .uint (.range (i * w + w - 1) (i * w)) y 0)
  setVar d ((List.range n).foldl copy x)
  showVar d

/-- 部分ビットを条件にして、どちらかの変数へ書く -/
def stepBranch : G Unit := do
  let (a, b, c) := (← below 6, ← below 6, ← below 6)
  let (ta, x) ← var a
  let (w, lo) ← range (min ta.width 40)
  let w := if ta.signed && w == ta.width then w - 1 else w
  let limit ← below (2 ^ w)
  let yes := decide (getValue ta .ulong (.range (lo + w - 1) lo) x 0 > limit)
  let arm := fun (i v : Nat) => do
    let (t, y) ← var i
    let high := min (t.width / 2 - 1) 30
    pure (s!"    v{i}[{high}:1] = {v};", setValue t .int (.range high 1) y 0 v)
  let (then', thenValue) ← arm b 5
  let (else', elseValue) ← arm c 2
  emit [s!"if (v{a}[{lo + w - 1}:{lo}] > {limit}) \{", then', "} else {", else', "}"]
  if yes then setVar b thenValue else setVar c elseValue
  showVar b
  showVar c

def step : G Unit := do
  match ← below 8 with
  | 0 | 1 | 2 => stepGet
  | 3 | 4 | 5 => stepSet
  | 6 => stepLoop
  | _ => stepBranch

/-- 6つの変数を宣言し、12回の操作を並べて、最後に全ての変数を出力する -/
def program : G Unit := do
  for i in List.range 6 do
    let t := types.getD (← below types.length) .int
    let x := wrap t ((← below (2 ^ 40)) * 2 ^ 24 + (← below (2 ^ 24)))
    emit [s!"{t.name} v{i} = {x};"]
    modify fun s => { s with vars := s.vars ++ [(t, x)] }
  emit ["int k = 0;"]
  for _ in List.range 12 do step
  for i in List.range 6 do showVar i

def case (seed i : Nat) : ExecCase :=
  let (_, s) := program.run { rng := lcgNext (seed * 1009 + i) }
  { name := s!"random_{i}", body := s.code, expect := s.out }

/-- 疑似乱数の検査の数 -/
def count : Level → Nat
  | .quick => 40
  | .full => 400

def cases (level : Level) (seed : Nat) : List ExecCase := (List.range (count level)).map (case seed)

end CmVerify.Items.Cm.Op17.Random
