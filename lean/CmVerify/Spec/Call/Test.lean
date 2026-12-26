import CmVerify.Spec.Call

/-!
# 関数の呼び出しの意味論の確認

文書の例の値と、再帰の関数の性質を確かめる。
-/

namespace CmVerify.Spec.Call.Test

open CmVerify.Spec

-- `functions.md` の「値渡し」と「ポインタ渡し」（`increment(x)` の後は `10`、`increment(&x)` の後は `11`）
#guard (call .value (10 : Int) (· + 1)).caller == 10
#guard (call .pointer (10 : Int) (· + 1)).caller == 11
-- `functions.md` の「固定長配列の引数」（`fill_copy(a)` の後は `1`、`fill_ptr(a)` の後は `777`）
#guard (call .value [1, 2, 3] (·.set 0 777)).caller == [1, 2, 3]
#guard (call .pointer [1, 2, 3] (·.set 0 777)).caller == [777, 2, 3]
-- `structs.md` の「値渡し」と「ポインタ渡し」（`modify(p1)` の後は `10`、`modify(&p1)` の後は `100`）
#guard (call .value ((10, 20) : Int × Int) fun p => (100, p.2)).caller.1 == 10
#guard (call .pointer ((10, 20) : Int × Int) fun p => (100, p.2)).caller == (100, 20)
-- 渡し方によらず、呼び出し先は、自分が書き換えた値を読む
#guard [Pass.value, .pointer].all fun p => (call p (10 : Int) (· + 1)).callee == 11

-- 実引数は、同じ位置の仮引数に届く
#guard arrival ["int", "string"] [⟨"int", "3"⟩, ⟨"string", "x"⟩] == some ["a0=3", "a1=x"]
#guard arrival [] [] == some []
-- 個数か型の合わない呼び出しは、値を定めない
#guard arrival ["int", "int"] [⟨"int", "3"⟩] == none
#guard arrival ["int"] [⟨"int", "3"⟩, ⟨"int", "4"⟩] == none
#guard arrival ["int", "string"] [⟨"string", "x"⟩, ⟨"int", "3"⟩] == none

-- `functions.md` の「デフォルト引数」（`log("System started")` は `1`、`log("Debug info", 3)` は `3`）
#guard complete [none, some "1"] ["System started"] == some ["System started", "1"]
#guard complete [none, some "1"] ["Debug info", "3"] == some ["Debug info", "3"]
#guard complete [some 1, some 2, some 3] [7] == some [7, 2, 3]
#guard complete [some 1, some 2, some 3] ([] : List Nat) == some [1, 2, 3]
#guard complete [none, some 2] ([] : List Nat) == none
#guard complete [some 1] [7, 8] == none

-- 3.0節の2つの例
#guard clash ⟨"int", ["int"]⟩ ⟨"double", ["double"]⟩ == .overload
#guard clash ⟨"int", []⟩ ⟨"int", []⟩ == .duplicate

-- `functions.md` の「問題1: 階乗関数」（`5! = 120`）
#guard factorial 5 == 120
-- `int` に収まる階乗は `12` まで、`long` に収まる階乗は `20` までである
#guard (fits .int (factorial 12)).isSome && (fits .int (factorial 13)).isNone
#guard (fits .long (factorial 20)).isSome && (fits .long (factorial 21)).isNone
#guard fits .tiny (-128) == some (-128) && fits .tiny (-129) == none && fits .utiny 255 == some 255 && fits .utiny 256 == none

-- フィボナッチ数は、2つの関数の呼び出しに分かれる定義の式を満たす
#guard (List.range 40).all fun n => fibonacci (n + 2) == fibonacci (n + 1) + fibonacci n
#guard (List.range 10).map fibonacci == [0, 1, 1, 2, 3, 5, 8, 13, 21, 34]
-- 互除法の値は、標準ライブラリの最大公約数と同じである
#guard (List.range 30).all fun a => (List.range 30).all fun b => euclid a b == Nat.gcd a b
#guard (List.range 12).all fun n => power 3 n == 3 ^ n && power (-2) n == (-2) ^ n
#guard [0, 1, 10, 1000, 10000].all fun n => sumTo n == n * (n + 1) / 2
-- アッカーマン関数の、`m` が `3` までの閉じた式
#guard (List.range 6).all fun n =>
  ackermann 0 n == n + 1 && ackermann 1 n == n + 2 && ackermann 2 n == 2 * n + 3 && ackermann 3 n == 2 ^ (n + 3) - 3
#guard (List.range 50).all fun n => isEven n == (n % 2 == 0) && isOdd n == (n % 2 == 1)
#guard ringA 7 == "ABCABCAb" && ringB 1 == "Bc" && ringC 0 == "c"
#guard position [1, 3, 5] 5 == 2 && position [1, 3, 5] 4 == -1
-- ハノイの塔の手順の数は `2^n - 1` で、いちばん大きい円盤は1回だけ動く
#guard (List.range 7).all fun n => (hanoi n "A" "C" "B").length == 2 ^ n - 1
#guard hanoi 2 "A" "C" "B" == [(1, "A", "B"), (2, "A", "C"), (1, "B", "C")]

end CmVerify.Spec.Call.Test
