import CmVerify.Items.Cm.Op16.Places

/-!
# CM-OP-16 の、全ての入力についての証明

証明の対象は、次の3つの形の関数である。

- 同じ式を仮引数で計算する関数（`T f(S p0, S p1) { return p0 / p1; }`）: 全ての引数の値について、戻り値が意味論の値と同じになることを証明する
- リテラルだけの式を返す関数（`T f() { return 式; }`）: 戻り値が、同じ式の意味論の値と同じになることを証明する
- 関数の中の `const` を返す関数（`T f() { const T k = 式; return k; }`）: 同じく、戻り値が意味論の値と同じになることを証明する

定理に書く値は、次のように作る。

- 仮引数で計算する関数は、式の木から、演算ごとの定義（`Spec.Int`、`Spec.Mixed`、`Spec.Logic`）を組み合わせた式を作り、葉を定理の変数にする
- 定数を返す関数は、`Spec.Constant.initValue` で求めた値を、そのまま書く（実行の照合の期待値と同じ値である）

仮引数で計算する関数の証明が通らず、反例が出たときは、反例の値で関数を呼び、実行でも意味論の値と違うかどうかを確かめる。

次の形は、証明の対象にしない（実行の照合で確かめる）。

- グローバルの `const` とグローバル変数を読む関数（`-O0` のIRでは、グローバル変数からの読み出しになる）
- 配列を宣言する関数（`-O0` のIRでは、配列の領域をゼロで埋める呼び出しが入る）
- 浮動小数の式
- 仮引数で計算する関数のうち、次のもの
  - 幅が同じで符号の有無だけが違う整数の組の演算（結果の型の符号が決まらない）
  - 除算と剰余を、`&&`、`||`、三項演算子の中に書いた式（評価されない側の除算が実行時エラーにならないことを、式の木から書き分けない）
  - 32ビット以上の乗算を含む式（あふれの判定に2倍の幅の積を使うので、証明に時間がかかる）
-/

namespace CmVerify.Items.Cm.Op16

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Constant

/-- 定理に書く式 -/
structure Term where
  /-- 式の型 -/
  ty : Ty
  /-- 値のLeanの式（整数は `BitVec`、`bool` は `Bool`） -/
  val : String
  /-- 実行時エラーになる条件 -/
  panics : List String := []
  /-- 値を規定しない条件 -/
  unspecs : List String := []
  /-- 除算か剰余を含むかどうか -/
  divides : Bool := false
  deriving Repr, Inhabited

/-- `BinOp` の構成子の名前 -/
def binCtor : BinOp → String
  | .add => "add"
  | .sub => "sub"
  | .mul => "mul"
  | .div => "div"
  | .mod => "mod"
  | .band => "band"
  | .bor => "bor"
  | .bxor => "bxor"
  | .shl => "shl"
  | .shr => "shr"

/-- `UnOp` の構成子の名前 -/
def unCtor : UnOp → String
  | .neg => "neg"
  | .bnot => "bnot"

/-- `Mixed.Sign` の構成子の名前 -/
def signCtor : Mixed.Sign → String
  | .signed => "signed"
  | .unsigned => "unsigned"
  | .undecided => "undecided"

/--
式の木から、定理に書く式を作る（`leaf` は、葉の書き方）。
扱えない式（先頭の注釈に挙げた形）は `none` にする。
-/
def termOf (leaf : Expr → Option String) : Expr → Option Term
  | .num t v => (leaf (.num t v)).map fun s => { ty := .int t, val := s }
  | .bool b => (leaf (.bool b)).map fun s => { ty := .bool, val := s }
  | .flt _ _ => none
  | .ref _ => none
  | .un op a => do
    let x ← termOf leaf a
    match x.ty with
    | .int t => if t == .char then none else some { x with val := s!"(Spec.Int.unop .{unCtor op} {x.val})" }
    | _ => none
  | .lnot a => do
    let x ← termOf leaf a
    if x.ty == .bool then some { x with val := s!"(!{x.val})" } else none
  | .bin op a b => do
    let x ← termOf leaf a
    let y ← termOf leaf b
    match x.ty, y.ty with
    | .int ta, .int tb =>
      let divides := op == .div || op == .mod
      if ta == .char || tb == .char then none
      else if ta == tb then
        let r := s!"(Spec.Int.binop .{binCtor op} {ta.signed} {x.val} {y.val})"
        some { ty := .int ta, val := s!"{r}.val"
               panics := x.panics ++ y.panics ++ (if divides then [s!"{r}.panic"] else [])
               unspecs := x.unspecs ++ y.unspecs ++ [s!"{r}.unspec"]
               divides := x.divides || y.divides || divides }
      else if ta.width == tb.width then none
      else
        let rule := Mixed.intRule ta tb
        let r := s!"(Spec.Mixed.intBinop .{binCtor op} {ta.signed} {tb.signed} .{signCtor rule.result} .{signCtor rule.eval} {rule.width} {x.val} {y.val})"
        some { ty := .int (if ta.width > tb.width then ta else tb), val := s!"{r}.val"
               panics := x.panics ++ y.panics ++ (if divides then [s!"{r}.panic"] else [])
               unspecs := x.unspecs ++ y.unspecs ++ [s!"{r}.unspec"]
               divides := x.divides || y.divides || divides }
    | _, _ => none
  | .cmp op a b => do
    let x ← termOf leaf a
    let y ← termOf leaf b
    let both : Term := { ty := .bool, val := "", panics := x.panics ++ y.panics, unspecs := x.unspecs ++ y.unspecs
                         divides := x.divides || y.divides }
    match x.ty, y.ty with
    | .int ta, .int tb =>
      if ta == tb then some { both with val := s!"(Spec.Int.cmp .{op.name} {ta.signed} {x.val} {y.val})" }
      else
        let rule := Mixed.intRule ta tb
        let r := s!"(Spec.Mixed.intCmp .{op.name} {ta.signed} {tb.signed} .{signCtor rule.eval} {rule.width} {x.val} {y.val})"
        some { both with val := s!"{r}.val", unspecs := both.unspecs ++ [s!"{r}.unspec"] }
    | .bool, .bool =>
      match op with
      | .eq => some { both with val := s!"({x.val} == {y.val})" }
      | .ne => some { both with val := s!"({x.val} != {y.val})" }
      | _ => none
    | _, _ => none
  | .land a b => do
    let x ← termOf leaf a
    let y ← termOf leaf b
    if x.ty == .bool && y.ty == .bool && !x.divides && !y.divides then
      some { ty := .bool, val := s!"(Spec.Logic.land {x.val} {y.val})", unspecs := x.unspecs ++ y.unspecs }
    else none
  | .lor a b => do
    let x ← termOf leaf a
    let y ← termOf leaf b
    if x.ty == .bool && y.ty == .bool && !x.divides && !y.divides then
      some { ty := .bool, val := s!"(Spec.Logic.lor {x.val} {y.val})", unspecs := x.unspecs ++ y.unspecs }
    else none
  | .cond c a b => do
    let k ← termOf leaf c
    let x ← termOf leaf a
    let y ← termOf leaf b
    if k.ty == .bool && x.ty == y.ty && !k.divides && !x.divides && !y.divides then
      some { ty := x.ty, val := s!"(Spec.Logic.cond {k.val} {x.val} {y.val})", unspecs := k.unspecs ++ x.unspecs ++ y.unspecs }
    else none
  | .cast to a => do
    let x ← termOf leaf a
    match x.ty, to with
    | .int s, .int d => some { x with ty := to, val := s!"(Spec.Int.cast {s.signed} {d.width} {x.val})" }
    | .int _, .bool => some { x with ty := .bool, val := s!"(Spec.Int.toBool {x.val})" }
    | .bool, .int d => some { x with ty := to, val := s!"(Spec.Int.ofBool {d.width} {x.val})" }
    | .bool, .bool => some x
    | _, _ => none

/-- 値を、宣言の型（関数の戻り値の型）へ変換する（`Spec.Constant.store` と同じ決まり） -/
def storeTerm (to : Ty) (x : Term) : Option Term :=
  match to, x.ty with
  | .bool, .bool => some x
  | .int d, .int s =>
    if d == s then some x
    else if d == .char || s == .char then none
    else some { x with ty := to, val := s!"(Spec.Int.cast {s.signed} {d.width} {x.val})" }
  | _, _ => none

/-- 条件の論理和（条件が無ければ、偽） -/
def orAll : List String → String
  | [] => "false"
  | [x] => x
  | xs => "(" ++ " || ".intercalate xs ++ ")"

/-- 葉を、定理の変数にする（`bool` は `b<番号>`、整数は `x<番号>`） -/
def binderOf (l : Expr) (j : Nat) : String :=
  match l with
  | .bool _ => s!"b{j}"
  | _ => s!"x{j}"

/-- 関数を1回呼んで、結果を出力する文（IRに関数を残すため） -/
def callOf (ty : Ty) (name : String) (args : List String) : String :=
  printOf ty s!"{name}({", ".intercalate args})"

/-- 式の中の値の幅の最大（変換は、変換の先の幅も数える） -/
def maxWidth : Expr → Nat
  | .num t _ => t.width
  | .bool _ => 8
  | .flt t _ => t.fmt.width
  | .ref _ => 0
  | .un _ a => maxWidth a
  | .lnot a => maxWidth a
  | .bin _ a b => max (maxWidth a) (maxWidth b)
  | .cmp _ a b => max (maxWidth a) (maxWidth b)
  | .land a b => max (maxWidth a) (maxWidth b)
  | .lor a b => max (maxWidth a) (maxWidth b)
  | .cond c x y => max (maxWidth c) (max (maxWidth x) (maxWidth y))
  | .cast to a =>
    let w := match to with
      | .int t => t.width
      | .bool => 8
      | .flt t => t.fmt.width
    max w (maxWidth a)

/--
式が、幅が `w` ビット以上の乗算を含むかどうか。
乗算は、あふれの判定に2倍の幅の積を使うので、幅が広いと証明に時間がかかる（32ビットで数秒、64ビットで1分を超える）。
-/
def hasWideMul (w : Nat) : Expr → Bool
  | .bin op a b => (op == .mul && max (maxWidth a) (maxWidth b) ≥ w) || hasWideMul w a || hasWideMul w b
  | .un _ a => hasWideMul w a
  | .lnot a => hasWideMul w a
  | .cmp _ a b => hasWideMul w a || hasWideMul w b
  | .land a b => hasWideMul w a || hasWideMul w b
  | .lor a b => hasWideMul w a || hasWideMul w b
  | .cond c x y => hasWideMul w c || hasWideMul w x || hasWideMul w y
  | .cast _ a => hasWideMul w a
  | _ => false

/-- 証明の対象から外す乗算の幅 -/
def mulLimit : Nat := 32

/-- 式の葉を置き換える（`ls` の `j` 番目と同じ葉を、`vs` の `j` 番目にする） -/
def replaceLeaves (ls vs : List Expr) : Expr → Expr
  | .un op a => .un op (replaceLeaves ls vs a)
  | .lnot a => .lnot (replaceLeaves ls vs a)
  | .bin op a b => .bin op (replaceLeaves ls vs a) (replaceLeaves ls vs b)
  | .cmp op a b => .cmp op (replaceLeaves ls vs a) (replaceLeaves ls vs b)
  | .land a b => .land (replaceLeaves ls vs a) (replaceLeaves ls vs b)
  | .lor a b => .lor (replaceLeaves ls vs a) (replaceLeaves ls vs b)
  | .cond c x y => .cond (replaceLeaves ls vs c) (replaceLeaves ls vs x) (replaceLeaves ls vs y)
  | .cast to a => .cast to (replaceLeaves ls vs a)
  | .ref name => .ref name
  | e =>
    match ls.findIdx? (· == e) with
    | some j => vs.getD j e
    | none => e

/-- 反例の割り当てから、葉の値を読む（値は型の範囲に収める。読めない変数は、`0` と偽にする） -/
def counterLeaf (assign : List (String × String)) (l : Expr) (j : Nat) : Expr :=
  match l with
  | .num t _ =>
    let bits := (counterNat assign s!"x{j}").getD 0 % 2 ^ t.width
    .num t (if t.signed && bits ≥ 2 ^ (t.width - 1) then Int.ofNat bits - Int.ofNat (2 ^ t.width) else Int.ofNat bits)
  | .bool _ => .bool (assign.lookup s!"b{j}" == some "true")
  | e => e

/--
反例の値で関数を1回呼ぶ検査。
証明が通らなかったときに、実行でも、意味論の値（`Spec.Constant.initValue`）と違うかどうかを確かめる。
-/
def confirmCase (name : String) (e : Entry) (assign : List (String × String)) : Option ExecCase :=
  let ls := leaves e.expr
  let vs := ls.zipIdx.map fun (l, j) => counterLeaf assign l j
  let actual : Entry := { e with expr := replaceLeaves ls vs e.expr }
  let call := s!"{name}({", ".intercalate (vs.map litLeaf)})"
  let what := s!"{call}（{e.ty.name} の {renderTop litLeaf actual.expr}）"
  let body := [s!"{e.ty.name} r = {call};", printOf e.ty "r"]
  match actual.value with
  | .invalid => none
  | .panic => some { name, decls := [paramFn name e], body, expect := [Line.exact divZeroMsg what], ending := .stop 1 }
  | o => some { name, decls := [paramFn name e], body, expect := [lineOf e.ty what o] }

/-- 同じ式を仮引数で計算する関数の証明 -/
def paramProof (name : String) (e : Entry) : Option ProofCase :=
  let ls := leaves e.expr
  if ls.isEmpty || hasWideMul mulLimit e.expr then none
  else
    ((termOf (fun l => (ls.findIdx? (· == l)).map (binderOf l)) e.expr).bind (storeTerm e.ty)).map fun t =>
      -- 引数は、変数に入れずに渡す（ゼロ除算にならない値にする）
      let sample := fun (l : Expr) (j : Nat) =>
        match l with
        | .bool _ => "(true)"
        | .num .char _ => s!"({3 + j} as char)"
        | _ => s!"({3 + j})"
      { name
        decls := [paramFn name e]
        call := callOf e.ty name (ls.zipIdx.map fun (l, j) => sample l j)
        binders := ls.zipIdx.map fun (l, j) =>
          (binderOf l j, match l with
            | .num t _ => s!"BitVec {t.width}"
            | _ => "Bool")
        irArgs := ls.zipIdx.map fun (l, j) =>
          match l with
          | .bool _ => s!"(Spec.Int.ofBool 8 b{j})"
          | _ => s!"x{j}"
        panic := orAll t.panics
        unspec := orAll t.unspecs
        val := if e.ty == .bool then s!"(Spec.Int.ofBool 8 {t.val})" else t.val
        imports := ["CmVerify.Spec.Mixed", "CmVerify.Spec.Logic"]
        confirm := confirmCase name e }

/-- 値を、定理に書く（整数は型の幅のビット列、`bool` は8ビットの `0` か `1`） -/
def constVal : Out → Option String
  | .val (.num (.known t) bits) => some s!"({bits}#{t.width})"
  | .val (.bool b) => some (if b then "(1#8)" else "(0#8)")
  | _ => none

/-- 定数を返す関数の証明（値は `Spec.Constant.initValue` で求める） -/
def constProof (name : String) (source : String) (e : Entry) : Option ProofCase :=
  (constVal e.value).map fun v =>
    { name, decls := [source], call := callOf e.ty name [], binders := [], irArgs := [], val := v }

/-- リテラルだけの式を返す関数の証明 -/
def literalProof (name : String) (e : Entry) : Option ProofCase :=
  constProof name s!"{e.ty.name} {name}() \{ return {renderTop litLeaf e.expr}; }" e

/-- 関数の中の `const` を返す関数の証明 -/
def localConstProof (name : String) (e : Entry) : Option ProofCase :=
  constProof name s!"{e.ty.name} {name}() \{ const {e.ty.name} k = {renderTop litLeaf e.expr}; return k; }" e

/--
まとまりの並びから、仮引数で計算する関数の証明を作る。

- 関数の名前は `fn_<まとまりの名前>_<番号>` である
- 葉の値だけが違う式は、同じ関数になるので、最初の1つだけを証明する
- 定理は全ての引数の値についてのものなので、葉の値で計算したときに値を規定しない式も、対象にする
-/
def paramProofs (gs : List Group) : List ProofCase :=
  let all := gs.flatMap fun g => g.entries.zipIdx.filterMap fun (e, i) =>
    (paramProof s!"fn_{g.name}_{i}" e).map fun c => (paramFn "f" e, c)
  let (_, kept) := all.foldl (init := (([] : List String), ([] : List ProofCase))) fun (seen, acc) (shape, c) =>
    if seen.contains shape then (seen, acc) else (shape :: seen, c :: acc)
  kept.reverse

/--
まとまりの並びから、定数を返す関数の証明を作る（値を規定しない式と、浮動小数の式は除く）。
関数の名前は `<tag>_<まとまりの名前>_<番号>` である。
-/
def constProofs (tag : String) (mk : String → Entry → Option ProofCase) (gs : List Group) : List ProofCase :=
  gs.flatMap fun g => g.entries.zipIdx.filterMap fun (e, i) =>
    if e.isUnspec then none else mk s!"{tag}_{g.name}_{i}" e

-- 仮引数で計算する関数の定理（`int` の最小値を `-1` で割った値を `long` へ入れる）
#guard
  let e : Entry := { ty := .int .long, expr := wrapped .int }
  (paramProof "f" e).map (fun c => (c.decls, c.call, c.binders, c.irArgs, c.panic, c.unspec, c.val)) ==
    some (["long f(int p0, int p1) { return p0 / p1; }"], "println(\"{f((3), (4))}\");",
      [("x0", "BitVec 32"), ("x1", "BitVec 32")], ["x0", "x1"],
      "(Spec.Int.binop .div true x0 x1).panic", "(Spec.Int.binop .div true x0 x1).unspec",
      "(Spec.Int.cast true 64 (Spec.Int.binop .div true x0 x1).val)")
-- 定数を返す関数の定理の値は、`Spec.Constant.initValue` で求めた値である（`-2147483648` の64ビットの表現）
#guard
  let e : Entry := { ty := .int .long, expr := wrapped .int }
  (literalProof "f" e).map (fun c => (c.decls, c.call, c.binders, c.panic, c.unspec, c.val)) ==
    some (["long f() { return (-2147483647 - 1) / (-1); }"], "println(\"{f()}\");", [], "false", "false",
      "(18446744071562067968#64)")
#guard (literalProof "f" { ty := .bool, expr := .cmp .gt (n .uint 4000000000) (n .uint 3) }).map (·.val) == some "(1#8)"
#guard (literalProof "f" { ty := .int .char, expr := .cast (.int .char) (n .int 322) }).map (fun c => (c.call, c.val)) ==
  some ("println(\"{f() as int}\");", "(66#8)")
-- 値を規定しない式と、浮動小数の式は、定数を返す関数の証明にしない
#guard (literalProof "f" { ty := .int .int, expr := bop .int .add 2147483647 1 }).isNone
#guard (literalProof "f" { ty := .flt .double, expr := .flt .double 0 }).isNone
#guard
  let e : Entry := { ty := .int .long, expr := wrapped .int }
  (localConstProof "f" e).map (·.decls) == some ["long f() { const long k = (-2147483647 - 1) / (-1); return k; }"]
-- `bool` は、定理では `Bool` の変数にし、IRへは8ビットの `0` か `1` で渡す
#guard
  let e : Entry := { ty := .bool, expr := .land (.lnot (.bool false)) (.cmp .gt (n .uint 9) (n .uint 3)) }
  (paramProof "f" e).map (fun c => (c.decls, c.call, c.binders, c.irArgs, c.val)) ==
    some (["bool f(bool p0, uint p1, uint p2) { return (!p0) && (p1 > p2); }"], "println(\"{f((true), (4), (5))}\");",
      [("b0", "Bool"), ("x1", "BitVec 32"), ("x2", "BitVec 32")], ["(Spec.Int.ofBool 8 b0)", "x1", "x2"],
      "(Spec.Int.ofBool 8 (Spec.Logic.land (!b0) (Spec.Int.cmp .gt false x1 x2)))")
-- 型の違う整数の組は、`Spec.Mixed` の定義で書く
#guard
  let e : Entry := { ty := .int .long, expr := .bin .shl (n .long 1) (n .int 40) }
  (paramProof "f" e).map (·.val) ==
    some "(Spec.Mixed.intBinop .shl true true .signed .signed 64 x0 x1).val"
-- `char` を返す関数は、数として出力する
#guard
  let e : Entry := { ty := .int .char, expr := .cond (.bool true) (n .char 97) (n .char 200) }
  (paramProof "f" e).map (·.call) == some "println(\"{f((true), (4 as char), (5 as char)) as int}\");"
-- 定理に書けない式
#guard (paramProof "f" { ty := .int .uint, expr := .bin .shr (n .uint 9) (n .int 4) }).isNone
#guard (paramProof "f" { ty := .flt .double, expr := .bin .add (.flt .double 0) (.flt .double 0) }).isNone
#guard (paramProof "f" { ty := .int .int, expr := .cond (.bool true) (bop .int .div 7 2) (n .int 3) }).isNone
-- 葉の値だけが違う式は、1つの関数にまとめる（`7 / 2` と `9 / 4` は、どちらも `p0 / p1` になる）
#guard (paramProofs [groupOf "g" (.int .int) [bop .int .div 7 2, bop .int .div 9 4, bop .int .div 7 7, bop .int .mod 7 2]]).map (·.name) ==
  ["fn_g_0", "fn_g_2", "fn_g_3"]
-- 葉の値で計算するとあふれる式も、仮引数で計算する関数の証明にする（定数を返す関数の証明にはしない）
#guard (paramProofs [groupOf "g" (.int .tiny) [bop .tiny .add 127 1]]).map (·.unspec) == ["(Spec.Int.binop .add true x0 x1).unspec"]
#guard (constProofs "lit" literalProof [groupOf "g" (.int .tiny) [bop .tiny .add 127 1, bop .tiny .add 1 1]]).map (·.name) == ["lit_g_1"]
-- 反例の値で関数を呼ぶ検査（値は、型の範囲に収めて読む）
#guard
  let e : Entry := { ty := .int .long, expr := wrapped .int }
  (confirmCase "f" e [("x0", "2147483648#32"), ("x1", "0xffffffff#32")]).map (fun c => (c.decls, c.body, c.expect.map (·.text), c.ending)) ==
    some (["long f(int p0, int p1) { return p0 / p1; }"], ["long r = f((-2147483647 - 1), (-1));", "println(\"{r}\");"],
      ["-2147483648"], .normal)
-- ゼロ除算になる反例は、実行時エラーで止まることを確かめる
#guard
  let e : Entry := { ty := .int .int, expr := bop .int .div 7 2 }
  (confirmCase "f" e [("x0", "7#32"), ("x1", "0#32")]).map (fun c => (c.body, c.expect.map (·.text), c.ending)) ==
    some (["int r = f(7, 0);", "println(\"{r}\");"], [divZeroMsg], .stop 1)
-- `bool` と `char` の反例
#guard
  let e : Entry := { ty := .int .char, expr := .cond (.bool true) (n .char 97) (n .char 200) }
  (confirmCase "f" e [("b0", "false"), ("x1", "65#8"), ("x2", "0xfe#8")]).map (fun c => (c.body, c.expect.map (·.text))) ==
    some (["char r = f(false, (65 as char), (254 as char));", "println(\"{r as int}\");"], ["254"])
-- 反例の値であふれる式は、宣言の型の値の表記であることだけを確かめる
#guard
  let e : Entry := { ty := .int .tiny, expr := bop .tiny .add 100 1 }
  (confirmCase "f" e [("x0", "127#8"), ("x1", "1#8")]).map (fun c => (c.body.take 1, c.expect.map (·.isUnspec))) ==
    some (["tiny r = f((127 as tiny), (1 as tiny));"], [true])
-- 同じ値の葉は、1つの仮引数になる（`(3 - 4) + 3` は `(p0 - p1) + p0`）
#guard
  let e : Entry := { ty := .int .int, expr := .bin .add (.bin .sub (n .int 3) (n .int 4)) (n .int 3) }
  (confirmCase "f" e [("x0", "10#32"), ("x1", "0xfffffffe#32")]).map (fun c => (c.decls, c.body.take 1, c.expect.map (·.text))) ==
    some (["int f(int p0, int p1) { return (p0 - p1) + p0; }"], ["int r = f(10, (-2));"], ["22"])
-- 証明に時間がかかる式（32ビット以上の乗算）は、仮引数で計算する関数の証明にしない
#guard hasWideMul 32 (bop .int .mul 7 2) && !hasWideMul 32 (bop .short .mul 7 2) && !hasWideMul 32 (bop .long .div 7 2)
#guard hasWideMul 32 (.bin .mul (.cast (.int .long) (n .tiny 7)) (.cast (.int .long) (n .tiny 2)))
#guard hasWideMul 32 (.cond (.bool true) (bop .uint .mul 7 2) (n .uint 3))
#guard (paramProof "f" { ty := .int .int, expr := .bin .sub (bop .int .mul 7 2) (n .int 3) }).isNone
#guard (paramProof "f" { ty := .int .short, expr := .bin .div (bop .short .mul 7 2) (n .short 3) }).isSome
#guard (paramProof "f" { ty := .int .long, expr := .bin .div (bop .long .div 7 2) (n .long 3) }).isSome

end CmVerify.Items.Cm.Op16
