import CmVerify.Items.Cm.Op11.Cases

/-!
# CM-OP-11 の、定数だけの式

被演算子、条件、枝の全てが定数の式を、コンパイル時に値が決まる場所に書いて確かめる。
式は、関数の形（`CmVerify/Items/Cm/Op11/Shapes.lean`）の仮引数を、定数に置き換えて作る。
期待値は、仮引数の値で計算する関数と同じ意味（`Shape.meaning`）から求める。

被演算子の書き方と、式を書く場所の組を「経路」と呼ぶ。

- 被演算子の書き方
  - リテラル（`true && false`）
  - 名前を付けたグローバルの `const`（`K_T && K_F`）
  - リテラルで初期化したローカル変数
  - リテラルで初期化したローカルの `const`
- 式を書く場所
  - 出力する文の中
  - グローバルの `const` の初期化子
  - グローバル変数の初期化子
  - ローカル変数の初期化子
  - ローカルの `const` の初期化子

根拠は、次のとおりである。

- `docs/tutorials/ja/advanced/const.md` の「定数式」: 定数式に `&&`、`||`、`!`、`? :` を書ける（`const int MAX = A > B ? A : B;  // 20`）
- `docs/design/CANONICAL_SPEC.md` の10.19節: グローバル変数の初期化子の論理演算は「値は実行時に計算した場合と同じになる」、条件が定数の三項演算子も定数だけの初期化子になる
- `docs/tutorials/ja/basics/control-flow.md` の「三項演算子」: ローカルの `const` を被演算子と結果にした例
-/

namespace CmVerify.Items.Cm.Op11

open CmVerify.Gen
open CmVerify.Spec

/-- 被演算子の書き方 -/
inductive Operand where
  /-- リテラル -/
  | literal
  /-- 名前を付けたグローバルの `const` -/
  | named
  /-- リテラルで初期化したローカル変数 -/
  | localVar
  /-- リテラルで初期化したローカルの `const` -/
  | localConst
  deriving Repr, BEq, Inhabited

/-- 式を書く場所 -/
inductive Place where
  /-- 出力する文の中 -/
  | print
  /-- グローバルの `const` の初期化子 -/
  | globalConst
  /-- グローバル変数の初期化子 -/
  | globalVar
  /-- ローカル変数の初期化子 -/
  | localInit
  /-- ローカルの `const` の初期化子 -/
  | localConst
  deriving Repr, BEq, Inhabited

/-- 定数の経路 -/
structure Path where
  /-- 検査の名前の先頭に付ける語 -/
  tag : String
  operand : Operand
  place : Place
  deriving Repr, Inhabited

namespace Path

/-- リテラルを、出力する文の中に書く -/
def literal : Path := { tag := "lit", operand := .literal, place := .print }
/-- 名前を付けた `const` を、グローバルの `const` の初期化子に書く -/
def named : Path := { tag := "named", operand := .named, place := .globalConst }
/-- リテラルを、グローバル変数の初期化子に書く -/
def global : Path := { tag := "global", operand := .literal, place := .globalVar }
/-- 名前を付けた `const` を、グローバル変数の初期化子に書く -/
def globalNamed : Path := { tag := "gnamed", operand := .named, place := .globalVar }
/-- リテラルで初期化したローカル変数を、出力する文の中に書く -/
def localVar : Path := { tag := "local", operand := .localVar, place := .print }
/-- リテラルで初期化したローカルの `const` を、ローカルの `const` の初期化子に書く -/
def localConst : Path := { tag := "lconst", operand := .localConst, place := .localConst }
/-- リテラルを、グローバルの `const` の初期化子に書く -/
def literalConst : Path := { tag := "litconst", operand := .literal, place := .globalConst }
/-- リテラルを、ローカル変数の初期化子に書く -/
def literalInit : Path := { tag := "litinit", operand := .literal, place := .localInit }
/-- 名前を付けた `const` を、ローカル変数の初期化子に書く -/
def namedInit : Path := { tag := "ninit", operand := .named, place := .localInit }

end Path

/--
定数の式に使う値。

- `bool` は、真と偽
- 整数は、小さい順の3つ（比較の被演算子に使う）と、どれとも違う4つめ（枝に使う）
  - リテラルを式に直接書く経路では、`int` のリテラルで書ける小さな値にする（`int` に収まらないリテラルの型は、この検証項目で決めない）
  - 他の経路では、型の最小値と最大値を含める（符号なしの型は、最上位のビットが立つ値を含める）
- 浮動小数は、`1.5` と `2.5`（どの型でも正確に表せる）
-/
def constVals (op : Operand) (t : ValTy) : List V :=
  match t with
  | .bool => [.b true, .b false]
  | .int it =>
    if op == .literal then [.n (-7), .n 0, .n 9, .n 1]
    else if it.signed then [.n it.minVal, .n 0, .n it.maxVal, .n 1]
    else [.n 0, .n (2 ^ (it.width - 1)), .n it.maxVal, .n 1]
  | .flt f => [.n f.onePointFive, .n f.twoPointFive]

/-- 値を、定数の初期化子に書く表記（浮動小数は、ビット列でなく小数のリテラルで書く） -/
def constLit (t : ValTy) (v : V) : String :=
  match t, v with
  | .flt f, .n x => if x == f.onePointFive then "1.5" else "2.5"
  | _, _ => t.lit v

/-- 名前を付けた定数の名前 -/
def constName (op : Operand) (t : ValTy) (v : V) : String :=
  match t, v with
  | .bool, _ => if v.truth then "K_T" else "K_F"
  | _, _ => s!"K_{t.name}_{(constVals op t).idxOf v}"

/-- 名前を付けた定数の宣言 -/
def constDecl (op : Operand) (t : ValTy) (v : V) : String :=
  s!"const {t.name} {constName op t v} = {constLit t v};"

-- 値は、型ごとに重ならない
#guard ValTy.all.all fun t => [Operand.literal, .named].all fun op => (dedup (constVals op t)).length == (constVals op t).length
/-- 比較に使う3つの値が、小さい順に並んでいるかどうか -/
def ascending (op : Operand) (t : ValTy) : Bool :=
  match constVals op t with
  | [.n a, .n b, .n c, _] => cmpVal t .lt a b && cmpVal t .lt b c
  | _ => false

-- 比較に使う3つの値は、小さい順に並ぶ（リテラルを式に直接書く経路は、`int` だけで使う）
#guard ValTy.ordered.all (ascending .named) && ascending .literal (.int .int)
-- `bool` の定数の宣言は、仮引数の値で計算する関数が使う宣言と同じである
#guard [true, false].map (fun x => constDecl .named .bool (.b x)) == boolConsts
#guard constDecl .named (.int .tiny) (.n (-128)) == "const tiny K_tiny_0 = -128;"
#guard constDecl .named (.int .ulong) (.n 18446744073709551615) == "const ulong K_ulong_2 = 18446744073709551615;"
#guard constDecl .named (.int .char) (.n 128) == "const char K_char_1 = 128 as char;"
#guard constDecl .named (.flt .ufloat) (.n FTy.ufloat.twoPointFive) == "const ufloat K_ufloat_1 = 2.5;"

/-- 比較の被演算子に現れる変数 -/
def cmpVars : Term → List String
  | .cmp _ a b => a.vars ++ b.vars
  | .not a => cmpVars a
  | .and a b | .or a b | .same _ a b => cmpVars a ++ cmpVars b
  | .cond c a b => cmpVars c ++ cmpVars a ++ cmpVars b
  | _ => []

/-- 変数とリテラルを除いた、式の中の全ての式 -/
def inner : Term → List Term
  | .not a => .not a :: inner a
  | .and a b => .and a b :: (inner a ++ inner b)
  | .or a b => .or a b :: (inner a ++ inner b)
  | .same ne a b => .same ne a b :: (inner a ++ inner b)
  | .cmp op a b => .cmp op a b :: (inner a ++ inner b)
  | .cond c a b => .cond c a b :: (inner c ++ inner a ++ inner b)
  | _ => []

/-- 式の中の全ての式の値の並び（値の組を間引くときに、同じ場合かどうかを見分けるのに使う） -/
def signature (i : Inst) (row : List V) : List V :=
  let env := (i.shape.params.map (·.1)).zip row
  (inner i.shape.meaning).map (·.eval i.ty env)

/-- 1つだけが他と違う組（`k` 個のうち `j` 番目だけが `one`） -/
def oneHot (k j : Nat) (one : Bool) : List V := (List.range k).map fun m => V.b ((m == j) == one)

/--
値の組を間引く。

- `bool` だけの式は、32組までなら全ての組を使い、それより多ければ、全てが真の組、全てが偽の組、1つだけが偽の組、1つだけが真の組にする
  - 被演算子の多い定数の式は、`-O3` のコンパイルに時間がかかるので、組を絞る（仮引数の値で計算する検査は、全ての組を通る）
- 他の式は、16組までなら全ての組を使い、それより多ければ、式の中の全ての式の値の並びが同じ組を1つにする
-/
def thin (i : Inst) (rows : List (List V)) : List (List V) :=
  let n := rows.length
  let k := i.paramTys.length
  if i.paramTys.all (·.isBool) then
    if n ≤ 32 then rows
    else
      [oneHot k k false, oneHot k k true] ++ (List.range k).map (oneHot k · false) ++ (List.range k).map (oneHot k · true)
  else if n ≤ 16 then rows
  else
    (rows.foldl (init := (([] : List (List V)), ([] : List (List V)))) fun (kept, seen) row =>
      let s := signature i row
      if seen.contains s then (kept, seen) else (kept ++ [row], seen ++ [s])).1

/--
定数の式に入れる値の組。

- `bool` の仮引数は、真と偽
- 比較の被演算子になる仮引数は、小さい順の3つの値
- 枝にだけ現れる仮引数は、仮引数ごとに違う1つの値（どの枝が選ばれたかが、値で分かる）
-/
def fullRows (op : Operand) (i : Inst) : List (List V) :=
  let vals := constVals op i.ty
  let cmp := cmpVars i.shape.meaning
  let step := fun (acc : List (List V) × Nat) (param : String × Kind) =>
    if (i.tyOf param.2).isBool then (acc.1 ++ [[V.b true, V.b false]], acc.2)
    else if cmp.contains param.1 then (acc.1 ++ [vals.take 3], acc.2)
    else (acc.1 ++ [[vals.getD acc.2 default]], acc.2 + 1)
  product (i.shape.params.foldl step ([], 0)).1

/-- 定数の式に入れる値の組を、間引いたもの -/
def constRows (op : Operand) (i : Inst) : List (List V) := thin i (fullRows op i)

/-- 定数の式の値を出力する式 -/
def shownConst (t : ValTy) (e : String) (atomic : Bool) : String :=
  match t with
  | .int .char => if atomic then s!"{e} as int" else s!"({e}) as int"
  | _ => t.unload e

/-- 仮引数を置き換える定数と、そのために要る宣言と文 -/
structure Slot where
  /-- 置き換える仮引数 -/
  param : String
  /-- 仮引数の代わりに書く式 -/
  text : String
  /-- 関数の外に置く宣言 -/
  decls : List String := []
  /-- 式より前に置く文 -/
  stmts : List String := []
  deriving Inhabited

/-- 仮引数を、被演算子の書き方に従って定数に置き換える（`r` は、値の組の番号） -/
def slotOf (op : Operand) (r : Nat) (n : String) (t : ValTy) (v : V) : Slot :=
  match op with
  | .literal => { param := n, text := constLit t v }
  | .named => { param := n, text := constName op t v, decls := [constDecl op t v] }
  | .localVar => { param := n, text := s!"{n}{r}", stmts := [s!"{t.name} {n}{r} = {constLit t v};"] }
  | .localConst => { param := n, text := s!"{n}{r}", stmts := [s!"const {t.name} {n}{r} = {constLit t v};"] }

/-- 値の組1つ分の、宣言、文、期待する行 -/
structure RowOut where
  decls : List String
  stmts : List String
  line : Line
  deriving Inhabited

/-- 値の組の仮引数を定数に置き換えたもの -/
def slotsOf (op : Operand) (i : Inst) (row : List V) (r : Nat) : List Slot :=
  ((i.shape.params.zip i.paramTys).zip row).map fun (x : ((String × Kind) × ValTy) × V) => slotOf op r x.1.1.1 x.1.2 x.2

/-- 仮引数を定数に置き換えた式 -/
def constExpr (i : Inst) (slots : List Slot) : String :=
  substitute i.shape.src (slots.map fun s => (s.param, s.text))

/-- 値の組1つ分を、経路に従って書く -/
def rowOut (p : Path) (i : Inst) (name : String) (row : List V) (r : Nat) : RowOut :=
  let slots := slotsOf p.operand i row r
  let expr := constExpr i slots
  let ret := i.retTy
  let global := s!"{name}_{r}"
  let out := fun (e : String) (atomic : Bool) => s!"println(\"\{{shownConst ret e atomic}}\");"
  let placed : List String × List String :=
    match p.place with
    | .print => ([], [out expr false])
    | .globalConst => ([s!"const {ret.name} {global} = {expr};"], [out global true])
    | .globalVar => ([s!"{ret.name} {global} = {expr};"], [out global true])
    | .localInit => ([], [s!"{ret.name} r{r} = {expr};", out s!"r{r}" true])
    | .localConst => ([], [s!"const {ret.name} r{r} = {expr};", out s!"r{r}" true])
  { decls := slots.flatMap (·.decls) ++ placed.1
    stmts := slots.flatMap (·.stmts) ++ placed.2
    line := lineOf ret s!"{name}: {expr}" (i.result row) }

/--
定数だけの式を、経路に従って書いた検査。
値の組ごとに、式を1つ書いて、その値を1行出力する。
-/
def constCase (p : Path) (i : Inst) : ExecCase :=
  let name := s!"{p.tag}_{i.name}"
  let per := (constRows p.operand i).zipIdx.map fun (x : List V × Nat) => rowOut p i name x.1 x.2
  { name
    decls := i.ty.helpers ++ dedup (per.flatMap (·.decls))
    body := per.flatMap (·.stmts)
    expect := per.map (·.line) }

/-- 経路と、関数の形を型に当てはめたものの並びから、検査を作る -/
def constCases (p : Path) (insts : List Inst) : List ExecCase := insts.map (constCase p)

/-- `bool` だけの式（`&&`、`||`、`bool` の値の三項演算子の全ての形） -/
def boolConstInsts : List Inst := instsOf (logicShapes ++ boolTernaryShapes ++ selectShapes) (·.isBool)

/-- `bool` だけの式のうち、経路を増やして確かめるもの -/
def boolConstFew : List Inst :=
  boolConstInsts.filter fun i => ["and", "or", "or_and", "and_or", "not_and", "or_not", "eq_and", "select", "nest_else", "cond_or"].contains i.shape.stem

/-- 型のある式のうち、`int` だけで確かめる形 -/
def intConstInsts : List Inst :=
  instsOf (selectShapes ++ compareShapes) (· == .int .int)

/--
型のある式。

- 値を選ぶ三項演算子（`select`）は、`bool` を除く全ての型
- 比較を被演算子と条件にした形（`and_range`、`or_range`、`pick_gt`）は、整数の8つの型と `char`
- 他の形は、`int`
-/
def typedConstInsts : List Inst :=
  let wide := ["select", "and_range", "or_range", "pick_gt"]
  instsOf ((selectShapes ++ compareShapes).filter fun sh => wide.contains sh.stem) (fun t => !t.isBool && t != .int .int) ++
  intConstInsts

/--
配列の大きさに使う定数の検査。
`bool` の定数の式の値で、三項演算子が `3` か `5` を選び、その定数を配列の大きさにする。
`docs/tutorials/ja/advanced/const.md` は、定数式に三項演算子を書けることと、`const` を配列の大きさに使えることを定めている。
-/
def sizeCase (i : Inst) : ExecCase :=
  let name := s!"size_{i.name}"
  let per := (constRows .named i).zipIdx.map fun (x : List V × Nat) =>
    let r := x.2
    let expr := constExpr i (slotsOf .named i x.1 r)
    let flag := s!"{name}_{r}"
    let size := s!"{name}_n{r}"
    ({ decls := [s!"const bool {flag} = {expr};", s!"const int {size} = {flag} ? 3 : 5;"]
       stmts := [s!"int[{size}] xs{r};", s!"println(\"\{xs{r}.size()}\");"]
       line := Line.exact (toString (Logic.cond (i.result x.1).truth (3 : Nat) 5))
         s!"{name}: {expr} ? 3 : 5 を大きさにした配列の size()" } : RowOut)
  { name
    decls := boolConsts ++ per.flatMap (·.decls)
    body := per.flatMap (·.stmts)
    expect := per.map (·.line) }

-- 経路ごとの書き方
#guard (constCase Path.literal ⟨shapeOf "or_and", .bool⟩).body.take 2 ==
  ["println(\"{true || true && true}\");", "println(\"{true || true && false}\");"]
#guard (constCase Path.literal ⟨shapeOf "or_and", .bool⟩).expect.map (·.text) ==
  ["true", "true", "true", "true", "true", "false", "false", "false"]
#guard (constCase Path.named ⟨shapeOf "and", .bool⟩).decls == [
  "const bool K_T = true;", "const bool named_and_bool_0 = K_T && K_T;",
  "const bool K_F = false;", "const bool named_and_bool_1 = K_T && K_F;",
  "const bool named_and_bool_2 = K_F && K_T;", "const bool named_and_bool_3 = K_F && K_F;" ]
#guard (constCase Path.named ⟨shapeOf "and", .bool⟩).body.take 1 == ["println(\"{named_and_bool_0}\");"]
#guard (constCase Path.global ⟨shapeOf "select", .int .int⟩).decls ==
  ["int global_select_int_0 = true ? -7 : 0;", "int global_select_int_1 = false ? -7 : 0;"]
#guard (constCase Path.global ⟨shapeOf "select", .int .int⟩).expect.map (·.text) == ["-7", "0"]
#guard (constCase Path.localVar ⟨shapeOf "select", .int .char⟩).body == [
  "bool c0 = true;", "char a0 = 0 as char;", "char b0 = 128 as char;", "println(\"{(c0 ? a0 : b0) as int}\");",
  "bool c1 = false;", "char a1 = 0 as char;", "char b1 = 128 as char;", "println(\"{(c1 ? a1 : b1) as int}\");" ]
#guard (constCase Path.localVar ⟨shapeOf "select", .int .char⟩).expect.map (·.text) == ["0", "128"]
#guard (constCase Path.localConst ⟨shapeOf "max", .int .int⟩).body.take 4 ==
  ["const int a0 = -2147483648;", "const int b0 = -2147483648;", "const int r0 = (a0 > b0) ? a0 : b0;", "println(\"{r0}\");"]
#guard (constCase Path.named ⟨shapeOf "select", .flt .float⟩).decls == [
  "float float_of_bits(uint b) { float* p = (&b) as float*; return *p; }",
  "uint bits_of_float(float d) { uint* p = (&d) as uint*; return *p; }",
  "const bool K_T = true;", "const float K_float_0 = 1.5;", "const float K_float_1 = 2.5;",
  "const float named_select_float_0 = K_T ? K_float_0 : K_float_1;",
  "const bool K_F = false;", "const float named_select_float_1 = K_F ? K_float_0 : K_float_1;" ]
#guard (constCase Path.named ⟨shapeOf "select", .flt .float⟩).body == [
  "println(\"{bits_of_float(named_select_float_0)}\");", "println(\"{bits_of_float(named_select_float_1)}\");" ]
#guard (constCase Path.named ⟨shapeOf "select", .flt .float⟩).expect.map (·.text) == ["1069547520", "1075838976"]
-- 比較を被演算子にした式は、比較の結果の全ての組を通る
#guard (constRows .named ⟨shapeOf "and_range", .int .tiny⟩) == [
  [.n (-128), .n (-128), .n (-128)], [.n (-128), .n (-128), .n 0], [.n 0, .n (-128), .n (-128)], [.n 0, .n (-128), .n 127] ]
#guard (constCase Path.named ⟨shapeOf "and_range", .int .tiny⟩).expect.map (·.text) == ["false", "false", "false", "true"]
#guard (constCase Path.named ⟨shapeOf "or_range", .int .utiny⟩).expect.map (·.text) == ["false", "true", "true", "true"]
-- 値の組を間引いても、式の中の全ての式の値の並びは、間引く前と同じだけ現れる
#guard typedConstInsts.all fun i =>
  (dedup ((fullRows .named i).map (signature i))).length == (dedup ((constRows .named i).map (signature i))).length
#guard typedConstInsts.all fun i => (constRows .named i).length ≥ 2 && (constRows .named i).length ≤ 27
#guard boolConstInsts.all fun i => (constRows .literal i).length ≤ 32
-- 間引いた組は、間引く前の組の一部である
#guard boolConstInsts.all fun i => (constRows .literal i).all (fullRows .literal i).contains
#guard (constRows .literal ⟨shapeOf "and8", .bool⟩).length == 18
#guard (constCase Path.literal ⟨shapeOf "and8", .bool⟩).expect.map (·.text) == "true" :: List.replicate 17 "false"
#guard (constCase Path.literal ⟨shapeOf "or8", .bool⟩).expect.map (·.text) == ["true", "false"] ++ List.replicate 16 "true"
-- 三項演算子は、どの型でも、両方の枝を選ぶ
#guard typedConstInsts.all fun i =>
  i.shape.ret != .val || (dedup ((constRows .named i).map i.result)).length ≥ 2
-- 配列の大きさ
#guard ((sizeCase ⟨shapeOf "and", .bool⟩).decls.drop 2).take 2 ==
  ["const bool size_and_bool_0 = K_T && K_T;", "const int size_and_bool_n0 = size_and_bool_0 ? 3 : 5;"]
#guard (sizeCase ⟨shapeOf "and", .bool⟩).body.take 2 == ["int[size_and_bool_n0] xs0;", "println(\"{xs0.size()}\");"]
#guard (sizeCase ⟨shapeOf "and", .bool⟩).expect.map (·.text) == ["3", "5", "5", "5"]

end CmVerify.Items.Cm.Op11
