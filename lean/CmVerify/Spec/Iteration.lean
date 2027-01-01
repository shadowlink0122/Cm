/-!
# ループの反復ごとの初期化の定義

ループの本体の中で宣言した変数が、反復ごとにどの値で始まるかを決める。

- 本体の中の宣言も1つの文で、反復のたびに実行される
- 宣言を実行すると、変数の値は、初期化子の値（書いていないときは、型のゼロ値）になる
- 前の反復で書いた値は、次の反復の宣言から後には残らない

根拠は次の2つである。

- `docs/design/CANONICAL_SPEC.md` の10.6節「初期化子なしで宣言されたローカル変数は型ごとのゼロ値で初期化される」
- `docs/tutorials/ja/types/ownership.md` の「ループ内moveの制限」: 本体の中で宣言した変数は「毎周新しい束縛になる」

変数の場所（メモリー）は、反復をまたいで同じものを使ってもよい。
宣言が場所の内容を書き換えるので、場所に残っている値は、読む値に影響しない（`loop_declare`）。
-/

namespace CmVerify.Spec.Iteration

variable {α : Type}

/-- 本体の中の、1つの変数についての文（引数の `Nat` は、反復の番号である） -/
inductive Step (α : Type) where
  /-- 宣言（変数の最初の値） -/
  | declare (first : Nat → α)
  /-- 値を読む -/
  | read
  /-- 値を書く（今の値から、新しい値を求める） -/
  | write (next : Nat → α → α)

/-- 1つの反復の実行: 場所の内容から、読んだ値の並びと、終わったときの場所の内容を求める -/
def run (i : Nat) : List (Step α) → α → List α × α
  | [], cell => ([], cell)
  | .declare first :: rest, _ => run i rest (first i)
  | .read :: rest, cell => (cell :: (run i rest cell).1, (run i rest cell).2)
  | .write next :: rest, cell => run i rest (next i cell)

/-- ループの実行: 反復の番号の並びの順に本体を実行し、読んだ値を並べる（場所の内容は、次の反復へ引き継ぐ） -/
def loop (body : List (Step α)) : List Nat → α → List α
  | [], _ => []
  | i :: is, cell => (run i body cell).1 ++ loop body is (run i body cell).2

/-- 本体が宣言で始まるなら、1つの反復で読む値は、始まる前の場所の内容によらない -/
theorem run_declare (i : Nat) (first : Nat → α) (rest : List (Step α)) (a b : α) :
    run i (.declare first :: rest) a = run i (.declare first :: rest) b := rfl

/-- 本体が宣言で始まるなら、ループで読む値は、それぞれの反復を単独で実行したときの値を並べたものである -/
theorem loop_declare (first : Nat → α) (rest : List (Step α)) (is : List Nat) (a b : α) :
    loop (.declare first :: rest) is a = is.flatMap fun i => (run i (.declare first :: rest) b).1 := by
  induction is generalizing a with
  | nil => rfl
  | cons i is ih => simp only [loop, List.flatMap_cons, ih, run_declare i first rest a b]

/-- 本体が宣言と読み出しで始まるなら、どの反復でも、最初に読む値は、宣言の最初の値である -/
theorem run_first (i : Nat) (first : Nat → α) (rest : List (Step α)) (a : α) :
    (run i (.declare first :: .read :: rest) a).1.head? = some (first i) := rfl

end CmVerify.Spec.Iteration
