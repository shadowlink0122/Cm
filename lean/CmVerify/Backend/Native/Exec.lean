import CmVerify.Backend.Native
import CmVerify.Gen.Compose
import CmVerify.Report.Known

/-!
# nativeバックエンドの実行の照合

検査をまとめたプログラムを動かし、標準出力と終了コードを期待と比べる。

- まとめたプログラムがコンパイルできないか、最後まで動かなければ、検査を半分に分けて動かし直し、原因の検査だけを失敗にする
- 途中でプロセスが終わる検査（実行時エラーなど）と、プログラムの全体を指定した検査は、単独で動かす
- まとまりにCのソースがあれば、先にオブジェクトファイルにして、まとまりの全てのプログラムと一緒にリンクする
- 既知の失敗に登録した検査は、他の検査と分けて動かす
-/

namespace CmVerify.Backend.Native

open CmVerify.Gen CmVerify.Report

/-- 終了コードの表記（シグナルで止まったときの値には、その番号を添える） -/
def showCode (c : Option UInt32) : String :=
  match c with
  | some n => if n > 128 && n < 160 then s!"{n}（128 + シグナル {n - 128}）" else toString n
  | none => "時間切れ"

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
    else
      match diags.find? fun d => !Str.hasSub o.compileOutput d with
      | some d => some s!"コンパイラの診断に「{d}」が無い: {firstLines o.compileOutput}"
      | none => none

/-- 単独で動かした検査を判定する（一致すれば `none`、違えば理由） -/
def judgeAlone (c : ExecCase) (o : RunOut) : Option String :=
  match c.ending, o.compileError with
  | .reject diags, _ => judgeReject diags o
  | _, some why => some why
  | _, none =>
    if o.run.timedOut then some "実行が時間切れ"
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
      | .normal =>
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

/-- 検査の並びを動かして判定する（`fuel` は分け直す回数の上限） -/
def runCases (cfg : ExecConfig) (name : String) : Nat → List ExecCase → IO (List (ExecCase × Option String))
  | _, [] => pure []
  | _, [c] => do
    let o ← compileRun cfg name (compose [c])
    pure [(c, judgeAlone c o)]
  | 0, cases => pure (cases.map fun c => (c, some "まとめて動かすと最後まで動かず、分けても確かめられなかった"))
  | fuel + 1, cases => do
    let o ← compileRun cfg name (compose cases)
    match judgeTogether cases o with
    | some r => pure r
    | none =>
      let half := cases.length / 2
      let a ← runCases cfg s!"{name}-a" fuel (cases.take half)
      let b ← runCases cfg s!"{name}-b" fuel (cases.drop half)
      pure (a ++ b)

/-- 判定を行にする -/
def execRow (item : String) (opt : Nat) (c : ExecCase) (verdict : Option String) : Row :=
  let n := c.expect.length
  match verdict with
  | none =>
    let unspec := (c.expect.filter (·.isUnspec)).length
    let unspecNote := if unspec == 0 then "" else s!"（うち値を規定しない {unspec} 行は、形だけを確かめた）"
    let detail := match c.ending with
      | .normal => s!"出力 {n} 行が一致{unspecNote}"
      | .stop code _ => s!"出力 {n} 行が一致{unspecNote}、終了コード {code} で止まる"
      | .abort _ => s!"出力 {n} 行が一致{unspecNote}、0以外の終了コードで止まる（値は規定しない）"
      | .reject diags => s!"コンパイラが拒否し、診断に「{"」「".intercalate diags}」がある"
    { item, case := c.name, opt, method := .exec, outcome := .pass, detail, count := n }
  | some why =>
    { item, case := c.name, opt, method := .exec, outcome := .fail, detail := why, count := n }

/-- まとまりを動かす設定を作る（Cのソースがあれば、フォルダ `cdir` でオブジェクトファイルにする。できなければ理由を返す） -/
def prepareBatch (cfg0 : ExecConfig) (b : Batch) (cdir : String := s!"{fileName b.name}-c") : IO (Except String ExecConfig) := do
  match ← compileC (cfg0.dir / cdir) b.cSources cfg0.track with
  | .ok objects => pure (.ok { cfg0 with flags := b.flags, env := b.env, objects })
  | .error why => pure (.error why)

/-- 1つのまとまりを動かす（`known` は既知の失敗に登録した検査の名前） -/
def runBatch (cfg0 : ExecConfig) (item : String) (known : List String) (b : Batch) : IO (List Row) := do
  let cfg ← match ← prepareBatch cfg0 b with
    | .ok cfg => pure cfg
    -- Cのソースをオブジェクトファイルにできなければ、まとまりの全ての検査を失敗にする
    | .error why => return b.cases.map fun c => execRow item cfg0.opt c (some why)
  let alone := b.cases.filter (·.alone)
  let together := b.cases.filter (!·.alone)
  let knownCases := together.filter (known.contains ·.name)
  let rest := together.filter (!known.contains ·.name)
  let mut out : Array (ExecCase × Option String) := #[]
  out := out ++ (← runCases cfg b.name rest.length rest).toArray
  out := out ++ (← runCases cfg s!"{b.name}-known" knownCases.length knownCases).toArray
  for c in alone do
    let o ← compileRun cfg s!"{b.name}-{c.name}" (compose [c])
    out := out.push (c, judgeAlone c o)
  pure (out.toList.map fun (c, v) => execRow item cfg.opt c v)

/-- ソースをわざと壊し、実行の照合が不一致になることを確かめる -/
def runSourceMutant (cfg0 : ExecConfig) (batches : List Batch) (m : Mutant) : IO (Bool × String) := do
  let found := batches.findSome? fun b => (b.cases.find? (·.name == m.case)).map fun c => (b, c)
  match found with
  | none => pure (false, s!"検査 {m.case} が無い")
  | some (b, c) =>
    -- 同じまとまりの検査を壊すものどうしを同時に動かしても、同じファイルに書かないように、フォルダを分ける
    let cfg ← match ← prepareBatch cfg0 b s!"mutant-{fileName m.name}-c" with
      | .ok cfg => pure cfg
      | .error why => return (false, why)
    let src := compose [c]
    if !Str.hasSub src m.find then
      pure (false, s!"検査 {m.case} のソースに「{m.find}」が無い（生成するプログラムが変わったので、変異を直す）")
    else
      let o ← compileRun cfg s!"mutant-{m.name}" (m.replace.intercalate (src.splitOn m.find))
      let isReject := match c.ending with
        | .reject _ => true
        | _ => false
      match o.compileError with
      | some why =>
        -- 拒否するはずの検査でなければ、コンパイルできない変異は、照合を試せていない
        if !isReject then return (false, s!"壊したソースを動かせない: {why}")
      | none => pure ()
      match judgeAlone c o with
      | some why => pure (true, why)
      | none => pure (false, "壊したソースでも照合が一致してしまう")

end CmVerify.Backend.Native
