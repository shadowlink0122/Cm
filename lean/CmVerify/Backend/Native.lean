import CmVerify.Backend.Process
import CmVerify.Backend.Progress
import CmVerify.Str

/-!
# nativeバックエンドで `cm` を動かす

`cm compile -O<n>` で実行ファイルを作って動かす部分と、最適化の後のLLVM IRを出す部分を置く。
検査の判定は `Native/Exec.lean`、証明は `Native/Proof.lean` にある。
-/

namespace CmVerify.Backend.Native

/--
`cm` と実行ファイルを動かすときに変える環境変数。
呼び出した側の設定で結果が変わらないようにする。

- `DYLD_LIBRARY_PATH` と `LD_LIBRARY_PATH` を消す（`lake` が足すLeanの共有ライブラリの場所を読ませない）
- `CM_LANG` を `en` にする（診断の文面を確かめる検査は英語の文面を探すので、診断の言語を固定する）
-/
def cleanEnv : Array (String × Option String) :=
  #[("DYLD_LIBRARY_PATH", none), ("LD_LIBRARY_PATH", none), ("CM_LANG", some "en")]

/-- 実行の設定 -/
structure ExecConfig where
  cm : String
  dir : System.FilePath
  opt : Nat
  /-- `cm compile` に足す指定（`--sanitize=bounds` など） -/
  flags : List String := []
  /-- `cm compile` を動かすときに足す環境変数 -/
  env : List (String × String) := []
  /-- 一緒にリンクするオブジェクトファイル -/
  objects : List String := []
  /-- `cm compile` を動かすフォルダ（無ければ、今のフォルダのままにする） -/
  start : Option System.FilePath := none
  /-- 1つのプログラムの実行の上限（ミリ秒） -/
  timeoutMs : Nat := 20000
  /-- 動いているものの記録（無ければ、進み具合を出力しない） -/
  track : Option Track := none
  deriving Inhabited

/-- コンパイルと実行の結果（コンパイルできなければ `compileError` に理由を入れる） -/
structure RunOut where
  compileError : Option String
  /-- コンパイラの終了コード（終わりまでの結果を得られなければ `none`） -/
  compileCode : Option UInt32 := some 0
  /-- コンパイルの終わりまでの結果を得られなかった理由 -/
  compileHalt : Option Halt := none
  /-- コンパイラの出力（標準エラー出力と標準出力） -/
  compileOutput : String := ""
  run : ProcOut
  deriving Inhabited

/-- コンパイルか実行の、終わりまでの結果を得られなかった理由（得られたら `none`） -/
def RunOut.halt (o : RunOut) : Option Halt :=
  if o.compileError.isSome then o.compileHalt else if o.run.halted then some o.run.halt else none

/-- 動かしている機械の種類（`macos-arm64`、`linux-x86_64` の形。Leanのツールチェーンの種類から決める） -/
def platform : String :=
  let t := System.Platform.target
  let arch := if t.startsWith "arm64" || t.startsWith "aarch64" then "arm64"
    else if t.startsWith "x86_64" then "x86_64" else "other"
  let os := if System.Platform.isOSX then "macos" else if System.Platform.isWindows then "windows" else "linux"
  s!"{os}-{arch}"

/-- `CM_DUMP_TARGET=1` で出る行（`[CM_TARGET] triple=… cpu=… features=…`）の、CPUの名前 -/
def cpuIn (output : String) : Option String :=
  ((output.splitOn "\n").find? (·.startsWith "[CM_TARGET] ")).bind fun line =>
    ((line.splitOn " cpu=")[1]?.map fun rest => (rest.splitOn " ").headD "").filter (!·.isEmpty)

/--
`cm` が、どのCPUに合わせてコードを作るか（LLVMでのCPUの名前）。

指定が無ければ、`cm` は動かしている機械のCPUに合わせるので、同じOSでも、機械によって検査の結果が変わることがある。
-/
def targetCpu (cm : String) (dir : System.FilePath) (env : Array (String × Option String) := #[]) (track : Option Track := none) : IO (Option String) := do
  IO.FS.createDirAll dir
  let src := dir / "target.cm"
  IO.FS.writeFile src "int main() {\n    return 0;\n}\n"
  let args := #["compile", "-O0", "-o", (dir / "target").toString, src.toString]
  let r ← runTracked track "対象のCPUの確認" cm args (timeoutMs := 120000) (env := cleanEnv ++ #[("CM_DUMP_TARGET", some "1")] ++ env)
  return cpuIn (r.stderr ++ r.stdout)

/-- 標準エラー出力の最初の数行（リンカの警告は除く） -/
def firstLines (s : String) (n : Nat := 3) : String :=
  " / ".intercalate (((s.splitOn "\n").map Str.trim |>.filter fun l => !l.isEmpty && !l.startsWith "ld: warning").take n)

/-- 診断から、作業用のフォルダのパスを除く（パスが長いと、原因を書いた部分が報告に残らない） -/
def withoutDir (dir : System.FilePath) (output : String) : String := String.join (output.splitOn s!"{dir}/")

/-- ファイル名に使えない文字を `-` に置き換える -/
def fileName (s : String) : String :=
  String.ofList (s.toList.map fun c => if c.isAlphanum || c == '-' || c == '_' || c == '.' then c else '-')

/-- Cのコンパイラ（`cm` がリンクに使うのと同じ `clang`） -/
def cCompiler : String := "clang"

/--
Cのソースをオブジェクトファイルにする（できなければ理由を返す）。

最適化を有効にするのは、Cの関数が、呼び出し規約どおりに引数を受け取ることを前提にしたコードになるようにするためである。
最適化が無いと、受け取った引数を型の幅へ切り詰め直すコードになり、呼び出し側が値を拡張していない誤りが結果に現れないことがある。

`_DEFAULT_SOURCE` は、Linuxのヘッダーで、`fileno` などの、Cの規格に無い関数の宣言を有効にする（macOSのヘッダーでは、指定が無くても有効である）。
-/
def compileC (dir : System.FilePath) (sources : List (String × String)) (track : Option Track := none) : IO (Except String (List String)) := do
  if sources.isEmpty then return .ok []
  IO.FS.createDirAll dir
  let mut objects := #[]
  for (name, text) in sources do
    let src := dir / fileName name
    let obj := dir / s!"{fileName name}.o"
    -- リンクに足す環境変数は空白で区切るので、空白を含むパスは渡せない
    if obj.toString.any Char.isWhitespace then
      return .error s!"Cのオブジェクトファイルのパスに空白がある（作業用のディレクトリを、空白の無いパスにする）: {obj}"
    IO.FS.writeFile src text
    -- 前のオブジェクトファイルが残っていても、コンパイルできなかったことが分かるようにする
    if ← obj.pathExists then IO.FS.removeFile obj
    let args := #["-std=c11", "-D_DEFAULT_SOURCE", "-O2", "-c", src.toString, "-o", obj.toString]
    let step := s!"{dir.fileName.getD ""}/{name} のコンパイル"
    match ← (runTracked track step cCompiler args (timeoutMs := 120000) (env := cleanEnv)).toBaseIO with
    | .error e => return .error s!"Cのコンパイラ（`{cCompiler}`）を動かせない: {e}"
    | .ok r =>
      if r.code != some 0 || !(← obj.pathExists) then
        let why := if r.halted then r.halt.text else firstLines (r.stderr ++ r.stdout)
        return .error s!"Cのソース {name} をコンパイルできない: {why}"
    objects := objects.push obj.toString
  pure (.ok objects.toList)

/--
オブジェクトファイルをリンクに足すための環境変数。

`cm compile` は、Cmのソースの他にオブジェクトファイルを受け取れない。
そこで、`cm` がリンクに使う `clang` の環境変数 `CCC_OVERRIDE_OPTIONS`（`+引数` を空白で区切って並べると、その引数を最後に足す）で、リンクの対象に足す。
`cm compile` がオブジェクトファイルを受け取れるようになったら、引数で渡す形に変える。
-/
def linkEnv (objects : List String) : Array (String × Option String) :=
  if objects.isEmpty then #[]
  else #[("CCC_OVERRIDE_OPTIONS", some (" ".intercalate (objects.map fun o => s!"+{o}")))]

/--
`cm compile` を動かすときに変える環境変数。
後ろのものが優先されるので、まとまりが足す環境変数は、呼び出した側の設定を消す指定より優先される。
-/
def compileEnv (cfg : ExecConfig) : Array (String × Option String) :=
  cleanEnv ++ (cfg.env.map fun (k, v) => (k, some v)).toArray ++ linkEnv cfg.objects

/-- 検査のプログラムを動かすときの、スタックの上限（KB） -/
def stackKb : Nat := 8192

/--
実行ファイルを、スタックの上限を決めて動かすコマンド（`args` は、実行ファイルへ渡す引数）。

上限の既定は機械によって違うので（macOSとLinuxの多くは8MBだが、もっと大きい機械もある）、決めておかないと、スタックを使い切る不具合の検査の結果が機械によって変わる。
`exec` で置き換えるので、時間切れのときに止めるプロセスは、実行ファイルのものになる。
-/
def boundedStack (exe : String) (args : Array String := #[]) : String × Array String :=
  ("/bin/sh", #["-c", s!"ulimit -s {stackKb} && exec \"$0\" \"$@\"", exe] ++ args)

/-- プログラムをコンパイルして動かす -/
def compileRun (cfg : ExecConfig) (name : String) (source : String) : IO RunOut := do
  IO.FS.createDirAll cfg.dir
  -- 別のフォルダで動かす `cm` には、ファイルを絶対パスで渡す
  let base ← if cfg.start.isSome then IO.FS.realPath cfg.dir else pure cfg.dir
  let src := base / s!"{fileName name}.cm"
  let exe := base / fileName name
  IO.FS.writeFile src source
  -- 前の実行ファイルが残っていても、コンパイルできなかったことが分かるようにする
  if ← exe.pathExists then IO.FS.removeFile exe
  let args := #["compile", s!"-O{cfg.opt}"] ++ cfg.flags.toArray ++ #["-o", exe.toString, src.toString]
  let c ← runTracked cfg.track s!"{name} のコンパイル" cfg.cm args (cwd := cfg.start) (timeoutMs := 120000) (env := compileEnv cfg)
  let output := c.stderr ++ c.stdout
  -- `cm` は、診断のファイルを絶対パスで書く
  let brief := firstLines (withoutDir (← IO.FS.realPath cfg.dir) output)
  if c.code != some 0 then
    let why := if c.halted then s!"コンパイルが{c.halt.text}" else s!"コンパイルできない: {brief}"
    pure { compileError := some why, compileCode := c.code, compileHalt := if c.halted then some c.halt else none, compileOutput := output, run := default }
  else if !(← exe.pathExists) then
    pure { compileError := some s!"コンパイルは成功を返したが、実行ファイルが無い: {brief}", compileOutput := output, run := default }
  else
    let (cmd, args) := boundedStack exe.toString
    let r ← runTracked cfg.track s!"{name} の実行" cmd args (timeoutMs := cfg.timeoutMs) (env := cleanEnv)
    pure { compileError := none, compileOutput := output, run := r }

/-- 最適化の後のLLVM IRを出す（`--lir-opt`） -/
def emitIr (cm : String) (dir : System.FilePath) (opt : Nat) (src : System.FilePath)
    (track : Option Track := none) : IO (Except String String) := do
  IO.FS.createDirAll dir
  let out := dir / "module.out"
  let args := #["compile", "--lir-opt", s!"-O{opt}", "-o", out.toString, src.toString]
  let r ← runTracked track "証明の対象のIRの出力" cm args (timeoutMs := 120000) (env := cleanEnv)
  if r.halted then pure (.error s!"IRを出せない: `cm` が{r.halt.text}")
  else if r.code != some 0 then pure (.error s!"IRを出せない: {firstLines (r.stderr ++ r.stdout)}")
  else
    IO.FS.writeFile (dir / "module.ll") r.stdout
    pure (.ok r.stdout)

end CmVerify.Backend.Native
