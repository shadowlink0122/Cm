import CmVerify.Gen.Generic.Build
import CmVerify.Spec.Derive

/-!
# CM-GEN-06 の、フィールドの型の表と、自動実装の結果を1つずつ確かめる検査

フィールドの型ごとに、`struct Rec_<型> { tiny a; <型> f; long b; }` の形の構造体に、対応する全てのインターフェースを自動実装する。
同じ検査を、ジェネリック構造体（`struct EqBox<T> { tiny a; T f; long b; }`）の特殊化でも行う。

- `eq_`、`ne_`、`lt_`、`le_`、`gt_`、`ge_`: 表の値の全ての組と、前後のフィールドだけが違う組の、比較の結果
- `hash_`、`debug_`、`display_`: 表の値ごとの、`hash()`、`debug()`、`toString()` の結果

比べる2つの値は、いつも別々に作る（文字列とスライスは、違うバッファになる）。
値は、番号を受け取る関数の戻り値で作るので、実行時に決まる。
-/

namespace CmVerify.Items.Cm.Gen06

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec
open CmVerify.Spec.Derive (Trait FieldTy Value derivable)

/-- フィールドの型1つ分の表 -/
structure Field where
  /-- 検査と宣言の名前に使う語 -/
  tag : String
  ty : String
  /-- 「フィールド型の対応範囲」の表の行 -/
  row : FieldTy
  uses : List String := []
  /-- Cmの式と値（順序の定まる型は、小さい値から並べる） -/
  values : List (String × Value)
  /-- フィールドの構造体が `hash()` を持つかどうか（`string` を含む構造体は、`Hash` を自動実装できない） -/
  hashable : Bool := true
  deriving Inhabited

namespace Field

/-- このフィールドを持つ構造体に、自動実装できるインターフェース -/
def supports (f : Field) (t : Trait) : Bool := derivable t f.row && (t != .hash || f.hashable)

end Field

/-! ## 型の表 -/

/-- 整数の値は、幅の端と、下位の8、16、32ビットが同じになる値にする（狭い幅や、違う符号で比べる誤りを見つける） -/
def integers : List Field :=
  let values : List (String × IntTy × List Int) := [
    ("tiny", .tiny, [-128, -1, 0, 127]), ("utiny", .utiny, [0, 1, 128, 255]),
    ("short", .short, [-32768, -256, 0, 32767]), ("ushort", .ushort, [0, 256, 32768, 65535]),
    ("int", .int, [-2147483648, -65536, 0, 2147483647]), ("uint", .uint, [0, 65536, 2147483648, 4294967295]),
    ("long", .long, [-9223372036854775808, -4294967296, 0, 9223372036854775807]), ("ulong", .ulong, [0, 4294967296, 9223372036854775808, 18446744073709551615]),
    ("isize", .long, [-9223372036854775808, -4294967296, 0, 9223372036854775807]), ("usize", .ulong, [0, 4294967296, 9223372036854775808, 18446744073709551615])]
  values.map fun (name, t, vs) => { tag := name, ty := name, row := .integral, values := vs.map fun v => (intSource name v, .int t v) }

/-- 浮動小数の値（分子と、分母の `4`） -/
private def reals (name : String) (f : Float.Format) (vs : List Int) : Field :=
  { tag := name, ty := name, row := .real, values := vs.map fun v => (s!"(({(if v < 0 then "-" else "")}{v.natAbs / 4}.{Str.padLeft (toString (v.natAbs % 4 * 25)) 2 '0'}) as {name})", .real f (Float.ofRat f v 4 false)) }

/-- ネストした構造体（どれも、対応する全てのインターフェースを自動実装する） -/
def innerDecl : String := "#[derive(Eq, Ord, Clone, Hash, Debug, Display)]\nstruct Inner { short p; long q; }"
def outerDecl : String := "#[derive(Eq, Ord, Clone, Hash, Debug, Display)]\nstruct Outer { char m; Inner i; bool n; }"
def levelDecl : String := "enum Level { High = 30, Low = -5, Mid = 7 }"

def inner (p q : Int) : String × Value := (s!"Inner\{p: {intSource "short" p}, q: {intSource "long" q}}", .record "Inner" ["p", "q"] [.int .short p, .int .long q])
def outer (m : Char) (i : String × Value) (n : Bool) : String × Value :=
  (s!"Outer\{m: '{m}', i: {i.1}, n: {n}}", .record "Outer" ["m", "i", "n"] [.int .char m.toNat, i.2, .bool n])
private def str (s : String) : String × Value := (s!"\"{s}\"", .text s)
private def row (wrap : List Value → Value) (xs : List (String × Value)) : String × Value := ("[" ++ ", ".intercalate (xs.map (·.1)) ++ "]", wrap (xs.map (·.2)))
private def num (name : String) (t : IntTy) (v : Int) : String × Value := (intSource name v, .int t v)
private def ints (vs : List Int) : List (String × Value) := vs.map (num "int" .int)

/-- 順序の定まる型（スカラー、`string`、ネストした構造体、値だけのenum） -/
def ordered : List Field := integers ++ [
  { tag := "bool", ty := "bool", row := .integral, values := [("false", .bool false), ("true", .bool true)] },
  { tag := "char", ty := "char", row := .integral, values := [("'A'", .int .char 65), ("'a'", .int .char 97), ("(200 as char)", .int .char 200)] },
  reals "float" Float.binary32 [-10, -2, 1, 6], reals "double" Float.binary64 [-10, -2, 1, 6], reals "ufloat" Float.binary32 [1, 6, 10], reals "udouble" Float.binary64 [1, 6, 10],
  { tag := "string", ty := "string", row := .text, values := ["", "a", "ab", "b", "あ"].map str },
  { tag := "inner", ty := "Inner", row := .record, uses := [innerDecl], values := [inner (-3) 9, inner 1 (-6000000000), inner 1 5] },
  { tag := "outer", ty := "Outer", row := .record, uses := [innerDecl, outerDecl], values := [outer 'c' (inner 1 5) true, outer 'd' (inner 1 5) false, outer 'd' (inner 1 5) true, outer 'd' (inner 1 6) false] },
  { tag := "level", ty := "Level", row := .names, uses := [levelDecl], values := [("Level::Low", .names (-5)), ("Level::Mid", .names 7), ("Level::High", .names 30)] }]

/-- 順序の無い型（配列、ユニオン、スライス） -/
def unordered : List Field := [
  { tag := "ints", ty := "int[3]", row := .array false .integral, values := [[1, 2, 3], [1, 2, 4], [9, 2, 3], [1, 65538, 3]].map fun vs => row .array (ints vs) },
  { tag := "shorts", ty := "short[5]", row := .array false .integral, values := [[1, 2, 3, 4, 5], [1, 2, 3, 4, 6], [1, 2, -3, 4, 5]].map fun vs => row .array (vs.map (num "short" .short)) },
  { tag := "bools", ty := "bool[2]", row := .array false .integral, values := [[true, false], [true, true], [false, false]].map fun vs => row .array (vs.map fun b => (toString b, .bool b)) },
  { tag := "named", ty := "int[LENGTH]", row := .array true .integral, uses := ["const int LENGTH = 3;"], values := [[1, 2, 3], [1, 2, 4], [9, 2, 3]].map fun vs => row .array (ints vs) },
  { tag := "chars", ty := "char[3]", row := .array false .integral, values := [[65, 66, 67], [65, 66, 200], [97, 66, 67]].map fun vs => row .array (vs.map fun (v : Int) => num "char" .char v) },
  { tag := "longs", ty := "long[2]", row := .array false .integral, values := [[1, 2], [1, 4294967298], [-1, 2]].map fun vs => row .array (vs.map (num "long" .long)) },
  { tag := "levels", ty := "Level[2]", row := .array false .names, uses := [levelDecl], values := [[("Level::Low", .names (-5)), ("Level::Mid", .names 7)], [("Level::Low", .names (-5)), ("Level::High", .names 30)]].map (row .array) },
  { tag := "doubles", ty := "double[2]", row := .array false .real, values := [[1, 6], [1, 10], [-6, 6]].map fun vs => row .array (reals "double" Float.binary64 vs).values },
  { tag := "texts", ty := "string[2]", row := .array false .text, values := [["a", "b"], ["a", "c"], ["", "b"]].map fun vs => row .array (vs.map str) },
  { tag := "inners", ty := "Inner[2]", row := .array false .record, uses := [innerDecl], values := [[inner 1 2, inner 3 4], [inner 1 2, inner 3 5], [inner 2 2, inner 3 4]].map (row .array) },
  { tag := "union", ty := "Mixed", row := .union, uses := ["typedef Mixed = int | string | double;"]
    values := [("(1 as Mixed)", .union 0 (.int .int 1)), ("(2 as Mixed)", .union 0 (.int .int 2)), ("(\"1\" as Mixed)", .union 1 (.text "1")), ("(\"あ\" as Mixed)", .union 1 (.text "あ")), ("(1.0 as Mixed)", .union 2 (.real Float.binary64 (Float.ofRat Float.binary64 1 1 false)))] },
  { tag := "slice", ty := "int[]", row := .slice, values := [[1, 2, 3], [1, 2, 4], [1, 2], [1, 2, 3, 0], []].map fun vs => row .slice (ints vs) },
  { tag := "slice_long", ty := "long[]", row := .slice, values := [[1, 2], [1, 4294967298], [1]].map fun vs => row .slice (vs.map (num "long" .long)) },
  { tag := "slice_double", ty := "double[]", row := .slice, values := [[1, 6], [1, 10], [1]].map fun vs => row .slice (reals "double" Float.binary64 vs).values },
  { tag := "slice_level", ty := "Level[]", row := .slice, uses := [levelDecl], values := [[("Level::Low", .names (-5)), ("Level::Mid", .names 7)], [("Level::Low", .names (-5)), ("Level::High", .names 30)]].map (row .slice) },
  { tag := "slice_text", ty := "string[]", row := .slice, values := [["a", "b"], ["a", "c"], ["a"], ["a", "b", ""]].map fun vs => row .slice (vs.map str) },
  { tag := "slice_inner", ty := "Inner[]", row := .slice, uses := [innerDecl], values := [[inner 1 2, inner 3 4], [inner 1 2, inner 3 5], [inner 1 2]].map (row .slice) }]

/-- ジェネリック構造体の特殊化（型引数ごとに、対応する全てのインターフェースを使う） -/
def cellDecl : String := "#[derive(Eq, Ord, Clone, Hash, Debug, Display)]\nstruct Cell<T> { T v; }"
def coupleDecl : String := "#[derive(Eq, Ord, Clone, Hash, Debug, Display)]\nstruct Couple<A, B> { A first; B second; }"

private def cell (arg : String) (e : String × Value) : String × Value := (s!"Cell<{arg}>\{v: {e.1}}", .record "Cell" ["v"] [e.2])
private def couple (a b : String) (x y : String × Value) : String × Value := (s!"Couple<{a}, {b}>\{first: {x.1}, second: {y.1}}", .record "Couple" ["first", "second"] [x.2, y.2])

def combined : List Field := [
  { tag := "cell_int", ty := "Cell<int>", row := .record, uses := [cellDecl], values := (ints [-7, 5, 65541]).map (cell "int") },
  { tag := "cell_long", ty := "Cell<long>", row := .record, uses := [cellDecl], values := [-5000000001, 1, 4294967297].map fun v => cell "long" (num "long" .long v) },
  { tag := "cell_text", ty := "Cell<string>", row := .record, hashable := false, uses := ["#[derive(Eq, Ord, Clone, Debug, Display)]\nstruct Cell<T> { T v; }"], values := ["a", "ab", "b"].map fun v => cell "string" (str v) },
  { tag := "cell_inner", ty := "Cell<Inner>", row := .record, uses := [innerDecl, cellDecl], values := [inner 1 (-6000000000), inner 1 5, inner 2 0].map (cell "Inner") },
  { tag := "cell_cell", ty := "Cell<Cell<int> >", row := .record, uses := [cellDecl], values := (ints [-7, 5, 65541]).map fun v => cell "Cell<int> " (cell "int" v) },
  { tag := "couple_tl", ty := "Couple<tiny, long>", row := .record, uses := [coupleDecl], values := [(-1, 9), (1, 5000000001), (1, 5000000002)].map fun ((x, y) : Int × Int) => couple "tiny" "long" (num "tiny" .tiny x) (num "long" .long y) },
  { tag := "couple_lt", ty := "Couple<long, tiny>", row := .record, uses := [coupleDecl], values := [(5000000001, 3), (5000000002, -4), (5000000002, 4)].map fun ((x, y) : Int × Int) => couple "long" "tiny" (num "long" .long x) (num "tiny" .tiny y) },
  { tag := "couple_st", ty := "Couple<string, short>", row := .record, hashable := false, uses := ["#[derive(Eq, Ord, Clone, Debug, Display)]\nstruct Couple<A, B> { A first; B second; }"],
    values := [("a", 7), ("ab", -3), ("ab", 5)].map fun ((x, y) : String × Int) => couple "string" "short" (str x) (num "short" .short y) }]

def fields : List Field := ordered ++ unordered ++ combined

/-! ## 構造体 -/

/-- 自動実装を持つ構造体（`ty` は型の書き方、`base` は `debug()` に出る名前） -/
structure Host where
  tag : String
  ty : String
  base : String
  decl : String
  field : Field
  deriving Inhabited

/-- `#[derive(...)]` の行 -/
def derived (ts : List Trait) : String := s!"#[derive({", ".intercalate (ts.map Trait.name)})]\n"

/-- フィールドの型をそのまま書いた構造体 -/
def direct (f : Field) : Host :=
  let name := s!"Rec_{f.tag}"
  { tag := f.tag, ty := name, base := name, field := f
    decl := derived (Trait.all.filter f.supports) ++ s!"struct {name} \{ tiny a; {f.ty} f; long b; }" }

/-- 型引数でフィールドの型を決めるジェネリック構造体（型引数はインターフェースごとの表で検査されるので、インターフェースごとに宣言する） -/
def generic (t : Trait) (f : Field) : Host :=
  let name := s!"{t.name}Box"
  { tag := s!"generic_{f.tag}", ty := s!"{name}<{f.ty}{if f.ty.endsWith ">" then " " else ""}>", base := name, field := f, decl := derived [t] ++ s!"struct {name}<T> \{ tiny a; T f; long b; }" }

namespace Host

/-- 構造体を作る関数（`k` は、フィールド `f` の値の番号。自分を呼ぶ枝は、使う番号では通らない） -/
def maker (h : Host) : String :=
  let vs := h.field.values
  let one := fun (e : String) => s!"{h.ty} r = \{a: (a as tiny), f: {e}, b: b}; return r;"
  fn s!"{h.ty} make_{h.tag}(int a, int k, long b)" (s!"if (k > 999) \{ return make_{h.tag}(a, k - 1000, b); }" ::
    (vs.zipIdx.take (vs.length - 1)).map (fun ((e, _), i) => s!"if (k == {i}) \{ {one e} }") ++ [one (vs.getLast?.getD default).1])

def decls (h : Host) : List String := h.field.uses ++ [h.decl, h.maker]

/-- 番号の値の構造体を作る式と、その値 -/
def make (h : Host) (a : Int) (k : Nat) (b : Int) : String × Value :=
  (s!"make_{h.tag}({a}, {k}, {b})", .record h.base ["a", "f", "b"] [.int .tiny a, (h.field.values.getD k default).2, .int .long b])

end Host

/-! ## 検査 -/

/-- 比較の結果の、出力の表記 -/
def verdict (r : Option Bool) : String := (r.map toString).getD "?"

/-- 1つの演算子の検査（全ての組と、前後のフィールドだけが違う組） -/
def compareCase (op : CmpOp) (h : Host) : ExecCase :=
  let n := h.field.values.length
  let many := (List.range n).map fun k => h.make 1 k 5
  let last := n - 1
  let near := [h.make 0 last 9, h.make 2 0 1, h.make 1 0 4, h.make 1 0 6, h.make (-1) 0 5, h.make 1 0 4294967301]
  let declare : String → List (String × Value) → List String := fun p vs => vs.zipIdx.map fun ((e, _), i) => s!"{h.ty} {p}{i} = {e};"
  let line : String → Value → String → List (String × Value) → String × String := fun l lv p vs =>
    (say (" ".intercalate (vs.zipIdx.map fun (_, j) => hole s!"{l} {op.symbol} {p}{j}")), " ".intercalate (vs.map fun (_, v) => verdict (Derive.cmp op lv v)))
  let rows := many.zipIdx.map (fun ((_, v), i) => line s!"x{i}" v "y" many) ++ [line "x0" (many.headD default).2 "z" near] ++
    near.zipIdx.map fun ((_, v), i) => line s!"z{i}" v "x" [many.headD default]
  written s!"{op.name}_{h.tag}" h.decls (declare "x" many ++ declare "y" many ++ declare "z" near ++ rows.map (·.1)) (rows.map (·.2))

/-- 値を1つ受け取る自動実装の検査（`call` は呼び出し、`result` は結果の表記。結果の定まらない値は使わない） -/
def valueCase (name call : String) (result : Value → Option String) (h : Host) : ExecCase :=
  let vs := (List.range h.field.values.length).flatMap fun k => [h.make 1 k 5, h.make (-1) k (-6000000000)]
  let used := vs.filterMap fun (e, v) => (result v).map fun r => (e, r)
  written s!"{name}_{h.tag}" h.decls (used.zipIdx.flatMap fun ((e, _), i) => [s!"{h.ty} x{i} = {e};", s!"println(x{i}.{call});"]) (used.map (·.2))

def hashCase : Host → ExecCase := valueCase "hash" "hash()" fun v => (Derive.hash v).map fun h => toString h.toInt

/-- ASCIIでない `char` は、1文字の文字列にならないので、文字列の検査には使わない -/
private def plainText (r : Value → Option String) (v : Value) : Option String := (r v).filter fun s => s.all fun c => c.toNat < 128 || c == 'あ'

def debugCase : Host → ExecCase := valueCase "debug" "debug()" (plainText Derive.debug)
def displayCase : Host → ExecCase := valueCase "display" "toString()" (plainText Derive.display)

/-- 浮動小数のフィールドの文字列（桁の規則が無いので、同じ値を補間で文字列にしたものを使って組み立て、同じかどうかを出力する） -/
def realTextCase (name call : String) (join : Host → String → String) (h : Host) : ExecCase :=
  let ks := List.range h.field.values.length
  written s!"{name}_{h.tag}" h.decls (ks.flatMap fun k => [s!"{h.ty} x{k} = {(h.make 1 k 5).1};", s!"{h.field.ty} v{k} = x{k}.f;", s!"string s{k} = \"{hole s!"v{k}"}\";", s!"string e{k} = {join h s!"s{k}"};", say (hole s!"x{k}.{call} == e{k}")]) (ks.map fun _ => "true")

def realDebugCase : Host → ExecCase := realTextCase "debug" "debug()" fun h f => s!"\"{h.base} \{\{ a: 1, f: \" + {f} + \", b: 5 }}\""
def realDisplayCase : Host → ExecCase := realTextCase "display" "toString()" fun _ f => s!"\"(1, \" + {f} + \", 5)\""

end CmVerify.Items.Cm.Gen06
