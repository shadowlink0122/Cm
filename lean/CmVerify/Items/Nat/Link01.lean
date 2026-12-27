import CmVerify.Backend.Native
import CmVerify.Gen.Basic
import CmVerify.Item
import CmVerify.Items.Nat.Link01.Programs
import CmVerify.Items.Nat.Link01.Symbols

/-!
# NAT-LINK-01: 必要なランタイムの選び方

標準ライブラリのランタイム（ネットワーク、同期、スレッド、HTTP、GPU）の関数を使うプログラムに、そのランタイムが必ずリンクされることを確かめる。
検証項目の説明は `docs/design/v0.18.0/lean-items/nat-link-01.md` にある。

方法は、道具を使う検査だけである。

- `name_<関数>`: ランタイムのライブラリが定義する関数を1つだけ呼ぶプログラムが、リンクできる
  - 名前の一覧は、動かすたびに `nm` で取り出すので、ランタイムに関数が増えても、検査が追従する
- `way_<書き方>`: 関数ポインタやメソッドの中など、いろいろな書き方で届くプログラムが、リンクできて動く
- `use_<使い方>`: 標準ライブラリを通してランタイムを使うプログラムが、リンクできて動く

ライブラリが機械に無いためにリンクできないときは、未実施にする（ランタイムが選ばれない誤りと区別する）。
-/

namespace CmVerify.Items.Nat.Link01

open CmVerify.Backend CmVerify.Backend.Native CmVerify.Report

def itemId : String := "NAT-LINK-01"

/-- 判定の結果 -/
inductive Verdict where
  | good (proof : String)
  | bad (why : String)
  /-- 機械にライブラリが無くて、確かめられない -/
  | skipped (why : String)
  deriving Inhabited, BEq, Repr

def Verdict.row (v : Verdict) (name : String) (opt : Nat) : Row :=
  let (outcome, detail) := match v with
    | .good s => (.pass, s)
    | .bad s => (.fail, s)
    | .skipped s => (.notRun, s)
  { item := itemId, case := name, opt, method := .tool, outcome, detail }

/-- ランタイムのライブラリ（`file` はファイルの名前、`functions` は定義する関数） -/
structure Library where
  file : String
  functions : List String
  deriving Inhabited

/-- `name` を定義するライブラリ -/
def owner (libs : List Library) (name : String) : Option String :=
  (libs.find? (·.functions.contains name)).map (·.file)

/-- リンクの失敗の理由を分ける -/
def explain (libs : List Library) (output : String) : Verdict :=
  let missing := undefinedOf output
  let ours := missing.filterMap fun n => (owner libs n).map fun f => (n, f)
  let absent := absentLibraries output
  if !ours.isEmpty then
    let files := Gen.dedup (ours.map (·.2))
    .bad s!"{"、".intercalate (files.map (s!"`{·}`"))} がリンクされず、{"、".intercalate (ours.map (s!"`{·.1}`"))} が見つからない"
  else if !absent.isEmpty then .skipped s!"機械にライブラリ {"、".intercalate (absent.map (s!"`{·}`"))} が無い"
  else if !missing.isEmpty then .bad s!"{"、".intercalate (missing.map (s!"`{·}`"))} が見つからない"
  else .bad s!"コンパイルできない: {firstLines output}"

/-- コンパイルの結果を判定する（`exe` は、実行ファイルがあるか） -/
def judgeLink (libs : List Library) (code : Option UInt32) (output : String) (exe : Bool) : Verdict :=
  match code with
  | none => .bad "コンパイルが終わらない"
  | some 0 => if exe then .good "リンクできた" else .bad "コンパイルは成功を返したが、実行ファイルが無い"
  | some _ => explain libs output

/-- 動かした結果も判定する -/
def judgeRun (libs : List Library) (lines : List String) (o : RunOut) : Verdict :=
  match o.compileError with
  | some why => if o.compileCode == some 0 || o.compileCode.isNone then .bad why else explain libs o.compileOutput
  | none =>
    if o.run.code == some 0 && o.run.stdout == String.join (lines.map (· ++ "\n")) then .good "リンクできて、期待どおりに動いた"
    else .bad s!"リンクはできたが、動作が違う（終了コード {o.run.code.map toString |>.getD "時間切れ"}）: {firstLines (o.run.stdout ++ o.run.stderr)}"

/-! ## 動かし方 -/

def config (ctx : ToolCtx) (opt : Nat) : ExecConfig := { cm := ctx.cm, dir := ctx.work / s!"O{opt}", opt }

/-- ランタイムの関数を1つだけ呼ぶプログラムをリンクする（引数の数は、違うと言われたら、診断のとおりに直す） -/
def linkName (ctx : ToolCtx) (libs : List Library) (name : String) (opt : Nat) : IO Row := do
  let cfg := config ctx opt
  let src := cfg.dir / s!"name_{name}.cm"
  let exe := cfg.dir / s!"name_{name}"
  let compile (arity : Nat) : IO ProcOut := do
    IO.FS.writeFile src (nameProgram name arity)
    run cfg.cm #["compile", s!"-O{opt}", "-o", exe.toString, src.toString] (timeoutMs := 120000) (env := compileEnv cfg)
  let first ← compile 0
  let c ← match takes (first.stderr ++ first.stdout) with
    | some n => compile n
    | none => pure first
  let made ← exe.pathExists
  if made then IO.FS.removeFile exe
  return (judgeLink libs c.code (c.stderr ++ c.stdout) made).row s!"name_{name}" opt

def runProgram (ctx : ToolCtx) (libs : List Library) (p : Program) (opt : Nat) : IO Row := do
  let cfg := config ctx opt
  for (name, text) in p.files do IO.FS.writeFile (cfg.dir / name) text
  return (judgeRun libs p.lines (← compileRun cfg p.tag p.source)).row p.tag opt

/-- ランタイムのライブラリのファイル名か（いつもリンクされる `cm_runtime.o` と、組み立ての途中のファイルを除く） -/
def isLibrary (file : String) : Bool :=
  file.startsWith "cm_" && (file.endsWith "_runtime.o" || file.endsWith "_runtime.a") && file != "cm_runtime.o"

#guard ["cm_net_runtime.o", "cm_sync_runtime.a", "cm_runtime.o", "cm_runtime_wasm.o", "cm_sync_runtime_obj.o", "libgtest.a"].filter isLibrary == ["cm_net_runtime.o", "cm_sync_runtime.a"]

/-- `cm` が使うランタイムのライブラリを調べる（リンカを呼ぶ行を出させて、場所を読む） -/
def libraries (ctx : ToolCtx) : IO (Except String (List Library)) := do
  let cfg := { config ctx (ctx.opts.headD 0) with env := [("CCC_OVERRIDE_OPTIONS", "+-v")] }
  let o ← compileRun cfg "probe" (source [] "" ["println(\"done\");"])
  let some folder := runtimeFolder o.compileOutput | return .error s!"リンカを呼ぶ行に `cm_runtime.o` が無い: {firstLines o.compileOutput}"
  let files := ((← System.FilePath.readDir folder).toList.map (·.fileName)).filter isLibrary |>.mergeSort (fun a b => decide (a ≤ b))
  let mut libs := []
  for file in files do
    let n ← run "nm" #["-g", (System.FilePath.mk folder / file).toString] (env := cleanEnv)
    if n.code != some 0 then return .error s!"`nm` で `{file}` を読めない: {firstLines n.stderr}"
    libs := libs ++ [{ file, functions := functionsOf System.Platform.isOSX n.stdout }]
  return .ok libs

/-- 文書にある5つのランタイム（GPUは、macOSにだけある） -/
def documented : List String := ["net", "sync", "thread", "http"] ++ (if System.Platform.isOSX then ["gpu"] else [])

def check (ctx : ToolCtx) : IO (List Row) := do
  for opt in ctx.opts do IO.FS.createDirAll (config ctx opt).dir
  match ← libraries ctx with
  | .error why => return ctx.opts.map ((Verdict.skipped why).row "library" ·)
  | .ok libs =>
    let absent := documented.filter fun d => !libs.any fun l => l.file.startsWith s!"cm_{d}_runtime."
    let shelf := absent.flatMap fun d => ctx.opts.map ((Verdict.skipped s!"`cm_{d}_runtime` のライブラリが、ビルドされていない").row s!"library_{d}" ·)
    let names := libs.flatMap fun l => l.functions.flatMap fun n => ctx.opts.map (n, ·)
    let programs := ((ways ++ uses).filter fun p => !p.macOnly || System.Platform.isOSX).flatMap fun p => ctx.opts.map (p, ·)
    return shelf ++ (← parMap ctx.jobs names fun (n, opt) => linkName ctx libs n opt) ++ (← parMap ctx.jobs programs fun (p, opt) => runProgram ctx libs p opt)

/-! ## 誤りを検出できることの確認 -/

def negatives (_ : ToolCtx) : IO (List Negative) := do
  let libs : List Library := [{ file := "cm_net_runtime.o", functions := ["cm_buf_get", "cm_tcp_close"] }]
  let mk (name why : String) (detected : Bool) : Negative := { name, why, detected, detail := if detected then "想定どおりに判定した" else "想定と違う判定になった" }
  let isBad : Verdict → Bool := fun v => match v with | .bad _ => true | _ => false
  let isSkipped : Verdict → Bool := fun v => match v with | .skipped _ => true | _ => false
  let link (output : String) : Verdict := judgeLink libs (some 1) output false
  let undefined := "Undefined symbols for architecture arm64:\n  \"_cm_buf_get\", referenced from:\n      _main in p.o\n"
  let ran (code : UInt32) (stdout : String) : RunOut := { compileError := none, run := { code := some code, stdout, stderr := "" } }
  return [
    mk "linked" "リンクできて、実行ファイルがある" (judgeLink libs (some 0) "" true == .good "リンクできた"),
    mk "not-selected" "ランタイムの関数が見つからない（macOSのリンカ）" (isBad (link undefined)),
    mk "not-selected-gnu" "ランタイムの関数が見つからない（Linuxのリンカ）" (isBad (link "p.cm:(.text+0x1c): undefined reference to `cm_buf_get'\n")),
    mk "not-selected-and-absent" "ランタイムの関数も、機械のライブラリも見つからない" (isBad (link (undefined ++ "ld: library 'ssl' not found\n"))),
    mk "absent" "機械にライブラリが無い（誤りとは区別する）" (isSkipped (link "/usr/bin/ld: cannot find -lssl: No such file or directory\n")),
    mk "other-symbol" "ランタイムのものではない関数が見つからない" (isBad (link "p.cm:(.text+0x1c): undefined reference to `foo'\n")),
    mk "other-error" "リンクとは別の理由で失敗した" (isBad (link "error: Type mismatch\n")),
    mk "no-executable" "成功を返したが、実行ファイルが無い" (isBad (judgeLink libs (some 0) "" false)),
    mk "endless" "コンパイルが終わらない" (isBad (judgeLink libs none "" false)),
    mk "wrong-output" "リンクはできたが、出力が違う" (isBad (judgeRun libs ["7"] (ran 0 "8\n")) && judgeRun libs ["7"] (ran 0 "7\n") == .good "リンクできて、期待どおりに動いた"),
    mk "wrong-code" "リンクはできたが、異常終了した" (isBad (judgeRun libs ["7"] (ran 139 "7\n")))]

/--
検証項目。

行の数は、機械にあるランタイムで変わる（GPUはmacOSにだけあり、HTTPはOpenSSLが要る）。
`minCases` は、ネットワーク、同期、スレッドのランタイムだけがある機械でも満たせる数にする。
-/
def item : Item := { id := itemId, minCases := 90, tool := some check, negative := some negatives }

#guard (Gen.dedup ((ways ++ uses).map (·.tag))).length == ways.length + uses.length

end CmVerify.Items.Nat.Link01
