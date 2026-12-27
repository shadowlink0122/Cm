import CmVerify.Backend.Native
import CmVerify.Gen.Basic
import CmVerify.Item
import CmVerify.Items.Nat.Link01.Symbols
import CmVerify.Items.Nat.Sym01.Programs
import CmVerify.Items.Nat.Sym01.Symbols

/-!
# NAT-SYM-01: 外へ見せる名前と、内部だけの名前

実行ファイルを作るときに、外から名前で参照される名前だけが、外から見えるシンボルのまま残ることを確かめる。
検証項目の説明は `docs/design/v0.18.0/lean-items/nat-sym-01.md` にある。

方法は、道具を使う検査だけである。
プログラムごとに、実行ファイルのシンボルを `nm` で読み、動かした結果と合わせて、次のことを調べる。

- `main` が、外から見える
- 外から見える名前は、文書が挙げた名前（`main`、`_start`、`__` で始まる名前）と、Cmの外で定義された名前だけである
  - Cmの外で定義された名前は、ランタイムのライブラリ、同じ指定で作った何もしないプログラムの実行ファイル、一緒にリンクしたCのオブジェクトファイルから、`nm` で取り出す
- 利用者が付けた名前が、内部だけのシンボルとしてある（最適化で消えることがあるので、`-O0` のときだけ調べる）
- 出力と終了コードが、期待したとおりである

リンクできないはずのプログラムは、期待した名前が見つからないと報告されることを調べる。
-/

namespace CmVerify.Items.Nat.Sym01

open CmVerify.Backend CmVerify.Backend.Native CmVerify.Report

def itemId : String := "NAT-SYM-01"

/-- 判定の結果（成功の根拠か、失敗か未実施の理由） -/
abbrev Verdict := Outcome × String

def names (ns : List String) : String := "、".intercalate (ns.map (s!"`{·}`"))

/-- 実行ファイルのシンボルを調べる（`known` は、Cmの外で定義された名前） -/
def judgeSymbols (mac : Bool) (known : List String) (p : Program) (opt : Nat) (output : String) : Verdict :=
  let (symbols, unreadable) := symbolsOf mac output
  let shown := Gen.dedup (symbols.filterMap fun s => if s.shown then some s.name else none)
  let absent := ("main" :: p.shown).filter fun n => !shown.any fun s => s == n || (s.startsWith "__" && Str.hasSub s n)
  -- `@` を含む名前は、共有ライブラリの変数を写したもの（Linux）である
  let strays := shown.filter fun n => !(known.contains n || n == "main" || n == "_start" || n.startsWith "__" || n.toList.contains '@')
  let lost := if opt == 0 then p.hidden.filter fun h => !symbols.any fun s => !s.shown && Str.hasSub s.name h else []
  if !unreadable.isEmpty then (.fail, s!"`nm` の出力に、読めない行がある: {unreadable.headD ""}")
  else if !absent.isEmpty then (.fail, s!"{names absent} が、外から見えるシンボルに無い")
  else if !strays.isEmpty then (.fail, s!"{names strays} が、外から見えるシンボルになっている")
  else if !lost.isEmpty then (.fail, s!"{names lost} が、内部のシンボルに無い")
  else (.pass, s!"外から見える名前は {names ("main" :: p.shown)} だけである" ++ (if opt == 0 && !p.hidden.isEmpty then s!"（{names p.hidden} は内部にある）" else ""))

/-- 動かした結果を調べる -/
def judgeRun (p : Program) (r : ProcOut) : Verdict :=
  if r.code == some p.code && r.stdout == String.join (p.lines.map (· ++ "\n")) then (.pass, "期待どおりに動いた")
  else (.fail, s!"動作が違う（終了コード {r.code.map toString |>.getD "時間切れ"}）: {firstLines (r.stdout ++ r.stderr)}")

/-- リンクできないはずのプログラムの結果を調べる -/
def judgeRefused (p : Program) (o : RunOut) : Verdict :=
  match o.compileError with
  | none => (.fail, s!"`{p.missing}` を名前で参照しているのに、リンクできた")
  | some why =>
    let found := Link01.undefinedOf o.compileOutput
    if o.compileCode.isNone || o.compileCode == some 0 then (.fail, why)
    else if found == [p.missing] then (.pass, s!"`{p.missing}` が見つからない、というリンクのエラーになった")
    else (.fail, s!"期待したエラーではない（見つからない名前: {names found}）: {firstLines o.compileOutput}")

/-- サニタイザのランタイムのライブラリが、機械に無いか -/
def lacksSanitizer (output : String) : Bool :=
  Str.hasSub output "libclang_rt" && ["cannot find", "not found", "No such file"].any (Str.hasSub output)

/-- リンクできるはずのプログラムの、全ての結果を合わせて判定する（`symbols` は `nm` の出力） -/
def judge (mac : Bool) (known : List String) (p : Program) (opt : Nat) (o : RunOut) (symbols : String) : Verdict :=
  match o.compileError with
  | some why =>
    if p.linkOnly && lacksSanitizer o.compileOutput then (.notRun, "機械に、サニタイザのランタイムのライブラリが無い")
    else (.fail, why)
  | none =>
    let shape := judgeSymbols mac known p opt symbols
    let ran := if p.linkOnly then (.pass, "リンクできた") else judgeRun p o.run
    if ran.1 != .pass then ran else if shape.1 != .pass then shape else (.pass, s!"{ran.2}。{shape.2}")

/-! ## 動かし方 -/

def config (ctx : ToolCtx) (opt : Nat) : ExecConfig := { cm := ctx.cm, dir := ctx.work / s!"O{opt}", opt }

/-- `nm` を動かす -/
def nm (files : List String) (args : List String := []) : IO (Except String String) := do
  let r ← run "nm" (args ++ files).toArray (env := cleanEnv)
  return if r.code == some 0 then .ok r.stdout else .error s!"`nm` で読めない: {firstLines r.stderr}"

/--
Cmの外で定義された、外から見える名前。

- ランタイムのライブラリが定義する名前
- 何もしないプログラムを、同じ指定（`flags`）で作った実行ファイルにある名前（Cの起動の処理、リンカ、サニタイザのランタイムが定義する。Cmで定義した名前は `main` だけである）
-/
def outside (ctx : ToolCtx) (flags : List String) : IO (Except String (List String)) := do
  let base := config ctx (ctx.opts.headD 0)
  let cfg := { base with dir := base.dir / ("probe" ++ String.join (flags.map fun f => "-" ++ (f.splitOn "=").getLastD "")), flags, env := [("CCC_OVERRIDE_OPTIONS", "+-v")] }
  IO.FS.createDirAll cfg.dir
  let o ← compileRun cfg "probe" "int main() {\n    return 0;\n}\n"
  let some folder := Link01.runtimeFolder o.compileOutput | return .error s!"リンカを呼ぶ行に `cm_runtime.o` が無い: {firstLines o.compileOutput}"
  let libs := ((← System.FilePath.readDir folder).toList.map (·.fileName)).filter fun f => f.startsWith "cm_" && !Str.hasSub f "wasm" && (f.endsWith ".o" || f.endsWith ".a")
  match ← nm ((cfg.dir / "probe").toString :: libs.map fun (l : String) => (System.FilePath.mk folder / l).toString) ["-g"] with
  | .error why => return .error why
  | .ok text => return .ok (shownNames System.Platform.isOSX text)

def perform (ctx : ToolCtx) (known : List String) (p : Program) (opt : Nat) : IO Row := do
  let base := config ctx opt
  let dir := base.dir / p.tag
  IO.FS.createDirAll dir
  for (name, text) in p.files do IO.FS.writeFile (dir / name) text
  let verdict ← match ← compileC dir (if p.c.isEmpty then [] else [("side.c", p.c)]) with
    | .error why => pure (.fail, why)
    | .ok objects =>
      let o ← compileRun { base with dir, flags := p.flags, objects } p.tag p.source
      if !p.missing.isEmpty then pure (judgeRefused p o)
      else if o.compileError.isSome then pure (judge System.Platform.isOSX known p opt o "")
      else match ← nm [(dir / p.tag).toString], (← if objects.isEmpty then pure (.ok "") else nm objects ["-g"]) with
        | .ok text, .ok side => pure (judge System.Platform.isOSX (known ++ shownNames System.Platform.isOSX side) p opt o text)
        | .error why, _ => pure (.fail, why)
        | _, .error why => pure (.fail, why)
  return { item := itemId, case := p.tag, opt, method := .tool, outcome := verdict.1, detail := verdict.2 }

def check (ctx : ToolCtx) : IO (List Row) := do
  for opt in ctx.opts do IO.FS.createDirAll (config ctx opt).dir
  match ← outside ctx [] with
  | .error why => return ctx.opts.map fun opt => { item := itemId, case := "outside", opt, method := .tool, outcome := .notRun, detail := why }
  | .ok known =>
    -- Linuxでは、サニタイザのランタイムが実行ファイルの中に入る（作れなければ、プログラムの検査が理由を報告する）
    let flags := (Gen.dedup (programs.map (·.flags))).filter (!·.isEmpty)
    let extra ← parMap ctx.jobs flags fun f => return (f, (← outside ctx f).toOption.getD [])
    let todo := (programs.filter fun p => !p.macOnly || System.Platform.isOSX).flatMap fun p => ctx.opts.map (p, ·)
    parMap ctx.jobs todo fun (p, opt) => perform ctx (known ++ (extra.lookup p.flags).getD []) p opt

/-! ## 誤りを検出できることの確認 -/

def negatives (_ : ToolCtx) : IO (List Negative) := do
  let mk (name why : String) (detected : Bool) : Negative := { name, why, detected, detail := if detected then "想定どおりに判定した" else "想定と違う判定になった" }
  let p : Program := { tag := "p", source := "", lines := ["8"], hidden := ["zq_plain"] }
  let lambda : Program := { p with shown := ["__lambda_0"] }
  let refusal : Program := { p with missing := "zq_plain" }
  let known := ["cm_println_int", "_mh_execute_header"]
  let look (p : Program) (opt : Nat) (output : String) : Outcome := (judgeSymbols true known p opt output).1
  let lookLinux (output : String) : Outcome := (judgeSymbols false known p 0 output).1
  let entry := "0000000100000644 T _main\n0000000100000000 T __mh_execute_header\n0000000100000700 T _cm_println_int\n                 U _malloc\n"
  let own := "0000000100000620 t _zq_plain\n"
  let ran (code : UInt32) (stdout : String) : ProcOut := { code := some code, stdout, stderr := "" }
  let made : RunOut := { compileError := none, run := ran 0 "8\n" }
  let failed (output : String) : RunOut := { compileError := some "コンパイルできない", compileCode := some 1, compileOutput := output, run := default }
  let undefined (name : String) : String := s!"Undefined symbols for architecture arm64:\n  \"_{name}\", referenced from:\n      _cs_ask in side.c.o\n"
  return [
    mk "right" "名前の見え方が、文書のとおりである（macOSの形）" (look p 0 (entry ++ own) == .pass),
    mk "right-linux" "名前の見え方が、文書のとおりである（Linuxの形）" (lookLinux "0000000000001b60 T main\n0000000000001b00 t zq_plain\n                 U malloc\n0000000000004000 B stdout@GLIBC_2.2.5\n" == .pass),
    mk "internal-main" "`main` が、内部だけのシンボルになっている" (look p 0 ("0000000100000644 t _main\n" ++ own) == .fail),
    mk "no-symbols" "シンボルの一覧が空である" (look p 3 "" == .fail),
    mk "internal-reserved" "`__` で始まる名前が、内部だけのシンボルになっている" (look lambda 3 (entry ++ "0000000100000600 t ___lambda_0\n") == .fail && look lambda 3 (entry ++ "0000000100000600 T ___lambda_0\n") == .pass),
    mk "external-user" "利用者の関数が、外から見える" (look p 0 (entry ++ "0000000100000620 T _zq_plain\n") == .fail),
    mk "external-library" "Cmの標準ライブラリの関数が、外から見える" (look p 3 (entry ++ "0000000100000620 T _spawn\n") == .fail),
    mk "external-data-linux" "グローバル変数が、外から見える（Linuxの形）" (lookLinux "0000000000001b60 T main\n0000000000001b00 t zq_plain\n0000000000004010 B zq_total\n" == .fail),
    mk "lost" "`-O0` なのに、利用者の関数が一覧に無い" (look p 0 entry == .fail && look p 3 entry == .pass),
    mk "unreadable" "一覧に、読めない行がある" (look p 3 (entry ++ "???\n") == .fail),
    mk "wrong-output" "シンボルは正しいが、出力が違う" ((judge true known p 0 { made with run := ran 0 "9\n" } (entry ++ own)).1 == .fail && (judge true known p 0 made (entry ++ own)).1 == .pass),
    mk "wrong-code" "シンボルは正しいが、終了コードが違う" ((judge true known p 0 { made with run := ran 1 "8\n" } (entry ++ own)).1 == .fail),
    mk "not-linked" "リンクできるはずのプログラムが、リンクできない" ((judge true known p 0 (failed (undefined "zq_plain")) "").1 == .fail),
    mk "no-sanitizer" "サニタイザのライブラリが、機械に無い（誤りとは区別する）" ((judge true known { p with linkOnly := true } 0 (failed "/usr/bin/ld: cannot find /usr/lib/libclang_rt.asan-x86_64.a: No such file or directory\n") "").1 == .notRun),
    mk "accepted" "内部だけの名前を、Cのソースから参照できた" ((judgeRefused refusal made).1 == .fail && (judgeRefused refusal (failed (undefined "zq_plain"))).1 == .pass),
    mk "refused-for-another" "別の名前が見つからない" ((judgeRefused refusal (failed (undefined "zq_other"))).1 == .fail)]

/--
検証項目。

`minCases` は、サニタイザのランタイムのライブラリが無いLinuxで検証できる数である。
-/
def item : Item := { id := itemId, minCases := (programs.filter fun p => !p.macOnly && !p.linkOnly).length, tool := some check, negative := some negatives }

#guard (Gen.dedup (programs.map (·.tag))).length == programs.length
#guard item.minCases == 38

end CmVerify.Items.Nat.Sym01
