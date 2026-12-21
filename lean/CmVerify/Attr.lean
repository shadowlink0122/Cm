import Lean

/-!
# 証明で展開する定義の印

生成した定理は `simp only [cm_spec, llvm_sem]` で両方の意味論を展開してから `bv_decide` に渡す。
-/

/-- Cmの意味論の定義 -/
register_simp_attr cm_spec

/-- LLVM IRの命令の意味論の定義 -/
register_simp_attr llvm_sem
