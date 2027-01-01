import CmVerify.Gen.Basic
import CmVerify.Items.Cm.Flow07.Globals.Order
import CmVerify.Items.Cm.Flow07.Writes
import CmVerify.Spec.EvalCount.Test

/-!
# CM-FLOW-07 実引数、添字、左辺の評価の回数と、グローバル変数の初期化の順序

式を1回書いたら1回だけ評価されることを、文の形（`Flow07/Values.lean` と `Flow07/Writes.lean`）と、
穴に入れる副作用のある式（`Flow07/Shape.lean`）の組で確かめる。

- 1つの式の中の評価の順序は規定しないので、順序によらない結果だけを比べる（`Spec/EvalCount.lean`）
- 全ての形を関数の呼び出しで確かめ、代表の形（`mainNames`）を、残りの種類の式でも確かめる
- グローバル変数の初期化子は、評価する時点（`Flow07/Globals.lean`）と、宣言の順に評価すること（`Flow07/Globals/Order.lean`）も確かめる
-/

namespace CmVerify.Items.Cm.Flow07

open CmVerify.Gen

/-- 全ての文の形 -/
def shapes : List Shape :=
  argShapes ++ recvShapes ++ readShapes ++ partShapes ++ makeShapes ++ withShapes ++ stmtShapes ++ writeShapes ++ compoundShapes ++ compoundRightShapes ++ stepShapes
/-- 穴が関数の中にある形 -/
def insideShapes : List Shape := returnShapes ++ selfShapes

/-- 全ての種類の穴で確かめる形 -/
def mainNames : List String := [
  "args_function", "args_method", "args_constructor", "args_struct", "args_unused",
  "recv_chain", "recv_element", "recv_element_update", "recv_pointer_update", "recv_option_unwrap",
  "read_array", "read_slice", "read_deref_call", "read_matrix", "read_field", "read_unused", "read_get_array", "read_get_slice", "part_slice", "part_substring",
  "make_binary", "make_struct", "make_interpolation", "make_ternary", "make_unused", "with_slice_first", "with_array_len", "with_push", "with_option_fallback",
  "stmt_if", "stmt_switch", "stmt_match", "stmt_for_start", "stmt_assign",
  "write_array", "write_slice", "write_deref_call", "write_matrix", "write_field", "write_call_index", "compound_array", "compound_slice", "compound_field", "compound_right_local",
  "step_array", "step_slice", "step_array_value", "step_field", "step_arrow"]

/-- 関数の呼び出しのほかの種類の穴 -/
def otherHoles : List Hole := [.post, .pre, .pop, .method, .cond]

/-- 1回だけ評価すると文書が書いている場所の、文書の例 -/
def exampleCases : List ExecCase :=
  let lines := fun (ls : List String) => ls.map (Line.exact · "文書の例")
  [ { name := "example_for_in", decls := ["int calls = 0;", "int[] make_slice() {\n    calls++;\n    int[] xs = [10, 20, 30];\n    return xs;\n}"]
      body := ["for (x in make_slice()) {", "    println(\"{x}\");", "}", "println(\"{calls}\");"], expect := lines ["10", "20", "30", "1"] },
    { name := "example_match", decls := ["int g_got = 0;", "Result<int, string> getv(int n) {\n    g_got++;\n    return Result::Ok(n);\n}"]
      body := ["int x = match (getv(21)) {", "    Result::Ok(v) => v,", "    Result::Err(e) => -1,", "};", "println(\"{x} {g_got}\");"], expect := lines ["21 1"] },
    { name := "example_global", decls := ["int g_counter = 0;", "int next_id() {\n    g_counter++;\n    return 100;\n}", "int g_id = next_id();"]
      body := ["int r = g_id + g_id;", "println(\"{r} {g_counter}\");"], expect := lines ["200 1"] } ]

/-- 検査を `n` 個ずつのまとまりに分ける -/
def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i + 1}", cases := (cs.drop (i * n)).take n }

/-- グローバル変数の初期化の検査（乱数で作るプログラムは、`count` 個） -/
def initBatches (count seed : Nat) : List Batch :=
  grouped "init" 12 initCases ++ grouped "init-order" 12 orderCases ++ grouped "init-random" 12 ((randomPrograms count seed).zipIdx.map fun (ps, i) => randomCase i ps) ++
  grouped "init-start" 1 startCases

def countBatches : List Batch :=
  let main := shapes.filter fun s => mainNames.contains s.name
  grouped "call" 16 (shapes.map (·.toCase .call)) ++ otherHoles.flatMap (fun h => grouped h.name 16 (main.map (·.toCase h))) ++
  grouped "inside" 16 (insideShapes.map (·.toCase .call) ++ exampleCases) ++ grouped "alone" 1 (getAlone.map (·.toCase .call))

def batches (level : Level) (seed : Nat) : List Batch := countBatches ++ initBatches (match level with | .quick => 24 | .full => 240) seed

def item : Item := { id := "CM-FLOW-07", minCases := 816, exec := batches }

#guard mainNames.all fun n => shapes.any (·.name == n)
#guard ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0 == item.minCases
#guard
  let names := (batches .full 1).flatMap (·.cases.map (·.name))
  (dedup names).length == names.length

end CmVerify.Items.Cm.Flow07
