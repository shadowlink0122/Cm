import CmVerify.Spec.Float.Cast
import CmVerify.Spec.Int

/-!
# 小さい命令型の言語の意味論

数値、`bool`、文字列、固定長配列、構造体、値を持つenum、スライス、ポインタ、インターフェースを持つ小さい言語の構文と、プログラムを実行したときの値を求める評価器を置く。
いろいろな構文を組み合わせたプログラムの検査（`CM-PROG-01`）は、この言語でプログラムを作り、期待値を評価器で求める。

根拠にした文書は次のとおりである。

- 整数の演算、比較、変換は `CmVerify/Spec/Int.lean` を使う
  - `+`、`-`、`*` があふれたときは、2の補数で折り返した値にする（`docs/architecture/codegen/operators/arithmetic.md`）
- 小数の演算、比較、変換は `CmVerify/Spec/Float.lean` と `CmVerify/Spec/Float/Cast.lean` を使う（規定しない値になるプログラムは、検査に使わない）
- `&&`、`||`、`?:` は、値を決めるのに要る側だけを評価する（`docs/architecture/codegen/operators/comparison-logical.md`、`docs/tutorials/ja/basics/control-flow.md`）
- 構造体と固定長配列の代入、引数渡し、戻り値は、値の複製である（`docs/tutorials/ja/types/structs.md`、`docs/tutorials/ja/basics/arrays.md`）
- `switch` は、一致した `case` だけを実行し、どれにも一致しなければ `else` を実行する（`docs/tutorials/ja/basics/control-flow.md`）
- `for-in` は、対象の場所を開始時に1回だけ決め、長さを反復ごとに読み直し、変数は要素の複製である（`docs/tutorials/ja/basics/control-flow.md`、`docs/architecture/codegen/control-flow/for-in.md`）
- `match` は、値を持つenumの一致したバリアントのアームだけを実行し、持っている値を変数に複製する（`docs/tutorials/ja/advanced/match.md`、`docs/architecture/lowering/enums-and-match.md`）
- 値を持つenumの `==` は、バリアントと値の両方を比べる（`docs/tutorials/ja/types/enums.md`）
- `#[derive(Eq)]` の構造体の `==` は、全てのフィールドを比べる（`docs/tutorials/ja/advanced/with-keyword.md`）
- `式?` は、`Some` なら中の値になり、`None` ならその関数から `None` を返す。返す前に、`defer` を実行する（`docs/tutorials/ja/types/enums.md`）
- 文字列の比較は、コードポイントの順であり、`len()` は、コードポイントの数である（`docs/tutorials/ja/basics/operators.md`、`docs/tutorials/ja/stdlib/strings/length.md`）
- `defer` は、宣言したブロックを抜けるときに、登録の逆順で実行する（`docs/design/CANONICAL_SPEC.md` の10.5節）。`return` の式は、`defer` より前に評価する（`docs/architecture/codegen/control-flow/return-defer-must.md`）
- ラムダの本体は、外側の変数を、呼び出した時点の値で読む（`docs/tutorials/ja/advanced/lambda.md`）
- 初期化子の無い宣言は、ゼロ値で始まる（`docs/design/CANONICAL_SPEC.md` の10.6節）
- `static` 変数は、初めて通ったときだけ初期化し、値を次の呼び出しまで保つ（`docs/tutorials/ja/basics/variables.md`）
- 構造体の値をインターフェースの値にすると、値を複製してから包む（`docs/design/CANONICAL_SPEC.md` の10.18節）。メソッドは、元の構造体の実装を呼ぶ

次の場合は、評価できないもの（`none`）とし、検査に使わない。

- 整数のゼロ除算、配列とスライスの範囲の外の添字、`null` の参照
- NaNか、符号の違うゼロを持つenumの `==`（`docs/design/CANONICAL_SPEC.md` は、結果を規定していない）
- 決めた回数（`fuel`）までに終わらないプログラムと、長くなりすぎる文字列

式は副作用を持たないので、部分式の評価の順序は結果に関係しない。
式の中で呼べるのは、本体が1つの式だけの関数、メソッド、ラムダである（呼び出しの節に、本体の式を持たせる）。
-/

namespace CmVerify.Spec.Imp

/-! ## 構文 -/

/-- 型（構造体は、名前で宣言の表を引く） -/
inductive Ty where
  | num (t : IntTy)
  | real (t : Float.FloatTy)
  | bool
  | str
  | arr (n : Nat) (e : Ty)
  | obj (name : String)
  /-- 値を持つenum -/
  | tagged (name : String)
  | slice (e : Ty)
  | ptr (e : Ty)
  /-- 型パラメータ -/
  | param (name : String)
  | iface (name : String)
  deriving Repr, DecidableEq, BEq, Inhabited

mutual
  /-- 副作用の無い式 -/
  inductive Expr where
    | lit (t : IntTy) (v : Int)
    | tf (b : Bool)
    | get (p : Place)
    | bin (o : BinOp) (t : IntTy) (a b : Expr)
    | cmp (o : CmpOp) (t : IntTy) (a b : Expr)
    | un (o : UnOp) (t : IntTy) (a : Expr)
    | and (a b : Expr)
    | or (a b : Expr)
    | not (a : Expr)
    | cast (src dst : IntTy) (a : Expr)
    | ofBool (dst : IntTy) (a : Expr)
    /-- 小数のリテラル（値は `num / 4`） -/
    | flit (t : Float.FloatTy) (num : Int)
    /-- 小数の四則 -/
    | fbin (o : BinOp) (t : Float.FloatTy) (a b : Expr)
    | fcmp (o : CmpOp) (t : Float.FloatTy) (a b : Expr)
    | itof (src : IntTy) (dst : Float.FloatTy) (a : Expr)
    | ftoi (src : Float.FloatTy) (dst : IntTy) (a : Expr)
    | ftof (src dst : Float.FloatTy) (a : Expr)
    | cond (c a b : Expr)
    | str (s : String)
    /-- 文字列の連結 -/
    | cat (a b : Expr)
    /-- 文字列の比較 -/
    | scmp (o : CmpOp) (a b : Expr)
    /-- 場所の値を、前後に文字を付けて埋め込んだ文字列 -/
    | embed (before : String) (p : Place) (after : String)
    /-- スライスと文字列の長さ -/
    | len (p : Place)
    /-- `&場所` -/
    | addr (p : Place)
    /-- 固定長配列と構造体のリテラル -/
    | agg (t : Ty) (xs : List Expr)
    /-- 値を持つenumの値（`xs` は、高々1つ） -/
    | mk (enum variant : String) (xs : List Expr)
    /-- 値を持つenumと構造体の `==` -/
    | same (a b : Expr)
    /-- `Option` の `is_some()` と `unwrap_or(…)` -/
    | isSome (p : Place)
    | orElse (p : Place) (other : Expr)
    /-- 式の形の `match`（`arms` はバリアントと変数の名前、`bodies` は同じ並びの値） -/
    | pick (p : Place) (enum : String) (arms : List (String × String)) (bodies : List Expr)
    /-- 本体が1つの式の関数の呼び出し（`ps` は仮引数の名前） -/
    | call (f : String) (ps : List String) (body : Expr) (args : List Expr)
    /-- 本体が1つの式のメソッドの呼び出し -/
    | meth (on : Place) (f : String) (ps : List String) (body : Expr) (args : List Expr)
    /-- ラムダの呼び出し -/
    | clos (f : String) (ps : List String) (body : Expr) (args : List Expr)
    /-- 構造体の値を、インターフェースの値にする -/
    | wrap (iface struct : String) (e : Expr)
    /-- インターフェースの値からの、本体が1つの式のメソッドの呼び出し（`table` は構造体の名前、`bodies` は同じ並びの本体） -/
    | dyn (on : Place) (f : String) (ps table : List String) (bodies args : List Expr)
  /-- 値を置く場所 -/
  inductive Place where
    | var (x : String)
    | idx (p : Place) (i : Expr)
    | fld (p : Place) (f : String)
    /-- `*p` -/
    | deref (p : Place)
end

deriving instance Inhabited for Expr
deriving instance Inhabited for Place

/-- 関数の戻り値の受け取り方 -/
inductive Dst where
  | drop
  | set (p : Place)
  /-- 変数の宣言の初期化子にする -/
  | decl (x : String) (t : Ty)
  deriving Inhabited

/-- 文 -/
inductive Stmt where
  /-- 宣言（`init` が無ければ、ゼロ値で始まる） -/
  | decl (x : String) (t : Ty) (init : Option Expr)
  | set (p : Place) (e : Expr)
  /-- 複合代入 -/
  | upd (p : Place) (o : BinOp) (t : IntTy) (e : Expr)
  /-- 小数の複合代入 -/
  | updf (p : Place) (o : BinOp) (t : Float.FloatTy) (e : Expr)
  /-- `p++` と `p--` -/
  | step (p : Place) (t : IntTy) (up : Bool)
  /-- 文字列の `+=` -/
  | append (p : Place) (e : Expr)
  /-- `static` 変数の宣言（名前は、プログラムの中で重ならない） -/
  | static (x : String) (t : Ty) (e : Expr)
  | ite (c : Expr) (a b : List Stmt)
  /-- `for (t x = 始め; x cmp 境界 && also; x += 増分)` -/
  | loop (x : String) (t : IntTy) (start : Expr) (o : CmpOp) (bound : Expr) (also : Option Expr) (by_ : Int) (body : List Stmt)
  | forIn (x : String) (t : Ty) (p : Place) (body : List Stmt)
  /-- `while (c) { … }` -/
  | wh (c : Expr) (body : List Stmt)
  | switch (t : IntTy) (e : Expr) (cases : List (List Int × List Stmt)) (other : List Stmt)
  /-- 文の形の `match`（アームは、バリアント、値を受ける変数、本体） -/
  | arms (e : Expr) (enum : String) (cases : List (String × Option String × List Stmt)) (other : Option (List Stmt))
  | defer (s : Stmt)
  /-- 本体が1つの式のラムダの宣言（呼び出しの節が本体を持つので、実行することは無い） -/
  | lambda (f : String) (ps : List (String × Ty)) (body : Expr)
  | block (b : List Stmt)
  | brk
  | cont
  | ret (e : Option Expr)
  | call (dst : Dst) (f : String) (args : List Expr)
  /-- `T x = f(…)?;` -/
  | try_ (x : String) (t : Ty) (f : String) (args : List Expr)
  /-- メソッドの呼び出し（`self` は、`on` の場所そのもので、`owner` は、その構造体の名前である） -/
  | invoke (dst : Dst) (on : Place) (owner f : String) (args : List Expr)
  | push (p : Place) (e : Expr)
  | pop (p : Place)
  /-- 値を1行に出力する -/
  | print (es : List Expr)
  deriving Inhabited

/-- 関数（`self` があれば、その型のメソッドである） -/
structure Fn where
  name : String
  /-- 型パラメータ -/
  tparams : List String := []
  self : Option String := none
  /-- メソッドが実装するインターフェース -/
  iface : Option String := none
  params : List (String × Ty)
  ret : Option Ty := none
  body : List Stmt
  /-- ソースは、`Prog.raws` に書いてある -/
  hidden : Bool := false
  deriving Inhabited

structure Prog where
  /-- そのまま書き出す宣言（ジェネリック構造体） -/
  raws : List String := []
  /-- `#[derive(Eq)]` を付ける構造体 -/
  eqs : List String := []
  structs : List (String × List (String × Ty)) := []
  enums : List (String × List (String × Option Ty)) := []
  /-- インターフェースのメソッドの名前、仮引数、戻り値の型 -/
  ifaces : List (String × List (String × List (String × Ty) × Ty)) := []
  /-- グローバル変数（初期化子はリテラルだけである） -/
  globals : List (String × Ty × Expr) := []
  fns : List Fn := []
  main : List Stmt
  deriving Inhabited

/-! ## 値 -/

inductive Val where
  | num (v : Int)
  /-- 小数のビット列 -/
  | real (t : Float.FloatTy) (bits : Nat)
  | bool (b : Bool)
  | str (s : String)
  /-- 固定長配列、スライス、構造体 -/
  | agg (xs : List Val)
  /-- 値を持つenumの値（`xs` は、高々1つ）か、インターフェースの値（構造体の名前と、その値） -/
  | tag (variant : String) (xs : List Val)
  /-- 変数の番号と、その中の位置 -/
  | ptr (root : Nat) (path : List Nat)
  | null
  deriving Inhabited, Repr

/-- 中の位置の値 -/
def Val.at : Val → List Nat → Option Val
  | v, [] => some v
  | .agg xs, i :: path => match xs[i]? with | some x => x.at path | none => none
  | _, _ :: _ => none

/-- 中の位置の値を置き換える -/
def Val.put (new : Val) : Val → List Nat → Option Val
  | _, [] => some new
  | .agg xs, i :: path => match xs[i]? with | some x => (Val.put new x path).map fun y => .agg (xs.set i y) | none => none
  | _, _ :: _ => none

/-- 型のゼロ値（`fuel` は、入れ子の深さの上限） -/
def zero (ss : List (String × List (String × Ty))) : Nat → Ty → Val
  | 0, _ => .null
  | _, .num _ => .num 0
  | _, .real t => .real t 0
  | _, .bool => .bool false
  | _, .str => .str ""
  | fuel + 1, .arr n e => .agg (List.replicate n (zero ss fuel e))
  | fuel + 1, .obj s => .agg (((ss.lookup s).getD []).map fun f => zero ss fuel f.2)
  | _, .slice _ => .agg []
  | _, .ptr _ | _, .tagged _ | _, .param _ | _, .iface _ => .null

/-! ## 評価 -/

/-- 変数の中の位置（変数の番号と、その中の位置） -/
abbrev Loc := Nat × List Nat

/-- 実行の状態 -/
structure St where
  store : Array Val := #[]
  /-- 見えている変数（内側の変数から並べる。`self` は、レシーバの場所を指す） -/
  env : List (String × Loc) := []
  /-- グローバル変数 -/
  genv : List (String × Loc) := []
  /-- 初期化した `static` 変数 -/
  statics : List (String × Loc) := []
  /-- 出力した行（新しいものから並べる） -/
  out : List String := []
  /-- 今のブロックで登録した `defer`（新しいものから並べる） -/
  pending : List Stmt := []
  /-- 残りの文の数 -/
  left : Nat := 0
  deriving Inhabited

/-- 型の幅のビット列を、数として読む -/
def ofBits (t : IntTy) (b : BitVec t.width) : Int := if t.signed then b.toInt else b.toNat

def arith (o : BinOp) (t : IntTy) (a b : Int) : Option Int :=
  let r := Int.binop o t.signed (BitVec.ofInt t.width a) (BitVec.ofInt t.width b)
  if r.panic then none else some (ofBits t r.val)

def compare (o : CmpOp) (t : IntTy) (a b : Int) : Bool := Int.cmp o t.signed (BitVec.ofInt t.width a) (BitVec.ofInt t.width b)

/-- 規定された値だけを取り出す -/
def known (r : Res α) : Option α := if r.panic || r.unspec then none else some r.val

def realArith (o : BinOp) (f : Float.Format) (a b : Nat) : Option Nat := match o with
  | .add => some (Float.add f a b)
  | .sub => some (Float.sub f a b)
  | .mul => some (Float.mul f a b)
  | .div => some (Float.div f a b)
  | _ => none

def realCompare (o : CmpOp) (f : Float.Format) (a b : Nat) : Bool := match o with
  | .eq => Float.eq f a b
  | .ne => Float.ne f a b
  | .lt => Float.lt f a b
  | .le => Float.le f a b
  | .gt => Float.gt f a b
  | .ge => Float.ge f a b

def convert (src dst : IntTy) (a : Int) : Int := ofBits dst (Int.cast src.signed dst.width (BitVec.ofInt src.width a))

/-- 構造体の宣言の表 -/
abbrev Structs := List (String × List (String × Ty))

/-- フィールドの番号（フィールドの名前は、全ての構造体で重ならない） -/
def fieldIndex (ss : Structs) (f : String) : Option Nat := ss.findSome? fun s => s.2.findIdx? (·.1 == f)

def St.read (s : St) (l : Loc) : Option Val := match s.store[l.1]? with | some v => v.at l.2 | none => none

/-- 仮引数だけを `env` に加えた状態 -/
def St.params (s : St) (env : List (String × Loc)) (ps : List String) (vs : List Val) : St :=
  { s with store := s.store ++ vs.toArray, env := (ps.zipIdx.map fun (x, i) => (x, (s.store.size + i, []))) ++ env }

/-- 文字列の比較（`-1`、`0`、`1`） -/
def order (a b : List Char) : Int := match a, b with
  | [], [] => 0
  | [], _ => -1
  | _, [] => 1
  | x :: xs, y :: ys => if x.toNat < y.toNat then -1 else if x.toNat > y.toNat then 1 else order xs ys

/-- 文字列の長さの上限 -/
def longest : Nat := 400

/-- 出力する文字列 -/
def text : Val → Option String
  | .num v => some (toString v)
  | .bool b => some (if b then "true" else "false")
  | .str s => some s
  | _ => none

mutual
  /-- 値が等しいか（NaNと、符号の違うゼロの比較は、結果が規定されていないので `none`） -/
  def Val.eq : Val → Val → Option Bool
    | .num a, .num b => some (a == b)
    | .real t a, .real _ b => if Float.isNaN t.fmt a || Float.isNaN t.fmt b || (a != b && Float.eq t.fmt a b) then none else some (a == b)
    | .bool a, .bool b => some (a == b)
    | .str a, .str b => some (a == b)
    | .agg xs, .agg ys => Val.eqs xs ys
    | .tag a xs, .tag b ys => if a == b then Val.eqs xs ys else some false
    | _, _ => some false
  def Val.eqs : List Val → List Val → Option Bool
    | [], [] => some true
    | x :: xs, y :: ys => do return (← Val.eq x y) && (← Val.eqs xs ys)
    | _, _ => some false
end

mutual
  def evalE (ss : Structs) (s : St) : Expr → Option Val
    | .lit _ v => some (.num v)
    | .tf b => some (.bool b)
    | .get p => do s.read (← evalP ss s p)
    | .bin o t a b => do
      match ← evalE ss s a, ← evalE ss s b with
      | .num x, .num y => (arith o t x y).map .num
      | _, _ => none
    | .cmp o t a b => do
      match ← evalE ss s a, ← evalE ss s b with
      | .num x, .num y => some (.bool (compare o t x y))
      | _, _ => none
    | .un o t a => do
      match ← evalE ss s a with
      | .num x => some (.num (ofBits t (Int.unop o (BitVec.ofInt t.width x))))
      | _ => none
    | .and a b => do
      match ← evalE ss s a with
      | .bool false => some (.bool false)
      | .bool true => evalE ss s b
      | _ => none
    | .or a b => do
      match ← evalE ss s a with
      | .bool true => some (.bool true)
      | .bool false => evalE ss s b
      | _ => none
    | .not a => do
      match ← evalE ss s a with
      | .bool b => some (.bool !b)
      | _ => none
    | .cast src dst a => do
      match ← evalE ss s a with
      | .num x => some (.num (convert src dst x))
      | _ => none
    | .ofBool dst a => do
      match ← evalE ss s a with
      | .bool b => some (.num (ofBits dst (Int.ofBool dst.width b)))
      | _ => none
    | .flit t n => some (.real t (Float.ofRat t.fmt n 4 false))
    | .fbin o t a b => do
      match ← evalE ss s a, ← evalE ss s b with
      | .real _ x, .real _ y => (realArith o t.fmt x y).map (.real t)
      | _, _ => none
    | .fcmp o t a b => do
      match ← evalE ss s a, ← evalE ss s b with
      | .real _ x, .real _ y => some (.bool (realCompare o t.fmt x y))
      | _, _ => none
    | .itof src dst a => do
      match ← evalE ss s a with
      | .num x => (known (Float.castFromInt src dst x)).map (.real dst)
      | _ => none
    | .ftoi src dst a => do
      match ← evalE ss s a with
      | .real _ x => (known (Float.castToInt src dst x)).map .num
      | _ => none
    | .ftof src dst a => do
      match ← evalE ss s a with
      | .real _ x => (known (Float.castFloat src dst x)).map (.real dst)
      | _ => none
    | .cond c a b => do
      match ← evalE ss s c with
      | .bool true => evalE ss s a
      | .bool false => evalE ss s b
      | _ => none
    | .str x => some (.str x)
    | .cat a b => do
      match ← evalE ss s a, ← evalE ss s b with
      | .str x, .str y => if x.length + y.length > longest then none else some (.str (x ++ y))
      | _, _ => none
    | .scmp o a b => do
      match ← evalE ss s a, ← evalE ss s b with
      | .str x, .str y => some (.bool (compare o .int (order x.toList y.toList) 0))
      | _, _ => none
    | .embed before p after => do some (.str (before ++ (← text (← s.read (← evalP ss s p))) ++ after))
    | .len p => do
      match ← s.read (← evalP ss s p) with
      | .agg xs => some (.num xs.length)
      | .str x => some (.num x.length)
      | _ => none
    | .addr p => do
      let (root, path) ← evalP ss s p
      -- 無い場所のアドレスは作らない
      let _ ← s.read (root, path)
      some (.ptr root path)
    | .agg _ xs => do some (.agg (← evalEs ss s xs))
    | .mk _ v xs => do some (.tag v (← evalEs ss s xs))
    | .same a b => do some (.bool (← Val.eq (← evalE ss s a) (← evalE ss s b)))
    | .isSome p => do
      match ← s.read (← evalP ss s p) with
      | .tag _ xs => some (.bool !xs.isEmpty)
      | _ => none
    | .orElse p other => do
      match ← s.read (← evalP ss s p) with
      | .tag _ [v] => some v
      | .tag _ [] => evalE ss s other
      | _ => none
    | .pick p _ arms bodies => do
      match ← s.read (← evalP ss s p) with
      | .tag v xs => do
        let k ← arms.findIdx? (·.1 == v)
        let (_, x) ← arms[k]?
        evalNth ss (s.params s.env (if x.isEmpty then [] else [x]) xs) bodies k
      | _ => none
    | .call _ ps body args => do evalE ss (s.params [] ps (← evalEs ss s args)) body
    | .meth on _ ps body args => do
      let l ← evalP ss s on
      let _ ← s.read l
      evalE ss (s.params [("self", l)] ps (← evalEs ss s args)) body
    | .clos _ ps body args => do evalE ss (s.params s.env ps (← evalEs ss s args)) body
    | .wrap _ t e => do some (.tag t [← evalE ss s e])
    | .dyn on _ ps table bodies args => do
      match ← s.read (← evalP ss s on) with
      | .tag t xs => do evalNth ss (s.params [] ("self" :: ps) (xs ++ (← evalEs ss s args))) bodies (← table.findIdx? (· == t))
      | _ => none
  def evalEs (ss : Structs) (s : St) : List Expr → Option (List Val)
    | [] => some []
    | e :: es => do some ((← evalE ss s e) :: (← evalEs ss s es))
  /-- 並びの `k` 番目の式だけを評価する -/
  def evalNth (ss : Structs) (s : St) : List Expr → Nat → Option Val
    | [], _ => none
    | e :: _, 0 => evalE ss s e
    | _ :: es, k + 1 => evalNth ss s es k
  def evalP (ss : Structs) (s : St) : Place → Option Loc
    | .var x => (s.env.lookup x).orElse fun _ => s.genv.lookup x
    | .idx p i => do
      let (root, path) ← evalP ss s p
      match ← evalE ss s i with
      | .num v => if v < 0 then none else some (root, path ++ [v.toNat])
      | _ => none
    | .fld p f => do
      let (root, path) ← evalP ss s p
      some (root, path ++ [← fieldIndex ss f])
    | .deref p => do
      match ← s.read (← evalP ss s p) with
      | .ptr root path => some (root, path)
      | _ => none
end

/-- 文の終わり方 -/
inductive Flow where
  | next
  | brk
  | cont
  | ret (v : Option Val)
  deriving Inhabited

abbrev M := StateT St Option

def write (l : Loc) (v : Val) : M Unit := do
  let s ← get
  let some old := s.store[l.1]? | failure
  let some new := Val.put v old l.2 | failure
  set { s with store := s.store.set! l.1 new }

/-- 新しい変数を、内側の範囲に加える -/
def bind (x : String) (v : Val) : M Unit := modify fun s => { s with store := s.store.push v, env := (x, (s.store.size, [])) :: s.env }

def expr (ss : Structs) (e : Expr) : M Val := do match evalE ss (← get) e with | some v => return v | none => failure
def place (ss : Structs) (p : Place) : M Loc := do match evalP ss (← get) p with | some l => return l | none => failure

/-- 内側の範囲で実行し、範囲の変数を捨てる -/
def within (act : M α) : M α := do
  let env := (← get).env
  let r ← act
  modify fun s => { s with env }
  return r

/-- 関数の戻り値を受け取る -/
def assign (ss : Structs) : Dst → Option Val → M Unit
  | .drop, _ => return ()
  | .set q, some v => do write (← place ss q) v
  | .decl x _, some v => bind x v
  | _, none => failure

mutual
  /-- 文を1つ実行する（初めの数は、再帰の深さの上限） -/
  def exec (p : Prog) : Nat → Stmt → M Flow
    | 0, _ => failure
    | n + 1, st => do
      let s ← get
      if s.left == 0 then failure
      set { s with left := s.left - 1 }
      match st with
      | .decl x t none => bind x (zero p.structs 8 t); return .next
      | .decl x _ (some e) => bind x (← expr p.structs e); return .next
      | .set q e => do
        let v ← expr p.structs e
        write (← place p.structs q) v; return .next
      | .upd q o t e => do
        let l ← place p.structs q
        let some (.num a) := (← get).read l | failure
        let .num b ← expr p.structs e | failure
        let some r := arith o t a b | failure
        write l (.num r); return .next
      | .updf q o t e => do
        let l ← place p.structs q
        let some (.real _ a) := (← get).read l | failure
        let .real _ b ← expr p.structs e | failure
        let some r := realArith o t.fmt a b | failure
        write l (.real t r); return .next
      | .step q t up => do
        let l ← place p.structs q
        let some (.num a) := (← get).read l | failure
        let some r := arith (if up then .add else .sub) t a 1 | failure
        write l (.num r); return .next
      | .append q e => do
        let l ← place p.structs q
        let some (.str a) := (← get).read l | failure
        let .str b ← expr p.structs e | failure
        if a.length + b.length > longest then failure
        write l (.str (a ++ b)); return .next
      | .static x _ e => do
        match (← get).statics.lookup x with
        | some l => modify fun s => { s with env := (x, l) :: s.env }
        | none =>
          let l := ((← get).store.size, [])
          bind x (← expr p.structs e)
          modify fun s => { s with statics := (x, l) :: s.statics }
        return .next
      | .ite c a b => do
        let .bool t ← expr p.structs c | failure
        scope p n (if t then a else b)
      | .block b => scope p n b
      | .loop x t start o bound also by_ body => within do
        bind x (← expr p.structs start)
        iter p n x t (match also with | some e => .and (.cmp o t (.get (.var x)) bound) e | none => .cmp o t (.get (.var x)) bound) by_ body
      | .forIn x _ q body => do each p n x (← place p.structs q) 0 body
      | .wh c body => while_ p n c body
      | .switch _ e cases other => do
        let .num v ← expr p.structs e | failure
        let body := ((cases.find? fun c => c.1.contains v).map (·.2)).getD other
        scope p n body
      | .arms e _ cases other => do
        let .tag v xs ← expr p.structs e | failure
        match cases.find? (·.1 == v), other with
        | some (_, some x, body), _ => within do
          let [w] := xs | failure
          bind x w
          scope p n body
        | some (_, none, body), _ => scope p n body
        | none, some body => scope p n body
        | none, none => failure
      | .defer d => modify fun s => { s with pending := d :: s.pending }; return .next
      | .lambda _ _ _ => return .next
      | .brk => return .brk
      | .cont => return .cont
      | .ret none => return .ret none
      | .ret (some e) => return .ret (some (← expr p.structs e))
      | .call dst f args => do
        let vs ← args.mapM (expr p.structs)
        -- 代入先の場所は、呼び出しの前に決まるものだけを使う（添字は定数にする）
        let r ← enter p n f none vs
        assign p.structs dst r; return .next
      | .try_ x _ f args => do
        let vs ← args.mapM (expr p.structs)
        match ← enter p n f none vs with
        | some (.tag _ [v]) => bind x v; return .next
        | some (.tag v []) => return .ret (some (.tag v []))
        | _ => failure
      | .invoke dst on owner f args => do
        let vs ← args.mapM (expr p.structs)
        let l ← place p.structs on
        let r ← enter p n f (some (owner, l)) vs
        assign p.structs dst r; return .next
      | .push q e => do
        let v ← expr p.structs e
        let l ← place p.structs q
        let some (.agg xs) := (← get).read l | failure
        write l (.agg (xs ++ [v])); return .next
      | .pop q => do
        let l ← place p.structs q
        let some (.agg xs) := (← get).read l | failure
        if xs.isEmpty then failure
        write l (.agg xs.dropLast); return .next
      | .print es => do
        let ts ← es.mapM fun e => do match text (← expr p.structs e) with | some t => return t | none => failure
        modify fun s => { s with out := " ".intercalate ts :: s.out }; return .next
  /-- 文の並びを実行する -/
  def execs (p : Prog) : Nat → List Stmt → M Flow
    | 0, _ => failure
    | _, [] => return .next
    | n + 1, st :: rest => do
      match ← exec p n st with
      | .next => execs p n rest
      | r => return r
  /-- ブロックを実行し、登録した `defer` を逆順に実行してから、範囲の変数を捨てる -/
  def scope (p : Prog) : Nat → List Stmt → M Flow
    | 0, _ => failure
    | n + 1, b => do
      let outer ← get
      set { outer with pending := [] }
      let r ← execs p n b
      (← get).pending.forM fun d => do
        let .next ← exec p n d | failure
      modify fun s => { s with env := outer.env, pending := outer.pending }
      return r
  /-- `for` の条件から後ろを繰り返す -/
  def iter (p : Prog) : Nat → String → IntTy → Expr → Int → List Stmt → M Flow
    | 0, _, _, _, _, _ => failure
    | n + 1, x, t, go, by_, body => do
      let .bool b ← expr p.structs go | failure
      if !b then return .next
      match ← scope p n body with
      | .brk => return .next
      | .ret v => return .ret v
      | _ => do
        let l ← place p.structs (.var x)
        let some (.num a) := (← get).read l | failure
        let some r := arith .add t a by_ | failure
        write l (.num r)
        iter p n x t go by_ body
  /-- `for-in` の `i` 番目の要素から後ろを繰り返す -/
  def each (p : Prog) : Nat → String → Loc → Nat → List Stmt → M Flow
    | 0, _, _, _, _ => failure
    | n + 1, x, l, i, body => do
      let some (.agg xs) := (← get).read l | failure
      let some v := xs[i]? | return .next
      match ← within (do bind x v; scope p n body) with
      | .brk => return .next
      | .ret v => return .ret v
      | _ => each p n x l (i + 1) body
  def while_ (p : Prog) : Nat → Expr → List Stmt → M Flow
    | 0, _, _ => failure
    | n + 1, c, body => do
      let .bool go ← expr p.structs c | failure
      if !go then return .next
      match ← scope p n body with
      | .brk => return .next
      | .ret v => return .ret v
      | _ => while_ p n c body
  /-- 関数かメソッドに入る（同じ名前のメソッドは、構造体の名前で見分ける） -/
  def enter (p : Prog) : Nat → String → Option (String × Loc) → List Val → M (Option Val)
    | 0, _, _, _ => failure
    | n + 1, name, self, args => do
      let some f := p.fns.find? (fun f => f.name == name && f.self == self.map (·.1)) | failure
      if f.params.length != args.length then failure
      let env := (← get).env
      modify fun s => { s with env := match self with | some (_, l) => [("self", l)] | none => [] }
      for (x, v) in f.params.zip args do bind x.1 v
      let r ← scope p n f.body
      modify fun s => { s with env }
      match r, f.ret with
      | .ret (some v), some _ => return some v
      | .ret none, none | .next, none => return none
      | _, _ => failure
end

/-- プログラムを実行し、出力した行を返す（`steps` は実行する文の数の上限） -/
def run (p : Prog) (steps : Nat := 20000) : Option (List String) := do
  let start : M Unit := do
    for (x, _, e) in p.globals do bind x (← expr p.structs e)
    modify fun s => { s with genv := s.env, env := [] }
  let ((), s) ← start.run { left := steps }
  let (_, s) ← (scope p 4000 p.main).run s
  some s.out.reverse

end CmVerify.Spec.Imp
