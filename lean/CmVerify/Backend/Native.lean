import CmVerify.Backend.Process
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
  /-- 1つのプログラムの実行の上限（ミリ秒） -/
  timeoutMs : Nat := 20000
  deriving Inhabited

/-- コンパイルと実行の結果（コンパイルできなければ `compileError` に理由を入れる） -/
structure RunOut where
  compileError : Option String
  /-- コンパイラの終了コード（時間切れなら `none`） -/
  compileCode : Option UInt32 := some 0
  /-- コンパイラの出力（標準エラー出力と標準出力） -/
  compileOutput : String := ""
  run : ProcOut
  deriving Inhabited

/-- 動かしている機械の種類（`macos-arm64`、`linux-x86_64` の形。Leanのツールチェーンの種類から決める） -/
def platform : String :=
  let t := System.Platform.target
  let arch := if t.startsWith "arm64" || t.startsWith "aarch64" then "arm64"
    else if t.startsWith "x86_64" then "x86_64" else "other"
  let os := if System.Platform.isOSX then "macos" else if System.Platform.isWindows then "windows" else "linux"
  s!"{os}-{arch}"

/-- 標準エラー出力の最初の数行（リンカの警告は除く） -/
def firstLines (s : String) (n : Nat := 3) : String :=
  " / ".intercalate (((s.splitOn "\n").map Str.trim |>.filter fun l => !l.isEmpty && !l.startsWith "ld: warning").take n)

/-- ファイル名に使えない文字を `-` に置き換える -/
def fileName (s : String) : String :=
  String.ofList (s.toList.map fun c => if c.isAlphanum || c == '-' || c == '_' || c == '.' then c else '-')

/-- プログラムをコンパイルして動かす -/
def compileRun (cfg : ExecConfig) (name : String) (source : String) : IO RunOut := do
  IO.FS.createDirAll cfg.dir
  let src := cfg.dir / s!"{fileName name}.cm"
  let exe := cfg.dir / fileName name
  IO.FS.writeFile src source
  -- 前の実行ファイルが残っていても、コンパイルできなかったことが分かるようにする
  if ← exe.pathExists then IO.FS.removeFile exe
  let args := #["compile", s!"-O{cfg.opt}"] ++ cfg.flags.toArray ++ #["-o", exe.toString, src.toString]
  let c ← run cfg.cm args (timeoutMs := 120000) (env := cleanEnv)
  let output := c.stderr ++ c.stdout
  if c.code != some 0 then
    let why := if c.timedOut then "コンパイルが時間切れ" else s!"コンパイルできない: {firstLines output}"
    pure { compileError := some why, compileCode := c.code, compileOutput := output, run := default }
  else if !(← exe.pathExists) then
    pure { compileError := some s!"コンパイルは成功を返したが、実行ファイルが無い: {firstLines output}", compileOutput := output, run := default }
  else
    let r ← run exe.toString #[] (timeoutMs := cfg.timeoutMs) (env := cleanEnv)
    pure { compileError := none, compileOutput := output, run := r }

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
