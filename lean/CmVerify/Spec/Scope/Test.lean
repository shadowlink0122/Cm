import CmVerify.Spec.Scope

/-!
# `Spec/Scope.lean` の定義の確認

- `docs/design/CANONICAL_SPEC.md` の6.2節の例（`Outer`、`Category`）と、10.20節の例（`hw`）
- `docs/tutorials/ja/types/enums.md` の「ネスト型宣言」の例（`Msg`）
- 同じ名前を、違う場所に宣言したときの解決
- 名前の解決の読み方が分かれる名前
-/

namespace CmVerify.Spec.Scope.Test

/-- 6.2節の例の `Outer`、10.20節の例の `hw`、`Outer::Mid::Inner` の形の宣言（印は、正準の名前） -/
def book : Table String := Decl.tables [] [
  .type "Outer" "Outer" [.type "Inner" "Outer::Inner" [], .type "Mode" "Outer::Mode" [], .type "Mid" "Outer::Mid" [.type "Inner" "Outer::Mid::Inner" []]],
  .space "hw" [.value "K" "hw::K", .value "read_k" "hw::read_k"], .value "K" "K"]

#guard (book.map (·.1.text)) == ["Outer", "Outer::Inner", "Outer::Mode", "Outer::Mid", "Outer::Mid::Inner", "hw::K", "hw::read_k", "K"]
-- 表の印は、正準の名前と同じである
#guard book.all fun (p, tag) => p.text == tag
#guard scopes ["a", "b"] == [["a", "b"], ["a"], []] && scopes [] == [[]]

-- 外側の型の本体の中では、修飾しない名前と、部分的に修飾した名前で参照できる
#guard resolve book ["Outer"] ["Inner"] == some "Outer::Inner"
#guard resolve book ["Outer"] ["Mid", "Inner"] == some "Outer::Mid::Inner"
-- 1つ内側の型の本体の中では、いちばん内側の宣言を指す
#guard resolve book ["Outer", "Mid"] ["Inner"] == some "Outer::Mid::Inner" && resolve book ["Outer", "Mid"] ["Mode"] == some "Outer::Mode"
-- 外側からは、完全に修飾したパスで参照する（修飾しない名前と、部分的に修飾した名前は、宣言を指さない）
#guard resolve book [] ["Outer", "Inner"] == some "Outer::Inner" && resolve book [] ["Outer", "Mid", "Inner"] == some "Outer::Mid::Inner"
#guard resolve book [] ["Inner"] == none && resolve book [] ["Mid", "Inner"] == none
-- `K` は、`hw` の中では `hw::K` を、外ではトップレベルの `K` を指す
#guard resolve book ["hw"] ["K"] == some "hw::K" && resolve book [] ["K"] == some "K" && resolve book [] ["hw", "K"] == some "hw::K"
#guard resolve book ["hw"] ["hw", "K"] == some "hw::K"
-- 無い名前は、何も指さない
#guard resolve book [] ["hw", "L"] == none && resolve book ["hw"] ["Inner"] == none
-- ここまでの名前は、どの読み方でも同じ宣言を指す
#guard [([], ["Outer", "Inner"]), (["Outer"], ["Inner"]), (["Outer"], ["Mid", "Inner"]), (["Outer", "Mid"], ["Mode"]), (["hw"], ["K"]), ([], ["K"]), (["hw"], ["hw", "K"])].all
  fun ((at', name) : Path × Path) => settled book at' name

-- 読み方が分かれる名前: `a::a` の中の `a::f` は、名前の全体で探せば `a::f` を指し、先頭の `a` で決めれば何も指さない
def twice : Table String := Decl.tables [] [.space "a" [.value "f" "a::f", .space "a" [.value "g" "a::a::g"]]]
#guard resolve twice ["a", "a"] ["a", "f"] == some "a::f" && resolveHead twice ["a", "a"] ["a", "f"] == none && !settled twice ["a", "a"] ["a", "f"]

-- `b::b` と `b` に同じ名前の宣言があると、`b` の中の `b::f` は、内側から探せば `b::b::f` を、完全に修飾した名前と読めば `b::f` を指す
def inner : Table String := Decl.tables [] [.space "b" [.value "f" "b::f", .space "b" [.value "f" "b::b::f"]]]
#guard resolve inner ["b"] ["b", "f"] == some "b::b::f" && absolute inner ["b", "f"] == some "b::f" && !settled inner ["b"] ["b", "f"]
#guard settled inner [] ["b", "f"] && settled inner [] ["b", "b", "f"] && settled inner ["b", "b"] ["f"]

-- `Category` の値（`Sub` は値のスロットを消費しない）と、`Sub` の値
#guard number 0 [.nested "enum Sub { MEM = 10, REG }", .variant "A" (some 5), .variant "B" none] == [("A", 5), ("B", 6)]
#guard number 0 [.variant "MEM" (some 10), .variant "REG" none] == [("MEM", 10), ("REG", 11)]
-- 値を書かないメンバは、`0` から始まる。ネストした宣言は、どこに書いても数えない
#guard number 0 [.variant "A" none, .nested "struct P { int x; }", .variant "B" none, .variant "C" (some (-4)), .nested "enum Q { X }", .variant "D" none] ==
  [("A", 0), ("B", 1), ("C", -4), ("D", -3)]

end CmVerify.Spec.Scope.Test
