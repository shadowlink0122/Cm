import CmVerify.Spec.Layout.Union

/-!
# typedefユニオンの配置の定義を、文書の例と、手で決まる例で確かめる
-/

namespace CmVerify.Spec.Layout.Union

private def int : Ty := .prim .int
private def long : Ty := .prim .long
private def char : Ty := .prim .char
private def tiny : Ty := .prim .tiny

/-- 大きさとアライメント -/
private def both (vs : Variants) : Option Nat × Option Nat := (sizeOf (ty vs), alignOf (ty vs))

-- 10.17節の例: `typedef IL = int | long;` は12
#guard both [some int, some long] == (some 12, some 4)
-- 10.17節の規則: 最大のペイロードが12バイトなら16、16バイトなら20
#guard both [some (.struct [int, int, int]), some tiny] == (some 16, some 4)
#guard both [some tiny, some (.struct [long, long])] == (some 20, some 4)
-- `variables.md` の例: `typedef IntOrChar = int | char;` は12
#guard both [some int, some char] == (some 12, some 4)
-- 小さい変種だけでも、ペイロードの領域は8バイトある
#guard both [some tiny, some (.prim .bool)] == (some 12, some 4)
-- `null` の変種は、置く場所によらず、大きさに影響しない
#guard both [some int, none] == (some 12, some 4) && both [none, some int] == both [some int]
-- 大きさは、変種の順によらない
#guard sizeOf (ty [some tiny, some (.struct [long, long, long])]) == some 28 && sizeOf (ty [some (.struct [long, long, long]), some tiny]) == some 28
-- 変種に書いたユニオンは、内側の配置の全体がペイロードになる（`4 + 12`）
#guard both [some (ty [some int, some .text]), some (.prim .bool)] == (some 16, some 4)
-- 4の倍数にならないペイロードの大きさは規定しない（アライメントは4である）
#guard both [some (.struct [.array tiny 13]), some tiny] == (none, some 4)
-- 同じペイロードを持つenumと、同じ配置になる
#guard both [some long, none] == (sizeOf (Enum.ty [some long, none]), alignOf (Enum.ty [some long, none]))
-- ユニオンのフィールドの後ろの `long` は、アライメント8の位置へ進む（`tiny`、ユニオン、`short`、ユニオン、`long`）
#guard offsets [tiny, ty [some int, some long], .prim .short, ty [some int, some long], long] == some [0, 4, 16, 20, 32]
-- 定理に書く式
#guard term [none, some int] == "(Spec.Layout.Union.ty [none, some (Spec.Layout.Ty.prim Spec.Layout.Prim.int)])"
-- `int | long` の `long`（番号1）の `-2` は、タグの4バイトと、値の8バイトになる
#guard image [some int, some long] 1 (Enum.bytes 8 (2 ^ 64 - 2)) == (Enum.bytes 4 1) ++ (Enum.bytes 8 (2 ^ 64 - 2))
-- 小さい変種は、残りのバイトを規定しない
#guard image [some int, some long] 0 (Enum.bytes 4 7) == [some 0, some 0, some 0, some 0, some 7, some 0, some 0, some 0] ++ Enum.hidden 4
-- `null` の変種は、タグだけが決まる
#guard Enum.runs (image [some int, none] 1 []) == [(0, 4)]

end CmVerify.Spec.Layout.Union
