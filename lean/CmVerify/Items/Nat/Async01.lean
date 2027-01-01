import CmVerify.Backend.Native.Exec
import CmVerify.Gen.Basic
import CmVerify.Item
import CmVerify.Items.Nat.Async01.Accepted
import CmVerify.Items.Nat.Async01.Refused

/-!
# NAT-ASYNC-01: `async` と `await` の拒否

`async` の関数か `await` の式を使うプログラムを、`cm compile` が、どの最適化レベルでも、出力先を理由にした診断で拒否することを確かめる。
あわせて、`async` と `await` を使わないプログラムを、拒否しないことを確かめる。
検証項目の説明は `docs/design/v0.18.0/lean-items/nat-async-01.md` にある。

方法は、道具を使う検査だけである。

1. プログラムごとのフォルダで `cm compile` を動かし、終わり方を分ける（`classify`）
   - 前の実行ファイルは、コンパイルの前に消す
2. 終わり方を、プログラムごとの期待（`Want`）と比べる（`judge`）
   - 受理するはずのプログラムだけ、実行ファイルを動かして、出力と終了コードも比べる

診断は、出力のエラーの行（行の初めが `error:` などの行）だけから探す。
同じ文面が、警告や、字下げした続きの行に出ても、拒否したことにはしない。
-/

namespace CmVerify.Items.Nat.Async01

open CmVerify.Backend CmVerify.Backend.Native CmVerify.Report

/-- `async` と `await` を、出力先を理由に拒否する診断の文面 -/
def message : String := "async/await is only supported on the JS target"

/-- `cm compile` の終わり方 -/
inductive Outcome where
  /-- 終了コード `0` で終わり、実行ファイルを作った -/
  | accepted
  /-- `async` と `await` の診断だけを出して止まった -/
  | refused
  /-- 位置の付いた、別の診断を出して止まった（構文エラーと、型検査のエラー） -/
  | located (line : String)
  /-- それ以外（別の失敗、異常終了、時間切れなど） -/
  | broken (why : String)
  deriving Inhabited, BEq, Repr

/-- エラーの行かどうか（行の初めで決める。リンカなどの外部の道具の行も含める） -/
def isError (line : String) : Bool :=
  ["error:", "error[", "syntax error:", "internal error", "Error:"].any (line.startsWith ·) || Str.hasSub line ": error:"

/-- `async` と `await` の診断の行かどうか -/
def isMessage (line : String) : Bool :=
  (line.startsWith "error:" || line.startsWith "error[") && Str.hasSub line message

/-- 位置の付いた診断かどうか（構文エラーは行の中に、型検査のエラーは続きの行に、位置を書く） -/
def isLocated (output : String) : Bool :=
  let lines := output.splitOn "\n"
  !internalFailures.any (Str.hasSub output ·) &&
    (lines.any (fun l => l.startsWith "syntax error: " && Str.hasSub l ".cm:") ||
      (lines.any (·.startsWith "error: ") && lines.any fun l => (Str.trim l).startsWith "--> "))

/-- コンパイルの結果を分ける（`exe` は、実行ファイルがあるかどうか） -/
def classify (c : ProcOut) (exe : Bool) : Outcome :=
  let output := c.stderr ++ c.stdout
  let errors := (output.splitOn "\n").filter isError
  match c.code with
  | none => .broken s!"コンパイルが{c.halt.text}"
  | some 0 => if exe then .accepted else .broken s!"コンパイルは成功を返したが、実行ファイルが無い: {firstLines output}"
  | some k =>
    if k ≥ 128 then .broken s!"コンパイラが異常終了した（終了コード {showCode c.code}）: {firstLines output}"
    else if exe then .broken s!"コンパイルは失敗したが、実行ファイルがある: {firstLines output}"
    else if !errors.isEmpty && errors.all isMessage then .refused
    else if errors.any isMessage then .broken s!"`async` と `await` の診断のほかに、別のエラーがある: {firstLines ("\n".intercalate errors)}"
    else if isLocated output then .located (firstLines output 1)
    else .broken s!"別の理由で失敗した（終了コード {k}）: {firstLines output}"

/-- 実行の結果が、期待と違えば、その理由を返す -/
def misbehaves (lines : List String) (r : Option ProcOut) : Option String :=
  match r with
  | none => some "実行ファイルを動かしていない"
  | some r =>
    if r.halted then some s!"実行が{r.halt.text}"
    else if r.code != some 0 then some s!"実行の終了コードが違う（期待 0、実際 {showCode r.code}）: {firstLines r.stderr}"
    else if r.stdout != String.join (lines.map (· ++ "\n")) then some s!"出力が違う（期待 {repr lines}、実際 {repr r.stdout}）"
    else none

/-- 終わり方を、期待と比べる（`r` は、受理するはずのプログラムを動かした結果） -/
def judge (want : Want) (o : Outcome) (r : Option ProcOut := none) : Except String String :=
  match want, o with
  | _, .broken why => .error why
  | .refuse, .refused | .stop, .refused => .ok s!"「{message}」の診断で拒否し、実行ファイルを作らなかった"
  | .stop, .located line => .ok s!"位置の付いた診断で拒否し、実行ファイルを作らなかった: {line}"
  | .refuse, .located line => .error s!"`async` と `await` の診断ではなく、別の診断で止まった: {line}"
  | .refuse, .accepted => .error "`async` か `await` を使うプログラムが、診断なしに受理された"
  | .stop, .accepted => .error "`async` か `await` を書けない所に書いたプログラムが、診断なしに受理された"
  | .runs _, .refused => .error s!"`async` も `await` も使わないプログラムが、「{message}」の診断で拒否された"
  | .runs _, .located line => .error s!"正しいプログラムが拒否された: {line}"
  | .runs lines, .accepted => match misbehaves lines r with
    | some why => .error why
    | none => .ok "受理し、期待どおりに動いた"

/-- 1つのプログラムを、1つの最適化レベルで確かめる -/
def attempt (ctx : ToolCtx) (p : Program) (opt : Nat) : IO (Except String String) := do
  let dir := ctx.work / s!"O{opt}" / p.tag
  IO.FS.createDirAll dir
  for (name, text) in ("main.cm", p.source) :: p.files do IO.FS.writeFile (dir / name) text
  let exe := dir / "program"
  if ← exe.pathExists then IO.FS.removeFile exe
  let c ← run ctx.cm #["compile", s!"-O{opt}", "-o", "program", "main.cm"] (cwd := some dir) (env := cleanEnv)
  let o := classify c (← exe.pathExists)
  let r ← match p.want, o with
    | .runs _, .accepted => do
      let (cmd, args) := boundedStack exe.toString
      some <$> run cmd args (timeoutMs := 20000) (env := cleanEnv)
    | _, _ => pure none
  return judge p.want o r

/-- 確かめる、全てのプログラム -/
def programs : List Program := refused ++ accepted

def itemId : String := "NAT-ASYNC-01"

def check (ctx : ToolCtx) : IO (List Row) :=
  parMap ctx.jobs (programs.flatMap fun p => ctx.opts.map (p, ·)) fun (p, opt) => do
    return match ← attempt ctx p opt with
      | .ok proof => { item := itemId, case := p.tag, opt, method := .tool, outcome := .pass, detail := proof }
      | .error why => { item := itemId, case := p.tag, opt, method := .tool, outcome := .fail, detail := why }

/-! ## 誤りを検出できることの確認 -/

/-- 終わったコマンドの結果 -/
def ended (code : UInt32) (stderr : String) (stdout : String := "") : ProcOut := { code := some code, stdout, stderr }

/-- 今の診断の出力 -/
def sample : String := s!"error: {message}\n  async function detected: soon\nhint: specify the JS target with --target=js\n"

/-- 構文エラーの出力 -/
def syntaxSample : String := "syntax error: main.cm:3:7: Expected type\n   3 | async static int late() {\n     |       ^\n"

/-- 型のエラーの出力 -/
def typeSample : String := "error: Type mismatch in variable declaration 'x': expected 'int', got 'string'\n   --> main.cm:4:9\n"

/-- リンクエラーの出力 -/
def linkSample : String := "clang++: error: linker command failed with exit code 1 (use -v to see invocation)\nLLVM code generation error: Linking failed\n"

/-- 判定が失敗になるかどうか -/
def fails (want : Want) (c : ProcOut) (exe : Bool) (r : Option ProcOut := none) : Bool :=
  match judge want (classify c exe) r with | .error _ => true | .ok _ => false

def negatives (_ : ToolCtx) : IO (List Negative) := do
  let mk (name why : String) (detected : Bool) : Negative := { name, why, detected, detail := if detected then "想定どおりに判定した" else "想定と違う判定になった" }
  let runs : Want := .runs ["6"]
  return [
    mk "right" "正しい3つの終わり方（診断での拒否、構文エラーでもよい形の構文エラー、受理と正しい動作）を、成功と判定する"
      (!fails .refuse (ended 1 sample) false && !fails .stop (ended 1 syntaxSample) false && !fails runs (ended 0 "") true (some (ended 0 "" "6\n"))),
    mk "accepted" "拒否するはずのプログラムを受理する" (fails .refuse (ended 0 "") true && fails .stop (ended 0 "") true),
    mk "warning" "診断を出すが、終了コード0で終わり、実行ファイルを作る" (fails .refuse (ended 0 sample) true),
    mk "success-code" "診断を出して実行ファイルを作らないが、終了コード0で終わる" (fails .refuse (ended 0 sample) false),
    mk "left-over" "診断を出して止まるが、実行ファイルが残る" (fails .refuse (ended 1 sample) true),
    mk "syntax-error" "構文エラーで止まる" (fails .refuse (ended 1 syntaxSample) false),
    mk "type-error" "型のエラーで止まる" (fails .refuse (ended 1 typeSample) false),
    mk "link-error" "リンクエラーで止まる" (fails .refuse (ended 1 linkSample) false && fails .stop (ended 1 linkSample) false),
    mk "mixed" "診断のほかに、別のエラーも出す" (fails .refuse (ended 1 (sample ++ linkSample)) false),
    mk "not-error-line" "診断の文面が、警告と、字下げした続きの行にだけある" (fails .refuse (ended 1 s!"warning: {message}\n  error: {message}\n") false),
    mk "silent" "何も出力せずに、終了コード1で止まる" (fails .refuse (ended 1 "") false && fails .stop (ended 1 "") false),
    mk "signal" "診断を出した後に、シグナルで止まる" (fails .refuse (ended 139 sample) false && fails .stop (ended 134 syntaxSample) false),
    mk "endless" "コンパイルが終わらない" (fails .refuse { code := none, stdout := "", stderr := sample } false),
    mk "too-strict" "`async` を使わないプログラムを、診断で拒否する" (fails runs (ended 1 sample) false),
    mk "wrong-output" "受理したプログラムの出力が違う" (fails runs (ended 0 "") true (some (ended 0 "" "7\n"))),
    mk "wrong-code" "受理したプログラムが、0でない終了コードで終わる" (fails runs (ended 0 "") true (some (ended 3 "" "6\n")))]

/-- 検証項目（`minCases` は、1つの最適化レベルの行の数） -/
def item : Item := { id := itemId, minCases := 229, tool := some check, negative := some negatives }

/-! ## 判定と、プログラムの一覧の確認 -/

#guard classify (ended 1 sample) false == .refused
#guard classify (ended 127 sample) false == .refused
#guard classify (ended 0 "") true == .accepted
#guard classify (ended 1 syntaxSample) false == .located "syntax error: main.cm:3:7: Expected type"
#guard classify (ended 1 typeSample) false matches .located _
#guard [linkSample, "", "  " ++ sample, s!"warning: {message}\n"].all fun s => classify (ended 1 s) false matches .broken _
#guard classify (ended 128 sample) false matches .broken _
-- 警告の行は、診断と一緒に出てもよい
#guard classify (ended 1 ("warning: unused variable 'x'\n" ++ sample)) false == .refused

#guard programs.length == item.minCases
#guard (Gen.dedup (programs.map (·.tag))).length == programs.length
-- 拒否するはずのプログラムは、どれも `async` か `await` を予約語として含み、受理するはずの普通のプログラムは、つづりも含まない
#guard refused.all fun p => (p.source :: p.files.map (·.2)).any fun s => Str.hasSub s "async " || Str.hasSub s "await "
#guard plain.all fun p => !Str.hasSub p.source "async" && !Str.hasSub p.source "await"
#guard (words ++ removed).all fun p => Str.hasSub p.source "async" || Str.hasSub p.source "await"
#guard refused.all (!·.want matches .runs _) && accepted.all (·.want matches .runs _)

end CmVerify.Items.Nat.Async01
