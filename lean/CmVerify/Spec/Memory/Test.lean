import CmVerify.Spec.Memory

/-!
# 領域の解放の意味論の確認

`CmVerify/Spec/Memory.lean` の定義を、測った値の例と、小さい範囲の全ての組で確かめる。
-/

namespace CmVerify.Spec.Memory

-- 呼ぶ前、間、後の使用量が同じなら、増え続けない
#guard verdict 1000 1000 1000 1000 == "ok"
-- 呼ぶたびに決まって144バイト残るだけなら、増え続けない
#guard verdict 1000 1144 1288 1000 == "ok"
-- 100回と1100回の反復で、1回ごとに192バイト残れば、増え続ける
#guard verdict 1000 20200 231400 1000 == "grow"
-- 1回ごとに、いちばん小さい領域が1つ残るだけでも、増え続ける
#guard verdict 0 1600 19200 1000 == "grow"
-- 使用量が減ったときは、増え続けない
#guard verdict 5000 4000 1000 1000 == "ok"
-- 上限の境目
#guard verdict 0 0 7999 1000 == "ok"
#guard verdict 0 0 8000 1000 == "grow"
#guard growth 10 25 70 == 30

-- 残る領域の数
#guard left [] == some 0
#guard left [.temp, .interp, .arm, .update, .overwritten, .overwrittenMixed, .named, .owned] == some 0
#guard left [.temp, .stored, .named, .stored] == some 2
#guard [Fate.namedSlice, .contained, .condition, .passed].all fun f => left [.temp, f] == none

-- 判定の結果
#guard expected [] 100 1100 == some "ok"
#guard expected [.temp, .temp, .named] 100 1100 == some "ok"
#guard expected [.stored] 100 1100 == some "grow"
#guard expected [.stored, .temp] 4 12 == some "grow"
#guard expected [.namedSlice] 100 1100 == none

-- 小さい範囲の全ての組で、判定は、反復ごとに残る量だけで決まる
#guard (List.range 4).all fun start => (List.range 5).all fun fixed => (List.range 40).all fun per =>
  [(1, 2), (3, 7), (100, 1100)].all fun (small, large) =>
    verdictOf (start * 100) (fixed * 64) per small large == (if per < slack then "ok" else "grow")

-- 上限は、領域の大きさの下限より小さい
#guard slack < minRegion

end CmVerify.Spec.Memory
