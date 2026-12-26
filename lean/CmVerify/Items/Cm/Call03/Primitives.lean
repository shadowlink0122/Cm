import CmVerify.Items.Cm.Call03.Members

/-!
# CM-CALL-03 の、プリミティブ型への実装の検査

プリミティブ型の `self` は、プリミティブ型の値である（`docs/design/CANONICAL_SPEC.md` の10.20節）。
値とアドレスを取り違えたときに結果が必ず違うように、型の最小値、最大値、`-1`、`0` と、型の幅の全体を使う値をレシーバにする。

- `prim_same_` — `self` を返す
- `prim_local_` — `self` をローカル変数へ写してから使う
- `prim_direct_` — `self` を、変数との演算と比較に直接使う
- `prim_wide_`、`prim_text_`、`prim_constant_` — `self` を、変換、補間、定数との比較に直接使う
- `prim_form_` — レシーバの形
- `prim_` のほかの名前 — 引数、戻り値、呼び出しの組み合わせ
-/

namespace CmVerify.Items.Cm.Call03

open CmVerify.Gen
open CmVerify.Spec

/-- プリミティブ型の値を読むメソッドの、呼び出しの結果 -/
def primitive (f : Int → α → β) (self : Int) (args : α) : β := (Method.call .primitive (Method.reads f) self args).1

/-- 配列に入れた値を順にレシーバにして、`body` を実行する文 -/
def eachValue (ty : String) (lits : List String) (body : List String) : List String :=
  [s!"{ty}[{lits.length}] xs = [{", ".intercalate lits}];", s!"for (int i = 0; i < {lits.length}; i++) \{", s!"    {ty} x = xs[i];"] ++ body.map ("    " ++ ·) ++ ["}"]

/-- `impl 型 for インターフェース` の宣言（インターフェースには、メソッドの頭部を並べる） -/
def implFor (ty iface : String) (methods : List (String × List String)) : List String :=
  [block s!"interface {iface}" (methods.map (·.1 ++ ";")), block s!"impl {ty} for {iface}" (methods.map fun (h, b) => block h b)]

/-- 検査に使うプリミティブ型（`string` を除く） -/
def primitives : List Kind := scalars.filter (·.tag != "string")

/-- `self` を返すメソッド（変数、定数のレシーバ） -/
def sameCase (k : Kind) : ExecCase :=
  { name := "prim_same_" ++ k.tag
    decls := k.uses ++ implFor k.ty ("Same_" ++ k.tag) [(s!"{k.ty} same_{k.tag}()", ["return self;"])]
    body := eachValue k.ty (k.picks.map k.lit) [s!"{k.ty} r = x.same_{k.tag}();", say (k.view "r"), say (k.view "x")] ++
      [s!"const {k.ty} c = {k.lit 1};", s!"{k.ty} d = c.same_{k.tag}();", say (k.view "d")]
    expect := lines (k.picks.flatMap (fun n => [k.shown n, k.shown n]) ++ [k.shown 1]) }

/-- `self` をローカル変数へ写してから使うメソッド -/
def localCase (k : Kind) : ExecCase :=
  { name := "prim_local_" ++ k.tag
    decls := k.uses ++ implFor k.ty ("Local_" ++ k.tag) [(s!"{k.ty} pick_{k.tag}({k.ty} other, bool mine)", [s!"{k.ty} v = self;", "if (mine) { return v; }", "return other;"]),
      (s!"bool is_{k.tag}({k.ty} other)", [s!"{k.ty} v = self;", "return v == other;"])]
    body := [s!"{k.ty} o = {k.lit 1};"] ++ eachValue k.ty (k.picks.map k.lit)
      [s!"{k.ty} r = x.pick_{k.tag}(o, true);", s!"{k.ty} q = x.pick_{k.tag}(o, false);", say (k.view "r" ++ " " ++ k.view "q" ++ " " ++ hole s!"x.is_{k.tag}(o)")]
    expect := lines (k.picks.map fun n => s!"{k.shown n} {k.shown 1} {k.shown n == k.shown 1}") }

/-! ## 演算と比較 -/

/-- 演算の検査の値の組（あふれず、割り切れない） -/
def operands (n : Num) : List (Int × Int) :=
  if n.ty.signed then [(n.ty.minVal + 9, 7), (n.ty.maxVal - 9, 7), (-1, 3), (0, 5)] else [(n.ty.maxVal - 9, 7), (n.ty.maxVal / 2 + 5, 3), (0, 5)]

/-- 二項演算の値の表記（規定しない値は、検査に入れない） -/
def binary (op : BinOp) (n : Num) (a b : Int) : String :=
  let r := Spec.Int.binop op n.ty.signed (BitVec.ofInt n.ty.width a) (BitVec.ofInt n.ty.width b)
  if r.panic || r.unspec then "規定しない" else Spec.Int.format n.ty.signed r.val

/-- 整数の `self` を、変数との演算と比較に直接使う検査 -/
def directCase (n : Num) : ExecCase :=
  let use : List (String × BinOp) := [("plus", .add), ("part", .div), ("rest", .mod)]
  { name := "prim_direct_" ++ n.name
    decls := implFor n.name ("Direct_" ++ n.name) (
      (use.map fun (m, op) => (s!"{n.name} {m}_{n.name}({n.name} o)", [s!"return self {op.symbol} o;"])) ++
      [(s!"bool below_{n.name}({n.name} o)", ["return self < o;"]), (s!"bool equal_{n.name}({n.name} o)", ["return self == o;"])])
    body := (operands n).zipIdx.flatMap fun ((a, b), i) =>
      [s!"{n.name} a{i} = {intLit n.name a};", s!"{n.name} b{i} = {intLit n.name b};"] ++
        (use.map fun (m, _) => s!"{n.name} {m}{i} = a{i}.{m}_{n.name}(b{i});") ++
        [say (" ".intercalate ((use.map fun (m, _) => hole s!"{m}{i}") ++ [hole s!"a{i}.below_{n.name}(b{i})", hole s!"b{i}.below_{n.name}(a{i})", hole s!"a{i}.equal_{n.name}(b{i})"]))]
    expect := lines ((operands n).map fun (a, b) => " ".intercalate ((use.map fun (_, op) => primitive (fun s o => binary op n s o) a b) ++
      [toString (primitive (fun s (o : Int) => decide (s < o)) a b), toString (primitive (fun s (o : Int) => decide (s < o)) b a), toString (a == b)])) }

/-- 浮動小数の `self` を、変数との演算と比較に直接使う検査 -/
def directFloatCase (t : Float.FloatTy) : ExecCase :=
  let k := floating t
  let bits := fun v => Float.ofRat t.fmt v 8 false
  let pairs : List (Int × Int) := if t.nonNeg then [(20, 4), (4, 20)] else [(-20, 4), (4, -20), (12345, 6)]
  { name := "prim_direct_" ++ t.name
    decls := k.uses ++ implFor t.name ("Direct_" ++ t.name) [(s!"{t.name} plus_{t.name}({t.name} o)", ["return self + o;"]), (s!"{t.name} times_{t.name}({t.name} o)", ["return self * o;"]),
      (s!"bool below_{t.name}({t.name} o)", ["return self < o;"])]
    body := pairs.zipIdx.flatMap fun ((a, b), i) =>
      [s!"{t.name} a{i} = {floatLit t a};", s!"{t.name} b{i} = {floatLit t b};", s!"{t.name} p{i} = a{i}.plus_{t.name}(b{i});", s!"{t.name} q{i} = a{i}.times_{t.name}(b{i});",
        say (k.view s!"p{i}" ++ " " ++ k.view s!"q{i}" ++ " " ++ hole s!"a{i}.below_{t.name}(b{i})")]
    expect := lines (pairs.map fun (a, b) => s!"{Spec.Float.add t.fmt (bits a) (bits b)} {Spec.Float.mul t.fmt (bits a) (bits b)} {Spec.Float.lt t.fmt (bits a) (bits b)}") }

/-- `bool` の `self` を、条件と論理演算に直接使う検査 -/
def directBoolCase : ExecCase :=
  { name := "prim_direct_bool"
    decls := implFor "bool" "Direct_bool" [("bool both(bool o)", ["return self && o;"]), ("bool any(bool o)", ["return self || o;"]), ("bool flip()", ["return !self;"]),
      ("string word()", ["if (self) { return \"yes\"; }", "return \"no\";"]), ("int number()", ["return self as int;"])]
    body := ["bool t = true;", "bool f = false;"] ++ ([("t", "t"), ("t", "f"), ("f", "t"), ("f", "f")].map fun (a, b) =>
      say (" ".intercalate [hole s!"{a}.both({b})", hole s!"{a}.any({b})", hole s!"{a}.flip()", hole s!"{a}.word()", hole s!"{a}.number()"]))
    expect := lines ([(true, true), (true, false), (false, true), (false, false)].map fun (a, b) =>
      s!"{a && b} {a || b} {!a} {if a then "yes" else "no"} {if a then 1 else 0}") }

/-- `char` の `self` を、比較と変換に直接使う検査 -/
def directCharCase : ExecCase :=
  { name := "prim_direct_char"
    decls := implFor "char" "Direct_char" [("bool before(char o)", ["return self < o;"]), ("int code(int add)", ["return self as int + add;"]), ("char upper()", ["return ((self as int) - 32) as char;"])]
    body := ["char c = 'q';", "char d = 'r';", say "{c.before(d)} {d.before(c)} {c.before(c)} {c.code(1)} {c.upper()} {d.upper()}"]
    expect := lines [s!"true false false {'q'.toNat + 1} Q R"] }

/-! ## 変換、補間、定数との比較 -/

/-- `self` を `long` へ変換する検査 -/
def wideCase (k : Kind) (values : List (String × Int)) : ExecCase :=
  { name := "prim_wide_" ++ k.tag
    decls := implFor k.ty ("Wide_" ++ k.tag) [(s!"long wide_{k.tag}()", ["return self as long;"])]
    body := values.zipIdx.flatMap fun ((l, _), i) => [s!"{k.ty} x{i} = {l};", say (hole s!"x{i}.wide_{k.tag}()")]
    expect := lines (values.map fun (_, v) => toString v) }

/-- 整数の値と、`long` へ変換した値（符号なしの64ビットの型は、上位のビットが立つ値で負の数になる） -/
def wideValues (n : Num) : List (String × Int) :=
  [0, 1, 4].map fun k => (n.kind.lit k, (Spec.Int.cast n.ty.signed 64 (BitVec.ofInt n.ty.width (n.value k))).toInt)

/-- `self` を補間に書く検査 -/
def textCase (ty : String) (values : List (String × String)) : ExecCase :=
  { name := "prim_text_" ++ ty
    decls := implFor ty ("Text_" ++ ty) [(s!"string text_{ty}()", ["return \"<{self}>\";"])]
    body := values.zipIdx.flatMap fun ((l, _), i) => [s!"{ty} x{i} = {l};", s!"string s{i} = x{i}.text_{ty}();", say (hole s!"s{i}")]
    expect := lines (values.map fun (_, v) => s!"<{v}>") }

def intText (n : Num) (picks : List Nat) : ExecCase := textCase n.name (picks.map fun k => (n.kind.lit k, toString (n.value k)))

/-- 整数の `self` を、定数と比べる検査 -/
def constantCase (n : Num) : ExecCase :=
  { name := "prim_constant_" ++ n.name
    decls := implFor n.name ("Constant_" ++ n.name) [(s!"bool over_{n.name}()", ["return self > 100;"])]
    body := [1, 3].flatMap fun k => [s!"{n.name} x{k} = {n.kind.lit k};", say (hole s!"x{k}.over_{n.name}()")]
    expect := lines ([1, 3].map fun k => toString (decide (n.value k > 100))) }

/-- 値が正しく読める型の検査 -/
def readCases : List ExecCase :=
  ["int", "long", "ulong"].map (fun t => wideCase (num t).kind (wideValues (num t))) ++
  [ wideCase bool [("true", 1), ("false", 0)], wideCase char [("'q'", 113), ("'z'", 122)], wideCase float [(floatLit .float (-20), -2)], wideCase double [(floatLit .double (-40000000008), -5000000001)],
    intText (num "int") [0, 1, 4], intText (num "long") [0, 1, 4], constantCase (num "int"), constantCase (num "long") ]

/-- 今の `cm` で、`self` の値が正しく読めない検査（最後まで動くので、1つのプログラムにまとめる） -/
def misreadCases : List ExecCase :=
  ["tiny", "utiny", "short", "ushort", "uint", "isize", "usize"].map (fun t => wideCase (num t).kind (wideValues (num t))) ++
  [ wideCase (floating .ufloat) [(floatLit .ufloat 20, 2)], wideCase (floating .udouble) [(floatLit .udouble 20, 2)],
    intText (num "tiny") [0, 1, 4], intText (num "short") [0, 1, 4], intText (num "uint") [1, 4], intText (num "ulong") [1, 4],
    textCase "bool" [("true", "true"), ("false", "false")], textCase "char" [("'q'", "q")],
    constantCase (num "uint"), constantCase (num "ulong") ]

/-! ## レシーバの形 -/

/-- レシーバの形（名前、`main` の前に書く宣言、用意する文、レシーバの式、レシーバの値） -/
def primForms : List (String × List String × List String × String × Int) := [
  ("literal", [], [], "5", 5), ("parenthesized", [], [], "(-70000)", -70000), ("constant", [], ["const int c = -70001;"], "c", -70001),
  ("global", ["int prim_global = -70002;"], [], "prim_global", -70002), ("expression", [], ["int a = 70000;", "int b = 3;"], "(a + b)", 70003),
  ("field", ["struct Prim_field { tiny p; int v; tiny q; }"], ["Prim_field s = Prim_field{p: -1 as tiny, v: 70004, q: -1 as tiny};"], "s.v", 70004),
  ("element", [], ["int[3] a = [1, 70005, 2];", "int i = 1;"], "a[i]", 70005), ("slice_element", [], ["int[] a = [1, 2, 70006];"], "a[2]", 70006),
  ("call", ["int prim_made(int k) { return k + 70000; }"], [], "prim_made(7)", 70007), ("deref", [], ["int v = 70008;", "int* p = &v;"], "(*p)", 70008),
  ("arrow", [], ["int v = 70009;", "int* p = &v;"], "p->", 70009)]

/-- 引数つきのメソッドを持つ `int` の実装（全ての形の検査で共通） -/
def scaleDecls : List String := implFor "int" "Scale" [("long scale(int by, int plus)", ["return (self as long) * (by as long) + (plus as long);"])]

def primFormCases : List ExecCase := primForms.map fun (tag, decls, setup, recv, v) =>
  let dotted := if recv.endsWith "->" then recv else recv ++ "."
  let scale := fun (s : Int) (x : Int × Int) => s * x.1 + x.2
  { name := "prim_form_" ++ tag, decls := scaleDecls ++ decls
    body := setup ++ [s!"long r = {dotted}scale(100000, 3);", say ("{r} " ++ hole s!"{dotted}scale(-2, 1)")]
    expect := lines [s!"{primitive scale v (100000, 3)} {primitive scale v (-2, 1)}"] }

/-! ## 引数と戻り値の組み合わせ -/

/-- `impl int { }` の形で宣言したメソッドの検査（検査の名前、宣言、本体、期待する行） -/
def primMixes : List (String × List String × List String × List String) := [
  ("inherent", ["impl int { int dbl() { return self * 2; } }"], ["int m = -70000;", say "{m.dbl()} {m}"], ["-140000 -70000"]),
  ("both_impls", ["impl int { int plain_one() { return self + 1; } }", "interface Second { int second(); }", "impl int for Second { int second() { return self.plain_one() * 10; } }"],
    ["int m = 41;", say "{m.plain_one()} {m.second()}"], ["42 420"]),
  ("private_helper", ["impl int { private int hidden_mul(int k) { return self * k; } int open_mul() { return self.hidden_mul(3) + self.hidden_mul(4); } }"],
    ["int m = -5;", say "{m.open_mul()}"], ["-35"]),
  ("chain", ["impl int { int up(int d) { return self + d; } int neg_of() { return -self; } }"], ["int m = 3;", say "{m.up(4).neg_of().up(-10).neg_of()}"], ["17"]),
  ("recursion", ["impl int { long fact() { if (self <= 1) { return 1; } int p = self - 1; return (self as long) * p.fact(); } }"], ["int m = 15;", say "{m.fact()}"],
    [toString ((List.range 15).foldl (fun acc i => acc * (i + 1)) 1)]),
  ("loop_bound", ["impl int { int sum_to() { int t = 0; for (int i = 1; i <= self; i++) { t += i; } return t; } }"], ["int m = 100;", say "{m.sum_to()}"], ["5050"]),
  ("local_write", ["impl int { int bumped(int d) { int v = self; v = v + d; return v; } }"], ["int m = 5;", say "{m.bumped(4)} {m.bumped(-7)} {m}"], ["9 -2 5"]),
  ("struct_result", ["struct Prim_wide { long[4] v; int k; }", "impl int { Prim_wide spread(Prim_wide w) { return Prim_wide{v: [self as long, w.v[3], w.v[1], w.v[0]], k: w.k + self}; } }"],
    ["int m = -6;", "Prim_wide w = Prim_wide{v: [1, 2, 3, -5000000001], k: 9};", "Prim_wide r = m.spread(w);", say "{r.v[0]} {r.v[1]} {r.v[2]} {r.v[3]} {r.k}"], ["-6 -5000000001 2 1 3"]),
  ("text_result", ["impl int { string tagged(string s, bool b) { return s + (b ? \"+\" : \"-\") + \"{self}\"; } }"], ["int m = -8;", "string s = m.tagged(\"あ\", true);", "string t = m.tagged(\"\", false);", say "{s} {t}"],
    ["あ+-8 --8"]),
  ("array_args", ["impl int { int pick_sum(int[3] a, int[] s, int* p) { return a[2] + s[1] * 10 + *p * 100 + self * 1000; } }"],
    ["int m = 7;", "int[3] a = [1, 2, 3];", "int[] s = [4, 5];", "int k = 6;", say "{m.pick_sum(a, s, &k)}"], ["7653"]),
  ("other_types", ["impl int { int kind_of() { return self + 1; } }", "impl long { int kind_of() { return self as int + 2; } }", "impl bool { int kind_of() { return self ? 11 : 12; } }",
      "impl char { int kind_of() { return self as int + 4; } }", "impl double { int kind_of() { return self as int + 5; } }", "struct Prim_other { int v; }", "impl Prim_other { int kind_of() { return self.v + 6; } }"],
    ["int a = 100;", "long b = 100;", "bool c = true;", "char d = 'd';", "double e = 100.5;", "Prim_other f = Prim_other{v: 100};",
      say "{a.kind_of()} {b.kind_of()} {c.kind_of()} {d.kind_of()} {e.kind_of()} {f.kind_of()}"], ["101 102 11 104 105 106"]) ]

def primMixCases : List ExecCase := primMixes.map fun (tag, decls, body, expect) => { name := "prim_" ++ tag, decls, body, expect := lines expect }

/-- 正しく動くプリミティブ型の検査 -/
def primitiveCases : List ExecCase :=
  primitives.flatMap (fun k => [sameCase k, localCase k]) ++ ["int", "uint", "long", "ulong"].map (directCase ∘ num) ++ [directFloatCase .float, directFloatCase .double, directBoolCase, directCharCase] ++
  readCases ++ primFormCases

/-- メソッドの中で `self` へ代入した後の、`self` の値（呼び出し元の変数は変わらない） -/
def assignCase : ExecCase :=
  let raise : Method.Method Int Int Int := fun s d => (s + d, s + d)
  let (v, after) := Method.call .primitive raise 5 4
  { name := "prim_assign_int", decls := implFor "int" "Raise" [("int raise(int d)", ["self = self + d;", "return self;"])]
    body := ["int k = 5;", "int r = k.raise(4);", say "{r} {k}"], expect := lines [s!"{v} {after.getD 0}"] }

end CmVerify.Items.Cm.Call03
