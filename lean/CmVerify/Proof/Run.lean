import CmVerify.Proof.Emit
import CmVerify.Backend.Progress
import CmVerify.Report.Result
import CmVerify.Str

/-!
# 生成した定理をLeanで確かめる

定理のファイルを `lean` で確かめ、出力から定理ごとの結果を読む。

- エラーが無く、`#print axioms` が許した公理だけを挙げていれば、証明できたとする
- `bv_decide` が反例を出したら、反例の値を取り出す（実行で確かめるのは呼び出し側）
- `bv_decide` が時間切れになったら、証明していないとする
-/

namespace CmVerify.Proof

open CmVerify.Gen CmVerify.Report CmVerify.Backend

/-- 証明が依存してよい公理（Leanの標準の公理） -/
def allowedAxioms : List String := ["propext", "Classical.choice", "Quot.sound"]

/--
`bv_decide` が足す公理かどうか。
`bv_decide` はSATソルバの出したLRATの証明を、Leanで証明済みの検査器をコンパイルして動かして確かめ、その結果を定理ごとの公理（`<定理>._native.bv_decide.ax_<番号>`）にする。
この公理を許すことは、Leanのコンパイラがその検査器を正しくコンパイルすることを信頼することにあたる。
-/
def isBvDecideAxiom (thm : String) (ax : String) : Bool :=
  ax.startsWith s!"{thm}._native.bv_decide.ax_"

/-- 定理の結果 -/
inductive Verdict where
  | proved (axioms : List String)
  /-- 反例（変数の名前と値の表記） -/
  | counterexample (assign : List (String × String)) (msg : String)
  | timeout
  | error (msg : String)
  /-- 確かめる手順が失敗した（証明も反例も得られない） -/
  | broken (why : String)
  /-- 確かめなかった -/
  | skipped (why : String)
  deriving Repr, Inhabited

/-- Leanの出力の1つのメッセージ -/
structure Msg where
  line : Nat
  severity : String
  text : String
  deriving Inhabited

/-- `path:line:col: severity: text` の形の見出しを読む -/
def parseHead (l : String) : Option (Nat × String × String) :=
  match l.splitOn ": " with
  | pos :: sev :: rest =>
    let parts := pos.splitOn ":"
    if parts.length < 3 then none
    else
      match (parts[parts.length - 2]!).toNat? with
      | some n =>
        if sev == "error" || sev == "warning" || sev == "info" then some (n, sev, ": ".intercalate rest) else none
      | none => none
  | _ => none

/-- Leanの出力をメッセージに分ける -/
def parseMessages (out : String) : List Msg :=
  let (msgs, cur) := (out.splitOn "\n").foldl (init := (#[], (none : Option Msg))) fun (acc, cur) l =>
    match parseHead l with
    | some (n, sev, text) =>
      let acc := match cur with
        | some m => acc.push m
        | none => acc
      (acc, some { line := n, severity := sev, text })
    | none =>
      match cur with
      | some m => (acc, some { m with text := m.text ++ "\n" ++ l })
      | none => (acc, none)
  (match cur with
   | some m => msgs.push m
   | none => msgs).toList

/-- `'NS.correct' depends on axioms: [a, b]` から公理の一覧を読む -/
def axiomsOf (out : String) (ns : String) : Option (List String) :=
  let key := s!"'{ns}.correct' depends on axioms: ["
  let key2 := s!"'{ns}.correct' does not depend on any axioms"
  let lines := out.splitOn "\n"
  if lines.any (Str.hasSub · key2) then some []
  else
    lines.findSome? fun l =>
      match l.splitOn key with
      | [_, rest] => some (Str.splitTrim ((rest.splitOn "]").headD "") ",")
      | _ => none

/-- 反例の割り当て（`x0 = 0xffffffff#32`）を読む -/
def parseAssignment (text : String) : List (String × String) :=
  (text.splitOn "\n").filterMap fun l =>
    match (Str.trim l).splitOn " = " with
    | [n, v] => if n.startsWith "x" || n.startsWith "b" then some (n, v) else none
    | _ => none

/-- 1つのファイルの出力から、定理ごとの結果を求める -/
def verdicts (out : String) (ranges : List (Thm × Nat × Nat)) : List (Thm × Verdict) :=
  let msgs := (parseMessages out).filter (·.severity == "error")
  ranges.map fun (t, s, e) =>
    let mine := msgs.filter fun m => s ≤ m.line && m.line ≤ e
    match mine.head? with
    | some m =>
      -- 扱えない式を未知の値に置き換えたときの反例は、IRの誤りを示すとは限らない
      if Str.hasSub m.text "potentially spurious counterexample" then
        (t, .error "ソルバが扱えない式を未知の値に置き換えたので、証明も反例も得られない")
      else if Str.hasSub m.text "counterexample" then (t, .counterexample (parseAssignment m.text) m.text)
      else if Str.hasSub m.text "timed out" then (t, .timeout)
      -- 引数の無い関数では、IRの値と意味論の値が違うと、前処理で主張が偽になって調べる式が残らない
      else if Str.hasSub m.text "None of the hypotheses are in the supported BitVec fragment" then
        (t, .error "主張が前処理で偽になった（IRの結果が意味論の値と違う）")
      else (t, .error ((m.text.splitOn "\n").headD m.text))
    | none =>
      match axiomsOf out t.ns with
      | some axs => (t, .proved axs)
      | none => (t, .error "公理の一覧が出力に無い")

/-- `lean` を直接の子プロセスとして動かすための設定 -/
structure LeanCommand where
  path : String
  env : Array (String × Option String)
  deriving Inhabited

/-- `lake env` の出力（`名前=値` の行の並び）を読む（`lake` は、値の無い変数も空の値で出す） -/
def parseEnv (text : String) : Array (String × Option String) :=
  ((text.splitOn "\n").filterMap fun l =>
    match l.splitOn "=" with
    | name :: v :: rest =>
      let value := "=".intercalate (v :: rest)
      some (name, if value.isEmpty then none else some value)
    | _ => none).toArray

#guard parseEnv "LEAN=/a/lean\nLEAN_CC=\nX=1=2\n" == #[("LEAN", some "/a/lean"), ("LEAN_CC", none), ("X", some "1=2")]

/--
`lake env` が作る環境変数を調べる（できなければ理由を返す）。
`lake env lean` で動かすと `lean` が孫になり、時間の上限で止めたときに残ってしまうので、環境変数だけをもらう。
-/
def findLean (leanDir : System.FilePath) (track : Option Track := none) : IO (Except String LeanCommand) := do
  let r ← match ← (runTracked track "`lake env` の実行" "lake" #["env"] (cwd := some leanDir)).toBaseIO with
    | .ok r => pure r
    | .error e => return .error s!"`lake` を動かせない: {e}"
  if r.halted then return .error s!"`lake env` が{r.halt.text}"
  let env := parseEnv r.stdout
  match r.code, env.find? (·.1 == "LEAN") with
  | some 0, some (_, some path) => pure (.ok { path, env })
  | _, _ => pure (.error s!"`lake env` で `lean` の場所を調べられない: {oneLine (Str.trim r.stderr)}")

/--
`lean` でファイルを確かめる。
上限で止めるときは、`lean` が動かすソルバ（`cadical`）も止める（ソルバの時間の上限は `lean` が見ているので、残ると、解き終わるまで動き続ける）。
-/
def checkFile (lean : LeanCommand) (leanDir : System.FilePath) (file : System.FilePath) (thms : List Thm) (timeoutMs : Nat)
    (track : Option Track := none) : IO (List (Thm × Verdict)) := do
  let text ← IO.FS.readFile file
  let r ← runTracked track s!"{file.fileName.getD ""} の証明" lean.path #[file.toString] (cwd := some leanDir) (timeoutMs := timeoutMs) (env := lean.env) (beforeKill := killChildren)
  if r.halted then
    let v := match r.halt with
      | .output _ => .broken s!"`lean` が{r.halt.text}"
      | .time | .pipe => .timeout
    pure (thms.map fun t => (t, v))
  else pure (verdicts (r.stdout ++ "\n" ++ r.stderr) (ranges text thms))

/-- 結果を行にする -/
def toRow (opt : Nat) (t : Thm) (v : Verdict) : Row :=
  let base : Row := { item := t.item, case := t.case.name, opt, method := .proof, outcome := .pass, detail := "" }
  match v with
  | .proved axs =>
    let thm := s!"{t.ns}.correct"
    let native := axs.filter (isBvDecideAxiom thm)
    let std := axs.filter (allowedAxioms.contains ·)
    let bad := axs.filter fun a => !allowedAxioms.contains a && !isBvDecideAxiom thm a
    let nativeNote := if native.isEmpty then "" else s!"、bv_decide の検査の実行 {native.length} 件"
    if bad.isEmpty then { base with detail := s!"定理 {thm}（公理: {", ".intercalate std}{nativeNote}）" }
    else { base with outcome := .fail, detail := s!"許していない公理に依存する: {", ".intercalate bad}" }
  | .counterexample assign _ =>
    { base with outcome := .fail, detail := s!"反例: {", ".intercalate (assign.map fun (n, v) => s!"{n} = {v}")}" }
  | .timeout => { base with outcome := .notRun, detail := "証明が時間切れ（証明していない）" }
  | .error msg => { base with outcome := .fail, detail := s!"定理を証明できない: {msg}" }
  | .broken why => { base with outcome := .fail, detail := s!"証明を確かめられない: {why}" }
  | .skipped why => { base with outcome := .notRun, detail := why }

end CmVerify.Proof
