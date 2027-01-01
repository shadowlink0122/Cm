import CmVerify.Gen.Program

/-!
# CM-OP-01 への追加: あふれた `+`、`-`、`*` の値

`docs/architecture/codegen/operators/arithmetic.md` は、`+`、`-`、`*` の命令に `nsw` と `nuw` を付けないので、符号付きのあふれも2の補数で折り返すと定めている。
元の `CM-OP-01` は、演算の表（`CmVerify/Gen/Case.lean`）から作っていて、あふれた値を比べない。
ここでは、あふれる値も含めて、結果の値を確かめる。

| 名前の始まり | 形 |
|---|---|
| `wrap_ret_` | 演算の結果を、そのまま返す |
| `wrap_set_` | 複合代入（`a += b;`）の後の変数を返す |
| `wrap_step_` | `++` か `--` の後の変数を返す |
| `wrap_less_` | 演算の結果と、左の被演算子の大小を返す（`a + b < a`） |
| `wrap_wide_` | 演算の結果を、広い型の変数へ入れて返す（演算は、被演算子の型の幅で行う） |
| `wrap_mix_` | 幅の違う2つの型を混ぜた演算の結果を返す（演算は、広い方の型の幅で行う） |
| `wrap_here_` | ローカル変数の演算を、出力する式の中に書く（実行だけで確かめる） |
-/

namespace CmVerify.Items.Cm.Op01Wrap

open CmVerify.Gen
open CmVerify.Spec

/-- 演算を書く形 -/
inductive Shape where
  | ret
  | set
  | step
  | less
  /-- 結果を入れる、広い型 -/
  | wide (to : IntTy)
  /-- もう片方の被演算子の、広い型と、それを左に置くかどうか -/
  | mix (other : IntTy) (left : Bool)
  | here
  deriving Repr, BEq, Inhabited

/-- あふれを確かめる式 -/
structure Wrap where
  shape : Shape
  o : BinOp
  t : IntTy
  deriving Repr, BEq, Inhabited

namespace Wrap

/-- 被演算子の型 -/
def operands (w : Wrap) : List IntTy :=
  match w.shape with
  | .step => [w.t]
  | .mix u left => if left then [u, w.t] else [w.t, u]
  | _ => [w.t, w.t]

/-- 仮引数の型 -/
def params (w : Wrap) : List VTy := w.operands.map .int

/-- 演算を行う型 -/
def work (w : Wrap) : IntTy :=
  match w.shape with
  | .mix u _ => u
  | _ => w.t

/-- 結果の型 -/
def ret (w : Wrap) : VTy :=
  match w.shape with
  | .less => .bool
  | .wide u => .int u
  | _ => .int w.work

/-- 関数の名前（検査の名前と同じ） -/
def name (w : Wrap) : String :=
  let tail := s!"{w.o.name}_{w.t.name}"
  match w.shape with
  | .ret => s!"wrap_ret_{tail}"
  | .set => s!"wrap_set_{tail}"
  | .step => s!"wrap_step_{tail}"
  | .less => s!"wrap_less_{tail}"
  | .wide u => s!"wrap_wide_{tail}_{u.name}"
  | .mix _ _ => s!"wrap_mix_{w.o.name}_{"_".intercalate (w.operands.map (·.name))}"
  | .here => s!"wrap_here_{tail}"

/-- Cmの関数（`here` は関数にしない） -/
def source (w : Wrap) : Option String :=
  let head := s!"{w.ret.name} {w.name}({", ".intercalate ((w.params.zip ["a", "b"]).map fun (p, n) => s!"{p.name} {n}")})"
  let s := w.o.symbol
  match w.shape with
  | .ret | .mix _ _ => some s!"{head} \{ return a {s} b; }"
  | .set => some s!"{head} \{ a {s}= b; return a; }"
  | .step => some s!"{head} \{ a{s}{s}; return a; }"
  | .less => some s!"{head} \{ return a {s} b < a; }"
  | .wide u => some s!"{head} \{ {u.name} r = a {s} b; return r; }"
  | .here => none

/-- 折り返した結果（`step` の右の被演算子は `1`） -/
def eval (w : Wrap) (args : List Val) : Val :=
  let k := w.work
  let xs := (w.operands.zip args).map fun (t, v) => Spec.Int.cast t.signed k.width (v.bits t.width)
  let a := xs.headD 0
  let r := (Spec.Int.binop w.o k.signed a ((xs.drop 1).headD 1)).val
  match w.shape with
  | .less => Val.mk' .bool (if Spec.Int.cmp .lt k.signed r a then 1 else 0)
  | .wide u => ofBits (.int u) (Spec.Int.cast k.signed u.width r)
  | _ => ofBits (.int k) r

/-- 折り返した結果を表す、Leanの式 -/
def term (w : Wrap) : String :=
  let k := w.work
  let atom := fun (i : Nat) (t : IntTy) => if t.width == k.width then s!"x{i}" else s!"(Spec.Int.cast {t.signed} {k.width} x{i})"
  let xs := w.operands.zipIdx.map fun (t, i) => atom i t
  let a := xs.headD "x0"
  let r := s!"(Spec.Int.binop .{binOpCtor w.o} {k.signed} {a} {(xs.drop 1).headD s!"1#{k.width}"}).val"
  match w.shape with
  | .less => s!"(Spec.Int.ofBool 8 (Spec.Int.cmp .lt {k.signed} {r} {a}))"
  | .wide u => s!"(Spec.Int.cast {k.signed} {u.width} {r})"
  | _ => r

/-- 引数の組ごとに1行ずつ結果を出す検査 -/
def runCase (w : Wrap) (tuples : List (List Val)) : ExecCase :=
  let (vars, table) := declare tuples.flatten
  let lookup := fun (x : Val) => ((table.find? (·.1 == x)).map (·.2)).getD "?"
  let shown := fun (args : List String) => if w.shape == .here then s!" {w.o.symbol} ".intercalate args else s!"{w.name}({", ".intercalate args})"
  { name := w.name, decls := w.source.toList
    body := vars ++ tuples.map fun args => s!"println(\"\{{shown (args.map lookup)}}\");"
    expect := tuples.map fun args => Line.exact (w.eval args).format (shown (args.map (·.format))) }

/-- 値の候補の、全ての組 -/
def execCase (w : Wrap) (level : Level) (seed : Nat) : ExecCase :=
  w.runCase (w.params.foldr (fun t rest => (values t level seed).flatMap fun v => rest.map (v :: ·)) [[]])

/--
証明をするかどうか。
16ビット以上の掛け算の結果を広い型へ広げる形は、最適化で被演算子の順序が入れ替わると、時間内に証明が終わらないので、実行だけで確かめる。
-/
def provable (w : Wrap) : Bool :=
  match w.shape with
  | .wide _ => w.o != .mul || w.t.width == 8
  | _ => true

/-- 全ての入力についての証明（あふれた値も、規定しない値にしない） -/
def proofCase (w : Wrap) : Option ProofCase :=
  (if w.provable then w.source else none).map fun src =>
    let numbers := w.operands.zipIdx.map fun (t, i) => (i, t)
    { name := w.name, decls := [src]
      call := s!"println(\"\{{w.name}({", ".intercalate (numbers.map fun (i, _) => s!"({3 + i})")})}\");"
      binders := numbers.map fun (i, t) => (s!"x{i}", s!"BitVec {t.width}")
      irArgs := numbers.map fun (i, _) => s!"x{i}"
      panic := "false", unspec := "false", val := w.term
      confirm := fun assign =>
        let read := fun ((i, t) : Nat × IntTy) => (counterNat assign s!"x{i}").map fun n => ofBits (.int t) (BitVec.ofNat t.width n)
        (numbers.mapM read).map fun args => w.runCase [args] }

end Wrap

/-- 値の変わらない、広い型への変換（元の型と、入れる型） -/
def widenings : List (IntTy × IntTy) := [
  (.tiny, .int), (.tiny, .long), (.short, .int), (.short, .long), (.int, .long),
  (.utiny, .int), (.utiny, .uint), (.utiny, .ulong), (.ushort, .int), (.ushort, .uint), (.uint, .long), (.uint, .ulong)]

/-- 検査する式の全て -/
def wraps : List Wrap :=
  let ts := IntTy.arith ++ IntTy.sized
  let all : List BinOp := [.add, .sub, .mul]
  let of := fun (s : Shape) (os : List BinOp) => ts.flatMap fun t => os.map fun o => { shape := s, o, t : Wrap }
  of .ret all ++ of .set all ++ of .step [.add, .sub] ++ of .less [.add, .sub] ++
  (widenings.flatMap fun (t, u) => all.map fun o => { shape := .wide u, o, t : Wrap }) ++
  (widenings.flatMap fun (t, u) => [false, true].flatMap fun left => all.map fun o => { shape := .mix u left, o, t : Wrap }) ++ of .here all

/-- 型ごとに、1つのプログラムにする -/
def batches (level : Level) (seed : Nat) : List Batch :=
  (IntTy.arith ++ IntTy.sized).map fun t =>
    { name := s!"wrap-{t.name}", cases := (wraps.filter (·.t == t)).map (·.execCase level seed) }

-- `int` の最大値に `1` を足すと、最小値になる
#guard ({ shape := .ret, o := .add, t := .int } : Wrap).eval [Val.mk' (.int .int) 2147483647, Val.mk' (.int .int) 1] == Val.mk' (.int .int) (-2147483648)
-- `utiny` の `1 - 2` は、`int` の変数へ入れても `255` になる
#guard ({ shape := .wide .int, o := .sub, t := .utiny } : Wrap).eval [Val.mk' (.int .utiny) 1, Val.mk' (.int .utiny) 2] == Val.mk' (.int .int) 255
-- `int` の最大値に `1` を足した値は、元の値より小さい
#guard ({ shape := .less, o := .add, t := .int } : Wrap).eval [Val.mk' (.int .int) 2147483647, Val.mk' (.int .int) 1] == Val.mk' .bool 1
-- `tiny` と `int` の掛け算は `int` の幅で行うので、`-128 * 2147483647` は `128` になる
#guard ({ shape := .mix .int false, o := .mul, t := .tiny } : Wrap).eval [Val.mk' (.int .tiny) (-128), Val.mk' (.int .int) 2147483647] == Val.mk' (.int .int) 128
#guard ({ shape := .mix .long true, o := .sub, t := .uint } : Wrap).source == some "long wrap_mix_sub_long_uint(long a, uint b) { return a - b; }"
#guard ({ shape := .step, o := .add, t := .tiny } : Wrap).source == some "tiny wrap_step_add_tiny(tiny a) { a++; return a; }"
#guard ({ shape := .wide .long, o := .mul, t := .int } : Wrap).source == some "long wrap_wide_mul_int_long(int a, int b) { long r = a * b; return r; }"
#guard ({ shape := .less, o := .sub, t := .uint } : Wrap).source == some "bool wrap_less_sub_uint(uint a, uint b) { return a - b < a; }"

/--
件数の下限は、次の合計である。

- 証明201件: そのまま返す形と複合代入が30件ずつ、`++` と `--` が20件、大小の比較が20件、広い型の変数へ入れる形が29件、幅の違う型を混ぜた形が72件
- 実行238件: 証明と同じ形の201件と、広い型の変数へ入れる掛け算の7件、出力する式の中に書く形の30件
-/
def item : Item :=
  { id := "CM-OP-01"
    minCases := 439
    proof := wraps.filterMap Wrap.proofCase
    exec := batches }

end CmVerify.Items.Cm.Op01Wrap
