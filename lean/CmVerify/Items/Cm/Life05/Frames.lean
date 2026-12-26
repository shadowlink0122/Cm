import CmVerify.Gen.Drop.Forms

/-!
# `CM-LIFE-05` の、分岐とブロックの中で `move` する検査

ローカル変数 `a` を、いろいろな構文の中で `move` する。
構文を通って `move` した経路と、`move` しなかった経路のどちらでも、値がちょうど1回だけ破棄されることを確かめる。

- 構文（`Frame`）: ブロック、`must`、`if`、`switch`、`match`、早い復帰、ループ
- 使い切る書き方（`Use`）: 代入、実引数、フィールド、リテラル、要素、ペイロードなど
-/

namespace CmVerify.Items.Cm.Life05

open CmVerify.Gen
open CmVerify.Spec.Drop
open CmVerify.Gen.Drop.Types
open CmVerify.Gen.Drop.Forms

/-- `move` した値を使い切る書き方 -/
structure Use where
  name : String
  /-- 構文の外で、先に宣言する変数 -/
  before : List Stmt := []
  /-- `move` を含む文 -/
  act : Make → List Stmt
  /-- 構文の後で、移動先の値を読む文 -/
  after : List Stmt := []
  deriving Inhabited

/-- `Res` の値の使い方 -/
def uses : List Use := [
  { name := "assign", before := [.bind "b" res (mk 5)], act := fun m => [.set (at' "b") m], after := [.tell "b" (.id (at' "b"))] },
  { name := "arg", act := fun m => [sink res m] },
  { name := "through", act := fun m => [.bind "c" res (pass res m), .tell "c" (.id (at' "c"))] },
  { name := "discard", act := fun m => [.discard (pass res m)] },
  { name := "field", before := [.bind "h" pair (call pair 0 6)], act := fun m => [.set (at' "h" [1]) m], after := [.tell "h" (.id (at' "h" [1]))] },
  { name := "literal", act := fun m => [.bind "o" owner (.build owner 0 8 [m]), .tell "o" (.id (at' "o" [0]))] },
  { name := "elem", before := [.bind "xs" (.array 3 res) (call (.array 3 res) 0 6)], act := fun m => [.set (at' "xs" [1]) m], after := [.tell "xs" (.id (at' "xs" [1]))] },
  { name := "items", act := fun m => [.bind "ys" (.array 2 res) (.build (.array 2 res) 0 0 [m, r 9]), .tell "ys" (.id (at' "ys" [0]))] },
  { name := "payload", act := fun m => [.bind "s" slot (.build slot 1 0 [m]), .look (at' "s") slot "s"] },
  { name := "refill", before := [.bind "s" slot (call slot 1 6)], act := fun m => [.set (at' "s") (.build slot 1 0 [m])], after := [.look (at' "s") slot "s"] }]

/-- 名前で選んだ使い方 -/
def use (name : String) : Use := (uses.find? (·.name == name)).getD default

/-- `move` した値で、同じ型の変数を初期化する書き方 -/
def rebind : Use := { name := "bind", act := fun m => [.bind "c" res m, .tell "c" (.id (at' "c"))] }

/-- `move` を囲む構文（仮引数 `n` の値で、通る経路を選ぶ） -/
structure Frame where
  name : String
  wrap : List Stmt → List Stmt
  /-- `move` する経路を通る実引数 -/
  hit : List Int
  /-- `move` しない経路を通る実引数 -/
  miss : List Int := []
  deriving Inhabited

def frames : List Frame := [
  { name := "block", wrap := fun b => [.block b], hit := [1] },
  { name := "must", wrap := fun b => [.must b], hit := [1] },
  { name := "if", wrap := fun b => [.branch (is 1) b none], hit := [1], miss := [0] },
  { name := "if_else", wrap := fun b => [.branch (is 1) b (some [.say "no"])], hit := [1], miss := [0] },
  { name := "else", wrap := fun b => [.branch (is 1) [.say "no"] (some b)], hit := [0], miss := [1] },
  { name := "nested", wrap := fun b => [.branch (.less (.var "n") 5) [.branch (is 1) b none, .say "mid"] none], hit := [1], miss := [0, 7] },
  { name := "switch", wrap := fun b => [.switchOn (.var "n") [(0, [.say "zero"]), (1, b)] [.say "other"]], hit := [1], miss := [0, 2] },
  { name := "switch_else", wrap := fun b => [.switchOn (.var "n") [(0, [.say "zero"])] b], hit := [5], miss := [0] },
  { name := "match", wrap := fun b => [.matchOn (.var "n") [(0, [.say "zero"]), (1, b)] [.say "other"]], hit := [1], miss := [0, 2] },
  { name := "match_rest", wrap := fun b => [.matchOn (.var "n") [(0, [.say "zero"])] b], hit := [5], miss := [0] },
  { name := "leave", wrap := fun b => [.branch (is 1) (b ++ [.say "leave", .ret]) none], hit := [1], miss := [0] }]

/-- 名前で選んだ構文 -/
def frame (name : String) : Frame := (frames.find? (·.name == name)).getD default

/-- 本体の並び（`a` と、使い方の変数を宣言し、構文の中で `move` してから、移動先を読む） -/
def framed (f : Frame) (u : Use) : List Stmt := [.bind "a" res (mk 1)] ++ u.before ++ f.wrap (u.act (moved "a")) ++ [.say "after"] ++ u.after

/-! ## `move` する経路 -/

/-- 全ての構文と、全ての使い方の組 -/
def hitForms : List Form := frames.flatMap fun f => uses.map fun u => solo s!"hit_{f.name}_{u.name}" (framed f u) f.hit

/-- 分岐とブロックの中で、別の変数を初期化する形 -/
def bindForms : List Form := frames.map fun f => solo s!"hit_{f.name}_bind" (framed f rebind) f.hit

/-! ## `move` しない経路 -/

/-- `if` と全ての使い方の組、全ての分岐と実引数の組 -/
def missForms : List Form :=
  ((uses ++ [rebind]).map fun u => solo s!"miss_if_{u.name}" (framed (frame "if") u) [0]) ++
  ((frames.filter fun f => !f.miss.isEmpty && f.name != "if").map fun f => solo s!"miss_{f.name}_arg" (framed f (use "arg")) f.miss)

/-! ## 値を返す形、仮引数からの `move` -/

/-- `Res` を返す関数 `f` を呼び出して、戻り値を読む検査 -/
def returned (name : String) (call' : List Int) (body : List Stmt) : Form :=
  { name, calls := call'.map ([·])
    fns := [{ name, params := [("n", none)], body := [.bind "got" res (.call s!"give_{name}" [.num (.var "n")]), .tell "got" (.id (at' "got"))] },
      { name := s!"give_{name}", params := [("n", none)], kind := .own res, body }] }

/-- 分岐の中の `return move a;` -/
def returnBody (f : Frame) : List Stmt := [.bind "a" res (mk 1)] ++ f.wrap [.retOwn (moved "a")] ++ [.say "after", .retOwn (mk 50)]

def returnHits : List Form := (["if", "nested", "switch", "match"].map frame).map fun f => returned s!"hit_{f.name}_return" f.hit (returnBody f)
def returnMisses : List Form := (["if", "nested", "switch", "match"].map frame).map fun f => returned s!"miss_{f.name}_return" f.miss (returnBody f)

/-- 仮引数 `a` を、構文の中で `move` する検査 -/
def fromParam (name : String) (f : Frame) (u : Use) (calls : List Int) : Form :=
  { name, calls := calls.map ([·])
    fns := [{ name, params := [("n", none)], body := [.call s!"take_{name}" [.own (mk 1), .num (.var "n")], .say "back"] },
      { name := s!"take_{name}", params := [("a", some res), ("n", none)], body := u.before ++ f.wrap (u.act (moved "a")) ++ [.say "after"] ++ u.after }] }

def paramFrames : List Frame := ["block", "if", "else", "switch", "match"].map frame
def paramHits : List Form := paramFrames.flatMap fun f => (["assign", "arg", "literal"].map use).map fun u => fromParam s!"hit_param_{f.name}_{u.name}" f u f.hit
def paramMisses : List Form := (paramFrames.filter (!·.miss.isEmpty)).map fun f => fromParam s!"miss_param_{f.name}" f (use "arg") f.miss

/-! ## ループの本体の中で宣言した変数 -/

/-- 3回繰り返すループ（`i` は `0` から `2`） -/
def loops : List (String × (List Stmt → List Stmt)) := [
  ("for", fun b => [.forLoop (.num "i" (.lit 0)) (.less (.var "i") 3) (.addNum "i" (.lit 1)) b]),
  ("while", fun b => [.num "i" (.lit (-1)), .whileLoop (.less (.var "i") 2) ([.addNum "i" (.lit 1)] ++ b)]),
  ("forin", fun b => [.forIn "i" [0, 1, 2] b])]

/-- `Res a = make_Res(i + 10);` -/
def fresh : Stmt := .bind "a" res (mkBy (.plus (.var "i") 10))

/-- `i == k` -/
def at_ (k : Int) : Cond := .same (.var "i") k

/-- 毎回の反復で、本体の中で宣言した変数を `move` する形と、`move` の前に反復を抜ける形 -/
def loopForms : List Form := loops.flatMap fun (l, wrap) =>
  ((["assign", "arg", "literal", "payload"].map use).map fun u => solo s!"loop_{l}_{u.name}" (u.before ++ wrap ([fresh] ++ u.act (moved "a") ++ [.tell "i" (.var "i")]) ++ [.say "after"] ++ u.after)) ++ [
  solo s!"loop_{l}_continue" (wrap [fresh, .branch (at_ 1) [.cont] none, sink res (moved "a"), .tell "i" (.var "i")] ++ [.say "after"]),
  solo s!"loop_{l}_break" (wrap [fresh, .branch (at_ 1) [.brk] none, sink res (moved "a"), .tell "i" (.var "i")] ++ [.say "after"]),
  solo s!"loop_{l}_return" (wrap [fresh, .branch (at_ 1) [.ret] none, sink res (moved "a"), .tell "i" (.var "i")] ++ [.say "after"])]

/-- 反復の途中の分岐の中だけで `move` する形 -/
def loopMisses : List Form := loops.flatMap fun (l, wrap) => [
  solo s!"miss_{l}_if" (wrap [fresh, .branch (at_ 1) [sink res (moved "a")] none, .tell "i" (.var "i")] ++ [.say "after"]),
  solo s!"miss_{l}_break" (wrap [fresh, .branch (at_ 1) [sink res (moved "a"), .brk] none, .tell "i" (.var "i")] ++ [.say "after"])]

/-! ## `&&`、`||`、三項演算子の中の `move` -/

/-- 値を受け取って `true` か `9` を返す関数（`sink_Res` と同じ行を出力する） -/
def keepers : List String := ["bool keep(Res v) {\n    println(\"sink\");\n    return true;\n}", "int count(Res v) {\n    println(\"sink\");\n    return 9;\n}"]

/-- `if (n == 1) { sink_Res(move a); … }` を、条件の式の中で `move` する書き方に変えた検査 -/
def exprCases (prefix' : String) (n : Int) : List ExecCase :=
  let a : Stmt := .bind "a" res (mk 1)
  let s : Stmt := sink res (moved "a")
  let one := fun (name : String) (body : List Stmt) (rules : List (String × String)) => (solo s!"{prefix'}_{name}" (a :: body ++ [.say "after"]) [n]).rewrite rules keepers
  [ one "and" [.branch (is 1) [s, .say "yes"] none] [("if (n == 1) {\n        sink_Res(move a);", "if (n == 1 && keep(move a)) {")],
    one "or" [.branch (is 1) [s] none, .say "yes"] [("if (n == 1) {\n        sink_Res(move a);\n    }\n    println(\"yes\");", "if (n != 1 || keep(move a)) {\n        println(\"yes\");\n    }")],
    one "ternary" [.num "k" (.lit 0), .branch (is 1) [s, .setNum "k" (.lit 9)] none, .tell "k" (.var "k")]
      [("int k = 0;\n    if (n == 1) {\n        sink_Res(move a);\n        k = 9;\n    }", "int k = n == 1 ? count(move a) : 0;")] ]

/-! ## 全ての型 -/

/-- 分岐の中で、外側の変数へ代入する形と、実引数へ渡す形（固定長配列は、値渡しの引数にしない） -/
def typeBody (t : Ty) (pick : Nat) : List Stmt := [.bind "a" t (call t pick 1), .bind "b" t (call t pick 50), .branch (is 1) [.set (at' "b") (moved "a")] none, .say "after"]

def typeHits : List Form := subjects.flatMap fun (tag, t, pick) =>
  [solo s!"hit_type_{tag}" (typeBody t pick) [1]] ++
  (if single t then [solo s!"hit_arg_{tag}" [.bind "a" t (call t pick 1), .branch (is 1) [sink t (moved "a")] none, .say "after"] [1]] else [])

def typeMisses : List Form := subjects.map fun (tag, t, pick) => solo s!"miss_type_{tag}" (typeBody t pick) [0]

/-! ## まとまり -/

def frameBatches : List Batch :=
  grouped "hit" 20 ((hitForms ++ returnHits ++ paramHits).map Form.toCase) ++
  grouped "hit-type" 12 (typeHits.map Form.toCase) ++
  grouped "loop" 12 (loopForms.map Form.toCase ++ exprCases "hit" 1) ++
  grouped "bind" 12 (bindForms.map Form.toCase) ++
  grouped "miss" 20 ((missForms ++ returnMisses ++ paramMisses ++ loopMisses).map Form.toCase ++ exprCases "miss" 0) ++
  grouped "miss-type" 10 (typeMisses.map Form.toCase)

#guard uses.length == 10 && frames.length == 11

end CmVerify.Items.Cm.Life05
