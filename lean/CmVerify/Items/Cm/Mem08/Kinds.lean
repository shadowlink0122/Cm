import CmVerify.Item
import CmVerify.Spec.Int
import CmVerify.Spec.Address.Test

/-!
# CM-MEM-08 の場所の型と値

場所の型ごとに、番号（`0` から `7`）で決まる値と、その出力の書き方を1つの表（`Kind`）にする。

- 1つの検査の中で同時に置く場所には、違う番号の値を入れるので、場所を取り違えると違う値が出る
- 整数の値は、型の幅の上半分のビットが立つ値と、負の値を含む
- Cmでは、番号から値を作る関数（`gen_…`）、値を文字列にする関数（`show_…`）、ポインタ越しに読む関数（`load_…`）、書く関数（`store_…`）を型ごとに宣言する
- 浮動小数は `8` 倍した整数で、ポインタは指す先の値で、集約の型は全ての要素とフィールドで出力する
-/

namespace CmVerify.Items.Cm.Mem08

open CmVerify.Gen
open CmVerify.Spec

/-- 補間の中に式 `e` を書く -/
def hole (e : String) : String := "{" ++ e ++ "}"

/-- 式を1つ補間して返す文 -/
def ret (e : String) : String := s!"return \"{hole e}\";"

/-- 宣言を行の並びから作る（最後の行の `}` は足す） -/
def block (head : String) (body : List String) : String := "\n".intercalate ([head ++ " {"] ++ body.map ("    " ++ ·) ++ ["}"])

/-- 場所の型1つ分の表 -/
structure Kind where
  /-- 検査と補助の関数の名前に使う語 -/
  tag : String
  /-- Cmのソースでの型の名前 -/
  ty : String
  /-- 型の宣言と、値が使う宣言 -/
  uses : List String := []
  /-- `show_…` の本体（仮引数は `v`） -/
  view : List String := [ret "v"]
  /-- 番号の値を書いた式 -/
  expr : Nat → String
  /-- 番号の値の、出力の表記 -/
  shown : Nat → String
  /-- 代入の右辺に `expr` をそのまま書くか（書かない型は、`gen_…` の戻り値を代入する） -/
  direct : Bool := true
  /-- グローバル変数の初期化子の値を、そのまま読むか（今の `cm` で初期化子の値が違う型は、読む前に代入する） -/
  init : Bool := true
  /-- グローバル変数の宣言での型の名前（`Box<int>` は、グローバル変数の宣言に書けないので、別名を使う） -/
  globalTy : String := ty
  /-- 初期化子の値に `as` を付けるか（今の `cm` は、`static` 変数の初期化子の整数の幅を変換しないので、`int` でない整数の型に付ける） -/
  typed : Bool := false
  deriving Inhabited

namespace Kind

/-- 番号の値を、関数の戻り値で作る式 -/
def gen (k : Kind) (n : Nat) : String := s!"gen_{k.tag}({n})"

/-- 代入の右辺に書く式 -/
def rhs (k : Kind) (n : Nat) : String := if k.direct then k.expr n else k.gen n

/-- `static` 変数の初期化子に書く式 -/
def fixed (k : Kind) (n : Nat) : String := if k.typed then s!"({k.expr n}) as {k.ty}" else k.expr n

/-- 検査に要る宣言 -/
def decls (k : Kind) : List String := k.uses ++ [
  block s!"{k.ty} gen_{k.tag}(int k)" ((List.range 7).map (fun i => s!"if (k == {i}) \{ return {k.expr i}; }") ++ [s!"return {k.expr 7};"]),
  block s!"string show_{k.tag}({k.ty} v)" k.view,
  block s!"{k.ty} load_{k.tag}({k.ty}* p)" ["return *p;"],
  block s!"void store_{k.tag}({k.ty}* p, {k.ty} v)" ["*p = v;"]]

end Kind

/-! ## 整数と、その他の1語の型 -/

/-- 番号の値のビット列（黄金比の定数を掛けた値の上位 `w` ビット。番号 `1` は最上位のビットだけ、`2` は最上位のほかの全てのビットが立つ） -/
def pattern (w n : Nat) : Nat :=
  if n == 1 then 2 ^ (w - 1) else if n == 2 then 2 ^ (w - 1) - 1 else (0x9E3779B97F4A7C15 * (n + 1)) % 2 ^ 64 / 2 ^ (64 - w)

/-- 整数の値 -/
def intValue (t : IntTy) (n : Nat) : Int :=
  if t.signed then (BitVec.ofNat t.width (pattern t.width n)).toInt else pattern t.width n

/-- 整数の型の表（`ulong` の値は、10進で書くと `long` の範囲を超えるので、16進で書く） -/
def intKind (name : String) (t : IntTy) : Kind :=
  { tag := name, ty := name, typed := name != "int"
    expr := fun n => if t == .ulong then "0x" ++ String.ofList (Nat.toDigits 16 (pattern 64 n)) else toString (intValue t n)
    shown := fun n => toString (intValue t n) }

def ints : List Kind := [
  intKind "tiny" .tiny, intKind "utiny" .utiny, intKind "short" .short, intKind "ushort" .ushort, intKind "int" .int, intKind "uint" .uint,
  intKind "long" .long, intKind "ulong" .ulong, intKind "isize" .long, intKind "usize" .ulong]

/-- 並びの `n` 番目（無ければ空文字列） -/
def pick (xs : List String) (n : Nat) : String := xs[n]?.getD ""

def boolKind : Kind := { tag := "bool", ty := "bool", expr := fun n => toString (n % 2 == 0), shown := fun n => toString (n % 2 == 0) }

def charKind : Kind :=
  let cs := ["K", "q", "Z", "0", "~", "a", "B", "!"]
  { tag := "char", ty := "char", expr := fun n => s!"'{pick cs n}'", shown := pick cs, init := false }

/-- 浮動小数の値を `8` 倍した整数（`top` は、仮数部に収まる最大の整数） -/
def eighths (top : Nat) (neg : Bool) (n : Nat) : Int :=
  let m : Int := top - n * (top / 9)
  if neg && n % 2 == 1 then -m else m

/-- `8` 倍した整数から、小数のリテラルを作る -/
def eighthLit (m : Int) : String :=
  (if m < 0 then "-" else "") ++ s!"{m.natAbs / 8}." ++ pick ["0", "125", "25", "375", "5", "625", "75", "875"] (m.natAbs % 8)

def floatKind (name : String) (top : Nat) (neg : Bool) : Kind :=
  { tag := name, ty := name
    view := ["double d = v as double;", "d = d * 8.0;", "long n = d as long;", ret "n"]
    expr := fun n => eighthLit (eighths top neg n), shown := fun n => toString (eighths top neg n) }

def floats : List Kind := [
  floatKind "float" (2 ^ 24 - 1) true, floatKind "double" (2 ^ 52 - 1) true, floatKind "ufloat" (2 ^ 24 - 1) false, floatKind "udouble" (2 ^ 52 - 1) false]

def stringKind : Kind :=
  let xs := ["zero", "", "two-long-enough-to-fill-many-bytes", "3", "値4", "five five", "sixth", "!7"]
  { tag := "string", ty := "string", view := ["int n = v.len();", "return \"{n}:{v}\";"]
    expr := fun n => s!"\"{pick xs n}\"", shown := fun n => s!"{(pick xs n).length}:{pick xs n}" }

/-! ## 構造体、配列、enum、ユニオン、ポインタ、スライス -/

private def i32 (n : Nat) : Int := intValue .int n
private def i64 (n : Nat) : Int := intValue .long n
private def i8 (n : Nat) : Int := intValue .tiny n

def ptDecl : String := "struct Pt { int x; int y; }"

def ptKind : Kind :=
  { tag := "pt", ty := "Pt", uses := [ptDecl], view := ["return \"{v.x},{v.y}\";"]
    expr := fun n => "Pt{x: " ++ s!"{i32 n}, y: {n}" ++ "}", shown := fun n => s!"{i32 n},{n}" }

def bigKind : Kind :=
  { tag := "big", ty := "Big", uses := ["struct Big { tiny t; long w; string s; int[2] d; bool b; }"]
    view := ["return \"{v.t},{v.w},{v.s},{v.d[0]},{v.d[1]},{v.b}\";"]
    expr := fun n => "Big{t: " ++ s!"{i8 n}, w: {i64 n}, s: \"s{n}\", d: [{i32 n}, {n}], b: {n % 2 == 1}" ++ "}"
    shown := fun n => s!"{i8 n},{i64 n},s{n},{i32 n},{n},{n % 2 == 1}" }

def boxKind : Kind :=
  { tag := "box", ty := "Box<int>", globalTy := "BoxInt", uses := ["struct Box<T> { T v; T w; }", "typedef BoxInt = Box<int>;"]
    view := ["int a = v.v;", "int b = v.w;", "return \"{a},{b}\";"]
    expr := fun n => "Box<int>{v: " ++ s!"{i32 n}, w: {n}" ++ "}", shown := fun n => s!"{i32 n},{n}" }

def arrKind : Kind :=
  { tag := "arr", ty := "Arr", uses := ["typedef Arr = int[3];"], view := ["return \"{v[0]},{v[1]},{v[2]}\";"]
    expr := fun n => s!"[{i32 n}, {n}, {i32 (n + 1)}]", shown := fun n => s!"{i32 n},{n},{i32 (n + 1)}" }

def rowsKind : Kind :=
  { tag := "rows", ty := "Rows", uses := [ptDecl, "typedef Rows = Pt[2];"], view := ["return \"{v[0].x},{v[0].y},{v[1].x},{v[1].y}\";"]
    expr := fun n => "[Pt{x: " ++ s!"{i32 n}, y: {n}" ++ "}, Pt{x: " ++ s!"{n + 10}, y: {i32 (n + 1)}" ++ "}]"
    shown := fun n => s!"{i32 n},{n},{n + 10},{i32 (n + 1)}" }

def colorKind : Kind :=
  let names := ["Red", "Green", "Blue", "Cyan", "Pink", "Gray", "Gold", "Mint"]
  let vals : List Int := [0, 2147483647, -2147483647, 300, 301, 70000, -1, 7]
  { tag := "color", ty := "Color", view := ["int n = v as int;", ret "n"]
    uses := ["enum Color { " ++ ", ".intercalate ((names.zip vals).map fun (a, b) => s!"{a} = {b}") ++ " }"]
    expr := fun n => s!"Color::{pick names n}", shown := fun n => toString (vals[n]?.getD 0) }

def shapeKind : Kind :=
  { tag := "shape", ty := "Shape", uses := ["enum Shape { Dot, Circle(long), Name(string) }"]
    view := ["match (v) {", "    Shape::Dot => { return \"dot\"; }", "    Shape::Circle(r) => { return \"circle {r}\"; }",
      "    Shape::Name(s) => { return \"name {s}\"; }", "}", "return \"?\";"]
    expr := fun n => if n % 3 == 0 then s!"Shape::Name(\"n{n}\")" else if n % 3 == 1 then s!"Shape::Circle({i64 n})" else "Shape::Dot"
    shown := fun n => if n % 3 == 0 then s!"name n{n}" else if n % 3 == 1 then s!"circle {i64 n}" else "dot" }

def unionKind : Kind :=
  { tag := "union", ty := "Num", uses := ["typedef Num = long | string;"]
    view := ["if (v is long) {", "    long n = v as long;", "    return \"long {n}\";", "}", "string s = v as string;", "return \"string {s}\";"]
    expr := fun n => if n % 2 == 0 then s!"({i64 (n + 3)} as long) as Num" else s!"\"u{n}\" as Num"
    shown := fun n => if n % 2 == 0 then s!"long {i64 (n + 3)}" else s!"string u{n}" }

def refKind : Kind :=
  { tag := "ref", ty := "int*", uses := ["int[8] ref_cells = [" ++ ", ".intercalate ((List.range 8).map fun n => toString (i32 n)) ++ "];"]
    view := ["int n = *v;", ret "n"], expr := fun n => s!"&ref_cells[{n}]", shown := fun n => toString (i32 n) }

def ptRefKind : Kind :=
  { tag := "ptref", ty := "PtRef"
    uses := [ptDecl, "typedef PtRef = Pt*;", "Pt[8] pt_cells = [" ++ ", ".intercalate ((List.range 8).map ptKind.expr) ++ "];"]
    view := ["return \"{v->x},{v->y}\";"], expr := fun n => s!"&pt_cells[{n}]", shown := ptKind.shown }

def sliceKind : Kind :=
  { tag := "slice", ty := "Sl", uses := ["typedef Sl = long[];"], direct := false
    view := ["string s = \"{v.len()}\";", "for (int i = 0; i < v.len(); i++) { long e = v[i]; s = s + \",{e}\"; }", "return s;"]
    expr := fun n => "[" ++ ", ".intercalate ((List.range (n % 4 + 1)).map fun i => toString (i64 ((n + i) % 8))) ++ "]"
    shown := fun n => ",".intercalate (toString (n % 4 + 1) :: (List.range (n % 4 + 1)).map fun i => toString (i64 ((n + i) % 8))) }

/-- 全ての場所の型 -/
def kinds : List Kind :=
  ints ++ [boolKind, charKind] ++ floats ++
    [stringKind, ptKind, bigKind, boxKind, arrKind, rowsKind, colorKind, shapeKind, unionKind, refKind, ptRefKind, sliceKind]

-- `bool` のほかの型では、8つの値の表記が全て違う（`shape` の中身の無いバリアントだけは、`2` と `5` が同じになる）
#guard kinds.all fun k => (dedup ((List.range 8).map k.shown)).length == if k.tag == "bool" then 2 else if k.tag == "shape" then 7 else 8
-- 整数の値は、幅の上位のビットまで使う
#guard (List.range 8).map (intValue .tiny) == [-98, -128, 127, 120, 23, -75, 83, -15]
#guard (List.range 3).map (intValue .long) == [-7046029254386353131, -9223372036854775808, 9223372036854775807]
#guard eighthLit (-13) == "-1.625"

end CmVerify.Items.Cm.Mem08
