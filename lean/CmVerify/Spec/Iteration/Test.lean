import CmVerify.Spec.Iteration

/-!
# ループの反復ごとの初期化の定義の確認

小さな例で、定義の値が文書の説明のとおりになることを、ビルドのときに確かめる。
-/

namespace CmVerify.Spec.Iteration.Test

/-- `int v; <読む> v = 7; <読む>` -/
def zeroed : List (Step Int) := [.declare fun _ => 0, .read, .write fun _ _ => 7, .read]

/-- `int v = i * 10; <読む> v = v + 1; <読む>` -/
def indexed : List (Step Int) := [.declare fun i => i * 10, .read, .write fun _ v => v + 1, .read]

/-- 宣言をループの外に置いたもの（本体は `<読む> v = v + 1;`） -/
def outside : List (Step Int) := [.read, .write fun _ v => v + 1]

-- 初期化子の無い宣言は、反復のたびにゼロ値で始まる（場所に `-9` が残っていても変わらない）
#guard loop zeroed [0, 1, 2] (-9) == [0, 7, 0, 7, 0, 7]
-- 反復の番号から決まる初期化子は、反復ごとに計算し直す
#guard loop indexed [0, 1, 2] (-9) == [0, 1, 10, 11, 20, 21]
-- 反復の順序が変わっても、それぞれの反復で読む値は変わらない
#guard loop indexed [2, 0] (-9) == [20, 21, 0, 1]
-- 反復が無ければ、何も読まない
#guard loop zeroed [] (-9) == []
-- ループの外で宣言した変数は、前の反復で書いた値を引き継ぐ
#guard loop outside [0, 1, 2] 5 == [5, 6, 7]

end CmVerify.Spec.Iteration.Test
