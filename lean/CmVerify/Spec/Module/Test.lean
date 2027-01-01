import CmVerify.Spec.Module

/-!
# モジュールの取り込みの規則の確認

文書の例と、規則から手で決まる例を、ビルドのときに確かめる。
-/

namespace CmVerify.Spec.Module.Test

open CmVerify.Spec.Module

/-! ## 使える名前 -/

-- 「相対パスのインポート」の `import ../../lib/consts;`（公開した名前を、修飾なしでも使える）
#guard visible .whole "lib/consts" ["twice"] == [("consts::twice", "twice"), ("twice", "twice")]
-- 「エイリアスインポート」の `import std::io as io;`（別名で修飾した名前だけを使える）
#guard visible (.renamed "io") "std/io" ["println"] == [("io::println", "println")]
#guard visible .star "utils" ["add", "mul"] == [("add", "add"), ("mul", "mul")]
-- 「同名シンボルの多重import」の `import ./b::{compute as compute_b};`（元の名前では使えない）
#guard visible (.chosen [("compute", "compute_b")]) "b" ["compute", "other"] == [("compute_b", "compute")]
-- 公開していない名前を選んでも、使えるようにならない
#guard visible (.chosen [("inner", "inner")]) "b" ["compute"] == []

/-! ## 名前の解決と、呼び出しの値 -/

/-- 2つのモジュールが、同じ名前の公開していない関数を持つ -/
private def two : List File := [
  { path := "main", imports := [("a", .star), ("b", .renamed "y")], funcs := [{ name := "helper", exported := false, factor := 5 }] },
  { path := "a", funcs := [{ name := "from_a", exported := true, factor := 1, calls := ["helper"] }, { name := "helper", exported := false, factor := 10 }] },
  { path := "b", imports := [("a", .whole)], funcs := [{ name := "from_b", exported := true, factor := 2, calls := ["helper", "a::from_a"] }, { name := "helper", exported := false, factor := 20 }] } ]

private def main : File := two[0]!

#guard resolve two main "from_a" == some ("a", "from_a")
#guard resolve two main "y::from_b" == some ("b", "from_b")
-- 自分の宣言を指し、モジュールの公開していない関数とは混ざらない
#guard resolve two main "helper" == some ("main", "helper")
#guard resolve two two[2]! "helper" == some ("b", "helper")
-- 別名を付けたら、修飾しない名前では使えない
#guard resolve two main "from_b" == none
#guard resolve two main "y::helper" == none

private def value (names : List String) (x : Int) : Option (List Int) :=
  (names.mapM fun n => do call two 8 (← resolve two main n) x : StateT Counts Option (List Int)).run' []

-- `from_a(3)` は `3 * 1 + 1`（1回目の呼び出し）と、`helper(3)` の `3 * 10 + 2` の和である
#guard value ["from_a"] 3 == some [36]
-- 2回目は、回数の分だけ増える
#guard value ["from_a", "from_a"] 3 == some [36, 40]
-- `b` の中から呼ぶ `a::from_a` も、同じ回数を増やす
#guard value ["from_a", "y::from_b"] 3 == some [36, 3 * 2 + 1 + (3 * 20 + 2) + 40]
#guard value ["helper"] 3 == some [16]
-- 2つのファイルから同じ名前を取り込むと、どちらを指すかが決まらない
#guard resolve (two.map fun u => { u with funcs := u.funcs.map fun f => { f with exported := true } }) { main with funcs := [], imports := [("a", .star), ("b", .star)] } "helper" == none

end CmVerify.Spec.Module.Test
