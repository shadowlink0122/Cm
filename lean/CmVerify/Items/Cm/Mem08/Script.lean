import CmVerify.Items.Cm.Mem08.Kinds

/-!
# CM-MEM-08 の検査の本体の書き方

検査の本体を操作の並び（`Act`）で書き、Cmの文と、期待する行の両方を、同じ並びから作る。
期待する行は、`Spec/Address.lean` の `run` が返す、読んだものの並びから作る。

場所の番号は、次のとおりである。

- `0`、`1`、`2`: 値の場所（`1` がアドレスを取る場所で、`0` と `2` は隣に置く場所）
- `3`、`4`、`5`: ポインタの変数（`p`、`q`、`r`）
- `6`: ポインタへのポインタの変数（`pp`）
- `7`: 名前の無いポインタ（実引数や比較の中に書いた `&x`）
-/

namespace CmVerify.Items.Cm.Mem08

open CmVerify.Gen
open CmVerify.Spec

/-- 検査の操作（`x` は値の場所、`p` と `q` はポインタの変数、`v` は値の番号） -/
inductive Act where
  /-- 場所を関数の実引数に直接書いて読む -/
  | show (x : Nat)
  /-- 場所の値を変数へ写してから出力する（直前の書き込みとの間に、関数の呼び出しが無い） -/
  | grab (x : Nat)
  /-- 式を直接書いた代入 -/
  | set (x v : Nat)
  /-- 関数の戻り値の代入 -/
  | setGen (x v : Nat)
  /-- 場所へ直接書く、別の関数の呼び出し（グローバル変数だけ） -/
  | setFn (x v : Nat)
  /-- `T* p = &x;` -/
  | point (p x : Nat)
  /-- `static` 変数を直接読み、値（`none` なら書かない）を直接書いてから、そのアドレスを返す関数の呼び出し -/
  | slot (p : Nat) (v : Option Nat)
  /-- `*p` を変数へ読んでから出力する -/
  | load (p : Nat)
  /-- `*p` を実引数に直接書いて読む -/
  | loadArg (p : Nat)
  /-- ポインタを渡した関数の中で読む -/
  | loadFn (p : Nat)
  /-- 式を直接書いた `*p = v;` -/
  | store (p v : Nat)
  /-- 関数の戻り値の `*p = v;` -/
  | storeGen (p v : Nat)
  /-- ポインタを渡した関数の中で書く -/
  | storeFn (p v : Nat)
  /-- `&x` を実引数に直接書いて、関数の中で読む -/
  | loadAt (x : Nat)
  /-- `&x` を実引数に直接書いて、関数の中で書く -/
  | storeAt (x v : Nat)
  /-- `p == q` -/
  | same (p q : Nat)
  /-- `p == &x` -/
  | sameAt (p x : Nat)
  /-- `(T*)* pp = &p;` -/
  | point2 (p : Nat)
  /-- `**pp` を読む -/
  | load2
  /-- `**pp = v;` -/
  | store2 (v : Nat)
  /-- `*pp = &x;` -/
  | aim (x : Nat)
  /-- `pp` を渡した関数の中で `*out = &x` にあたる代入をする -/
  | aimFn (x : Nat)
  deriving Repr, BEq, Inhabited

/-- ポインタの変数の名前 -/
def ptr (p : Nat) : String := pick ["", "", "", "p", "q", "r", "pp"] p

namespace Act

/-- 意味論の読み書き -/
def steps : Act → List (Address.Step Nat)
  | .show x | .grab x => [.read x]
  | .set x v | .setGen x v | .setFn x v => [.write x v]
  | .point p x => [.point p 0 x]
  | .slot p v => [.read 0, .read 1, .read 2] ++ (v.map fun n => [Address.Step.write 1 n]).getD [] ++ [.point p 0 1]
  | .load p | .loadArg p | .loadFn p => [.load p 1]
  | .store p v | .storeGen p v | .storeFn p v => [.store p 1 v]
  | .loadAt x => [.point 7 0 x, .load 7 1]
  | .storeAt x v => [.point 7 0 x, .store 7 1 v]
  | .same p q => [.same p q]
  | .sameAt p x => [.point 7 0 x, .same p 7]
  | .point2 p => [.point 6 0 p]
  | .load2 => [.load 6 2]
  | .store2 v => [.store 6 2 v]
  | .aim x | .aimFn x => [.point 6 1 x]

/-- Cmの文（`at` は値の場所の式、`n` は変数の名前を分ける番号） -/
def code (k : Kind) (at_ : Nat → String) (n : Nat) (a : Act) : List String :=
  let t := k.tag
  let shown := fun e => s!"println(show_{t}({e}));"
  let viaVar := fun e => [s!"{k.ty} v{n} = {e};", shown s!"v{n}"]
  match a with
  | .show x => [shown (at_ x)]
  | .grab x => viaVar (at_ x)
  | .set x v => [s!"{at_ x} = {k.rhs v};"]
  | .setGen x v => [s!"{at_ x} = {k.gen v};"]
  | .setFn x v => [s!"put{x}_{t}({k.gen v});"]
  | .point p x => [s!"{k.ty}* {ptr p} = &{at_ x};"]
  | .slot p v => [s!"{k.ty}* {ptr p} = slot_{t}({(v.map toString).getD "-1"});"]
  | .load p => viaVar s!"*{ptr p}"
  | .loadArg p => [shown s!"*{ptr p}"]
  | .loadFn p => [shown s!"load_{t}({ptr p})"]
  | .store p v => [s!"*{ptr p} = {k.rhs v};"]
  | .storeGen p v => [s!"*{ptr p} = {k.gen v};"]
  | .storeFn p v => [s!"store_{t}({ptr p}, {k.gen v});"]
  | .loadAt x => [shown s!"load_{t}(&{at_ x})"]
  | .storeAt x v => [s!"store_{t}(&{at_ x}, {k.gen v});"]
  | .same p q => [s!"println(\"{hole s!"{ptr p} == {ptr q}"}\");"]
  | .sameAt p x => [s!"println(\"{hole s!"{ptr p} == &{at_ x}"}\");"]
  | .point2 p => [s!"({k.ty}*)* pp = &{ptr p};"]
  | .load2 => viaVar "**pp"
  | .store2 v => [s!"**pp = {k.rhs v};"]
  | .aim x => [s!"*pp = &{at_ x};"]
  | .aimFn x => [s!"aim_{t}(pp, &{at_ x});"]

end Act

/-- 操作の並びのCmの文 -/
def codeOf (k : Kind) (at_ : Nat → String) (acts : List Act) : List String :=
  acts.zipIdx.flatMap fun (a, i) => a.code k at_ i

/-- 値の番号の並び `init`（場所 `0`、`1`、`2`）から始めて、操作の並びを行った結果 -/
def outcome (init : List Nat) (acts : List Act) : Option (Address.Memory Nat × List (Address.Seen Nat)) :=
  Address.run (init.map .value ++ List.replicate 5 (.ref 0)) (acts.flatMap Act.steps)

/-- 操作の並びを行ったときの出力（値を定めない操作を含むときは、目印の `@` にする） -/
def linesOf (k : Kind) (init : List Nat) (acts : List Act) : List String :=
  match outcome init acts with
  | some (_, seen) => seen.map fun
    | .value v => k.shown v
    | .equal b => toString b
  | none => ["@"]

/-- 完全に一致する行の並び -/
def exacts (ls : List String) : List Line := ls.map (Line.exact ·)

/-- 変数の全体のアドレスを取る検査が、借用の規則に合うかどうか（値の場所へは、アドレスを取った後で直接書かない） -/
def lawful (acts : List Act) : Bool := Address.permitted (· < 3) (acts.flatMap Act.steps)

-- 場所 `1` へのポインタ越しの書き込みは、`1` だけに届く
#guard linesOf (intKind "int" .int) [3, 4, 5] [.point 3 1, .store 3 7, .show 0, .show 1, .show 2] ==
  [3, 7, 5].map fun n => toString (intValue .int n)
#guard codeOf (intKind "int" .int) (pick ["lo", "x", "hi"]) [.point 3 1, .store 3 1, .grab 1] ==
  ["int* p = &x;", "*p = -2147483648;", "int v2 = x;", "println(show_int(v2));"]
#guard lawful [.set 1 0, .point 3 1, .store 3 1] && !lawful [.point 3 1, .set 1 0]

end CmVerify.Items.Cm.Mem08
