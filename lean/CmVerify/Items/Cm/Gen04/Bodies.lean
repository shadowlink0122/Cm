import CmVerify.Gen.Generic.Build
import CmVerify.Gen.Generic.Keep
import CmVerify.Spec.GenericClosure

/-!
# CM-GEN-04 の、ジェネリック関数の本体の中のラムダの検査

本体を `Spec/GenericClosure.lean` の式と文で書き、Cmのソースと、値の番号で求めた結果の両方を作る。

- `echo_`: ラムダの仮引数を、そのまま返す
- `outer_`: 外側の仮引数をキャプチャして返す
- `choose_`: 仮引数とキャプチャの一方を、`bool` のキャプチャで選ぶ
- `later_`: キャプチャした変数を、ラムダの宣言の後で変える（呼び出した時点の値になる）
- `inner_`: ラムダの本体のローカル変数へ、値を移す
- `chain_`: ラムダを続けて呼ぶ
- `order_`: 仮引数が2つのラムダ（順序の取り違えを見る）
- `given_`: 関数ポインタの仮引数を、ラムダの中から呼ぶ
- `depth_`: ラムダの中のラムダが、外側のラムダの仮引数をキャプチャする
-/

namespace CmVerify.Items.Cm.Gen04

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec.GenericClosure

/-! ## Cmのソース -/

def _root_.CmVerify.Spec.GenericClosure.Term.text : Term → String
  | .var x => x
  | .call0 f => s!"{f}()"
  | .call1 f a => s!"{f}({a.text})"
  | .call2 f a b => s!"{f}({a.text}, {b.text})"
  | .pick c yes no => s!"({c} ? {yes.text} : {no.text})"

/-- 引数が `n` 個の、`t` の値を受け取って返す関数ポインタの型 -/
def fnType (t : String) (n : Nat) : String := t ++ "*(" ++ ", ".intercalate (List.replicate n t) ++ ")"

mutual

/-- 文のソース（`t` は、値の型の名前） -/
def stmtText (t : String) : Stmt → List String
  | .bind x e => [s!"{t} {x} = {e.text};"]
  | .assign x e => [s!"{x} = {e.text};"]
  | .lambda f ps body result =>
    let head := s!"const {fnType t ps.length} {f} = (" ++ ", ".intercalate (ps.map fun p => s!"{t} {p}") ++ ") => "
    match body with
    | [] => [head ++ result.text ++ ";"]
    | _ => [head ++ "{"] ++ indent (stmtsText t body ++ [s!"return {result.text};"]) ++ ["};"]

def stmtsText (t : String) : List Stmt → List String
  | [] => []
  | s :: ss => stmtText t s ++ stmtsText t ss

end

/-! ## 本体の形 -/

/-- 値の仮引数、`bool` の仮引数、関数ポインタの仮引数（名前と、引数の数）と、本体 -/
structure Shape where
  name : String
  vals : List String
  flags : List String := []
  fns : List (String × Nat) := []
  body : List Stmt
  result : Term
  deriving Inhabited

private def v (x : String) : Term := .var x

def shapes : List Shape := [
  { name := "echo", vals := ["x"], body := [.lambda "f" ["y"] [] (v "y")], result := .call1 "f" (v "x") },
  { name := "outer", vals := ["a", "b"], body := [.lambda "f" [] [] (v "b")], result := .call0 "f" },
  { name := "choose", vals := ["a", "b"], flags := ["c"], body := [.lambda "f" ["y"] [] (.pick "c" (v "y") (v "b"))], result := .call1 "f" (v "a") },
  { name := "later", vals := ["a", "b"], flags := ["c"], body := [.bind "w" (v "a"), .lambda "f" [] [] (v "w"), .bind "r" (.call0 "f"), .assign "w" (v "b")], result := .pick "c" (.call0 "f") (v "r") },
  { name := "inner", vals := ["a", "b"], flags := ["c"], body := [.lambda "f" ["y"] [.bind "t" (v "y"), .bind "s" (v "b"), .assign "t" (.pick "c" (v "s") (v "t"))] (v "t")], result := .call1 "f" (v "a") },
  { name := "chain", vals := ["a", "b"], flags := ["c"], body := [.lambda "f" ["y"] [] (.pick "c" (v "y") (v "a")), .lambda "g" ["z"] [] (v "z")], result := .call1 "g" (.call1 "f" (.call1 "g" (v "b"))) },
  { name := "order", vals := ["a", "b"], flags := ["c"], body := [.lambda "f" ["p", "q"] [] (.pick "c" (v "p") (v "q"))], result := .call2 "f" (v "a") (v "b") },
  { name := "given", vals := ["a", "b"], fns := [("g", 1)], body := [.lambda "f" ["y"] [] (.call1 "g" (v "y"))], result := .call1 "f" (v "a") },
  { name := "depth", vals := ["a", "b"], flags := ["c"], body := [.lambda "f" ["y"] [.lambda "g" [] [] (.pick "c" (v "y") (v "b"))] (.call0 "g")], result := .call1 "f" (v "a") } ]

/-- ジェネリック関数の宣言 -/
def Shape.decl (s : Shape) : String :=
  let ps := s.vals.map (fun x => s!"T {x}") ++ s.flags.map (fun c => s!"bool {c}") ++ s.fns.map fun (g, n) => s!"{fnType "T" n} {g}"
  fn (s!"<T> T {s.name}_in(" ++ ", ".intercalate ps ++ ")") (stmtsText "T" s.body ++ [s!"return {s.result.text};"])

/-! ## 検査 -/

/-- 関数ポインタの仮引数へ渡す関数（名前の始まり、宣言、値の番号での結果） -/
structure Given where
  name : String
  decl : Kind → String
  result : List Nat → Option Nat

/-- 実引数をそのまま返す関数と、決まった番号の値を返す関数 -/
def same : Given := ⟨"same", fun k => fn s!"{k.ty} same_{k.tag}({k.ty} p)" ["return p;"], fun xs => xs.head?⟩
def fixed : Given := ⟨"fixed", fun k => fn s!"{k.ty} fixed_{k.tag}({k.ty} p)" [s!"return {k.lit 9};"], fun _ => some 9⟩
/-- 2つの実引数の、どちらかを返す関数 -/
def left : Given := ⟨"left", fun k => fn s!"{k.ty} left_{k.tag}({k.ty} p, {k.ty} q)" ["return p;"], fun xs => xs[0]?⟩
def right : Given := ⟨"right", fun k => fn s!"{k.ty} right_{k.tag}({k.ty} p, {k.ty} q)" ["return q;"], fun xs => xs[1]?⟩

/-- ジェネリック関数の1回の呼び出し（値の番号、条件、渡す関数） -/
structure Call where
  args : List Nat
  flags : List Bool := []
  fns : List Given := []

/-- 番号の値で求めた結果 -/
def Shape.outcome (s : Shape) (c : Call) : Option Nat :=
  run 100 { vars := fun x => (s.vals.zip c.args).lookup x, flags := fun x => (s.flags.zip c.flags).lookup x
            fns := fun g => ((s.fns.map (·.1)).zip c.fns).lookup g |>.map fun o => .named o.result } s.body s.result

/-- 呼び出しの式 -/
def Shape.call (s : Shape) (c : Call) (k : Kind) : String :=
  s!"{s.name}_in(" ++ ", ".intercalate (c.args.map (fun n => s!"v{n}_{k.tag}") ++ c.flags.map toString ++ c.fns.map fun g => s!"{g.name}_{k.tag}") ++ ")"

/-- 形 `s` を、型引数 `ks` で順に呼ぶ -/
def callCase (name : String) (s : Shape) (calls : List Call) (ks : List Kind) : ExecCase :=
  let decls := ks.flatMap fun k => k.uses ++ [keepDecl k] ++ (calls.flatMap (·.fns)).map (·.decl k)
  let numbers := dedup (calls.flatMap (·.args))
  let values := ks.flatMap fun k => numbers.map fun n => s!"{k.ty} v{n}_{k.tag} = {kept k n};"
  let runs := calls.zipIdx.flatMap fun (c, i) => ks.flatMap fun k => [s!"{k.ty} r{i}_{k.tag} = {s.call c k};", say (k.view s!"r{i}_{k.tag}")]
  written name (dedup (decls ++ [s.decl])) (values ++ runs) (calls.flatMap fun c => ks.map fun k => ((s.outcome c).map k.shown).getD "")

/-- 形 `s` を、条件の真偽と、渡す関数を変えて呼ぶ -/
def Shape.calls (s : Shape) : List Call :=
  let args := (List.range s.vals.length).map (· + 5)
  if !s.fns.isEmpty then [⟨args, [], [same]⟩, ⟨args, [], [fixed]⟩] else if s.flags.isEmpty then [⟨args, [], []⟩] else [⟨args, [true], []⟩, ⟨args, [false], []⟩]

def shapeCase (s : Shape) (k : Kind) : ExecCase := callCase s!"{s.name}_{k.tag}" s s.calls [k]

-- どの形でも、結果が定まる
#guard shapes.all fun s => s.calls.all fun c => (s.outcome c).isSome

end CmVerify.Items.Cm.Gen04
