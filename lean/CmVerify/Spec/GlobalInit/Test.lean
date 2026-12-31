import CmVerify.Spec.GlobalInit

/-!
# グローバル変数の初期化の定義の確認

規則から手で決まる例を、ビルドのときに確かめる。
-/

namespace CmVerify.Spec.GlobalInit

/-- 整数の `n` 個の変数の、`main` の本体に入るときの値 -/
def finals (gs : List (Init Int)) : List Int := (List.range gs.length).map (atEntry (fun _ => 0) gs).vals

-- `int g_a = read_b(); int g_b = 40;` は、後で宣言した定数の値を読む
#guard finals [.run fun s => (s, s 1 + 2), .fixed 40] == [42, 40]

-- `int g_a = read_b(); int g_b = make(); int g_c = read_b();` は、`g_b` の評価の前はゼロ値を、後は値を読む
#guard finals [.run fun s => (s, s 1), .run fun s => (s, 7), .run fun s => (s, s 1)] == [0, 7, 7]

-- 後で宣言した変数への書き込みは、定数だけの初期化子の変数では残り、実行時の初期化子の変数では上書きされる
#guard finals [.run fun s => (store (store s 1 50) 2 60, 1), .run fun s => (s, 3), .fixed 7] == [1, 3, 60]

-- 自分自身の変数を読む初期化子は、ゼロ値を読む
#guard finals [.run fun s => (s, s 0 + 5)] == [5]

-- 前の変数から次の変数を求める並びは、宣言の順に決まる
#guard finals [.run fun s => (s, 3), .run fun s => (s, s 0 * 2 + 1), .run fun s => (s, s 1 * 2 + 1 + s 0)] == [3, 7, 18]

-- 呼ばれるたびに数える関数は、初期化子の数だけ、宣言の順に呼ばれる
#guard finals (.fixed 0 :: [1, 2, 3, 4].map fun (i : Int) => .run fun s => (store s 0 (s 0 * 10 + i), i)) == [1234, 1, 2, 3, 4]
#guard (atEntry (fun _ => (0 : Int)) [.run fun s => (s, 1), .fixed 2, .run fun s => (s, 3)]).done == [0, 2]

end CmVerify.Spec.GlobalInit
