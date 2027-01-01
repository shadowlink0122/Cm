import CmVerify.Spec.FnPtr

/-!
# 関数ポインタの意味論の確認

`docs/tutorials/ja/advanced/function-pointers.md` の例と、小さな文の列で、`CmVerify/Spec/FnPtr.lean` の定義を確かめる。
-/

namespace CmVerify.Spec.FnPtr.Test

/-- 2つの引数を受け取る関数の表（チュートリアルの `add`、`multiply`、`max`、`min`） -/
def pairs : Nat → Int × Int → Int
  | 0, (a, b) => a + b
  | 1, (a, b) => a * b
  | 2, (a, b) => if a > b then a else b
  | _, (a, b) => if a < b then a else b

/-- 中身がどれも `null` の場所 -/
def empty : Store := fun _ => none

/-- 文の並び -/
def block (ss : List Stmt) : Stmt := ss.foldr .seq .skip

-- 「関数ポインタの宣言」の例（`op = add; op(10, 20)` は `30`、`op = multiply; op(10, 20)` は `200`）
#guard called empty 0 (block [.assign 0 (.name 0), .call 0, .assign 0 (.name 1), .call 0]) == some [0, 1]
#guard apply pairs (some 0) (10, 20) == some 30
#guard apply pairs (some 1) (10, 20) == some 200

-- 「高階関数」の例（`apply(max, 10, 5)` は `10`、`apply(min, 10, 5)` は `5`）
#guard apply pairs (some 2) (10, 5) == some 10
#guard apply pairs (some 3) (10, 5) == some 5

/-- 分岐の前に関数 `2` を入れ、入力が `0` のときだけ関数 `0` を、`1` のときだけ関数 `1` を代入してから呼ぶ -/
def branches : Stmt :=
  block [.assign 0 (.name 2), .choose (.input 0) (.assign 0 (.name 0)) (.choose (.input 1) (.assign 0 (.name 1)) .skip), .call 0]

-- 実行された枝の関数だけが呼ばれる
#guard (List.range 4).map (called empty · branches) == [some [0], some [1], some [2], some [2]]

-- 複製した後で元の場所を変えても、複製した側は前の関数を呼ぶ
#guard called empty 0 (block [.assign 0 (.name 0), .assign 1 (.place 0), .assign 0 (.name 1), .call 1, .call 0]) == some [0, 1]

-- ループの周回ごとに付け替えると、付け替えた後の周回は、新しい関数を呼ぶ
#guard called empty 0 (block [.assign 0 (.name 0), .loop 4 (block [.call 0, .choose (.round 1) (.assign 0 (.name 1)) .skip])]) == some [0, 0, 1, 1]

-- `null` を呼ぶ経路は未定義で、呼ばない経路は定義されている
#guard called empty 0 (block [.choose (.input 0) .skip (.assign 0 (.name 0)), .call 0]) == none
#guard called empty 1 (block [.choose (.input 0) .skip (.assign 0 (.name 0)), .call 0]) == some [0]
#guard called empty 0 (block [.assign 0 (.name 0), .assign 0 .null, .call 0]) == none

-- 続けて呼び出した結果（`x * 10 + 番号`）の桁は、呼び出した順の関数の番号になる
#guard chain (fun n (x : Int) => x * 10 + n) [3, 1, 2] 5 == 5312

end CmVerify.Spec.FnPtr.Test
