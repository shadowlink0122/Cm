import CmVerify.Backend.Native
import CmVerify.Gen.Basic
import CmVerify.Item
import CmVerify.Items.Nat.Link01.Programs
import CmVerify.Items.Nat.Link01.Symbols
import CmVerify.Items.Nat.Link02.Command
import CmVerify.Items.Nat.Link02.Programs

/-!
# NAT-LINK-02: 2つの経路のリンクの指定

プログラム全体を1つのモジュールとしてコンパイルする経路（通常の経路）と、モジュールごとに分けてコンパイルする経路（環境変数 `CM_MODULE_CODEGEN=1`、分割の経路）で、リンクの指定と動作が同じになることを確かめる。
検証項目の説明は `docs/design/v0.18.0/lean-items/nat-link-02.md` にある。

方法は、道具を使う検査だけである。

- `link_<プログラム>`: リンカに渡る指定（ランタイム、ライブラリ、そのほか）が同じになる
- `run_<プログラム>`: どちらの経路の実行ファイルも、期待する出力になる
- `libm`: 数学のライブラリ（`-lm`）の有無が同じになる（どのプログラムでも同じように付くので、1件で比べる）

リンカに渡る指定は、`clang` のドライバに `-v` を足して（環境変数 `CCC_OVERRIDE_OPTIONS`）、リンカを呼ぶ行を出させて読む。
-/

namespace CmVerify.Items.Nat.Link02

open CmVerify.Backend CmVerify.Backend.Native CmVerify.Report
open Link01 (Program)

def itemId : String := "NAT-LINK-02"

/-- 1つの経路の結果 -/
structure Path where
  /-- リンカに渡る指定（リンカを呼ぶ行が無ければ `none`） -/
  spec : Option Spec
  /-- 分割の経路を通ったか（オブジェクトファイルのキャッシュのフォルダができる） -/
  split : Bool
  code : Option UInt32
  output : String
  /-- 動かした結果（実行ファイルが無ければ `none`） -/
  run : Option ProcOut
  deriving Inhabited

/-- 2つの経路が、想定した経路を通ったか -/
def wrongPath (normal split : Path) : Option String :=
  if normal.split then some "通常の経路のはずが、分割の経路を通った"
  else if !split.split then some "分割の経路を通っていない"
  else none

def judgeLink (normal split : Path) : Except String String :=
  match wrongPath normal split, normal.spec, split.spec with
  | some why, _, _ => .error why
  | none, some a, some b =>
    let d := differences a b
    if d.isEmpty then .ok s!"どちらの経路も、{"、".intercalate (a.runtimes.map (s!"`{·}`"))} をリンクし、ほかの指定も同じ" else .error ("、".intercalate d)
  | none, none, _ => .error s!"通常の経路に、リンカを呼ぶ行が無い: {firstLines normal.output}"
  | none, _, none => .error s!"分割の経路に、リンカを呼ぶ行が無い: {firstLines split.output}"

def judgeLibm (normal split : Path) : Except String String :=
  match wrongPath normal split, normal.spec, split.spec with
  | some why, _, _ => .error why
  | none, some a, some b =>
    match a.libs.contains libm, b.libs.contains libm with
    | true, true => .ok "どちらの経路にも、`-lm` がある"
    | false, false => .ok "どちらの経路にも、`-lm` は無い"
    | true, false => .error "分割の経路に、`-lm` が無い"
    | false, true => .error "通常の経路に、`-lm` が無い"
  | _, _, _ => .error "リンカを呼ぶ行が無い"

/-- 1つの経路の動作を判定する -/
def behaviour (lines : List String) (p : Path) : Except String Unit :=
  match p.code, p.run with
  | none, _ => .error "コンパイルが終わらない"
  | some 0, none => .error "コンパイルは成功を返したが、実行ファイルが無い"
  | some 0, some r =>
    if r.code == some 0 && r.stdout == String.join (lines.map (· ++ "\n")) then .ok ()
    else .error s!"動作が違う（終了コード {r.code.map toString |>.getD "時間切れ"}）: {firstLines (r.stdout ++ r.stderr)}"
  | some _, _ =>
    let missing := Link01.undefinedOf p.output
    if missing.isEmpty then .error s!"コンパイルできない: {firstLines p.output}"
    else .error s!"リンクできない（{"、".intercalate (missing.map (s!"`{·}`"))} が見つからない）"

def judgeRun (lines : List String) (normal split : Path) : Except String String :=
  match wrongPath normal split, behaviour lines normal, behaviour lines split with
  | some why, _, _ => .error why
  | none, .ok _, .ok _ => .ok "どちらの経路も、期待どおりに動いた"
  | none, .error a, .error b => .error s!"通常の経路: {a}、分割の経路: {b}"
  | none, .error a, _ => .error s!"通常の経路: {a}"
  | none, _, .error b => .error s!"分割の経路: {b}"

/-! ## 動かし方 -/

/-- 1つの経路でコンパイルして動かす（キャッシュのフォルダは、作業のフォルダの下にできるので、経路ごとに分ける） -/
def follow (ctx : ToolCtx) (p : Program) (opt : Nat) (split : Bool) : IO Path := do
  let dir := ctx.work / s!"O{opt}" / p.tag / (if split then "split" else "normal")
  IO.FS.createDirAll dir
  for (name, text) in ("main.cm", p.source) :: p.files do IO.FS.writeFile (dir / name) text
  let exe := (← IO.FS.realPath dir) / "main"
  let env := cleanEnv ++ #[("CCC_OVERRIDE_OPTIONS", some "+-v"), ("CM_MODULE_CODEGEN", if split then some "1" else none)]
  let c ← run ctx.cm #["compile", s!"-O{opt}", "-o", exe.toString, "main.cm"] (cwd := some dir) (timeoutMs := 120000) (env := env)
  let made ← exe.pathExists
  let r ← if made then some <$> run exe.toString #[] (timeoutMs := 20000) (env := cleanEnv) else pure none
  let output := c.stderr ++ c.stdout
  return { spec := specOf exe.toString output, split := ← (dir / ".tmp" / "module-cache").pathExists, code := c.code, output, run := r }

def row (opt : Nat) (name : String) (verdict : Except String String) : Row :=
  match verdict with
  | .ok proof => { item := itemId, case := name, opt, method := .tool, outcome := .pass, detail := proof }
  | .error why => { item := itemId, case := name, opt, method := .tool, outcome := .fail, detail := why }

/-- `NAT-LINK-01` のプログラムのうち、どちらの経路でもリンクできないもの（`NAT-LINK-01` で確かめる） -/
def broken : List String := ["use_net_buffer", "use_net_star"]

/-- 確かめるプログラム -/
def programs : List Program :=
  ((Link01.ways ++ Link01.uses).filter fun p => !broken.contains p.tag) ++ maths ++ parts

def compare (ctx : ToolCtx) (p : Program) (opt : Nat) : IO (List Row) := do
  let normal ← follow ctx p opt false
  let split ← follow ctx p opt true
  let rows := [row opt s!"link_{p.tag}" (judgeLink normal split), row opt s!"run_{p.tag}" (judgeRun p.lines normal split)]
  return if p.tag == "use_none" then row opt "libm" (judgeLibm normal split) :: rows else rows

def check (ctx : ToolCtx) : IO (List Row) := do
  let jobs := (programs.filter fun p => !p.macOnly || System.Platform.isOSX).flatMap fun p => ctx.opts.map (p, ·)
  return (← parMap ctx.jobs jobs fun (p, opt) => compare ctx p opt).flatten

/-! ## 誤りを検出できることの確認 -/

/-- Linuxのリンカを呼ぶ行 -/
def linuxLine (own libs : String) : String :=
  s!"Ubuntu clang version 17.0.6\n \"/usr/bin/ld\" -z relro --hash-style=gnu --eh-frame-hdr -m elf_x86_64 -dynamic-linker /lib64/ld-linux-x86-64.so.2 -o /w/main /lib/x86_64-linux-gnu/crt1.o -L/usr/lib/x86_64-linux-gnu --gc-sections {own} /r/cm_runtime.o {libs} -lgcc -lc /lib/x86_64-linux-gnu/crtn.o\n"

def negatives (_ : ToolCtx) : IO (List Negative) := do
  let mk (name why : String) (detected : Bool) : Negative := { name, why, detected, detail := if detected then "想定どおりに判定した" else "想定と違う判定になった" }
  let bad : Except String String → Bool := fun v => match v with | .error _ => true | .ok _ => false
  let made (split : Bool) (libs : String) (stdout : String := "7\n") : Path :=
    let output := linuxLine (if split then ".tmp/module-cache/a.o .tmp/module-cache/b.o" else "/w/main.o") libs
    { spec := specOf "/w/main" output, split, code := some 0, output, run := some { code := some 0, stdout, stderr := "" } }
  let normal := made false "/r/cm_thread_runtime.o -lstdc++ -lpthread -lm"
  let same := made true "/r/cm_thread_runtime.o -lstdc++ -lpthread -lm"
  let noLibm := made true "/r/cm_thread_runtime.o -lstdc++ -lpthread"
  let noRuntime := made true "-lm"
  let failed : Path := { noRuntime with code := some 1, output := noRuntime.output ++ "main.cm:(.text+0x1c): undefined reference to `cm_thread_self'\n", run := none }
  return [
    mk "same" "指定が同じで、オブジェクトファイルの名前と個数だけが違う" (!bad (judgeLink normal same) && !bad (judgeLibm normal same) && !bad (judgeRun ["7"] normal same)),
    mk "no-runtime" "分割の経路に、ランタイムが無い" (bad (judgeLink normal noRuntime)),
    mk "no-libm" "分割の経路に、数学のライブラリが無い" (bad (judgeLibm normal noLibm) && !bad (judgeLink normal noLibm)),
    mk "other-option" "そのほかの指定が違う" (bad (judgeLink normal { same with spec := specOf "/w/main" (same.output.replace " --gc-sections" "") })),
    mk "no-line" "リンカを呼ぶ行が無い" (bad (judgeLink normal { same with spec := none }) && bad (judgeLibm { normal with spec := none } same)),
    mk "not-split" "分割の経路を通っていない" (bad (judgeLink normal { same with split := false }) && bad (judgeRun ["7"] normal { same with split := false })),
    mk "not-linked" "分割の経路だけ、リンクできない" (bad (judgeRun ["7"] normal failed)),
    mk "wrong-output" "分割の経路だけ、出力が違う" (bad (judgeRun ["7"] normal (made true "-lm" ""))),
    mk "both-wrong" "どちらの経路も、同じ誤った出力になる" (bad (judgeRun ["7"] (made false "-lm" "8\n") (made true "-lm" "8\n")))]

/-- 検証項目（`minCases` は、GPUのランタイムが無いLinuxの行の数） -/
def item : Item := { id := itemId, minCases := 87, tool := some check, negative := some negatives }

#guard (Gen.dedup (programs.map (·.tag))).length == programs.length
#guard broken.all fun b => Link01.uses.any (·.tag == b)
#guard 2 * (programs.filter (!·.macOnly)).length + 1 == item.minCases

end CmVerify.Items.Nat.Link02
