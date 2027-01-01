import CmVerify.Witness

/-!
# 条件付きコンパイルの意味

`#ifdef`、`#ifndef`、`#else`、`#end` の行が、どの行を残すかを、2つの方法で定める。

- ブロックの入れ子（`Doc`）の上で、外側の条件が全て成り立つ行だけを残す（`Doc.kept`）
- 文書（`docs/architecture/pipeline/conditional-compilation.md`）が説明する手順で、行を1つずつ読み、3つの印を積んだスタックで決める（`run`）

正しく対応させたディレクティブなら、どの入れ子でも2つの結果が同じになることと、行の数が変わらないことを証明する。

宣言に付ける `#[target(…)]` の条件の意味も、ここに置く（`selected`）。
-/

namespace CmVerify.Spec.Conditional

/-- 条件（`neg` は `#ifndef`、`defined` は、シンボルが定義されているかどうか） -/
structure Cond where
  neg : Bool
  defined : Bool
  deriving Repr, DecidableEq, Inhabited

def Cond.holds (c : Cond) : Bool := c.defined != c.neg

/-- ソースの行 -/
inductive Src where
  | text (n : Nat)
  | start (c : Cond)
  | other
  | stop
  deriving Repr, DecidableEq

/-- ディレクティブを正しく対応させたソース -/
inductive Doc where
  | nil
  | text (n : Nat) (rest : Doc)
  /-- `#else` の無いブロック -/
  | block (c : Cond) (thn rest : Doc)
  /-- `#else` のあるブロック -/
  | blockElse (c : Cond) (thn els rest : Doc)
  deriving Repr, DecidableEq, Inhabited

/-- 行の並び -/
def Doc.lines : Doc → List Src
  | .nil => []
  | .text n r => .text n :: r.lines
  | .block c t r => .start c :: (t.lines ++ .stop :: r.lines)
  | .blockElse c t e r => .start c :: (t.lines ++ .other :: (e.lines ++ .stop :: r.lines))

/-- 残る行（`on` は、外側の条件が全て成り立つかどうか。ディレクティブの行と捨てる行は、空行 `none` になる） -/
def Doc.kept (on : Bool) : Doc → List (Option Nat)
  | .nil => []
  | .text n r => (if on then some n else none) :: r.kept on
  | .block c t r => none :: (t.kept (on && c.holds) ++ none :: r.kept on)
  | .blockElse c t e r => none :: (t.kept (on && c.holds) ++ none :: (e.kept (on && !c.holds) ++ none :: r.kept on))

/-- 手順が使うスタックの1段（今の枝が有効か、外側が有効か、有効な枝を既に通ったか） -/
structure Frame where
  active : Bool
  parent : Bool
  hadTrue : Bool

/-- 今の行を残すかどうか -/
def output : List Frame → Bool
  | [] => true
  | f :: _ => f.active && f.parent

/-- 1行ずつ読む手順 -/
def run : List Frame → List Src → List (Option Nat)
  | _, [] => []
  | st, .text n :: r => (if output st then some n else none) :: run st r
  | st, .start c :: r => none :: run ({ active := c.holds, parent := output st, hadTrue := c.holds } :: st) r
  | f :: st, .other :: r => none :: run ({ active := !f.hadTrue, parent := f.parent, hadTrue := true } :: st) r
  | [], .other :: r => none :: run [] r
  | _ :: st, .stop :: r => none :: run st r
  | [], .stop :: r => none :: run [] r

/-- `#[target(…)]` の引数の1つ -/
structure Arg where
  neg : Bool
  name : String
  deriving Repr, DecidableEq, Inhabited

/-- 付けた属性（外側の並び）の全てで、引数（内側の並び）のどれかが成り立つと、宣言が残る（`names` は、今のターゲットに一致する名前） -/
def selected (names : List String) (attrs : List (List Arg)) : Bool :=
  attrs.all fun args => args.any fun a => names.contains a.name != a.neg

/-! ## 定理 -/

/-- どのスタックから始めても、対応させたソースの部分は、入れ子の意味のとおりに残り、スタックは元へ戻る -/
theorem run_lines (d : Doc) : ∀ (st : List Frame) (rest : List Src), run st (d.lines ++ rest) = d.kept (output st) ++ run st rest := by
  induction d with
  | nil => intro st rest; simp [Doc.lines, Doc.kept]
  | text n r ih => intro st rest; simp [Doc.lines, Doc.kept, run, ih]
  | block c t r iht ihr =>
    intro st rest
    simp [Doc.lines, Doc.kept, run, iht, ihr, output, Bool.and_comm]
  | blockElse c t e r iht ihe ihr =>
    intro st rest
    simp [Doc.lines, Doc.kept, run, iht, ihe, ihr, output, Bool.and_comm]

/-- 文書の手順は、外側の条件が全て成り立つ行だけを残す -/
theorem run_doc (d : Doc) : run [] d.lines = d.kept true := by
  have h := run_lines d [] []
  simpa [run, output] using h

/-- 残した後の行の数は、元の行の数と同じである（行番号が変わらない） -/
theorem kept_length (d : Doc) (on : Bool) : (d.kept on).length = d.lines.length := by
  induction d generalizing on with
  | nil => simp [Doc.lines, Doc.kept]
  | text n r ih => simp [Doc.lines, Doc.kept, ih]
  | block c t r iht ihr => simp [Doc.lines, Doc.kept, iht, ihr]
  | blockElse c t e r iht ihe ihr => simp [Doc.lines, Doc.kept, iht, ihe, ihr]

/-- 外側の条件が成り立たなければ、内側の条件によらず、どの行も残らない -/
theorem kept_off (d : Doc) : ∀ x ∈ d.kept false, x = none := by
  induction d with
  | nil => simp [Doc.kept]
  | text n r ih => simpa [Doc.kept] using ih
  | block c t r iht ihr =>
    intro x hx
    simp [Doc.kept] at hx
    rcases hx with h | h | h | h
    · exact h
    · exact iht x h
    · exact h
    · exact ihr x h
  | blockElse c t e r iht ihe ihr =>
    intro x hx
    simp [Doc.kept] at hx
    rcases hx with h | h | h | h | h | h
    · exact h
    · exact iht x h
    · exact h
    · exact ihe x h
    · exact h
    · exact ihr x h
witness kept_off (.blockElse ⟨false, true⟩ (.text 1 .nil) (.text 2 .nil) .nil) none (by decide)

end CmVerify.Spec.Conditional
