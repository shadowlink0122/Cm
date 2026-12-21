import CmVerify.Proof.Emit
import CmVerify.Backend.Process
import CmVerify.Report.Result
import CmVerify.Target.Llvm.Parse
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
      if Str.hasSub m.text "counterexample" then (t, .counterexample (parseAssignment m.text) m.text)
      else if Str.hasSub m.text "timed out" then (t, .timeout)
      else (t, .error ((m.text.splitOn "\n").headD m.text))
    | none =>
      match axiomsOf out t.ns with
      | some axs => (t, .proved axs)
      | none => (t, .error "公理の一覧が出力に無い")

/-- `lean` でファイルを確かめる -/
def checkFile (leanDir : System.FilePath) (file : System.FilePath) (thms : List Thm) (timeoutMs : Nat) :
    IO (List (Thm × Verdict)) := do
  let text ← IO.FS.readFile file
  let r ← run "lake" #["env", "lean", file.toString] (cwd := some leanDir) (timeoutMs := timeoutMs)
  if r.timedOut then pure (thms.map fun t => (t, .timeout))
  else pure (verdicts (r.stdout ++ "\n" ++ r.stderr) (ranges text thms))

/-- 反例の値を、関数の引数の値にする -/
def counterArgs (op : Op) (assign : List (String × String)) : Option (List Val) :=
  op.params.zipIdx.mapM fun (t, i) =>
    match t with
    | .bool => (assign.lookup s!"b{i}").bind fun v => if v == "true" then some (Val.mk' .bool 1) else if v == "false" then some (Val.mk' .bool 0) else none
    | _ =>
      (assign.lookup s!"x{i}").bind fun v =>
        -- `0x1f#8` の形
        let hex := (v.splitOn "#").headD v
        let digits := if hex.startsWith "0x" then Str.dropFirst hex 2 else hex
        let n := digits.toList.foldl (fun acc c => acc * 16 + ((Llvm.Parse.hexVal c).getD 0)) 0
        some (ofBits t (BitVec.ofNat t.width n))

/-- 結果を行にする -/
def toRow (opt : Nat) (t : Thm) (v : Verdict) : Row :=
  let base : Row := { item := t.op.item, case := t.op.fname, opt, method := .proof, outcome := .pass, detail := "" }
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
  | .error msg => { base with outcome := .fail, detail := s!"定理を確かめられない: {msg}" }

end CmVerify.Proof
