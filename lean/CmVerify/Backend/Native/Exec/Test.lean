import CmVerify.Backend.Native.Exec

/-!
# 実行の照合の判定の確認

ビルドのときに、具体的な実行の結果で判定を確かめる。
-/

namespace CmVerify.Backend.Native.Exec.Test

open CmVerify CmVerify.Backend CmVerify.Backend.Native

/-- 実行の結果を作る（終了コードが `none` なら時間切れ） -/
def ran (code : Option UInt32) (stdout : String) (stderr : String := "") : RunOut :=
  { compileError := none, run := { code, stdout, stderr } }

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

-- 成功した行の根拠に、終わり方が出る
#guard Str.hasSub (execRow "X" 0 stopping none).detail "終了コード 1 で止まる"
#guard Str.hasSub (execRow "X" 0 aborting none).detail "0以外の終了コードで止まる"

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

end CmVerify.Backend.Native.Exec.Test
