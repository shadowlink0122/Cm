import CmVerify.Items.Cm.Gen07.Base

/-!
# CM-GEN-07 の、定数マクロの値の検査

全てのスカラの型の定数マクロを、初期化子の2通りの書き方で宣言し、いろいろな場所で読む。

検査の名前は `value_<場所>_<型>_<書き方>` で、1つの検査が、その型の全ての値（両端の値を含む）を読む。

- `shown`、`inferred`: 補間に直接書く、`auto` の変数へ入れる（どちらも、マクロの型が表記を決める）
- `local`、`assigned`、`static`、`global`、`constant`: 変数の初期化子と代入
- `argument`、`returned`、`generic`、`lambda`: 関数の境界（`generic` は、マクロの型が型引数になる）
- `field`、`element`、`pushed`、`payload`: 構造体のフィールド、固定長配列とスライスの要素、`Option` のペイロード
- `pointer`: マクロのアドレスを取り、その先を読む
- `converted`、`size`: 別の型への `as`、`__sizeof__`
-/

namespace CmVerify.Items.Cm.Gen07

open CmVerify.Gen
open CmVerify.Gen.Constant
open CmVerify.Spec
open CmVerify.Spec.Constant

/-- マクロを読む場所 -/
structure Spot where
  name : String
  /-- この型を扱うかどうか -/
  takes : Ty → Bool := fun _ => true
  /-- 型ごとの宣言 -/
  decls : String → List String := fun _ => []
  /-- 型の名前、マクロの名前、番号から、値ごとの宣言と、文と、値を読む式を作る -/
  code : String → String → Nat → List String × List String × String := fun _ m _ => ([], [], m)
  deriving Inhabited

/-- 型の、代入する前の値 -/
def zeroOf : String → String
  | "bool" => "false"
  | "char" => "0 as char"
  | t => if ["float", "double", "ufloat", "udouble"].contains t then s!"0.0 as {t}" else s!"0 as {t}"

def spots : List Spot := [
  { name := "shown", takes := fun t => match t with | .flt _ => false | _ => true, code := fun _ m _ => ([], [], m) },
  { name := "inferred", code := fun _ m i => ([], [s!"auto x{i} = {m};"], s!"x{i}") },
  { name := "local", code := fun t m i => ([], [s!"{t} x{i} = {m};"], s!"x{i}") },
  { name := "assigned", code := fun t m i => ([], [s!"{t} x{i} = {zeroOf t};", s!"x{i} = {m};"], s!"x{i}") },
  { name := "static", code := fun t m i => ([], [s!"static {t} x{i} = {m};"], s!"x{i}") },
  { name := "global", code := fun t m _ => ([s!"{t} g_{m} = {m};"], [], s!"g_{m}") },
  { name := "constant", code := fun t m _ => ([s!"const {t} k_{m} = {m};"], [], s!"k_{m}") },
  { name := "argument", decls := fun t => [s!"{t} same_{t}({t} v) \{ return v; }"], code := fun t m i => ([], [s!"{t} x{i} = same_{t}({m});"], s!"x{i}") },
  { name := "returned", code := fun t m i => ([s!"{t} get_{m}() \{ return {m}; }"], [s!"{t} x{i} = get_{m}();"], s!"x{i}") },
  { name := "generic", decls := fun _ => ["<T> T keep(T v) { return v; }"], code := fun _ m i => ([], [s!"auto x{i} = keep({m});"], s!"x{i}") },
  { name := "lambda", code := fun t m i => ([], [s!"{t}*() f{i} = () => {m};", s!"{t} x{i} = f{i}();"], s!"x{i}") },
  { name := "field", decls := fun t => [s!"struct Pair_{t} \{ {t} a; {t} b; }"], code := fun t m i => ([], [s!"Pair_{t} x{i} = Pair_{t}\{a: {m}, b: {m}};"], s!"x{i}.b") },
  { name := "element", code := fun t m i => ([], [s!"{t}[2] x{i} = [{m}, {m}];"], s!"x{i}[1]") },
  { name := "pushed", code := fun t m i => ([], [s!"{t}[] x{i} = [];", s!"x{i}.push({m});"], s!"x{i}[0]") },
  { name := "payload", code := fun t m i => ([], [s!"Option<{t}> o{i} = Option::Some({m});", s!"{t} x{i} = o{i}.unwrap();"], s!"x{i}") },
  { name := "pointer", code := fun t m i => ([], [s!"{t}* p{i} = &{m};", s!"{t} x{i} = *p{i};"], s!"x{i}") } ]

/-- 1つの場所で、型の全ての値を読む検査 -/
def Spot.case (s : Spot) (t : Ty) (f : Form) : ExecCase :=
  let vs := (valuesOf t).zipIdx
  let made := vs.map fun (e, i) => (e, s.code t.name (macroName f e) i)
  { name := s!"value_{s.name}_{t.name}_{f.tag}"
    decls := vs.map (fun (e, _) => macroDecl f e) ++ s.decls t.name ++ helpers t ++ made.flatMap (·.2.1)
    body := made.flatMap (·.2.2.1) ++ made.map fun (_, _, _, r) => printOf t r
    expect := vs.map fun (e, _) => lineFor t e }

/-- 変換の先の型（元の型より広い型と、狭い型） -/
def convertsTo : Ty → List Ty
  | .int .char => [.int .int, .int .ulong]
  | .int _ => [.int .long, .int .ulong, .int .tiny, .flt .double]
  | .bool => [.int .int, .int .long]
  | .flt .double => [.flt .float, .int .int]
  | .flt _ => [.flt .double, .int .int]

/-- 別の型への `as` の検査 -/
def convertedCase (t : Ty) (f : Form) : ExecCase :=
  let vs := (valuesOf t).flatMap fun e => (convertsTo t).map fun d => (d, e, Expr.cast d e)
  let vs := vs.filter fun (_, _, e) => eval [] e != .unspec
  { name := s!"value_converted_{t.name}_{f.tag}"
    decls := (valuesOf t).map (macroDecl f) ++ dedup (vs.flatMap fun (d, _, _) => helpers d)
    body := vs.zipIdx.map (fun ((d, e, _), i) => s!"{d.name} x{i} = {macroName f e} as {d.name};") ++ vs.zipIdx.map fun ((d, _, _), i) => printOf d s!"x{i}"
    expect := vs.map fun (d, _, e) => lineFor d e }

/-- 型の大きさ（バイト数） -/
def bytesOf : Ty → Nat
  | .int t => t.width / 8
  | .bool => 1
  | .flt t => t.fmt.width / 8

/-- `__sizeof__` の検査 -/
def sizeCase (t : Ty) (f : Form) : ExecCase :=
  let e := (valuesOf t).getLastD (.bool true)
  { name := s!"value_size_{t.name}_{f.tag}"
    decls := [macroDecl f e]
    body := [s!"println(\"\{__sizeof__({macroName f e})}\");"]
    expect := [.exact (toString (bytesOf t)) s!"{t.name} の大きさ"] }

def valueCases : List ExecCase :=
  (spots.flatMap fun s => Form.all.flatMap fun f => (types.filter s.takes).map (s.case · f)) ++
  (Form.all.flatMap fun f => types.map (convertedCase · f)) ++ (Form.all.flatMap fun f => types.map (sizeCase · f))

#guard ((spots.getD 2 default).case (.int .tiny) .bare).body.take 3 == ["tiny x0 = B_tiny_m128;", "tiny x1 = B_tiny_m1;", "tiny x2 = B_tiny_0;"]
#guard (convertedCase (.int .utiny) .made).expect.map (·.text) ==
  ["0", "0", "0", "0", "7", "7", "7", "4619567317775286272", "128", "128", "-128", "4638707616191610880", "255", "255", "-1", "4643176031446892544"]
#guard valueCases.all fun c => c.expect.all fun l => !l.isUnspec

end CmVerify.Items.Cm.Gen07
