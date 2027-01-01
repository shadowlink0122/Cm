import CmVerify.Item
import CmVerify.Spec.Conditional

/-!
# CM-COND-01 の `#ifdef` の入れ子

ブロックの入れ子を総当たりで作り、残るはずの行だけが実行されることを確かめる。
ブロックの前、中、後ろの全ての位置に、番号を出力する文を1つずつ置く。

検査の名前は `tree_` の後ろに、ソースの上から順に、次の字を並べたものである。

- `d1`、`d0`: 定義されているシンボルと、定義されていないシンボルの `#ifdef`
- `u1`、`u0`: 定義されているシンボルと、定義されていないシンボルの `#ifndef`
- `e`: `#else`
- `z`: `#end`
-/

namespace CmVerify.Items.Cm.Cond01

open CmVerify.Spec.Conditional

/-- 条件を決めていない入れ子 -/
inductive Shape where
  | nil
  | block (thn rest : Shape)
  | blockElse (thn els rest : Shape)
  deriving Inhabited

/-- ちょうど `n` 個のブロックを持つ入れ子の全て（1つ目の引数は、再帰の深さの上限） -/
def shapesWithin : Nat → Nat → List Shape
  | _, 0 => [.nil]
  | 0, _ => []
  | f + 1, n + 1 =>
    (List.range (n + 1)).flatMap fun i => (shapesWithin f i).flatMap fun t =>
      ((shapesWithin f (n - i)).map fun r => .block t r) ++
      (List.range (n - i + 1)).flatMap fun j => (shapesWithin f j).flatMap fun e => (shapesWithin f (n - i - j)).map fun r => .blockElse t e r

def shapes (n : Nat) : List Shape := shapesWithin n n

#guard [1, 2, 3].map (fun n => (shapes n).length) == [2, 10, 66]

/-- 条件を先頭から1つずつ使い、全ての位置に `k` 番からの行を置く（使い残した条件と、次の番号も返す） -/
def Shape.fill : Shape → List Cond → Nat → Doc × List Cond × Nat
  | .nil, cs, k => (.text k .nil, cs, k + 1)
  | .block t r, cs, k =>
    let (t', cs1, k1) := t.fill cs.tail (k + 1)
    let (r', cs2, k2) := r.fill cs1 k1
    (.text k (.block (cs.headD default) t' r'), cs2, k2)
  | .blockElse t e r, cs, k =>
    let (t', cs1, k1) := t.fill cs.tail (k + 1)
    let (e', cs2, k2) := e.fill cs1 k1
    let (r', cs3, k3) := r.fill cs2 k2
    (.text k (.blockElse (cs.headD default) t' e' r'), cs3, k3)

/-- `x` を4進で読んだ、`n` 個の条件 -/
def condsOf (n x : Nat) : List Cond :=
  (List.range n).map fun i => let d := x / 4 ^ i % 4; { neg := d / 2 == 1, defined := d % 2 == 1 }

/-- シンボルの名前（`CMV_ON` は `-D` で定義する。`cmv_on` は、大文字と小文字だけが違う名前である） -/
def symbol (defined : Bool) (k : Nat) : String :=
  if defined then (if k % 2 == 0 then "__CM__" else "CMV_ON") else (if k % 2 == 0 then "CMV_OFF" else "cmv_on")

def srcText (s : Src) (k : Nat) : String :=
  match s with
  | .text n => s!"println(\"{n}\");"
  | .start c => s!"#{if c.neg then "ifndef" else "ifdef"} {symbol c.defined k}"
  | .other => "#else"
  | .stop => "#end"

def srcCode : Src → String
  | .text _ => ""
  | .start c => s!"{if c.neg then "u" else "d"}{if c.defined then 1 else 0}"
  | .other => "e"
  | .stop => "z"

def treeCase (d : Doc) : ExecCase :=
  { name := "tree_" ++ String.join (d.lines.map srcCode), body := d.lines.zipIdx.map fun (s, k) => srcText s k
    expect := ((d.kept true).filterMap id).map fun n => .exact (toString n) "外側の条件が全て成り立つ行だけが残る" }

/-- ブロックが2個までの全ての組と、3個の入れ子（`.quick` では、入れ子1つあたり4組の条件だけを使う） -/
def treeCases (level : Gen.Level) : List ExecCase :=
  let docs := fun (n : Nat) (pick : Nat → List Nat) => (shapes n).zipIdx.flatMap fun (s, i) => (pick i).map fun x => (s.fill (condsOf n x) 1).1
  (docs 1 (fun _ => List.range 4) ++ docs 2 (fun _ => List.range 16) ++
    docs 3 (fun i => match level with | .quick => (List.range 4).map fun q => (7 * i + 16 * q) % 64 | .full => List.range 64)).map treeCase

#guard (treeCases .quick).length == 8 + 160 + 264

end CmVerify.Items.Cm.Cond01
