import CmVerify.Backend.Native
import CmVerify.Gen.Compose
import CmVerify.Report.Known

/-!
# nativeバックエンドの実行の照合

検査をまとめたプログラムを動かし、標準出力と終了コードを期待と比べる。

- まとめたプログラムがコンパイルできないか、最後まで動かなければ、検査を半分に分けて動かし直し、原因の検査だけを失敗にする
  - 分けると全て一致するときは、まとまりの失敗として報告する（検査どうしで宣言の名前が重なっているか、まとめたときだけ起きる不具合なので、見逃さないため）
- 途中でプロセスが終わる検査（実行時エラーなど）と、プログラムの全体を指定した検査は、単独で動かす
- まとまりにCのソースがあれば、先にオブジェクトファイルにして、まとまりの全てのプログラムと一緒にリンクする
- まとまりにCmのモジュールがあれば、先に専用のフォルダへ書いて、まとまりの全てのプログラムを同じフォルダに置く
- 既知の失敗に登録した検査は、他の検査と分けて動かす
- 1つのまとまりで、時間か出力の量の上限に何度も達したら、残りの検査は動かさずに失敗にする（分け直すたびに上限まで待つと、とても長くなるため）
  - 回数は、まとめて動かす検査、単独で動かす検査、既知の失敗で分けて数える（ある種類の時間切れで、別の種類の検査が動かなくならないようにするため）
  - 動かさなかった検査は、既知の失敗に登録してあっても、新しい失敗にする（成功するようになったことを見逃さないため）
- 検証の全体の時間の上限を過ぎたら、残りの検査は動かさずに未実施にする
-/

namespace CmVerify.Backend.Native

open CmVerify.Gen CmVerify.Report

/-- 終了コードの表記（シグナルで止まったときの値には、その番号を添える） -/
def showCode (c : Option UInt32) : String :=
  match c with
  | some n => if n > 128 && n < 160 then s!"{n}（128 + シグナル {n - 128}）" else toString n
  | none => "時間切れ"

/--
コンパイラの内部の失敗を伝える文面。
プログラムの誤りを伝える診断ではないが、警告の行と合わさると、期待する文字列（`error: ` と ` --> `）がそろうことがある。
-/
def internalFailures : List String :=
  ["LLVM module verification failed", "Code generation subprocess", "Code generation timeout", "Code generation aborted", "Output size exceeded", "Linking failed"]

/-- コンパイラが拒否するはずの検査を判定する -/
def judgeReject (diags : List String) (o : RunOut) : Option String :=
  match o.compileError, o.compileCode with
  | none, _ => some "コンパイラが拒否するはずのプログラムが、コンパイルできた"
  | some why, none => some why
  | some _, some code =>
    -- 診断を出しても、終了コードが `0` なら、呼び出した側（`make` やCI）には成功に見える
    if code == 0 then some s!"コンパイラが、実行ファイルを作らずに、終了コード 0 で終わった: {firstLines o.compileOutput}"
    else if code ≥ 128 then some s!"コンパイラが異常終了した（終了コード {showCode (some code)}）: {firstLines o.compileOutput}"
    else if (Str.trim o.compileOutput).isEmpty then some s!"コンパイラが診断を出さずに失敗した（終了コード {code}）"
    else if let some l := (o.compileOutput.splitOn "\n").find? fun l => internalFailures.any (Str.hasSub l ·) then some s!"コンパイラが、内部の失敗で止まった: {Str.trim l}"
    else
      match diags.find? fun d => !Str.hasSub o.compileOutput d with
      | some d => some s!"コンパイラの診断に「{d}」が無い: {firstLines o.compileOutput}"
      | none => none

/-- 単独で動かした検査を判定する（一致すれば `none`、違えば理由） -/
def judgeAlone (c : ExecCase) (o : RunOut) : Option String :=
  match c.ending, o.compileError with
  | .reject diags, _ | .rejectOr diags, some _ => judgeReject diags o
  | _, some why => some why
  | _, none =>
    if o.run.halted then some s!"実行が{o.run.halt.text}"
    else
      let lines := outputLines o.run.stdout
      let (actual, ended) :=
        if c.whole.isSome then (lines, true)
        else
          let (segs, ended) := segments lines
          (((segs.find? (·.1 == 1)).map (·.2)).getD [], ended)
      let errNote := if o.run.stderr.isEmpty then "" else s!"、標準エラー出力: {firstLines o.run.stderr 2}"
      -- 途中で止まった検査の、止まるまでの出力と標準エラー出力を確かめる
      let stopped := fun (errs : List String) =>
        if c.whole.isNone && ended then some "途中で止まるはずの検査が最後まで実行された"
        else
          match errs.find? fun e => !Str.hasSub o.run.stderr e with
          | some e => some s!"標準エラー出力に「{e}」が無い{errNote}"
          | none => compareLines c.expect actual
      match c.ending with
      | .normal | .rejectOr _ =>
        if o.run.code != some 0 then some s!"終了コードが違う（期待 0、実際 {showCode o.run.code}{errNote}）"
        else if !ended then some "最後まで実行されなかった"
        else compareLines c.expect actual
      | .stop code errs =>
        if o.run.code != some (UInt32.ofNat code) then
          some s!"終了コードが違う（期待 {code}、実際 {showCode o.run.code}{errNote}）"
        else stopped errs
      | .abort errs =>
        if o.run.code == some 0 then some s!"異常終了するはずの検査が、終了コード 0 で終わった{errNote}"
        else stopped errs
      -- 拒否するはずの検査は、上で判定している
      | .reject _ => none

/-- まとめて動かした結果を検査ごとに判定する（最後まで動かなかったら `none`） -/
def judgeTogether (cases : List ExecCase) (o : RunOut) : Option (List (ExecCase × Option String)) :=
  if o.compileError.isSome || o.run.code != some 0 then none
  else
    let (segs, ended) := segments (outputLines o.run.stdout)
    if !ended then none
    else some (cases.zipIdx.map fun (c, i) =>
      (c, compareLines c.expect (((segs.find? (·.1 == i + 1)).map (·.2)).getD [])))

/-- まとめて動かしたプログラムが、最後まで動かなかった理由（時間か出力の量の上限に達したときは、機械の速さで変わるので `none`） -/
def whyIncomplete (o : RunOut) : Option String :=
  if o.halt.isSome then none
  else o.compileError <|> some s!"最後まで実行されなかった（終了コード {showCode o.run.code}）"

/-- 1つの検査の結果 -/
inductive CaseResult where
  | pass
  /-- 受理するかどうかを文書が決めていないプログラムを、コンパイラが拒否した（診断の行） -/
  | refused (diag : String)
  | fail (why : String)
  /-- 同じまとまりのプログラムが何度も上限に達したので、動かさずに失敗にした -/
  | untried (why : String)
  | notRun (why : String)

/-- 判定（違えばその理由）を結果にする -/
def CaseResult.ofJudge : Option String → CaseResult
  | none => .pass
  | some why => .fail why

/--
`n` 個の検査を動かす間に、時間か出力の量の上限にこの回数だけ達したら、残りを動かさない。
半分ずつに分けて、終わらない検査を1つに絞るまでに、`n` の2を底とする対数（切り上げ）より1つ多い回数だけ達するので、それより多くする。
-/
def haltLimit (n : Nat) : Nat := n.log2 + 3

/-- 時間か出力の量の上限に達した回数の記録 -/
structure Halts where
  /-- この回数だけ達したら、残りを動かさない -/
  limit : Nat
  /-- 達したプログラムの名前（新しいものが先） -/
  names : IO.Ref (List String)

def Halts.new (limit : Nat) : IO Halts := do pure { limit, names := ← IO.mkRef [] }

/-- まとまりの次のプログラムを動かす（動かさないなら、残りの検査の結果を返す） -/
def runNext (cfg : ExecConfig) (halts : Halts) (name source : String) : IO (Except CaseResult RunOut) := do
  if let some why ← skipReason cfg.track then return .error (.notRun why)
  let names ← halts.names.get
  if names.length ≥ halts.limit then
    return .error (.untried s!"同じまとまりのプログラムが、時間か出力の上限に {halts.limit} 回達したので、動かしていない（最後に達したもの: {names.headD ""}）")
  let o ← compileRun cfg name source
  if o.halt.isSome then halts.names.modify (name :: ·)
  pure (.ok o)

/-- 1つの検査を単独で動かして判定する -/
def runAlone (cfg : ExecConfig) (halts : Halts) (name : String) (c : ExecCase) : IO (ExecCase × CaseResult) := do
  match ← runNext cfg halts name (compose [c]) with
  | .error r => pure (c, r)
  | .ok o => pure (c, match c.ending, judgeAlone c o with
    | _, some why => .fail why
    | .rejectOr (d :: _), none =>
      if o.compileError.isSome then .refused (((o.compileOutput.splitOn "\n").find? (Str.hasSub · d)).getD "") else .pass
    | _, none => .pass)

/-- まとめると最後まで動かないのに、分けると全て一致したプログラムの記録（名前と、まとめたときの理由） -/
abbrev Splits := IO.Ref (List (String × String))

/-- 検査の並びを動かして判定する（`fuel` は分け直す回数の上限） -/
def runCases (cfg : ExecConfig) (halts : Halts) (splits : Splits) (name : String) : Nat → List ExecCase → IO (List (ExecCase × CaseResult))
  | _, [] => pure []
  | _, [c] => do pure [← runAlone cfg halts name c]
  | 0, cases => pure (cases.map fun c => (c, .fail "まとめて動かすと最後まで動かず、分けても確かめられなかった"))
  | fuel + 1, cases => do
    match ← runNext cfg halts name (compose cases) with
    | .error r => pure (cases.map fun c => (c, r))
    | .ok o =>
      match judgeTogether cases o with
      | some rs => pure (rs.map fun (c, v) => (c, .ofJudge v))
      | none =>
        let half := cases.length / 2
        let before := (← splits.get).length
        let a ← runCases cfg halts splits s!"{name}-a" fuel (cases.take half)
        let b ← runCases cfg halts splits s!"{name}-b" fuel (cases.drop half)
        let passed := (a ++ b).all fun (_, r) => r matches .pass
        -- 記録するのは、分けると一致する一番小さい組だけにする
        if let some why := whyIncomplete o then
          if passed && (← splits.get).length == before then splits.modify ((name, why) :: ·)
        pure (a ++ b)

/-- 結果を行にする -/
def execRow (item : String) (opt : Nat) (c : ExecCase) (result : CaseResult) : Row :=
  let n := c.expect.length
  let undecided := "（受理するかどうかを、文書は決めていない）"
  let (outcome, detail) : Outcome × String := match result with
    | .fail why | .untried why => (.fail, why)
    | .notRun why => (.notRun, why)
    | .refused diag => (.pass, s!"コンパイラが拒否した{undecided}: {diag}")
    | .pass =>
      let unspec := (c.expect.filter (·.isUnspec)).length
      let unspecNote := if unspec == 0 then "" else s!"（うち値を規定しない {unspec} 行は、形だけを確かめた）"
      (.pass, match c.ending with
        | .normal => s!"出力 {n} 行が一致{unspecNote}"
        | .stop code _ => s!"出力 {n} 行が一致{unspecNote}、終了コード {code} で止まる"
        | .abort _ => s!"出力 {n} 行が一致{unspecNote}、0以外の終了コードで止まる（値は規定しない）"
        | .reject diags => s!"コンパイラが拒否し、診断に「{"」「".intercalate diags}」がある"
        | .rejectOr _ => s!"出力 {n} 行が一致{unspecNote}{undecided}")
  let untried := match result with
    | .untried _ => true
    | _ => false
  { item, case := c.name, opt, method := .exec, outcome, detail, count := n, untried }

/-- 分けると全て一致したプログラムを、失敗の行にする（組み合わせの名前は、プログラムのファイル名にする） -/
def splitRow (item : String) (opt : Nat) (name why : String) : Row :=
  { item, case := s!"{fileName name}.cm", opt, method := .exec, outcome := .fail
    detail := s!"まとめると最後まで動かないのに、分けると全ての検査が一致する（検査どうしの宣言の名前の重なりを調べる）: {why}" }

/-- まとまりのモジュールをフォルダに書く（前に動かしたときのモジュールが残っていると、無いはずのファイルを取り込めてしまうので、消してから書く） -/
def writeModules (dir : System.FilePath) (modules : List (String × String)) : IO Unit := do
  if ← dir.pathExists then IO.FS.removeDirAll dir
  for (path, text) in modules do
    let file := dir / path
    if let some parent := file.parent then IO.FS.createDirAll parent
    IO.FS.writeFile file text

/--
まとまりを動かす設定を作る（`tag` は、このまとまりのためのフォルダの名前の、先頭の部分）。

- Cmのモジュールがあれば、フォルダ `<tag>-m` に置いて、検査のプログラムも同じフォルダに置く
- `cm` を動かすフォルダの指定があれば、そのフォルダを作る
- Cのソースがあれば、フォルダ `<tag>-c` でオブジェクトファイルにする（できなければ理由を返す）
-/
def prepareBatch (cfg0 : ExecConfig) (b : Batch) (tag : String := fileName b.name) : IO (Except String ExecConfig) := do
  let mut cfg := { cfg0 with flags := b.flags, env := b.env }
  if !b.modules.isEmpty then
    cfg := { cfg with dir := cfg0.dir / s!"{tag}-m" }
    writeModules cfg.dir b.modules
  if let some start := b.start then
    cfg := { cfg with start := some (cfg.dir / start) }
    IO.FS.createDirAll (cfg.dir / start)
  match ← compileC (cfg0.dir / s!"{tag}-c") b.cSources cfg0.track with
  | .ok objects => pure (.ok { cfg with objects })
  | .error why => pure (.error why)

/-- 1つのまとまりを動かす（`known` は既知の失敗に登録した検査の名前） -/
def runBatch (cfg0 : ExecConfig) (item : String) (known : List String) (b : Batch) : IO (List Row) := do
  let all := fun (r : CaseResult) => b.cases.map fun c => execRow item cfg0.opt c r
  if let some why ← skipReason cfg0.track then return all (.notRun why)
  let cfg ← match ← prepareBatch cfg0 b with
    | .ok cfg => pure cfg
    -- Cのソースをオブジェクトファイルにできなければ、まとまりの全ての検査を失敗にする
    | .error why => return all (.fail why)
  let isKnown := fun (c : ExecCase) => known.contains c.name
  let alone := b.cases.filter (·.alone)
  let together := b.cases.filter (!·.alone)
  let knownCases := together.filter isKnown
  let rest := together.filter (!isKnown ·)
  let restHalts ← Halts.new (haltLimit rest.length)
  let aloneHalts ← Halts.new (haltLimit (alone.filter (!isKnown ·)).length)
  -- 終わらないことが既知の失敗になっている検査が何個かあっても、最後まで確かめられるように、上限を多くする
  let knownHalts ← Halts.new (3 * haltLimit (b.cases.filter isKnown).length)
  let splits : Splits ← IO.mkRef []
  let mut out : Array (ExecCase × CaseResult) := #[]
  out := out ++ (← runCases cfg restHalts splits b.name rest.length rest).toArray
  out := out ++ (← runCases cfg knownHalts splits s!"{b.name}-known" knownCases.length knownCases).toArray
  for c in alone do
    out := out.push (← runAlone cfg (if isKnown c then knownHalts else aloneHalts) s!"{b.name}-{c.name}" c)
  let whole := (← splits.get).reverse.map fun (name, why) => splitRow item cfg.opt name why
  pure ((out.toList.map fun (c, r) => execRow item cfg.opt c r) ++ whole)

/-- わざと壊したソースを動かした結果から、検出したかどうかと、その理由を決める -/
def judgeMutant (c : ExecCase) (o : RunOut) : Bool × String :=
  let isReject := match c.ending with
    | .reject _ | .rejectOr _ => true
    | _ => false
  match o.halt, o.compileError with
  -- 残った子プロセスが出力を閉じないのは、壊したことの効果とは限らない
  | some .pipe, _ => (false, s!"壊したソースを動かせない: {Halt.pipe.text}")
  | _, some why =>
    -- 拒否するはずの検査でなければ、コンパイルできない変異は、照合を試せていない
    if !isReject then (false, s!"壊したソースを動かせない: {why}") else verdict
  | _, none => verdict
where
  verdict := match judgeAlone c o with
    | some why => (true, why)
    | none => (false, "壊したソースでも照合が一致してしまう")

/-- ソースをわざと壊し、実行の照合が不一致になることを確かめる -/
def runSourceMutant (cfg0 : ExecConfig) (batches : List Batch) (m : Mutant) : IO (Bool × String) := do
  let found := batches.findSome? fun b => (b.cases.find? (·.name == m.case)).map fun c => (b, c)
  match found with
  | none => pure (false, s!"検査 {m.case} が無い")
  | some (b, c) =>
    -- 同じまとまりの検査を壊すものどうしを同時に動かしても、同じファイルに書かないように、フォルダを分ける
    let cfg ← match ← prepareBatch cfg0 b s!"mutant-{fileName m.name}" with
      | .ok cfg => pure cfg
      | .error why => return (false, why)
    let src := compose [c]
    if !Str.hasSub src m.find then
      pure (false, s!"検査 {m.case} のソースに「{m.find}」が無い（生成するプログラムが変わったので、変異を直す）")
    else
      let o ← compileRun cfg s!"mutant-{m.name}" (m.replace.intercalate (src.splitOn m.find))
      pure (judgeMutant c o)

end CmVerify.Backend.Native
