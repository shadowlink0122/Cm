import CmVerify.Items.Cm.Op08.Rejects
import CmVerify.Spec.Float
import CmVerify.Spec.Float.Test

/-!
# CM-OP-08 浮動小数の四則と比較

`float`、`double`、`ufloat`、`udouble` の `+`、`-`、`*`、`/`、単項の `-`、比較6種を、実行の照合で確かめる。

- 値はビット列で受け渡す（整数の変数に入れたビット列を、ポインタの変換で浮動小数として読み、結果も同じ方法でビット列に戻して出力する）
  - 浮動小数を文字列にするときの桁の選び方は仕様が決まっていないので、文字列にした結果は比べない
- 検査は、演算 × 型ごとに次の3種類を作る
  - 値の配列を二重のループで回し、全ての組を実行時に計算する検査
  - 定数の実引数で直接呼ぶ検査（最適化で、コンパイル時の計算に置き換わる経路）
  - 2進で正確に表せる10進のリテラルを使う検査
- 結果がNaNの行は、NaNであることだけを確かめる
- `ufloat` と `udouble` は、負でない値だけを入力にし、結果が負になる行は値を規定しない
- 浮動小数のビット演算とシフトが型エラーになることは、`Op08/Rejects.lean` で確かめる
-/

namespace CmVerify.Items.Cm.Op08

open CmVerify.Gen
open CmVerify.Spec.Float

/-- 検査する浮動小数の型 -/
structure FTy where
  /-- Cmの型の名前 -/
  name : String
  fmt : Format
  /-- 負の値を入れない型（`ufloat` と `udouble`）かどうか -/
  nonNeg : Bool
  deriving Inhabited

/-- ビット列を入れる整数の型 -/
def FTy.bitsTy (t : FTy) : String := if t.fmt.width == 64 then "ulong" else "uint"

/-- 検査する全ての型 -/
def types : List FTy := [
  { name := "double", fmt := binary64, nonNeg := false },
  { name := "float", fmt := binary32, nonNeg := false },
  { name := "udouble", fmt := binary64, nonNeg := true },
  { name := "ufloat", fmt := binary32, nonNeg := true } ]

/-- 検査する演算 -/
inductive Op where
  | add | sub | mul | div | neg | eq | ne | lt | le | gt | ge
  deriving Repr, BEq, Inhabited

namespace Op

def name : Op → String
  | .add => "add" | .sub => "sub" | .mul => "mul" | .div => "div" | .neg => "neg"
  | .eq => "eq" | .ne => "ne" | .lt => "lt" | .le => "le" | .gt => "gt" | .ge => "ge"

def symbol : Op → String
  | .add => "+" | .sub => "-" | .mul => "*" | .div => "/" | .neg => "-"
  | .eq => "==" | .ne => "!=" | .lt => "<" | .le => "<=" | .gt => ">" | .ge => ">="

def unary (op : Op) : Bool := op == .neg

def isCmp : Op → Bool
  | .eq | .ne | .lt | .le | .gt | .ge => true
  | _ => false

/-- 2項の演算の全て -/
def binary : List Op := [.add, .sub, .mul, .div, .eq, .ne, .lt, .le, .gt, .ge]

end Op

/-- 型で検査する演算（負の値を入れない型では、符号の反転を検査しない） -/
def opsOf (t : FTy) : List Op := if t.nonNeg then Op.binary else Op.binary ++ [.neg]

/-- 演算の結果 -/
inductive Out where
  | bits (b : Nat)
  | bool (b : Bool)
  deriving Repr, BEq, Inhabited

/-- 意味論の定義で結果を求める（単項の演算は `b` を使わない） -/
def apply (f : Format) (op : Op) (a b : Nat) : Out :=
  match op with
  | .add => .bits (add f a b)
  | .sub => .bits (sub f a b)
  | .mul => .bits (mul f a b)
  | .div => .bits (div f a b)
  | .neg => .bits (neg f a)
  | .eq => .bool (eq f a b)
  | .ne => .bool (ne f a b)
  | .lt => .bool (lt f a b)
  | .le => .bool (le f a b)
  | .gt => .bool (gt f a b)
  | .ge => .bool (ge f a b)

/-- ビット列の16進の表記（説明に使う） -/
def hex (f : Format) (b : Nat) : String :=
  let ds := Nat.toDigits 16 b
  "0x" ++ String.ofList (List.replicate (f.width / 4 - ds.length) '0' ++ ds)

/-- 出力を数として読み、型の幅に収まっていれば判定する -/
def readBits (t : FTy) (ok : Nat → Bool) (s : String) : Bool :=
  match s.toNat? with
  | some n => n < 2 ^ t.fmt.width && ok n
  | none => false

/-- 期待する1行 -/
def lineOf (t : FTy) (what : String) : Out → Line
  | .bool b => Line.exact (toString b) what
  | .bits b =>
    if isNaN t.fmt b then
      Line.unspec "NaN（符号とペイロードは規定しない）" (readBits t (isNaN t.fmt)) what
    else if t.nonNeg && isNeg t.fmt b then
      Line.unspec s!"{t.name} の値（結果が負になるので規定しない）" (readBits t fun _ => true) what
    else Line.exact (toString b) s!"{what} = {hex t.fmt b}"

/-- ビット列と浮動小数を読み替える関数 -/
def helpers (t : FTy) : List String := [
  s!"{t.name} {t.name}_of_bits({t.bitsTy} b) \{ {t.name}* p = (&b) as {t.name}*; return *p; }",
  s!"{t.bitsTy} bits_of_{t.name}({t.name} d) \{ {t.bitsTy}* p = (&d) as {t.bitsTy}*; return *p; }" ]

/-- 演算1つだけの関数の名前 -/
def fname (op : Op) (t : FTy) : String := s!"{op.name}_{t.name}"

/-- 演算1つだけの関数（引数と、比較でない演算の戻り値はビット列） -/
def source (op : Op) (t : FTy) : String :=
  let load := fun (v x : String) => s!"{t.name} {x} = {t.name}_of_bits({v});"
  if op.unary then
    s!"{t.bitsTy} {fname op t}({t.bitsTy} a) \{ {load "a" "x"} return bits_of_{t.name}({op.symbol}x); }"
  else if op.isCmp then
    s!"bool {fname op t}({t.bitsTy} a, {t.bitsTy} b) \{ {load "a" "x"} {load "b" "y"} return x {op.symbol} y; }"
  else
    s!"{t.bitsTy} {fname op t}({t.bitsTy} a, {t.bitsTy} b) \{ {load "a" "x"} {load "b" "y"} return bits_of_{t.name}(x {op.symbol} y); }"

/-- 何の結果か -/
def describe (op : Op) (t : FTy) (a b : Nat) : String :=
  if op.unary then s!"{fname op t}({hex t.fmt a})" else s!"{fname op t}({hex t.fmt a}, {hex t.fmt b})"

/-- 名前の付いた境界の値 -/
def specials (f : Format) : List (String × Nat) :=
  let sign := signBit f true
  let one := ofRat f 1 1 false
  let big := 2 ^ (f.fw + 1)
  [ ("zero", 0), ("nzero", sign), ("one", one), ("none", sign + one),
    ("two", ofRat f 2 1 false), ("half", ofRat f 1 2 false), ("three", ofRat f 3 1 false),
    ("tenth", ofRat f 1 10 false), ("third", ofRat f 1 3 false),
    -- 1 の両隣
    ("oneup", one + 1), ("onedown", one - 1),
    -- これより上では、整数が1つおきにしか表せない
    ("big", ofRat f big 1 false), ("bigodd", ofRat f (big + 2) 1 false),
    ("max", infBits f false - 1), ("nmax", infBits f true - 1),
    -- 最小の非正規化数、最大の非正規化数、最小の正規化数
    ("tiny", 1), ("ntiny", sign + 1), ("submax", 2 ^ f.fw - 1), ("minnorm", 2 ^ f.fw),
    ("inf", infBits f false), ("ninf", infBits f true),
    ("nan", nanBits f), ("nnan", sign + nanBits f + 1) ]

/-- 定数の実引数で確かめる組（境界の値の名前） -/
def curated : List (String × String) := [
  ("inf", "inf"), ("inf", "ninf"), ("zero", "inf"), ("inf", "zero"), ("zero", "zero"), ("zero", "nzero"),
  ("nzero", "nzero"), ("nzero", "zero"), ("one", "zero"), ("one", "nzero"), ("none", "zero"),
  ("nan", "one"), ("one", "nan"), ("nan", "nan"), ("nan", "inf"), ("nnan", "zero"),
  ("max", "max"), ("max", "nmax"), ("max", "two"), ("tiny", "half"), ("tiny", "tiny"), ("tiny", "ntiny"),
  ("submax", "tiny"), ("minnorm", "half"), ("minnorm", "tiny"), ("one", "three"), ("tenth", "three"),
  ("big", "one"), ("bigodd", "one"), ("one", "none"), ("one", "one"), ("oneup", "onedown"), ("third", "third") ]

/-- 種から64ビットの疑似乱数を `n` 個作る -/
def rand64 (seed n : Nat) : List Nat :=
  let rs := (randoms seed (2 * n)).toArray
  (List.range n).map fun i => (rs[2 * i]! % 2 ^ 32) * 2 ^ 32 + rs[2 * i + 1]! % 2 ^ 32

/--
種から作る値。

- 指数が 1 に近く、仮数が疑似乱数の値（丸めに当たりやすい）
- 全てのビットが疑似乱数の値
- 非正規化数と、最大に近い値
-/
def randomVals (f : Format) (level : Level) (seed : Nat) : List Nat :=
  let (near, wide, edge) := match level with
    | .quick => (9, 0, 0)
    | .full => (16, 8, 6)
  let rs := (rand64 (seed * 131 + f.width) (near + wide + edge)).toArray
  let frac := fun (r : Nat) => r % 2 ^ f.fw
  let sign := fun (r : Nat) => if (r / 2 ^ 60) % 2 == 1 then signBit f true else 0
  let nearVals := (List.range near).map fun i =>
    let r := rs[i]!
    sign r + (f.bias + i % 5 - 2) * 2 ^ f.fw + frac r
  let wideVals := (List.range wide).map fun i => rs[near + i]! % 2 ^ f.width
  let edgeVals := (List.range edge).map fun i =>
    let r := rs[near + wide + i]!
    -- 偶数番目は非正規化数、奇数番目は最大の指数
    sign r + (if i % 2 == 0 then 0 else (f.expAll - 1) * 2 ^ f.fw) + frac r
  nearVals ++ wideVals ++ edgeVals

/-- 型で検査する値（負の値を入れない型では、符号のビットが立った値を除く） -/
def valuesOf (t : FTy) (level : Level) (seed : Nat) : List Nat :=
  let all := dedup ((specials t.fmt).map (·.2) ++ randomVals t.fmt level seed)
  if t.nonNeg then all.filter (!isNeg t.fmt ·) else all

/-- 値の配列を回して、全ての組を実行時に計算する検査 -/
def loopCase (op : Op) (t : FTy) (vals : List Nat) : ExecCase :=
  let n := vals.length
  let arr := s!"{t.bitsTy}[{n}] xs = [{", ".intercalate (vals.map toString)}];"
  let body :=
    if op.unary then
      [arr, s!"for (int i = 0; i < {n}; i++) \{", s!"    println(\"\{{fname op t}(xs[i])}\");", "}"]
    else
      [arr, s!"for (int i = 0; i < {n}; i++) \{", s!"    for (int j = 0; j < {n}; j++) \{",
        s!"        println(\"\{{fname op t}(xs[i], xs[j])}\");", "    }", "}"]
  let expect :=
    if op.unary then vals.map fun a => lineOf t (describe op t a 0) (apply t.fmt op a 0)
    else vals.flatMap fun a => vals.map fun b => lineOf t (describe op t a b) (apply t.fmt op a b)
  { name := fname op t, decls := helpers t ++ [source op t], body, expect }

/-- 定数の実引数で直接呼ぶ検査 -/
def foldCase (t : FTy) : ExecCase :=
  let sp := specials t.fmt
  let get := fun (n : String) => (sp.lookup n).getD 0
  let usable := fun (b : Nat) => !(t.nonNeg && isNeg t.fmt b)
  let pairs := (curated.map fun (a, b) => (get a, get b)).filter fun (a, b) => usable a && usable b
  let singles := (sp.map (·.2)).filter usable
  let ops := opsOf t
  let calls := ops.flatMap fun op =>
    if op.unary then singles.map fun a => (op, a, 0) else pairs.map fun (a, b) => (op, a, b)
  { name := s!"fold_{t.name}"
    decls := helpers t ++ ops.map (source · t)
    body := calls.map fun (op, a, b) =>
      if op.unary then s!"println(\"\{{fname op t}({a})}\");" else s!"println(\"\{{fname op t}({a}, {b})}\");"
    expect := calls.map fun (op, a, b) => lineOf t (describe op t a b) (apply t.fmt op a b) }

/-- 2進で正確に表せる10進のリテラル（表記、分子、分母、負のゼロかどうか） -/
def literals : List (String × Int × Nat × Bool) := [
  ("0.0", 0, 1, false), ("1.0", 1, 1, false), ("0.5", 1, 2, false), ("1.5", 3, 2, false),
  ("2.25", 9, 4, false), ("0.125", 1, 8, false), ("1024.0", 1024, 1, false), ("3.0", 3, 1, false),
  ("-0.75", -3, 4, false), ("-2.5", -5, 2, false), ("-0.0", 0, 1, true) ]

/-- リテラルで初期化した変数どうしの演算と比較を確かめる検査 -/
def litCase (t : FTy) : ExecCase :=
  let lits := (literals.filter fun (_, num, _, nz) => !(t.nonNeg && (num < 0 || nz))).zipIdx
  let bitsOf := fun (num : Int) (den : Nat) (nz : Bool) => ofRat t.fmt num den nz
  let decls := lits.map fun ((s, _, _, _), i) => s!"{t.name} l{i} = {s};"
  let own := lits.map fun ((s, num, den, nz), i) =>
    (s!"println(\"\{bits_of_{t.name}(l{i})}\");", lineOf t s!"{t.name} のリテラル {s}" (.bits (bitsOf num den nz)))
  -- 隣どうしと、3つ離れた組
  let n := lits.length
  let pairs := (List.range n).flatMap fun i => [(i, (i + 1) % n), (i, (i + 3) % n)]
  let get := fun (i : Nat) => (lits.find? (·.2 == i)).map (·.1)
  let ops := opsOf t
  let arith := pairs.flatMap fun (i, j) =>
    match get i, get j with
    | some (sa, na, da, za), some (sb, nb, db, zb) =>
      let a := bitsOf na da za
      let b := bitsOf nb db zb
      (ops.filter (!·.unary)).map fun op =>
        let what := s!"{t.name} の {sa} {op.symbol} {sb}"
        let stmt := if op.isCmp then s!"println(\"\{l{i} {op.symbol} l{j}}\");"
          else s!"println(\"\{bits_of_{t.name}(l{i} {op.symbol} l{j})}\");"
        (stmt, lineOf t what (apply t.fmt op a b))
    | _, _ => []
  let negs := if ops.any (·.unary) then lits.map fun ((s, num, den, nz), i) =>
      (s!"println(\"\{bits_of_{t.name}(-l{i})}\");", lineOf t s!"{t.name} の -({s})" (.bits (neg t.fmt (bitsOf num den nz))))
    else []
  let all := own ++ arith ++ negs
  { name := s!"lit_{t.name}"
    decls := helpers t
    body := decls ++ all.map (·.1)
    expect := all.map (·.2) }

/-- 型ごとのまとまり -/
def batches (level : Level) (seed : Nat) : List Batch :=
  types.map fun t =>
    let vals := valuesOf t level seed
    { name := t.name
      cases := (opsOf t).map (loopCase · t vals) ++ [foldCase t, litCase t] }

/-- 全てのまとまり -/
def allBatches (level : Level) (seed : Nat) : List Batch :=
  batches level seed ++ [{ name := "bits", cases := rejectCases ++ acceptCases }]

def item : Item :=
  { id := "CM-OP-08"
    minCases := 64
    exec := allBatches }

-- 最低の組み合わせの数は、`quick` の検査の数と同じである
#guard item.minCases == ((allBatches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Op08
