import CmVerify.Items.Cm.Op16.Exprs

/-!
# CM-OP-16 の、式を書く場所

同じ式を、コンパイル時に評価される場所と、実行時に計算する場所に書いて、値を出力する。
期待値は、どの場所でも同じ（`Spec.Constant.initValue`）である。

- コンパイル時に評価される場所
  - グローバルの `const` の初期化子
  - グローバル変数の初期化子（スカラ）
  - グローバル変数の配列の要素
  - グローバル変数の構造体のフィールド（直後のフィールドの値も確かめる）
- 実行時に計算する場所（最適化が畳み込むことはある）
  - 関数の中の `const` の初期化子
  - ローカル変数の初期化子
  - 同じ式を仮引数で計算する関数（式の値を実引数にして呼ぶ）

式の値（葉）の書き方は、名前を付けたグローバルの `const` と、リテラルの2通りがある。
リテラルで書く形は、グローバルの `const`、グローバル変数、ローカル変数の3つの場所で確かめる。
-/

namespace CmVerify.Items.Cm.Op16

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Constant

/-- 式を書く場所 -/
inductive Place where
  /-- グローバルの `const` の初期化子 -/
  | gconst
  /-- グローバル変数の初期化子（スカラ） -/
  | gvar
  /-- グローバル変数の配列の要素 -/
  | gelem
  /-- グローバル変数の構造体のフィールド -/
  | gfield
  /-- 関数の中の `const` の初期化子 -/
  | lconst
  /-- ローカル変数の初期化子 -/
  | localVar
  /-- 同じ式を仮引数で計算する関数 -/
  | param
  deriving Repr, BEq, Inhabited

/-- 場所と、葉の書き方の組 -/
structure Route where
  place : Place
  /-- 葉をリテラルで書くかどうか（偽なら、名前を付けたグローバルの `const` で書く） -/
  literal : Bool := false
  deriving Repr, BEq, Inhabited

namespace Route

/-- 検査の名前の先頭に付ける語 -/
def tag (r : Route) : String :=
  let base := match r.place with
    | .gconst => "gconst"
    | .gvar => "gvar"
    | .gelem => "gelem"
    | .gfield => "gfield"
    | .lconst => "lconst"
    | .localVar => "local"
    | .param => "param"
  if r.literal then base ++ "lit" else base

/-- 場所の説明 -/
def label (r : Route) : String :=
  let base := match r.place with
    | .gconst => "グローバルの const"
    | .gvar => "グローバル変数"
    | .gelem => "グローバル変数の配列の要素"
    | .gfield => "グローバル変数の構造体のフィールド"
    | .lconst => "関数の中の const"
    | .localVar => "ローカル変数"
    | .param => "仮引数で計算する関数"
  if r.literal then base ++ "（リテラルで書く）" else base

/-- スカラのグローバル変数か、グローバルの `const` の初期化子かどうか -/
def scalarGlobal (r : Route) : Bool := r.place == .gconst || r.place == .gvar

/-- 全ての経路 -/
def all : List Route := [
  { place := .gconst }, { place := .gvar }, { place := .gelem }, { place := .gfield },
  { place := .lconst }, { place := .localVar }, { place := .param },
  { place := .gconst, literal := true }, { place := .gvar, literal := true }, { place := .localVar, literal := true } ]

end Route

#guard Route.all.map (·.tag) ==
  ["gconst", "gvar", "gelem", "gfield", "lconst", "local", "param", "gconstlit", "gvarlit", "locallit"]

/-- 構造体のフィールドに置くための型（直後に `long` のフィールドを置く） -/
def boxDecl (ty : Ty) : String := s!"struct Box_{ty.name} \{ {ty.name} v; long tail; }"

/-- 式を、仮引数で計算する関数（葉を、出た順に仮引数 `p0`、`p1`、… にする） -/
def paramFn (name : String) (e : Entry) : String :=
  let ls := leaves e.expr
  let params := ls.zipIdx.map fun (l, j) => s!"{(leafTy l).name} p{j}"
  s!"{e.ty.name} {name}({", ".intercalate params}) \{ return {renderTop (paramLeaf ls) e.expr}; }"

/--
1つの式を、場所に沿って書く（トップレベルの宣言、本体の文、期待する行）。

- `leaf` は、葉の書き方である
- `leafDecls` は、葉を書くのに要るトップレベルの宣言である
- `describe` は、期待する行の説明に書く式である
-/
def partsAt (place : Place) (label : String) (leaf : Expr → String) (leafDecls : Expr → List String)
    (describe : Expr → String) (stem : String) (e : Entry) (i : Nat) : List String × List String × List Line :=
  let id := s!"{stem}_{i}"
  let t := e.ty.name
  let src := renderTop leaf e.expr
  let inner := render leaf e.expr
  let common := leafDecls e.expr ++ helpers e.ty
  let what := s!"{label}: {t} の {describe e.expr}"
  let line := lineOf e.ty what e.value
  match place with
  | .gconst => (common ++ [s!"const {t} {id} = {src};"], [printOf e.ty id], [line])
  | .gvar => (common ++ [s!"{t} {id} = {src};"], [printOf e.ty id], [line])
  | .gelem =>
    (common ++ [s!"{t}[2] {id} = [{inner}, {inner}];"], [printOf e.ty s!"{id}[0]", printOf e.ty s!"{id}[1]"], [line, line])
  | .gfield =>
    (common ++ [boxDecl e.ty, s!"Box_{t} {id} = Box_{t} \{ v: {inner}, tail: 77 };"],
      [printOf e.ty s!"{id}.v", s!"println(\"\{{id}.tail}\");"],
      [line, Line.exact "77" s!"{what} の直後のフィールド"])
  | .lconst => (common, [s!"const {t} {id} = {src};", printOf e.ty id], [line])
  | .localVar => (common, [s!"{t} {id} = {src};", printOf e.ty id], [line])
  | .param =>
    (common ++ [paramFn id e],
      [s!"{t} r{i} = {id}({", ".intercalate ((leaves e.expr).map leaf)});", printOf e.ty s!"r{i}"], [line])

/-- 1つの式を、経路に沿って書く -/
def entryParts (r : Route) (stem : String) (e : Entry) (i : Nat) : List String × List String × List Line :=
  if r.literal then partsAt r.place r.label litLeaf (fun _ => []) (renderTop litLeaf) stem e i
  else partsAt r.place r.label namedLeaf (fun x => (leaves x).filterMap leafDecl) (renderTop litLeaf) stem e i

/-- まとまりを、経路に沿って1つの検査にする -/
def caseOf (r : Route) (g : Group) : ExecCase :=
  let stem := s!"{r.tag}_{g.name}"
  let parts := g.entries.zipIdx.map fun (e, i) => entryParts r stem e i
  { name := stem
    decls := dedup (parts.flatMap (·.1))
    body := parts.flatMap (·.2.1)
    expect := parts.flatMap (·.2.2) }

/--
コンパイラが、初期化子の値を、コンパイラ自身の割り算で計算する経路かどうか。
スカラのグローバルの初期化子、グローバル変数の構造体のフィールド、関数の中の `const` の初期化子が当たる（配列の要素とローカル変数の初期化子は、除数が `-1` の場合を分けて計算する別の評価器を通る）。
-/
def Route.hostEvaluated (r : Route) : Bool := r.scalarGlobal || r.place == .gfield || r.place == .lconst

/-- まとまりを、経路に沿って書くかどうか（書かない場所のあるまとまりがある） -/
def Route.takes (r : Route) (g : Group) : Bool :=
  (g.scalarGlobal || !r.scalarGlobal) && (g.arrayElem || r.place != .gelem) && (g.hostEvaluated || !r.hostEvaluated)

/--
コンパイラが、C++の符号付きの64ビットの割り算でそのまま計算すると、未定義の動作になる `/` と `%` を含むかどうか。
`long` の最小値を `-1` で割る式である。

- 被除数は、64ビットで、最上位のビットだけが立った値
- 除数は、符号付きの型の `-1`（どの幅でも、64ビットへ広げると `-1` になる）か、64ビットで全てのビットが立った値
- 符号なしの型どうしの式も当てはまるものとして、広めに見分ける
- `env` は、式が参照する `const` の値である
-/
def hostDivisionTrap (env : Env) : Expr → Bool
  | .bin op a b =>
    let num := fun (e : Expr) =>
      match eval env e with
      | .val (.num t bits) => some (t, bits)
      | _ => none
    let lowest := match num a with
      | some (t, bits) => t.width == 64 && bits == 2 ^ 63
      | none => false
    let minusOne := match num b with
      | some (t, bits) => bits == 2 ^ t.width - 1 && (t.width == 64 || t.signs.contains true)
      | none => false
    ((op == .div || op == .mod) && lowest && minusOne) || hostDivisionTrap env a || hostDivisionTrap env b
  | .un _ a => hostDivisionTrap env a
  | .lnot a => hostDivisionTrap env a
  | .cmp _ a b => hostDivisionTrap env a || hostDivisionTrap env b
  | .land a b => hostDivisionTrap env a || hostDivisionTrap env b
  | .lor a b => hostDivisionTrap env a || hostDivisionTrap env b
  | .cond c x y => hostDivisionTrap env c || hostDivisionTrap env x || hostDivisionTrap env y
  | .cast _ a => hostDivisionTrap env a
  | _ => false

/-- まとまりの並びを、経路に沿って検査にする -/
def casesOf (r : Route) (gs : List Group) : List ExecCase := (gs.filter r.takes).map (caseOf r)

-- グローバルの `const` の初期化子に書く形
#guard
  let c := caseOf { place := .gconst } (groupOf "demo" (.int .long) [wrapped .int])
  c.name == "gconst_demo" &&
  c.decls == ["const int K_int_m2147483648 = -2147483648;", "const int K_int_m1 = -1;",
    "const long gconst_demo_0 = K_int_m2147483648 / K_int_m1;"] &&
  c.body == ["println(\"{gconst_demo_0}\");"] && c.expect.map (·.text) == ["-2147483648"]
-- グローバル変数の初期化子に、リテラルで書く形
#guard
  let c := caseOf { place := .gvar, literal := true } (groupOf "demo" (.int .long) [wrapped .int])
  c.decls == ["long gvarlit_demo_0 = (-2147483647 - 1) / (-1);"] && c.expect.map (·.text) == ["-2147483648"]
-- 配列の要素と、構造体のフィールドに書く形
#guard
  let c := caseOf { place := .gelem } (groupOf "demo" (.int .uint) [bop .uint .div 4000000000 3])
  c.decls.getLast? == some "uint[2] gelem_demo_0 = [(K_uint_4000000000 / K_uint_3), (K_uint_4000000000 / K_uint_3)];" &&
  c.body == ["println(\"{gelem_demo_0[0]}\");", "println(\"{gelem_demo_0[1]}\");"] &&
  c.expect.map (·.text) == ["1333333333", "1333333333"]
#guard
  let c := caseOf { place := .gfield } (groupOf "demo" (.int .char) [.cast (.int .char) (n .int 322)])
  c.decls == ["const int K_int_322 = 322;", "struct Box_char { char v; long tail; }",
    "Box_char gfield_demo_0 = Box_char { v: (K_int_322 as char), tail: 77 };"] &&
  c.body == ["println(\"{gfield_demo_0.v as int}\");", "println(\"{gfield_demo_0.tail}\");"] &&
  c.expect.map (·.text) == ["66", "77"]
-- 関数の中の `const` と、ローカル変数の初期化子に書く形
#guard (caseOf { place := .lconst } (groupOf "demo" .bool [.cmp .gt (n .uint 9) (n .uint 3)])).body ==
  ["const bool lconst_demo_0 = K_uint_9 > K_uint_3;", "println(\"{lconst_demo_0}\");"]
#guard (caseOf { place := .localVar, literal := true } (groupOf "demo" (.int .tiny) [.un .neg (n .tiny (-128))])).body ==
  ["tiny locallit_demo_0 = -((-128) as tiny);", "println(\"{locallit_demo_0}\");"]
-- 同じ式を仮引数で計算する関数
#guard
  let c := caseOf { place := .param } (groupOf "demo" (.int .long) [wrapped .int])
  c.decls.getLast? == some "long param_demo_0(int p0, int p1) { return p0 / p1; }" &&
  c.body == ["long r0 = param_demo_0(K_int_m2147483648, K_int_m1);", "println(\"{r0}\");"]
-- 値を規定しない式は、宣言の型の値の表記であることだけを確かめる
#guard ((caseOf { place := .gvar } (groupOf "demo" (.int .int) [bop .int .add 2147483647 1])).expect.map (·.isUnspec)) == [true]
-- コンパイラ自身の割り算で計算する場所に書かないまとまりは、その経路に無い（他の経路にはある）
#guard (Route.all.filter (·.hostEvaluated)).map (·.tag) == ["gconst", "gvar", "gfield", "lconst", "gconstlit", "gvarlit"]
#guard (Route.all.filter (·.hostEvaluated)).all fun r => (casesOf r opGroups).all (·.name != s!"{r.tag}_divmod_long_wrap")
#guard (Route.all.filter (!·.hostEvaluated)).all fun r => (casesOf r opGroups).any (·.name == s!"{r.tag}_divmod_long_wrap")
-- 未定義の動作になる割り算を見分ける
#guard hostDivisionTrap [] (bop .long .div (lo .long) (-1)) && hostDivisionTrap [] (.un .neg (bop .long .mod (lo .long) (-1)))
#guard !hostDivisionTrap [] (bop .long .div (lo .long) 1) && !hostDivisionTrap [] (bop .int .div (lo .int) (-1)) &&
  !hostDivisionTrap [] (bop .long .div (lo .long + 1) (-1))
-- 除数が、幅の狭い符号付きの型の `-1` でも見分ける（符号なしの型の、幅の狭い値は当てはまらない）
#guard hostDivisionTrap [] (.bin .div (n .long (lo .long)) (n .int (-1))) && hostDivisionTrap [] (.bin .mod (n .long (lo .long)) (n .tiny (-1)))
#guard !hostDivisionTrap [] (.bin .div (n .long (lo .long)) (n .uint 4294967295))
-- `const` の参照は、値を読んで調べる
#guard hostDivisionTrap [("A", .num (.known .long) (2 ^ 63)), ("B", .num (.known .long) (2 ^ 64 - 1))] (.bin .div (.ref "A") (.ref "B"))

end CmVerify.Items.Cm.Op16
