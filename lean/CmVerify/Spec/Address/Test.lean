import CmVerify.Spec.Address

/-!
# アドレスの取得の意味論の確認

文書の例の値と、小さな記憶域の全ての場所について調べた性質を置く。
-/

namespace CmVerify.Spec.Address

-- 「デリファレンス」の例: `x = 10; p = &x; value = *p; *p = 20;` の後の `x` は `20`
#guard run [.value 10, .value 0] [.point 1 0 0, .load 1 1, .store 1 1 20, .read 0] == some ([.value 20, .ref 0], [.value 10, .value 20])

-- 「アドレス演算子」の例: 場所は、呼び出し側の `n`、仮引数 `x`、`bump` の仮引数 `p` の順である（`next(5)` は `6` を返し、`n` は `5` のまま）
#guard run [.value 5, .value 5, .value 0] [.point 2 0 1, .store 2 1 (5 + 1), .read 1, .read 0] ==
  some ([.value 5, .value 6, .ref 1], [.value 6, .value 5])

-- 「ポインタへのポインタ」の例: `pp[1]` は `b` を指すポインタで、参照すると `20`
#guard run [.value 10, .value 20, .value 0, .value 0] [.point 2 0 1, .point 3 0 2, .load 3 2, .store 3 2 30, .read 1, .point 3 1 0, .load 2 1] ==
  some ([.value 10, .value 30, .ref 0, .ref 2], [.value 20, .value 30, .value 10])

-- 直接書いた値は、先に取ったポインタ越しに読める
#guard (run [.value 1, .value 0] [.point 1 0 0, .write 0 7, .load 1 1]).map (·.2) == some [.value 7]

/-- 5つの場所のうち、`3` と `4` をポインタに使う -/
private def sample : Memory Nat := [.value 1, .value 2, .value 3, .value 0, .value 0]

-- 2つのポインタは、同じ場所を指すときだけ等しい
#guard (List.range 3).all fun x => (List.range 3).all fun y =>
  (run sample [.point 3 0 x, .point 4 0 y, .same 3 4]).map (·.2) == some [.equal (x == y)]
-- ポインタ越しの書き込みは、指す場所だけを変える
#guard (List.range 3).all fun x => (List.range 3).all fun y =>
  (run sample [.point 3 0 x, .store 3 1 9, .read y]).map (·.2) == some [.value (if x == y then 9 else y + 1)]

-- 値を定めない場合
#guard run sample [.load 0 1] == none
#guard run sample [.point 3 0 5] == none
#guard run sample [.store 3 1 9] == none
#guard run sample [.same 0 1] == none

-- 借用の規則: アドレスを取った変数へは直接書けず、別の変数と、フィールドや要素へは書ける
#guard permitted (fun _ => true) [.write 0 5, .point 3 0 0, .store 3 1 6, .write 1 7]
#guard !permitted (fun _ => true) [.point 3 0 0, .write 0 7]
#guard permitted (fun _ => false) [.point 3 0 0, .write 0 7]

end CmVerify.Spec.Address
