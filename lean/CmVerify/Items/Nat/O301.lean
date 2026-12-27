import CmVerify.Backend.Native
import CmVerify.Gen.Basic
import CmVerify.Item
import CmVerify.Items.Nat.O301.Forms
import CmVerify.Items.Nat.O301.Skips

/-!
# NAT-O3-01: 不正な命令で止まらないこと

`-O3` でも、仕様どおりのプログラムが、不正な命令（SIGILL）で止まらないことを確かめる。
検証項目の説明は `docs/design/v0.18.0/lean-items/nat-o3-01.md` にある。

方法は、次の2つである。

- 道具を使う検査: `tests/` の `.skip` から、機械の種類を限ってnativeでスキップされているテストを探し、`cm compile` して動かして、`.expect` と比べる（スキップが無くなれば、検査も無くなる）
- 実行の照合: スキップされていたテストと同じ形のプログラム（`Forms.lean`）を動かして、期待する出力と比べる
-/

namespace CmVerify.Items.Nat.O301

open CmVerify.Backend CmVerify.Backend.Native CmVerify.Report

def itemId : String := "NAT-O3-01"

def row (opt : Nat) (name : String) (verdict : Except String String) : Row :=
  match verdict with
  | .ok proof => { item := itemId, case := name, opt, method := .tool, outcome := .pass, detail := proof }
  | .error why => { item := itemId, case := name, opt, method := .tool, outcome := .fail, detail := why }

/-- コンパイルと実行の結果を、期待する出力と比べる（`run` は、実行ファイルがあるときだけある） -/
def judge (expect : String) (compile : ProcOut) (run : Option ProcOut) : Except String String :=
  match compile.code, run with
  | none, _ => .error "コンパイルが終わらない"
  | some 0, none => .error "コンパイルは成功を返したが、実行ファイルが無い"
  | some 0, some r =>
    match r.code with
    | none => .error "実行が終わらない"
    -- シグナルで止まったときの終了コードは、128とシグナルの番号の和になる（SIGILLは4）
    | some 132 => .error "不正な命令で止まった（SIGILL）"
    | some 0 => if r.stdout == expect then .ok s!"期待どおりの {(expect.splitOn "\n").length - 1} 行を出力した" else .error s!"出力が違う: {firstLines r.stdout}"
    | some k => .error s!"終了コードが 0 ではなく {k} である: {firstLines (r.stderr ++ r.stdout)}"
  | some k, _ => .error s!"コンパイルできない（終了コード {k}）: {firstLines (compile.stderr ++ compile.stdout)}"

/-- テストのフォルダ（`lean/` からの相対パス） -/
def testsFolder : System.FilePath := ".." / "tests"

/-- 機械の種類を限ってスキップされているテスト（`.skip` のファイルの数と、テストの `.cm` のパス） -/
def skippedTests : IO (Nat × List System.FilePath) := do
  if !(← testsFolder.pathExists) then return (0, [])
  let files := (← testsFolder.walkDir).toList.filter fun p => p.toString.endsWith ".skip"
  let named := files.filter fun p => p.fileName != some ".skip"
  let hit ← named.filterM fun p => return (conditionsOf (← IO.FS.readFile p)).any (·.limited)
  return (files.length, (hit.map fun p => p.withExtension "cm").mergeSort fun a b => a.toString ≤ b.toString)

def perform (ctx : ToolCtx) (test : System.FilePath) (opt : Nat) : IO Row := do
  let name := test.fileStem.getD ""
  let dir := ctx.work / s!"O{opt}"
  let exe := dir / name
  if ← exe.pathExists then IO.FS.removeFile exe
  let c ← run ctx.cm #["compile", s!"-O{opt}", "-o", exe.toString, test.toString] (timeoutMs := 120000) (env := cleanEnv)
  let r ← if ← exe.pathExists then some <$> run exe.toString #[] (timeoutMs := 20000) (env := cleanEnv) else pure none
  return row opt s!"skipped_{name}" (judge (← IO.FS.readFile (test.withExtension "expect")) c r)

def check (ctx : ToolCtx) : IO (List Row) := do
  let (count, tests) ← skippedTests
  let found := ctx.opts.map fun opt => row opt "skip_files" (if count == 0 then .error s!"`{testsFolder}` に、`.skip` のファイルが無い" else .ok s!"`.skip` の {count} 個のファイルのうち、機械の種類を限ってnativeのテストをスキップするものは {tests.length} 個である")
  for opt in ctx.opts do IO.FS.createDirAll (ctx.work / s!"O{opt}")
  return found ++ (← parMap ctx.jobs (tests.flatMap fun t => ctx.opts.map (t, ·)) fun (t, opt) => perform ctx t opt)

/-! ## 誤りを検出できることの確認 -/

def negatives (_ : ToolCtx) : IO (List Negative) := do
  let mk (name why : String) (detected : Bool) : Negative := { name, why, detected, detail := if detected then "想定どおりに判定した" else "想定と違う判定になった" }
  let ended (code : Option UInt32) (stdout : String := "") : ProcOut := { code, stdout, stderr := "" }
  let bad (compile : ProcOut) (run : Option ProcOut) : Bool := match judge "a\nb\n" compile run with | .error _ => true | .ok _ => false
  let fine := ended (some 0)
  return [
    mk "right" "期待どおりの出力で終わった" (!bad fine (some (ended (some 0) "a\nb\n"))),
    mk "illegal" "不正な命令で止まった" (bad fine (some (ended (some 132) "a\nb\n"))),
    mk "code" "出力は正しいが、終了コードが違う" (bad fine (some (ended (some 1) "a\nb\n"))),
    mk "output" "出力の途中で終わった" (bad fine (some (ended (some 0) "a\n"))),
    mk "hang" "実行が終わらない" (bad fine (some (ended none "a\nb\n"))),
    mk "refused" "コンパイルできない" (bad (ended (some 1)) none),
    mk "missing" "コンパイルは成功を返したが、実行ファイルが無い" (bad fine none)]

/-- 検証項目（`minCases` は、スキップされているテストが無くなっても残る検査の数） -/
def item : Item := { id := itemId, minCases := forms.length + 1, exec := fun _ _ => [{ name := "forms", cases := forms }], tool := some check, negative := some negatives }

#guard (Gen.dedup (forms.map (·.name))).length == forms.length
#guard item.minCases == 16

end CmVerify.Items.Nat.O301
