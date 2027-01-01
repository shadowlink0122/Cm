import CmVerify.Items.Cm.Life05.Frames

/-!
# `CM-LIFE-05` の、値の一部を `move` で取り出す検査

フィールド、固定長配列の要素、`match` の束縛から取り出すと、取り出した場所にゼロ値が残る。

- 取り出した値は、移動先で1回だけ破棄される
- 残ったゼロ値も1つの値なので、元の変数と一緒に1回だけ破棄される（破棄の行の番号は `0` になる）
- 固定長配列の要素と、ポインタ越しに取り出した場所は、取り出した後に読めるので、ゼロ値になったことを直接読んで確かめる
-/

namespace CmVerify.Items.Cm.Life05

open CmVerify.Gen
open CmVerify.Spec.Drop
open CmVerify.Gen.Drop.Types
open CmVerify.Gen.Drop.Forms

/-! ## 全ての型の、全ての部分 -/

/-- デストラクタを持つ値を含み、ゼロ値が決まる型かどうか -/
def movable (t : Ty) : Bool := zeroable t && (t.fill 0 0).1.owners > 0

/-- 取り出せる部分の場所と型（入れ子は3段まで） -/
partial def partsOf (t : Ty) (depth : Nat := 3) : List (Path × Ty) :=
  if depth == 0 then [] else
    let inner := match t with
      | .record _ _ _ fields => fields.map (·.2)
      | .array n t => List.replicate n t
      | _ => []
    ((List.range inner.length).zip inner).flatMap fun (i, t) => (if movable t then [([i], t)] else []) ++ (partsOf t (depth - 1)).map fun (p, t) => (i :: p, t)

/-- 場所の名前（`_0_1` など） -/
def pathName (p : Path) : String := String.join (p.map fun i => s!"_{i}")

/-- 部分を取り出して破棄する文（固定長配列は、値渡しの引数にせず、変数で受け取る） -/
def takePart (t : Ty) (p : Place) : Stmt := if single t then sink t (.take p) else .bind "got" t (.take p)

/-- 部分の中の、最初の番号を読む文 -/
def readPart (t : Ty) (p : Place) : List Stmt := match Gen.Drop.firstPath t with
  | some path => [.tell "left" (.id { p with path := p.path ++ path })]
  | none => []

/-- 変数の一部を取り出す形（構造体の変数は、一部を取り出した後に読めないので、破棄の行だけで確かめる。固定長配列は、残った値も読む） -/
def partForms : List Form := subjects.flatMap fun (tag, t, pick) => (partsOf t).map fun (path, part) =>
  let p := at' "v" path
  solo s!"part_{tag}{pathName path}" ([.bind "v" t (call t pick 1), takePart part p] ++ (if single t then [] else readPart part p) ++ [.say "after"])

/-- ポインタ越しに構造体の一部を取り出し、残った値を、元の変数から読む検査 -/
def pointerCases : List ExecCase := (subjects.filter fun (_, t, _) => single t).flatMap fun (tag, t, pick) => (partsOf t).map fun (path, part) =>
  let p := at' "v" path
  let make := (maker t pick).name
  (solo s!"pointer_{tag}{pathName path}" ([.bind "v" t (call t pick 1), takePart part p] ++ readPart part p ++ [.say "after"])).rewrite
    [(s!"v = {make}(1);", s!"v = {make}(1);\n    {Gen.Drop.type t}* p = &v;"), ("move v.", if path.length % 2 == 0 then "move (*p)." else "move p->")]

/-! ## 分岐とブロックの中で、一部を取り出す形 -/

/-- 構文の中で部分を取り出す検査（`move` する経路と、しない経路の両方を呼び出す） -/
def partIn (name : String) (f : Frame) (u : Use) (t : Ty) (path : Path) : Form :=
  let p := at' "v" path
  solo name ([.bind "v" t (call t 0 1)] ++ u.before ++ f.wrap (u.act (.take p)) ++ (if single t then [] else [.tell "left" (.id p)]) ++ [.say "after"] ++ u.after) (f.hit ++ f.miss)

def partFrameForms : List Form :=
  (frames.map fun f => partIn s!"field_{f.name}" f (use "arg") pair [0]) ++ (frames.map fun f => partIn s!"elem_{f.name}" f (use "arg") (.array 3 res) [1]) ++
  ((uses.filter (·.name != "arg")).map fun u => partIn s!"field_if_{u.name}" (frame "if") u pair [1]) ++
  ((uses.filter (·.name != "arg")).map fun u => partIn s!"elem_if_{u.name}" (frame "if") u (.array 3 res) [0]) ++
  [partIn "deep_if" (frame "if") (use "arg") nest [1, 0], partIn "deep_match" (frame "match") (use "assign") rack [0, 1], partIn "deep_nested" (frame "nested") (use "payload") (.array 2 pair) [1, 1],
    -- 部分で、別の変数を初期化する
    partIn "field_if_bind" (frame "if") rebind pair [0], partIn "elem_switch_bind" (frame "switch") rebind (.array 3 res) [2],
    -- 部分を返す
    { name := "field_return", calls := [[1], [0]]
      fns := [{ name := "field_return", params := [("n", none)], body := [.bind "got" res (.call "give_field" [.num (.var "n")]), .tell "got" (.id (at' "got"))] },
        { name := "give_field", params := [("n", none)], kind := .own res, body := [.bind "v" owner (call owner 0 1), .branch (is 1) [.retOwn (.take (at' "v" [0]))] none, .say "after", .retOwn (mk 50)] }] }]

/-! ## 取り出した場所へ、もう一度入れる形 -/

def refillForms : List Form :=
  let xs : Stmt := .bind "xs" (.array 3 res) (call (.array 3 res) 0 1)
  let x := fun (i : Nat) => at' "xs" [i]
  let show' : List Stmt := (List.range 3).map fun i => .tell s!"x{i}=" (.id (x i))
  [ -- 要素の入れ替えと、回転（代入のたびに、ゼロ値が破棄される）
    solo "refill_swap" ([xs, .bind "t" res (.take (x 0)), .set (x 0) (.take (x 2)), .set (x 2) (moved "t"), .say "swapped"] ++ show'),
    solo "refill_rotate" ([xs, .bind "t" res (.take (x 0)), .set (x 0) (.take (x 1)), .set (x 1) (.take (x 2)), .set (x 2) (moved "t"), .say "rotated"] ++ show'),
    -- 取り出した値を加工して、同じ場所へ戻す
    solo "refill_same" ([xs, .set (x 1) (pass res (.take (x 1))), .say "back"] ++ show'),
    solo "refill_itself" ([xs, .set (x 1) (.take (x 1)), .say "back"] ++ show'),
    solo "refill_field" [.bind "o" owner (call owner 0 1), .set (at' "o" [0]) (pass res (.take (at' "o" [0]))), .say "after"],
    -- 空いた場所へ、新しい値を入れる
    solo "refill_new" ([xs, sink res (.take (x 1)), .set (x 1) (mk 9), .say "filled"] ++ show'),
    solo "refill_twice" ([xs, sink res (.take (x 1)), sink res (.take (x 1)), .say "empty"] ++ show'),
    -- 要素を順に取り出して、別の配列へ移す
    solo "refill_across" ([xs, .bind "ys" (.array 3 res) (call (.array 3 res) 0 11), .set (at' "ys" [2]) (.take (x 0)), .set (at' "ys" [1]) (.take (x 1)), .set (at' "ys" [0]) (.take (x 2)), .say "moved"] ++ show')]

/-- 添字を変数で書いた検査 -/
def indexCases : List ExecCase := [
  (solo "index_var" [.bind "xs" (.array 3 res) (call (.array 3 res) 0 1), sink res (.take (at' "xs" [2])), .tell "left" (.id (at' "xs" [2])), .say "after"] [2]).rewrite [("move xs[2]", "move xs[n]"), ("{xs[2]", "{xs[n]")],
  (solo "index_grid" [.bind "g" (.array 3 (.array 2 res)) (call (.array 3 (.array 2 res)) 0 1), sink res (.take (at' "g" [2, 1])), .tell "left" (.id (at' "g" [2, 1])), .say "after"] [2]).rewrite [("move g[2][1]", "move g[n][n - 1]"), ("{g[2][1]", "{g[n][n - 1]")],
  (solo "index_field" [.bind "v" rack (call rack 0 1), sink owner (.take (at' "v" [1, 1])), .say "after"] [1]).rewrite [("move v.os[1]", "move v.os[n]")],
  raw "index_loop" [Gen.Drop.function library (sinker res)] ["Res[3] xs = [make_Res(1), make_Res(2), make_Res(3)];", "for (int i = 0; i < 3; i++) {", "    sink_Res(move xs[i]);", "    println(\"left{xs[i].id}\");", "}", "println(\"after\");"]
    ["sink", "D1", "left0", "sink", "D2", "left0", "sink", "D3", "left0", "after", "D0", "D0", "D0"],
  raw "index_loop_if" [Gen.Drop.function library (sinker res)] ["Res[3] xs = [make_Res(1), make_Res(2), make_Res(3)];", "for (int i = 0; i < 3; i++) {", "    if (i != 1) {", "        sink_Res(move xs[i]);", "    }", "}", "println(\"after\");"]
    ["sink", "D1", "sink", "D3", "after", "D0", "D2", "D0"]]

/-! ## メソッドの中で、`self` のフィールドを取り出す形 -/

def selfDecls : List String := Gen.Drop.typeDecls owner ++ [Gen.Drop.function library (sinker res), "impl Owner {\n    void release() { sink_Res(move self.r); }\n    void release_if(int n) {\n        if (n == 1) {\n            sink_Res(move self.r);\n        }\n        println(\"left\");\n    }\n    Res give() { return move self.r; }\n}"]

def selfCases : List ExecCase := [
  raw "self_field" selfDecls ["Owner o = Owner{id: 1, r: Res{id: 2}};", "o.release();", "println(\"r{o.r.id}\");", "println(\"after\");"] ["sink", "D2", "r0", "after", "O1", "D0"],
  raw "self_field_twice" selfDecls ["Owner o = Owner{id: 1, r: Res{id: 2}};", "o.release();", "o.release();", "println(\"after\");"] ["sink", "D2", "sink", "D0", "after", "O1", "D0"],
  raw "self_field_if" selfDecls ["Owner o = Owner{id: 1, r: Res{id: 2}};", "o.release_if(0);", "println(\"r{o.r.id}\");", "o.release_if(1);", "println(\"r{o.r.id}\");", "println(\"after\");"]
    ["left", "r2", "sink", "D2", "left", "r0", "after", "O1", "D0"],
  raw "self_field_return" selfDecls ["Owner o = Owner{id: 1, r: Res{id: 2}};", "Res got = o.give();", "println(\"got{got.id} r{o.r.id}\");", "println(\"after\");"] ["got2 r0", "after", "D2", "O1", "D0"],
  raw "self_field_pointer" selfDecls ["Owner o = Owner{id: 1, r: Res{id: 2}};", "Owner* p = &o;", "Res got = p->give();", "println(\"got{got.id} r{o.r.id}\");", "println(\"after\");"] ["got2 r0", "after", "D2", "O1", "D0"]]

/-! ## `match` の束縛から取り出す形 -/

def slotDecls : List String := (Gen.Drop.typeDecls slot ++ Gen.Drop.typeDecls cabin |> dedup) ++ [Gen.Drop.function library (sinker res)]

/-- `Slot` の `match`（`Full` の枝だけを、`arm` で書く） -/
def onFull (target : String) (arm : List String) : List String :=
  [s!"match ({target}) \{", "    Slot::Full(q) => {"] ++ arm.map ("        " ++ ·) ++ ["    }", "    Slot::Both(q) => { println(\"both\"); }", "    Slot::Own(q) => { println(\"own\"); }", "    Slot::Plain(q) => { println(\"plain\"); }", "    Slot::Empty => { println(\"empty\"); }", "}"]

/-- `Slot` の `match`（`Both` の枝だけを、`arm` で書く） -/
def onBoth (target : String) (arm : List String) : List String :=
  [s!"match ({target}) \{", "    Slot::Both(q) => {"] ++ arm.map ("        " ++ ·) ++ ["    }", "    Slot::Full(q) => { println(\"full\"); }", "    Slot::Own(q) => { println(\"own\"); }", "    Slot::Plain(q) => { println(\"plain\"); }", "    Slot::Empty => { println(\"empty\"); }", "}"]

def bindingCases : List ExecCase := [
  raw "binding_arg" slotDecls (["Slot s = Slot::Full(Res{id: 1});"] ++ onFull "s" ["sink_Res(move q);", "println(\"in\");"] ++ ["println(\"after\");"]) ["sink", "D1", "in", "after", "D0"],
  -- もう一度照合すると、残ったゼロ値が読める
  raw "binding_again" slotDecls (["Slot s = Slot::Full(Res{id: 1});"] ++ onFull "s" ["sink_Res(move q);"] ++ onFull "s" ["println(\"q{q.id}\");"] ++ ["println(\"after\");"]) ["sink", "D1", "q0", "after", "D0"],
  raw "binding_if" (slotDecls ++ ["void binding_part(int n) {\n    Slot s = Slot::Full(Res{id: 1});\n" ++ "\n".intercalate (Gen.Drop.indent (onFull "s" ["if (n == 1) {", "    sink_Res(move q);", "}", "println(\"in\");"])) ++ "\n    println(\"after\");\n}"])
    ["binding_part(1);", "binding_part(0);"] ["sink", "D1", "in", "after", "D0", "in", "after", "D1"],
  -- ペイロードの構造体の、一部だけを取り出す
  raw "binding_field" slotDecls (["Slot s = Slot::Both(Pair{x: Res{id: 1}, y: Res{id: 2}});"] ++ onBoth "s" ["sink_Res(move q.x);", "println(\"in\");"] ++ ["println(\"after\");"]) ["sink", "D1", "in", "after", "D2", "D0"],
  -- 外側の変数、別のenumの値、戻り値へ移す
  raw "binding_assign" slotDecls (["Slot s = Slot::Full(Res{id: 1});", "Res b = Res{id: 5};"] ++ onFull "s" ["b = move q;", "println(\"in\");"] ++ ["println(\"b{b.id}\");", "println(\"after\");"]) ["D5", "in", "b1", "after", "D1", "D0"],
  raw "binding_payload" slotDecls (["Slot s = Slot::Full(Res{id: 1});", "Slot t = Slot::Empty;"] ++ onFull "s" ["t = Slot::Full(move q);"] ++ onFull "t" ["println(\"t{q.id}\");"] ++ ["println(\"after\");"]) ["t1", "after", "D1", "D0"],
  raw "binding_return" (slotDecls ++ ["Res unwrap() {\n    Slot s = Slot::Full(Res{id: 1});\n" ++ "\n".intercalate (Gen.Drop.indent (onFull "s" ["return move q;"])) ++ "\n    return Res{id: 9};\n}"])
    ["Res got = unwrap();", "println(\"got{got.id}\");", "println(\"after\");"] ["D0", "got1", "after", "D1"],
  -- 構造体のフィールドと、固定長配列の要素の照合
  raw "binding_of_field" slotDecls (["Cabin c = Cabin{id: 1, s: Slot::Full(Res{id: 2}), r: Res{id: 3}, t: Slot::Empty};"] ++ onFull "c.s" ["sink_Res(move q);"] ++ ["println(\"after\");"]) ["sink", "D2", "after", "C1", "D3", "D0"],
  raw "binding_of_elem" slotDecls (["Slot[2] ss = [Slot::Full(Res{id: 1}), Slot::Full(Res{id: 2})];"] ++ onFull "ss[1]" ["sink_Res(move q);"] ++ ["println(\"after\");"]) ["sink", "D2", "after", "D0", "D1"]]

/-! ## まとまり -/

def placeBatches : List Batch :=
  grouped "part" 20 (partForms.map Form.toCase) ++ grouped "pointer" 20 pointerCases ++ grouped "part-frame" 16 (partFrameForms.map Form.toCase) ++
  [{ name := "refill", cases := refillForms.map Form.toCase ++ indexCases }, { name := "self", cases := selfCases }, { name := "binding", cases := bindingCases }]


end CmVerify.Items.Cm.Life05
