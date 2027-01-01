import CmVerify.Gen.Basic
import CmVerify.Item
import CmVerify.Spec.Switch

/-!
# CM-FLOW-03 の `case` の並び

`case` の並びを、整数の値で書いた表にする。
表は、判別する値の型に当てはめて、Cmのソースと、期待値と、証明の定理の右辺を作るのに使う。

型ごとに、次の種類の表を並べる。

- 1つの値、`|` で並べた値、範囲、範囲と値を混ぜたもの
- 隣り合う範囲、離れた値、大きさの順に並んでいない値
- 型の最大値の付近（符号なしの型では、最上位のビットが立った値）
- `else` の無いもの

`char` の値は、リテラルで書ける文字を使う。
-/

namespace CmVerify.Items.Cm.Flow03

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Switch

/-- `case` の並び -/
structure Table where
  /-- 検査の名前に使う -/
  name : String
  cases : List (List Pat)
  /-- `else` があるかどうか -/
  other : Bool := true
  deriving Inhabited

/-- `case` の並びから、判別する値 `x` で選ばれる番号を求める -/
def Table.pick (t : Table) (x : Int) : Option Nat := select (Pat.hits x) t.cases

/-- `char` の値のリテラル -/
def charText (v : Int) : String :=
  let n := v.toNat
  let digit := fun (d : Nat) => String.singleton ("0123456789abcdef".toList[d]!)
  if 0x20 < n && n < 0x7f && n != 0x27 && n != 0x5c then s!"'{Char.ofNat n}'"
  else s!"'\\x{digit (n / 16)}{digit (n % 16)}'"

#guard charText 0x61 == "'a'"
#guard charText 0 == "'\\x00'"
#guard charText 0x5c == "'\\x5c'"
#guard charText 0xff == "'\\xff'"

/-- `case` に書く値のリテラル -/
def valueText (t : IntTy) (v : Int) : String := if t == .char then charText v else toString v

/-- `case` に書くパターンの表記（`text` は、値の書き方） -/
def patText (text : Int → String) : Pat → String
  | .one v => text v
  | .range lo hi => s!"{text lo}...{text hi}"

/-- `case(...)` の見出し -/
def caseHead (text : Int → String) (ps : List Pat) : String :=
  s!"case({" | ".intercalate (ps.map (patText text))})"

#guard caseHead toString [.range 1 5, .one 10] == "case(1...5 | 10)"

/--
`switch` 文の行。

- `body k` は、`k` 番目の `case` の中身である
- `rest` は、`else` の中身である
-/
def switchLines (value : String) (text : Int → String) (t : Table) (body : Nat → List String) (rest : List String) :
    List String :=
  let block := fun (head : String) (ls : List String) => [s!"    {head} \{"] ++ ls.map ("        " ++ ·) ++ ["    }"]
  [s!"switch ({value}) \{"] ++
    (t.cases.zipIdx.flatMap fun (ps, k) => block (caseHead text ps) (body k)) ++
    (if t.other then block "else" rest else []) ++ ["}"]

/-- 整数の型に当てはめる表 -/
def intTables (t : IntTy) : List Table :=
  let m := t.maxVal
  [ { name := "one", cases := [[.one 7]] },
    { name := "bare", cases := [[.one 7], [.one 9]], other := false },
    { name := "or", cases := [[.one 1, .one 3, .one 5], [.one 2, .one 4]] },
    { name := "range", cases := [[.range 10 20]] },
    { name := "width", cases := [[.range 5 5], [.range 7 8]], other := false },
    { name := "mixed", cases := [[.range 1 5, .one 10, .range 20 30]] },
    { name := "touch", cases := [[.range 0 9], [.range 10 19], [.one 20], [.range 21 30]] },
    { name := "apart", cases := [[.one 1], [.one 20], [.one 90], [.one 127]] },
    { name := "order", cases := [[.one 90], [.one 3], [.range 40 45], [.one 20]] },
    { name := "top", cases := [[.one m], [.range (m - 12) (m - 4)], [.one (m - 2)]] } ] ++
  -- 型の値の半分より上（符号なしの型では、最上位のビットが立つ値の始まり）
  (if t.signed then []
   else [
    { name := "half", cases := [[.range (m / 2 - 3) (m / 2 + 4)], [.one (m / 2 + 9)]] },
    { name := "upper", cases := [[.range (m / 2 + 1) (m / 2 + 6)], [.one (m / 2 + 9)]] }])

/-- `char` に当てはめる表 -/
def charTables : List Table := [
  { name := "one", cases := [[.one 0x61]] },
  { name := "bare", cases := [[.one 0x61], [.one 0x7a]], other := false },
  { name := "or", cases := [[.one 0x61, .one 0x65, .one 0x69], [.one 0x20, .one 0x09, .one 0x0a]] },
  { name := "range", cases := [[.range 0x30 0x39]] },
  { name := "mixed", cases := [[.range 0x61 0x7a, .one 0x5f, .range 0x41 0x5a], [.range 0x30 0x39]] },
  { name := "touch", cases := [[.range 0x20 0x2f], [.range 0x30 0x39], [.one 0x3a], [.range 0x3b 0x40]] },
  { name := "apart", cases := [[.one 0x00], [.one 0x22], [.one 0x5c], [.one 0x7f]] },
  { name := "order", cases := [[.one 0x7a], [.one 0x41], [.range 0x30 0x35], [.one 0x20]] },
  { name := "top", cases := [[.one 0xff], [.range 0x80 0x8f], [.one 0xc8]] } ]

/-- 型に当てはめる表 -/
def tables (t : IntTy) : List Table := if t == .char then charTables else intTables t

-- 全ての表の値は、型に収まる
#guard IntTy.all.all fun t => (tables t).all fun tb => tb.cases.all (·.all (·.fits t))

/-- 名前で表を選ぶ -/
def tableOf (t : IntTy) (name : String) : Table := ((tables t).find? (·.name == name)).getD default

/-- パターンの値のうち、いちばん小さいもの -/
def lowest : Pat → Int
  | .one v => v
  | .range lo _ => lo

/-- パターンの境目の値 -/
def edges : Pat → List Int
  | .one v => [v - 1, v, v + 1]
  | .range lo hi => [lo - 1, lo, lo + 1, (lo + hi) / 2, hi - 1, hi, hi + 1]

/--
判別する値の候補。

- 全てのパターンの境目の値
- 型の最小値と最大値、`0`、符号付きの型では `-1`
- 広い型では、パターンの値と、下位の8、16、32ビットだけが同じ値（切り詰めて比べると、当たってしまう）
-/
def probes (t : IntTy) (tb : Table) : List Int :=
  let ps := tb.cases.flatten
  let near := ps.flatMap edges
  let far := [8, 16, 32].flatMap fun (k : Nat) => (ps.take 1).map fun p => lowest p + (2 ^ k : Int)
  (dedup (near ++ [t.minVal, t.maxVal, 0, -1] ++ far)).filter fun v => decide (t.minVal ≤ v) && decide (v ≤ t.maxVal)

/-- 判別する値として渡す式 -/
def argText (t : IntTy) (v : Int) : String := if t == .char then s!"({v} as char)" else toString v

end CmVerify.Items.Cm.Flow03
