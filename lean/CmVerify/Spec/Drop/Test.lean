import CmVerify.Spec.Drop

/-!
# デストラクタを持つ値の破棄の意味論の確認

`docs/tutorials/ja/types/ownership.md` の例のプログラムを、`CmVerify/Spec/Drop.lean` の構文で書き、出力の順が、例の注釈のとおりになることを確かめる。
-/

namespace CmVerify.Spec.Drop.Test

open CmVerify.Spec.Drop

/-- `struct Res { int id; }`（デストラクタは、`D` と番号を出力する） -/
def res : Ty := .record "Res" (some "D") true []
/-- `struct Pair { Res x; Res y; }`（デストラクタは、`Dpair` を出力する） -/
def pair : Ty := .record "Pair" (some "Dpair") false [("x", res), ("y", res)]
def holder : Ty := .record "Holder" none false [("r", res)]
def slot : Ty := .enum "Slot" [("Empty", none), ("Full", some res)]

/-- `Res{id: n}` -/
def one (n : Int) : Make := .literal res 0 (.lit n)

/-- `make(n)` -/
def made (n : Int) : Make := .call "make" [.num (.lit n)]

/-- `Res make(int id) { Res r(id); return move r; }` -/
def make : Fn := { name := "make", params := [("id", none)], kind := .own res, body := [.bind "r" res (.literal res 0 (.var "id")), .retOwn (.take ⟨"r", []⟩)] }

/-- 本体だけの関数を1回呼び出したときの、出力の行 -/
def lines (body : List Stmt) (fns : List Fn := [make]) : Option (List String) := (run ({ name := "main", body } :: fns) "main" []).map (·.1)

/-! ## 値の破棄（「集約の破棄順」） -/

-- 構造体は、デストラクタの本体の後に、フィールドを宣言の逆順に破棄する
#guard (pair.fill 0 1).1.ends == ["Dpair", "D2", "D1"]
-- 固定長配列は、末尾の要素から破棄する
#guard ((Ty.array 2 res).fill 0 3).1.ends == ["D4", "D3"]
-- ペイロード付きenumは、保持しているバリアントのペイロードだけを破棄する
#guard (slot.fill 1 2).1.ends == ["D2"]
#guard (slot.fill 0 2).1.ends == []
-- ゼロ値も、1つの値として破棄する
#guard (pair.fill 0 1).1.zero.map Value.ends == some ["Dpair", "D0", "D0"]
#guard (slot.fill 1 2).1.zero.isNone

/-! ## 例のプログラム -/

-- 「集約の破棄順」: `body → D4 → D3 → Dpair → D2 → D1`
#guard lines [.bind "p" pair (.literal pair 0 (.lit 1)), .bind "arr" (.array 2 res) (.literal (.array 2 res) 0 (.lit 3)), .say "body", .ret]
  == some ["body", "D4", "D3", "Dpair", "D2", "D1"]
-- 「代入による旧値の破棄」: `D2 → b=1 → end → D0 → D1`
#guard lines [.bind "a" res (one 1), .bind "b" res (one 2), .set ⟨"b", []⟩ (.take ⟨"a", []⟩), .tell "b=" (.id ⟨"b", []⟩), .zero "c" res, .say "end", .ret]
  == some ["D2", "b=1", "end", "D0", "D1"]
-- 「moveで取り出した場所とmatchの束縛」: `got 1 → full 2 → after match → D2 → D1 → D0`
#guard lines [.bind "h" holder (.literal holder 0 (.lit 1)), .bind "got" res (.take ⟨"h", [0]⟩), .tell "got " (.id ⟨"got", []⟩),
    .bind "s" slot (.literal slot 1 (.lit 2)), .look ⟨"s", []⟩ slot "full ", .say "after match", .ret]
  == some ["got 1", "full 2", "after match", "D2", "D1", "D0"]
-- 「一時オブジェクトの破棄」: `v=1 → D1`、`D2 → cond`、`D3 → r=3`
#guard
  let fromReturn : Fn := { name := "from_return", kind := .num, body := [.retNum (.first (made 3))] }
  let main := [Stmt.tell "v=" (.first (made 1)), .branch (.same (.first (made 2)) 2) [.say "cond"] none]
  lines main [make, fromReturn] == some ["v=1", "D1", "D2", "cond"] && (run [make, fromReturn] "from_return" []) == some (["D3"], .ret (some (.num 3)))
-- 「move引数のcallee所有」: `consume 1 → D1 → after`
#guard
  let consume : Fn := { name := "consume", params := [("r", some res)], body := [.tell "consume " (.id ⟨"r", []⟩)] }
  lines [.bind "x" res (one 1), .call "consume" [.own (.take ⟨"x", []⟩)], .say "after"] [consume] == some ["consume 1", "D1", "after"]

/-! ## 10.5節の規則 -/

-- 変数は、`defer` の実行の後に、宣言の逆順で破棄する（途中で抜けるときは、内側のブロックから順に）
#guard lines [.bind "a" res (one 1), .defer (.say "outer"), .block [.bind "b" res (one 2), .defer (.say "inner"), .bind "c" res (one 3), .ret]] == some ["inner", "D3", "D2", "outer", "D1"]
-- `for` の初期化の宣言の変数は、ループを抜けた時点で破棄する
#guard lines [.forLoop (.bind "r" res (one 1)) (.less (.id ⟨"r", []⟩) 3) (.setId ⟨"r", []⟩ (.plus (.id ⟨"r", []⟩) 1)) [.tell "i" (.id ⟨"r", []⟩)], .say "end"]
  == some ["i1", "i2", "D3", "end"]
-- ループの条件の一時の値は、反復ごとに、分岐の前に破棄する
#guard lines [.num "i" (.lit 0), .whileLoop (.less (.first (.call "make" [.num (.var "i")])) 2) [.addNum "i" (.lit 1), .tell "w" (.var "i")]] == some ["D0", "w1", "D1", "w2", "D2"]
-- 一時の値は、作られた逆順に破棄する
#guard lines [.tell "v" (.first (.call "make" [.num (.plus (.first (made 4)) 1)]))] == some ["v5", "D5", "D4"]
-- `move` した変数は破棄せず、使うと評価できない
#guard lines [.bind "a" res (one 1), .bind "b" res (.take ⟨"a", []⟩)] == some ["D1"]
#guard lines [.bind "a" res (one 1), .bind "b" res (.take ⟨"a", []⟩), .tell "a" (.id ⟨"a", []⟩)] == none
-- 実行を待つ `defer` が参照する変数は、`move` できない（ブロックを抜けた後は `move` できる）
#guard lines [.bind "a" res (one 1), .defer (.tell "a" (.id ⟨"a", []⟩)), .bind "b" res (.take ⟨"a", []⟩)] == none
#guard lines [.bind "a" res (one 1), .block [.defer (.tell "a" (.id ⟨"a", []⟩))], .bind "b" res (.take ⟨"a", []⟩)] == some ["a1", "D1"]
-- 呼び出しを含む実引数が2つあると、評価の順序で出力が変わりうるので、評価できない
#guard
  let two : Fn := { name := "two", params := [("a", some res), ("b", some res)], body := [] }
  lines [.call "two" [.own (made 1), .own (made 2)]] [make, two] == none && lines [.call "two" [.own (one 1), .own (made 2)]] [make, two] == some ["D2", "D1"]

end CmVerify.Spec.Drop.Test
