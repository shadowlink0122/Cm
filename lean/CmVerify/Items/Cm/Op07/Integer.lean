import CmVerify.Items.Cm.Op07.Values
import CmVerify.Gen.Case

/-!
# CM-OP-07 の整数どうしの組

左右の型が違う整数の組について、演算1つだけの関数を作り、証明と実行の照合の両方で確かめる。

- `<演算>_<左の型>_<右の型>`: 値の配列を二重のループで回し、全ての組を実行時に計算する（同じ関数を、全ての入力についての証明の対象にもする）
- `<演算>_<左の型>_<右の型>/zero`: ゼロ除算で止まることを確かめる
- `lit_<左の型>_<右の型>`: リテラルで初期化した変数どうしの式を、直接出力する（コンパイル時に計算される経路と、式の型による表示）
- `chain_<左の型>_<右の型>`: 演算の結果を、続けて別の演算に使う（結果の型の符号で、続く演算が決まること）

関数の戻り値の型は、幅が違う組では広い方の型（10.2節の結果の型）、幅が同じ組では左の型にする。
幅が同じ組（`int` と `uint`、`long` と `isize` など）は結果の型が決まっていないが、戻り値の型へ変換した後のビット列は、どちらに決まっても同じになる。
-/

namespace CmVerify.Items.Cm.Op07

open CmVerify.Gen
open CmVerify.Spec

/-- 整数の型の組（左、右） -/
structure IntPair where
  a : IntTy
  b : IntTy
  deriving Repr, BEq, Inhabited

namespace IntPair

/-- 演算の決まり方 -/
def rule (p : IntPair) : Mixed.IntRule := Mixed.intRule p.a p.b

/-- 関数の戻り値の型（幅が違えば広い方、同じなら左の型） -/
def ret (p : IntPair) : IntTy := if p.a.width ≥ p.b.width then p.a else p.b

/-- 名前の一部（`tiny_ulong` の形） -/
def tag (p : IntPair) : String := s!"{p.a.name}_{p.b.name}"

/-- 結果の型の符号が決まっている組かどうか（幅が違う組と、幅も符号の有無も同じ組） -/
def signDecided (p : IntPair) : Bool := p.rule.result != .undecided

end IntPair

/-- 算術とビット演算ができる型の、左右の型が違う全ての組 -/
def arithPairs : List IntPair :=
  numbers.flatMap fun a => (numbers.filter (· != a)).map fun b => { a, b }

/-- `char` と整数の型の組（比較だけができる） -/
def charPairs : List IntPair :=
  numbers.flatMap fun t => [{ a := .char, b := t }, { a := t, b := .char }]

/-- 整数どうしの演算 -/
inductive IntOp where
  | bin (o : BinOp)
  | cmp (o : CmpOp)
  deriving Repr, BEq, Inhabited

namespace IntOp

def name : IntOp → String
  | .bin o => o.name
  | .cmp o => o.name

def symbol : IntOp → String
  | .bin o => o.symbol
  | .cmp o => o.symbol

/-- ゼロ除算で止まりうる演算かどうか -/
def divides : IntOp → Bool
  | .bin .div | .bin .mod => true
  | _ => false

end IntOp

/-- 算術、ビット演算、シフト -/
def binOps : List IntOp := [BinOp.add, .sub, .mul, .div, .mod, .band, .bor, .bxor, .shl, .shr].map .bin

/-- 比較 -/
def cmpOps : List IntOp := [CmpOp.eq, .ne, .lt, .le, .gt, .ge].map .cmp

/-- 組で検査する演算（`char` を含む組は比較だけ） -/
def opsOf (p : IntPair) : List IntOp :=
  if p.a == .char || p.b == .char then cmpOps else binOps ++ cmpOps

/-- 演算1つだけの関数の名前 -/
def fname (op : IntOp) (p : IntPair) : String := s!"{op.name}_{p.tag}"

/-- 演算1つだけの関数 -/
def source (op : IntOp) (p : IntPair) : String :=
  let r := match op with
    | .bin _ => p.ret.name
    | .cmp _ => "bool"
  s!"{r} {fname op p}({p.a.name} a, {p.b.name} b) \{ return a {op.symbol} b; }"

/-- 期待する結果 -/
inductive Expect where
  /-- 結果のビット列（演算の幅）か、比較の結果 -/
  | bits (w : Nat) (v : BitVec w)
  | bool (b : Bool)
  /-- 値を規定しない -/
  | unspec
  /-- 実行時エラーで止まる -/
  | panic
  deriving Inhabited

/-- 意味論の定義で結果を求める -/
def eval (op : IntOp) (p : IntPair) (x y : Int) : Expect :=
  let r := p.rule
  match op with
  | .bin o =>
    let v := Mixed.intBinop o p.a.signed p.b.signed r.result r.eval r.width (bitsOf p.a x) (bitsOf p.b y)
    if v.panic then .panic else if v.unspec then .unspec else .bits r.width v.val
  | .cmp o =>
    let v := Mixed.intCmp o p.a.signed p.b.signed r.eval r.width (bitsOf p.a x) (bitsOf p.b y)
    if v.unspec then .unspec else .bool v.val

/-- 何の結果か -/
def describe (op : IntOp) (p : IntPair) (x y : Int) : String := s!"{fname op p}({x}, {y})"

/-- 関数を通したときに期待する1行（戻り値の型の符号で表示する） -/
def lineFn (op : IntOp) (p : IntPair) (x y : Int) : Line :=
  let what := describe op p x y
  match eval op p x y with
  | .bits _ v => Line.exact (Spec.Int.format p.ret.signed v) what
  | .bool b => Line.exact (toString b) what
  | .panic => Line.exact Spec.divZeroMsg what
  | .unspec =>
    match op with
    | .bin _ => Line.unspec s!"{p.ret.name} の値（規定しない）" (acceptsInt p.ret) what
    | .cmp _ => Line.unspec "true か false（規定しない）" acceptsBool what

/-- 引数の組を変数に入れて、1回ずつ呼ぶ検査（実行時エラーで止まる組があれば、単独のプログラムにする） -/
def callCase (name : String) (op : IntOp) (p : IntPair) (args : List (Int × Int)) : ExecCase :=
  let stmts := args.zipIdx.flatMap fun ((x, y), i) =>
    [s!"{p.a.name} x{i} = {intLit p.a x};", s!"{p.b.name} y{i} = {intLit p.b y};",
      s!"println(\"\{{fname op p}(x{i}, y{i})}\");"]
  let panics := args.any fun (x, y) => match eval op p x y with
    | .panic => true
    | _ => false
  { name, decls := [source op p], body := stmts
    expect := args.map fun (x, y) => lineFn op p x y
    ending := if panics then .stop 1 else .normal }

/-- 値の配列を二重のループで回して、全ての組を実行時に計算する検査 -/
def loopCase (op : IntOp) (p : IntPair) (level : Level) (seed : Nat) : ExecCase :=
  let xs := intValues p.a level seed
  -- ゼロ除算は別の検査で確かめる
  let ys := (intValues p.b level seed).filter fun y => !(op.divides && y == 0)
  let body := [
    s!"{p.a.name}[{xs.length}] xs = [{", ".intercalate (xs.map (intLit p.a))}];",
    s!"{p.b.name}[{ys.length}] ys = [{", ".intercalate (ys.map (intLit p.b))}];",
    s!"for (int i = 0; i < {xs.length}; i++) \{",
    s!"    for (int j = 0; j < {ys.length}; j++) \{",
    s!"        println(\"\{{fname op p}(xs[i], ys[j])}\");",
    "    }",
    "}" ]
  { name := fname op p, decls := [source op p], body
    expect := xs.flatMap fun x => ys.map fun y => lineFn op p x y }

/-- ゼロ除算で止まることを確かめる検査 -/
def zeroCase (op : IntOp) (p : IntPair) : ExecCase :=
  callCase s!"{fname op p}/zero" op p [(7, 0)]

/-- 反例の割り当てから、型の値を読む（型の範囲に収める） -/
def counterValue (t : IntTy) (assign : List (String × String)) (name : String) : Option Int :=
  (counterNat assign name).map fun x => wrap t (Int.ofNat x)

-- 反例の値は、型の範囲に収めて読む
#guard counterValue .tiny [("x0", "128#8"), ("x1", "0#32")] "x0" == some (-128)
#guard counterValue .int [("x0", "128#8"), ("x1", "0#32")] "x1" == some 0
#guard counterValue .uint [("x1", "4294967295#32")] "x1" == some 4294967295
#guard counterValue .long [("x1", "9223372036854775808#64")] "x1" == some (-9223372036854775808)
#guard counterValue .utiny [("x0", "0xff#8")] "x0" == some 255
#guard counterValue .short [("x0", "0xffff#16")] "x0" == some (-1)
#guard counterValue .int [("x0", "12#32")] "x1" == none
#guard counterValue .int [("x0", "zz#32")] "x0" == none

/-- `Sign` の構成子の名前 -/
def signCtor : Mixed.Sign → String
  | .signed => "signed"
  | .unsigned => "unsigned"
  | .undecided => "undecided"

/-- 全ての入力についての証明の対象 -/
def proofCase (op : IntOp) (p : IntPair) : ProofCase :=
  let r := p.rule
  -- 引数を変数に入れずに渡す（`as` の付いたリテラルは関数の中へ畳み込まれない）
  let sample := fun (t : IntTy) (i : Nat) => if t == .char then s!"({3 + i} as char)" else s!"({3 + i})"
  let common := s!"{p.a.signed} {p.b.signed}"
  let (panic, unspec, val) := match op with
    | .bin o =>
      let t := s!"(Spec.Mixed.intBinop .{binOpCtor o} {common} .{signCtor r.result} .{signCtor r.eval} {r.width} x0 x1)"
      (s!"{t}.panic", s!"{t}.unspec", s!"{t}.val")
    | .cmp o =>
      let t := s!"(Spec.Mixed.intCmp .{o.name} {common} .{signCtor r.eval} {r.width} x0 x1)"
      ("false", s!"{t}.unspec", s!"(Spec.Int.ofBool 8 {t}.val)")
  { name := fname op p
    decls := [source op p]
    call := s!"println(\"\{{fname op p}({sample p.a 0}, {sample p.b 1})}\");"
    binders := [("x0", s!"BitVec {p.a.width}"), ("x1", s!"BitVec {p.b.width}")]
    irArgs := ["x0", "x1"]
    panic, unspec, val
    imports := ["CmVerify.Spec.Mixed"]
    confirm := fun assign =>
      match counterValue p.a assign "x0", counterValue p.b assign "x1" with
      | some x, some y => some (callCase (fname op p) op p [(x, y)])
      | _, _ => none }

/-- 結果の型の符号で決まる範囲の値の表記かどうか（決まっていなければ、どちらの範囲でもよい） -/
def acceptsSign (sign : Mixed.Sign) (w : Nat) (s : String) : Bool :=
  let smin : Int := -(2 ^ (w - 1) : Int)
  let smax : Int := (2 ^ (w - 1) : Int) - 1
  let umax : Int := (2 ^ w : Int) - 1
  match s.toInt? with
  | some v =>
    match sign with
    | .signed => smin ≤ v && v ≤ smax
    | .unsigned => 0 ≤ v && v ≤ umax
    | .undecided => smin ≤ v && v ≤ umax
  | none => false

/--
式を直接出力したときに期待する1行（式の型の符号で表示する）。
幅が同じで符号の有無が違う組は、結果の型が決まっていないので、最上位のビットが立った結果は、符号付きと符号なしのどちらの表記でもよいとする。
-/
def lineDirect (op : IntOp) (p : IntPair) (x y : Int) : Line :=
  let r := p.rule
  let what := s!"{p.a.name} の {x} {op.symbol} {p.b.name} の {y}"
  match eval op p x y with
  | .bits _ v =>
    let signed := Spec.Int.format true v
    let unsigned := Spec.Int.format false v
    match r.result with
    | .signed => Line.exact signed what
    | .unsigned => Line.exact unsigned what
    | .undecided =>
      if signed == unsigned then Line.exact signed what
      else Line.unspec s!"{signed} か {unsigned}（結果の型が決まっていない）" (fun s => s == signed || s == unsigned) what
  | .bool b => Line.exact (toString b) what
  | .panic => Line.exact Spec.divZeroMsg what
  | .unspec =>
    match op with
    | .bin _ => Line.unspec s!"{r.width} ビットの整数の値（規定しない）" (acceptsSign r.result r.width) what
    | .cmp _ => Line.unspec "true か false（規定しない）" acceptsBool what

/-- リテラルで確かめる値の組（型の最大値と最小値を含む。型の範囲に収めてから使う） -/
def litPairs (p : IntPair) : List (Int × Int) :=
  let raw : List (Int × Int) :=
    [(7, 2), (-7, 2), (p.a.maxVal, 1), (1, p.b.maxVal), (-1, 7), (p.a.minVal, -1), (40, 9), (-100, 33)]
  dedup (raw.map fun (x, y) => (wrap p.a x, wrap p.b y))

/-- リテラルで初期化した変数どうしの式を、直接出力する検査 -/
def litCase (p : IntPair) : ExecCase :=
  let pairs := litPairs p
  let xs := dedup (pairs.map (·.1))
  let ys := dedup (pairs.map (·.2))
  let xname := fun (x : Int) => s!"a{xs.idxOf x}"
  let yname := fun (y : Int) => s!"b{ys.idxOf y}"
  let decls := xs.map (fun x => s!"{p.a.name} {xname x} = {intLit p.a x};") ++
    ys.map (fun y => s!"{p.b.name} {yname y} = {intLit p.b y};")
  let uses := (opsOf p).flatMap fun op =>
    (pairs.filter fun (_, y) => !(op.divides && y == 0)).map fun (x, y) =>
      (s!"println(\"\{{xname x} {op.symbol} {yname y}}\");", lineDirect op p x y)
  { name := s!"lit_{p.tag}", body := decls ++ uses.map (·.1), expect := uses.map (·.2) }

/--
演算の結果を、続けて別の演算に使う検査（結果の型の符号が決まっている組だけ）。
`a + b` の結果の型は広い方の型なので、続く除算、右シフト、比較、64ビットへの拡張は、その型の符号で行われる（幅も符号の有無も同じ組は、どちらの型でも同じになる）。
-/
def chainCase (p : IntPair) (level : Level) (seed : Nat) : ExecCase :=
  let r := p.rule
  let t := p.ret
  let w := r.width
  let xs := intValues p.a level seed
  let ys := intValues p.b level seed
  let params := s!"{p.a.name} a, {p.b.name} b"
  -- 64ビットへの拡張は、結果の型が64ビットより狭い組だけで確かめる
  let widen := w < 64
  let decls := [
    s!"{t.name} chain_div_{p.tag}({params}, {t.name} d) \{ return (a + b) / d; }",
    s!"{t.name} chain_shr_{p.tag}({params}, {t.name} d) \{ return (a + b) >> d; }",
    s!"bool chain_lt_{p.tag}({params}, {t.name} d) \{ return (a + b) < d; }" ] ++
    (if widen then [s!"long chain_wide_{p.tag}({params}) \{ return a + b; }"] else [])
  let fields := [
    s!"\{chain_div_{p.tag}(xs[i], ys[j], two)}", s!"\{chain_shr_{p.tag}(xs[i], ys[j], one)}",
    s!"\{chain_lt_{p.tag}(xs[i], ys[j], one)}" ] ++
    (if widen then [s!"\{chain_wide_{p.tag}(xs[i], ys[j])}"] else [])
  let body := [
    s!"{p.a.name}[{xs.length}] xs = [{", ".intercalate (xs.map (intLit p.a))}];",
    s!"{p.b.name}[{ys.length}] ys = [{", ".intercalate (ys.map (intLit p.b))}];",
    s!"{t.name} one = 1;",
    s!"{t.name} two = 2;",
    s!"for (int i = 0; i < {xs.length}; i++) \{",
    s!"    for (int j = 0; j < {ys.length}; j++) \{",
    s!"        println(\"{" ".intercalate fields}\");",
    "    }",
    "}" ]
  let line := fun (x y : Int) =>
    let what := s!"chain_{p.tag}({x}, {y})"
    let s := Mixed.intBinop .add p.a.signed p.b.signed r.result r.eval w (bitsOf p.a x) (bitsOf p.b y)
    if s.unspec then
      -- `a + b` があふれるときは、続く演算の結果も規定しない
      let ok := fun (out : String) =>
        match out.splitOn " " with
        | [d, h, l] => !widen && acceptsInt t d && acceptsInt t h && acceptsBool l
        | [d, h, l, e] => widen && acceptsInt t d && acceptsInt t h && acceptsBool l && acceptsInt .long e
        | _ => false
      Line.unspec "値の並び（a + b があふれるので規定しない）" ok what
    else
      let v := s.val
      let div := (Spec.Int.binop .div t.signed v (BitVec.ofNat w 2)).val
      let shr := (Spec.Int.binop .shr t.signed v (BitVec.ofNat w 1)).val
      let lt := Spec.Int.cmp .lt t.signed v (BitVec.ofNat w 1)
      let wide := Spec.Int.cast t.signed 64 v
      let cols := [Spec.Int.format t.signed div, Spec.Int.format t.signed shr, toString lt] ++
        (if widen then [Spec.Int.format true wide] else [])
      Line.exact (" ".intercalate cols) what
  { name := s!"chain_{p.tag}", decls, body
    expect := xs.flatMap fun x => ys.map fun y => line x y }

/-- 全ての入力についての証明の対象の全て -/
def intProofs : List ProofCase :=
  (arithPairs ++ charPairs).flatMap fun p => (opsOf p).map (proofCase · p)

/-- 左の型が `a` の組の検査 -/
def intCases (a : IntTy) (level : Level) (seed : Nat) : List ExecCase :=
  let pairs := (arithPairs ++ charPairs).filter (·.a == a)
  pairs.zipIdx.flatMap fun (p, i) =>
    let arith := p.a != .char && p.b != .char
    (opsOf p).map (loopCase · p level seed) ++
    -- ゼロ除算は、組ごとに除算と剰余を交互に確かめる（全ての入力は証明で扱う）
    (if arith then [zeroCase (.bin (if i % 2 == 0 then .div else .mod)) p] else []) ++
    [litCase p] ++
    (if arith && p.signDecided then [chainCase p level seed] else [])

end CmVerify.Items.Cm.Op07
