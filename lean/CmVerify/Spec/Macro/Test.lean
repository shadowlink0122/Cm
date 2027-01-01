import CmVerify.Spec.Macro

/-!
# `macro` の意味論の、具体的な値での確認
-/

namespace CmVerify.Spec.Macro

open CmVerify.Spec.Constant

/-- `int` の値 -/
def int (v : Int) : Val := .num (.known .int) (bitsOf 32 v)

/-- 関数マクロ `add` と `mul`（`docs/tutorials/ja/advanced/macros.md`） -/
def add : Func := ⟨[("a", .int .int), ("b", .int .int)], .int .int, .bin .add (.ref "a") (.ref "b")⟩
def mul : Func := ⟨[("a", .int .int), ("b", .int .int)], .int .int, .bin .mul (.ref "a") (.ref "b")⟩

-- 文書の例: `add(3, 5)` は `8`、`mul(4, 6)` は `24`、`add(mul(2, 3), 4)` は `10`
#guard call [] add [int 3, int 5] == .val (int 8)
#guard call [] mul [int 4, int 6] == .val (int 24)
#guard (call [] mul [int 2, int 3]).bind (fun v => call [] add [v, int 4]) == .val (int 10)
-- 文書の例: `macro int*() get_version = () => VERSION;` は `13`
#guard call (envOf [⟨"VERSION", .int .int, .num .int 13⟩]) ⟨[], .int .int, .ref "VERSION"⟩ [] == .val (int 13)

-- 実引数は、値にしてから渡す（字句の置き換えなら、`1 + 2 * 3 + 4` で `11` になる）
#guard ((eval [] (.bin .add (.num .int 1) (.num .int 2))).bind fun x => (eval [] (.bin .add (.num .int 3) (.num .int 4))).bind fun y => call [] mul [x, y]) == .val (int 21)

-- 参照は、宣言の型の値として計算する（`utiny` の `~5` は `250`、リテラルの `int` の計算なら `-6`）
#guard eval (envOf [⟨"M", .int .utiny, .num .int 5⟩]) (.un .bnot (.ref "M")) == .val (.num (.known .utiny) 250)
#guard eval [] (.un .bnot (.num .int 5)) == .val (int (-6))
-- `long` のマクロのシフトは、64ビットで計算する（`int` の計算なら、シフト量は `40 % 32` になる）
#guard eval (envOf [⟨"M", .int .long, .num .int 1⟩]) (.bin .shl (.ref "M") (.num .int 40)) == .val (.num (.known .long) (2 ^ 40))
#guard eval [] (.bin .shl (.num .int 1) (.num .int 40)) == .val (int 256)

-- 内側の宣言は、マクロを隠す（別の名前は、そのまま見える）
#guard eval ([("N", int 3)] ++ envOf [⟨"N", .int .int, .num .int 100⟩, ⟨"M", .int .int, .num .int 7⟩]) (.bin .add (.ref "N") (.ref "M")) == .val (int 10)
-- 関数マクロの仮引数も、同じ名前のマクロを隠す
#guard call (envOf [⟨"x", .int .int, .num .int 100⟩]) ⟨[("x", .int .int)], .int .int, .bin .add (.ref "x") (.num .int 1)⟩ [int 3] == .val (int 4)

-- 実引数の値は、仮引数の型へ変換する（個数が違えば、値は無い）
#guard call [] ⟨[("x", .int .long)], .int .long, .bin .mul (.ref "x") (.num .long 1000000)⟩ [int 5000] == .val (.num (.known .long) 5000000000)
#guard call [] add [int 3] == .invalid
#guard call [] add [int 3, .bool true] == .invalid

end CmVerify.Spec.Macro
