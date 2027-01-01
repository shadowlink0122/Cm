/-!
# LLVM IRの構文木（`cm` が出す部分）

`cm` が整数の演算と変換、ポインタの加算のために出す命令だけを表す。
ここに無い命令は `Inst.unknown` として読み、変換の段階で「対応していない」と報告する。
-/

namespace CmVerify.Llvm

/-- 型 -/
inductive Ty where
  /-- `iN` -/
  | int (w : Nat)
  | ptr
  | void
  /-- それ以外の型（構造体、浮動小数など）。書かれたままの文字列を持つ -/
  | other (s : String)
  deriving Repr, BEq, Inhabited

/-- 命令の被演算子 -/
inductive Operand where
  /-- `%name` -/
  | local (name : String)
  /-- `@name` -/
  | global (name : String)
  /-- 整数の定数（`true` と `false` も含む） -/
  | const (v : Int)
  | null
  | poison
  | undef
  /-- 読めなかった被演算子。書かれたままの文字列を持つ -/
  | other (s : String)
  deriving Repr, BEq, Inhabited

/-- 命令 -/
inductive Inst where
  /-- 二項演算（`add`、`sdiv`、`shl` など）。`flags` は `nsw`、`nuw`、`exact` -/
  | bin (dst : String) (op : String) (flags : List String) (ty : Ty) (a b : Operand)
  /-- `icmp` -/
  | icmp (dst : String) (pred : String) (ty : Ty) (a b : Operand)
  /-- `select` -/
  | select (dst : String) (cond : Operand) (ty : Ty) (a b : Operand)
  /-- 変換（`trunc`、`zext`、`sext` など） -/
  | cast (dst : String) (op : String) (src : Ty) (a : Operand) (dstTy : Ty)
  /-- 添字が1つの `getelementptr`。`flags` は `inbounds`、`elem` は1つ分の大きさを決める型 -/
  | gep (dst : String) (flags : List String) (elem : Ty) (base : Operand) (idxTy : Ty) (idx : Operand)
  /-- `alloca` -/
  | alloca (dst : String) (ty : Ty)
  /-- `load` -/
  | load (dst : String) (ty : Ty) (ptr : Operand)
  /-- `store` -/
  | store (ty : Ty) (v : Operand) (ptr : Operand)
  /-- `call`。戻り値を使わない場合は `dst` が空 -/
  | call (dst : String) (ret : Ty) (callee : String) (args : List (Ty × Operand))
  /-- `phi`。組は（値、前のブロックの名前） -/
  | phi (dst : String) (ty : Ty) (incoming : List (Operand × String))
  /-- 対応していない命令。書かれたままの行を持つ -/
  | unknown (text : String)
  deriving Repr, Inhabited

/-- ブロックの終端の命令 -/
inductive Term where
  | ret (ty : Ty) (v : Option Operand)
  | br (target : String)
  | condBr (c : Operand) (t f : String)
  | switch (ty : Ty) (v : Operand) (dflt : String) (cases : List (Int × String))
  | unreachable
  /-- 対応していない終端。書かれたままの行を持つ -/
  | unknown (text : String)
  deriving Repr, Inhabited

/-- 基本ブロック -/
structure Block where
  label : String
  insts : List Inst
  term : Term
  deriving Repr, Inhabited

/-- 関数の定義 -/
structure Func where
  name : String
  ret : Ty
  params : List (Ty × String)
  blocks : List Block
  deriving Repr, Inhabited

/-- モジュール（関数の定義と、文字列の定数だけを持つ） -/
structure Module where
  funcs : List Func
  /-- `@name = ... c"..."` の文字列の定数（末尾のNULは除く） -/
  strings : List (String × String)
  deriving Repr, Inhabited

def Module.findFunc? (m : Module) (name : String) : Option Func :=
  m.funcs.find? (·.name == name)

def Module.findString? (m : Module) (name : String) : Option String :=
  (m.strings.find? (·.1 == name)).map (·.2)

def Func.findBlock? (f : Func) (label : String) : Option Block :=
  f.blocks.find? (·.label == label)

end CmVerify.Llvm
