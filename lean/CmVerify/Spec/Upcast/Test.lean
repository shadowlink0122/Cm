import CmVerify.Spec.Upcast

/-!
# 具象の型からインターフェースへの変換の意味論の確認

`CmVerify/Spec/Upcast.lean` の定義を、文書のコードの例と照らす。
具象の値は、フィールドが1つの構造体なので、そのフィールドの値（整数）で表す。
-/

namespace CmVerify.Spec.Upcast.Test

open CmVerify.Spec.Upcast

/-- `Counter` を実装した `C` のメソッドの表 -/
def counterOfC : Table := { type := "C", iface := "Counter" }

/-- `inc()` による変更（`self.n = self.n + 1;`） -/
def inc (n : Int) : Int := n + 1

/-- 具象の変数だけがある、最初の状態 -/
def start (cells : List Int) : State Int := { cells }

/-- 操作を順に行った後の状態 -/
def after (cells : List Int) (steps : List (Step Int)) : State Int := exec (start cells) steps

/-- 10.18節のコードの例の、1つ目の出力までの操作（`C c = {n: 0}; Counter k = c; Counter k2 = k; k2.inc();`） -/
def specFirst : List (Step Int) := [.upcastValue 0 counterOfC, .copy 0, .call 1 inc]

/-- 10.18節のコードの例の、2つ目の出力までの操作（続けて `Counter* p = &c; p->inc();`） -/
def specSecond : List (Step Int) := specFirst ++ [.upcastPointer 0 counterOfC, .call 2 inc]

-- 10.18節のコードの例の1つ目の出力は `1 1 0` である（`k.get()`、`k2.get()`、`c.n` の順）
#guard
  let s := after [0] specFirst
  (view s 0, view s 1, s.cells[0]?) == (some 1, some 1, some 0)
-- 10.18節のコードの例の2つ目の出力は `1` である（`c.n`）
#guard (after [0] specSecond).cells[0]? == some 1
-- 全てのセルの値（`c`、`k` と `k2` が共有する複製）は、1つ目の出力の時点で `0` と `1`、2つ目の出力の時点で `1` と `1` である
#guard run [0] specFirst == [0, 1]
#guard run [0] specSecond == [1, 1]
-- `p` を通した変更は、`k` と `k2` の複製には届かない
#guard
  let s := after [0] (specSecond ++ [.call 2 inc])
  (view s 0, view s 1, view s 2, s.cells[0]?) == (some 1, some 1, some 2, some 2)

/-- `Counter` を実装した `Tally` のメソッドの表 -/
def counterOfTally : Table := { type := "Tally", iface := "Counter" }

/-- チュートリアルの例の、1つ目の出力までの操作（`Tally t = Tally{n: 0}; Counter a = t; Counter b = a; a.inc(); b.inc();`） -/
def tutorialFirst : List (Step Int) := [.upcastValue 0 counterOfTally, .copy 0, .call 0 inc, .call 1 inc]

/-- チュートリアルの例の、2つ目の出力までの操作（続けて `Counter* p = &t; (*p).inc();`） -/
def tutorialSecond : List (Step Int) := tutorialFirst ++ [.upcastPointer 0 counterOfTally, .call 2 inc]

/-- チュートリアルの例の、3つ目の出力までの操作（続けて `Counter c = t as Counter;`） -/
def tutorialThird : List (Step Int) := tutorialSecond ++ [.upcastValue 0 counterOfTally]

-- `docs/tutorials/ja/types/interfaces.md` の「インターフェース値」の例の出力は、`2 2 0`、`1`、`1` である
#guard
  let s := after [0] tutorialFirst
  (view s 0, view s 1, s.cells[0]?) == (some 2, some 2, some 0)
#guard (after [0] tutorialSecond).cells[0]? == some 1
#guard view (after [0] tutorialThird) 3 == some 1

-- `docs/tutorials/ja/advanced/slices.md` の文のとおり、具象の変数を格納した後でその変数を変えても、格納済みの要素は変わらない
#guard
  let s := after [7] [.upcastValue 0 counterOfC, .write 0 inc]
  (view s 0, s.cells[0]?) == (some 7, some 8)
-- インターフェース型の変数を格納したときは、その変数と格納済みの要素が、同じ具象の値を共有する
#guard
  let s := after [7] [.upcastValue 0 counterOfC, .copy 0, .call 0 inc]
  (view s 0, view s 1) == (some 8, some 8)

-- 同じ値から2回変換した2つのインターフェース値は、互いに独立である
#guard
  let s := after [5] [.upcastValue 0 counterOfC, .upcastValue 0 counterOfC, .call 0 inc, .call 1 inc, .call 1 inc]
  (view s 0, view s 1, s.cells[0]?) == (some 6, some 7, some 5)
-- 同じ値のアドレスから2回変換した2つのポインタは、同じ記憶域を指す
#guard
  let s := after [5] [.upcastPointer 0 counterOfC, .upcastPointer 0 counterOfC, .call 0 inc, .call 1 inc]
  (view s 0, view s 1, s.cells[0]?) == (some 7, some 7, some 7)

-- 値から変換した値を代入すると、代入先は新しい複製を指し、前の複製を指すコピーは、前の値のままである
#guard
  let s := after [3, 9] [.upcastValue 0 counterOfC, .copy 0, .assignValue 0 1 counterOfTally, .call 0 inc]
  (view s 0, view s 1, s.cells[0]?, s.cells[1]?) == (some 10, some 3, some 3, some 9)
-- インターフェース値を代入すると、代入先は、代入元と同じ複製を指す
#guard
  let s := after [3, 9] [.upcastValue 0 counterOfC, .upcastValue 1 counterOfTally, .assignCopy 0 1, .call 0 inc]
  (view s 0, view s 1, tableOf s 0) == (some 10, some 10, some counterOfTally)
-- ポインタから変換した値を代入すると、代入先は、新しい変換元の記憶域を指す
#guard
  let s := after [3, 9] [.upcastPointer 0 counterOfC, .assignPointer 0 1 counterOfTally, .call 0 inc]
  (s.cells, tableOf s 0) == ([3, 10], some counterOfTally)

-- メソッドの表は、変換元の型と変換先のインターフェースで決まり、コピーと呼び出しの後も変わらない
#guard
  let s := after [1, 2] [.upcastValue 0 counterOfC, .upcastPointer 1 counterOfTally, .copy 0, .copy 1, .call 2 inc, .write 1 inc]
  [tableOf s 0, tableOf s 1, tableOf s 2, tableOf s 3] ==
    [some counterOfC, some counterOfTally, some counterOfC, some counterOfTally]

-- 宣言の操作は、新しいセルを足す
#guard run ([] : List Int) [.declare 4, .upcastValue 0 counterOfC, .call 0 inc] == [4, 5]
-- 存在しないセルやインターフェース値を指す操作は、何も変えない
#guard run [1] [.upcastValue 3 counterOfC, .copy 0, .call 0 inc, .write 2 inc] == [1]

end CmVerify.Spec.Upcast.Test
