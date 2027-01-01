import CmVerify.Item
import CmVerify.Spec.EvalCount

/-!
# CM-FLOW-07 の検査の組み立て

検査は、文の形（`Shape`）と、文の中の穴に入れる副作用のある式（`Hole`）の組である。

- 穴に入れる式は、評価された回数が後から分かるもの（呼ばれた回数を数える関数、`i++` など）にする
- 穴ごとに、別の変数か、別の数え場所を使うので、期待する値は、穴を評価する順序によらない（`Spec.EvalCount.evalAll_perm`）
- 文の後で、文の結果と、全ての穴の評価の後の状態を出力する
- 穴を評価した順序は、値を規定しない行として出力する（全ての穴が1回ずつ現れることだけを確かめる）
-/

namespace CmVerify.Items.Cm.Flow07

open CmVerify.Spec.EvalCount

/-- 穴に入れる式の種類 -/
inductive Hole where
  /-- 呼ばれた回数を数える関数の呼び出し -/
  | call
  /-- 変数の後置の `++` -/
  | post
  /-- 変数の前置の `++` -/
  | pre
  /-- スライスの `pop()` -/
  | pop
  /-- 自分の状態を変えるメソッドの呼び出し -/
  | method
  /-- 数える関数の呼び出しを含む三項演算子 -/
  | cond
  deriving Repr, BEq, Inhabited

namespace Hole

def name : Hole → String
  | .call => "call" | .post => "post" | .pre => "pre" | .pop => "pop" | .method => "method" | .cond => "cond"

/-- 番号 `k` で最初の値が `v` の穴のために、文の前に置く宣言 -/
def setup (h : Hole) (k : Nat) (v : Int) : List String :=
  match h with
  | .call => []
  | .post => [s!"int i{k} = {v};"]
  | .pre => [s!"int i{k} = {v - 1};"]
  | .pop => [s!"int[] s{k} = [77, {v}];"]
  | .method => [s!"Ticker t{k} = Ticker \{ v: {v}, n: 0 };"]
  | .cond => [s!"bool c{k} = g_log == 0;"]

/-- 穴に入れる式 -/
def expr (h : Hole) (k : Nat) (v : Int) : String :=
  match h with
  | .call => s!"tick({k}, {v})"
  | .post => s!"i{k}++"
  | .pre => s!"++i{k}"
  | .pop => s!"s{k}.pop()"
  | .method => s!"t{k}.next()"
  | .cond => s!"(c{k} ? tick({k}, {v}) : 0)"

/-- 評価した後の状態を読む式 -/
def seen (h : Hole) (k : Nat) : String :=
  match h with
  | .call | .cond => s!"g_ticks[{k}]"
  | .post | .pre => s!"i{k}"
  | .pop => s!"s{k}.len()"
  | .method => s!"t{k}.n"

/-- 評価の回数ごとの、値と状態 -/
def effect (h : Hole) (v : Int) : Effect :=
  match h with
  | .call | .method | .cond => { value := fun _ => v, state := fun n => n }
  | .post => { value := fun n => v + n, state := fun n => v + n }
  | .pre => { value := fun n => v + n, state := fun n => v - 1 + n }
  | .pop => { value := fun n => if n = 0 then v else if n = 1 then 77 else 0, state := fun n => (2 - n : Nat) }

end Hole

/-- 回数を数える関数と、状態を変えるメソッドの宣言 -/
def tickDecls : List String := [
  "int[6] g_ticks = [0, 0, 0, 0, 0, 0];", "int g_log = 0;",
  "void clear_ticks() {\n    for (int i = 0; i < 6; i++) {\n        g_ticks[i] = 0;\n    }\n    g_log = 0;\n}",
  "int tick(int k, int v) {\n    g_ticks[k] = g_ticks[k] + 1;\n    g_log = g_log * 10 + k + 1;\n    return v;\n}",
  "struct Ticker { int v; int n; }", "impl Ticker {\n    int next() {\n        self.n = self.n + 1;\n        return self.v;\n    }\n}"]

/-- 穴の番号から、穴の値を返す関数 -/
abbrev Vals := Nat → Int

/-- 文の形（`@0`、`@1`、… が穴） -/
structure Shape where
  name : String
  /-- 穴の最初の評価の値 -/
  holes : List Int
  decls : List String := []
  /-- 穴の宣言より前に置く文 -/
  setup : List String := []
  body : List String
  /-- 本体が自分で出力する行 -/
  prints : Vals → List String := fun _ => []
  /-- 本体の後で出力する式と、その値（穴の値から求める） -/
  shown : Vals → List (String × String) := fun _ => []
  deriving Inhabited

/-- 番号 `1` から `n` までが、1回ずつ現れる並びかどうか -/
def eachOnce (n : Nat) (s : String) : Bool :=
  s.length == n && (List.range n).all fun k => s.contains (Char.ofNat (49 + k))

/-- 文の形の穴に、式を入れた検査 -/
def Shape.toCase (s : Shape) (h : Hole) : ExecCase :=
  let holes := s.holes.zipIdx
  let fill := fun (line : String) => holes.foldl (fun l (v, k) => l.replace s!"@{k}" (h.expr k v)) line
  let es := fun k => h.effect (s.holes.getD k 0)
  let run := evalOnce es s.holes.length
  let states := (List.range s.holes.length).map fun k => (h.seen k, toString ((es k).state (run.times k)))
  let line := fun (es : List (String × String)) => if es.isEmpty then [] else ["println(\"" ++ " ".intercalate (es.map fun e => "{" ++ e.1 ++ "}") ++ "\");"]
  let expected := fun (es : List (String × String)) (what : String) => if es.isEmpty then [] else [Line.exact (" ".intercalate (es.map (·.2))) what]
  let ordered := h == .call && s.holes.length > 1
  { name := s!"{s.name}_{h.name}", decls := tickDecls ++ s.decls
    body := ["clear_ticks();"] ++ s.setup ++ holes.flatMap (fun (v, k) => h.setup k v) ++ s.body.map fill ++ line (s.shown run.got) ++ line states ++ (if ordered then line [("g_log", "")] else [])
    expect := (s.prints run.got).map (Line.exact · "本体の出力") ++ expected (s.shown run.got) "文の結果" ++ expected states "評価した後の状態" ++
      if ordered then [Line.unspec "全ての穴が1回ずつ現れる並び" (eachOnce s.holes.length) "穴を評価した順序"] else [] }

#guard eachOnce 3 "213" && !eachOnce 3 "211" && !eachOnce 3 "2131" && !eachOnce 3 "21"

end CmVerify.Items.Cm.Flow07
