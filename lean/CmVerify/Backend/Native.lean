import CmVerify.Backend.Process
import CmVerify.Gen.Program
import CmVerify.Report.Result
import CmVerify.Str

/-!
# nativeバックエンドの実行と照合

`cm compile -O<n>` で実行ファイルを作って動かし、標準出力と終了コードを期待値と比べる。
実行時エラーは、Cmの意味論のメッセージを標準出力に出して終了コード `1` で止まることを確かめる（今の `cm` の実装に合わせた対応づけ）。
-/

namespace CmVerify.Backend.Native

open CmVerify.Gen CmVerify.Report

/-- 実行時エラーのときの終了コード -/
def panicCode : UInt32 := 1

/-- `cm` と実行ファイルを動かすときに消す環境変数（`lake` が足すLeanの共有ライブラリの場所を読ませない） -/
def cleanEnv : Array (String × Option String) :=
  #[("DYLD_LIBRARY_PATH", none), ("LD_LIBRARY_PATH", none)]

/-- 実行の設定 -/
structure ExecConfig where
  cm : String
  dir : System.FilePath
  opt : Nat
  /-- 1つのプログラムの実行の上限（ミリ秒） -/
  timeoutMs : Nat := 20000
  deriving Inhabited

/-- 実行の結果（コンパイルできなければ `compileError` に理由を入れる） -/
structure ExecOut where
  prog : Program
  compileError : Option String
  run : ProcOut
  deriving Inhabited

/-- 標準エラー出力の最初の数行（リンカの警告は除く） -/
def firstLines (s : String) (n : Nat := 3) : String :=
  " / ".intercalate (((s.splitOn "\n").map Str.trim |>.filter fun l => !l.isEmpty && !l.startsWith "ld: warning").take n)

/-- プログラムをコンパイルして動かす -/
def compileRun (cfg : ExecConfig) (p : Program) : IO ExecOut := do
  IO.FS.createDirAll cfg.dir
  let src := cfg.dir / s!"{p.name}.cm"
  let exe := cfg.dir / p.name
  IO.FS.writeFile src p.source
  let c ← run cfg.cm #["compile", s!"-O{cfg.opt}", "-o", exe.toString, src.toString] (timeoutMs := 120000) (env := cleanEnv)
  if c.code != some 0 then
    let why := if c.timedOut then "コンパイルが時間切れ" else s!"コンパイルできない: {firstLines (c.stderr ++ c.stdout)}"
    pure { prog := p, compileError := some why, run := default }
  else
    let r ← run exe.toString #[] (timeoutMs := cfg.timeoutMs) (env := cleanEnv)
    pure { prog := p, compileError := none, run := r }

/-- 規定しない値として受け付けるか（その型の値の表記であればよい） -/
def acceptsUnspec (t : VTy) (s : String) : Bool :=
  match t with
  | .bool => s == "true" || s == "false"
  | .int it =>
    match s.toInt? with
    | some v => it.minVal ≤ v && v ≤ it.maxVal
    | none => false

/-- 1行を番号と残りに分ける -/
def splitLine (l : String) : Option (Nat × String) :=
  match l.splitOn " " with
  | n :: rest => n.toNat?.map fun k => (k, " ".intercalate rest)
  | [] => none

/-- 検査ごとの照合の結果（`none` は一致） -/
def judge (o : ExecOut) : List (Check × Option String) :=
  let p := o.prog
  match o.compileError with
  | some why => p.checks.map fun c => (c, some why)
  | none =>
    if o.run.timedOut then p.checks.map fun c => (c, some "実行が時間切れ")
    else if p.expectPanic then
      let expected := s!"0 start\n{Spec.divZeroMsg}\n"
      let ok := o.run.stdout == expected && o.run.code == some panicCode
      p.checks.map fun c => (c, if ok then none else
        some s!"実行時エラーで止まらない（終了コード {o.run.code.getD 0}、出力 {reprStr (Str.dropLast o.run.stdout 0)}）")
    else
      let lines := (o.run.stdout.splitOn "\n").filterMap splitLine
      let code := o.run.code.getD 0
      p.checks.map fun c =>
        match lines.find? (·.1 == c.id) with
        | none => (c, some s!"出力が無い（終了コード {code}、この番号から後で止まった可能性がある）")
        | some (_, actual) =>
          match c.expect with
          | .val s => (c, if actual == s then none else some s!"期待 {s}、実際 {actual}")
          | .unspec t => (c, if acceptsUnspec t actual then none else some s!"{t.name} の値ではない: {actual}")
          | .panic => (c, some "実行時エラーの検査が通常のプログラムに入っている")

/-- 照合の結果を組み合わせ（関数）ごとの行にする -/
def rows (opt : Nat) (o : ExecOut) : List Row :=
  let judged := judge o
  let fnames := dedup (judged.map (·.1.op.fname))
  fnames.map fun fname =>
    let mine := judged.filter (·.1.op.fname == fname)
    let item := (mine.head?.map (·.1.op.item)).getD ""
    let bad := mine.filter (·.2.isSome)
    let kind := if o.prog.expectPanic then "実行時エラー" else "値"
    let unspec := (mine.filter fun (c, _) => match c.expect with
      | .unspec _ => true
      | _ => false).length
    let unspecNote := if unspec == 0 then "" else s!"（うち値を規定しない {unspec} 件は型の値であることだけを確かめた）"
    if bad.isEmpty then
      { item, case := fname, opt, method := .exec, outcome := .pass,
        detail := s!"{kind}の照合 {mine.length} 件が一致{unspecNote}", count := mine.length }
    else
      let shown := (bad.take 3).map fun (c, why) => s!"{c.describe}: {why.getD ""}"
      let more := if bad.length > 3 then s!"; ほか {bad.length - 3} 件" else ""
      { item, case := fname, opt, method := .exec, outcome := .fail,
        detail := s!"{bad.length}/{mine.length} 件が不一致: {"; ".intercalate shown}{more}", count := mine.length }

/-- 最適化の後のLLVM IRを出す（`--lir-opt`） -/
def emitIr (cm : String) (dir : System.FilePath) (opt : Nat) (src : System.FilePath) : IO (Except String String) := do
  IO.FS.createDirAll dir
  let out := dir / "module.out"
  let r ← run cm #["compile", "--lir-opt", s!"-O{opt}", "-o", out.toString, src.toString] (timeoutMs := 120000) (env := cleanEnv)
  if r.code != some 0 then pure (.error s!"IRを出せない: {firstLines (r.stderr ++ r.stdout)}")
  else
    IO.FS.writeFile (dir / "module.ll") r.stdout
    pure (.ok r.stdout)

end CmVerify.Backend.Native
