import CmVerify.Backend.Native.Exec
import CmVerify.Proof.Run
import CmVerify.Report.Markdown
import CmVerify.Target.Llvm.Parse
import CmVerify.Target.Llvm.Translate

/-!
# nativeバックエンドの全ての入力についての証明

検証項目ごとに、証明の対象の関数を並べたCmのプログラムを `cm compile --lir-opt` でLLVM IRにし、関数ごとの定理を作って `lean` で確かめる。
わざと壊したIRについては、証明が通らなくなることを確かめる。
-/

namespace CmVerify.Backend.Native

open CmVerify.Gen CmVerify.Report CmVerify.Proof CmVerify.Llvm

/-- 証明の設定 -/
structure ProofConfig where
  cm : String
  /-- `lean/` のディレクトリ -/
  root : System.FilePath
  work : System.FilePath
  opts : List Nat
  jobs : Nat
  /-- 1つの定理の `bv_decide` の上限（秒） -/
  timeout : Nat
  deriving Inhabited

/-- 1つのファイルにまとめる定理の数の上限 -/
def chunkSize : Nat := 24

/-- `n` 個の定理のファイルを確かめる時間の上限（秒。CIのジョブの時間の上限より十分に短くするため、10分は超えない） -/
def fileTimeout (n timeout : Nat) : Nat := min (n * timeout * 2 + 300) 600

#guard fileTimeout 1 60 == 420
#guard fileTimeout chunkSize 60 == 600

/-- 確かめる定理のファイル -/
structure ProofFile where
  item : String
  opt : Nat
  path : System.FilePath
  thms : List Thm
  /-- わざと壊したIRの定理なら、名前空間と変異の対応 -/
  mutants : List (String × Mutant) := []
  deriving Inhabited

/-- 関数の定義の部分だけで文字列を置き換える -/
def mutateFunction (ir : String) (fname : String) (find replace : String) : Except String String := do
  let lines := ir.splitOn "\n"
  let some start := lines.findIdx? fun l => l.startsWith "define " && Str.hasSub l s!"@{fname}("
    | throw s!"IRに関数 @{fname} が無い"
  let some len := (lines.drop start).findIdx? (· == "}")
    | throw s!"関数 @{fname} の終わりが無い"
  let body := "\n".intercalate ((lines.drop start).take (len + 1))
  if !Str.hasSub body find then throw s!"関数 @{fname} に「{find}」が無い（IRの形が変わったので、変異を直す）"
  let body' := replace.intercalate (body.splitOn find)
  pure ("\n".intercalate (lines.take start ++ [body'] ++ lines.drop (start + len + 1)))

/-- 検証項目の、証明の対象の関数を並べたソースを書く（最適化レベルによらず、同じファイルを使う） -/
def writeSource (cfg : ProofConfig) (item : Item) : IO System.FilePath := do
  let dir := cfg.work / item.id / "proof"
  IO.FS.createDirAll dir
  let src := dir / "module.cm"
  IO.FS.writeFile src (proofModule item.proof)
  pure src

/-- 1つの検証項目と最適化レベルの、証明と、わざと壊したIRの検出を、理由 `why` で動かさなかったことにする -/
def skipProof (item : Item) (mutants : List Mutant) (opt : Nat) (why : String) : List Row × List MutantResult :=
  (item.proof.map fun c => { item := item.id, case := c.name, opt, method := .proof, outcome := .notRun, detail := why },
   (mutants.filter fun mu => mu.item == item.id && mu.kind == .ir).map fun mu =>
    { mutant := mu, opt := some opt, detected := false, detail := why, notRun := true })

/-- 1つの検証項目と最適化レベルについて、ソース `src` のIRを出して定理のファイルを書く -/
def prepare (cfg : ProofConfig) (item : Item) (src : System.FilePath) (mutants : List Mutant) (opt : Nat)
    (track : Track) : IO (List ProofFile × List Row × List MutantResult × List String) := do
  if let some why ← skipReason (some track) then
    let (rows, mres) := skipProof item mutants opt why
    return ([], rows, mres, [])
  let odir := cfg.work / item.id / "proof" / s!"O{opt}"
  match ← emitIr cfg.cm odir opt src (some track) with
  | .error e =>
    track.progress.problem .error s!"{item.id} -O{opt}" "" e
    pure ([], [], [], [s!"{item.id} -O{opt}: {e}"])
  | .ok ir =>
    let (m, _) := Parse.parseModule ir
    let mut thms : Array Thm := #[]
    let mut rows : Array Row := #[]
    for (c, i) in item.proof.zipIdx do
      match Translate.translate m c.name with
      | .ok r =>
        let ns := s!"T{i}"
        thms := thms.push { item := item.id, case := c, opt, ns, text := theoremText ns c r cfg.timeout }
      | .error e =>
        rows := rows.push { item := item.id, case := c.name, opt, method := .proof, outcome := .notRun,
                            detail := s!"IRを変換できない: {e}" }
    let mut files : Array ProofFile := #[]
    for (chunk, k) in (chunks chunkSize thms.toList).zipIdx do
      let path := odir / s!"theorems-{k + 1}.lean"
      IO.FS.writeFile path (assemble chunk)
      files := files.push { item := item.id, opt, path, thms := chunk }
    -- わざと壊したIRは、検出できる（証明が通らない）ことを確かめる
    let mut mres : Array MutantResult := #[]
    let mut mthms : Array (Mutant × Thm) := #[]
    for (mu, j) in (mutants.filter fun mu => mu.item == item.id && mu.kind == .ir).zipIdx do
      match item.proof.find? (·.name == mu.case) with
      | none => mres := mres.push { mutant := mu, opt := some opt, detected := false, detail := s!"証明の対象に {mu.case} が無い" }
      | some c =>
        match mutateFunction ir mu.case mu.find mu.replace with
        | .error e => mres := mres.push { mutant := mu, opt := some opt, detected := false, detail := e }
        | .ok ir' =>
          let (m', _) := Parse.parseModule ir'
          match Translate.translate m' mu.case with
          | .error e => mres := mres.push { mutant := mu, opt := some opt, detected := true, detail := s!"変換で止まる: {e}" }
          | .ok r =>
            let ns := s!"M{j}"
            mthms := mthms.push (mu, { item := item.id, case := c, opt, ns, text := theoremText ns c r cfg.timeout })
    if !mthms.isEmpty then
      let path := odir / "mutants.lean"
      IO.FS.writeFile path (assemble (mthms.toList.map (·.2)))
      files := files.push { item := item.id, opt, path, thms := mthms.toList.map (·.2), mutants := mthms.toList.map fun (mu, t) => (t.ns, mu) }
    pure (files.toList, rows.toList, mres.toList, [])

/-- 反例を実行で確かめ、結果の説明を返す -/
def confirm (cfg : ProofConfig) (t : Thm) (assign : List (String × String)) (track : Track) : IO String := do
  match t.case.confirm assign with
  | none => pure "実行で確かめられない"
  | some c =>
    if let some why ← skipReason (some track) then return s!"実行で確かめていない（{why}）"
    let o ← compileRun { cm := cfg.cm, dir := cfg.work / t.item / s!"confirm-O{t.opt}", opt := t.opt, track := some track }
      s!"confirm-{c.name}" (compose [c])
    match judgeAlone c o with
    | some why => pure s!"実行でも違う（{why}）"
    | none => pure "実行では一致した（意味論か変換の誤りを疑う）"

/-- わざと壊したIRの定理の結果から、検出できたかどうかを決める -/
def mutantVerdict (mu : Mutant) (opt : Nat) (v : Verdict) : MutantResult :=
  let notRun := match v with
    | .skipped _ => true
    | _ => false
  let (detected, detail) := match v with
    | .proved _ => (false, "証明が通ってしまう")
    | .counterexample assign _ => (true, s!"反例 {", ".intercalate (assign.map fun (n, x) => s!"{n} = {x}")}")
    | .timeout => (false, "証明が時間切れ")
    | .error msg => (true, s!"証明が通らない: {msg}")
    | .broken why => (false, s!"証明を確かめられない: {why}")
    | .skipped why => (false, why)
  { mutant := mu, opt := some opt, detected, detail, notRun }

/-- 証明の段階の名前（`proveItems` が始める順） -/
def proofStages : List String := ["証明の準備", "証明"]

/--
検証項目の並びについて、全ての入力についての証明と、わざと壊したIRの検出を行う。
`known` は、進み具合の出力で、新しい失敗かどうかを決めるために使う。
-/
def proveItems (cfg : ProofConfig) (p : Progress) (known : List Known) (items : List Item) (mutants : List Mutant) :
    IO (List Row × List MutantResult × List String) := do
  let mut files : Array ProofFile := #[]
  let mut rows : Array Row := #[]
  let mut mres : Array MutantResult := #[]
  let mut errors : Array String := #[]
  -- 同じ項目の、違う最適化レベルの準備は、同時に動いて同じソースを読むので、ソースは先に書いておく
  let sources ← (items.filter (!·.proof.isEmpty)).mapM fun item => do pure (item, ← writeSource cfg item)
  let targets := sources.flatMap fun (item, src) => cfg.opts.map fun opt => (item, src, opt)
  let lean ← if targets.isEmpty then pure (.error "証明の対象が無い") else
    p.track "全体" "`lean` の場所の確認" fun t => findLean cfg.root (some t)
  if let .error e := lean then
    p.problem .error "" "" e
    errors := errors.push e
  let functions := (sources.map (·.1.proof.length)).foldl (· + ·) 0
  let prepared ← p.stage proofStages[0]! "IR" s!"{functions} 個の関数（{sources.length} 項目）× 最適化 {cfg.opts}" targets.length do
    parMap cfg.jobs targets fun (item, src, opt) => p.track s!"{item.id} -O{opt}" "定理の生成" fun t => do
      let r@(_, _, found, _) ← prepare cfg item src mutants opt t
      found.forM p.mutant
      p.finish item.id []
      pure r
  for (f, r, m, e) in prepared do
    files := files ++ f.toArray
    rows := rows ++ r.toArray
    mres := mres ++ m.toArray
    errors := errors ++ e.toArray
  let judged := fun (r : Row) => (r, classify known r)
  let counts := sources.map fun (item, _) => (item.id, (files.filter (·.item == item.id)).size)
  let theorems := (files.map (·.thms.length)).foldl (· + ·) 0
  let (proved, broken) ← p.stage proofStages[1]! "ファイル" s!"{theorems} 個の定理（{files.size} 個のファイル、{sources.length} 項目）" files.size (items := counts) do
    -- IRを変換できなかった関数は定理のファイルに無いので、先に数える（ファイルが1つも無い項目は、ここで終わる）
    for (id, _) in counts do
      p.finish id ((rows.toList.filter (·.item == id)).map judged) (units := 0)
    let checked ← parMap cfg.jobs files.toList fun f => p.track s!"{f.item} -O{f.opt}" s!"{f.path.fileName.getD ""} の準備と判定" fun t => do
      let vs ← match ← skipReason (some t), lean with
        | some why, _ => pure (f.thms.map fun thm => (thm, .skipped why))
        | none, .error e => pure (f.thms.map fun thm => (thm, .broken e))
        | none, .ok lean =>
          checkFile lean cfg.root (← IO.FS.realPath f.path) f.thms (fileTimeout f.thms.length cfg.timeout * 1000) (some t)
      let results := vs.map fun (t, v) =>
        match f.mutants.lookup t.ns with
        | some mu => (t, v, Sum.inr (mutantVerdict mu t.opt v))
        | none => (t, v, Sum.inl (toRow t.opt t v))
      for (_, _, r) in results do
        if let .inr m := r then p.mutant m
      p.finish f.item (results.filterMap fun (_, _, r) => match r with
        | .inl row => some (judged row)
        | .inr _ => none)
      pure results
    let mut proved : Array Row := #[]
    let mut broken : Array MutantResult := #[]
    for (t, v, r) in checked.flatten do
      match r with
      | .inr m => broken := broken.push m
      | .inl row =>
        let mut row := row
        if let .counterexample assign _ := v then
          let why ← p.track s!"{t.item} -O{t.opt}" s!"{t.case.name} の反例の確認" fun track => confirm cfg t assign track
          row := { row with detail := row.detail ++ "。" ++ why }
        proved := proved.push row
    pure (proved, broken)
  pure ((rows ++ proved).toList, (mres ++ broken).toList, errors.toList)

end CmVerify.Backend.Native
