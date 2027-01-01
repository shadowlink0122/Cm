import CmVerify.Backend.Native
import CmVerify.Gen.Basic
import CmVerify.Item
import CmVerify.Items.Nat.Link03.Names

/-!
# NAT-LINK-03: 出力先のパス

`cm compile -o` のパス、ソースのパス、カレントディレクトリの名前に、空白や引用符などの文字があっても、指定したとおりのパスに実行ファイルができて、動くことを確かめる。
検証項目の説明は `docs/design/v0.18.0/lean-items/nat-link-03.md` にある。

方法は、道具を使う検査だけである。

- `name_<文字>`、`folder_<文字>`、`whole_<文字>`、`split_<文字>`: `-o` のファイルの名前、フォルダの名前、絶対パス、分割の経路のファイルの名前
- `source_<文字>`、`from_<文字>`、`here_<文字>`: ソースのファイルの名前、ソースのフォルダの名前、カレントディレクトリの名前
- `form_<書き方>`、`keep_<もの>`、`refuse_<場所>`: パスの書き方、はじめからあったファイル、書き込めない出力先

1件ごとに、空のフォルダを作って、その中で `cm` を動かす。
-/

namespace CmVerify.Items.Nat.Link03

open CmVerify.Backend CmVerify.Backend.Native CmVerify.Report

def itemId : String := "NAT-LINK-03"

/-- 1回のコンパイルの結果 -/
structure Outcome where
  code : Option UInt32
  output : String
  /-- 新しくできたファイル（作業のフォルダからの相対パス） -/
  made : List String
  /-- はじめからあったファイルのうち、内容が変わったか、消えたもの -/
  changed : List String := []
  /-- 指定したパスの実行ファイルを動かした結果（実行ファイルが無ければ `none`） -/
  run : Option ProcOut
  deriving Inhabited

/-- 失敗の理由になる行（リンカの警告は除く） -/
def reason (output : String) : String :=
  match (output.splitOn "\n").filter (fun l => Str.hasSub l "rror") with
  | l :: _ => firstLines l
  | [] => firstLines output

/-- パスの一部が、シェルのコマンドとして実行されたか（実行されると、目印だけの行が出る） -/
def executed (output : String) : Bool := (output.splitOn "\n").any (·.startsWith mark)

/-- 指定したパスに実行ファイルができて、動いたか -/
def judgeMade (want : String) (o : Outcome) : Except String String :=
  let extra := o.made.filter (· != want)
  match o.code, o.run with
  | none, _ => .error "コンパイルが終わらない"
  | some code, r =>
    if executed o.output then .error s!"パスの一部が、シェルのコマンドとして実行された（終了コード {code}、指定したパスの実行ファイルは{if r.isSome then "ある" else "無い"}）"
    else if code != 0 then .error s!"コンパイルできない（終了コード {code}）: {reason o.output}"
    else match r with
      | none => .error "終了コード0で終わったが、指定したパスに実行ファイルが無い"
      | some r =>
        if r.code != some 0 || r.stdout != "ok\n" then .error s!"実行ファイルの動作が違う: {firstLines (r.stdout ++ r.stderr)}"
        else if !extra.isEmpty then .error s!"余分なファイルが {extra.length} 個できた"
        else if !o.changed.isEmpty then .error s!"はじめからあったファイル {"、".intercalate (o.changed.map (s!"`{·}`"))} が、変わったか、消えた"
        else .ok "指定したパスに実行ファイルができて、期待どおりに動いた（余分なファイルは無い）"

/-- 書き込めない出力先を、エラーにしたか -/
def judgeRefused (o : Outcome) : Except String String :=
  match o.code with
  | none => .error "コンパイルが終わらない"
  | some code =>
    if code == 0 then .error "書き込めない出力先なのに、終了コード0で終わった"
    else if code >= 128 then .error s!"コンパイラが異常終了した（終了コード {code}）"
    else if !o.changed.isEmpty then .error "はじめからあったファイルが、変わったか、消えた"
    else .ok s!"終了コード {code} で終わった: {reason o.output}"

def judge (j : Job) (o : Outcome) : Except String String :=
  match j.want with
  | some w => judgeMade w o
  | none => judgeRefused o

/-! ## 動かし方 -/

def mainText : String := "import std::io::println;\nimport ./part::{word};\n\nint main() {\n    println(word());\n    return 0;\n}\n"

def partText : String := "export string word() {\n    return \"ok\";\n}\n"

/-- 相対パスをつなぐ（空なら、もう片方だけにする） -/
def under (a b : String) : String := if a.isEmpty then b else if b.isEmpty then a else s!"{a}/{b}"

/-- フォルダの中のファイル（相対パス）。オブジェクトファイルのキャッシュのフォルダは除く -/
def filesIn (dir : System.FilePath) : IO (List String) := do
  let all ← dir.walkDir
  let files ← all.filterM fun p => return !(← p.isDir)
  return (files.toList.map fun p => (p.toString.drop (dir.toString.length + 1)).toString).filter (!·.startsWith ".tmp/")

def perform (ctx : ToolCtx) (j : Job) (opt : Nat) : IO Outcome := do
  let top := ctx.work / s!"O{opt}" / j.name
  IO.FS.createDirAll top
  let dir ← IO.FS.realPath top
  for f in j.folders do IO.FS.createDirAll (dir / f)
  let home := under j.cwd j.folder
  let given := [(under home j.source, mainText), (under home "part.cm", partText)] ++ j.files
  for (name, text) in given do IO.FS.writeFile (dir / name) text
  let before ← filesIn dir
  let out := match j.out with
    | some x => #["-o", if j.whole then s!"{dir}/{x}" else x]
    | none => #[]
  let env := cleanEnv.push ("CM_MODULE_CODEGEN", if j.split then some "1" else none)
  let c ← run ctx.cm (#["compile", s!"-O{opt}"] ++ out ++ #[under j.folder j.source]) (cwd := some (if j.cwd.isEmpty then dir else dir / j.cwd)) (timeoutMs := 120000) (env := env)
  let after ← filesIn dir
  let changed ← given.filterM fun (name, text) => do
    if j.want == some name then return false
    if !after.contains name then return true
    return (← IO.FS.readBinFile (dir / name)) != text.toUTF8
  let r ← match j.want with
    | some w => if after.contains w then some <$> run (dir / w).toString #[] (timeoutMs := 20000) (env := cleanEnv) else pure none
    | none => pure none
  return { code := c.code, output := c.stderr ++ c.stdout, made := after.filter (!before.contains ·), changed := changed.map (·.1), run := r }

def jobs (level : Gen.Level) : List Job :=
  outputs ++ inputs (match level with | .quick => few | .full => names) ++ forms

/-- 1件を動かして判定する（動かせないときは、理由を失敗として記録する） -/
def one (ctx : ToolCtx) (j : Job) (opt : Nat) : IO Row := do
  let verdict ← try pure (judge j (← perform ctx j opt)) catch e => pure (Except.error s!"動かせない: {e}")
  return match verdict with
    | .ok proof => { item := itemId, case := j.name, opt, method := .tool, outcome := .pass, detail := proof }
    | .error why => { item := itemId, case := j.name, opt, method := .tool, outcome := .fail, detail := why }

def check (ctx : ToolCtx) : IO (List Row) :=
  parMap ctx.jobs ((jobs ctx.level).flatMap fun j => ctx.opts.map (j, ·)) fun (j, opt) => one ctx j opt

/-! ## 誤りを検出できることの確認 -/

def negatives (_ : ToolCtx) : IO (List Negative) := do
  let mk (name why : String) (detected : Bool) : Negative := { name, why, detected, detail := if detected then "想定どおりに判定した" else "想定と違う判定になった" }
  let bad : Except String String → Bool := fun v => match v with | .error _ => true | .ok _ => false
  let ran (stdout : String) : ProcOut := { code := some 0, stdout, stderr := "" }
  let good : Outcome := { code := some 0, output := s!"✓ compilation complete: a;echo {mark} (5ms)\n", made := ["a"], run := some (ran "ok\n") }
  return [
    mk "good" "指定したとおりにできた（表示の中の目印は、実行ではない）" (!bad (judgeMade "a" good)),
    mk "no-file" "成功を返したが、実行ファイルが無い" (bad (judgeMade "a" { good with made := [], run := none })),
    mk "failed" "リンクに失敗した" (bad (judgeMade "a" { good with code := some 1, output := "clang++: error: no such file or directory: 'b'\n", made := ["a.o"], run := none })),
    mk "executed" "パスの一部が、コマンドとして実行された" (bad (judgeMade "a" { good with output := s!"{mark}\n" })),
    mk "extra" "別の名前のファイルが、余分にできた" (bad (judgeMade "a" { good with made := ["a", "b"] })),
    mk "output" "実行ファイルの出力が違う" (bad (judgeMade "a" { good with run := some (ran "") })),
    mk "changed" "はじめからあったファイルが消えた" (bad (judgeMade "a" { good with changed := ["a.o"] })),
    mk "endless" "コンパイルが終わらない" (bad (judgeMade "a" { good with code := none }) && bad (judgeRefused { good with code := none })),
    mk "accepted" "書き込めない出力先なのに、成功を返した" (bad (judgeRefused good)),
    mk "crashed" "書き込めない出力先で、コンパイラが異常終了した" (bad (judgeRefused { good with code := some 134 }))]

/-- 検証項目 -/
def item : Item := { id := itemId, minCases := 103, tool := some check, negative := some negatives }

#guard (Gen.dedup ((jobs .full).map (·.name))).length == (jobs .full).length
#guard (Gen.dedup (names.map (·.2))).length == names.length
#guard (jobs .quick).length == item.minCases
#guard (jobs .quick).all fun j => (jobs .full).any (·.name == j.name)

end CmVerify.Items.Nat.Link03
