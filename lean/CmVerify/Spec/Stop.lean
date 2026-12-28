import CmVerify.Spec.Bounds
import CmVerify.Spec.Int
import CmVerify.Witness

/-!
# 回復できない実行時エラーの、全てのバックエンドに共通の規則

止まる原因ごとの文面と、終了コード、止まるまでの出力を定める。
ほかのバックエンドの検証も、同じ定義と照合する。

根拠にした文書は次のとおりである。

- `docs/releases/v0.15.1.md` の「panic の正式実装」（`"panic: <msg>"` を出力して `exit(1)`。全ての実行系バックエンドで動作する）
- `docs/releases/v0.16.0.md` の「Rust準拠メソッドを実装」（`unwrap()` などは `panic` へ脱糖し、「panic: <メッセージ>」を出力して異常終了する。全バックエンド共通）
- `docs/tutorials/ja/types/enums.md` の「メソッド（Rust準拠）」と「ランタイムエラーと安全APIの対応表」
- `docs/tutorials/ja/compiler/sv/state-sim.md` の「std::debug::assert」（`assertion failed: <msg>` を出力して `exit(1)`）
- `docs/design/CANONICAL_SPEC.md` の10.10節（ゼロ除算は、実行時エラー「integer division by zero」で停止する）
- `docs/architecture/codegen/operators/arithmetic.md`（除数が `0` なら、メッセージを出して `exit(1)`）
- `docs/architecture/codegen/enums-unions/union-types.md`（変種の不一致は、メッセージを出力して `exit(1)`）
- `docs/architecture/slices/bounds-checking.md` の「トラップの実装」（`--sanitize=bounds` は、全ての実行系で、同じメッセージと終了コード `1` で停止する）
- `docs/tutorials/ja/compiler/common/sanitizer.md` の「undefined」（検出すると `panic: runtime error: …` で停止する。native、wasm、jit、jsで同一の検出動作）

仕様に明記が無く、次のように決めた（人が確認する点）。

- 終了コードは、原因によらず `1` である（`unwrap()` などのメソッドと `--sanitize=undefined` の説明には、値が無い）
- `panic` の系統の文面は標準エラー出力へ、ほかの文面は標準出力へ書く
- 止まる前の出力は、改行していないものも残る
-/

namespace CmVerify.Spec.Stop

/-- 止まる原因 -/
inductive Cause where
  /-- `panic(msg)` -/
  | panic (msg : String)
  /-- 値の無い `Option` と `Result` に対する `expect(msg)` -/
  | expect (msg : String)
  /-- `None` に対する `unwrap()` -/
  | unwrapNone
  /-- `Err` に対する `unwrap()` -/
  | unwrapErr
  /-- `Ok` に対する `unwrap_err()` -/
  | unwrapOk
  /-- 条件が偽の `assert(cond, msg)` -/
  | assertion (msg : String)
  /-- 整数の `/` と `%` の右辺の `0` -/
  | divZero
  /-- ユニオンの、有効でない変種の取り出し -/
  | unionCast
  /-- `--sanitize=undefined` が見つけた、整数の `/` の右辺の `0` -/
  | checkedDiv
  /-- `--sanitize=undefined` が見つけた、整数の `%` の右辺の `0` -/
  | checkedMod
  /-- `--sanitize=undefined` が見つけた、nullポインタの読み書き -/
  | checkedNull
  /-- `--sanitize=bounds` が見つけた、スライスの範囲の外の添字 -/
  | checkedIndex (index : Int) (length : Nat)
  deriving Repr, DecidableEq, Inhabited

/-- 文面と、その全体を文書が定めているかどうか（定めていなければ、始まりの部分だけを書く） -/
def Cause.text : Cause → String × Bool
  | .panic m | .expect m => ("panic: " ++ m, true)
  | .unwrapNone | .unwrapErr | .unwrapOk => ("panic: ", false)
  | .assertion m => ("assertion failed: " ++ m, true)
  | .divZero => (divZeroMsg, true)
  | .unionCast => ("invalid union cast", false)
  | .checkedDiv => ("panic: runtime error: division by zero", true)
  | .checkedMod => ("panic: runtime error: ", false)
  | .checkedNull => ("panic: runtime error: null pointer dereference", true)
  | .checkedIndex i n => ((Bounds.trap n i).getD "", true)

/-- 文面を標準エラー出力へ書くかどうか（`panic` の系統） -/
def Cause.toStderr : Cause → Bool
  | .assertion _ | .divZero | .unionCast | .checkedIndex _ _ => false
  | _ => true

/-- 止まったプログラムの終了コード -/
def exitCode : Nat := 1

/-- プログラムの1つの動作 -/
inductive Act where
  /-- 標準出力への出力（改行を含めた文字列） -/
  | out (s : String)
  /-- 実行時エラー -/
  | stop (c : Cause)
  deriving Repr, DecidableEq, Inhabited

/-- 動作の並びを実行して、止まるまでの標準出力（止まる文面を含まない）と、止まった原因を求める -/
def run : List Act → String × Option Cause
  | [] => ("", none)
  | .out s :: as => (s ++ (run as).1, (run as).2)
  | .stop c :: _ => ("", some c)

/-- 標準出力の内容を、行の並びにする（最後の改行の後の空の行は除く） -/
def rows (s : String) : List String :=
  let ls := s.splitOn "\n"
  if ls.getLast? == some "" then ls.dropLast else ls

/-- 止まらなかった並びの後には、続きの結果がそのまま並ぶ -/
theorem run_append_done (a b : List Act) (h : (run a).2 = none) : run (a ++ b) = ((run a).1 ++ (run b).1, (run b).2) := by
  induction a with
  | nil => simp [run]
  | cons x xs ih =>
    cases x with
    | out s =>
      simp only [run] at h
      simp only [List.cons_append, run, ih h, String.append_assoc]
    | stop c => simp [run] at h

witness run_append_done [.out "a"] [.out "b"] rfl

/-- 止まった後の動作は、結果を変えない -/
theorem run_append_stopped (a b : List Act) {c : Cause} (h : (run a).2 = some c) : run (a ++ b) = run a := by
  induction a with
  | nil => simp [run] at h
  | cons x xs ih =>
    cases x with
    | out s =>
      simp only [run] at h
      simp only [List.cons_append, run, ih h]
    | stop d => simp [run]

witness run_append_stopped [.stop .unwrapNone] [.out "b"] rfl

/-- 出力だけの並びは、止まらない -/
theorem run_outs (ss : List String) : (run (ss.map Act.out)).2 = none := by
  induction ss with
  | nil => rfl
  | cons s ss ih => simp only [List.map_cons, run, ih]

/-- 出力の後で止まる並びの結果は、その出力と、止まった原因になる -/
theorem run_outs_stop (ss : List String) (c : Cause) (rest : List Act) : (run (ss.map Act.out ++ .stop c :: rest)).2 = some c := by
  rw [run_append_done _ _ (run_outs ss)]
  rfl

end CmVerify.Spec.Stop
