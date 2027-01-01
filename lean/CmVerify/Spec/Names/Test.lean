import CmVerify.Spec.Names

/-!
# `Spec/Names.lean` の定義の確認

- 仕様書の「識別子の予約」の例と、3.0節の例
- 規則から手で決まる例
-/

namespace CmVerify.Spec.Names.Test

open CmVerify.Spec.Names

-- 「識別子の予約」の例（`Box__int` と `x__y` はエラー、`_helper` は自由）
#guard declare .struct "Box__int" == .rejected reservedDiag
#guard declare .variable "x__y" == .rejected reservedDiag
#guard declare .function "_helper" == .accepted
-- 予約の理由に挙がっている名前
#guard ["Type__method", "__anon_mode", "Outer__Inner", "__println__"].all reserved
-- 連続する2つのアンダースコアは、先頭、途中、末尾、3つ以上のどこにあっても予約である
#guard ["__a", "a__b", "a__", "__", "a___b", "___"].all reserved
-- 1つのアンダースコアは、幾つあっても自由である
#guard ["_", "_a", "a_", "_a_b_c_", "a_b", "cm_alloc", "print", "sin", ""].all (!reserved ·)
-- 外部の関数の宣言は、対象にならない（`__errno_location` は「識別子の予約」の例）
#guard declare .external "__errno_location" == .accepted
-- 「識別子の予約」の一覧にある12種類の宣言は、全て対象になる
#guard [Site.struct, .enum, .interface, .typedef, .function, .method, .variable, .constant, .field, .member,
  .param, .declarator].all (declare · "a__b" == .rejected reservedDiag)

-- 3.0節の例（外部の `sin` の宣言と、本体つきの `sin` の定義）
#guard define ["sin"] "sin" == .rejected (externalDiag "sin")
#guard define ["sin"] "cos" == .accepted
#guard define [] "sin" == .accepted
#guard define [] "print" == .accepted
#guard define ["sin"] "si__n" == .rejected reservedDiag

-- 名前が完全に一致する関数だけが呼ばれる（先頭が同じ名前の関数は、どちらの順に書いても選ばれない）
def pair : List (Fn Int Int) := [⟨"item_array", (· + 100)⟩, ⟨"item", (· + 1)⟩]
#guard call pair "item" 5 == some 6
#guard call pair.reverse "item" 5 == some 6
#guard call pair "item_array" 5 == some 105
#guard call pair "ite" 5 == none
#guard calls pair "item" [1, 2, 3] == some ([2, 3, 4], 3)

-- 期待する出力の例（`2 * 7 + 5 * 3 + 1000 = 1029`、`0.5 * 8 + 100 = 104`、`2.0 * 8 + 4.0 * 4 + 100 = 132`）
#guard (Entry.mk "malloc" .libc .ints).expected [[2, 5], [5, 9]] == ["1029", "1062", "2"]
#guard (Entry.mk "sin" .math .real).expected [[2]] == ["104", "1"]
#guard (Entry.mk "pow" .math .reals).expected [[8, 16]] == ["132", "1"]
-- 期待する出力は、名前によらない
#guard ["print", "malloc", "cm_alloc", "add_long"].all fun n =>
  (Entry.mk n .builtin .ints).expected [[2, 5]] == (Entry.mk "plain" .builtin .ints).expected [[2, 5]]

end CmVerify.Spec.Names.Test
