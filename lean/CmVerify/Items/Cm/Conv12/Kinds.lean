import CmVerify.Items.Cm.Conv12.Base

/-!
# CM-CONV-12 の、仮引数の型ごとの検査

仮引数の型を変えたコンストラクタへ、同じ型の値を渡し、仮引数に届いた値を確かめる。

- 構造体 `Kd_<型>` は、フィールド `pre`、`v`、`post` を持ち、コンストラクタ `self(int a0, <型> a1, int a2)` が、3つの仮引数を順にフィールドへ入れる
- 確かめたい型の仮引数を、`int` の仮引数で挟む（前後の実引数と入れ替わる誤りと、隣の実引数を壊す誤りを見つけるため）
- 3つの実引数は、全て違う値にする

仮引数の型は、次の21個である。

- 整数の8つの型（それぞれの型の最小値と最大値を渡す）
- `bool`、`char`
- 浮動小数の4つの型
- `string`
- 構造体、固定長の配列、スライス、ポインタ、値enum、ペイロード付きenum

検査は次のとおりである。

- `kind_<型>_<形>_var`: 仮引数と同じ型の変数を実引数にする形（宣言の形、初期化子の形、`auto` の形）
- `kind_<型>_decl_lit`: 実引数へ、仮引数の型に適合するリテラルなどの式を直接書く形
- `kind_<型>_decl_run`: 関数の仮引数で受けた値を、そのまま実引数にする形
- `widen_<実引数の型>_<仮引数の型>_decl` と `widen_<実引数の型>_<仮引数の型>_run`: `docs/design/CANONICAL_SPEC.md` の10.3節の表の「拡大（値を保存）」の行に書かれた組の実引数

浮動小数の値は、4分の1の倍数だけを使い、`((v as double) * 4.0) as long` で整数にしてから出力する（浮動小数を文字列にするときの桁の選び方は、規定されていないため）。
-/

namespace CmVerify.Items.Cm.Conv12

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Construct
open CmVerify.Spec.Float (FloatTy)

/-- 実引数にする値 -/
structure Val where
  /-- Cmの式 -/
  expr : String
  /-- 出力に現れる文字列 -/
  shown : String
  deriving Repr

/-- 仮引数の型の種類 -/
structure Kind where
  /-- 検査と構造体の名前に使う名前 -/
  name : String
  /-- Cmの型 -/
  ty : String
  /-- 意味論の定義での型 -/
  spec : Ty
  /-- 型の宣言 -/
  decls : List String := []
  /-- 値を作る前に置く文 -/
  setup : List String := []
  /-- 変数に入れてから渡す値 -/
  vals : List Val
  /-- 実引数へ直接書く式（仮引数の型に適合するリテラルなど） -/
  lits : List Val := []
  /-- 式 `e` の値を出力するための、前に置く文と、出力の文字列に書く部分（`sfx` は、文が宣言する変数の名前に付ける） -/
  render : String → String → List String × List String

/-- 整数の値を、Cmの式に書く（`int` と `long` の最小値は、リテラルに書けないので、引き算で書く） -/
def intExpr (v : Int) : String :=
  if v > 9223372036854775807 then
    "0x" ++ String.ofList ((Nat.toDigits 16 v.toNat).map Char.toUpper)
  else if v == -2147483648 || v == -9223372036854775808 then s!"-{-(v + 1)} - 1"
  else toString v

/-- 整数の型の種類（値は、最小値と最大値。符号なしの型は、最大値と `1`） -/
def intKind (t : IntTy) (lits : List Nat) : Kind :=
  let shownOf := fun (v : Int) => CmVerify.Spec.Int.format t.signed (BitVec.ofInt t.width v)
  { name := t.name
    ty := t.name
    spec := .int t
    vals := (if t.signed then [t.minVal, t.maxVal] else [t.maxVal, 1]).map fun v =>
      { expr := intExpr v, shown := shownOf v }
    lits := lits.map fun (v : Nat) => { expr := intExpr (v : Int), shown := shownOf (v : Int) }
    render := fun e _ => ([], [hole e]) }

/-- 整数の型ごとの、実引数へ直接書くリテラル（仮引数の型に適合する値） -/
def intLits : List (IntTy × List Nat) := [
  (.tiny, [100]), (.utiny, [200]), (.short, [5]), (.ushort, [60000]),
  (.int, [7]), (.uint, [7, 4000000000]), (.long, [5, 9000000000]), (.ulong, [0xFFFFFFFFFFFFFFFF]) ]

/-- 4分の1の倍数 `q / 4` を表す、小数のリテラル -/
def quarterLit (q : Int) : String :=
  let n := q.natAbs
  let frac := match n % 4 with
    | 0 => "0"
    | 1 => "25"
    | 2 => "5"
    | _ => "75"
  (if q < 0 then "-" else "") ++ s!"{n / 4}.{frac}"

/-- 型 `t` のビット列 `bits` の値を、`((v as double) * 4.0) as long` で整数にした値（意味論の定義で求める） -/
def quartersOfBits (t : FloatTy) (bits : Nat) : Res Int :=
  let wide := CmVerify.Spec.Float.castFloat t .double bits
  let four := CmVerify.Spec.Float.ofRat CmVerify.Spec.Float.binary64 4 1 false
  let scaled := CmVerify.Spec.Float.mul CmVerify.Spec.Float.binary64 wide.val four
  let r := CmVerify.Spec.Float.castToInt .double .long scaled
  { panic := false, unspec := wide.unspec || r.unspec, val := r.val }

/-- 型 `t` の値 `q / 4` のビット列 -/
def quarterBits (t : FloatTy) (q : Int) : Nat := CmVerify.Spec.Float.ofRat t.fmt q 4 false

/-- 浮動小数の値を整数にして出力するための文と、出力の文字列に書く部分 -/
def floatRender (e sfx : String) : List String × List String :=
  ([s!"long quarters{sfx} = (({e} as double) * 4.0) as long;"], [hole s!"quarters{sfx}"])

/-- 浮動小数の型の種類（値は、4分の1の倍数 `q / 4`） -/
def floatKind (t : FloatTy) (qs : List Int) : Kind :=
  let valOf := fun (q : Int) => ({ expr := quarterLit q, shown := toString (quartersOfBits t (quarterBits t q)).val } : Val)
  { name := t.name
    ty := t.name
    spec := .float t
    vals := qs.map valOf
    lits := (qs.filter (· ≥ 0)).map valOf
    render := floatRender }

/-- 浮動小数の型ごとの値（4分の1を単位にした数） -/
def floatQuarters : List (FloatTy × List Int) := [
  (.float, [10, -3, 4097]), (.double, [10, -3, 4194305]), (.ufloat, [14, 1]), (.udouble, [19, 1]) ]

/-- 整数と浮動小数のほかの種類 -/
def otherKinds : List Kind := [
  { name := "bool", ty := "bool", spec := .bool
    vals := [{ expr := "true", shown := "true" }, { expr := "false", shown := "false" }]
    lits := [{ expr := "true", shown := "true" }, { expr := "false", shown := "false" }]
    render := fun e _ => ([], [hole e]) },
  { name := "char", ty := "char", spec := .int .char
    vals := [{ expr := "'q'", shown := "q" }, { expr := "'A'", shown := "A" }]
    lits := [{ expr := "'q'", shown := "q" }, { expr := "'A'", shown := "A" }]
    render := fun e _ => ([], [hole e]) },
  { name := "string", ty := "string", spec := .string
    vals := [{ expr := "\"hello\"", shown := "[hello]" }, { expr := "\"\"", shown := "[]" }, { expr := "\"a b\"", shown := "[a b]" }]
    lits := [{ expr := "\"hello\"", shown := "[hello]" }, { expr := "\"\"", shown := "[]" }, { expr := "\"a b\"", shown := "[a b]" }]
    render := fun e _ => ([], ["[" ++ hole e ++ "]"]) },
  { name := "struct", ty := "Pt", spec := .record "Pt"
    decls := ["struct Pt { int x; int y; }"]
    vals := [{ expr := "Pt{x: 3, y: -4}", shown := "3 -4" }]
    lits := [{ expr := "Pt{x: 3, y: -4}", shown := "3 -4" }]
    render := fun e _ => ([], [hole s!"{e}.x", hole s!"{e}.y"]) },
  { name := "array", ty := "int[3]", spec := .other "int[3]"
    vals := [{ expr := "[7, 8, 9]", shown := "7 8 9" }]
    lits := [{ expr := "[7, 8, 9]", shown := "7 8 9" }]
    render := fun e _ => ([], [hole s!"{e}[0]", hole s!"{e}[1]", hole s!"{e}[2]"]) },
  { name := "slice", ty := "int[]", spec := .other "int[]"
    vals := [{ expr := "[4, 5, 6, 7]", shown := "4 4 5 6 7" }]
    render := fun e _ => ([], [hole s!"{e}.len()", hole s!"{e}[0]", hole s!"{e}[1]", hole s!"{e}[2]", hole s!"{e}[3]"]) },
  { name := "pointer", ty := "int*", spec := .other "int*"
    setup := ["int target = 77;"]
    vals := [{ expr := "&target", shown := "77" }]
    lits := [{ expr := "&target", shown := "77" }]
    render := fun e sfx => ([s!"int* held{sfx} = {e};"], [hole s!"*held{sfx}"]) },
  { name := "enum", ty := "Color", spec := .other "Color"
    decls := ["enum Color { Red = 3, Green = 5, Blue = 9 }"]
    vals := [{ expr := "Color::Green", shown := "false true false" }, { expr := "Color::Blue", shown := "false false true" }]
    lits := [{ expr := "Color::Green", shown := "false true false" }, { expr := "Color::Blue", shown := "false false true" }]
    render := fun e _ => ([], [hole s!"{e} == Color::Red", hole s!"{e} == Color::Green", hole s!"{e} == Color::Blue"]) },
  { name := "tagged", ty := "Figure", spec := .tagged "Figure"
    decls := ["enum Figure { Circle(int), Empty }"]
    vals := [{ expr := "Figure::Circle(12)", shown := "12" }, { expr := "Figure::Empty", shown := "-1" }]
    lits := [{ expr := "Figure::Circle(12)", shown := "12" }, { expr := "Figure::Empty", shown := "-1" }]
    render := fun e sfx => (
      [ s!"Figure got{sfx} = {e};",
        s!"int inside{sfx} = match (got{sfx}) \{ Figure::Circle(r{sfx}) => r{sfx}, Figure::Empty => -1 };" ],
      [hole s!"inside{sfx}"]) } ]

/-- 整数の型の種類 -/
def intKinds : List Kind := intLits.map fun (t, ls) => intKind t ls

/-- 浮動小数の型の種類 -/
def floatKinds : List Kind := floatQuarters.map fun (t, qs) => floatKind t qs

/-- 名前で種類を引く -/
def kindOf (name : String) : Option Kind := (intKinds ++ floatKinds ++ otherKinds).find? (·.name == name)

namespace Kind

/-- 構造体の名前 -/
def struct (k : Kind) : String := s!"Kd_{k.name}"

/-- 型の宣言と、構造体と、コンストラクタの宣言 -/
def allDecls (k : Kind) : List String := k.decls ++ [
  s!"struct {k.struct} \{ int pre; {k.ty} v; int post; }",
  s!"impl {k.struct} \{ self(int a0, {k.ty} a1, int a2) \{ self.pre = a0; self.v = a1; self.post = a2; } }" ]

/-- 意味論の定義に渡す、コンストラクタの一覧 -/
def ctors (k : Kind) : Ctors := [[.int .int, k.spec, .int .int]]

/-- 変数 `x` の3つのフィールドを、1行に出力する文 -/
def showStmts (k : Kind) (x sfx : String) : List String :=
  let (pre, pieces) := k.render s!"{x}.v" sfx
  pre ++ ["println(\"" ++ " ".intercalate ([hole s!"{x}.pre"] ++ pieces ++ [hole s!"{x}.post"]) ++ "\");"]

/-- 期待する行 -/
def line (pre : Nat) (v : Val) (post : Nat) (what : String) : Line :=
  Line.exact s!"{pre} {v.shown} {post}" what

end Kind

/-- 仮引数と同じ型の変数を実引数にする検査 -/
def varCase (k : Kind) (f : Form) : ExecCase :=
  { name := s!"kind_{k.name}_{f.name}_var"
    decls := k.allDecls
    body := k.setup ++ k.vals.zipIdx.flatMap fun (v, i) =>
      [ s!"{k.ty} src{i} = {v.expr};",
        f.stmt k.struct s!"x{i}" [toString (101 + i), s!"src{i}", toString (201 + i)] ] ++
      k.showStmts s!"x{i}" (toString i)
    expect := k.vals.zipIdx.map fun (v, i) =>
      Kind.line (101 + i) v (201 + i) s!"{k.ty} の変数（{v.expr}）を渡したときの pre、v、post" }

/-- 実引数へ、式を直接書く検査（直接書く式が無い種類は `none`） -/
def directCase (k : Kind) : Option ExecCase :=
  if k.lits.isEmpty then none
  else some
    { name := s!"kind_{k.name}_decl_lit"
      decls := k.allDecls
      body := k.setup ++ k.lits.zipIdx.flatMap fun (v, i) =>
        [Form.decl.stmt k.struct s!"x{i}" [toString (111 + i), v.expr, toString (211 + i)]] ++
        k.showStmts s!"x{i}" (toString i)
      expect := k.lits.zipIdx.map fun (v, i) =>
        Kind.line (111 + i) v (211 + i) s!"{k.ty} の仮引数へ {v.expr} を直接書いたときの pre、v、post" }

/-- 関数の仮引数で受けた値を、そのまま実引数にする検査 -/
def viaCase (k : Kind) : ExecCase :=
  let fn := s!"kd_{k.name}_via"
  let inner := [Form.decl.stmt k.struct "x" ["a0", "a1", "a2"]] ++ k.showStmts "x" ""
  { name := s!"kind_{k.name}_decl_run"
    decls := k.allDecls ++ [s!"void {fn}(int a0, {k.ty} a1, int a2) \{ {" ".intercalate inner} }"]
    body := k.setup ++ k.vals.zipIdx.flatMap fun (v, i) =>
      [s!"{k.ty} src{i} = {v.expr};", s!"{fn}({121 + i}, src{i}, {221 + i});"]
    expect := k.vals.zipIdx.map fun (v, i) =>
      Kind.line (121 + i) v (221 + i) s!"{k.ty} の値（{v.expr}）を関数の仮引数で受けて渡したときの pre、v、post" }

/-- 1つの種類の検査 -/
def kindCasesOf (k : Kind) : List ExecCase :=
  Form.all.map (varCase k) ++ (directCase k).toList ++ [viaCase k]

/-- 「拡大（値を保存）」の行の組（実引数の型、意味論の定義での型、仮引数の種類の名前、値） -/
structure Widening where
  /-- 実引数のCmの型 -/
  src : String
  /-- 実引数の、意味論の定義での型 -/
  srcSpec : Ty
  /-- 仮引数の種類 -/
  dst : Kind
  /-- 実引数の値（Cmの式と、仮引数に届いた値を出力したときの文字列） -/
  vals : List Val

/-- 整数から整数への「拡大」の組 -/
def widenInts (s d : IntTy) (vs : List Int) : Option Widening :=
  (kindOf d.name).map fun k =>
    { src := s.name, srcSpec := .int s, dst := k
      vals := vs.map fun v =>
        { expr := intExpr v
          shown := CmVerify.Spec.Int.format d.signed (BitVec.ofInt d.width (widenInt s d v)) } }

/-- `int` から浮動小数への「拡大」の組 -/
def widenIntFloat (d : FloatTy) (vs : List Int) : Option Widening :=
  (kindOf d.name).map fun k =>
    { src := "int", srcSpec := .int .int, dst := k
      vals := vs.map fun v =>
        { expr := intExpr v
          shown := toString (quartersOfBits d (CmVerify.Spec.Float.castFromInt .int d v).val).val } }

/-- `float` から `double` への「拡大」の組（値は、4分の1を単位にした数） -/
def widenFloats (qs : List Int) : Option Widening :=
  (kindOf "double").map fun k =>
    { src := "float", srcSpec := .float .float, dst := k
      vals := qs.map fun q =>
        { expr := quarterLit q
          shown := toString (quartersOfBits .double (CmVerify.Spec.Float.castFloat .float .double (quarterBits .float q)).val).val } }

/-- 10.3節の表の「拡大（値を保存）」の行に書かれた6つの組 -/
def widenings : List Widening :=
  [ widenInts .int .long [IntTy.int.minVal, IntTy.int.maxVal],
    widenInts .short .int [IntTy.short.minVal, IntTy.short.maxVal],
    widenInts .uint .long [IntTy.uint.maxVal, 3000000000],
    widenIntFloat .float [16777216, -3],
    widenIntFloat .double [IntTy.int.maxVal, IntTy.int.minVal],
    widenFloats [10, -3] ].filterMap id

/-- 「拡大」の組の、変数を実引数にする検査 -/
def widenVarCase (w : Widening) : ExecCase :=
  let k := w.dst
  { name := s!"widen_{w.src}_{k.name}_decl"
    decls := k.allDecls
    body := w.vals.zipIdx.flatMap fun (v, i) =>
      [ s!"{w.src} src{i} = {v.expr};",
        Form.decl.stmt k.struct s!"x{i}" [toString (131 + i), s!"src{i}", toString (231 + i)] ] ++
      k.showStmts s!"x{i}" (toString i)
    expect := w.vals.zipIdx.map fun (v, i) =>
      Kind.line (131 + i) v (231 + i) s!"{k.ty} の仮引数へ {w.src} の変数（{v.expr}）を渡したときの pre、v、post" }

/-- 「拡大」の組の、関数の仮引数で受けた値を実引数にする検査 -/
def widenViaCase (w : Widening) : ExecCase :=
  let k := w.dst
  let fn := s!"wd_{w.src}_{k.name}_via"
  let inner := [Form.decl.stmt k.struct "x" ["a0", "a1", "a2"]] ++ k.showStmts "x" ""
  { name := s!"widen_{w.src}_{k.name}_run"
    decls := k.allDecls ++ [s!"void {fn}(int a0, {w.src} a1, int a2) \{ {" ".intercalate inner} }"]
    body := w.vals.zipIdx.flatMap fun (v, i) =>
      [s!"{w.src} src{i} = {v.expr};", s!"{fn}({141 + i}, src{i}, {241 + i});"]
    expect := w.vals.zipIdx.map fun (v, i) =>
      Kind.line (141 + i) v (241 + i) s!"{k.ty} の仮引数へ {w.src} の値（{v.expr}）を関数の仮引数で受けて渡したときの pre、v、post" }

/-- 「拡大」の組の検査 -/
def widenCases : List ExecCase := widenings.flatMap fun w => [widenVarCase w, widenViaCase w]

-- 整数の値の書き方
#guard intExpr (-128) == "-128" && intExpr 4294967295 == "4294967295"
#guard intExpr (-2147483648) == "-2147483647 - 1" && intExpr (-9223372036854775808) == "-9223372036854775807 - 1"
#guard intExpr 18446744073709551615 == "0xFFFFFFFFFFFFFFFF" && intExpr 9223372036854775807 == "9223372036854775807"
-- 小数のリテラルの書き方
#guard quarterLit 10 == "2.5" && quarterLit (-3) == "-0.75" && quarterLit 4097 == "1024.25" && quarterLit 1 == "0.25" && quarterLit 8 == "2.0"
-- 浮動小数の値は、どれも型で正確に表せて、4倍して整数にすると、元の数になる
#guard floatQuarters.all fun (t, qs) => qs.all fun q =>
  let r := quartersOfBits t (quarterBits t q)
  !r.unspec && r.val == q
-- 符号なしの浮動小数の型には、負の値を使わない
#guard floatQuarters.all fun (t, qs) => !t.nonNeg || qs.all (· ≥ 0)
-- 直接書く整数のリテラルは、仮引数の型に適合するリテラルである
#guard intLits.all fun (t, ls) => ls.all fun v => intLitTy (.int t) v == some (.int t)
-- 10.3節が例に挙げた値を含む（`short s = 5;`、`uint u = 7;`、`ulong u = 0xFFFFFFFFFFFFFFFF;`）
#guard intLits.contains (.short, [5]) && (intLits.lookup .uint).any (·.contains 7) && intLits.contains (.ulong, [0xFFFFFFFFFFFFFFFF])
-- 直接書く小数のリテラルは、仮引数の型の値として扱う
#guard floatQuarters.all fun (t, _) => floatLitTy (.float t) == .float t
-- 種類は21個で、名前は重ならない
#guard (intKinds ++ floatKinds ++ otherKinds).length == 21
#guard (dedup ((intKinds ++ floatKinds ++ otherKinds).map (·.name))).length == 21
-- 同じ型の実引数は、意味論の定義で、ただ1つのコンストラクタを呼ぶ
#guard (intKinds ++ floatKinds ++ otherKinds).all fun k =>
  Construct.call k.ctors [.int .int, k.spec, .int .int] == some (.calls 0)
-- 整数の種類の値は、型の最小値と最大値を含む（符号なしの型は最大値）
#guard (intKind .long []).vals.map (·.shown) == ["-9223372036854775808", "9223372036854775807"]
#guard (intKind .ulong []).vals.map (·.shown) == ["18446744073709551615", "1"]
#guard (intKind .tiny []).vals.map (·.expr) == ["-128", "127"]
-- 「拡大」の組は6つで、意味論の定義で「拡大」になり、仮引数に届く値は実引数の値と同じである
#guard widenings.length == 6
#guard widenings.all fun w => fit w.dst.spec w.srcSpec == some .widen
#guard widenings.all fun w => Construct.call w.dst.ctors [.int .int, w.srcSpec, .int .int] == some (.calls 0)
#guard (widenings.map fun w => (w.src, w.dst.name, w.vals.map (·.shown))) == [
  ("int", "long", ["-2147483648", "2147483647"]),
  ("short", "int", ["-32768", "32767"]),
  ("uint", "long", ["4294967295", "3000000000"]),
  ("int", "float", ["67108864", "-12"]),
  ("int", "double", ["8589934588", "-8589934592"]),
  ("float", "double", ["10", "-3"]) ]
-- 生成するソースの例
#guard (kindOf "long").map (·.allDecls) == some [
  "struct Kd_long { int pre; long v; int post; }",
  "impl Kd_long { self(int a0, long a1, int a2) { self.pre = a0; self.v = a1; self.post = a2; } }" ]
#guard (kindOf "float").map (fun k => (varCase k .decl).body.take 4) == some [
  "float src0 = 2.5;",
  "Kd_float x0(101, src0, 201);",
  "long quarters0 = ((x0.v as double) * 4.0) as long;",
  "println(\"{x0.pre} {quarters0} {x0.post}\");" ]
-- ポインタの種類は、フィールドのポインタを変数へ写してから、指す先を読む（単項の `*` とフィールドの参照を、1つの式に並べない）
#guard (kindOf "pointer").map (fun k => (varCase k .decl).body) == some [
  "int target = 77;",
  "int* src0 = &target;",
  "Kd_pointer x0(101, src0, 201);",
  "int* held0 = x0.v;",
  "println(\"{x0.pre} {*held0} {x0.post}\");" ]
#guard (kindOf "tagged").map (fun k => (viaCase k).decls.getLast?) == some (some
  "void kd_tagged_via(int a0, Figure a1, int a2) { Kd_tagged x(a0, a1, a2); Figure got = x.v; int inside = match (got) { Figure::Circle(r) => r, Figure::Empty => -1 }; println(\"{x.pre} {inside} {x.post}\"); }")

end CmVerify.Items.Cm.Conv12
