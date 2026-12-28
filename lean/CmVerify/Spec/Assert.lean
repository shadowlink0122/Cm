import CmVerify.Witness

/-!
# `assert` と `panic` の意味論

出力、`assert`、`panic` の並びを実行したときに、標準出力へ書かれる文字列と、プログラムの終わり方を定める。

根拠にした文書は次のとおりである。

- `docs/tutorials/ja/stdlib/core-utils.md` の「std::debug — アサーション」
  - `assert(cond, msg)` は、条件が偽ならメッセージを表示して異常終了する
  - `assert_eq` は不一致なら、`assert_ne` は一致なら、両方の値を表示して異常終了する
  - `panic(msg)` は、メッセージを表示して即座に異常終了する
  - 成功したときは、何も出力しない
- `docs/tutorials/ja/compiler/sv/state-sim.md` の「std::debug::assert」（実行系バックエンドは、違反すると `assertion failed: <msg>` を出力して `exit(1)` する）
- `docs/tutorials/ja/types/enums.md` の「メソッド（Rust準拠）」（`unwrap()` は、`panic: <メッセージ>` を出力して異常終了する）と「ランタイムエラーと安全APIの対応表」（パニックは回復できない）

仕様に明記が無く、次のように決めた（人が確認する点）。

- `assert` の文面は標準出力へ、`panic` の文面は標準エラー出力へ書く
- `panic` の終了コードは、`0` でないことだけを定める（シグナルで止まるので、機械によって違う）
- 止まる前の出力は、改行していないものも残る
-/

namespace CmVerify.Spec.Assert

/-- プログラムの1つの動作 -/
inductive Act where
  /-- 標準出力への出力（改行を含めた文字列） -/
  | out (s : String)
  /-- `assert(cond, msg)` -/
  | assert (cond : Bool) (msg : String)
  /-- `panic(msg)` -/
  | panic (msg : String)
  deriving Repr, DecidableEq, Inhabited

/-- プログラムの終わり方 -/
inductive End where
  /-- 最後まで実行した -/
  | done
  /-- `assert` が失敗した -/
  | failed
  /-- `panic` で止まった（標準エラー出力へ書かれる文面） -/
  | panicked (text : String)
  deriving Repr, DecidableEq, Inhabited

/-- 終わり方から決まる終了コード（`none` は、`0` でないことだけが決まる） -/
def End.code : End → Option Nat
  | .done => some 0
  | .failed => some 1
  | .panicked _ => none

/-- 1つの動作が標準出力へ書く文字列と、その後の状態（`.done` なら続きを実行する） -/
def Act.step : Act → String × End
  | .out s => (s, .done)
  | .assert true _ => ("", .done)
  | .assert false msg => ("assertion failed: " ++ msg ++ "\n", .failed)
  | .panic msg => ("", .panicked ("panic: " ++ msg))

/-- 動作の並びを実行して、標準出力の内容と、終わり方を求める -/
def run : List Act → String × End
  | [] => ("", .done)
  | a :: as =>
    match a.step with
    | (s, .done) => (s ++ (run as).1, (run as).2)
    | (s, e) => (s, e)

/-- 標準出力の内容を、行の並びにする（最後の改行の後の空の行は除く） -/
def rows (s : String) : List String :=
  let ls := s.splitOn "\n"
  if ls.getLast? == some "" then ls.dropLast else ls

/-- 止まらない動作の結果は、続きの結果の前に出力を足したものになる -/
theorem run_step_done {x : Act} {s : String} (hx : x.step = (s, .done)) (xs : List Act) : run (x :: xs) = (s ++ (run xs).1, (run xs).2) := by
  simp only [run, hx]

witness run_step_done (x := .out "a") (s := "a") rfl []

/-- 止まる動作の結果は、続きによらない -/
theorem run_step_stop {x : Act} {s : String} {e : End} (hx : x.step = (s, e)) (he : e ≠ .done) (xs : List Act) : run (x :: xs) = (s, e) := by
  cases e with
  | done => exact absurd rfl he
  | failed => simp only [run, hx]
  | panicked t => simp only [run, hx]

witness run_step_stop (x := .assert false "m") rfl (by decide) []

/-- 止まらなかった並びの後には、続きの結果がそのまま並ぶ -/
theorem run_append_done (a b : List Act) (h : (run a).2 = .done) : run (a ++ b) = ((run a).1 ++ (run b).1, (run b).2) := by
  induction a with
  | nil => simp [run]
  | cons x xs ih =>
    rw [List.cons_append]
    cases hx : x.step with
    | mk s e =>
      by_cases he : e = .done
      · subst he
        rw [run_step_done hx] at h
        rw [run_step_done hx, run_step_done hx, ih h, String.append_assoc]
      · rw [run_step_stop hx he] at h
        exact absurd h he

witness run_append_done [.out "a"] [.out "b"] rfl

/-- 止まった後の動作は、実行されない -/
theorem run_append_stopped (a b : List Act) (h : (run a).2 ≠ .done) : run (a ++ b) = run a := by
  induction a with
  | nil => simp [run] at h
  | cons x xs ih =>
    rw [List.cons_append]
    cases hx : x.step with
    | mk s e =>
      by_cases he : e = .done
      · subst he
        rw [run_step_done hx] at h
        rw [run_step_done hx, run_step_done hx, ih h]
      · rw [run_step_stop hx he, run_step_stop hx he]

witness run_append_stopped [.panic "m"] [.out "b"] (by decide)

/-- 条件が真の `assert` は、結果を変えない -/
theorem run_passing (msg : String) (as : List Act) : run (.assert true msg :: as) = run as := by
  simp [run, Act.step]

end CmVerify.Spec.Assert
