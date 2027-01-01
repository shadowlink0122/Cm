import CmVerify.Items.Cm.Call06.Places

/-!
# CM-CALL-06 の、擬似乱数で作る操作の並びの検査

インターフェース値の置き場所10個、インターフェースへのポインタの置き場所4つ、構造体の変数4つに対して、次の操作を順に行う。

- 置き場所へ、`make_meter` の結果、構造体の変数からの変換、別の置き場所の値を入れる
- 置き場所を通して `add` を呼ぶ
- 構造体の変数を、直接の呼び出しと代入で書き換える
- 置き場所を通して `read` と `label` を呼び、構造体の変数の中身とともに出力する

最後に、全ての置き場所と変数の値を出力する。
どの値がどの記憶域を共有するかは、`CmVerify/Spec/Upcast.lean` の状態から決まる。
-/

namespace CmVerify.Items.Cm.Call06

open CmVerify.Gen
open CmVerify.Spec

namespace Random

/-- 乱数の状態と、作っている検査の状態 -/
abbrev Gen := StateT Nat Build

/-- `0` 以上 `n` 未満の乱数 -/
def below (n : Nat) : Gen Nat := do
  let s := lcgNext (← get)
  set s
  pure (s / 2 ^ 16 % n)

/-- 一覧から1つ選ぶ -/
def pick [Inhabited α] (xs : List α) : Gen α := do pure (xs.getD (← below xs.length) default)

/-- `-9` から `9` までの、`0` でない整数 -/
def small : Gen Int := do
  let k ← below 18
  pure (if k < 9 then (k : Int) - 9 else (k : Int) - 8)

/-- インターフェース値の置き場所（`id` は、検査ごとに違う語） -/
def values (id : String) : List String := ["m0", "m1", "h.m", "xs[0]", "xs[1]", "xs[at_m]", "ys[0]", "ys[at_m - 1]", "b.v", s!"g_{id}"]

/-- インターフェースへのポインタの置き場所 -/
def pointers : List String := ["p0", "p1", "hp.m", "ps[at_m - 1]"]

/-- 構造体の変数 -/
def cells : List (String × Obj) := [("sm", { kind := 0, n := 3 }), ("wi", { kind := 1, n := 5 }), ("te", { kind := 2, n := 9 }), ("sm2", { kind := 0, n := -4 })]

/-- 呼び出しの書き方 -/
def callee (p : String) : Callee := if pointers.contains p then arrow p else dot p

/-- 構造体の変数のメソッドの、直接の呼び出し -/
def direct (v : String) (d : Int) : Build Unit := do
  Build.code [s!"{v}.add({d});"]
  let o ← Build.objOf v
  match Dispatch.direct meters (← get).state (← Build.cellOf v) o.table "add" d with
  | some (_, s) => modify fun x => { x with state := s }
  | none => Build.wrong s!"{v}.add を呼べない"

/-- 値を読む式の1つ -/
def seen (id : String) : Gen Item' := do
  match ← below 7 with
  | 0 => pure (.obj (← pick cells).1)
  | 1 => let p ← pick pointers; pure (.label (callee p) p)
  | 2 => let p ← pick pointers; pure (.read (callee p) p (← below 10))
  | 3 => let p ← pick (values id); pure (.label (callee p) p)
  | _ => let p ← pick (values id); pure (.read (callee p) p (← below 10))

/-- 操作1つ -/
def op (id : String) : Gen Unit := do
  match ← below 10 with
  | 0 =>
    let p ← pick (values id)
    let s : Source := .made { kind := ← below 3, n := ← small }
    Build.code [s!"{p} = {s.expr};"]
    Build.replace p s
  | 1 =>
    let p ← pick (values id)
    let s : Source := .cell (← pick cells).1
    Build.code [s!"{p} = {s.expr};"]
    Build.replace p s
  | 2 | 3 =>
    let p ← pick (values id)
    let q ← pick ((values id).filter (· != p))
    Build.code [s!"{p} = {q};"]
    Build.replace p (.value q)
  | 4 =>
    let p ← pick pointers
    let s : Source := .addr (← pick cells).1
    Build.code [s!"{p} = {s.expr};"]
    Build.replace p s
  | 5 =>
    let p ← pick pointers
    let q ← pick (pointers.filter (· != p))
    Build.code [s!"{p} = {q};"]
    Build.replace p (.value q)
  | 6 => direct (← pick cells).1 (← small)
  | 7 => Build.write (← pick cells).1 (← small)
  | _ =>
    let p ← pick (values id ++ pointers)
    Build.add (callee p) p (← small)
  Build.show' [← seen id, ← seen id, ← seen id]

/-- 検査1つ（`n` は、操作の数） -/
def case (seed n : Nat) : ExecCase :=
  let id := s!"random_{seed}"
  let made := fun (kind : Nat) (k : Int) => Source.made { kind, n := k }
  let build : Gen Unit := do
    for (v, o) in cells do Build.declare v o
    -- 置き場所と、最初の値
    let firsts := [made 0 11, made 1 12, made 2 13, made 1 14, made 0 15, made 2 16, made 0 17, made 1 18, made 2 19, made 0 20]
    let e := fun i => (firsts.getD i (made 0 0)).expr
    Build.code [s!"Meter m0 = {e 0};", s!"Meter m1 = {e 1};", s!"HostV h = {byValue.hostLit (e 2) 71 72};", s!"Meter[3] xs = [{e 3}, {e 4}, {e 5}];", "int at_m = 2;", "Meter[] ys;", s!"ys.push({e 6});", s!"ys.push({e 7});",
      s!"Meter first_b = {e 8};", "Box<Meter> b = Box<Meter>{before: 73, v: first_b, after: 74};", s!"g_{id} = {e 9};"]
    for (p, s) in (values id).zip firsts do Build.attach p s
    Build.code ["Meter* p0 = &sm;", "Meter* p1 = &wi;", s!"HostP hp = {byPointer.hostLit "&te" 75 76};", "MeterRef[2] ps = [&sm, &sm2];"]
    for (p, v) in pointers.zip ["sm", "wi", "te", "sm2"] do Build.attach p (.addr v)
    for _ in List.range n do op id
    -- 全ての置き場所と変数の値
    for p in values id ++ pointers do Build.show' [.read (callee p) p 1, .label (callee p) p]
    Build.show' (cells.map fun (v, _) => .obj v)
    Build.code [say "{h.before} {h.after} {b.before} {b.after} {hp.before} {hp.after}"]
    Build.expect ["71 72 73 74 75 76"]
  (build.run' seed).case id [byValue.host, "typedef MeterRef = Meter*;", byPointer.host, "struct Box<T> { long before; T v; long after; }", s!"Small first_{id} = Small\{n: 1};", s!"Meter g_{id} = first_{id};"]

end Random

/-- 擬似乱数の検査 -/
def randomCases (level : Level) (seed : Nat) : List ExecCase :=
  let (count, length) := if level == .full then (60, 40) else (12, 20)
  (randoms (seed + 6006) count).map fun s => Random.case (s % 100000000) length

end CmVerify.Items.Cm.Call06
