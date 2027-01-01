import CmVerify.Spec.Dispatch

/-!
# インターフェースを通した動的な呼び出しの意味論の確認

文書の例と、規則の境目を `#guard` で確かめる。
-/

namespace CmVerify.Spec.Dispatch.Test

open CmVerify.Spec
open CmVerify.Spec.Dispatch

/-- `docs/tutorials/ja/types/interfaces.md` の `Tally` の実装（`get` の戻り値は `n`、`inc` の戻り値は空の文字列で表す） -/
def tally : Impl Int Unit String :=
  { table := { type := "Tally", iface := "Counter" }, methods := [("inc", fun n _ => ("", n + 1)), ("get", reads fun n _ => toString n)] }

/-- 「インターフェース値」の例の、変換とコピー（値 `0` は `a`、`1` は `b`、`2` は `p`、`3` は `c`。セル `0` は `t`） -/
def tutorial : List (Op Int Unit) := [
  .step (.upcastValue 0 tally.table), .step (.copy 0), .invoke 0 "inc" (), .invoke 1 "inc" (), .invoke 0 "get" (), .invoke 1 "get" (), .direct 0 tally.table "get" (),
  .step (.upcastPointer 0 tally.table), .invoke 2 "inc" (), .direct 0 tally.table "get" (), .step (.upcastValue 0 tally.table), .invoke 3 "get" ()]

/-- 戻り値の並び -/
def results (impls : List (Impl σ α β)) (cells : List σ) (ops : List (Op σ α)) : Option (List β) := (run impls { cells } ops).map (·.1)

-- 「インターフェース値」の例は、`2 2 0`、`1`、`1` を出力する
#guard results [tally] [0] tutorial == some ["", "", "2", "2", "0", "", "1", "1"]

/-- `docs/design/CANONICAL_SPEC.md` の10.18節の例（値 `0` は `k`、`1` は `k2`、`2` は `p`） -/
def spec : List (Op Int Unit) := [
  .step (.upcastValue 0 tally.table), .step (.copy 0), .invoke 1 "inc" (), .invoke 0 "get" (), .invoke 1 "get" (), .direct 0 tally.table "get" (),
  .step (.upcastPointer 0 tally.table), .invoke 2 "inc" (), .direct 0 tally.table "get" ()]

-- 10.18節の例は、`1 1 0` と `1` を出力する
#guard results [tally] [0] spec == some ["", "1", "1", "0", "", "1"]

/-- `docs/tutorials/ja/types/interfaces.md` の「インターフェースの実装」の `draw` -/
def draws : List (Impl Int Unit String) := [
  { table := { type := "Circle", iface := "Drawable" }, methods := [("draw", reads fun r _ => s!"Drawing a circle with radius {r}")] },
  { table := { type := "Square", iface := "Drawable" }, methods := [("draw", reads fun s _ => s!"Drawing a square with side {s}")] }]

-- 同じ並びの中の2つのインターフェース値は、それぞれの型の実装を呼ぶ
#guard results draws [10, 5] [.step (.upcastValue 0 { type := "Circle", iface := "Drawable" }), .step (.upcastValue 1 { type := "Square", iface := "Drawable" }),
  .invoke 1 "draw" (), .invoke 0 "draw" ()] == some ["Drawing a square with side 5", "Drawing a circle with radius 10"]
-- 別の型の値を入れ直すと、入れ直した型の実装を呼ぶ
#guard results draws [10, 5] [.step (.upcastValue 0 { type := "Circle", iface := "Drawable" }), .step (.assignValue 0 1 { type := "Square", iface := "Drawable" }),
  .invoke 0 "draw" ()] == some ["Drawing a square with side 5"]
-- 実装の無い名前と、実装の無い型は、呼べない
#guard (results draws [10] [.step (.upcastValue 0 { type := "Circle", iface := "Drawable" }), .invoke 0 "print" ()]).isNone
#guard (results draws [10] [.step (.upcastValue 0 { type := "Line", iface := "Drawable" }), .invoke 0 "draw" ()]).isNone
#guard (results draws [10] [.invoke 0 "draw" ()]).isNone

/-- `docs/tutorials/ja/types/interfaces.md` の「実装漏れ」の `Foo` -/
def foo : Interface := { name := "Foo", methods := ["bar", "baz"] }

/-- `foo` の、名前の並びだけを持つ実装 -/
def fooImpl (names : List String) : Impl Unit Unit String :=
  { table := { type := "S", iface := "Foo" }, methods := names.map fun n => (n, reads fun _ _ => n) }

-- `baz` の無い実装は適合せず、宣言に無いメソッドがあっても適合する
#guard !(fooImpl ["bar"]).conforms foo && (fooImpl ["bar", "baz"]).conforms foo && (fooImpl ["extra", "baz", "bar"]).conforms foo
-- メソッドの表は、書いた順によらず、宣言の順に並ぶ
#guard ((fooImpl ["extra", "baz", "bar"]).slots foo).map (Option.map fun m => (m () ()).1) == [some "bar", some "baz"]
#guard ((fooImpl ["bar"]).slots foo).map Option.isSome == [true, false]

end CmVerify.Spec.Dispatch.Test
