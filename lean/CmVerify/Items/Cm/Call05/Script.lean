import CmVerify.Items.Cm.Call05.Base

/-!
# CM-CALL-05 の、キャプチャの規則の検査

`CmVerify/Spec/Closure.lean` の文の並びから、Cmのソースと、期待する行の両方を作る。

- `rule_`: 規則を1つずつ確かめる、手で書いた並び
- `random_`: 疑似乱数で並べた、宣言、代入、ラムダの束縛、複製、呼び出し
- `reject_rule_`: チュートリアルが文面を書いているコンパイルエラー（期待する文面も、`Spec/Closure.lean` の `diagnose` で求める）

`n` で始まる変数は関数の仮引数、`g` で始まる変数はグローバル変数である。
-/

namespace CmVerify.Items.Cm.Call05

open CmVerify.Gen
open CmVerify.Spec.Closure

/-! ## Cmのソース -/

/-- 演算子 -/
def opText : Op → String
  | .add => "+"
  | .sub => "-"
  | .mul => "*"

/-- `int` の仮引数の並び -/
def paramList (xs : List String) : String := ", ".intercalate (xs.map ("int " ++ ·))

/-- 関数ポインタの型 -/
def fnType (void : Bool) (arity : Nat) : String :=
  (if void then "void" else "int") ++ "*(" ++ ", ".intercalate (List.replicate arity "int") ++ ")"

mutual

/-- 式のソース -/
def exprText : Expr → String
  | .lit v => if v < 0 then s!"({v})" else toString v
  | .var x => x
  | .addr x => "&" ++ x
  | .deref p => s!"(*{exprText p})"
  | .bin op a b => s!"({exprText a} {opText op} {exprText b})"
  | .call f args => s!"{f}({argsText args})"
  | .now params body args => s!"(({paramList params}) => " ++ "{ " ++ " ".intercalate (stmtLines body) ++ " })" ++ s!"({argsText args})"

/-- 実引数の並びのソース -/
def argsText : List Expr → String
  | [] => ""
  | [e] => exprText e
  | e :: es => exprText e ++ ", " ++ argsText es

/-- ラムダのソース（`return` だけの本体は、式の本体で書く） -/
def lambdaLines (head : String) (params : List String) : List Stmt → List String
  | [.ret e] => [s!"{head}({paramList params}) => {exprText e};"]
  | body => [s!"{head}({paramList params}) => " ++ "{"] ++ indent (stmtLines body) ++ ["};"]

/-- 文の並びのソース -/
def stmtLines : List Stmt → List String
  | [] => []
  | .declare ty x e :: rest => s!"{if ty == .ptr then "int*" else "int"} {x} = {exprText e};" :: stmtLines rest
  | .bind f void params body :: rest => lambdaLines s!"{fnType void params.length} {f} = " params body ++ stmtLines rest
  | .copy g f :: rest => s!"auto {g} = {f};" :: stmtLines rest
  | .rebind f params body :: rest => lambdaLines s!"{f} = " params body ++ stmtLines rest
  | .assign x e :: rest => s!"{x} = {exprText e};" :: stmtLines rest
  | .store p e :: rest => s!"*{exprText p} = {exprText e};" :: stmtLines rest
  | .say e :: rest => Call05.say (hole (exprText e)) :: stmtLines rest
  | .invoke e :: rest => (exprText e ++ ";") :: stmtLines rest
  | .branch a b yes no :: rest =>
    [s!"if ({exprText a} < {exprText b}) " ++ "{"] ++ indent (stmtLines yes)
      ++ (match no with
        | [] => ["}"]
        | no => ["} else {"] ++ indent (stmtLines no) ++ ["}"])
      ++ stmtLines rest
  | .ret e :: rest => s!"return {exprText e};" :: stmtLines rest

end

/-! ## 検査の組み立て -/

/-- 検査1つ分の並び -/
structure Script where
  name : String
  /-- グローバル変数の値 -/
  globals : List (String × Int) := []
  /-- 関数の仮引数の値 -/
  params : List (String × Int) := []
  body : List Stmt
  deriving Inhabited

/-- トップレベルの宣言と、検査の本体 -/
def Script.source (s : Script) : List String × List String :=
  let globals := s.globals.map fun (x, v) => s!"int {x} = {v};"
  if s.params.isEmpty then (globals, stmtLines s.body)
  else (globals ++ [fn s!"void fn_script_{s.name}({paramList (s.params.map (·.1))})" (stmtLines s.body)],
    [s!"fn_script_{s.name}({", ".intercalate (s.params.map fun (_, v) => toString v)});"])

/-- 出力する値（規定しない動作か、コンパイルエラーになる形があれば `none`） -/
def Script.lines (s : Script) : Option (List Int) :=
  let pre := s.globals ++ s.params
  if (diagnose (pre.map (·.1)) s.body).isEmpty then output pre s.body else none

/-- 実行して照合する検査 -/
def Script.runCase (pre : String) (s : Script) : ExecCase :=
  let (decls, body) := s.source
  plain (pre ++ s.name) body (((s.lines.getD []).map toString)) decls

/-- コンパイルエラーになる検査（`diagnose` が返す、全てのエラーの文面を照合する） -/
def Script.rejectCase (s : Script) : ExecCase :=
  let (decls, body) := s.source
  reject ("reject_rule_" ++ s.name) (dedup ((diagnose ((s.globals ++ s.params).map (·.1)) s.body).map (·.message))) body decls

/-! ## 規則の検査 -/

section
/-- 変数の値 -/
private def v (x : String) : Expr := .var x
/-- 整数のリテラル -/
private def i (n : Int) : Expr := .lit n
private instance : Add Expr := ⟨.bin .add⟩
private instance : Sub Expr := ⟨.bin .sub⟩
private instance : Mul Expr := ⟨.bin .mul⟩

/-- 値を返すラムダの宣言 -/
private def lam (f : String) (params : List String) (body : List Stmt) : Stmt := .bind f false params body
/-- 呼び出した値の出力 -/
private def show' (f : String) (args : List Int) : Stmt := .say (.call f (args.map .lit))
private def decl (x : String) (e : Expr) : Stmt := .declare .int x e

/-- 規則を1つずつ確かめる並び -/
def rules : List Script := [
  -- 呼び出した時点の値（3回呼び出し、その都度の値になる）
  { name := "called_value", body := [decl "a" (i 100), lam "f" ["x"] [.ret (v "a" - v "x")], show' "f" [1], .assign "a" (i (-200)), show' "f" [2], show' "f" [3],
      .assign "a" (v "a" * v "a"), show' "f" [4]] },
  { name := "called_value_param", params := [("n1", 100), ("n2", -7)]
    body := [lam "f" ["x"] [.ret (v "n1" * v "x" + v "n2")], show' "f" [3], .assign "n2" (.call "f" [i 5]), show' "f" [3], .assign "n1" (i 1), show' "f" [3]] },
  { name := "called_value_global", globals := [("g_rate", 40)]
    body := [lam "f" ["x"] [.ret (v "g_rate" - v "x")], show' "f" [1], .assign "g_rate" (i 90), show' "f" [1], .assign "g_rate" (v "g_rate" + i 5), show' "f" [2]] },
  -- 束縛の後、1回も呼び出さないうちに書き換える
  { name := "changed_before_first_call", params := [("n1", 3)], body := [decl "a" (v "n1"), lam "f" [] [.ret (v "a" * i 10)], .assign "a" (i 8), show' "f" []] },
  -- 同じ変数を、2つのラムダがキャプチャする
  { name := "shared_variable", params := [("n1", 6)]
    body := [decl "a" (v "n1"), lam "f" ["x"] [.ret (v "a" + v "x")], lam "h" ["y"] [.ret (v "a" * v "y")], show' "f" [1], show' "h" [2], .assign "a" (i 50), show' "h" [2], show' "f" [1]] },
  -- 使った順と宣言した順と仮引数の順が、全て違う
  { name := "order", params := [("n1", 1), ("n2", 2), ("n3", 3)]
    body := [decl "a" (i 4), lam "f" ["x", "y"] [.ret (((v "n3" * i 10000 + v "a" * i 1000) + (v "n1" * i 100 + v "y" * i 10)) + (v "x" - v "n2"))], show' "f" [7, 8], .assign "a" (i 5), show' "f" [9, 6]] },
  -- ポインタのキャプチャ
  { name := "pointer_write", params := [("n1", 5)]
    body := [decl "a" (v "n1"), .declare .ptr "p" (.addr "a"), .bind "put" true ["x"] [.store (v "p") (.deref (v "p") * i 10 + v "x")],
      .invoke (.call "put" [i 1]), .say (v "a"), .invoke (.call "put" [i 2]), .say (v "a"), .say (.deref (v "p"))] },
  { name := "pointer_two_lambdas", params := [("n1", 5)]
    body := [decl "a" (v "n1"), .declare .ptr "p" (.addr "a"), .bind "put" true ["x"] [.store (v "p") (v "x")], lam "get" [] [.ret (.deref (v "p"))],
      show' "get" [], .invoke (.call "put" [i 77]), show' "get" [], .say (v "a")] },
  -- 呼び出しの途中の書き込みは、複製には届かない
  { name := "copy_during_call", params := [("n1", 5)]
    body := [decl "a" (v "n1"), .declare .ptr "p" (.addr "a"), lam "f" ["x"] [.store (v "p") (v "x"), .ret (v "a" * i 100 + .deref (v "p"))],
      show' "f" [9], .say (v "a"), show' "f" [3]] },
  -- 仮引数と本体のローカル変数は、呼び出しごとに新しい
  { name := "own_variables", params := [("n1", 2)]
    body := [lam "f" ["x"] [decl "t" (v "x" * v "n1"), .assign "x" (v "x" + i 1), .assign "t" (v "t" * i 100 + v "x"), .ret (v "t")], show' "f" [3], show' "f" [3]] },
  { name := "early_return", params := [("n1", 10)]
    body := [lam "f" ["x"] [.branch (v "x") (v "n1") [.ret (v "n1" - v "x")] [.branch (v "x") (i 20) [.say (v "x")] []], .ret (i (-1))],
      show' "f" [4], show' "f" [12], show' "f" [25], .assign "n1" (i 30), show' "f" [25]] },
  -- 入れ子のラムダ
  { name := "nested_three", params := [("n1", 5), ("n2", 7)]
    body := [lam "f" ["x"] [decl "m" (v "x" + i 1), lam "h" ["y"] [lam "k" ["z"] [.ret ((v "z" * i 1000 + v "y" * i 100) + (v "m" * i 10 + v "n1"))], .ret (.call "k" [v "y" + i 1])],
      .ret (.call "h" [v "m" + v "n2"])], show' "f" [1], .assign "n1" (i 6), show' "f" [2]] },
  { name := "nested_local_changed", params := [("n1", 5)]
    body := [lam "f" ["x"] [decl "m" (v "x"), lam "h" [] [.ret (v "m" * i 10 + v "n1")], decl "first" (.call "h" []), .assign "m" (v "m" + i 3), .ret (v "first" * i 100 + .call "h" [])],
      show' "f" [1], show' "f" [2]] },
  { name := "nested_global", globals := [("g_unit", 9)]
    body := [lam "f" ["x"] [lam "h" ["y"] [.ret (v "y" * v "g_unit")], .ret (.call "h" [v "x" + i 1])], show' "f" [1], .assign "g_unit" (i 100), show' "f" [1]] },
  -- 即時の呼び出し
  { name := "immediate", params := [("n1", 7), ("n2", -3)]
    body := [decl "a" (.now ["x"] [.ret (v "x" + v "n1")] [i 1]), .say (v "a"),
      decl "b" (.now ["x", "y"] [decl "t" (v "x" * v "n2"), .ret (v "t" - v "y")] [v "a", v "n1"]), .say (v "b"), decl "c" (.now [] [.ret (v "a" * v "b")] []), .say (v "c")] },
  { name := "immediate_nested", params := [("n1", 7)]
    body := [lam "f" ["x"] [decl "t" (.now ["y"] [.ret (v "y" * v "n1" + v "x")] [v "x" + i 1]), .ret (v "t" + i 1)], show' "f" [2], .assign "n1" (i 100), show' "f" [3]] },
  -- 宣言の初期化でコピーした変数
  { name := "copied", params := [("n1", 7)]
    body := [decl "a" (v "n1"), lam "f" ["x"] [.ret (v "x" * i 10 + v "a")], .copy "h" "f", show' "h" [1], .assign "a" (i 8), .copy "k" "h", show' "f" [2], show' "h" [3], show' "k" [4]] },
  -- キャプチャしないラムダのキャプチャ
  { name := "captured_plain_lambda", params := [("n1", 7)]
    body := [lam "f" ["x"] [.ret (v "x" * i 3)], lam "h" ["y"] [.ret (.call "f" [v "y"] + v "n1")], lam "k" ["z"] [.ret (.call "f" [.call "f" [v "z"]])], show' "h" [2], show' "k" [5]] }]

/-- コンパイルエラーになる並び（1つのプログラムに、違う名前の違反を並べる） -/
def badRules : List Script := [
  { name := "assign", globals := [("g_total", 1)], params := [("n1", 1)]
    body := [decl "a" (i 1), .bind "f1" true [] [.assign "a" (i 42)], .bind "f2" true [] [.assign "n1" (i 42)], .bind "f3" true [] [.assign "g_total" (i 42)],
      decl "b" (i 2), .bind "f4" true [] [.bind "f5" true [] [.assign "b" (i 3)], .invoke (.call "f5" [])], decl "c" (i 3), lam "f6" ["x"] [.branch (v "x") (i 1) [.assign "c" (v "x")] [], .ret (v "x")]] },
  { name := "redeclare", params := [("n1", 1)]
    body := [decl "a" (i 1), lam "f1" ["a"] [.ret (v "a" * i 2)], lam "f2" ["n1"] [.ret (v "n1")], decl "b" (i 2), lam "f3" ["x"] [decl "b" (v "x"), .ret (v "b")],
      lam "f4" ["q"] [lam "f5" ["q"] [.ret (v "q")], .ret (.call "f5" [v "q"])]] },
  { name := "capture_closure", params := [("n1", 1)]
    body := [lam "f1" ["x"] [.ret (v "x" + v "n1")], lam "h1" ["y"] [.ret (.call "f1" [v "y"])], lam "f2" ["x"] [.ret (v "x" - v "n1")],
      lam "h2" ["y"] [lam "k" ["z"] [.ret (.call "f2" [v "z"])], .ret (.call "k" [v "y"])], .copy "f3" "f1", lam "h3" ["y"] [.ret (.call "f3" [v "y"])]] },
  { name := "rebind", params := [("n1", 2), ("n2", 3)]
    body := [lam "f1" ["x"] [.ret (v "x" * v "n1")], .rebind "f1" ["y"] [.ret (v "y" * v "n2")], lam "f2" ["x"] [.ret (v "x" * v "n1")], .rebind "f2" ["y"] [.ret (v "y" + i 1)],
      .copy "f3" "f1", .rebind "f3" ["y"] [.ret (v "y")]] }]
end

/-! ## 疑似乱数の並び -/

/-- 種から作る並びの途中の状態 -/
structure Making where
  /-- 残りの乱数 -/
  rs : List Nat
  /-- 使った名前の数 -/
  next : Nat := 0

/-- 乱数を1つ取り出す（`n` より小さい数） -/
def pick (n : Nat) : StateM Making Nat := modifyGet fun m => ((m.rs.headD 0) % n, { m with rs := m.rs.drop 1 })

/-- 新しい名前 -/
def fresh (pre : String) : StateM Making String := modifyGet fun m => (s!"{pre}{m.next}", { m with next := m.next + 1 })

/-- 変数を使う式 -/
def makeExpr (depth : Nat) (vars : List String) : StateM Making Expr := do
  match depth with
  | 0 => if (← pick 4) == 0 then return .lit ((← pick 19 : Nat) - 9 : Int) else return .var (vars.getD (← pick vars.length) "")
  | d + 1 =>
    let a ← makeExpr d vars
    let b ← makeExpr d vars
    return .bin ([Op.add, .sub, .add, .mul].getD (← pick 4) .add) a b

/-- ラムダの仮引数と本体（`plain` は、キャプチャしてよいラムダの名前） -/
def makeLambda (depth : Nat) (vars plain : List String) : StateM Making (List String × List Stmt) := do
  let params := [← fresh "x", ← fresh "x"].take ((← pick 2) + 1)
  let t ← fresh "t"
  let own := params ++ vars
  let first := Stmt.declare .int t (← makeExpr 1 own)
  let more ← match depth with
    | 0 => pure []
    | d + 1 => do
      let f ← fresh "f"
      let u ← fresh "t"
      let (ps, body) ← makeLambda d (t :: own) plain
      pure [Stmt.bind f false ps body, .assign t (← makeExpr 1 (t :: own)), .declare .int u (.call f (← ps.mapM fun _ => makeExpr 0 (t :: own))), .assign t (.bin .sub (.var t) (.var u))]
  let result ← makeExpr 1 (t :: own)
  let result ← match plain with
    | [] => pure result
    | f :: _ => if (← pick 2) == 0 then pure result else pure (.bin .add result (.call f [← makeExpr 0 (t :: own)]))
  return (params, [first] ++ more ++ [.ret result])

/-- 並び1つ（3つの変数と3つのラムダを宣言し、代入と呼び出しを交互に行う） -/
def makeScript : StateM Making (List Stmt) := do
  let vars := ["n1", "n2", "g_seed", "a", "b"]
  let start := [Stmt.declare .int "a" (← makeExpr 1 (vars.take 3)), .declare .int "b" (← makeExpr 1 (vars.take 4)), .bind "simple" false ["x"] [.ret (.bin .sub (.lit (← pick 9)) (.var "x"))]]
  let mut body := start
  let mut fs : List (String × Nat) := []
  for k in [0, 1, 0] do
    let f ← fresh "f"
    let (ps, b) ← makeLambda k vars ["simple"]
    body := body ++ [.bind f false ps b]
    fs := fs ++ [(f, ps.length)]
    for _ in [0, 1] do
      let (h, n) := fs.getD (← pick fs.length) ("", 0)
      body := body ++ [.say (.call h (← (List.range n).mapM fun _ => makeExpr 0 vars)), .assign (vars.getD (← pick 5) "") (← makeExpr 1 vars)]
  for (h, n) in fs do
    body := body ++ [.say (.call h (← (List.range n).mapM fun _ => makeExpr 0 vars))]
  return body

/-- 種から作る並び（規定しない動作の無いものを `count` 個） -/
def randomScripts (seed count : Nat) : List Script :=
  let tries := (List.range (count * 3)).filterMap fun k =>
    let body := (makeScript.run { rs := randoms (seed * 1009 + k * 7919) 400 }).1
    let s : Script := { name := s!"{k}", globals := [(s!"g_seed", (k : Int) * 3 - 20)], params := [("n1", (k : Int) + 2), ("n2", -(k : Int) - 5)], body }
    if s.lines.isSome then some s else none
  (tries.take count).zipIdx.map fun (s, k) => { s with name := toString (k + 1) }

/-- 種から作る検査（グローバル変数は、検査ごとに違う名前にする） -/
def randomCases (level : Level) (seed : Nat) : List ExecCase :=
  (randomScripts seed (if level == .full then 60 else 16)).map fun s =>
    let c := s.runCase "random_"
    let own := fun (l : String) => l.replace "g_seed" s!"g_seed_{s.name}"
    { c with decls := c.decls.map own, body := c.body.map own }

/-- 規則の検査 -/
def ruleCases : List ExecCase := rules.map (·.runCase "rule_")

-- 規則の並びは、規定しない動作もコンパイルエラーも含まない
#guard rules.all fun s => s.lines.isSome
-- コンパイルエラーの並びは、`diagnose` が違反を見つける
#guard badRules.all fun s => (diagnose ((s.globals ++ s.params).map (·.1)) s.body).length ≥ 3
-- 種から作る並びは、求めた数だけできる
#guard (randomScripts 1 16).length == 16 && (randomScripts 7 60).length == 60

end CmVerify.Items.Cm.Call05
