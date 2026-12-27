import CmVerify.Backend.Native
import CmVerify.Gen.Basic
import CmVerify.Item
import CmVerify.Items.Nat.Cpu01.Program

/-!
# NAT-CPU-01: 対象のCPU

nativeの実行ファイルが、どのCPUに合わせて作られるかを、利用者が知る手段と、変える手段が、説明のとおりに働くことを確かめる。
検証項目の説明は `docs/design/v0.18.0/lean-items/nat-cpu-01.md` にある。

方法は、道具を使う検査だけである。
1つのプログラム（`Cpu01/Program.lean`）を、環境変数 `CM_TARGET_CPU` と `CM_TARGET_FEATURES` を変えてコンパイルして、次のことを調べる。

- `CM_DUMP_TARGET=1` で出る行に、対象の機械、CPUの名前、機能の並びが、指定したとおりに現れる
- 実行ファイルが、その行の機械のもので、期待する出力を出す
- どの機械でも動くはずの設定では、x86-64の実行ファイルに、基本の命令だけがある（分割したリンクの経路では、既定の設定で作ったものがキャッシュにあるときも）
- 環境変数の説明が、`cm help` かチュートリアルにある

CPUの名前は命令セットごとに違うので、`cm` の実行ファイルのヘッダから、命令セットを読んで決める（Rosettaで動かすx86-64の `cm` は、x86-64の機械として扱う）。
-/

namespace CmVerify.Items.Nat.Cpu01

open CmVerify.Backend CmVerify.Backend.Native CmVerify.Report

def itemId : String := "NAT-CPU-01"

/-- 対象のCPUを表す行（`[CM_TARGET] triple=… cpu=… features=…`） -/
structure Target where
  triple : String
  cpu : String
  /-- 機能の並び（`+avx2` のような、符号の付いた名前） -/
  features : List String
  deriving Inhabited, BEq, Repr

def marker : String := "[CM_TARGET]"

/-- `key=値` の値 -/
def valueOf (key word : String) : Option String :=
  if word.startsWith (key ++ "=") then some (Str.dropFirst word (key.length + 1)) else none

/-- 行を読む（3つの値が、決まった順に並ぶ） -/
def targetOf (line : String) : Option Target :=
  match line.splitOn " " with
  | [m, t, c, f] =>
    match valueOf "triple" t, valueOf "cpu" c, valueOf "features" f with
    | some triple, some cpu, some features => if m == marker && !triple.isEmpty && !cpu.isEmpty then some { triple, cpu, features := (features.splitOn ",").filter (!·.isEmpty) } else none
    | _, _, _ => none
  | _ => none

#guard targetOf "[CM_TARGET] triple=arm64-apple-darwin25.5.0 cpu=apple-m1 features=" == some { triple := "arm64-apple-darwin25.5.0", cpu := "apple-m1", features := [] }
#guard targetOf "[CM_TARGET] triple=x86_64-pc-linux-gnu cpu=znver4 features=+avx2,-avx512f" == some { triple := "x86_64-pc-linux-gnu", cpu := "znver4", features := ["+avx2", "-avx512f"] }
#guard targetOf "[CM_TARGET] triple=x86_64-pc-linux-gnu cpu= features=" == none

/-- 出力にある、対象のCPUを表す行 -/
def targetLines (output : String) : List String := (output.splitOn "\n").filter (Str.hasSub · marker)

/-! ## 実行ファイルの命令セット -/

/-- 実行ファイルの先頭から、命令セットを読む（Mach-Oの64ビットと、ELFのリトルエンディアン） -/
def archOf (head : List UInt8) : Option String :=
  if head.take 4 == [0xCF, 0xFA, 0xED, 0xFE] then
    match (head.drop 4).take 4 with | [0x07, 0, 0, 1] => some "x86_64" | [0x0C, 0, 0, 1] => some "arm64" | _ => none
  else if head.take 4 == [0x7F, 0x45, 0x4C, 0x46] then
    match (head.drop 18).take 2 with | [0x3E, 0] => some "x86_64" | [0xB7, 0] => some "arm64" | _ => none
  else none

#guard archOf [0xCF, 0xFA, 0xED, 0xFE, 0x0C, 0, 0, 1, 0, 0] == some "arm64"
#guard archOf ([0x7F, 0x45, 0x4C, 0x46, 2, 1, 1] ++ List.replicate 9 0 ++ [3, 0, 0x3E, 0, 1]) == some "x86_64"
#guard archOf ("#!/bin/sh\n".toUTF8.toList) == none

/-- ファイルの先頭 -/
def headOf (path : System.FilePath) : IO (List UInt8) :=
  IO.FS.withFile path .read fun h => return (← h.read 20).toList

/-! ## 設定 -/

/-- 1件の設定 -/
structure Setting where
  tag : String
  cpu : Option String := none
  features : Option String := none
  /-- 対象のCPUを表す行を出させるか -/
  dump : Bool := true
  /-- LLVMが知らない名前か（拒否してもよい） -/
  unknown : Bool := false
  /-- どの機械でも動くはずの設定か -/
  portable : Bool := false
  /-- 分割したリンクの経路（`CM_MODULE_CODEGEN=1`）で作るか -/
  split : Bool := false
  /-- ビルドした機械のCPUの名前を、LLVMが知らないか -/
  unnamed : Bool := false
  deriving Inhabited

/-- 確かめる設定（CPUの名前と機能の名前は、命令セットごとに違う。名前は、その命令セットのどの機械でも動くものだけにする） -/
def settingsFor (arch : String) : List Setting :=
  let x86 := arch == "x86_64"
  let cpus := "generic" :: if x86 then ["x86-64", "x86-64-v2", "nehalem"] else ["cortex-a35", "cortex-a53", "cortex-a72"]
  let feature := if x86 then "+sse4.1" else "+crc"
  let base : Setting := { tag := "portable", cpu := some (if x86 then "x86-64" else "generic"), features := some "", portable := true }
  [{ tag := "default" }, { tag := "silent", dump := false },
   { tag := "features_none", features := some "" }, { tag := "features_one", features := some feature },
   { tag := "features_two", features := some (feature ++ (if x86 then ",-avx512f" else ",-sha2")) },
   base, { tag := "split", split := true }, { base with tag := "split_portable", split := true }]
  ++ cpus.map (fun c => { tag := s!"cpu_{c}", cpu := some c })
  ++ ["apple-m4", "cortex-m4", "nosuch"].map (fun c => { tag := s!"unknown_{c}", cpu := some c, unknown := true })
  ++ [{ tag := "unknown_feature", features := some "+nosuch", unknown := true }]

/-- 対象のCPUを表す行を、指定と比べる（誤りの理由を返す。分割したリンクの経路では、同じ行が何度か出る） -/
def lineFault (arch : String) (s : Setting) (output : String) : Option String :=
  let found := targetLines output
  match s.dump, if s.split then Gen.dedup found else found with
  | false, [] => none
  | false, l :: _ => some s!"`CM_DUMP_TARGET` を付けていないのに、行が出た: {l}"
  | true, [line] =>
    match targetOf line with
    | none => some s!"行の形が違う: {line}"
    | some t =>
      let isArch := (if arch == "arm64" then ["arm64-", "aarch64-"] else [arch ++ "-"]).any (t.triple.startsWith ·)
      let bothSigns := t.features.any (·.startsWith "+") && t.features.any (·.startsWith "-")
      let unsigned := t.features.filter fun f => !(f.startsWith "+" || f.startsWith "-")
      if !isArch then some s!"対象の機械が違う: {t.triple}"
      else if s.cpu.isSome && s.cpu != some t.cpu then some s!"指定したCPU `{s.cpu.getD ""}` ではなく、`{t.cpu}` になった"
      else if !unsigned.isEmpty then some s!"機能の名前に、符号が無い: {unsigned.headD ""}"
      else match s.features with
        | some f => if t.features == (f.splitOn ",").filter (!·.isEmpty) then none else some s!"指定した機能 `{f}` ではなく、`{",".intercalate t.features}` になった"
        -- 使える機能だけを並べると、CPUの名前が含意する機能が、使えない機械でも使われてしまう（arm64では、機能の並びが得られないことがある）
        | none =>
          -- LLVMが名前を知らないCPUでは、機能の並びが空になり、どの機械でも動く命令だけが使われる
          if arch != "x86_64" || bothSigns || (s.unnamed && t.features.isEmpty) then none else some "使える機能と使えない機能が、`+` と `-` を付けて並んでいない"
  | true, ls => some s!"対象のCPUを表す行が、1種類ではなく {ls.length} 行ある"

/-! ## x86-64の基本の命令 -/

/-- SSE3より後に足された命令の名前（ベクトルの命令は、`v` で始まる名前になるので、別に調べる） -/
def newer : List String := ["pmulld", "pmuldq", "pshufb", "palignr", "haddps", "haddpd", "phaddd", "phaddw", "pabsb", "pabsw", "pabsd", "ptest", "pinsrb", "pinsrd", "pinsrq", "pextrb", "pextrd", "pextrq", "pblendw", "blendps", "blendpd", "blendvps", "blendvpd", "roundss", "roundsd", "roundps", "roundpd", "dpps", "packusdw", "pcmpgtq", "pcmpeqq", "popcnt", "tzcnt", "lzcnt", "andn", "bextr", "blsr", "blsi", "blsmsk", "mulx", "shlx", "shrx", "sarx", "rorx", "pdep", "pext", "movbe", "crc32", "lddqu", "movddup", "movshdup", "movsldup"]

/-- 命令の名前か（末尾に、大きさの文字が付くことがある。`popcntq` など） -/
def isNewer (name : String) : Bool :=
  let stem := if ["b", "w", "l", "q"].any (name.endsWith ·) then Str.dropLast name 1 else name
  (name.startsWith "v" && !["verr", "verw"].contains name) || name.startsWith "pmovsx" || name.startsWith "pmovzx" || name.startsWith "pmaxs" && name != "pmaxsw" || name.startsWith "pmins" && name != "pminsw" || newer.contains name || newer.contains stem

#guard ["pmulld", "vaddps", "popcntq", "pmovsxdq", "sarxl", "pmaxsd"].all isNewer
#guard ["addps", "paddd", "pmuludq", "movups", "pmaxsw", "callq", "sarl", "cvtsi2sdl", "endbr64"].all (!isNewer ·)

/--
`objdump -d --no-show-raw-insn` の出力にある命令を、関数の名前と、命令の名前の組にする。
関数は `アドレス <名前>:` の行で始まり、命令は `アドレス: 命令 引数` の形の行にある。
-/
def codeOf (listing : String) : List (String × String) :=
  let isHex (t : String) : Bool := !t.isEmpty && t.toList.all fun c => c.isDigit || ('a' ≤ c && c ≤ 'f')
  let step := fun (acc : String × List (String × String)) (line : String) =>
    let words := ((line.map fun c => if c == '\t' then ' ' else c).splitOn " ").filter (!·.isEmpty)
    match words with
    | [address, label] => if isHex address && label.startsWith "<" then (Str.dropLast (Str.dropFirst label 1) 2, acc.2) else more acc words
    | _ => more acc words
  ((listing.splitOn "\n").foldl step ("", [])).2.reverse
where
  more (acc : String × List (String × String)) : List String → String × List (String × String)
    | address :: name :: _ => if address.endsWith ":" && (Str.dropLast address 1).toList.all (fun c => c.isDigit || ('a' ≤ c && c ≤ 'f')) then (acc.1, (acc.1, name) :: acc.2) else acc
    | _ => acc

/-- 利用者のプログラムの関数の名前（Mach-Oでは、先頭に `_` が付く） -/
def functions : List String := ["main", "bits", "half", "scale", "mix"].flatMap fun n => [n, "_" ++ n]

/--
どの機械でも動くはずの実行ファイルの、調べる命令。
ELFでは全ての命令、Mach-Oでは利用者のプログラムの関数の命令にする（macOSのclangは、ランタイムを、IntelのMacの全てが持つSSE4.1までの命令で作る）。
-/
def portableCode (listing : String) : List String :=
  ((codeOf listing).filter fun (f, _) => Str.hasSub listing "file format elf" || functions.contains f).map (·.2)

def newerIn (listing : String) : List String := Gen.dedup ((portableCode listing).filter isNewer)

def elfSample : String := "\nmix:     file format elf64-x86-64\n\n\nDisassembly of section .text:\n\n0000000000001139 <main>:\n    1139:\tpush   %rbp\n    113a:\tpmulld %xmm0,%xmm1\n\n0000000000001150 <cm_text>:\n    1150:\tpopcnt %rax,%rax\n    1154:\tret\n"
def machoSample : String := "\nmix:\tfile format mach-o 64-bit x86-64\n\nDisassembly of section __TEXT,__text:\n\n0000000100000460 <_main>:\n100000460:     \tvpaddd\t%ymm0, %ymm1, %ymm1\n100000464:     \tretq\n\n0000000100000470 <_cm_text>:\n100000470:     \tpshufb\t%xmm0, %xmm1\n"

#guard codeOf elfSample == [("main", "push"), ("main", "pmulld"), ("cm_text", "popcnt"), ("cm_text", "ret")]
#guard newerIn elfSample == ["pmulld", "popcnt"]
#guard newerIn machoSample == ["vpaddd"] && (portableCode machoSample).length == 2

/-! ## 判定 -/

/-- コンパイルと実行の結果（`run` は、実行ファイルがあるときだけある。`listing` は、逆アセンブルした結果） -/
structure Seen where
  compile : ProcOut
  /-- 実行ファイルの命令セット -/
  made : Option String := none
  run : Option ProcOut := none
  listing : Option (Except String String) := none
  deriving Inhabited

def judge (arch : String) (s : Setting) (o : Seen) : Except String String :=
  let output := o.compile.stderr ++ o.compile.stdout
  let shown (v : Option String) : String := match v with | none => "なし" | some "" => "空" | some t => s!"`{t}`"
  let spec := s!"CPUの指定: {shown s.cpu}、機能の指定: {shown s.features}"
  match o.compile.code, o.run with
  | none, _ => .error "コンパイルが終わらない"
  | some 0, none => .error "コンパイルは成功を返したが、実行ファイルが無い"
  | some 0, some r =>
    if r.code != some 0 || r.stdout != String.join (lines.map (· ++ "\n")) then
      .error s!"動作が違う（終了コード {r.code.map toString |>.getD "時間切れ"}）: {firstLines (r.stdout ++ r.stderr) 6}"
    else if o.made != some arch then .error s!"実行ファイルの命令セットが、`{arch}` ではなく `{o.made.getD "不明"}` である"
    else if s.unknown then .ok s!"期待どおりに動いた（{spec}）"
    else match lineFault arch s output, o.listing with
      | some why, _ => .error why
      | none, none => .ok s!"期待どおりに動いた（{spec}）"
      | none, some (.error why) => .error why
      | none, some (.ok listing) =>
        let found := newerIn listing
        if (portableCode listing).isEmpty then .error "逆アセンブルした結果に、命令が無い"
        else if !found.isEmpty then .error s!"基本の命令ではないものがある: {", ".intercalate found}"
        else .ok s!"期待どおりに動き、{(portableCode listing).length} 個の命令は、全て基本の命令である（{spec}）"
  | some k, r =>
    if s.unknown && r.isNone && k < 128 then .ok s!"エラーになった（終了コード {k}、{spec}）"
    else .error s!"コンパイルできない（終了コード {k}）: {firstLines output}"

/-! ## 動かし方 -/

def perform (ctx : ToolCtx) (arch : String) (s : Setting) (opt : Nat) : IO Row := do
  let top := ctx.work / s!"O{opt}" / s.tag
  IO.FS.createDirAll top
  -- 動かすフォルダを変えるので、絶対パスにする
  let dir ← IO.FS.realPath top
  let src := dir / "mix.cm"
  let exe := dir / "mix"
  IO.FS.writeFile src source
  -- 呼び出した側の環境にある指定が、混ざらないようにする
  let env (cpu features : Option String) : Array (String × Option String) :=
    cleanEnv ++ #[("CM_TARGET_CPU", cpu), ("CM_TARGET_FEATURES", features), ("CM_DUMP_TARGET", if s.dump then some "1" else none), ("CM_MODULE_CODEGEN", if s.split then some "1" else none)]
  -- 分割したリンクの経路のキャッシュは、動かしたフォルダの下にできる
  let compile (cpu features : Option String) : IO ProcOut :=
    run ctx.cm #["compile", s!"-O{opt}", "-o", exe.toString, src.toString] (cwd := some dir) (timeoutMs := 120000) (env := env cpu features)
  if s.split && s.portable then
    discard (compile none none)
    if ← exe.pathExists then IO.FS.removeFile exe
  let c ← compile s.cpu s.features
  let made ← exe.pathExists
  let r ← if made then some <$> run exe.toString #[] (timeoutMs := 20000) (env := cleanEnv) else pure none
  let listing ← if s.portable && arch == "x86_64" && made then
      let d ← run "objdump" #["-d", "--no-show-raw-insn", exe.toString] (env := cleanEnv)
      pure (some (if d.code == some 0 then .ok d.stdout else .error s!"`objdump` で読めない: {firstLines d.stderr}"))
    else pure none
  let kind ← if made then archOf <$> headOf exe else pure none
  return match judge arch s { compile := c, made := kind, run := r, listing } with
    | .ok proof => { item := itemId, case := s.tag, opt, method := .tool, outcome := .pass, detail := proof }
    | .error why => { item := itemId, case := s.tag, opt, method := .tool, outcome := .fail, detail := why }

/-- ビルドした機械のCPUの名前を、LLVMが知らないか（知らないときは、名前が `generic` になる） -/
def isUnnamed (ctx : ToolCtx) : IO Bool := do
  let top := ctx.work / "host"
  IO.FS.createDirAll top
  let dir ← IO.FS.realPath top
  IO.FS.writeFile (dir / "mix.cm") source
  let env := cleanEnv ++ #[("CM_TARGET_CPU", none), ("CM_TARGET_FEATURES", none), ("CM_DUMP_TARGET", some "1"), ("CM_MODULE_CODEGEN", none)]
  let c ← run ctx.cm #["compile", "-O0", "-o", (dir / "mix").toString, (dir / "mix.cm").toString] (cwd := some dir) (timeoutMs := 120000) (env := env)
  return ((targetLines (c.stderr ++ c.stdout)).filterMap targetOf).any (·.cpu == "generic")

/-- 利用者向けの説明（`cm help` の出力と、チュートリアルの全てのページ） -/
def guides (ctx : ToolCtx) : IO String := do
  let help ← run ctx.cm #["help"] (env := cleanEnv)
  let root : System.FilePath := ".." / "docs" / "tutorials"
  let pages ← if ← root.pathExists then (← root.walkDir).toList.filterM fun p => return p.extension == some "md" && !(← p.isDir) else pure []
  return "\n".intercalate (help.stdout :: (← pages.mapM fun p => IO.FS.readFile p))

/-- 説明があるはずの環境変数 -/
def variables : List String := ["CM_TARGET_CPU", "CM_TARGET_FEATURES", "CM_DUMP_TARGET"]

def explained (guide name : String) : Except String String :=
  if Str.hasSub guide name then .ok s!"`{name}` の説明がある" else .error s!"`{name}` の説明が、`cm help` にもチュートリアルにも無い"

def check (ctx : ToolCtx) : IO (List Row) := do
  let arch := (archOf (← headOf ctx.cm)).getD ((platform.splitOn "-").getLastD "")
  let guide ← guides ctx
  let texts := variables.flatMap fun name => ctx.opts.map fun opt =>
    let (outcome, detail) := match explained guide name with | .ok proof => (Outcome.pass, proof) | .error why => (Outcome.fail, why)
    { item := itemId, case := s!"explained_{name}", opt, method := .tool, outcome, detail }
  let unnamed ← isUnnamed ctx
  let todo := (settingsFor arch).flatMap fun s => ctx.opts.map ({ s with unnamed }, ·)
  return (← parMap ctx.jobs todo fun (s, opt) => perform ctx arch s opt) ++ texts

/-! ## 誤りを検出できることの確認 -/

def negatives (_ : ToolCtx) : IO (List Negative) := do
  let mk (name why : String) (detected : Bool) : Negative := { name, why, detected, detail := if detected then "想定どおりに判定した" else "想定と違う判定になった" }
  let ended (code : UInt32) (stdout stderr : String) : ProcOut := { code := some code, stdout, stderr }
  let right := ended 0 (String.join (lines.map (· ++ "\n"))) ""
  let dump (cpu features : String) : String := s!"[CM_TARGET] triple=x86_64-pc-linux-gnu cpu={cpu} features={features}\n"
  let seen (stderr : String) (listing : Option (Except String String) := none) : Seen := { compile := ended 0 "" stderr, made := some "x86_64", run := some right, listing }
  let ok (s : Setting) (o : Seen) : Bool := match judge "x86_64" s o with | .ok _ => true | .error _ => false
  let normal : Setting := { tag := "default" }
  let chosen : Setting := { tag := "cpu", cpu := some "x86-64" }
  let bare : Setting := { chosen with features := some "" }
  let code (line : String) : Option (Except String String) := some (.ok s!"0000000000001139 <main>:\n    1139:\t{line}\n")
  let twice : Setting := { normal with split := true }
  return [
    mk "right" "指定したとおりの行が出て、正しく動いた" (ok normal (seen (dump "znver4" "+avx2,-avx512f")) && ok bare (seen (dump "x86-64" "") (code "paddd  %xmm0,%xmm1"))),
    mk "no-line" "対象のCPUを表す行が出ない" (!ok normal (seen "")),
    mk "two-lines" "対象のCPUを表す行が、2回出る" (!ok normal (seen (dump "znver4" "+avx2,-avx512f" ++ dump "znver4" "+avx2,-avx512f"))),
    mk "two-targets" "分割したリンクの経路で、モジュールごとにCPUが違う" (!ok twice (seen (dump "znver4" "+avx2,-avx512f" ++ dump "generic" "+avx2,-avx512f")) && ok twice (seen (dump "znver4" "+avx2,-avx512f" ++ dump "znver4" "+avx2,-avx512f"))),
    mk "always" "付けていないのに、行が出る" (!ok { normal with dump := false } (seen (dump "znver4" "")) && ok { normal with dump := false } (seen "")),
    mk "other-cpu" "指定したCPUにならない" (!ok chosen (seen (dump "znver4" ""))),
    mk "other-machine" "対象の機械が違う" (!ok normal (seen "[CM_TARGET] triple=aarch64-linux-gnu cpu=generic features=\n")),
    mk "other-executable" "実行ファイルが、対象の行と違う機械のものである" (!ok normal { seen (dump "znver4" "+avx2,-avx512f") with made := some "arm64" }),
    mk "other-features" "指定した機能にならない" (!ok bare (seen (dump "x86-64" "+avx2,-avx512f") (code "ret"))),
    mk "only-enabled" "使える機能だけが並んでいる" (!ok normal (seen (dump "znver4" "+avx2,+sse3")) && !ok { normal with unnamed := true } (seen (dump "generic" "+avx2,+sse3"))),
    mk "no-features" "LLVMが名前を知っているCPUなのに、機能の並びが空である" (!ok normal (seen (dump "znver4" "")) && ok { normal with unnamed := true } (seen (dump "generic" ""))),
    mk "newer-code" "どの機械でも動くはずの実行ファイルに、新しい命令がある" (!ok bare (seen (dump "x86-64" "") (code "vpaddd %ymm0,%ymm1,%ymm1"))),
    mk "wrong-value" "知らない名前のCPUを受け入れて、値が違う" (!ok { chosen with unknown := true } { compile := ended 0 "" "", made := some "x86_64", run := some (ended 0 "0\n" "") }),
    mk "refused" "知らない名前のCPUを、エラーにした" (ok { chosen with unknown := true } { compile := ended 1 "" "unknown CPU" } && !ok chosen { compile := ended 1 "" "unknown CPU" }),
    mk "not-explained" "環境変数の説明が無い" ((explained "cm help\n-O<n>" "CM_TARGET_CPU" matches .error _) && (explained "CM_TARGET_CPU=x86-64" "CM_TARGET_CPU" matches .ok _))]

/-- 検証項目 -/
def item : Item := { id := itemId, minCases := 19, tool := some check, negative := some negatives }

-- 組み合わせの数は、どの命令セットでも同じで、名前は重ならない
#guard ["arm64", "x86_64"].all fun arch => (Gen.dedup ((settingsFor arch).map (·.tag))).length + variables.length == item.minCases

end CmVerify.Items.Nat.Cpu01
