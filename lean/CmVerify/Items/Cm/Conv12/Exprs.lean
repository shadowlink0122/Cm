import CmVerify.Items.Cm.Conv12.Kinds
import CmVerify.Spec.Logic
import CmVerify.Spec.Text

/-!
# CM-CONV-12 の、実引数に式を書く検査

実引数に、演算、関数の呼び出し、フィールドとメソッド、添字とデリファレンス、三項演算子、`as`、他のコンストラクタで作った値を書き、式の値が仮引数に届くことを確かめる。

- 構造体 `Ex3` は、3つの `int` のフィールドを持ち、コンストラクタ `self(int a0, int a1, int a2)` が、仮引数を順にフィールドへ入れる
- 期待する値は、式を `CmVerify/Spec/Int.lean`、`CmVerify/Spec/Logic.lean`、`CmVerify/Spec/Text.lean` の定義で計算して求める
- 実引数の式は、副作用を持たない（実引数を評価する順序は、規定されていないため）

検査は次のとおりである。

- `expr_<式の種類>`: 宣言の形
- `expr_arith_init`、`expr_arith_auto`、`expr_call_init`、`expr_call_auto`: 初期化子の形と `auto` の形
- `expr_arith_run`: 関数の仮引数で受けた値から、実引数の式を計算する形（値の配列をループで回す）
- `expr_text`、`expr_flags`: `string` と `bool` の仮引数へ、連結、補間、比較、論理演算の結果を渡す形
-/

namespace CmVerify.Items.Cm.Conv12

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Construct

/-- 3つの `int` を受け取る構造体の宣言 -/
def ex3Decls : List String := [
  "struct Ex3 { int a; int b; int c; }",
  "impl Ex3 { self(int a0, int a1, int a2) { self.a = a0; self.b = a1; self.c = a2; } }" ]

/-- `int` の二項演算の値 -/
def intOp (op : BinOp) (a b : Int) : Res Int :=
  let r := CmVerify.Spec.Int.binop op true (BitVec.ofInt 32 a) (BitVec.ofInt 32 b)
  { panic := r.panic, unspec := r.unspec, val := r.val.toInt }

/-- `int` の単項の `-` の値 -/
def intNeg (a : Int) : Int := (CmVerify.Spec.Int.unop .neg (BitVec.ofInt 32 a)).toInt

/-- `int` の比較の値 -/
def intCmp (op : CmpOp) (a b : Int) : Bool := CmVerify.Spec.Int.cmp op true (BitVec.ofInt 32 a) (BitVec.ofInt 32 b)

/-- 値が決まっている（実行時エラーにならず、規定しない値でもない）ときの値 -/
def sure (r : Res Int) : Option Int := if r.panic || r.unspec then none else some r.val

/-- `m + n * 2`、`(m - n) * 3`、`m % n` の値 -/
def arithVals (m n : Int) : List (Option Int) := [
  (sure (intOp .mul n 2)).bind fun t => sure (intOp .add m t),
  (sure (intOp .sub m n)).bind fun t => sure (intOp .mul t 3),
  sure (intOp .mod m n) ]

/-- `m + n * 2`、`(m - n) * 3`、`m % n` の式 -/
def arithArgs : List String := ["m + n * 2", "(m - n) * 3", "m % n"]

/-- 実引数に式を書く検査の元 -/
structure ExprCase where
  /-- 検査の名前に使う名前 -/
  name : String
  /-- 足す宣言 -/
  decls : List String := []
  /-- 先に置く文 -/
  setup : List String := []
  /-- 3つの実引数の式 -/
  args : List String
  /-- 3つの仮引数に届く値 -/
  vals : List (Option Int)
  deriving Inhabited

/-- `m` と `n` の値 -/
def mVal : Int := 7
def nVal : Int := 5

/-- `m` と `n` を宣言する文 -/
def mnSetup : List String := [s!"int m = {mVal};", s!"int n = {nVal};"]

/-- 2倍にする関数と、足す関数 -/
def exFns : List String := [
  "int ex_twice(int v) { return v * 2; }",
  "int ex_add(int p, int q) { return p + q; }" ]

/-- `ex_twice` の値 -/
def twice (v : Int) : Option Int := sure (intOp .mul v 2)

/-- `ex_add` の値 -/
def added (p q : Int) : Option Int := sure (intOp .add p q)

/-- 実引数に式を書く検査の一覧 -/
def exprCases : List ExprCase := [
  -- 算術の演算
  { name := "arith", setup := mnSetup, args := arithArgs, vals := arithVals mVal nVal },
  -- 関数の呼び出し
  { name := "call", decls := exFns, setup := mnSetup
    args := ["ex_twice(m)", "ex_add(m, n)", "ex_twice(ex_add(n, 1))"]
    vals := [twice mVal, added mVal nVal, (added nVal 1).bind twice] },
  -- フィールドとメソッド
  { name := "member"
    decls := ["struct Pt { int x; int y; }", "impl Pt { int sum() { return self.x + self.y; } }"]
    setup := ["Pt p = Pt{x: 3, y: -4};"]
    args := ["p.x", "p.y", "p.sum()"]
    vals := [some 3, some (-4), added 3 (-4)] },
  -- 配列の要素と、ポインタのデリファレンス
  { name := "index"
    setup := ["int[3] arr = [7, 8, 9];", "int* q = &arr[1];"]
    args := ["arr[0]", "*q", "arr[2]"]
    vals := [some 7, some 8, some 9] },
  -- 三項演算子
  { name := "ternary"
    setup := mnSetup ++ ["bool yes = m > n;"]
    args := ["yes ? m : n", "(m < n) ? 1 : 2", "yes ? (m + 1) : (n + 1)"]
    vals := [
      some (Logic.cond (intCmp .gt mVal nVal) mVal nVal),
      some (Logic.cond (intCmp .lt mVal nVal) 1 2),
      Logic.cond (intCmp .gt mVal nVal) (added mVal 1) (added nVal 1) ] },
  -- `as` による変換
  { name := "cast"
    setup := ["long big = 4294967301;"]
    args := ["big as int", "'A' as int", "true as int"]
    vals := [
      some (CmVerify.Spec.Int.cast true 32 (BitVec.ofInt 64 4294967301)).toInt,
      some (CmVerify.Spec.Int.cast false 32 (BitVec.ofNat 8 'A'.toNat)).toInt,
      some (CmVerify.Spec.Int.ofBool 32 true).toInt ] },
  -- 他のコンストラクタで作った値のフィールド
  { name := "object"
    setup := ["Ex3 first(1, 2, 3);"]
    args := ["first.c", "first.b", "first.a"]
    vals := [some 3, some 2, some 1] },
  -- コンストラクタで作った値を返す関数
  { name := "returned"
    decls := ["Ex3 ex_make(int k) { Ex3 made(k, k + 1, k + 2); return made; }"]
    setup := ["Ex3 kept = ex_make(40);"]
    args := ["ex_make(10).a", "kept.b", "ex_make(20).c"]
    vals := [some 10, added 40 1, added 20 2] },
  -- 符号の反転と、括弧
  { name := "negative", setup := mnSetup
    args := ["-1", "(2)", "-m"]
    vals := [some (intNeg 1), some 2, some (intNeg mVal)] },
  -- 同じ変数を2回書く
  { name := "same", setup := mnSetup
    args := ["m", "m", "n"]
    vals := [some mVal, some mVal, some nVal] } ]

/-- 3つの値の行 -/
def ex3Line (vals : List (Option Int)) (what : String) : List Line :=
  match vals.mapM id with
  | some vs => [Line.exact (" ".intercalate (vs.map toString)) what]
  | none => []

/-- 1つの式の検査（`f` は呼び出しの形） -/
def exprCaseOf (e : ExprCase) (f : Form) : ExecCase :=
  let call := f.stmt "Ex3" "x" e.args
  { name := s!"expr_{e.name}" ++ (if f == .decl then "" else s!"_{f.name}")
    decls := ex3Decls ++ e.decls
    body := e.setup ++ [call, printAll ["x.a", "x.b", "x.c"]]
    expect := ex3Line e.vals s!"{call} の a、b、c" }

/-- 関数の仮引数で受ける `m` と `n` の組 -/
def arithPairs : List (Int × Int) := [(7, 5), (-9, 4), (100000, 7)]

/-- 関数の仮引数で受けた値から、実引数の式を計算する検査 -/
def exprRunCase : ExecCase :=
  let call := Form.decl.stmt "Ex3" "x" arithArgs
  { name := "expr_arith_run"
    decls := ex3Decls ++ [s!"void ex_from(int m, int n) \{ {call} {printAll ["x.a", "x.b", "x.c"]} }"]
    body := [
      s!"int[{arithPairs.length}] ms = [{", ".intercalate (arithPairs.map fun p => toString p.1)}];",
      s!"int[{arithPairs.length}] ns = [{", ".intercalate (arithPairs.map fun p => toString p.2)}];",
      s!"for (int i = 0; i < {arithPairs.length}; i++) \{",
      "    ex_from(ms[i], ns[i]);",
      "}" ]
    expect := arithPairs.flatMap fun (m, n) => ex3Line (arithVals m n) s!"{call} の a、b、c（m = {m}、n = {n}）" }

/-- `string` の仮引数へ、連結と補間の結果を渡す検査 -/
def exprTextCase : ExecCase :=
  { name := "expr_text"
    decls := [
      "struct ExText { string s; int n; }",
      "impl ExText { self(string a0, int a1) { self.s = a0; self.n = a1; } }" ]
    body := [
      s!"int m = {mVal};",
      "string base = \"n=\";",
      "ExText x(\"ab\" + \"cd\", 4);",
      "println(\"[{x.s}] {x.n}\");",
      "ExText y(base + \"seven\", m);",
      "println(\"[{y.s}] {y.n}\");",
      "ExText z(\"m={m}\", m + 1);",
      "println(\"[{z.s}] {z.n}\");" ]
    expect := [
      Line.exact s!"[{Text.concat "ab" "cd"}] 4" "リテラルどうしの連結",
      Line.exact s!"[{Text.concat "n=" "seven"}] {mVal}" "変数とリテラルの連結",
      Line.exact s!"[m={mVal}] {mVal + 1}" "補間を含むリテラル" ] }

/-- `bool` の仮引数へ、比較と論理演算の結果を渡す検査 -/
def exprFlagsCase : ExecCase :=
  let yes := intCmp .gt mVal nVal
  { name := "expr_flags"
    decls := [
      "struct ExFlags { bool p; bool q; int n; }",
      "impl ExFlags { self(bool a0, bool a1, int a2) { self.p = a0; self.q = a1; self.n = a2; } }" ]
    body := mnSetup ++ [
      "bool yes = m > n;",
      "ExFlags x(m > n, m == n, 3);",
      "println(\"{x.p} {x.q} {x.n}\");",
      "ExFlags y(yes && (n > 0), !yes, 4);",
      "println(\"{y.p} {y.q} {y.n}\");" ]
    expect := [
      Line.exact s!"{intCmp .gt mVal nVal} {intCmp .eq mVal nVal} 3" "比較の結果",
      Line.exact s!"{Logic.land yes (intCmp .gt nVal 0)} {!yes} 4" "論理演算の結果" ] }

/-- 実引数に式を書く検査 -/
def exprAllCases : List ExecCase :=
  exprCases.map (exprCaseOf · .decl) ++
  ((exprCases.take 2).flatMap fun e => [exprCaseOf e .init, exprCaseOf e .auto]) ++
  [exprRunCase, exprTextCase, exprFlagsCase]

-- 全ての式の値が決まっている（あふれも、ゼロ除算も無い）
#guard exprCases.all fun e => e.vals.all (·.isSome) && e.vals.length == 3 && e.args.length == 3
#guard arithPairs.all fun (m, n) => (arithVals m n).all (·.isSome)
-- 式の値の例
#guard (exprCases.map fun e => (e.name, e.vals.filterMap id)) == [
  ("arith", [17, 6, 2]), ("call", [14, 12, 12]), ("member", [3, -4, -1]), ("index", [7, 8, 9]),
  ("ternary", [7, 2, 8]), ("cast", [5, 65, 1]), ("object", [3, 2, 1]), ("returned", [10, 41, 22]),
  ("negative", [-1, 2, -7]), ("same", [7, 7, 5]) ]
-- 余りの符号は、被除数に揃う
#guard arithVals (-9) 4 == [some (-1), some (-39), some (-1)]
#guard exprRunCase.expect.map (·.text) == ["17 6 2", "-1 -39 -1", "100014 299979 5"]
#guard exprTextCase.expect.map (·.text) == ["[abcd] 4", "[n=seven] 7", "[m=7] 8"]
#guard exprFlagsCase.expect.map (·.text) == ["true false 3", "true false 4"]
-- 生成するソースの例
#guard (exprCaseOf exprCases[0]! .decl).body == [
  "int m = 7;", "int n = 5;", "Ex3 x(m + n * 2, (m - n) * 3, m % n);", "println(\"{x.a} {x.b} {x.c}\");" ]
#guard (exprCaseOf exprCases[1]! .auto).body.getLast? == some "println(\"{x.a} {x.b} {x.c}\");"
#guard (exprCaseOf exprCases[1]! .auto).name == "expr_call_auto"
#guard exprAllCases.length == 17
-- 意味論の定義で、3つの `int` の実引数は、ただ1つのコンストラクタを呼ぶ
#guard Construct.call [[.int .int, .int .int, .int .int]] [.int .int, .int .int, .int .int] == some (.calls 0)

end CmVerify.Items.Cm.Conv12
