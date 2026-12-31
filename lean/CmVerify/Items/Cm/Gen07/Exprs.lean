import CmVerify.Items.Cm.Gen07.Base

/-!
# CM-GEN-07 の、定数マクロを使う式の検査

マクロの参照は、宣言の型の値として計算する（`macro utiny M = 5;` の `~M` は `250` になり、`int` の計算の `-6` にはならない）。
式の値は `auto` の変数で受けて、式の型も確かめる。

- `expr_<演算>_<型>_<書き方>`: マクロと変数、マクロとマクロの演算
  - `mixed` は、`int` の変数か `long` の変数との演算
  - 値を規定しない式（あふれと、幅が同じで符号の有無が違う組）は、入れない
- `chain_<名前>`: ほかのマクロと `const` から作るマクロ（宣言の型への変換を、段ごとに行う）
-/

namespace CmVerify.Items.Cm.Gen07

open CmVerify.Gen
open CmVerify.Gen.Constant
open CmVerify.Spec
open CmVerify.Spec.Constant

/-- 値を持つ変数の名前と参照 -/
def varName (e : Expr) : String := "v_" ++ leafStem e
def var (e : Expr) : Expr := .ref (varName e)

/-- 式の中の変数の値（`vs`）から作る環境 -/
def envFor (vs : List Expr) : Env := vs.filterMap fun e => match eval [] e with | .val v => some (varName e, v) | _ => none

/-- 値の型 -/
def tyOf : Out → Option Ty
  | .val (.num (.known t) _) => some (.int t)
  | .val (.bool _) => some .bool
  | .val (.flt t _) => some (.flt t)
  | _ => none

/-- 式の検査の1つのまとまり（`vars` は変数の値、`exprs` の葉はマクロになる） -/
structure Terms where
  name : String
  vars : List Expr := []
  exprs : List Expr
  deriving Inhabited

/-- まとまりから検査を作る（値が決まらない式は除く） -/
def Terms.case (g : Terms) (ty : Ty) (f : Form) : ExecCase :=
  let env := envFor g.vars
  let rows := g.exprs.filterMap fun e => (tyOf (eval env e)).map fun t => (t, e)
  let used := dedup (rows.flatMap fun (_, e) => leavesAll e)
  let names := dedup (rows.flatMap fun (_, e) => Macro.names e)
  { name := s!"expr_{g.name}_{ty.name}_{f.tag}"
    decls := used.map (macroDecl f) ++ dedup (rows.flatMap fun (t, _) => helpers t)
    body := (g.vars.filter fun v => names.contains (varName v)).map (fun v => s!"{(leafTy v).name} {varName v} = {litLeaf v};") ++
      rows.zipIdx.map (fun ((_, e), i) => s!"auto r{i} = {renderTop (macroLeaf f) e};") ++ rows.zipIdx.map fun ((t, _), i) => printOf t s!"r{i}"
    expect := rows.map fun (t, e) => lineOf t (renderTop (macroLeaf f) e) (eval env e) }

/-- 整数の型の、演算ごとのまとまり -/
def intTerms (t : IntTy) : List Terms :=
  let w : Int := t.width
  let hi := t.maxVal
  let top : Int := if t.signed then t.minVal else 2 ^ (t.width - 1)
  let n := fun (v : Int) => Expr.num t v
  let x := fun (v : Int) => var (n v)
  let vs := fun (l : List Int) => l.map n
  let b := fun (op : BinOp) (p q : Expr) => Expr.bin op p q
  let c := fun (op : CmpOp) (p q : Expr) => Expr.cmp op p q
  let i := fun (v : Int) => Expr.num .int v
  let l := fun (v : Int) => Expr.num .long v
  [ { name := "add", vars := vs [5, hi - 9], exprs := [b .add (n (hi - 9)) (x 5), b .add (x (hi - 9)) (n 5), b .sub (n hi) (x 5), b .sub (x 5) (n 5), b .add (n top) (x 5), b .sub (n hi) (n 7)] ++
        (if t.signed then [b .add (n top) (n hi), b .sub (x 5) (n hi)] else [b .sub (n hi) (n top)]) },
    { name := "mul", vars := vs [2, 3, hi / 4], exprs := [b .mul (n (hi / 2)) (x 2), b .mul (x (hi / 4)) (n 3), b .mul (n (hi / 3)) (n 3), b .mul (n 0) (x 3)] ++ (if t.signed then [b .mul (n (top / 2)) (x 2), b .mul (n (-1)) (n hi)] else [b .mul (n top) (n 1)]) },
    { name := "div", vars := vs [2, 10, hi], exprs := [b .div (n hi) (x 2), b .mod (n hi) (x 10), b .div (x hi) (n 7), b .mod (x hi) (n 7), b .div (n top) (x 10), b .mod (n top) (x 10), b .div (n hi) (n 3)] ++
        (if t.signed then [b .div (n (-7)) (x 2), b .mod (n (-7)) (x 2)] else []) },
    { name := "bits", vars := vs [hi, 6], exprs := [b .band (n top) (x hi), b .bor (n top) (x 6), b .bxor (n hi) (x hi), b .bxor (n 5) (x 6), b .band (n 13) (x 6), b .bor (x 6) (n top), b .bxor (n top) (n hi)] },
    { name := "shift", vars := vs [1, 3, w - 1, top], exprs := [b .shl (n 1) (x (w - 1)), b .shl (n 1) (n w), b .shl (n 5) (x 3), b .shr (n top) (x 1), b .shr (n hi) (x 3), b .shr (n top) (x (w - 1)), b .shl (x 1) (n (w - 2)), b .shr (x top) (n 4)] },
    { name := "unary", exprs := [.un .neg (n 5), .un .neg (n top), .un .bnot (n 5), .un .bnot (n 0), .un .bnot (n hi), .un .bnot (n top), .un .neg (.un .bnot (n 5))] },
    { name := "compare", vars := vs [0, 5, hi, top], exprs := [c .lt (n top) (x 0), c .gt (n hi) (x 0), c .eq (n hi) (x hi), c .ne (n hi) (x hi), c .le (n top) (x top), c .ge (n 5) (x 5), c .gt (n top) (x hi), c .lt (x 5) (n hi), c .eq (n top) (n hi), c .le (x top) (n 5)] },
    { name := "mixed", vars := [i 5, i (-3), i 100, l 5, l (-3), l 6000000000], exprs := [b .add (n 7) (var (i 5)), b .mul (n 100) (var (i 100)), b .sub (var (i 5)) (n 7), b .div (n hi) (var (i 5)), b .shl (n 1) (var (i 5)), c .gt (n hi) (var (i 5)),
        b .add (n hi) (var (l 5)), b .mul (n 7) (var (l 6000000000)), b .sub (var (l 6000000000)) (n top), b .mod (var (l 6000000000)) (n 7), c .lt (n hi) (var (l 6000000000)), b .add (n top) (var (l (-3))), b .add (n 5) (var (i (-3)))] },
    { name := "nested", vars := vs [2, 5] ++ [.bool true, .bool false], exprs := [b .div (b .add (n (hi - 9)) (x 5)) (x 2), b .add (b .div (n hi) (n 7)) (b .mod (n hi) (n 7)), .un .bnot (b .band (n 13) (x 5)), .cond (var (.bool true)) (n hi) (x 5), .cond (var (.bool false)) (n hi) (n top),
        .cond (c .gt (n hi) (x 5)) (b .shr (n hi) (n 1)) (x 2), .cast (.int .long) (b .sub (n hi) (n 5)), .cast (.int .int) (b .shr (n top) (x 2))] } ]

/-- 整数の外の型の、演算ごとのまとまり -/
def restTerms : List (Ty × Terms) :=
  let v := fun (e : Expr) => var e
  let t := Expr.bool true
  let u := Expr.bool false
  let k := fun (c : Int) => Expr.num .char c
  (floatTypes.flatMap fun f =>
    let n := fun (a : Int) (b : Nat) => fl f a b
    let vs := [n 5 1, n 3 2, n 12 0]
    [ (Ty.flt f, ({ name := "calc", vars := vs, exprs := [.bin .add (n 3 1) (v (n 5 1)), .bin .sub (n 12 0) (v (n 3 2)), .bin .mul (n 5 2) (v (n 12 0)), .bin .div (v (n 12 0)) (n 1 1), .bin .div (n 12 0) (n 3 1), .bin .mul (n 5 2) (n 5 2)] ++ (if f.nonNeg then [] else [.un .neg (n 3 1), .bin .add (n (-9) 2) (v (n 3 2))]) } : Terms)),
      (Ty.flt f, { name := "compare", vars := vs, exprs := [.cmp .lt (n 3 1) (v (n 5 1)), .cmp .gt (n 3 1) (v (n 5 1)), .cmp .eq (n 5 1) (v (n 5 1)), .cmp .ne (n 3 1) (v (n 3 2)), .cmp .ge (n 12 0) (n 3 1), .cmp .le (v (n 12 0)) (n 3 1)] }),
      (Ty.flt f, { name := "nested", vars := vs ++ [t], exprs := [.bin .mul (.bin .add (n 3 1) (v (n 5 1))) (n 1 1), .cond (v t) (n 3 1) (v (n 5 1)), .cast (.int .int) (.bin .mul (n 5 1) (v (n 12 0)))] }) ]) ++
  [ (Ty.bool, { name := "logic", vars := [t, u], exprs := [.lnot t, .lnot u, .land t (v t), .land (v t) u, .lor u (v u), .lor (v u) t, .land t (.lnot u), .cmp .eq t (v t), .cmp .ne u (v u), .cond t (v u) (v t), .cond u (v u) (v t)] }),
    (Ty.int .char, { name := "compare", vars := [k 66, k 122], exprs := [.cmp .lt (k 65) (v (k 66)), .cmp .eq (k 122) (v (k 122)), .cmp .ge (v (k 66)) (k 67), .cmp .ne (k 65) (k 66)] }),
    (Ty.int .char, { name := "code", vars := [.num .int 2], exprs := [.bin .add (.cast (.int .int) (k 65)) (v (.num .int 2)), .cast (.int .char) (.bin .add (.cast (.int .int) (k 65)) (v (.num .int 2)))] }) ]

/-- ほかのマクロと `const` から作るマクロ（`fixed` の名前は `const` で宣言する） -/
structure Chain where
  name : String
  fixed : List String := []
  decls : List Constant.Decl
  deriving Inhabited

/-- `int` の値と、ほかの型の値 -/
private def num (t : IntTy) (v : Int) : Expr := .num t v

/-- 連鎖のリテラルの書き方（`int` の範囲を超える値も、型を付けずに書く） -/
def plainLeaf : Expr → String
  | .num .char v => s!"({v} as char)"
  | .num _ v => if v < 0 then s!"({intText v})" else intText v
  | e => litLeaf e

/-- 式の形（`lits` は、リテラルだけの初期化子を持つマクロを使うかどうか） -/
def chains (lits : Bool) : List Chain :=
  -- リテラルだけの初期化子と、同じ値を作る式の初期化子
  let made := fun (t : IntTy) (v : Int) => if lits then num t v else .cast (.int t) (num t v)
  let d := fun (n : String) (t : IntTy) (e : Expr) => ({ name := n, ty := .int t, init := e } : Constant.Decl)
  let r := Expr.ref
  let add := Expr.bin .add; let mul := Expr.bin .mul; let shl := Expr.bin .shl; let sub := Expr.bin .sub
  [ { name := "int", decls := [d "A" .int (made .int 5), d "B" .int (mul (r "A") (num .int 2)), d "D" .int (add (r "B") (r "A"))] },
    { name := "long", decls := [d "A" .long (made .long 3000000000), d "B" .long (mul (r "A") (num .int 2)), d "D" .long (sub (r "B") (r "A"))] },
    { name := "shift", decls := [d "ONE" .long (made .long 1), d "BIT" .long (shl (r "ONE") (num .int 40)), d "MASK" .long (sub (r "BIT") (r "ONE"))] },
    { name := "invert", decls := [d "M" .utiny (made .utiny 5), d "WIDE" .int (.un .bnot (r "M")), d "NARROW" .utiny (.un .bnot (r "M"))] },
    { name := "widen", decls := [d "S" .short (made .short 300), d "I" .int (mul (r "S") (num .int 300)), d "L" .long (mul (.cast (.int .long) (r "I")) (r "I"))] },
    { name := "unsigned", decls := [d "U" .uint (made .uint 4000000000), d "HALF" .uint (.bin .div (r "U") (num .uint 2)), d "SHIFTED" .uint (.bin .shr (r "U") (num .int 4))] },
    { name := "mixed_const", fixed := ["K"], decls := [d "A" .int (made .int 5), d "K" .int (mul (r "A") (num .int 3)), d "B" .int (add (r "K") (num .int 1))] },
    { name := "pick", decls := [{ name := "ON", ty := .bool, init := if lits then .bool true else .cmp .gt (num .int 2) (num .int 1) }, { name := "OFF", ty := .bool, init := .lnot (r "ON") }, d "P" .int (.cond (r "ON") (num .int 10) (num .int 20)), d "Q" .int (.cond (r "OFF") (num .int 10) (num .int 20))] },
    { name := "double", decls := [{ name := "H", ty := .flt .double, init := fl .double 1 1 }, { name := "Q", ty := .flt .double, init := mul (r "H") (r "H") }, { name := "N", ty := .int .int, init := .cast (.int .int) (.bin .div (fl .double 3 0) (r "H")) }] },
    { name := "char", decls := [d "A" .char (num .char 65), d "CODE" .int (.cast (.int .int) (r "A")), d "NEXT" .char (.cast (.int .char) (add (r "CODE") (num .int 1)))] } ]

/-- 連鎖から検査を作る（マクロの名前は、連鎖ごとに変える） -/
def Chain.case (c : Chain) (lits : Bool) : ExecCase :=
  let tag := c.name ++ (if lits then "_bare" else "_made")
  let long := fun (n : String) => s!"{n}_{tag}"
  let leaf := fun (e : Expr) => match e with | .ref n => long n | .num t v => if lits || t == .int then plainLeaf (.num t v) else litLeaf (.num t v) | e => litLeaf e
  let outs := Constant.declare [] c.decls
  { name := s!"chain_{tag}"
    decls := c.decls.map (fun d => s!"{if c.fixed.contains d.name then "const" else "macro"} {d.ty.name} {long d.name} = {renderTop leaf d.init};") ++ dedup (c.decls.flatMap fun d => helpers d.ty)
    body := c.decls.map fun d => printOf d.ty (long d.name)
    expect := outs.map fun (n, o) => lineOf ((c.decls.find? (·.name == n)).map (·.ty) |>.getD .bool) n o }

def exprCases : List ExecCase :=
  (Form.all.flatMap fun f => intTypes.flatMap fun t => (intTerms t).map (·.case (.int t) f)) ++
  (Form.all.flatMap fun f => restTerms.map fun (t, g) => g.case t f) ++
  [true, false].flatMap fun lits => (chains lits).map (·.case lits)

-- どのまとまりも、`mixed` のほかは、全ての式の値が決まる
#guard intTypes.all fun t => (intTerms t).all fun g => g.name == "mixed" || (g.case (.int t) .bare).expect.length == g.exprs.length
#guard restTerms.all fun (t, g) => (g.case t .made).expect.length == g.exprs.length
#guard exprCases.all fun c => !c.expect.isEmpty && c.expect.all fun l => !l.isUnspec
#guard (((intTerms .utiny).getD 5 default).case (.int .utiny) .bare).expect.map (·.text) == ["251", "128", "250", "255", "0", "127", "6"]
#guard (((intTerms .long).getD 4 default).case (.int .long) .bare).body.drop 4 |>.take 2 |> (· == ["auto r0 = B_long_1 << v_long_63;", "auto r1 = B_long_1 << B_long_64;"])
#guard ((chains true).map fun c => (c.case true).expect.map (·.text)) == [
  ["5", "10", "15"], ["3000000000", "6000000000", "3000000000"], ["1", "1099511627776", "1099511627775"], ["5", "250", "250"], ["300", "90000", "8100000000"],
  ["4000000000", "2000000000", "250000000"], ["5", "15", "16"], ["true", "false", "10", "20"], ["4602678819172646912", "4598175219545276416", "6"], ["65", "65", "66"] ]

end CmVerify.Items.Cm.Gen07
