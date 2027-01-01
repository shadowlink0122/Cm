import CmVerify.Spec.Layout.Enum

/-!
# ペイロード付きenumの配置の定義を、文書の例と、手で決まる例で確かめる
-/

namespace CmVerify.Spec.Layout.Enum

private def int : Ty := .prim .int
private def long : Ty := .prim .long
private def tiny : Ty := .prim .tiny

/-- 大きさとアライメント -/
private def both (vs : Variants) : Option Nat × Option Nat := (sizeOf (ty vs), alignOf (ty vs))

-- 10.17節の例: `enum E { A(int), B }` は12で、最大のペイロードが12バイトなら16、16バイトなら20
#guard both [some int, none] == (some 12, some 4)
#guard both [some (.struct [int, int, int]), none] == (some 16, some 4)
#guard both [some (.struct [long, long])] == (some 20, some 4)
-- `variables.md` の例: `Color` は4、`Shape` は12、`Slot` は20
#guard both [none, none, none] == (some 4, some 4)
#guard both [some int, some long] == (some 12, some 4)
#guard both [none, some (.struct [long, long])] == (some 20, some 4)
-- 小さいペイロードだけでも、ペイロードの領域は8バイトある
#guard both [some tiny, none] == (some 12, some 4)
-- 大きさは、バリアントの順と、ペイロードの無いバリアントの数によらない
#guard sizeOf (ty [some tiny, some (.struct [long, long, long]), none]) == sizeOf (ty [none, none, some (.struct [long, long, long]), some tiny])
-- 入れ子のenumは、内側の配置の全体が外側のペイロードになる（`4 + 12` と `4 + (4 + 12)`）
#guard both [none, some (ty [some int, none])] == (some 16, some 4)
#guard both [some (ty [none, some (ty [some int, none])])] == (some 20, some 4)
-- ペイロードの無いenumのペイロードは、4バイトの値である
#guard both [some (ty [none, none]), none] == (some 12, some 4)
-- 4の倍数にならないペイロードの大きさは規定しない（アライメントは4である）
#guard both [some (.struct [.array tiny 13]), none] == (none, some 4)
-- 規定しない型（ジェネリックenumの具体化）をペイロードに持つenumも、規定しない
#guard both [some .unspecified, none] == (none, none)
-- 定理に書く式
#guard term [none, some int] == "(Spec.Layout.Enum.ty [none, some (Spec.Layout.Ty.prim Spec.Layout.Prim.int)])"

-- バイトの並びは、下位のバイトから並ぶ
#guard bytes 4 0x01020304 == [some 4, some 3, some 2, some 1]
#guard bytes 2 (2 ^ 16 - 2) == [some 254, some 255]
-- `Val(int)`（番号1）の `-2` は、タグの4バイト、値の4バイト、規定しない4バイトになる
#guard encode 12 1 (bytes 4 (2 ^ 32 - 2)) ==
  [some 1, some 0, some 0, some 0, some 254, some 255, some 255, some 255, none, none, none, none]
-- ペイロードの無いバリアントは、タグだけが決まる
#guard encode 12 2 [] == bytes 4 2 ++ hidden 8
-- 構造体の詰め物は規定しない（`struct { tiny a; int b; tiny c; }`）
#guard structImage [(tiny, bytes 1 7), (int, bytes 4 1), (tiny, bytes 1 9)] ==
  some ([some 7, none, none, none, some 1, some 0, some 0, some 0, some 9, none, none, none])
#guard runs ([some 7, none, none, none, some 1, some 0, some 9, none]) == [(0, 1), (4, 3)]
#guard runs (encode 12 1 (bytes 8 5)) == [(0, 12)]
#guard runs (hidden 3) == []

end CmVerify.Spec.Layout.Enum
