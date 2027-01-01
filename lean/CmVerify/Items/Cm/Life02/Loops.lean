import CmVerify.Gen.Zero.Body
import CmVerify.Spec.Iteration.Test

/-!
# CM-LIFE-02 のうち、型とループの書き方の組

ループの本体の中で変数を宣言し、読んでから、違う値を書く。
次の反復でも、また最初の値から始まることを確かめる。

- 型と、値を1行の文字列にする関数（`text_<型>`）は、`CmVerify/Gen/Zero.lean` にある
- 期待する値は、`CmVerify/Spec/Iteration.lean` の `loop` から求める
-/

namespace CmVerify.Items.Cm.Life02

open CmVerify.Gen
open CmVerify.Gen.Zero
open CmVerify.Spec.Zero (Value)
open CmVerify.Spec.Iteration (Step loop)

/-- ループの書き方の1つ -/
structure Loop where
  name : String
  /-- 反復の番号の並び -/
  order : List Nat
  /-- 本体を囲む（本体の中では、`i` が反復の番号である） -/
  around : List String → List String
  deriving Inhabited

/-- `for` の本体を囲む -/
def forLoop (head : String) (body : List String) : List String := [s!"for ({head}) \{"] ++ inner body ++ ["}"]

def loops : List Loop := [
  { name := "for", order := [0, 1, 2], around := forLoop "int i = 0; i < 3; i++" },
  { name := "while", order := [0, 1, 2], around := fun b => ["int i = 0;", "while (i < 3) {"] ++ inner (b ++ ["i++;"]) ++ ["}"] },
  -- `for-in`（固定長配列の値の並びの順）
  { name := "each", order := [2, 0, 1], around := fun b => ["int[3] order = [2, 0, 1];"] ++ forLoop "int i in order" b },
  -- `while (true)` と `break`
  { name := "forever", order := [0, 1, 2]
    around := fun b => ["int i = 0;", "while (true) {"] ++ inner (b ++ ["i++;", "if (i == 3) {", "    break;", "}"]) ++ ["}"] },
  -- 2段のループの、内側の本体
  { name := "nested", order := [0, 1, 2, 3], around := fun b => forLoop "int o = 0; o < 2; o++" (forLoop "int k = 0; k < 2; k++" (["int i = o * 2 + k;"] ++ b)) },
  -- 偶数の反復では、本体の途中で `continue` する
  { name := "skip", order := [0, 1, 2, 3]
    around := fun b => ["int odd = 0;"] ++ forLoop "int i = 0; i < 4; i++" (b ++ ["if (i % 2 == 0) {", "    continue;", "}", "odd = odd + i;"]) ++ ["r = r + \"{odd} \";"] },
  -- 本体の中のブロック
  { name := "block", order := [0, 1, 2], around := fun b => forLoop "int i = 0; i < 3; i++" (["{"] ++ inner b ++ ["}"]) },
  -- ある反復でだけ通る枝
  { name := "branch", order := [0, 2], around := fun b => forLoop "int i = 0; i < 4; i++" (["if (i % 2 == 0) {"] ++ inner b ++ ["}"]) },
  -- 数を減らすループと、`case` の枝
  { name := "arm", order := [3, 2, 1]
    around := fun b => forLoop "int i = 3; i > 0; i--" (["switch (i) {", "    case(1 | 3) {"] ++ inner (inner b) ++ ["    }", "    else {"] ++ inner (inner b) ++ ["    }", "}"]) } ]

/-- ループが、本体の後に足す文字列 -/
def Loop.rest (l : Loop) : String := if l.name == "skip" then "4 " else ""

/-- `for` のループ -/
def plainLoop : Loop := loops.headD default

/-- 読んだ値の並びの表記（変数の場所に、違う値が残っていても結果は変わらない） -/
def shown (l : Loop) (body : List (Step Value)) : String := String.join ((loop body l.order (.text "leftover")).map fun v => render v ++ " ") ++ l.rest

/-- ループを置いた関数を、2回呼び出す検査 -/
def looped (name : String) (decls body : List String) (expect : String) (what : String := "反復ごとに読んだ値") : ExecCase := twice name decls body expect what

/-- 初期化子の無い宣言 -/
def bareCase (l : Loop) (k : Kind) : ExecCase :=
  looped s!"bare_{l.name}_{k.tag}" k.helpers (l.around ([s!"{k.type} v;", note k] ++ k.put ++ [note k]))
    (shown l [.declare fun _ => blank k, .read, .write fun _ v => putAfter k v, .read])

/-- 初期化子のある宣言（値を書くときは、ゼロ値の変数を代入する。スライスは、要素を後ろへ足す） -/
def givenCase (l : Loop) (k : Kind) : ExecCase :=
  let slice := k.family == .slice
  looped s!"given_{l.name}_{k.tag}" k.helpers ((if slice then [] else [s!"{k.type} blank;"]) ++
      l.around ([s!"{k.type} v = {k.source};", note k] ++ (if slice then k.put else ["v = blank;"]) ++ [note k]))
    (shown l [.declare fun _ => k.value, .read, .write fun _ v => if slice then putAfter k v else blank k, .read])

/-- 真ん中の反復でだけ、値を書いてから読む -/
def maybeCase (k : Kind) : ExecCase :=
  looped s!"maybe_{k.tag}" k.helpers (plainLoop.around ([s!"{k.type} v;", "if (i == 1) {"] ++ inner k.put ++ ["}", note k]))
    (shown plainLoop [.declare fun _ => blank k, .write fun i v => if i == 1 then putAfter k v else v, .read])

/-- 真ん中の反復でだけ値を書く検査の型（構造体や固定長配列は、代表の型だけにする） -/
def maybeKinds : List Kind := kinds.filter (·.family != .aggregate) ++ mainKinds.filter (·.family == .aggregate)

/-- 全ての型を `for` で、代表の型を全てのループで確かめる -/
def loopCases (make : Loop → Kind → ExecCase) : List ExecCase := kinds.map (make plainLoop) ++ (loops.drop 1).flatMap fun l => mainKinds.map (make l)

end CmVerify.Items.Cm.Life02
