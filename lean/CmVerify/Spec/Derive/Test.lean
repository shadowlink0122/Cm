import CmVerify.Spec.Derive

/-!
# 自動実装の意味論の確認

`docs/tutorials/ja/advanced/with-keyword.md` の例と表を、定義が再現することを確かめる。
-/

namespace CmVerify.Spec.Derive.Test

private def int (v : Int) : Value := .int .int v
private def ints (vs : List Int) : List Value := vs.map int
private def pair (x y : Int) : Value := .record "Point" ["x", "y"] [int x, int y]

/-! ## チュートリアルの例 -/

-- 「Eq - 等価比較」
#guard eq (pair 1 2) (pair 1 2) == some true && ne (pair 1 2) (pair 1 2) == some false
private def bag (items fixed : List Int) : Value := .record "Bag" ["items", "fixed"] [.slice (ints items), .array (ints fixed)]
#guard eq (bag [1, 2, 3] [7, 8, 9]) (bag [1, 2, 3] [7, 8, 9]) == some true
#guard eq (bag [1, 2, 3] [7, 8, 9]) (bag [1, 2, 3, 4] [7, 8, 9]) == some false
-- 「ユニオン・動的スライスの型引数」
private def box (v : Value) : Value := .record "Box" ["v"] [v]
#guard eq (box (.union 0 (int 1))) (box (.union 0 (int 1))) == some true
#guard eq (box (.union 0 (int 1))) (box (.union 1 (.text "x"))) == some false
#guard eq (box (.slice (ints [1, 2, 3]))) (box (.slice (ints [1, 2, 3]))) == some true
-- 「Debug / Display - 文字列化」
private def user : Value := .record "User" ["id", "name"] [int 7, .text "cm"]
#guard debug user == some "User { id: 7, name: cm }" && display user == some "(7, cm)"
-- `docs/architecture/codegen/interfaces/derive-with.md` の「`with Debug`」
#guard debug (.record "Wrap" ["core", "tag"] [.record "Inner" ["v"] [int 9], int 4]) == some "Wrap { core: Inner { v: 9 }, tag: 4 }"
-- 「フィールド型の対応範囲」の、値だけのenumの例
#guard debug (.record "S" ["c"] [.names 5]) == some "S { c: 5 }"

/-! ## 順序 -/

-- 先のフィールドで決まれば、後のフィールドは見ない
#guard lt (pair 1 9) (pair 2 0) == some true && lt (pair 2 0) (pair 1 9) == some false && lt (pair 1 2) (pair 1 3) == some true
#guard lt (pair 1 2) (pair 1 2) == some false && le (pair 1 2) (pair 1 2) == some true && ge (pair 1 2) (pair 1 2) == some true && gt (pair 1 2) (pair 1 2) == some false
-- 符号なしの型は、符号なしで比べる
#guard lt (box (.int .utiny 200)) (box (.int .utiny 100)) == some false && lt (box (.int .tiny (-56))) (box (.int .tiny 100)) == some true
#guard lt (box (.int .char 200)) (box (.int .char 97)) == some false
#guard lt (box (.text "ab")) (box (.text "b")) == some true && lt (box (.text "z")) (box (.text "あ")) == some true && lt (box (.text "")) (box (.text "a")) == some true
#guard lt (box (.bool false)) (box (.bool true)) == some true && lt (box (.names (-5))) (box (.names 7)) == some true
-- `NaN` との順序は定まらない
#guard lt (box (.real Float.binary64 (Float.nanBits Float.binary64))) (box (.real Float.binary64 0)) == none

/-! ## ハッシュ -/

-- FNV-1aの混合を、式のまま書いたものと同じである
#guard hash (pair 10 20) == some (((0x811c9dc5#32 ^^^ 10#32) * 16777619#32 ^^^ 20#32) * 16777619#32)
#guard hash (box (.int .long 0x100000005)) == hash (box (int 5)) && hash (box (.int .tiny (-1))) == hash (box (int (-1))) && hash (box (.int .utiny 255)) == hash (box (int 255))
-- ネストした構造体は、その `hash()` を混ぜ、配列は、要素を順に混ぜる
#guard hash (box (pair 1 2)) == (hash (pair 1 2)).map fun h => mix basis h
#guard hash (box (.array (ints [1, 2]))) == hash (pair 1 2)
#guard hash (box (.text "a")) == none && hash (box (.slice [])) == none

/-! ## 対応の表 -/

private def row (t : FieldTy) : List Bool := [.eq, .ord, .hash, .debug, .display, .clone].map (derivable · t)
#guard [FieldTy.integral, .real, .text, .record, .names].map row ==
  [[true, true, true, true, true, true], [true, true, false, true, true, true], [true, true, false, true, true, true], [true, true, true, true, true, true], [true, true, true, true, true, true]]
#guard [FieldTy.array false .integral, .array true .integral, .array false .text].map row ==
  [[true, false, true, false, false, true], [true, false, false, false, false, true], [true, false, false, false, false, true]]
#guard [FieldTy.union, .slice, .grid, .tagged].map row ==
  [[true, false, false, false, false, true], [true, false, false, false, false, true], [false, false, false, false, false, true], [false, false, false, false, false, true]]

end CmVerify.Spec.Derive.Test
