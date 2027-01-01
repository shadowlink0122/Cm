import CmVerify.Gen.Generic.Build
import CmVerify.Spec.Operator

/-!
# CM-GEN-05 の、演算子の境界の検査（構造体）

組み込みのインターフェース（`Eq`、`Ord`、`Add` など）を実装した構造体の値を、境界を持つジェネリック関数へ渡す。

- 算術とビットの演算子の本体は、演算子と型とフィールドごとに違う式である（別の演算子や、別の型の実装を呼ぶと、結果が変わる）
- `==` は最初のフィールドだけを比べ、`<` は最後のフィールドを逆の順に比べる（全てのフィールドや、アドレスを比べると、結果が変わる）

期待値は、`Spec/Operator.lean` の定義で求める。

- `op_`、`assign_`: 演算子を1つ使う式と、複合代入
- `tree_`、`condition_`: 2つの演算子の優先順位と、条件の式
- `order_`: 6つの比較
- `place_`、`join_`、`total_`、`largest_`: ポインタの指す先とスライスの要素、別のジェネリック関数を呼ぶ形、ジェネリック構造体のメソッド、スライスを走査する関数
-/

namespace CmVerify.Items.Cm.Gen05

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec (BinOp CmpOp)
open CmVerify.Spec.Operator (Defs Expr Cond)

/-- 演算子を実装する構造体 -/
structure Row where
  tag : String
  /-- フィールドの型 -/
  fields : List String
  number : Nat
  deriving Inhabited

def binOps : List BinOp := [.add, .sub, .mul, .div, .mod, .band, .bor, .bxor, .shl, .shr]
def cmpOps : List CmpOp := [.eq, .ne, .lt, .le, .gt, .ge]

/-- 演算子の境界の名前 -/
def boundOf : BinOp → String
  | .add => "Add" | .sub => "Sub" | .mul => "Mul" | .div => "Div" | .mod => "Mod"
  | .band => "BitAnd" | .bor => "BitOr" | .bxor => "BitXor" | .shl => "Shl" | .shr => "Shr"

namespace Row

def ty (r : Row) : String := "Op_" ++ r.tag

/-- 演算子の本体が使う、左の値と右の値の倍率と、足す数 -/
def factors (r : Row) (op : BinOp) (i : Nat) : Nat × Nat × Nat := (binOps.idxOf op + 2, binOps.idxOf op + 5, (i + 1) * 100 + r.number)

/-- 構造体の演算子（値は、フィールドの値の並び） -/
def defs (r : Row) : Defs (List Int) :=
  { arith := fun op => some fun xs ys => ((xs.zip ys).zipIdx).map fun ((x, y), i) => let (p, q, c) := r.factors op i; x * p + y * q + c
    eq := some fun xs ys => xs.head? == ys.head?
    lt := some fun xs ys => decide (ys.getLastD 0 < xs.getLastD 0) }

/-- 整数の値の、フィールドの型でのリテラル -/
def scalar (ty : String) (v : Int) : String := if ty == "double" then s!"{v}.0" else toString v

def lit (r : Row) (vs : List Int) : String :=
  r.ty ++ "{" ++ ", ".intercalate ((r.fields.zip vs).zipIdx.map fun ((t, v), i) => s!"m{i}: " ++ if t == "short" then s!"({v} as short)" else Row.scalar t v) ++ "}"

/-- 値の全てのフィールドを出力する補間 -/
def view (r : Row) (e : String) : String := "/".intercalate (r.fields.zipIdx.map fun (t, i) => hole (if t == "double" then s!"{e}.m{i} as long" else s!"{e}.m{i}"))

def shown (vs : List Int) : String := "/".intercalate (vs.map toString)

def struct (r : Row) : String := s!"struct {r.ty} \{ " ++ " ".intercalate (r.fields.zipIdx.map fun (t, i) => s!"{t} m{i};") ++ " }"

/-- 算術とビットの演算子の実装 -/
def arith (r : Row) (op : BinOp) : String :=
  let field := fun (t : String) (i : Nat) =>
    let (p, q, c) := r.factors op i
    let e := s!"self.m{i} * {scalar t p} + o.m{i} * {scalar t q} + {scalar t c}"
    s!"m{i}: " ++ if t == "short" then s!"(({e}) as short)" else e
  fn s!"impl {r.ty} for {boundOf op}" [fn s!"operator {r.ty} {op.symbol}({r.ty} o)" [s!"return {r.ty}\{" ++ ", ".intercalate (r.fields.zipIdx.map fun (t, i) => field t i) ++ "};"]]

def eq (r : Row) : String := fn s!"impl {r.ty} for Eq" [s!"operator bool ==({r.ty} o) \{ return self.m0 == o.m0; }"]
def ord (r : Row) : String := fn s!"impl {r.ty} for Ord" [s!"operator bool <({r.ty} o) \{ return o.m{r.fields.length - 1} < self.m{r.fields.length - 1}; }"]

/-- 番号の値（最初と最後のフィールドの大小が、番号の順と一致しない） -/
def value (r : Row) (n : Nat) : List Int := r.fields.zipIdx.map fun (_, i) => [((n + i * 2) % 5 : Nat) * 3 - 4, (n * 7 + i) % 11, 6 - ((n * 5 + i * 3) % 13 : Nat)].getD (i % 3) 0

end Row

/-- 大きさと、フィールドの型が違う構造体 -/
def rows : List Row := [⟨"int", ["int"], 1⟩, ⟨"shorts", ["short", "short"], 2⟩, ⟨"mixed", ["long", "int"], 3⟩, ⟨"reals", ["double", "double"], 4⟩, ⟨"wide", ["long", "int", "long"], 5⟩, ⟨"tall", ["int", "double", "long", "short", "int"], 6⟩]

/-! ## 検査 -/

private def operated (name : String) (r : Row) (decls body expect : List String) : ExecCase :=
  written s!"{name}_{r.tag}" (r.struct :: decls) ((List.range 3).map (fun i => s!"{r.ty} {["a", "b", "c"].getD i ""} = {r.lit (r.value i)};") ++ body) expect

private def calc' (r : Row) (op : BinOp) (x y : List Int) : List Int := ((r.defs.arith op).map (· x y)).getD []

/-- 演算子1つの式と、複合代入 -/
def opCases (r : Row) (op : BinOp) : List ExecCase :=
  let (a, b) := (r.value 0, r.value 1)
  let once := Spec.Operator.compound (calc' r op) a b
  [operated s!"op_{op.name}" r [r.arith op, s!"<T: {boundOf op}> T run_{op.name}(T x, T y) \{ return x {op.symbol} y; }"]
      [s!"{r.ty} r = run_{op.name}(a, b);", say (r.view "r"), s!"{r.ty} s = run_{op.name}(b, a);", say (r.view "s")] [Row.shown (calc' r op a b), Row.shown (calc' r op b a)],
    operated s!"assign_{op.name}" r [r.arith op, s!"<T: {boundOf op}> T run_assign_{op.name}(T x, T y) \{ T r = x; r {op.symbol}= y; r {op.symbol}= x; return r; }"]
      [s!"{r.ty} r = run_assign_{op.name}(a, b);", say (r.view "r"), say (r.view "a")] [Row.shown (Spec.Operator.compound (calc' r op) once a), Row.shown a]]

/-- 2つの演算子の式（葉は `x`、`y`、`z`） -/
def treeCases (r : Row) : List ExecCase :=
  let leaf := fun (n : String) (i : Nat) => (Expr.leaf n (r.value i))
  let (x, y, z) := (leaf "x" 0, leaf "y" 1, leaf "z" 2)
  let pairs : List (BinOp × BinOp) := [(.add, .mul), (.sub, .div), (.shl, .add), (.band, .bxor), (.bor, .band), (.mod, .sub)]
  pairs.map fun (p, q) =>
    let es : List (Expr (List Int)) := [.bin p x (.bin q y z), .bin q (.bin p x y) z, .bin p (.bin q x y) z]
    operated s!"tree_{p.name}_{q.name}" r ([r.arith p, r.arith q] ++ es.zipIdx.map fun (e, i) => s!"<T: {boundOf p} + {boundOf q}> T run_tree_{p.name}_{q.name}_{i}(T x, T y, T z) \{ return {e.source}; }")
      (es.zipIdx.flatMap fun (_, i) => [s!"{r.ty} r{i} = run_tree_{p.name}_{q.name}_{i}(a, b, c);", say (r.view s!"r{i}")]) (es.map fun e => Row.shown ((e.eval r.defs).getD []))

/-- 6つの比較（最初のフィールドだけが同じ値、最後のフィールドだけが同じ値、同じ値を含む） -/
def orderCases (r : Row) : List ExecCase :=
  let base := r.value 0
  let last := r.fields.length - 1
  let others := [base.zipIdx.map (fun (v, i) => if i == 0 then v else v + 3), base.zipIdx.map (fun (v, i) => if i == last then v else v - 2), base.zipIdx.map (fun (v, i) => if i == last then v - 5 else v + 1), base]
  let body := fun (n : Nat) => "return \"" ++ " ".intercalate ((List.range n).map fun i => hole s!"r{i}") ++ "\";"
  let decl := fun (name bound : String) (ops : List CmpOp) => fn s!"<T: {bound}> string {name}(T x, T y)" (ops.zipIdx.map (fun (op, i) => s!"bool r{i} = x {op.symbol} y;") ++ [body ops.length])
  let row := fun (ops : List CmpOp) (x y : List Int) => " ".intercalate (ops.map fun op => toString ((Spec.Operator.compare r.defs op x y).getD false))
  let both := fun (name : String) => others.zipIdx.flatMap fun (_, i) => [s!"string s{i} = {name}(p, q{i});", say (hole s!"s{i}"), s!"string t{i} = {name}(q{i}, p);", say (hole s!"t{i}")]
  let vars := s!"{r.ty} p = {r.lit base};" :: others.zipIdx.map fun (o, i) => s!"{r.ty} q{i} = {r.lit o};"
  let expect := fun (ops : List CmpOp) => others.flatMap fun o => [row ops base o, row ops o base]
  [written s!"order_eq_{r.tag}" [r.struct, r.eq, decl "run_same" "Eq" [.eq, .ne]] (vars ++ both "run_same") (expect [.eq, .ne]),
    written s!"order_lt_{r.tag}" [r.struct, r.ord, decl "run_order" "Ord" [.lt, .gt, .le, .ge]] (vars ++ both "run_order") (expect [.lt, .gt, .le, .ge]),
    written s!"order_all_{r.tag}" [r.struct, r.ord, r.eq, decl "run_all" "Eq + Ord" cmpOps] (vars ++ both "run_all") (expect cmpOps)]

/-- 条件の式 -/
def conditionCases (r : Row) : List ExecCase :=
  let leaf := fun (n : String) (i : Nat) => (Expr.leaf n (r.value i))
  let (x, y, z) := (leaf "x" 0, leaf "y" 1, leaf "z" 2)
  let cs : List (Cond (List Int)) := [.and (.cmp .lt x y) (.cmp .ne y z), .or (.cmp .eq x y) (.cmp .ge z x), .not (.and (.cmp .le x z) (.cmp .gt y z)), .or (.and (.cmp .lt y x) (.cmp .lt y z)) (.cmp .eq z z)]
  [operated "condition" r ([r.eq, r.ord] ++ cs.zipIdx.map fun (c, i) => s!"<T: Eq + Ord> int run_cond_{i}(T x, T y, T z) \{ if ({c.source}) \{ return 1; } return 0; }")
    (cs.zipIdx.flatMap fun (_, i) => [s!"int r{i} = run_cond_{i}(a, b, c);", say (hole s!"r{i}")]) (cs.map fun c => if c.eval r.defs == some true then "1" else "0")]

/-- 値の置き場所と、呼び出しの形 -/
def shapeCases (r : Row) : List ExecCase :=
  let v := r.value
  let op := calc' r
  let big := fun (xs : List (List Int)) => xs.foldl (fun m x => if (Spec.Operator.compare r.defs .lt m x).getD false then x else m) (xs.headD [])
  let ns := [3, 1, 4, 0, 2, 6, 5]
  [operated "place" r [r.arith .add, r.arith .sub, "<T: Add + Sub> T run_place(T* p, T[] xs) { return *p + xs[1] - xs[0]; }"]
      [s!"{r.ty}[] xs = [];", "xs.push(b);", "xs.push(c);", s!"{r.ty} r = run_place(&a, xs);", say (r.view "r")] [Row.shown (op .sub (op .add (v 0) (v 2)) (v 1))],
    operated "join" r [r.arith .add, r.ord, "<T: Add> T join(T x, T y) { return x + y; }", "<T: Ord> bool below(T x, T y) { return x < y; }",
        "<T: Add + Ord> T run_join(T x, T y) { T s = join(x, y); if (below(s, y)) { return join(s, s); } return join(y, s); }"]
      [s!"{r.ty} r = run_join(a, b);", say (r.view "r"), s!"{r.ty} s = run_join(b, c);", say (r.view "s")]
      ([(0, 1), (1, 2)].map fun (i, j) =>
        let s := op .add (v i) (v j)
        Row.shown (if (Spec.Operator.compare r.defs .lt s (v j)).getD false then op .add s s else op .add (v j) s)),
    operated "total" r [r.arith .add, r.arith .mul, "struct Totals<U: Add + Mul> { long n; U x; U y; }", fn "impl<U: Add + Mul> Totals<U>" ["U total() { return self.x + self.y; }", "U scaled(U k) { U s = self.x * k; return s + self.y; }"]]
      [s!"Totals<{r.ty}> t;", "t.n = 1;", "t.x = a;", "t.y = b;", s!"{r.ty} r = t.total();", say (r.view "r"), s!"{r.ty} s = t.scaled(c);", say (r.view "s")] [Row.shown (op .add (v 0) (v 1)), Row.shown (op .add (op .mul (v 0) (v 2)) (v 1))],
    operated "largest" r [r.ord, fn "<T: Ord> T run_largest(T[] xs)" ["T m = xs[0];", "for (int i = 1; i < xs.len(); i++) { if (m < xs[i]) { m = xs[i]; } }", "return m;"]]
      ([s!"{r.ty}[] xs = [];"] ++ ns.map (fun n => s!"xs.push({r.lit (v n)});") ++ [s!"{r.ty} r = run_largest(xs);", say (r.view "r")]) [Row.shown (big (ns.map v))]]

def rowCases (r : Row) : List ExecCase := binOps.flatMap (opCases r) ++ treeCases r ++ orderCases r ++ conditionCases r ++ shapeCases r

end CmVerify.Items.Cm.Gen05
