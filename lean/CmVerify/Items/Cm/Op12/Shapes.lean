import CmVerify.Items.Cm.Op12.Values

/-!
# CM-OP-12 の式の木と、関数を値の組で呼ぶ検査

連結と比較の式を、文法が読み取る木と同じ形（`Expr` と `Rel`）で書き、木から、Cmのソースの式と、その値の両方を作る。

- ソースの式は、木をそのまま書き出す（括弧は、木に書いた所にだけ付く）
- 値は、木を `CmVerify/Spec/Text.lean` の定義で計算する
- `docs/design/cm_grammar.md` の `additive_expr ::= multiplicative_expr | additive_expr ('+' | '-') multiplicative_expr` のとおり、`+` は左から順に結び付く
  - `a + b + c` は `cat (cat a b) c` と書く
  - `+` の右側に、括弧の無い `+` の式を置いた木は、文法が読み取る形と食い違うので、作らない（`wellFormed` で確かめる）
- `relational_expr` と `equality_expr` は、`additive_expr` より弱く結び付くので、`a + b == c + d` は、両側の連結を先に計算してから比べる

式を1つだけ返す関数や、文を幾つか持つ関数（`Fn`）は、値の配列をループで回して、仮引数の値の全ての組を実行時に計算する（`loopCase`）。
被演算子の多い関数は、値の並びを1つずつずらしながら呼ぶ（`rotCase`）。
-/

namespace CmVerify.Items.Cm.Op12

open CmVerify.Gen
open CmVerify.Spec

/-- 引数をそのまま返す関数（関数の戻り値を被演算子にするために使う） -/
def sameDecl : String := "string same(string s) { return s; }"

/-- 文字列の式（文法が読み取る木と同じ形で書く） -/
inductive Expr where
  /-- 変数か仮引数 -/
  | var (name : String)
  /-- 文字列リテラル -/
  | str (s : String)
  /-- `l + r` -/
  | cat (l r : Expr)
  /-- 括弧で囲んだ式 -/
  | paren (e : Expr)
  /-- 引数をそのまま返す関数 `same` の呼び出し -/
  | same (e : Expr)
  deriving Repr, BEq, Inhabited

/-- 木を `a + b` の形で書けるようにする（Leanの `+` も左から順に結び付く） -/
instance : Add Expr := ⟨Expr.cat⟩

namespace Expr

/-- Cmのソースの式 -/
def src : Expr → String
  | .var n => n
  | .str s => lit s
  | .cat l r => s!"{l.src} + {r.src}"
  | .paren e => s!"({e.src})"
  | .same e => s!"same({e.src})"

/-- 式の値（`env` は、変数の名前と値の組） -/
def val (env : List (String × String)) : Expr → String
  | .var n => (env.lookup n).getD ""
  | .str s => s
  | .cat l r => Text.concat (l.val env) (r.val env)
  | .paren e => e.val env
  | .same e => e.val env

/-- 式に現れる変数 -/
def vars : Expr → List String
  | .var n => [n]
  | .str _ => []
  | .cat l r => l.vars ++ r.vars
  | .paren e => e.vars
  | .same e => e.vars

/-- 関数 `same` を使うかどうか -/
def usesSame : Expr → Bool
  | .var _ => false
  | .str _ => false
  | .cat l r => l.usesSame || r.usesSame
  | .paren e => e.usesSame
  | .same _ => true

/-- 文法が読み取る形と同じ木かどうか（`+` の右側に、括弧の無い `+` の式を置いていない） -/
def wellFormed : Expr → Bool
  | .var _ => true
  | .str _ => true
  | .cat l r =>
    l.wellFormed && r.wellFormed &&
    (match r with
     | .cat _ _ => false
     | _ => true)
  | .paren e => e.wellFormed
  | .same e => e.wellFormed

/-- 変数を、別の式に置き換える（置き換える先は、変数かリテラルにする） -/
def subst (f : String → Expr) : Expr → Expr
  | .var n => f n
  | .str s => .str s
  | .cat l r => .cat (l.subst f) (r.subst f)
  | .paren e => .paren (e.subst f)
  | .same e => .same (e.subst f)

end Expr

-- `+` は左から順に結び付き、括弧は木に書いた所にだけ付く
#guard (Expr.var "a" + Expr.var "b" + Expr.var "c").src == "a + b + c"
#guard (Expr.var "a" + Expr.var "b" + Expr.var "c") == Expr.cat (Expr.cat (.var "a") (.var "b")) (.var "c")
#guard (Expr.var "a" + Expr.paren (Expr.var "b" + Expr.var "c")).src == "a + (b + c)"
#guard (Expr.str "<" + Expr.same (Expr.var "a") + Expr.str "{}").src == "\"<\" + same(a) + \"\\{\\}\""
#guard (Expr.var "a" + Expr.var "b" + Expr.var "c").wellFormed
#guard !(Expr.cat (.var "a") (Expr.cat (.var "b") (.var "c"))).wellFormed
-- 値は、左から順に続けた文字列になる
#guard (Expr.var "a" + Expr.str "-" + Expr.var "b").val [("a", "x"), ("b", "y")] == "x-y"
#guard (Expr.var "b" + Expr.paren (Expr.var "a" + Expr.var "b")).val [("a", "x"), ("b", "y")] == "yxy"

/-- 文字列の比較の式 -/
structure Rel where
  op : CmpOp
  l : Expr
  r : Expr
  deriving Inhabited

namespace Rel

/-- Cmのソースの式（連結は比較より強く結び付くので、両側に括弧を付けない） -/
def src (x : Rel) : String := s!"{x.l.src} {x.op.symbol} {x.r.src}"

/-- 式の値 -/
def val (env : List (String × String)) (x : Rel) : Bool := Text.cmp x.op (x.l.val env) (x.r.val env)

def vars (x : Rel) : List String := x.l.vars ++ x.r.vars

def usesSame (x : Rel) : Bool := x.l.usesSame || x.r.usesSame

def wellFormed (x : Rel) : Bool := x.l.wellFormed && x.r.wellFormed

def subst (f : String → Expr) (x : Rel) : Rel := { x with l := x.l.subst f, r := x.r.subst f }

end Rel

#guard ({ op := .lt, l := .var "a" + .var "b", r := .var "c" + .var "d" } : Rel).src == "a + b < c + d"
#guard ({ op := .ge, l := .var "a", r := .str "abc" } : Rel).src == "a >= \"abc\""
#guard ({ op := .eq, l := .var "a" + .var "b", r := .var "c" } : Rel).val [("a", "ab"), ("b", "c"), ("c", "abc")]

/-- 仮引数と戻り値の型 -/
inductive Ty where
  | str
  | int
  | bool
  deriving Repr, BEq, Inhabited

/-- Cmのソースでの型の名前 -/
def Ty.name : Ty → String
  | .str => "string"
  | .int => "int"
  | .bool => "bool"

/-- 仮引数に渡す値と、戻り値 -/
inductive V where
  | s (v : String)
  | n (v : Int)
  | b (v : Bool)
  deriving Repr, BEq, Inhabited

namespace V

def str : V → String
  | .s v => v
  | _ => ""

def int : V → Int
  | .n v => v
  | _ => 0

def bool : V → Bool
  | .b v => v
  | _ => false

/-- Cmのソースに書く形 -/
def src : V → String
  | .s v => lit v
  | .n v => toString v
  | .b v => boolText v

/-- `int` と `bool` の値を出力したときの表記 -/
def text : V → String
  | .s v => v
  | .n v => toString v
  | .b v => boolText v

end V

/-- 確かめる関数 -/
structure Fn where
  /-- 関数の名前（組み合わせの名前になる） -/
  name : String
  /-- 仮引数の名前と型 -/
  params : List (String × Ty)
  /-- 戻り値の型 -/
  ret : Ty := .str
  /-- 関数が使う宣言 -/
  extra : List String := []
  /-- 関数の本体の文 -/
  body : String
  /-- 引数の値から、戻り値を意味論の定義で求める -/
  eval : List V → V
  /-- 結果の文字列の出力の書き方（指定が無ければ、結果の値から決める） -/
  display : Option Display := none
  deriving Inhabited

namespace Fn

/-- 関数の定義 -/
def source (f : Fn) : String :=
  s!"{f.ret.name} {f.name}({", ".intercalate (f.params.map fun (n, t) => s!"{t.name} {n}")}) \{ {f.body} }"

/-- 関数が使う宣言と、関数そのもの -/
def decls (f : Fn) : List String := f.extra ++ [f.source]

/-- 何の結果か -/
def describe (f : Fn) (args : List V) : String := s!"{f.name}({", ".intercalate (args.map V.src)})"

end Fn

/-- 連結の式を1つだけ返す関数（全ての仮引数が `string`） -/
def exprFn (name : String) (params : List String) (e : Expr) : Fn :=
  { name, params := params.map fun p => (p, Ty.str), ret := .str
    extra := if e.usesSame then [sameDecl] else []
    body := s!"return {e.src};"
    eval := fun args => .s (e.val (params.zip (args.map V.str))) }

/-- 比較の式を1つだけ返す関数（全ての仮引数が `string`） -/
def relFn (name : String) (params : List String) (r : Rel) : Fn :=
  { name, params := params.map fun p => (p, Ty.str), ret := .bool
    extra := if r.usesSame then [sameDecl] else []
    body := s!"return {r.src};"
    eval := fun args => .b (r.val (params.zip (args.map V.str))) }

#guard (exprFn "cat2" ["a", "b"] (.var "a" + .var "b")).source == "string cat2(string a, string b) { return a + b; }"
#guard (relFn "lt_text" ["a", "b"] { op := .lt, l := .var "a", r := .var "b" }).source == "bool lt_text(string a, string b) { return a < b; }"
#guard (exprFn "f" ["a"] (.same (.var "a"))).decls == [sameDecl, "string f(string a) { return same(a); }"]
#guard (exprFn "cat2" ["a", "b"] (.var "b" + .var "a")).eval [.s "x", .s "y"] == .s "yx"

/-- 仮引数に渡す値の候補（`bool` の仮引数には、真と偽の両方を渡す） -/
structure Pool where
  /-- `string` の仮引数に渡す値 -/
  strs : List String := []
  /-- `int` の仮引数に渡す値 -/
  ints : List Int := []
  deriving Inhabited

/-- 型ごとの値の候補 -/
def Pool.cands (p : Pool) : Ty → List V
  | .str => p.strs.map V.s
  | .int => p.ints.map V.n
  | .bool => [V.b true, V.b false]

/-- 仮引数ごとの値の候補から、全ての組を作る（先頭の仮引数が、いちばん外側のループになる） -/
def product : List (List V) → List (List V)
  | [] => [[]]
  | xs :: rest => xs.flatMap fun x => (product rest).map (x :: ·)

/-- 字下げ -/
def indent (depth : Nat) : String := String.ofList (List.replicate (4 * depth) ' ')

/-- 1つの値の集まりについて、全ての組で関数を呼ぶ文と、期待する行 -/
structure Nest where
  stmts : List String
  expect : List Line
  decls : List String
  imports : List String
  deriving Inhabited

/--
値の配列をループで回して、仮引数の値の全ての組で関数を呼ぶ文を作る。
`k` は、同じ検査の中で、配列とループの変数の名前を分けるための番号である。
埋め込みのNULを含む値は、バイトの並びから実行時に作る（`build`）。
-/
def loopNest (f : Fn) (k : Nat) (p : Pool) : Nest :=
  let tys := f.params.map (·.2)
  let rows := product (tys.map p.cands)
  let display := f.display.getD (Display.of (rows.map fun row => (f.eval row).str))
  let arr := fun (t : Ty) =>
    match t with
    | .str => s!"vs{k}"
    | .int => s!"ns{k}"
    | .bool => s!"cs{k}"
  let built := build s!"zb{k}x" p.strs
  let arrays := (dedup tys).map fun t =>
    let exprs :=
      match t with
      | .str => built.exprs
      | _ => (p.cands t).map V.src
    s!"{t.name}[{exprs.length}] {arr t} = [{", ".intercalate exprs}];"
  let usesStr := tys.contains Ty.str
  let n := tys.length
  let opens := tys.zipIdx.map fun (t, j) =>
    s!"{indent j}for (int q{k}x{j} = 0; q{k}x{j} < {(p.cands t).length}; q{k}x{j}++) \{"
  let args := tys.zipIdx.map fun (t, j) => s!"{arr t}[q{k}x{j}]"
  let call := s!"{f.name}({", ".intercalate args})"
  let stmt :=
    match f.ret with
    | .str => display.stmt call
    | _ => "println(\"{" ++ call ++ "}\");"
  let closes := (List.range n).reverse.map fun j => s!"{indent j}}"
  let expect := rows.flatMap fun row =>
    match f.eval row with
    | .s v => display.lines (f.describe row) v
    | other => [Line.exact other.text (f.describe row)]
  { stmts := (if usesStr then built.prelude else []) ++ arrays ++ opens ++ [s!"{indent n}{stmt}"] ++ closes
    expect
    decls := if f.ret == .str then display.decls else []
    imports := if usesStr then built.imports else [] }

/-- 値の集まりごとに、全ての組で関数を呼ぶ検査 -/
def loopCase (f : Fn) (pools : List Pool) : ExecCase :=
  let nests := pools.zipIdx.map fun (p, k) => loopNest f k p
  { name := f.name
    imports := dedup (nests.flatMap (·.imports))
    decls := f.decls ++ dedup (nests.flatMap (·.decls))
    body := nests.flatMap (·.stmts)
    expect := nests.flatMap (·.expect) }

/--
被演算子の多い関数を、値の並びを1つずつずらしながら呼ぶ検査（全ての仮引数が `string` の関数に使う）。
`r` 回目の呼び出しでは、`p` 番目の仮引数に、`(r + p)` を値の数で割った余りの番号の値を渡す。
-/
def rotCase (f : Fn) (pool : List String) : ExecCase :=
  let m := pool.length
  let n := f.params.length
  let rows := (List.range m).map fun r => (List.range n).map fun p => V.s (pool.getD ((r + p) % m) "")
  let display := f.display.getD (Display.of (rows.map fun row => (f.eval row).str))
  let args := (List.range n).map fun p => if p == 0 then "vs[r]" else s!"vs[(r + {p}) % {m}]"
  let call := s!"{f.name}({", ".intercalate args})"
  let built := build "zb" pool
  { name := f.name
    imports := built.imports
    decls := f.decls ++ display.decls
    body := built.prelude ++ [
      s!"string[{m}] vs = [{", ".intercalate built.exprs}];",
      s!"for (int r = 0; r < {m}; r++) \{",
      s!"    {display.stmt call}",
      "}" ]
    expect := rows.flatMap fun row => display.lines (f.describe row) (f.eval row).str }

-- 値の配列をループで回す検査の形
#guard (loopCase (exprFn "cat2" ["a", "b"] (.var "a" + .var "b")) [{ strs := ["x", "yz"] }]).body == [
  "string[2] vs0 = [\"x\", \"yz\"];",
  "for (int q0x0 = 0; q0x0 < 2; q0x0++) {",
  "    for (int q0x1 = 0; q0x1 < 2; q0x1++) {",
  "        show_text(cat2(vs0[q0x0], vs0[q0x1]));",
  "    }",
  "}" ]
#guard ((loopCase (exprFn "cat2" ["a", "b"] (.var "a" + .var "b")) [{ strs := ["x", "yz"] }]).expect.map (·.text)).take 8 ==
  ["v=[xx]", "len=2 blen=2", "b=120", "b=120", "v=[xyz]", "len=3 blen=3", "b=120", "b=121"]
#guard (loopCase (exprFn "cat2" ["a", "b"] (.var "a" + .var "b")) [{ strs := ["x", "yz"] }]).imports == []
-- 埋め込みのNULを含む値は実行時に作り、そのまま出力できない結果がある集まりは、バイトだけを出力する
#guard (loopCase (exprFn "cat2" ["a", "b"] (.var "a" + .var "b")) [{ strs := ["x"] }, { strs := ["{", "A\x00"] }]).body == [
  "string[1] vs0 = [\"x\"];",
  "for (int q0x0 = 0; q0x0 < 1; q0x0++) {",
  "    for (int q0x1 = 0; q0x1 < 1; q0x1++) {",
  "        show_text(cat2(vs0[q0x0], vs0[q0x1]));",
  "    }",
  "}",
  "utiny[] zb1x1 = [65, 0];",
  "string[2] vs1 = [\"\\{\", from_bytes(zb1x1)];",
  "for (int q1x0 = 0; q1x0 < 2; q1x0++) {",
  "    for (int q1x1 = 0; q1x1 < 2; q1x1++) {",
  "        show_bytes(cat2(vs1[q1x0], vs1[q1x1]));",
  "    }",
  "}" ]
#guard (loopCase (exprFn "cat2" ["a", "b"] (.var "a" + .var "b")) [{ strs := ["x"] }, { strs := ["{", "A\x00"] }]).imports == [fromBytesImport]
#guard (loopCase (relFn "lt_text" ["a", "b"] { op := .lt, l := .var "a", r := .var "b" }) [{ strs := ["a", "b"] }]).body == [
  "string[2] vs0 = [\"a\", \"b\"];",
  "for (int q0x0 = 0; q0x0 < 2; q0x0++) {",
  "    for (int q0x1 = 0; q0x1 < 2; q0x1++) {",
  "        println(\"{lt_text(vs0[q0x0], vs0[q0x1])}\");",
  "    }",
  "}" ]
#guard (loopCase (relFn "lt_text" ["a", "b"] { op := .lt, l := .var "a", r := .var "b" }) [{ strs := ["a", "b"] }]).expect.map (·.text) ==
  ["false", "true", "false", "false"]
-- 値の並びをずらしながら呼ぶ検査の形
#guard (rotCase (exprFn "cat3" ["a", "b", "c"] (.var "a" + .var "b" + .var "c")) ["x", "y", "z", "w"]).body == [
  "string[4] vs = [\"x\", \"y\", \"z\", \"w\"];",
  "for (int r = 0; r < 4; r++) {",
  "    show_text(cat3(vs[r], vs[(r + 1) % 4], vs[(r + 2) % 4]));",
  "}" ]
#guard ((rotCase (exprFn "cat3" ["a", "b", "c"] (.var "a" + .var "b" + .var "c")) ["x", "y", "z", "w"]).expect.filter (·.text.startsWith "v=")).map (·.text) ==
  ["v=[xyz]", "v=[yzw]", "v=[zwx]", "v=[wxy]"]
#guard ((rotCase (exprFn "cat2" ["a", "b"] (.var "a" + .var "b")) ["x", "\x00"]).body.take 2) ==
  ["utiny[] zb1 = [0];", "string[2] vs = [\"x\", from_bytes(zb1)];"]

end CmVerify.Items.Cm.Op12
