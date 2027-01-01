import CmVerify.Spec.Zero

/-!
# 型ごとのゼロ値の定義の確認

`CmVerify/Spec/Zero.lean` の定義が、文書の例のとおりの値を返すことを、具体的な値で確かめる。
-/

namespace CmVerify.Spec.Zero.Test

open CmVerify.Spec.Zero

-- 10.6節の例（`int`、`double`、`bool`、`string`、`int*`）
#guard [Ty.num, .float, .bool, .text, .pointer].map zero == [.num 0, .bits 0, .bool false, .text "", .null]
-- 10.6節の「再帰的に」（構造体の中の、固定長配列、文字列、スライス）
#guard zero (.struct [.num, .array 2 (.struct [.text, .bool]), .slice]) == .struct [.num 0, .seq [.struct [.text "", .bool false], .struct [.text "", .bool false]], .seq []]
-- 「宣言の先頭の変種」（ユニオンと、ペイロード付きenum）
#guard zero (.union [.struct [.num, .text], .num]) == .variant 0 (some (.struct [.num 0, .text ""]))
#guard zero (.enum [none, some .num]) == .variant 0 none && zero (.enum [some .num, none]) == .variant 0 (some (.num 0))

end CmVerify.Spec.Zero.Test
