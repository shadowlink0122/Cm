import CmVerify.Items.Cm.Call07.Kinds

/-!
# CM-CALL-07 の、演算子の定義の形と、構造体の種類を変える検査

- `form_` — 全ての演算子、複合代入、比較を、`impl T` の中に直接定義した形と、`impl T for Add` のようにインターフェースを指定した形の両方で確かめる
- `kind_` — 構造体の種類（大きさ、フィールドの型、入れ子、配列）を変えて確かめる
- `right_` — 右の値の型が、左の構造体と違う演算子を確かめる（定義の形は、型の表の順に、インターフェースを指定する形と、直接の形を交互に使う）
- `random_` — 疑似乱数で作った、優先順位の混ざった式を確かめる
-/

namespace CmVerify.Items.Cm.Call07

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Operator

/-- 値を持つ変数の宣言 -/
def Kind.var (k : Kind) (x : String) (n : Nat) : String := s!"{k.name} {x} = {k.litAt n};"

/-- 名前だけが違う同じ構造体（1つのプログラムに、定義の形の違う2つを並べるために使う） -/
def Kind.named (k : Kind) (n : String) : Kind := { k with name := n }

/-- 比較の値 -/
def Kind.cmpVal (k : Kind) (op : CmpOp) (a b : Nat) : Bool := (Operator.compare k.defs op (k.val a) (k.val b)).getD false

/-- 定義の形を変えて確かめる構造体（`iface` は、インターフェースを指定する形かどうか） -/
def formKinds : List (Kind × Bool) :=
  [(small, false), (small.named "SmallFor", true), (large, false), (large.named "LargeFor", true)]

/-- 二項演算の検査（関数の仮引数の値と、リテラルを直接書いた式。演算の後の被演算子も出力する） -/
def arithCase (k : Kind) (iface : Bool) (op : BinOp) : ExecCase :=
  let f := s!"use_{op.name}_{k.name}"
  { name := s!"form_{k.name}_{op.name}"
    decls := k.allDecls iface ++ [s!"{k.name} {f}({k.name} l, {k.name} r) \{ return l {op.symbol} r; }"]
    body := [ k.var "a" 0, k.var "b" 1, k.put "ab" s!"{f}(a, b)", k.put "ba" s!"{f}(b, a)",
      s!"{k.name} c = {k.litAt 2} {op.symbol} {k.litAt 1};", k.put "lit" "c", k.put "a" "a", k.put "b" "b"]
    expect := [line "ab" (k.ap op (k.val 0) (k.val 1)), line "ba" (k.ap op (k.val 1) (k.val 0)),
      line "lit" (k.ap op (k.val 2) (k.val 1)), line "a" (k.val 0), line "b" (k.val 1)] }

/-- 複合代入の検査（ローカル変数と、仮引数。右の値と、呼び出し元の変数は変わらない） -/
def compoundCase (k : Kind) (iface : Bool) (op : BinOp) : ExecCase :=
  let f := s!"grow_{op.name}_{k.name}"
  let v1 := compound (k.ap op) (k.val 0) (k.val 1)
  { name := s!"form_{k.name}_{op.name}_assign"
    decls := k.allDecls iface ++ [s!"{k.name} {f}({k.name} l, {k.name} r) \{ l {op.symbol}= r; return l; }"]
    body := [ k.var "v" 0, k.var "w" 1, s!"v {op.symbol}= w;", k.put "v" "v", s!"v {op.symbol}= {k.litAt 2};", k.put "v" "v",
      k.put "param" s!"{f}(w, v)", k.put "v" "v", k.put "w" "w"]
    expect :=
      let v2 := compound (k.ap op) v1 (k.val 2)
      [line "v" v1, line "v" v2, line "param" (compound (k.ap op) (k.val 1) v2), line "v" v2, line "w" (k.val 1)] }

/-- 比較の検査（値の全ての組を、配列とループで回す。リテラルを直接書いた式も1つ置く） -/
def compareCase (k : Kind) (iface : Bool) (op : CmpOp) : ExecCase :=
  let f := s!"is_{op.name}_{k.name}"
  { name := s!"form_{k.name}_{op.name}"
    decls := k.allDecls iface ++ [s!"bool {f}({k.name} l, {k.name} r) \{ return l {op.symbol} r; }"]
    body := [ s!"{k.name}[3] xs = [{k.litAt 0}, {k.litAt 1}, {k.litAt 2}];",
      "for (int i = 0; i < 3; i++) { for (int j = 0; j < 3; j++) { println(\"{i} {j} {" ++ f ++ "(xs[i], xs[j])}\"); } }",
      s!"bool c = {k.litAt 1} {op.symbol} {k.litAt 0};", "println(\"lit {c}\");"]
    expect := (List.range 3).flatMap (fun a => (List.range 3).map fun b => .exact s!"{a} {b} {k.cmpVal op a b}") ++
      [.exact s!"lit {k.cmpVal op 1 0}"] }

/-- 定義の形を変える検査（1つの構造体） -/
def formCasesOf (k : Kind) (iface : Bool) : List ExecCase :=
  ops.map (arithCase k iface) ++ ops.map (compoundCase k iface) ++ cmps.map (compareCase k iface)

/-- 1つの種類の構造体の検査（`n` は種類の番号で、使う演算子と、定義の形を、種類ごとに変える） -/
def kindCasesOf (n : Nat) (k : Kind) : List ExecCase :=
  let op1 := ops[n % 10]!
  let op2 := ops[(n + 3) % 10]!
  let op3 := ops[(n + 7) % 10]!
  let decls := k.decls ++ [k.showDecl] ++ k.implDecls (n % 2 == 0) [op1, op2, op3]
  let xs := s!"{k.name}[3] xs = [{k.litAt 0}, {k.litAt 1}, {k.litAt 2}];"
  let tree : Expr Obj := .bin op1 (.bin op2 (.leaf "a" (k.val 0)) (.leaf "b" (k.val 1))) (.bin op3 (.leaf "c" (k.val 2)) (.leaf "a" (k.val 0)))
  [ { name := s!"kind_{k.name}_{op1.name}"
      decls := decls ++ [s!"{k.name} join_{k.name}({k.name} l, {k.name} r) \{ return l {op1.symbol} r; }"]
      body := [xs, "for (int i = 0; i < 3; i++) { " ++ k.put "r" s!"join_{k.name}(xs[i], xs[(i + 1) % 3])" ++ " }",
        k.put "kept" "xs[1]"]
      expect := (List.range 3).map (fun i => line "r" (k.ap op1 (k.val i) (k.val ((i + 1) % 3)))) ++ [line "kept" (k.val 1)] },
    { name := s!"kind_{k.name}_{op2.name}_assign"
      decls := decls
      body := [xs, k.var "acc" 1, s!"for (int i = 0; i < 3; i++) \{ acc {op2.symbol}= xs[i]; }", k.put "acc" "acc"]
      expect := [line "acc" ((List.range 3).foldl (fun acc i => compound (k.ap op2) acc (k.val i)) (k.val 1))] },
    { name := s!"kind_{k.name}_tree"
      decls := decls
      body := [k.var "a" 0, k.var "b" 1, k.var "c" 2, s!"{k.name} r = {tree.source};", k.put "r" "r", k.put "a" "a"]
      expect := [line "r" ((tree.eval k.defs).getD []), line "a" (k.val 0)] },
    { name := s!"kind_{k.name}_compare"
      decls := decls ++ [s!"void ranks_{k.name}({k.name} l, {k.name} r) \{ println(\"" ++
        " ".intercalate (cmps.map fun op => "{l " ++ op.symbol ++ " r}") ++ "\"); }"]
      body := [xs, "for (int i = 0; i < 3; i++) { for (int j = 0; j < 3; j++) { " ++ s!"ranks_{k.name}(xs[i], xs[j]);" ++ " } }"]
      expect := (List.range 3).flatMap fun a => (List.range 3).map fun b =>
        .exact (" ".intercalate (cmps.map fun op => toString (k.cmpVal op a b))) } ]

/-- 種類の検査の全て -/
def kindCases (ks : List Kind) (base : Nat) : List ExecCase := ks.zipIdx.flatMap fun (k, n) => kindCasesOf (base + n) k

/-- 右の値の型（名前、Cmの型、2つの値の式、`long` へ直す式、その値） -/
structure Right where
  name : String
  ty : String
  decls : List String := []
  exprs : List String
  toLong : String → String
  vals : List Int

/-- 右の値の型の表（4.2節: 右辺の型は、実装ごとに異なってよい） -/
def rights : List Right :=
  [ ⟨"int", "int", [], ["3", "-70001"], fun x => s!"({x} as long)", [3, -70001]⟩,
    ⟨"long", "long", [], ["5000000001", "-8"], id, [5000000001, -8]⟩,
    ⟨"utiny", "utiny", [], ["200", "7"], fun x => s!"({x} as long)", [200, 7]⟩,
    ⟨"double", "double", [], ["1099511627776.25", "-1000.25"], fun x => s!"(({x} * 4.0) as long)", [4398046511105, -4001]⟩,
    ⟨"float", "float", [], ["0.75", "-3.5"], fun x => s!"(((({x} as double) * 4.0)) as long)", [3, -14]⟩,
    ⟨"string", "string", [], ["\"abcd\"", "\"\""], fun x => s!"({x}.len() as long)", [4, 0]⟩,
    ⟨"bool", "bool", [], ["true", "false"], fun x => s!"({x} ? 91 as long : 17 as long)", [91, 17]⟩,
    ⟨"enum", "Step", ["enum Step { Low = 4, High = 900 }"], ["Step::High", "Step::Low"], fun x => s!"(({x} as int) as long)", [900, 4]⟩,
    ⟨"struct", "Shift", ["struct Shift { long dx; int dy; string why; }"],
      ["Shift{dx: 6000000001, dy: 2, why: \"w\"}", "Shift{dx: -1, dy: 0, why: \"\"}"], fun x => s!"({x}.dx + ({x}.dy as long))", [6000000003, -1]⟩,
    ⟨"slice", "int[]", [], ["[4, 5, 6]", "[-9]"], fun x => s!"(({x}[0] as long) * 10 + ({x}.len() as long))", [43, -89]⟩,
    ⟨"ulong", "ulong", [], ["9000000000000000001", "8"], fun x => s!"(({x} / 1000000000) as long)", [9000000000, 0]⟩ ]

/-- 右の値の型が違う演算子の検査（二項演算と複合代入。演算子と、定義の形は、型ごとに変える） -/
def rightCasesOf (n : Nat) (r : Right) : List ExecCase :=
  let op := ops[(n * 3 + 2) % 10]!
  let t := s!"By_{r.name}"
  let decl := r.decls ++ [s!"struct {t} \{ long n; int c; }",
    s!"impl {t}{if n % 2 == 0 then " for " ++ ifaceOf op else ""} \{\n    operator {t} {op.symbol}({r.ty} k) \{ return {t}\{n: self.n * 3 - {r.toLong "k"}, c: self.c + 1}; }\n}"]
  let step (v : Int × Int) (k : Int) : Int × Int := (v.1 * 3 - k, v.2 + 1)
  let show' (tag : String) := "println(\"" ++ tag ++ " {v.n} {v.c}\");"
  let out (tag : String) (v : Int × Int) : Line := .exact s!"{tag} {v.1} {v.2}"
  let v1 := step (4000000001, 7) r.vals[0]!
  let w1 := compound step v1 r.vals[1]!
  let init := [s!"{t} v = {t}\{n: 4000000001, c: 7};", s!"{r.ty} k0 = {r.exprs[0]!};", s!"{r.ty} k1 = {r.exprs[1]!};"]
  [ { name := s!"right_{r.name}_{op.name}"
      decls := decl ++ [s!"{t} mixed_{r.name}({t} l, {r.ty} k) \{ return l {op.symbol} k; }"]
      body := init ++ [s!"{t} u = v {op.symbol} k0;", "println(\"u {u.n} {u.c}\");", s!"{t} w = mixed_{r.name}(u, k1);", "println(\"w {w.n} {w.c}\");",
        show' "v"]
      expect := [out "u" v1, out "w" w1, out "v" (4000000001, 7)] },
    { name := s!"right_{r.name}_{op.name}_assign"
      decls := decl
      body := init ++ [s!"v {op.symbol}= k0;", show' "v", s!"v {op.symbol}= k1;", show' "v"]
      expect := [out "v" v1, out "v" w1] } ]

/-- 右の値の型が違う演算子の検査の全て -/
def rightCases : List ExecCase := rights.zipIdx.flatMap fun (r, n) => rightCasesOf n r

/-- 今の `cm` で結果のフィールドが失われる、右の値の型（8バイトの整数と、浮動小数） -/
def lostRights : List String := ["long", "double", "float", "ulong"]

/-- 今の `cm` で結果のフィールドが失われる検査かどうか（結果の一時の領域の外へも書くので、検査ごとに別のプログラムにする） -/
def isLostRight (c : ExecCase) : Bool := lostRights.any fun t => c.name.startsWith s!"right_{t}_"

/-- 右の値の型が違う演算の結果を、変数に入れずに引数へ直接渡す検査 -/
def rightArgumentCase : ExecCase :=
  { name := "right_long_argument"
    decls := ["struct Paid { long yen; int count; }", "impl Paid for Add {\n    operator Paid +(long yen) { return Paid{yen: self.yen + yen, count: self.count + 1}; }\n}",
      "void show_paid(Paid p) { println(\"{p.yen} {p.count}\"); }"]
    body := ["Paid a = Paid{yen: 100, count: 7};", "long pay = 5000000050;", "show_paid(a + pay);"], expect := [.exact "5000000150 8"] }

/-- 表に無い整数の型を、右の値の型にした検査 -/
def rightIntegerCase : ExecCase :=
  let types : List (String × String × Int × BinOp) :=
    [("uint", "4000000003", 4000000003, .add), ("short", "-30001", -30001, .sub), ("char", "'A'", 65, .bxor), ("isize", "-7000000001", -7000000001, .bor), ("usize", "7000000002", 7000000002, .shr),
      ("tiny", "-100", -100, .mul), ("ushort", "65001", 65001, .div)]
  { name := "right_other_integers"
    decls := ["struct ByOther { long n; int c; }", "impl ByOther {\n" ++ "\n".intercalate (types.map fun (t, _, _, op) =>
      s!"    operator ByOther {op.symbol}({t} k) \{ return ByOther\{n: self.n * 3 - (k as long), c: self.c + 1}; }") ++ "\n}"]
    body := "ByOther v = ByOther{n: 4000000001, c: 7};" :: types.flatMap fun (t, e, _, op) =>
      [s!"{t} k_{t} = {e};", s!"ByOther r_{t} = v {op.symbol} k_{t};", "println(\"{r_" ++ t ++ ".n} {r_" ++ t ++ ".c}\");"]
    expect := types.map fun (_, _, k, _) => .exact s!"{4000000001 * 3 - k} 8" }

/-- 負の値を持たない浮動小数の型を、右の値の型にした検査（値は `1/4` の倍数だけを使い、4倍した整数で計算する） -/
def rightRealCase : ExecCase :=
  let types : List (String × String × Int × BinOp) := [("ufloat", "2.75", 11, .mod), ("udouble", "1099511627776.25", 4398046511105, .band)]
  { name := "right_other_reals"
    decls := ["struct ByReal { long n; int c; }", "impl ByReal {\n" ++ "\n".intercalate (types.map fun (t, _, _, op) =>
      s!"    operator ByReal {op.symbol}({t} k) \{ return ByReal\{n: self.n * 3 - (((k as double) * 4.0) as long), c: self.c + 1}; }") ++ "\n}"]
    body := "ByReal v = ByReal{n: 4000000001, c: 7};" :: types.flatMap fun (t, e, _, op) =>
      [s!"{t} k_{t} = {e};", s!"ByReal r_{t} = v {op.symbol} k_{t};", "println(\"{r_" ++ t ++ ".n} {r_" ++ t ++ ".c}\");"]
    expect := types.map fun (_, _, k, _) => .exact s!"{4000000001 * 3 - k} 8" }

/-- 右の値の型より小さい構造体の検査（4バイトの構造体と、8バイトの右の値） -/
def rightSmallCases : List ExecCase :=
  let mk (t lit op body : String) (value : Int) : ExecCase :=
    let n := s!"Tenth_{t}"
    { name := s!"right_small_{t}"
      decls := [s!"struct {n} \{ int v; }", s!"impl {n} \{\n    operator {n} {op}({t} k) \{ return {n}\{v: {body}}; }\n}"]
      body := [s!"{n} a = {n}\{v: 10};", s!"{t} k = {lit};", s!"{n} r = a {op} k;", "println(\"{r.v}\");"]
      expect := [.exact (toString value)] }
  [mk "double" "1.75" "*" "((self.v as double) * k * 4.0) as int" 70, mk "long" "5" "+" "self.v + (k as int)" 15]

/-- 右の値に、宣言した型より幅の狭い値を書く検査（10.3節の「拡大」の変換が入る） -/
def widenCases : List ExecCase :=
  [ { name := "right_widened"
      decls := ["struct ByWide { long n; int c; }", "impl ByWide {\n    operator ByWide +(long k) { return ByWide{n: k, c: self.c + 1}; }\n    operator ByWide -(double k) { return ByWide{n: (k * 4.0) as long, c: self.c + 2}; }\n}",
        "ByWide widen_int(ByWide l, int k) { return l + k; }", "ByWide widen_uint(ByWide l, uint k) { return l + k; }", "ByWide widen_real(ByWide l, int k) { return l - k; }"]
      body := ["ByWide v = ByWide{n: 1, c: 7};", "ByWide a = widen_int(v, -5);", "ByWide b = widen_uint(v, 4000000001);", "ByWide c = widen_real(v, -7);", "ByWide d = v + -5;",
        "println(\"{a.n} {a.c} {b.n} {b.c} {c.n} {c.c} {d.n} {d.c}\");"]
      expect := [.exact "-5 8 4000000001 8 -28 9 -5 8"] } ]

/-- 疑似乱数の並びから、`depth` 段までの式の木を作る（使った残りも返す） -/
def randomExpr (k : Kind) : Nat → List Nat → Expr Obj × List Nat
  | 0, rs => leafOf rs
  | d + 1, rs =>
    match rs with
    | r :: rest =>
      if r % 5 == 0 then leafOf rest
      else
        let (l, rest) := randomExpr k d rest
        let (e, rest) := randomExpr k d rest
        (.bin ops[r / 5 % 10]! l e, rest)
    | [] => leafOf []
where
  leafOf : List Nat → Expr Obj × List Nat
    | r :: rest => (.leaf ["a", "b", "c"][r % 3]! (k.val (r % 3)), rest)
    | [] => (.leaf "a" (k.val 0), [])

/-- 疑似乱数で作った式の検査（1件に、値の式を1つと、その比較を1つ置く） -/
def randomCases (level : Level) (seed : Nat) : List ExecCase :=
  let count := if level == .full then 60 else 12
  (List.range count).map fun n =>
    let k := if n % 2 == 0 then small else large
    let (x, rest) := randomExpr k 3 (randoms (seed * 1000 + n) 80)
    -- 演算子が1つも無い式を避けるために、いちばん外側に演算子を1つ置く
    let x : Expr Obj := .bin ops[n % 10]! x (.leaf "b" (k.val 1))
    let (y, _) := randomExpr k 2 rest
    let c : Cond Obj := .cmp cmps[n % 6]! x y
    { name := s!"random_{n}"
      decls := k.allDecls (n % 4 < 2)
      body := [k.var "a" 0, k.var "b" 1, k.var "c" 2, s!"{k.name} r = {x.source};", k.put "r" "r", s!"bool t = {c.source};", "println(\"{t}\");"]
      expect := [line "r" ((x.eval k.defs).getD []), .exact (toString ((c.eval k.defs).getD false))] }

-- 比較の式の強さは、ビットの演算子より強いので、生成する式には括弧が付く（`a & b == c` と書かない）
#guard (Cond.cmp .eq (.bin .bor (.leaf "a" small) (.leaf "b" small)) (.leaf "c" small)).source == "(a | b) == c"
-- 全ての演算子を、右の型の違う検査で使う
#guard (dedup ((List.range rights.length).map fun n => (n * 3 + 2) % 10)).length == 10

end CmVerify.Items.Cm.Call07
