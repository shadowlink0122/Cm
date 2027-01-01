import CmVerify.Backend.Native
import CmVerify.Gen.Basic
import CmVerify.Item
import CmVerify.Items.Nat.Loop02.Programs

/-!
# NAT-LOOP-02: 無限ループの診断のヒント

「Infinite loop risk detected」の診断で拒否されたとき、診断のヒントに従うと、同じプログラムが動くことを確かめる。
検証項目の説明は `docs/design/v0.18.0/lean-items/nat-loop-02.md` にある。

方法は、道具を使う検査だけである。

- `level_<プログラム>`: 拒否されたら、ヒントが勧める最適化レベルの全てで、コンパイルし直して動かす
- `advice_<書き方>`: ヒントが勧める書き方のプログラムが、どの最適化レベルでも動く
-/

namespace CmVerify.Items.Nat.Loop02

open CmVerify.Backend CmVerify.Backend.Native CmVerify.Report

/-- コンパイルして動かした結果 -/
inductive Outcome where
  /-- 期待どおりに動いた -/
  | works
  /-- 無限ループの診断で拒否された（`hints` は、勧められた最適化レベル） -/
  | refused (hints : List Nat)
  /-- 別の理由で失敗した -/
  | broken (why : String)
  deriving Inhabited, BEq, Repr

/-- 診断を見分ける文面 -/
def risk : String := "Infinite loop risk detected"

/-- ヒントの行が勧める最適化レベル（`-O1` の形のもの） -/
def hintsOf (output : String) : List Nat :=
  Gen.dedup <| ((output.splitOn "\n").filter (Str.hasSub · "Hint:")).flatMap fun line =>
    ((line.splitOn "-O").drop 1).filterMap fun rest => match rest.toList.head? with
      | some c => if c.isDigit then some (c.toNat - '0'.toNat) else none
      | none => none

/-- 結果を分ける -/
def classify (p : Program) (o : RunOut) : Outcome :=
  match o.compileError with
  | none =>
    if o.run.code == some (UInt32.ofNat p.code) && o.run.stdout == String.join (p.lines.map (· ++ "\n")) then .works
    else .broken s!"コンパイルはできたが、動作が違う（終了コード {o.run.code.map toString |>.getD "時間切れ"}）: {firstLines (o.run.stdout ++ o.run.stderr)}"
  | some why =>
    if (o.compileCode.map fun c => 0 < c && c < 128) == some true && Str.hasSub o.compileOutput risk then .refused (hintsOf o.compileOutput)
    else .broken why

/-- ヒントに従った結果を判定する（`tried` は、試した最適化レベルと、その結果） -/
def judge (first : Outcome) (tried : List (Nat × Outcome)) : Except String String :=
  match first with
  | .works => .ok "診断は出ず、期待どおりに動いた（ヒントに従う必要が無い）"
  | .broken why => .error why
  | .refused [] => .error "診断で拒否されたが、従えるヒントが無い"
  | .refused hints =>
    let bad := hints.filterMap fun l => match tried.lookup l with
      | some .works => none
      | some (.refused _) => some s!"ヒントの `-O{l}` に従っても、同じ診断で拒否される"
      | some (.broken why) => some s!"ヒントの `-O{l}` に従うと、{why}"
      | none => some s!"ヒントの `-O{l}` を試していない"
    if bad.isEmpty then .ok s!"診断で拒否されたが、ヒントの {"、".intercalate (hints.map (s!"`-O{·}`"))} に従うと、期待どおりに動いた" else .error ("、".intercalate bad)

def itemId : String := "NAT-LOOP-02"

def row (opt : Nat) (name : String) (verdict : Except String String) : Row :=
  match verdict with
  | .ok proof => { item := itemId, case := name, opt, method := .tool, outcome := .pass, detail := proof }
  | .error why => { item := itemId, case := name, opt, method := .tool, outcome := .fail, detail := why }

/-- 1つの最適化レベルで動かす -/
def attempt (ctx : ToolCtx) (p : Program) (opt : Nat) : IO Outcome := do
  return classify p (← compileRun { cm := ctx.cm, dir := ctx.work / s!"O{opt}", opt } p.tag p.source)

/-- 1つのプログラムを、全ての最適化レベルで確かめる（同じレベルは1回だけ動かす） -/
def follow (ctx : ToolCtx) (p : Program) : IO (List Row) := do
  let mut seen : List (Nat × Outcome) := []
  for opt in ctx.opts do seen := seen ++ [(opt, ← attempt ctx p opt)]
  let asked := Gen.dedup (seen.flatMap fun (_, o) => match o with | .refused hints => hints | _ => [])
  for l in asked do
    if (seen.lookup l).isNone then seen := seen ++ [(l, ← attempt ctx p l)]
  return ctx.opts.map fun opt => row opt s!"level_{p.tag}" (judge ((seen.lookup opt).getD default) seen)

/-- ヒントが勧める書き方のプログラムを確かめる -/
def advice (ctx : ToolCtx) (p : Program) : IO (List Row) :=
  ctx.opts.mapM fun opt => do
    return row opt s!"advice_{p.tag}" <| match ← attempt ctx p opt with
      | .works => .ok "勧められた書き方のプログラムが、期待どおりに動いた"
      | .refused _ => .error "勧められた書き方に変えても、同じ診断で拒否される"
      | .broken why => .error why

def check (ctx : ToolCtx) : IO (List Row) := do
  let levels ← parMap ctx.jobs programs (follow ctx)
  let written ← parMap ctx.jobs advised (advice ctx)
  return (levels ++ written).flatten

/-! ## 誤りを検出できることの確認 -/

/-- 今の診断の文面 -/
def sample : String := "Error: Infinite loop risk detected\nHint: Try -O1 or -O0 option\nHint: If this loop polls a flag shared with another thread, plain variables are hoisted as loop-invariant by the optimizer.\nLLVM code generation error: Failed to generate object file\n"

def failed (output : String) (code : UInt32 := 1) : RunOut := { compileError := some "コンパイルできない", compileCode := some code, compileOutput := output, run := default }

def ran (stdout : String) (code : UInt32) : RunOut := { compileError := none, run := { code := some code, stdout, stderr := "" } }

def negatives (_ : ToolCtx) : IO (List Negative) := do
  let p : Program := { tag := "sample", source := "", lines := ["6"] }
  let first := classify p (failed sample)
  let wrong (tried : List (Nat × Outcome)) : Bool := match judge first tried with | .error _ => true | .ok _ => false
  let bad (o : Outcome) : Bool := match judge o [] with | .error _ => true | .ok _ => false
  let mk (name why : String) (detected : Bool) : Negative := { name, why, detected, detail := if detected then "想定どおりに判定した" else "想定と違う判定になった" }
  return [
    mk "hints" "ヒントの行から、勧められた最適化レベルを読む" (first == .refused [1, 0] && !wrong [(1, .works), (0, .works)]),
    mk "same-error" "勧められた2つのレベルの片方で、同じ診断が出る" (wrong [(1, .refused [1, 0]), (0, .works)] && wrong [(1, .works), (0, .refused [1, 0])]),
    mk "wrong-output" "勧められたレベルで動かすと、出力が違う" (wrong [(1, classify p (ran "7\n" 0)), (0, .works)]),
    mk "wrong-code" "勧められたレベルで動かすと、終了コードが違う" (wrong [(1, .works), (0, classify p (ran "6\n" 3))]),
    mk "no-hint" "診断にヒントの行が無い" (bad (classify p (failed "Error: Infinite loop risk detected\n"))),
    mk "other-error" "別の診断で失敗する" (bad (classify p (failed "error: type mismatch\nHint: Try -O1 or -O0 option\n"))),
    mk "crash" "コンパイラが、診断を出した後に異常終了する" (bad (classify p (failed sample 139)))]

/-- 検証項目（`minCases` は、1つの最適化レベルの行の数） -/
def item : Item := { id := itemId, minCases := 13, tool := some check, negative := some negatives }

#guard programs.length + advised.length == item.minCases
#guard (Gen.dedup ((programs ++ advised).map (·.tag))).length == programs.length + advised.length

end CmVerify.Items.Nat.Loop02
