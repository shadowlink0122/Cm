import CmVerify.Spec.Static

/-!
# 関数の中の `static` 変数の意味論の確認

`CmVerify/Spec/Static.lean` の定義が、チュートリアルの例と規則のとおりの値を返すことを、具体的な値で確かめる。
-/

namespace CmVerify.Spec.Static.Test

open CmVerify.Spec.Static

/-- チュートリアルの `counter()`（`static int count = 0; count++; println("Count: {count}");`） -/
def counter : Fn Int Unit String := always 0 fun n _ => (n + 1, s!"Count: {n + 1}")

-- 「static変数」の例: 3回呼ぶと `Count: 1`、`Count: 2`、`Count: 3` になる
#guard run counter [(), (), ()] == ["Count: 1", "Count: 2", "Count: 3"]
#guard run counter [] == []

/-- `static int n = 5; n = n + k; return n;` -/
def addTo : Fn Int Int Int := always 5 fun n k => (n + k, n + k)

-- 0でない初期の値へは、2回目の呼び出しで戻らない
#guard run addTo [1, 1, 10, 0] == [6, 7, 17, 17]

/-- `static int s = k; s = s + 1; return s;`（初期化子が仮引数） -/
def fromArg : Fn Int Int Int := fun k => .decl k fun s => (s + 1, s + 1)

-- 初期化子は、最初の呼び出しのときの値で、1回だけ評価される
#guard run fromArg [10, 500, -3] == [11, 12, 13]
#guard inits fromArg [10, 500, -3] == 1 && inits fromArg [] == 0

/-- `if (k < 2) { return -1; } static int n = k * 10; n = n + 1; return n;` -/
def late : Fn Int Int Int := fun k => if k < 2 then .skip (-1) else .decl (k * 10) fun n => (n + 1, n + 1)

-- 宣言を通らない呼び出しでは、初期化されず、値も変わらない
#guard run late [0, 1, 7, 0, 3] == [-1, -1, 71, -1, 72]
#guard inits late [0, 1] == 0 && inits late [0, 7, 3] == 1

-- 2つの関数の変数は、互いに影響しない
#guard runAll (fun i => if i = 0 then addTo else fromArg) [(0, 1), (1, 100), (0, 1), (1, 7), (0, 1)] == [6, 101, 7, 102, 8]
-- 同じ動きの関数でも、変数は別である
#guard runAll (fun _ => addTo) [(0, 1), (1, 2), (0, 3), (1, 4)] == [6, 7, 9, 11]

-- 代入した場所の前の値だけが、代入のたびに1回ずつ破棄される（`Res b(2); b = move a;` は、`2` を破棄する）
#guard overwrite (2, []) 1 == (1, [2])
#guard [51, 52].foldl overwrite (50, []) == (52, [50, 51])

end CmVerify.Spec.Static.Test
