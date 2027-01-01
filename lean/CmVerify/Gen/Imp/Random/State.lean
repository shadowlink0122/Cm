import CmVerify.Gen.Basic
import CmVerify.Gen.Imp

/-!
# 疑似乱数と、プログラムを作る途中の状態
-/

namespace CmVerify.Gen.Imp

open CmVerify.Spec
open CmVerify.Spec.Imp

/-! ## 疑似乱数 -/

structure Rng where
  seed : Nat
  /-- 次に使う名前の番号 -/
  next : Nat := 0
  /-- 全体のアドレスを取った変数 -/
  held : List String := []
  /-- 一部か全体のアドレスを取った変数 -/
  aliased : List String := []
  /-- 今の関数の中で、代入を済ませた、文字列のグローバル変数 -/
  spent : List String := []
  deriving Inhabited

abbrev R := StateM Rng

/-- `0` から `n - 1` までの数 -/
def pick (n : Nat) : R Nat := modifyGet fun g =>
  let s := lcgNext g.seed
  ((s / 2 ^ 24) % max n 1, { g with seed := s })

/-- `den` 回に `num` 回の割合で真になる -/
def chance (num den : Nat) : R Bool := do pure ((← pick den) < num)

/-- まだ使っていない名前 -/
def fresh (stem : String) : R String := modifyGet fun g => (s!"{stem}{g.next}", { g with next := g.next + 1 })

def oneOf [Inhabited α] (xs : List α) : R α := do pure (xs.getD (← pick xs.length) default)

/-- 重みに従って1つを選ぶ -/
def weighted [Inhabited α] (xs : List (Nat × α)) : R α := oneOf (xs.flatMap fun (w, x) => List.replicate w x)

/-- 条件を満たすときだけ、重みを付ける -/
def whenever (ok : Bool) (w : Nat) : Nat := if ok then w else 0

/-- もとの変数の名前 -/
def rootOf : Place → String
  | .var x => x
  | .idx p _ | .fld p _ | .deref p => rootOf p

/-- アドレスを取ったことを記録する -/
def hold (p : Place) : R Unit := modify fun g =>
  let g := { g with aliased := rootOf p :: g.aliased }
  match p with | .var x => { g with held := x :: g.held } | _ => g

/-- 関数ごとに同じ名前を使う仮引数を、記録から除く -/
def release : R Unit := modify fun g =>
  let other (xs : List String) : List String := xs.filter fun x => !["x", "y", "k", "rest", "self"].contains x
  { g with held := other g.held, aliased := other g.aliased, spent := [] }

/-! ## 見えている変数と関数 -/

structure Var where
  place : Place
  /-- もとの変数の名前 -/
  root : String
  ty : Ty
  /-- 代入してよい -/
  free : Bool := true
  /-- `0` 以上で、この数より小さいと決まっている（`0` なら、決まっていない） -/
  below : Nat := 0
  /-- 今の関数の変数である -/
  near : Bool := true
  /-- アドレスを取ってよい（条件に使った変数のアドレスは、そのループの中では取らない） -/
  lend : Bool := true
  deriving Inhabited

/-- 式の中で呼べる、本体が1つの式の関数、メソッド、ラムダ -/
structure Pure where
  name : String
  self : Option String := none
  closure : Bool := false
  /-- インターフェースのメソッドなら、その名前 -/
  iface : Option String := none
  /-- インターフェースのメソッドの、構造体ごとの本体 -/
  table : List (String × Expr) := []
  params : List (String × Ty)
  ret : Ty
  body : Expr
  deriving Inhabited

abbrev Enums := List (String × List (String × Option Ty))

/-- 文を作る場所 -/
structure Ctx where
  /-- プログラムの宣言の名前に付ける文字 -/
  tag : String
  ss : Structs
  es : Enums := []
  /-- `#[derive(Eq)]` を付けた構造体 -/
  eqs : List String := []
  /-- インターフェースと、それを実装する構造体 -/
  is : List (String × List String) := []
  vars : List Var := []
  fns : List Fn := []
  pures : List Pure := []
  /-- ジェネリック関数を使う -/
  generics : Bool := false
  /-- 残りの入れ子の深さ -/
  depth : Nat := 2
  inLoop : Bool := false
  /-- 関数の戻り値の型（関数の外では `none`） -/
  ret : Option (Option Ty) := none
  deriving Inhabited

def local_ (x : String) (t : Ty) (free : Bool := true) (below : Nat := 0) : Var := { place := .var x, root := x, ty := t, free, below }

def intLit (v : Int) : Expr := .lit .int v

/-! ## 型の性質 -/

def isNum : Ty → Bool
  | .num _ => true
  | _ => false

/-- そのまま出力できる型 -/
def isPlain : Ty → Bool
  | .num _ | .bool | .str => true
  | _ => false

def isScalar : Ty → Bool
  | .real _ => true
  | t => isPlain t

/-- 添字とフィールドだけで、中の数、`bool`、文字列を取り出せる型 -/
def leafy : Ty → Bool
  | .arr _ _ | .obj _ => true
  | t => isScalar t

def isTagged : Ty → Bool
  | .tagged _ => true
  | _ => false

def isOption (e : String) : Bool := e.startsWith "Option<"

/-- `==` で比べられる型 -/
def comparable (c : Ctx) : Ty → Bool
  | .tagged _ => true
  | .obj s => c.eqs.contains s
  | _ => false

/-- 長い配列（初期化子を書かずに宣言し、値は1つの数にまとめて出力する） -/
def isLong : Ty → Bool
  | .arr n _ => n > 8
  | _ => false

def readable (c : Ctx) : List Var := c.vars.filter fun v => leafy v.ty

/-- 代入できる変数 -/
def writable (c : Ctx) : R (List Var) := do
  let g ← get
  return c.vars.filter fun v => v.free && !g.held.contains v.root && !g.spent.contains v.root && (leafy v.ty || isTagged v.ty)

/--
文字列のグローバル変数への代入を記録し、同じ関数の中では、もう代入しない。
今のコンパイラは、1つの関数の中で2回代入すると、ほかの関数が取り出した文字列でも解放する。
-/
def spend (c : Ctx) (p : Place) : R Unit := do
  if let .var x := p then
    if c.vars.any fun v => v.root == x && !v.near && v.ty == .str then modify fun g => { g with spent := x :: g.spent }

/-- アドレスを渡せる変数 -/
def lendable (c : Ctx) : R (List Var) := return (← writable c).filter fun v => v.lend && v.root != "self"

def sliceVars (c : Ctx) : List Var := c.vars.filter fun v => match v.ty with | .slice _ => true | _ => false
def taggedVars (c : Ctx) : List Var := c.vars.filter fun v => isTagged v.ty

/-- 型引数の付いた構造体を除いた、構造体の名前 -/
def plainStructs (c : Ctx) : List String := (c.ss.filter own).map (·.1)

/-- 型引数の付いた構造体（配列の要素とポインタの指す先には使わない。今のコンパイラは、その先のフィールドの場所を誤る） -/
def isCell : Ty → Bool
  | .obj s => baseName s != s
  | _ => false

/-- ジェネリック構造体のフィールドの、さらに先の場所かどうか（今のコンパイラは、そこへの `++` を捨て、そこのアドレスには、写しのアドレスを返す） -/
def behindCell (vs : List Var) (p : Place) : Bool :=
  (match p with | .var _ | .fld (.var _) _ => false | _ => true) && vs.any fun v => v.root == rootOf p && isCell v.ty

/-- 初期化子の無い宣言で、値が決まる型 -/
def blankable (ss : Structs) : Nat → Ty → Bool
  | 0, _ => false
  | n + 1, .arr _ e => blankable ss n e
  | n + 1, .obj s => ((ss.lookup s).getD []).all fun f => blankable ss n f.2
  | _, t => isScalar t

/-- 名前の末尾の1文字 -/
def letter (xs : List String) (k : Nat) : String := xs.getD k "e"

end CmVerify.Gen.Imp
