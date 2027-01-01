import CmVerify.Backend.Native.Exec

/-!
# 実行の照合の判定の確認

ビルドのときに、具体的な実行の結果で判定を確かめる。
まとまりの残りを動かさなくなる条件は、終わらない実行ファイルを作る偽の `cm` で確かめる。
-/

namespace CmVerify.Backend.Native.Exec.Test

open CmVerify CmVerify.Backend CmVerify.Backend.Native CmVerify.Report

/-- 実行の結果を作る（終了コードが `none` なら時間切れ） -/
def ran (code : Option UInt32) (stdout : String) (stderr : String := "") : RunOut :=
  { compileError := none, run := { code, stdout, stderr } }

#guard cpuIn "[CM_TARGET] triple=arm64-apple-darwin25.5.0 cpu=apple-m1 features=\n" == some "apple-m1"
#guard cpuIn "ld: warning: a\n[CM_TARGET] triple=x86_64-pc-linux-gnu cpu=znver3 features=+avx2,-avx512f\n" == some "znver3"
#guard cpuIn "error: cpu=znver3\n" == none

/-- 決まった終了コードで止まる検査 -/
def stopping : ExecCase :=
  { name := "stop", expect := [Line.exact "before"], ending := .stop 1 ["division by zero"] }

#guard (judgeAlone stopping (ran (some 1) "#1\nbefore\n" "integer division by zero\n")).isNone
-- 終了コードが違う
#guard (judgeAlone stopping (ran (some 2) "#1\nbefore\n" "integer division by zero\n")).isSome
-- 最後まで動いたら、止まっていない
#guard (judgeAlone stopping (ran (some 1) "#1\nbefore\n#end\n" "integer division by zero\n")).isSome
-- 標準エラー出力に文字列が無い
#guard (judgeAlone stopping (ran (some 1) "#1\nbefore\n" "")).isSome
-- 止まるまでの出力が違う
#guard (judgeAlone stopping (ran (some 1) "#1\nafter\n" "integer division by zero\n")).isSome

/-- 終了コードを規定しない異常終了で止まる検査 -/
def aborting : ExecCase :=
  { name := "abort", expect := [Line.exact "before"], ending := .abort ["panic: stop"] }

-- シグナルで止まったときの値でも、他の0以外の値でも受け付ける
#guard (judgeAlone aborting (ran (some 133) "#1\nbefore\n" "panic: stop here\n")).isNone
#guard (judgeAlone aborting (ran (some 132) "#1\nbefore\n" "panic: stop here\n")).isNone
#guard (judgeAlone aborting (ran (some 1) "#1\nbefore\n" "panic: stop here\n")).isNone
-- 終了コードが `0` なら、異常終了していない
#guard (judgeAlone aborting (ran (some 0) "#1\nbefore\n" "panic: stop here\n")).isSome
-- 時間切れは、異常終了として受け付けない
#guard (judgeAlone aborting (ran none "#1\nbefore\n" "panic: stop here\n")).isSome
-- 最後まで動いたら、止まっていない
#guard (judgeAlone aborting (ran (some 133) "#1\nbefore\n#end\n" "panic: stop here\n")).isSome
-- 標準エラー出力に文字列が無い
#guard (judgeAlone aborting (ran (some 133) "#1\nbefore\n" "")).isSome
-- 止まるまでの出力が違う
#guard (judgeAlone aborting (ran (some 133) "#1\nafter\n" "panic: stop here\n")).isSome

/-- プログラムの全体を指定して、異常終了で止まる検査 -/
def abortingWhole : ExecCase :=
  { name := "abort-whole", whole := some "int main() { return 0; }", expect := [Line.exact "before"], ending := .abort }

-- プログラムの全体を指定した検査は、目印の行を使わない
#guard (judgeAlone abortingWhole (ran (some 134) "before\n")).isNone
#guard (judgeAlone abortingWhole (ran (some 0) "before\n")).isSome
#guard (judgeAlone abortingWhole (ran (some 134) "")).isSome

/-- コンパイラが拒否するはずの検査 -/
def rejecting : ExecCase :=
  { name := "reject", expect := [], ending := .reject ["Type mismatch"] }

/-- コンパイルできなかった結果を作る（終了コードが `none` なら時間切れ） -/
def failed (code : Option UInt32) (output : String) : RunOut :=
  { compileError := some "コンパイルできない", compileCode := code, compileOutput := output, run := default }

#guard (judgeAlone rejecting (failed (some 1) "error: Type mismatch in variable declaration\n")).isNone
-- コンパイルできたら、拒否していない
#guard (judgeAlone rejecting (ran (some 0) "#1\n#end\n")).isSome
-- 診断を出しても、終了コードが `0` なら、拒否として受け付けない
#guard (judgeAlone rejecting (failed (some 0) "error: Type mismatch in variable declaration\n")).isSome
-- シグナルで止まったら、拒否ではない
#guard (judgeAlone rejecting (failed (some 139) "error: Type mismatch in variable declaration\n")).isSome
-- 時間切れは、拒否ではない
#guard (judgeAlone rejecting (failed none "error: Type mismatch in variable declaration\n")).isSome
-- 診断が無い
#guard (judgeAlone rejecting (failed (some 1) "\n")).isSome
-- 診断に、指定した文字列が無い
#guard (judgeAlone rejecting (failed (some 1) "error: Undefined variable 'x'\n")).isSome
-- 内部の失敗は、警告と合わさって期待する文字列がそろっても、拒否ではない
#guard internalFailures.all fun f =>
  (judgeAlone { rejecting with ending := .reject ["error: ", " --> "] } (failed (some 1) s!"warning: Implicit narrowing\n   --> a.cm:1:1\nLLVM code generation error: {f}\n")) == some s!"コンパイラが、内部の失敗で止まった: LLVM code generation error: {f}"

-- 成功した行の根拠に、終わり方が出る
#guard Str.hasSub (execRow "X" 0 stopping .pass).detail "終了コード 1 で止まる"
#guard Str.hasSub (execRow "X" 0 aborting .pass).detail "0以外の終了コードで止まる"

/-- 受理するかどうかを文書が決めていない検査 -/
def undecided : ExecCase :=
  { name := "undecided", expect := [Line.exact "3"], ending := .rejectOr ["error: "] }

-- 拒否しても、受理して期待どおりに動いてもよい
#guard (judgeAlone undecided (failed (some 1) "error: Type mismatch\n")).isNone
#guard (judgeAlone undecided (ran (some 0) "#1\n3\n#end\n")).isNone
-- 受理したうえで、値が違うか、最後まで動かない
#guard (judgeAlone undecided (ran (some 0) "#1\n4\n#end\n")).isSome
#guard (judgeAlone undecided (ran (some 139) "#1\n3\n")).isSome
-- 診断を出さずに失敗したか、コンパイラが異常終了した
#guard (judgeAlone undecided (failed (some 1) "")).isSome
#guard (judgeAlone undecided (failed (some 134) "error: Type mismatch\n")).isSome
-- 単独のプログラムにして動かし、拒否したか受理したかを、根拠に書く
#guard undecided.alone
#guard (execRow "X" 0 undecided (.refused "error: Type mismatch")).detail == "コンパイラが拒否した（受理するかどうかを、文書は決めていない）: error: Type mismatch"
#guard Str.hasSub (execRow "X" 0 undecided .pass).detail "出力 1 行が一致（受理するかどうかを、文書は決めていない）"

-- オブジェクトファイルが無ければ、環境変数を足さない
#guard linkEnv [] == #[]
-- オブジェクトファイルは、`+` を付けて空白で区切る
#guard linkEnv ["a.o", "dir/b.o"] == #[("CCC_OVERRIDE_OPTIONS", some "+a.o +dir/b.o")]

/-- 環境変数とオブジェクトファイルを持つ設定 -/
def withEnv : ExecConfig :=
  { cm := "cm", dir := ".", opt := 0, env := [("CM_CODEGEN_TIMEOUT", "1")], objects := ["a.o"] }

-- まとまりが足す環境変数は、呼び出した側の設定を消す指定の後ろ、オブジェクトファイルをリンクに足す指定の前に並ぶ
#guard compileEnv withEnv ==
  cleanEnv ++ #[("CM_CODEGEN_TIMEOUT", some "1"), ("CCC_OVERRIDE_OPTIONS", some "+a.o")]
-- 何も足さなければ、呼び出した側の設定を消す指定だけになる
#guard compileEnv { cm := "cm", dir := ".", opt := 0 } == cleanEnv

/-- 作った実行ファイルが終わらない `cm` -/
def endless : String :=
  "#!/bin/sh
while [ \"$1\" != -o ]; do shift; done
printf '#!/bin/sh\\nexec sleep 6\\n' > \"$2\"
chmod +x \"$2\"
"

/-- 1つのまとまり（まとめて動かす検査8個、既知の失敗2個、単独で動かす検査1個）を `endless` で動かし、作ったプログラムの数と、検査の種類ごとの件数を出力する（`limit` は全体の時間の上限） -/
def runEndless (limit : Option Nat) : IO Unit := IO.FS.withTempDir fun dir => do
  let cm := dir / "cm"
  IO.FS.writeFile cm endless
  IO.setAccessRights cm { user := { read := true, write := true, execution := true } }
  let p ← Progress.new 1 (put := fun _ => pure ()) (limit := limit)
  let expect := [Line.exact "1"]
  let cases : List ExecCase := (List.range 8).map (fun i => { name := s!"c{i}", expect }) ++
    [{ name := "k0", expect }, { name := "k1", expect }, { name := "a0", expect, whole := some "" }]
  let rows ← p.track "X" "準備" fun t =>
    runBatch { cm := cm.toString, dir := dir / "out", opt := 0, timeoutMs := 100, track := some t } "X" ["k0", "k1"] { name := "b", cases }
  let made ← if ← (dir / "out").pathExists then (dir / "out").readDir else pure #[]
  let texts := rows.map fun r => s!"{r.case.take 1} {if r.outcome == .fail then "失敗" else "未実施"}{if r.untried then "（動かしていない）" else ""} {r.detail}"
  IO.println s!"プログラム {(made.filter (·.fileName.endsWith ".cm")).size} 個"
  for t in texts.eraseDups do IO.println s!"{(texts.filter (· == t)).length} 件: {t}"

-- 上限に何度も達したら、残りの検査は動かさずに失敗にし、既知の失敗と、単独で動かす検査は、それとは別に最後まで動かす
/--
info: プログラム 10 個
2 件: c 失敗 実行が時間切れ
6 件: c 失敗（動かしていない） 同じまとまりのプログラムが、時間か出力の上限に 6 回達したので、動かしていない（最後に達したもの: b-a-b）
2 件: k 失敗 実行が時間切れ
1 件: a 失敗 実行が時間切れ
-/
#guard_msgs in #eval runEndless none

-- 全体の時間の上限を過ぎていたら、1つも動かさずに、全てを未実施にする
/--
info: プログラム 0 個
8 件: c 未実施 時間の上限（0分）を過ぎたので動かしていない
2 件: k 未実施 時間の上限（0分）を過ぎたので動かしていない
1 件: a 未実施 時間の上限（0分）を過ぎたので動かしていない
-/
#guard_msgs in #eval runEndless (some 0)

/-- `n` 個の検査のうち1つだけが終わらないとき、その1つに絞るまでに上限に達する回数（`fuel` は分け直す回数の上限） -/
def narrowing : Nat → Nat → Nat
  | 0, _ => 1
  | fuel + 1, n => if n ≤ 1 then 1 else 1 + narrowing fuel (n - n / 2)

#guard narrowing 1000 325 == 10
-- 終わらない検査が1つだけなら、それに絞れて、残りの検査も動かせる
#guard (List.range 1000).all fun n => narrowing 1000 (n + 1) < haltLimit (n + 1)

/-- コマンドの終わりまでの結果を得られなかった実行の結果 -/
def cut (halt : Halt) : RunOut := { compileError := none, run := { code := none, stdout := "", stderr := "", halt } }

-- 壊したソースが終わらないか、出力し続ければ、検出とする
#guard (judgeMutant stopping (cut .time)).1
#guard (judgeMutant stopping (cut (.output 1000))).1
-- 残った子プロセスが出力を閉じない場合は、コンパイルでも実行でも、検出としない
#guard !(judgeMutant stopping (cut .pipe)).1
#guard !(judgeMutant rejecting { failed none "" with compileHalt := some .pipe }).1
#guard (judgeMutant rejecting (ran (some 0) "")).1
#guard (judgeMutant undecided (ran (some 0) "#1\n4\n#end\n")).1
#guard !(judgeMutant undecided (failed (some 1) "error: Type mismatch\n")).1
#guard !(judgeMutant stopping (failed (some 1) "error")).1
#guard !(judgeMutant stopping (ran (some 1) "#1\nbefore\n" "division by zero")).1

/-- 2つの宣言（`clash_left` と `clash_right`）が同じプログラムにあると失敗し、それ以外は、どの検査も `1` を出力する実行ファイルを作る `cm` -/
def clashing : String :=
  "#!/bin/sh
for last; do :; done
while [ \"$1\" != -o ]; do shift; done
if grep -q clash_left \"$last\" && grep -q clash_right \"$last\"; then
  echo 'error: duplicate definition' >&2
  exit 1
fi
{ echo '#!/bin/sh'; sed -n 's/^    println(\"\\(#[0-9]*\\)\");$/echo \"\\1\"; echo 1/p' \"$last\"; echo 'echo \"#end\"'; } > \"$2\"
chmod +x \"$2\"
"

/-- 8個の検査を `clashing` で動かして、一致しなかった行を出力する（`c1` と `c2` は、まとめるとコンパイルできない。`c6` は、いつも失敗する） -/
def runClashing : IO Unit := IO.FS.withTempDir fun dir => do
  let cm := dir / "cm"
  IO.FS.writeFile cm clashing
  IO.setAccessRights cm { user := { read := true, write := true, execution := true } }
  let cases : List ExecCase := (List.range 8).map fun i =>
    { name := s!"c{i}", decls := if i == 1 then ["int clash_left = 1;"] else if i == 2 then ["int clash_right = 1;"] else [], expect := [Line.exact (if i == 6 then "2" else "1")] }
  let rows ← runBatch { cm := cm.toString, dir := dir / "out", opt := 0 } "X" [] { name := "b", cases }
  IO.println s!"一致 {(rows.filter (·.outcome == .pass)).length} 件"
  for r in rows do if r.outcome != .pass then IO.println s!"{r.case}: {r.detail}"

-- 分けると一致する組のうち、一番小さい組だけを、プログラムの名前で報告する
/--
info: 一致 7 件
c6: 1 行目が違う（期待 2、実際 1）
b-a.cm: まとめると最後まで動かないのに、分けると全ての検査が一致する（検査どうしの宣言の名前の重なりを調べる）: コンパイルできない: error: duplicate definition
-/
#guard_msgs in #eval runClashing

/-- どの検査も、コンパイルしたフォルダの名前を出力する実行ファイルを作る `cm` -/
def placed : String :=
  "#!/bin/sh
for last; do :; done
while [ \"$1\" != -o ]; do shift; done
here=$(basename \"$PWD\")
{ echo '#!/bin/sh'; sed -n \"s/^    println(\\\"\\(#[0-9]*\\)\\\");$/echo \\\"\\1\\\"; echo $here/p\" \"$last\"; echo 'echo \"#end\"'; } > \"$2\"
chmod +x \"$2\"
"

/-- `placed` を、フォルダ `start` で動かす（出力の照合に合った件数を返す） -/
def runPlaced (start : String) (expect : String) : IO Nat := IO.FS.withTempDir fun dir => do
  let cm := dir / "cm"
  IO.FS.writeFile cm placed
  IO.setAccessRights cm { user := { read := true, write := true, execution := true } }
  let rows ← runBatch { cm := cm.toString, dir := dir / "out", opt := 0 } "X" [] { name := "b", cases := [{ name := "c", expect := [Line.exact expect] }], modules := [("home/a.cm", "")], start := some start }
  pure (rows.filter (·.outcome == .pass)).length

-- コンパイラは、指定したフォルダで動く（無いフォルダは作る）
/-- info: [1, 1, 0] -/
#guard_msgs in #eval do pure [← runPlaced "home" "home", ← runPlaced "home/work" "work", ← runPlaced "home/work" "home"]

-- 時間か出力の量の上限に達したときは、まとまりの失敗にしない
#guard (whyIncomplete (cut .time)).isNone
#guard whyIncomplete (ran (some 139) "#1\n") == some "最後まで実行されなかった（終了コード 139（128 + シグナル 11））"

end CmVerify.Backend.Native.Exec.Test
