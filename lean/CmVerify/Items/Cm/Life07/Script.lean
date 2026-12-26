import CmVerify.Items.Cm.Life07.Kinds
import CmVerify.Spec.Reassign.Test

/-!
# CM-LIFE-07 の検査の本体の書き方

検査の本体を操作の並び（`Act`）で書き、Cmの文と、期待する行の両方を、同じ並びから作る。
期待する行は、`Spec/Reassign.lean` の `assign` と `change` を順に行った状態から作る。

- 変数は番号で指し、番号とCmの式（`xs`、`h.items` など）の対応は、検査ごとに決める
- 出力は、`line_…` に期待する長さを渡して作る（長さが違うときは、長さだけを出力して、要素を読まない）
-/

namespace CmVerify.Items.Cm.Life07

open CmVerify.Gen
open CmVerify.Spec

/-- 再代入の右辺の書き方 -/
inductive Src where
  /-- 配列リテラル -/
  | lit (vs : List Nat)
  /-- 番号が `a` から続く `n` 個の値を並べたスライスを、新しく作って返す関数 -/
  | call (a n : Nat)
  /-- 別の変数の名前 -/
  | var (y : Nat)
  /-- 変数の部分スライス -/
  | part (y : Nat) (a : Int) (b : Option Nat)
  /-- 次の番号の値にする `map` -/
  | map (y : Nat)
  /-- 番号を3で割った余りが1でない値を残す `filter` -/
  | filter (y : Nat)
  /-- 書いたとおりの式（値は `rhs` で与える） -/
  | text (code : String) (rhs : Reassign.Rhs Nat)
  deriving Inhabited

namespace Src

/-- 意味論の右辺 -/
def rhs : Src → Reassign.Rhs Nat
  | .lit vs => .fresh vs
  | .call a n => .fresh ((List.range n).map (a + ·))
  | .var y => .var y
  | .part y a b => .part y a b
  | .map y => .made (·.map (· + 1)) y
  | .filter y => .made (·.filter (· % 3 != 1)) y
  | .text _ r => r

/-- Cmの式 -/
def code (k : Kind) (names : List String) : Src → String
  | .lit vs => k.arr vs
  | .call a n => s!"make_{k.tag}({a}, {n})"
  | .var y => names.getD y "?"
  | .part y a b => s!"{names.getD y "?"}[{if a == 0 then "" else toString a}:{(b.map toString).getD ""}]"
  | .map y => s!"{names.getD y "?"}.map(next_{k.tag})"
  | .filter y => s!"{names.getD y "?"}.filter(keep_{k.tag})"
  | .text c _ => c

end Src

/-- 検査の操作 -/
inductive Act where
  /-- 再代入 -/
  | set (x : Nat) (r : Src)
  | push (x v : Nat)
  /-- 末尾の要素を取り除く -/
  | pop (x : Nat)
  | clear (x : Nat)
  | remove (x i : Nat)
  | write (x i v : Nat)
  /-- 長さと全ての要素を1行に出力する -/
  | show (x : Nat)
  /-- 書いたとおりの文と、その文が出力する行 -/
  | raw (code lines : List String)
  deriving Inhabited

/-- 実行の途中の状態（変数の中身、Cmの文、期待する行） -/
structure Run where
  state : Reassign.State Nat
  code : List String := []
  lines : List String := []
  /-- 値を定めない操作を行ったか -/
  bad : Bool := false
  deriving Inhabited

/-- 操作の後の状態と、Cmの文を足す（値を定めない操作のときは、目印を付ける） -/
def Run.next (r : Run) (s : Option (Reassign.State Nat)) (c : String) : Run :=
  match s with
  | some t => { r with state := t, code := r.code ++ [c] }
  | none => { r with bad := true }

/-- 操作を1つ行う -/
def Run.step (k : Kind) (names : List String) (r : Run) : Act → Run
  | .set x s => r.next (Reassign.assign r.state x s.rhs) s!"{names.getD x "?"} = {s.code k names};"
  | .push x v => r.next (Reassign.change r.state x (.push v)) s!"{names.getD x "?"}.push({k.lit v});"
  | .pop x =>
    let n := names.getD x "?"
    r.next (Reassign.change r.state x .pop) (if k.pop then s!"{n}.pop();" else s!"{n}.remove({n}.len() - 1);")
  | .clear x => r.next (Reassign.change r.state x .clear) s!"{names.getD x "?"}.clear();"
  | .remove x i => r.next (Reassign.change r.state x (.remove i)) s!"{names.getD x "?"}.remove({i});"
  | .write x i v => r.next (Reassign.change r.state x (.write i v)) s!"{names.getD x "?"}[{i}] = {k.lit v};"
  | .show x =>
    match Reassign.value r.state x with
    | some vs => { r with code := r.code ++ [s!"println(line_{k.tag}({names.getD x "?"}, {vs.length}));"], lines := r.lines ++ [k.line vs] }
    | none => { r with bad := true }
  | .raw c ls => { r with code := r.code ++ c, lines := r.lines ++ ls }

/-- 操作の並びを行う（`vars` は、変数のCmの式と、始めの中身） -/
def play (k : Kind) (vars : List (String × List Nat)) (acts : List Act) : Run :=
  acts.foldl (Run.step k (vars.map (·.1))) { state := Reassign.start (vars.map (·.2)) }

/-- 完全に一致する行の並び（値を定めない操作を含むときは、目印の `@` にする） -/
def Run.expect (r : Run) : List Line := if r.bad then [Line.exact "@"] else r.lines.map (Line.exact ·)

/-- 値の並びから、ローカル変数を宣言する文（配列リテラルで初期化する） -/
def declare (k : Kind) (name : String) (vs : List Nat) : String := s!"{k.ty}[] {name} = {k.arr vs};"

/-- 操作の並びを、ローカル変数で行う検査（変数は、配列リテラルで初期化する） -/
def localCase (name : String) (k : Kind) (vars : List (String × List Nat)) (acts : List Act) (extra : List String := []) : ExecCase :=
  let r := play k vars acts
  { name := s!"{name}_{k.tag}", decls := k.decls ++ extra, body := vars.map (fun (n, vs) => declare k n vs) ++ r.code, expect := r.expect }

/-- 番号が `a` から続く `n` 個 -/
def seq (a n : Nat) : List Nat := (List.range n).map (a + ·)

#guard (play int [("xs", [0]), ("ys", [4, 5])] [.set 0 (.var 1), .show 0, .show 1]).lines == ["len=2 0 1", "len=2 0 1"]
#guard (play int [("xs", [0]), ("ys", [4])] [.set 0 (.var 1), .push 0 5, .show 0]).code ==
  ["xs = ys;", "xs.push(1);", "println(line_int(xs, 2));"]
-- 共有しているかもしれない変数の中身は、片方を変えた後では期待値を作らない
#guard (play int [("xs", [0]), ("ys", [4])] [.set 0 (.var 1), .push 0 5, .show 1]).bad
#guard (Src.part 1 (-2) none).code int ["xs", "ys"] == "ys[-2:]" && (Src.part 0 0 (some 2)).code int ["xs"] == "xs[:2]"

end CmVerify.Items.Cm.Life07
