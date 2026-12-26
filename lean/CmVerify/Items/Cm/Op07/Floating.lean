import CmVerify.Items.Cm.Op07.Values

/-!
# CM-OP-07 の浮動小数を含む組

整数と浮動小数の組と、型の違う浮動小数どうしの組について、演算1つだけの関数を作り、実行の照合で確かめる。

- `<演算>_<左の型>_<右の型>`: 値の配列を二重のループで回し、全ての組を実行時に計算する
- `lit_<左の型>_<右の型>`: リテラルで初期化した変数どうしの式を、直接計算する（コンパイル時に計算される経路）
- `float_literal`: `float` の変数と浮動小数のリテラルの演算が、`float` の幅で行われること（10.2節）
- `int_literal`: 整数の変数と浮動小数のリテラルの演算が、`double` で行われること（10.2節）

浮動小数の値はビット列で受け渡す（`CM-OP-08` と同じ）。
四則の結果は `as double` で `double` にしてからビット列を出力する。
こうすると、演算が `float` の幅で行われたか `double` の幅で行われたかが、ビット列に現れる。
-/

namespace CmVerify.Items.Cm.Op07

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Mixed (FloatTy ArithOp Operand)

/-- 数値の型（整数か浮動小数） -/
inductive NumTy where
  | int (t : IntTy)
  | flt (t : FloatTy)
  deriving Repr, BEq, Inhabited

namespace NumTy

def name : NumTy → String
  | .int t => t.name
  | .flt t => t.name

/-- 配列に入れるときの要素の型（浮動小数は、ビット列を入れる整数の型） -/
def storeTy : NumTy → String
  | .int t => t.name
  | .flt t => if t.fmt.width == 64 then "ulong" else "uint"

/-- 配列の要素を、型の値として読む式 -/
def load (t : NumTy) (elem : String) : String :=
  match t with
  | .int _ => elem
  | .flt f => s!"{f.name}_of_bits({elem})"

/-- ビット列を浮動小数として読む関数（整数の型には要らない） -/
def helpers (t : NumTy) : List String :=
  match t with
  | .int _ => []
  | .flt f => [s!"{f.name} {f.name}_of_bits({t.storeTy} b) \{ {f.name}* p = (&b) as {f.name}*; return *p; }"]

end NumTy

/-- `double` をビット列として読む関数 -/
def bitsOfDouble : String := "ulong bits_of_double(double d) { ulong* p = (&d) as ulong*; return *p; }"

/-- 浮動小数を含む型の組（左、右） -/
structure FloatPair where
  a : NumTy
  b : NumTy
  deriving Repr, BEq, Inhabited

/-- 名前の一部（`int_double` の形） -/
def FloatPair.tag (p : FloatPair) : String := s!"{p.a.name}_{p.b.name}"

/-- 整数と浮動小数の全ての組（両方の向き）と、型の違う浮動小数どうしの全ての組 -/
def floatPairs : List FloatPair :=
  let ints := IntTy.arith.map NumTy.int
  let flts := FloatTy.all.map NumTy.flt
  (ints.flatMap fun i => flts.map fun f => { a := i, b := f }) ++
  (flts.flatMap fun f => ints.map fun i => { a := f, b := i }) ++
  (flts.flatMap fun f => (flts.filter (· != f)).map fun g => { a := f, b := g })

/-- 浮動小数を含む演算 -/
inductive FloatOp where
  | arith (o : ArithOp)
  | cmp (o : CmpOp)
  deriving Repr, BEq, Inhabited

namespace FloatOp

def name : FloatOp → String
  | .arith o => o.name
  | .cmp o => o.name

def symbol : FloatOp → String
  | .arith o => o.symbol
  | .cmp o => o.symbol

end FloatOp

/-- 検査する演算（`%` は対象にしない） -/
def floatOps : List FloatOp :=
  [ArithOp.add, .sub, .mul, .div].map .arith ++ [CmpOp.eq, .ne, .lt, .le, .gt, .ge].map .cmp

/-- 演算1つだけの関数の名前 -/
def floatFname (op : FloatOp) (p : FloatPair) : String := s!"{op.name}_{p.tag}"

/-- 演算1つだけの関数（四則の結果は `double` にして返す） -/
def floatSource (op : FloatOp) (p : FloatPair) : String :=
  let params := s!"{p.a.name} a, {p.b.name} b"
  match op with
  | .arith _ => s!"double {floatFname op p}({params}) \{ return (a {op.symbol} b) as double; }"
  | .cmp _ => s!"bool {floatFname op p}({params}) \{ return a {op.symbol} b; }"

/-- 関数が使う宣言 -/
def floatDecls (op : FloatOp) (p : FloatPair) : List String :=
  let bits := match op with
    | .arith _ => [bitsOfDouble]
    | .cmp _ => []
  p.a.helpers ++ p.b.helpers ++ bits ++ [floatSource op p]

/-- 型の値 -/
def operands (t : NumTy) (level : Level) (seed : Nat) : List Operand :=
  match t with
  | .int it => (intValuesForFloat it level seed).map (Operand.int it)
  | .flt f => (floatValues f level seed).map (Operand.flt f)

/-- 配列に書く表記（浮動小数はビット列の10進の表記） -/
def storeOf : Operand → String
  | .int t v => intLit t v
  | .flt _ bits => toString bits

/-- 説明に使う表記 -/
def showOf : Operand → String
  | .int _ v => toString v
  | .flt t bits => hex t.fmt bits

/-- 出力を64ビットのビット列として読んで判定する -/
def readBits64 (ok : Nat → Bool) (s : String) : Bool :=
  match s.toNat? with
  | some n => n < 2 ^ 64 && ok n
  | none => false

/-- 期待する1行 -/
def floatLine (op : FloatOp) (what : String) (a b : Operand) : Line :=
  match op with
  | .arith o =>
    let r := Mixed.floatArith o a b
    if r.unspec then Line.unspec "double の値（規定しない）" (readBits64 fun _ => true) what
    else if Spec.Float.isNaN r.fmt r.bits then
      Line.unspec "NaN（符号とペイロードは規定しない）" (readBits64 (Spec.Float.isNaN Spec.Float.binary64)) what
    else
      -- 単精度の結果は、値を変えずに倍精度にしたビット列で比べる
      let wide := if r.fmt == Spec.Float.binary32 then Spec.Float.widen r.bits else r.bits
      Line.exact (toString wide) s!"{what} = {hex Spec.Float.binary64 wide}"
  | .cmp o =>
    let r := Mixed.floatCmp o a b
    if r.unspec then Line.unspec "true か false（規定しない）" acceptsBool what
    else Line.exact (toString r.val) what

/-- 値の配列を二重のループで回して、全ての組を実行時に計算する検査 -/
def floatLoopCase (op : FloatOp) (p : FloatPair) (level : Level) (seed : Nat) : ExecCase :=
  let xs := operands p.a level seed
  let ys := operands p.b level seed
  let call := s!"{floatFname op p}({p.a.load "xs[i]"}, {p.b.load "ys[j]"})"
  let shown := match op with
    | .arith _ => s!"bits_of_double({call})"
    | .cmp _ => call
  let body := [
    s!"{p.a.storeTy}[{xs.length}] xs = [{", ".intercalate (xs.map storeOf)}];",
    s!"{p.b.storeTy}[{ys.length}] ys = [{", ".intercalate (ys.map storeOf)}];",
    s!"for (int i = 0; i < {xs.length}; i++) \{",
    s!"    for (int j = 0; j < {ys.length}; j++) \{",
    s!"        println(\"\{{shown}}\");",
    "    }",
    "}" ]
  { name := floatFname op p, decls := floatDecls op p, body
    expect := xs.flatMap fun x => ys.map fun y =>
      floatLine op s!"{floatFname op p}({showOf x}, {showOf y})" x y }

/-- リテラルで書く値 -/
structure Lit where
  /-- Cmのソースでの表記 -/
  text : String
  value : Operand
  deriving Inhabited

/-- 整数のリテラル -/
def intLitOf (t : IntTy) (v : Int) : Lit :=
  let x := wrap t v
  { text := intLit t x, value := .int t x }

/-- 2進で正確に表せる10進のリテラル（分子と分母で値を渡す） -/
def floatLitOf (t : FloatTy) (text : String) (num : Int) (den : Nat) : Lit :=
  { text, value := .flt t (Spec.Float.ofRat t.fmt num den false) }

/-- リテラルの値（負の値を入れない型では、負の値の代わりに `1.5` を使う） -/
def litOf (t : NumTy) (i : Int) (f : String × Int × Nat) : Lit :=
  match t with
  | .int it => intLitOf it i
  | .flt ft =>
    let (text, num, den) := if ft.nonNeg && num0 f < 0 then ("1.5", (3 : Int), 2) else f
    floatLitOf ft text num den
where
  num0 (f : String × Int × Nat) : Int := f.2.1

/--
リテラルで確かめる値の組。
整数の側と浮動小数の側の値を両方持たせ、型に合う方を使う。
`1` と `16777216.0` の和は、単精度では表せず、倍精度では表せるので、最初の2組で、どの型の組でも演算の幅の違いが結果に現れる。
-/
def floatLitPairs (p : FloatPair) : List (Lit × Lit) :=
  let raw : List ((Int × (String × Int × Nat)) × (Int × (String × Int × Nat))) := [
    ((1, ("16777216.0", 16777216, 1)), (1, ("1.0", 1, 1))),
    ((1, ("1.0", 1, 1)), (1, ("16777216.0", 16777216, 1))),
    ((7, ("0.5", 1, 2)), (3, ("3.0", 3, 1))),
    ((-7, ("-2.5", -5, 2)), (7, ("0.5", 1, 2))),
    ((3, ("3.0", 3, 1)), (-7, ("-2.5", -5, 2))) ]
  raw.map fun ((ia, fa), (ib, fb)) => (litOf p.a ia fa, litOf p.b ib fb)

/-- リテラルで初期化した変数どうしの式を、直接計算する検査 -/
def floatLitCase (p : FloatPair) : ExecCase :=
  let pairs := (floatLitPairs p).zipIdx
  let decls := pairs.flatMap fun ((x, y), i) =>
    [s!"{p.a.name} a{i} = {x.text};", s!"{p.b.name} b{i} = {y.text};"]
  let uses := floatOps.flatMap fun op =>
    pairs.map fun ((x, y), i) =>
      let expr := s!"a{i} {op.symbol} b{i}"
      let stmt := match op with
        | .arith _ => s!"println(\"\{bits_of_double(({expr}) as double)}\");"
        | .cmp _ => s!"println(\"\{{expr}}\");"
      (stmt, floatLine op s!"{p.a.name} の {x.text} {op.symbol} {p.b.name} の {y.text}" x.value y.value)
  { name := s!"lit_{p.tag}", decls := [bitsOfDouble]
    body := decls ++ uses.map (·.1), expect := uses.map (·.2) }

/--
`float` の変数と浮動小数のリテラルの演算の検査。
リテラルの側を `float` に合わせて、`float` の幅で演算する（10.2節）。
`1.0 + 16777216.0` と `1.0 / 3.0` は、`float` の幅と `double` の幅で結果が違う。
-/
def floatLiteralCase : ExecCase :=
  let f := FloatTy.float
  let var := fun (text : String) (num : Int) (den : Nat) => floatLitOf f text num den
  let one := var "1.0" 1 1
  let big := var "16777216.0" 16777216 1
  let three := var "3.0" 3 1
  let onehalf := var "1.5" 3 2
  -- 変数の名前、変数の値、リテラル、リテラルが左かどうか
  let arith : List (ArithOp × String × Lit × Lit × Bool) := [
    (.add, "f0", one, big, false), (.add, "f0", one, big, true),
    (.div, "f0", one, three, false), (.div, "f1", big, three, false),
    (.div, "f0", one, three, true), (.sub, "f1", big, onehalf, false),
    (.mul, "f1", big, onehalf, true) ]
  let cmp : List (CmpOp × String × Lit × Lit × Bool) := [
    (.lt, "f0", one, onehalf, false), (.ge, "f0", one, onehalf, true), (.eq, "f1", big, big, false) ]
  let expr := fun (sym name : String) (lit : Lit) (litLeft : Bool) =>
    if litLeft then s!"{lit.text} {sym} {name}" else s!"{name} {sym} {lit.text}"
  let operands := fun (v lit : Lit) (litLeft : Bool) => if litLeft then (lit.value, v.value) else (v.value, lit.value)
  let arithUses := arith.map fun (o, name, v, lit, litLeft) =>
    let e := expr o.symbol name lit litLeft
    let (x, y) := operands v lit litLeft
    (s!"println(\"\{bits_of_double(({e}) as double)}\");", floatLine (.arith o) s!"float の {e}" x y)
  let cmpUses := cmp.map fun (o, name, v, lit, litLeft) =>
    let e := expr o.symbol name lit litLeft
    let (x, y) := operands v lit litLeft
    (s!"println(\"\{{e}}\");", floatLine (.cmp o) s!"float の {e}" x y)
  let uses := arithUses ++ cmpUses
  { name := "float_literal", decls := [bitsOfDouble]
    body := [s!"float f0 = {one.text};", s!"float f1 = {big.text};"] ++ uses.map (·.1)
    expect := uses.map (·.2) }

/--
整数の変数と浮動小数のリテラルの演算の検査。
浮動小数のリテラルは `double` なので、整数を `double` へ昇格して演算する（10.2節）。
`16777217` は、`float` では正確に表せず、`double` では表せる。
-/
def intLiteralCase : ExecCase :=
  let d := FloatTy.double
  let half := floatLitOf d "0.5" 1 2
  let near := floatLitOf d "16777216.5" 33554433 2
  -- 変数の名前、型、値
  let vars : List (String × IntTy × Int) := [
    ("v0", .int, 16777217), ("v1", .tiny, -7), ("v2", .utiny, 200), ("v3", .uint, 2147483648),
    ("v4", .long, -9007199254740992), ("v5", .ulong, 9223372036854775808), ("v6", .short, -32768),
    ("v7", .ushort, 65535) ]
  let get := fun (name : String) =>
    match vars.find? (·.1 == name) with
    | some (_, t, v) => Operand.int t v
    | none => Operand.int .int 0
  let arith : List (ArithOp × String × Lit × Bool) := [
    (.add, "v0", half, false), (.add, "v0", half, true), (.mul, "v1", half, false), (.add, "v2", half, false),
    (.add, "v3", half, false), (.sub, "v4", half, false), (.mul, "v5", half, false), (.div, "v6", half, true),
    (.sub, "v7", half, false) ]
  let cmp : List (CmpOp × String × Lit × Bool) := [
    (.lt, "v0", near, true), (.gt, "v0", near, false), (.eq, "v2", half, false), (.le, "v1", half, false) ]
  let expr := fun (sym name : String) (lit : Lit) (litLeft : Bool) =>
    if litLeft then s!"{lit.text} {sym} {name}" else s!"{name} {sym} {lit.text}"
  let operands := fun (name : String) (lit : Lit) (litLeft : Bool) =>
    if litLeft then (lit.value, get name) else (get name, lit.value)
  let arithUses := arith.map fun (o, name, lit, litLeft) =>
    let e := expr o.symbol name lit litLeft
    let (x, y) := operands name lit litLeft
    (s!"println(\"\{bits_of_double(({e}) as double)}\");", floatLine (.arith o) s!"{e}（{name} は {showOf (get name)}）" x y)
  let cmpUses := cmp.map fun (o, name, lit, litLeft) =>
    let e := expr o.symbol name lit litLeft
    let (x, y) := operands name lit litLeft
    (s!"println(\"\{{e}}\");", floatLine (.cmp o) s!"{e}（{name} は {showOf (get name)}）" x y)
  let uses := arithUses ++ cmpUses
  { name := "int_literal", decls := [bitsOfDouble]
    body := vars.map (fun (name, t, v) => s!"{t.name} {name} = {intLit t v};") ++ uses.map (·.1)
    expect := uses.map (·.2) }

/-- 左の型が `a` の組の検査 -/
def floatCases (a : NumTy) (level : Level) (seed : Nat) : List ExecCase :=
  (floatPairs.filter (·.a == a)).flatMap fun p =>
    floatOps.map (floatLoopCase · p level seed) ++ [floatLitCase p]

end CmVerify.Items.Cm.Op07
