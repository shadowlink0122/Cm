import CmVerify.Item
import CmVerify.Spec.Operator.Test

/-!
# CM-CALL-07 の検査に使う構造体と、その演算子

構造体の形（`Shape`）と値から、Cmの宣言、構造体リテラル、演算子の本体、出力の文と、期待値の計算に使う関数（`Defs`）の全てを作る。

演算子の本体は、組み込みの演算と取り違えたときに気づけるように、次のように作る。

- 結果のフィールドは、左と右の値のフィールドに、演算子ごとに違う係数を掛けて足した値にする（左右を入れ替えると、違う値になる）
- 同じ型のフィールドが並ぶときは、右の値からは1つ後ろ、左の値からは1つ前のフィールドを使う（フィールドの位置を取り違えると、違う値になる）
  - 左の値からも別のフィールドを使うので、複合代入が、結果を左辺の場所へ1フィールドずつ直接書く誤りも、値に出る
- `==` は、決めたフィールドだけを比べる（全てのフィールドを比べる組み込みの比較とは、違う結果になる）
- `<` は、決めたフィールドを、大きい順に並べる向きで比べる
-/

namespace CmVerify.Items.Cm.Call07

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Operator

/-- フィールドの末端の型 -/
inductive Ty where
  | int (t : IntTy)
  | float
  | double
  | string
  | bool
  deriving Repr, BEq, DecidableEq, Inhabited

/-- Cmのソースでの型の名前 -/
def Ty.name : Ty → String
  | .int t => t.name
  | .float => "float"
  | .double => "double"
  | .string => "string"
  | .bool => "bool"

/-- 末端の値（浮動小数は、`1/8` の倍数だけを使い、8倍した整数で表す） -/
inductive Val where
  | int (v : Int)
  | eighths (n : Int)
  | text (s : String)
  | bool (b : Bool)
  deriving Repr, BEq, DecidableEq, Inhabited

/-- 浮動小数の値を、丸めなしに型 `t` で表せる範囲（8倍した値の大きさが、`float` では `2^23`、`double` では `2^52` より小さい） -/
def realOk (t : Ty) (n : Int) : Bool := n.natAbs < (if t == .float then 2 ^ 23 else 2 ^ 52)

/-- 末端の値を、Cmのリテラルにする（文字列は、エスケープの要らない文字だけを使う） -/
def Val.lit : Val → String
  | .int v => toString v
  | .eighths n =>
    let m := n.natAbs
    s!"{if n < 0 then "-" else ""}{m / 8}.{["0", "125", "25", "375", "5", "625", "75", "875"][m % 8]!}"
  | .text s => s!"\"{s}\""
  | .bool b => toString b

/-- 末端の値の出力（浮動小数は、8倍した整数を出力する） -/
def Val.out : Val → String
  | .int v => toString v
  | .eighths n => toString n
  | .text s => s
  | .bool b => toString b

/-- 末端の式 `e` を出力する補間 -/
def hole (t : Ty) (e : String) : String :=
  match t with
  | .float | .double => "{" ++ s!"(({e} as double) * 8.0) as long" ++ "}"
  | .int .char => "{" ++ s!"{e} as int" ++ "}"
  | _ => "{" ++ e ++ "}"

/-- 構造体の形 -/
inductive Shape where
  | one (t : Ty)
  | array (n : Nat) (t : Shape)
  | record (name : String) (fields : List (String × Shape))
  deriving Inhabited

namespace Shape

/-- Cmのソースでの型 -/
partial def ty : Shape → String
  | .one t => t.name
  | .array n t => s!"{t.ty}[{n}]"
  | .record n _ => n

/-- 末端の位置（`pre` に続ける式の残り）と型 -/
partial def slots (pre : String) : Shape → List (String × Ty)
  | .one t => [(pre, t)]
  | .array n t => (List.range n).flatMap fun i => t.slots s!"{pre}[{i}]"
  | .record _ fs => fs.flatMap fun (f, t) => t.slots s!"{pre}.{f}"

/-- 宣言（入れ子の構造体を先に置く） -/
partial def decls : Shape → List String
  | .one _ => []
  | .array _ t => t.decls
  | .record n fs =>
    fs.flatMap (fun (_, t) => t.decls) ++
      [s!"struct {n} \{ {" ".intercalate (fs.map fun (f, t) => s!"{t.ty} {f};")} }"]

/-- 末端の式の並びから、値のリテラルを作る（残りの式も返す） -/
partial def build : Shape → List String → String × List String
  | .one _, es => (es.headD "", es.drop 1)
  | .array n t, es =>
    let (xs, rest) := (List.range n).foldl (fun (acc, es) _ => let (x, r) := t.build es; (acc ++ [x], r)) ([], es)
    (s!"[{", ".intercalate xs}]", rest)
  | .record name fs, es =>
    let (xs, rest) := fs.foldl (fun (acc, es) (f, t) => let (x, r) := t.build es; (acc ++ [s!"{f}: {x}"], r)) ([], es)
    (s!"{name}\{{", ".intercalate xs}}", rest)

end Shape

/-- 構造体の値（末端の値の並び） -/
abbrev Obj := List Val

/-- 検査に使う構造体 -/
structure Kind where
  name : String
  fields : List (String × Shape)
  /-- 3つの値（1つ目と3つ目は、`==` が比べるフィールドだけが同じで、他のフィールドが違う） -/
  vals : List Obj
  /-- `==` と `<` が比べる末端の番号 -/
  key : Nat := 0
  deriving Inhabited

/-- 結果の末端の値を決める規則（`i` は左の値の末端、`j` は右の値の末端の番号） -/
inductive Rule where
  /-- `左[i] * a + 右[j] * b + c` -/
  | linear (i j : Nat) (a b c : Int)
  /-- `左[i] ^ 右[j]`（上位のビットが立つ符号なしの値に使う） -/
  | xor (i j : Nat)
  /-- 左、区切り、右の順（`flip` なら右、区切り、左の順）につなぐ -/
  | join (i j : Nat) (sep : String) (flip : Bool)
  /-- 左と右が違うかどうか -/
  | differ (i j : Nat)
  /-- 右の値（`fromLeft` なら左の値）をそのまま使う -/
  | keep (i j : Nat) (fromLeft : Bool)
  deriving Inhabited

/-- 10個の演算子 -/
def ops : List BinOp := [.add, .sub, .mul, .div, .mod, .band, .bor, .bxor, .shl, .shr]
/-- 6個の比較の演算子 -/
def cmps : List CmpOp := [.eq, .ne, .lt, .gt, .le, .ge]

/-- 演算子の番号 -/
def opIx (op : BinOp) : Nat := ops.idxOf op

/-- 演算子を指定する組み込みのインターフェースの名前（`operators.md` の「インターフェース指定付きの算術・ビット演算子impl」） -/
def ifaceOf : BinOp → String
  | .add => "Add" | .sub => "Sub" | .mul => "Mul" | .div => "Div" | .mod => "Mod"
  | .band => "BitAnd" | .bor => "BitOr" | .bxor => "BitXor" | .shl => "Shl" | .shr => "Shr"

/-- 整数の値を、型 `t` へ変換した値（10.3節の整数どうしの変換） -/
def toInt (t : IntTy) (v : Int) : Int :=
  let b := Spec.Int.cast true t.width (BitVec.ofInt 64 v)
  if t.signed then b.toInt else b.toNat

/-- 値の出力（`showFn` が出す行） -/
def line (tag : String) (o : Obj) : Line := .exact (" ".intercalate (tag :: o.map (·.out)))

namespace Kind

def shape (k : Kind) : Shape := .record k.name k.fields
/-- 末端の位置（`.x` の形）と型 -/
def slots (k : Kind) : List (String × Ty) := k.shape.slots ""
def decls (k : Kind) : List String := k.shape.decls
/-- 値のリテラル -/
def lit (k : Kind) (o : Obj) : String := (k.shape.build (o.map (·.lit))).1
/-- `i` 番目の値 -/
def val (k : Kind) (i : Nat) : Obj := k.vals[i]!
/-- `i` 番目の値のリテラル -/
def litAt (k : Kind) (i : Nat) : String := k.lit (k.val i)

/-- 演算子 `op` の、末端ごとの規則 -/
def rules (k : Kind) (op : BinOp) : List Rule :=
  let n := opIx op
  k.slots.zipIdx.map fun ((_, t), i) =>
    -- 右の値からは、同じ型の次の末端を、左の値からは、同じ型の前の末端を使う
    let same := (k.slots.zipIdx.filter fun ((_, u), _) => u == t).map (·.2)
    let j := same[(same.idxOf i + 1) % same.length]!
    let l := same[(same.idxOf i + same.length - 1) % same.length]!
    match t with
    | .int .ulong | .int .uint => .xor l j
    | .int .char => .keep l j (n % 2 == 0)
    | .int _ | .float | .double =>
      .linear l j (2 + (n + i) % 3) (if (n + i) % 2 == 0 then -(5 + n % 4 : Int) else 5 + n % 4) (n + 1)
    | .string => .join l j (["+", "-", "*", "/", "%", "&", "|", "^", "<", ">"][n]!) (n % 2 == 1)
    | .bool => .differ l j

/-- 規則の値 -/
def ruleVal (t : Ty) (l r : Obj) : Rule → Option Val
  | .linear i j a b c =>
    match t, l[i]!, r[j]! with
    | .int ty, .int x, .int y =>
      let s := x * a + y * b + c
      if s.natAbs < 2 ^ 62 then some (.int (toInt ty s)) else none
    | _, .eighths x, .eighths y =>
      let s := x * a + y * b + c * 8
      -- 途中の積も、`double` で丸めなしに表せる
      if realOk t s && realOk .double (x * a) && realOk .double (y * b) then some (.eighths s) else none
    | _, _, _ => none
  | .xor i j =>
    match l[i]!, r[j]! with
    | .int x, .int y => some (.int ((x.toNat ^^^ y.toNat : Nat) : Int))
    | _, _ => none
  | .join i j sep flip =>
    match l[i]!, r[j]! with
    | .text x, .text y => some (.text (if flip then y ++ sep ++ x else x ++ sep ++ y))
    | _, _ => none
  | .differ i j => some (.bool (l[i]! != r[j]!))
  | .keep i j fromLeft => some (if fromLeft then l[i]! else r[j]!)

/-- 規則の、Cmの式（`self` と `other` のフィールドを使う） -/
def ruleSrc (k : Kind) (t : Ty) (r : Rule) : String :=
  let l (i : Nat) := s!"self{(k.slots[i]!).1}"
  let o (j : Nat) := s!"other{(k.slots[j]!).1}"
  match r with
  | .linear i j a b c =>
    match t with
    | .float | .double => s!"((({l i} as double) * {a}.0 + ({o j} as double) * ({b}.0) + {c}.0) as {t.name})"
    | _ => s!"((({l i} as long) * {a} + ({o j} as long) * ({b}) + {c}) as {t.name})"
  | .xor i j => s!"{l i} ^ {o j}"
  | .join i j sep flip => if flip then s!"{o j} + \"{sep}\" + {l i}" else s!"{l i} + \"{sep}\" + {o j}"
  | .differ i j => s!"{l i} != {o j}"
  | .keep i j fromLeft => if fromLeft then l i else o j

/-- 演算子の本体の値 -/
def applyOp (k : Kind) (op : BinOp) (l r : Obj) : Option Obj :=
  ((k.rules op).zip k.slots).mapM fun (rule, _, t) => ruleVal t l r rule

/-- 値の大小（文字列は、ASCIIの範囲の文字だけを使うので、コードポイントの順になる） -/
def valLt : Val → Val → Bool
  | .int a, .int b => a < b
  | .eighths a, .eighths b => a < b
  | .text a, .text b => a < b
  | _, _ => false

/-- 期待値の計算に使う、この構造体の演算子 -/
def defs (k : Kind) : Defs Obj :=
  { arith := fun op => some fun l r => (k.applyOp op l r).getD []
    eq := some fun l r => l[k.key]! == r[k.key]!
    lt := some fun l r => valLt r[k.key]! l[k.key]! }

/-- `operator` の定義（`note` は、本体の先頭に置く文） -/
def opDecl (k : Kind) (op : BinOp) (note : String := "") : String :=
  let es := ((k.rules op).zip k.slots).map fun (r, _, t) => k.ruleSrc t r
  s!"    operator {k.name} {op.symbol}({k.name} other) \{ {note}return {(k.shape.build es).1}; }"

/-- `operator bool ==` の定義 -/
def eqDecl (k : Kind) (note : String := "") : String :=
  let f := (k.slots[k.key]!).1
  s!"    operator bool ==({k.name} other) \{ {note}return self{f} == other{f}; }"

/-- `operator bool <` の定義 -/
def ltDecl (k : Kind) (note : String := "") : String :=
  let f := (k.slots[k.key]!).1
  s!"    operator bool <({k.name} other) \{ {note}return self{f} > other{f}; }"

/-- 値を1行に出力する関数の名前 -/
def showFn (k : Kind) : String := s!"show_{k.name}"

/-- 値を1行に出力する関数 -/
def showDecl (k : Kind) : String :=
  s!"void {k.showFn}(string tag, {k.name} v) \{ println(\"\{tag} {" ".intercalate (k.slots.map fun (p, t) => hole t s!"v{p}")}\"); }"

/-- 値を出力する文 -/
def put (k : Kind) (tag e : String) : String := s!"{k.showFn}(\"{tag}\", {e});"

/-- 演算子をインターフェースを指定して定義するか（`true`）、`impl T` の中に直接定義するか（`false`） -/
def implDecls (k : Kind) (iface : Bool) (os : List BinOp := ops) : List String :=
  if iface then
    os.map (fun op => s!"impl {k.name} for {ifaceOf op} \{\n{k.opDecl op}\n}") ++
      [s!"impl {k.name} for Eq \{\n{k.eqDecl}\n}", s!"impl {k.name} for Ord \{\n{k.ltDecl}\n}"]
  else [s!"impl {k.name} \{\n{"\n".intercalate (os.map (k.opDecl ·) ++ [k.eqDecl, k.ltDecl])}\n}"]

/-- 構造体、出力の関数、全ての演算子の宣言 -/
def allDecls (k : Kind) (iface : Bool) : List String := k.decls ++ [k.showDecl] ++ k.implDecls iface

/-- `a op b` の値 -/
def ap (k : Kind) (op : BinOp) (l r : Obj) : Obj := ((k.defs).arith op).map (· l r) |>.getD []

end Kind

/-- 整数のフィールド -/
def fi (n : String) (t : IntTy) : String × Shape := (n, .one (.int t))
/-- 整数の値 -/
def i (v : Int) : Val := .int v
/-- `n / 8` の値 -/
def e (n : Int) : Val := .eighths n
/-- 文字列の値 -/
def s (t : String) : Val := .text t

/-- 入れ子にする構造体 -/
def inner : Shape := .record "Inner" [fi "x" .int, fi "y" .short]

/-- 基本の8バイトの構造体 -/
def small : Kind := ⟨"Small", [fi "x" .int, fi "y" .int], [[i 7, i (-2000000011)], [i (-300), i 70001], [i 7, i 12]], 0⟩
/-- レジスタに収まらない大きさ（24バイト）の構造体 -/
def large : Kind :=
  ⟨"Large", [fi "a" .long, fi "b" .long, fi "c" .long],
    [[i (-5000000001), i 77, i 4294967301], [i 6000000002, i (-8), i 9000000003], [i 1, i 77, i (-2)]], 1⟩

/-- 整数のフィールドだけの構造体 -/
def intKinds : List Kind :=
  [ ⟨"One", [fi "v" .int], [[i 2000000005], [i (-41)], [i 2000000005]], 0⟩,
    ⟨"Bytes", [fi "a" .tiny, fi "b" .tiny, fi "c" .tiny], [[i (-7), i 100, i 3], [i 12, i (-128), i 5], [i 1, i 2, i 3]], 2⟩,
    ⟨"Triple", [fi "a" .int, fi "b" .int, fi "c" .int],
      [[i 1, i (-2000000002), i 3], [i 40, i 50, i 1600000060], [i 9, i (-2000000002), i 8]], 1⟩,
    ⟨"Twin", [fi "a" .long, fi "b" .long], [[i 5000000001, i (-6000000002)], [i 70, i 8000000008], [i 5000000001, i 3]], 0⟩,
    ⟨"Unsigned", [fi "a" .uint, fi "b" .ulong, fi "c" .ushort, fi "d" .utiny],
      [[i 4000000001, i 9223372036854775811, i 65000, i 200], [i 5, i 1152921504606846983, i 40001, i 255],
        [i 6, i 9223372036854775811, i 1, i 2]], 1⟩,
    ⟨"Cells", [("v", .array 3 (.one (.int .int)))], [[i 1, i 20, i (-300)], [i 1000000007, i 5, i 6], [i 4, i 5, i (-300)]], 2⟩,
    ⟨"Row", [("v", .array 4 (.one (.int .long))), fi "t" .tiny],
      [[i 5000000001, i 2, i 3, i (-4), i 5], [i 10, i 20000000020, i 30, i 40, i (-50)], [i 0, i 0, i 0, i 0, i 5]], 4⟩,
    ⟨"Nested", [("p", inner), fi "n" .long, ("q", inner)],
      [[i 1, i 2, i 5000000003, i 4, i (-5)], [i 60, i (-70), i 80, i 90, i 100], [i 8, i 8, i 8, i 4, i 8]], 3⟩,
    ⟨"Pairs", [("ps", .array 2 inner), fi "t" .short],
      [[i 1, i 2, i 3, i 4, i (-5)], [i 60, i 70, i (-1000000080), i 90, i 100], [i 8, i 8, i 3, i 8, i 8]], 2⟩ ]

/-- 浮動小数のフィールドを持つ構造体 -/
def realKinds : List Kind :=
  let f (n : String) : String × Shape := (n, .one .float)
  let d (n : String) : String × Shape := (n, .one .double)
  [ ⟨"RealOne", [d "d"], [[e 4294967297], [e (-801)], [e 4294967297]], 0⟩,
    ⟨"FloatPair", [f "a", f "b"], [[e 9, e (-20)], [e 300, e 41], [e 9, e 0]], 0⟩,
    ⟨"FloatFour", [f "a", f "b", f "c", f "d"],
      [[e 1, e 2, e (-3), e 4], [e 50, e 60, e 70, e (-81)], [e 0, e 2, e 0, e 0]], 1⟩,
    ⟨"DoublePair", [d "a", d "b"], [[e 5, e (-8589934595)], [e 6442450947, e 8], [e 1, e (-8589934595)]], 1⟩,
    ⟨"DoubleThree", [d "a", d "b", d "c"], [[e 5368709121, e 20, e (-301)], [e 4000, e (-7516192771), e 6], [e 0, e 0, e (-301)]], 2⟩,
    ⟨"IntDouble", [fi "i" .int, d "d"], [[i (-7), e 9663676417], [i 2000000009, e (-8)], [i (-7), e 1]], 0⟩,
    ⟨"FloatInt", [f "f", fi "i" .int], [[e 5, i (-2000000001)], [e (-77), i 6], [e 1, i (-2000000001)]], 1⟩,
    ⟨"DoubleLong", [d "d", fi "n" .long, f "f"], [[e 5, i (-5000000001), e 9], [e (-10737418243), i 6, e 10], [e 5, i 0, e 0]], 0⟩ ]

/-- 文字列、`bool`、`char` を含む構造体 -/
def mixedKinds : List Kind :=
  let t (n : String) : String × Shape := (n, .one .string)
  [ ⟨"Flags", [("b", .one .bool), fi "c" .char, fi "s" .short],
      [[.bool true, i 65, i (-300)], [.bool false, i 200, i 3000], [.bool false, i 65, i 1]], 1⟩,
    ⟨"Text", [t "s"], [[s "delta"], [s "abc"], [s "delta"]], 0⟩,
    ⟨"TextCount", [t "s", fi "n" .int], [[s "xy", i 5], [s "", i (-6)], [s "xy", i 7]], 0⟩,
    ⟨"TextThree", [t "a", t "b", t "c"],
      [[s "a", s "bb", s "ccc"], [s "dddd", s "e", s "ff"], [s "", s "bb", s "q"]], 1⟩,
    ⟨"Record", [fi "a" .long, ("b", .one .double), t "s", ("v", .array 2 (.one (.int .int)))],
      [[i 5000000001, e 12, s "p", i 1, i (-2)], [i (-2), e 11811160065, s "q", i 1500000003, i 4], [i 0, e 12, s "z", i 0, i 0]], 1⟩,
    ⟨"Huge", [("m", .array 8 (.one (.int .long))), ("d", .array 2 (.one .double)), t "s"],
      [[i 1, i 2, i 3, i 4, i 5, i 6, i 7, i 8000000008, e 12884901889, e (-4), s "left"],
        [i 90, i (-80), i 70, i 60, i 50, i 40, i 30, i 20, e 100, e (-15032385539), s "right"],
        [i 0, i 0, i 0, i 0, i 0, i 0, i 0, i 8000000008, e 0, e 0, s "other"]], 7⟩ ]

/-- 種類ごとの検査をする全ての構造体 -/
def allKinds : List Kind := intKinds ++ realKinds ++ mixedKinds

#guard small.lit [i 1, i (-2)] == "Small{x: 1, y: -2}"
#guard (intKinds[7]!).litAt 0 == "Nested{p: Inner{x: 1, y: 2}, n: 5000000003, q: Inner{x: 4, y: -5}}"
#guard (e (-13)).lit == "-1.625" && (e 3).lit == "0.375" && (e 16).lit == "2.0"
#guard (small.decls) == ["struct Small { int x; int y; }"]
#guard (intKinds[8]!).slots.map (·.1) == [".ps[0].x", ".ps[0].y", ".ps[1].x", ".ps[1].y", ".t"]
#guard small.opDecl .add ==
  "    operator Small +(Small other) { return Small{x: (((self.y as long) * 2 + (other.y as long) * (-5) + 1) as int), y: (((self.x as long) * 3 + (other.x as long) * (5) + 1) as int)}; }"
-- 本体の値は、手で計算した値と同じ
#guard small.ap .add [i 7, i 20] [i 2, i 50] == [i (20 * 2 - 50 * 5 + 1), i (7 * 3 + 2 * 5 + 1)]
#guard toInt .tiny 200 == -56 && toInt .ushort (-1) == 65535 && toInt .int 4294967301 == 5
-- `Large` のどのフィールドも、左の値の別のフィールドから計算する
#guard ops.all fun op => ((large.rules op).zipIdx).all fun (r, n) => match r with | .linear a b .. => a != n && b != n && a != b | _ => false
-- `double` のフィールドには、`float` で表せない値（8倍した値が奇数で、`2^24` より大きい）がある
#guard allKinds.all fun k => !k.slots.any (·.2 == .double) || (k.vals.zip [0, 1]).any fun (o, _) =>
  (o.zip k.slots).any fun (v, _, t) => t == .double && match v with | .eighths n => n % 2 != 0 && n.natAbs > 2 ^ 24 | _ => false
-- 値の数は、末端の数と同じである
#guard (small :: large :: allKinds).all fun k => k.vals.length == 3 && k.vals.all (·.length == k.slots.length)
-- 全ての組と全ての演算子で、本体の値が決まり、左右を入れ替えると違う値になる
#guard (small :: large :: allKinds).all fun k => ops.all fun op =>
  k.vals.all (fun l => k.vals.all fun r => (k.applyOp op l r).isSome) && k.ap op (k.val 0) (k.val 1) != k.ap op (k.val 1) (k.val 0)
-- 1つ目と3つ目の値は、`==` で等しい（`One`、`RealOne`、`Text` のほかは、他のフィールドが違う）
#guard (small :: large :: allKinds).all fun k =>
  Operator.compare k.defs .eq (k.val 0) (k.val 2) == some true && Operator.compare k.defs .eq (k.val 0) (k.val 1) == some false &&
    (k.slots.length == 1 || k.val 0 != k.val 2)

end CmVerify.Items.Cm.Call07
