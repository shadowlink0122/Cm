import CmVerify.Gen.Generic

/-!
# 型引数の表の値を、実行時の引数と戻り値に通す

最適化で消えない値が要る検査で使う。
-/

namespace CmVerify.Gen.Generic

/-- 渡した値をそのまま返す関数（自分を呼ぶので、値は、実行時に引数と戻り値を通る） -/
def keepDecl (k : Kind) : String := fn s!"{k.ty} keep_{k.tag}({k.ty} v, int n)" ["if (n == 0) { return v; }", s!"return keep_{k.tag}(v, n - 1);"]

/-- 番号の値を、関数を通して渡す式 -/
def kept (k : Kind) (n : Nat) : String := s!"keep_{k.tag}({k.lit n}, 2)"

/-- 番号の値の式（`late` は、関数を通す） -/
def valueText (k : Kind) (n : Nat) (late : Bool) : String := if late then kept k n else k.lit n

end CmVerify.Gen.Generic
