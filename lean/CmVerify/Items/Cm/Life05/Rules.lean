import CmVerify.Gen.Basic
import CmVerify.Item
import CmVerify.Spec.Move

/-!
# `CM-LIFE-05` の、`move` した変数の使い方の規則の検査

`CmVerify/Spec/Move.lean` の、1つの変数 `x` への操作の並びから、プログラムを作る。

- 違反のある並びは、コンパイルエラーになり、違反に合う診断が出ることを確かめる
- 違反の無い並びは、コンパイルが成功し、出力が定義のとおりになることを確かめる
- 2つ以上の規則に同時に反する並びは、どの診断が出るかを文書が定めていないので、使わない
-/

namespace CmVerify.Items.Cm.Life05

open CmVerify.Gen
open CmVerify.Spec.Move

/-! ## 並びからプログラムを作る -/

/-- 変数 `x` の型 -/
structure Subject where
  type : String
  decls : List String := []
  /-- 番号の値のリテラル -/
  value : Nat → String
  /-- 値を読む式の、出力の中の書き方 -/
  read : String → String
  /-- ポインタ越しに読む式の、出力の中の書き方 -/
  deref : String → String
  /-- 番号の値の表記 -/
  text : Nat → String

/-- 補間の穴 -/
def hole (e : String) : String := "{" ++ e ++ "}"

def subjects' : List Subject := [
  { type := "int", value := fun k => toString (k + 10), read := hole, deref := fun p => hole s!"*{p}", text := fun k => toString (k + 10) },
  { type := "string", value := fun k => s!"\"s{k}\"", read := hole, deref := fun p => hole s!"*{p}", text := fun k => s!"s{k}" },
  { type := "Spot", decls := ["struct Spot { int a; string b; }"], value := fun k => s!"Spot\{a: {k + 10}, b: \"p{k}\"}"
    read := fun e => hole s!"{e}.a" ++ hole s!"{e}.b", deref := fun p => hole s!"{p}->a" ++ hole s!"{p}->b", text := fun k => s!"{k + 10}p{k}" },
  { type := "double", value := fun k => s!"{k}.5", read := hole, deref := fun p => hole s!"*{p}", text := fun k => s!"{k}.5" }]

mutual

/-- 操作の行（`i` は、変数の名前に付ける番号。次に使う番号も返す） -/
partial def opLines (s : Subject) (i : Nat) : Op → List String × Nat
  | .use => ([s!"println(\"u{s.read "x"}\");"], i)
  | .assign k => ([s!"x = {s.value k};"], i)
  | .move => ([s!"{s.type} y{i} = move x;", s!"println(\"m{s.read s!"y{i}"}\");"], i + 1)
  | .borrow => ([s!"{s.type}* p{i} = &x;", s!"println(\"b{s.deref s!"p{i}"}\");"], i + 1)
  | .defer => ([s!"defer println(\"d{s.read "x"}\");"], i)
  | .fresh => ([s!"{s.type} z{i} = {s.value 0};", s!"{s.type} w{i} = move z{i};", s!"println(\"f{s.read s!"w{i}"}\");"], i + 1)
  | .block body => wrapped "{" (opsLines s i body)
  | .branch body => wrapped "if (n == 1) {" (opsLines s i body)
  | .loop body =>
    -- ループの書き方は、番号ごとに変える
    if i % 3 == 0 then wrapped s!"for (int i{i} = 0; i{i} < 2; i{i}++) \{" (opsLines s (i + 1) body)
    else if i % 3 == 1 then wrapped s!"for (int i{i} in [0, 1]) \{" (opsLines s (i + 1) body)
    else
      let (ls, j) := opsLines s (i + 1) body
      ([s!"int i{i} = 0;", s!"while (i{i} < 2) \{"] ++ ([s!"i{i}++;"] ++ ls).map ("    " ++ ·) ++ ["}"], j)
where
  wrapped (head : String) (inner : List String × Nat) : List String × Nat := ([head] ++ inner.1.map ("    " ++ ·) ++ ["}"], inner.2)

/-- 並びの行 -/
partial def opsLines (s : Subject) (i : Nat) (ops : List Op) : List String × Nat :=
  ops.foldl (init := ([], i)) fun (ls, i) op =>
    let (more, i) := opLines s i op
    (ls ++ more, i)

end

mutual

/-- 代入する値に、前から順に番号を付ける -/
partial def number (k : Nat) : Op → Op × Nat
  | .assign _ => (.assign k, k + 1)
  | .block b => let (b, k) := numberAll k b; (.block b, k)
  | .branch b => let (b, k) := numberAll k b; (.branch b, k)
  | .loop b => let (b, k) := numberAll k b; (.loop b, k)
  | op => (op, k)

partial def numberAll (k : Nat) (ops : List Op) : List Op × Nat :=
  ops.foldl (init := ([], k)) fun (out, k) op =>
    let (op, k) := number k op
    (out ++ [op], k)

end

/-- 検査の名前に使う、並びの名前 -/
partial def opName : Op → String
  | .use => "use"
  | .assign _ => "assign"
  | .move => "move"
  | .borrow => "borrow"
  | .defer => "defer"
  | .fresh => "fresh"
  | .block b => around "block" b
  | .branch b => around "if" b
  | .loop b => around "loop" b
where
  around (name : String) (b : List Op) : String := name ++ "_" ++ "_".intercalate (b.map opName) ++ "_end"

/-- 違反に合う診断の文面 -/
def diagnostic : Fault → String
  | .used => "variable 'x' used after move"
  | .assigned => "Cannot assign to moved variable 'x'"
  | .borrowed => "Cannot move 'x' while it is borrowed"
  | .changed => "Cannot assign to 'x' while it is borrowed"
  | .looped => "Cannot move variable 'x' declared outside the loop"
  | .deferred => "Cannot move variable 'x' while a registered defer uses it"

/-- 分岐を含むかどうか -/
partial def branches : Op → Bool
  | .branch _ => true
  | .block b | .loop b => b.any branches
  | _ => false

/-- 並びから作る検査（`start` は、変数の番号の始まりで、ループの書き方を変えるために使う。2つ以上の規則に反するなら `none`） -/
def ruleCase (s : Subject) (start : Nat) (ops : List Op) : Option ExecCase :=
  let ops := (numberAll 1 ops).1
  let name := s!"rule_{"_".intercalate (ops.map opName)}"
  let (lines, _) := opsLines s start ops
  let decl := s!"void {name}(int n) \{\n    {s.type} x = {s.value 0};\n{"\n".intercalate (lines.map ("    " ++ ·))}\n}"
  let calls := if ops.any branches then [true, false] else [true]
  let body := calls.map fun taken => s!"{name}({if taken then 1 else 0});"
  let base : ExecCase := { name, decls := s.decls ++ [decl], body := body ++ ["println(\"end\");"], expect := [] }
  match faults ops with
  | [] =>
    let lines := calls.mapM fun taken => output taken ops
    some { base with expect := ((lines.getD []).flatten.map fun (mark, k) => .exact (mark ++ s.text k) s!"{name} の出力") ++ [.exact "end" "検査の終わり"] }
  | [f] => some { base with ending := .reject [diagnostic f] }
  | _ => none

/-! ## 並びの一覧 -/

/-- 1つの操作 -/
def singles : List Op := [.use, .assign 0, .move, .borrow, .defer]

/-- `move` を含むかどうか -/
partial def moves : Op → Bool
  | .move | .fresh => true
  | .block b | .branch b | .loop b => b.any moves
  | _ => false

/-- 使う並びかどうか（`move` を含み、違反があるなら、最後の操作で初めて違反する） -/
def useful (ops : List Op) : Bool := ops.any moves && (faults ops.dropLast).isEmpty

/-- 構文の中でアドレスを取って、構文の後で `move` か代入をする並び（借用が終わる時点は、`CM-MEM-08` が確かめる） -/
def releases : List Op → Bool
  | [.block [.borrow], b] | [.branch [.borrow], b] | [.loop [.borrow], b] => match b with
    | .move | .assign _ => true
    | _ => false
  | _ => false

def frames' : List (List Op → Op) := [.block, .branch, .loop]

/-- 2つから3つの操作の並びと、構文を1つ含む並び -/
def sequences : List (List Op) :=
  let two := singles.flatMap fun a => singles.map fun b => [a, b]
  let three := two.flatMap fun p => singles.map fun c => p ++ [c]
  let nested := frames'.flatMap fun f => two.flatMap fun p => match p with
    | [a, b] => [[f [a, b]], [f [a], b], [a, f [b]]]
    | _ => []
  ((two ++ three).filter fun ops => useful ops && (ops.length == 3 || !(faults ops).isEmpty)) ++ nested.filter (fun ops => useful ops && !releases ops) ++
  -- 構文を2つ重ねた並びと、ループの中で宣言した変数の `move`
  [ [.loop [.move]], [.loop [.block [.move]]], [.loop [.branch [.move]]], [.loop [.loop [.move]]], [.block [.loop [.move]]], [.branch [.loop [.move]]],
    [.block [.branch [.move]], .use], [.branch [.block [.move]], .use], [.branch [.branch [.move]]], [.block [.block [.move], .use]],
    [.loop [.fresh]], [.loop [.fresh, .use], .move], [.loop [.block [.fresh]], .move], [.loop [.loop [.fresh]]], [.branch [.fresh], .move],
    [.block [.defer, .use], .branch [.move]], [.block [.defer, .assign 0], .move], [.block [.block [.defer]], .move], [.defer, .loop [.fresh]] ]

/-- 並びの全てに、型を順に割り当てた検査 -/
def ruleCases : List ExecCase :=
  let cs := (dedup (sequences.map fun ops => "_".intercalate (ops.map opName))).filterMap fun name => sequences.find? fun ops => "_".intercalate (ops.map opName) == name
  ((List.range cs.length).zip cs).filterMap fun (i, ops) => do ruleCase (← subjects'[i % subjects'.length]?) (i % 3) ops

/-- 受理する検査は、まとめて動かし、拒否する検査は、1つずつ別のプログラムにする -/
def ruleBatches : List Batch :=
  let reject := fun (c : ExecCase) => match c.ending with
    | .reject _ => true
    | _ => false
  [{ name := "rule", cases := ruleCases.filter (!reject ·) }, { name := "rule-reject", cases := ruleCases.filter reject }]

end CmVerify.Items.Cm.Life05
