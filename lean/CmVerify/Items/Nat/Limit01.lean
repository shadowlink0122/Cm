import CmVerify.Backend.Native
import CmVerify.Gen.Basic
import CmVerify.Item
import CmVerify.Items.Nat.Limit01.Programs

/-!
# NAT-LIMIT-01: 上限で止まるときの診断と終了コード

時間、出力の大きさ、複雑さの上限に達するプログラムを、`cm compile` に渡し、終わり方を確かめる。
検証項目の説明は `docs/design/v0.18.0/lean-items/nat-limit-01.md` にある。

方法は、道具を使う検査だけである。
終わり方を、次のように分ける。

- 書かれたとおりに動いた（終了コードと出力が、期待したものと同じ）
- 上限だと分かる診断を出して、1以上127以下の終了コードで止まり、実行ファイルを作らなかった
- 上のどちらでもない（誤り）
-/

namespace CmVerify.Items.Nat.Limit01

open CmVerify.Backend CmVerify.Backend.Native CmVerify.Report

/-- `cm compile` の終わり方 -/
inductive Outcome where
  /-- 書かれたとおりに動いた -/
  | works
  /-- 上限だと分かる診断を出して止まった -/
  | refused (line : String)
  /-- 止まったが、診断から上限だと分からない -/
  | unclear (line : String)
  /-- それ以外（動作が違う、異常終了、時間切れなど） -/
  | broken (why : String)
  deriving Inhabited, BEq, Repr

/-- 上限を表す一般の語（小文字で比べる） -/
def words : List String := ["limit", "exceed", "too many", "too deep", "too large", "too long", "timeout", "out of range", "maximum"]

/-- 出力の行のうち、診断の文ではないもの（リンカの警告と、`12 | int x;` の形のソースの抜粋） -/
def noise (line : String) : Bool :=
  let rest := (line.toList.dropWhile (· == ' ')).dropWhile Char.isDigit
  Str.hasSub line "ld: warning:" || (rest.take 2 == [' ', '|'] && line.any Char.isDigit)

/-- 診断を、パスを含む語を除いて、小文字にしたもの（フォルダの名前にある語を、診断の語と間違えない） -/
def message (output : String) : String :=
  (" ".intercalate (((output.splitOn "\n").filter (!noise ·)).flatMap fun l => (l.splitOn " ").filter (!Str.hasSub · "/"))).map Char.toLower

/-- 診断から、上限に達したことが分かるか -/
def explains (p : Program) (output : String) : Bool :=
  let m := message output
  !Str.hasSub m "internal error" && (if p.reason.isEmpty then words else p.reason.map (·.map Char.toLower)).any (Str.hasSub m ·)

/-- 報告に出す、診断の最初の行 -/
def headline (output : String) : String :=
  let lines := (output.splitOn "\n").filter fun l => !noise l && !l.trimAscii.toString.isEmpty
  let pick := lines.filter fun l => Str.hasSub (l.map Char.toLower) "error" || Str.hasSub l "エラー"
  firstLines ("\n".intercalate ((if pick.isEmpty then lines else pick).take 2))

/-- コンパイルと実行の結果を分ける（`exe` は実行ファイルがあるか、`r` は動かした結果） -/
def classify (p : Program) (c : ProcOut) (exe : Bool) (r : Option ProcOut) : Outcome :=
  let output := c.stderr ++ c.stdout
  match c.code, r with
  | none, _ => .broken "コンパイルが終わらない"
  | some 0, some r =>
    if r.code == some 0 && r.stdout == String.join (p.lines.map (· ++ "\n")) then .works
    else .broken s!"コンパイルは成功したが、動作が違う（終了コード {r.code.map toString |>.getD "時間切れ"}）: {firstLines (r.stdout ++ r.stderr)}"
  | some 0, none => .broken "コンパイルは成功を返したが、実行ファイルが無い"
  | some k, _ =>
    if k ≥ 128 then .broken s!"コンパイラが異常終了した（終了コード {k}）: {headline output}"
    else if exe then .broken s!"コンパイルは失敗したが、実行ファイルがある: {headline output}"
    else if explains p output then .refused (headline output)
    else .unclear (headline output)

/-- 終わり方を、期待と比べる -/
def judge (want : Want) (o : Outcome) : Except String String :=
  match o, want with
  | .works, .stop => .error "上限を超えるのに、診断なしに受理された"
  | .works, _ => .ok "書かれたとおりに動いた"
  | .refused line, .run => .error s!"受理されるはずのプログラムが拒否された: {line}"
  | .refused line, _ => .ok s!"診断を出して止まった: {line}"
  | .unclear line, _ => .error s!"診断から、上限に達したことが分からない: {if line.isEmpty then "（診断なし）" else line}"
  | .broken why, _ => .error why

/-- 1つのプログラムのコンパイルの時間の上限（ミリ秒）。これを超えたら、終わらないとみなす -/
def compileLimit : Nat := 40000

/-- 1つのプログラムを、1つの最適化レベルで動かす -/
def attempt (ctx : ToolCtx) (p : Program) (opt : Nat) : IO Outcome := do
  let cfg : ExecConfig := { cm := ctx.cm, dir := ctx.work / s!"O{opt}", opt, env := p.env, flags := p.flags }
  IO.FS.createDirAll cfg.dir
  let src := cfg.dir / s!"{p.tag}.cm"
  let exe := cfg.dir / p.tag
  IO.FS.writeFile src p.source
  if ← exe.pathExists then IO.FS.removeFile exe
  let c ← run cfg.cm (#["compile", s!"-O{opt}"] ++ p.flags.toArray ++ #["-o", exe.toString, src.toString]) (timeoutMs := compileLimit) (env := compileEnv cfg)
  let made ← exe.pathExists
  let r ← if c.code == some 0 && made then some <$> run exe.toString #[] (timeoutMs := cfg.timeoutMs) (env := cleanEnv) else pure none
  -- 大きいファイルを残さない（途中で止まったコンパイルは、書きかけのオブジェクトファイルを残す）
  for f in [exe, cfg.dir / s!"{p.tag}.o"] do
    if ← f.pathExists then IO.FS.removeFile f
  return classify p c made r

/--
作業を、`jobs` 個の流れで、空いたところから順に進める。
時間のかかるものを先に渡すと、全体の時間が、一番長いものの時間に近づく。
-/
def pool (jobs : Nat) (xs : List α) (f : α → IO β) : IO (List β) := do
  let queue ← IO.mkRef xs.zipIdx
  let worker : IO (List (Nat × β)) := do
    let mut done := []
    repeat
      match ← queue.modifyGet fun q => (q.head?, q.tail) with
      | none => break
      | some (x, i) => done := (i, ← f x) :: done
    return done
  let tasks ← (List.range (max jobs 1)).mapM fun _ => IO.asTask (prio := .dedicated) worker
  let mut all := []
  for t in tasks do
    all := all ++ (← IO.ofExcept (← IO.wait t))
  return (all.mergeSort fun a b => a.1 ≤ b.1).map (·.2)

def itemId : String := "NAT-LIMIT-01"

def check (ctx : ToolCtx) : IO (List Row) := do
  let jobs := (programs ()).flatMap fun p => ctx.opts.map (p, ·)
  pool ctx.jobs jobs fun (p, opt) => do
    return match judge p.want (← attempt ctx p opt) with
      | .ok proof => { item := itemId, case := p.tag, opt, method := .tool, outcome := .pass, detail := proof }
      | .error why => { item := itemId, case := p.tag, opt, method := .tool, outcome := .fail, detail := why }

/-! ## 誤りを検出できることの確認 -/

def negatives (_ : ToolCtx) : IO (List Negative) := do
  let p : Program := { tag := "sample", source := "", lines := ["6"] }
  let ended (code : UInt32) (stderr : String) : ProcOut := { code := some code, stdout := "", stderr }
  let ran (code : UInt32) (stdout : String) : Option ProcOut := some { code := some code, stdout, stderr := "" }
  let deep := "syntax error: /work/sample.cm:5:3500: recursion depth exceeded the limit (500)\n"
  let bad (want : Want) (o : Outcome) : Bool := match judge want o with | .error _ => true | .ok _ => false
  let good (o : Outcome) : Bool := !bad .either o
  let mk (name why : String) (detected : Bool) : Negative := { name, why, detected, detail := if detected then "想定どおりに判定した" else "想定と違う判定になった" }
  return [
    mk "accepted" "上限の診断と、書かれたとおりの動作を、どちらも成功と判定する" (good (classify p (ended 1 deep) false none) && good (classify p (ended 0 "") true (ran 0 "6\n"))),
    mk "silent-success" "上限に達したのに、終了コード0で、違う動作の実行ファイルを作る" (bad .either (classify p (ended 0 "") true (ran 0 "7\n"))),
    mk "no-executable" "終了コード0を返すが、実行ファイルを作らない" (bad .either (classify p (ended 0 deep) false none)),
    mk "no-message" "診断を出さずに、終了コード1で止まる" (bad .either (classify p (ended 1 "") false none)),
    mk "other-message" "上限と関係の無い診断を出す" (bad .either (classify p (ended 1 "syntax error: /work/sample.cm:9:1: Expected '}'\n") false none)),
    mk "path-word" "上限を表す語が、診断ではなくパスにだけある" (bad .either (classify p (ended 1 "syntax error: /limit/timeout.cm:9:1: Expected '}'\n") false none)),
    mk "internal" "内部エラーとして止まる" (bad .either (classify p (ended 1 "internal error (main): stoull: out of range\n") false none)),
    mk "signal" "診断を出した後に、シグナルで止まる" (bad .either (classify p (ended 138 deep) false none)),
    mk "endless" "コンパイルが終わらない" (bad .either (classify p { code := none, stdout := "", stderr := "" } false none)),
    mk "left-over" "診断を出して止まるが、実行ファイルが残る" (bad .either (classify p (ended 1 deep) true none)),
    mk "over-limit" "上限を超える指定を受理する" (bad .stop (classify p (ended 0 "") true (ran 0 "6\n"))),
    mk "too-strict" "上限に達しないプログラムを、上限の診断で拒否する" (bad .run (classify p (ended 1 deep) false none))]

/-- 検証項目（`minCases` は、1つの最適化レベルの行の数） -/
def item : Item := { id := itemId, minCases := 74, tool := some check, negative := some negatives }

#guard (programs ()).length == item.minCases
#guard (Gen.dedup ((programs ()).map (·.tag))).length == (programs ()).length
-- 診断に出るプログラムの断片を、診断の語と間違えない
#guard (programs ()).all fun p =>
  let ends := String.ofList ((p.source.toList.take 3000) ++ (p.source.toList.reverse.take 1000).reverse)
  (words ++ endless).all (!Str.hasSub (ends.map Char.toLower) ·)
#guard noise "  12 | int limit = 3;" && noise "3 | }" && !noise "error: 12 is too large" && !noise "12 errors"

end CmVerify.Items.Nat.Limit01
