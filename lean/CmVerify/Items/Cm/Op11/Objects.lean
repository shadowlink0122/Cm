import CmVerify.Items.Cm.Op11.Cases

/-!
# CM-OP-11 の、数でない値を選ぶ三項演算子

三項演算子が、文字列、構造体、配列、ポインタ、enumの値を選ぶ場合を確かめる。
選んだ値は、フィールド、要素、指す先を出力して見分ける。
期待値は、枝に書いた値を出力したときの文字列を、`Spec.Logic.cond` で選んだものである。

値の型ごとに、次の書き方を確かめる。

- 関数の仮引数を選んで返す（`T select(bool c, T a, T b) { return c ? a : b; }`）
- 入れ子（`c ? x : d ? y : z`）
- ローカル変数を選ぶ
- 枝に、値を作る式（リテラル、アドレスを取る式）を直接書く
- 条件が定数（リテラルと `const`）
- グローバル変数の初期化子に書く
  - `docs/design/CANONICAL_SPEC.md` の10.19節は、定数だけで決まる初期化子に、条件が定数の三項演算子を挙げている（選ぶ値が配列、構造体、ポインタの場合を含む）

文字列では、枝の中で値を作る書き方（連結と、文字列を返す関数の呼び出し）も確かめる（`tempCases`）。

枝に書くアドレスを取る式は、括弧で囲む。
括弧の無い形（`c ? &u : &v`）は、`CmVerify/Items/Cm/Op11/Shapes.lean` の `branchShapes` で確かめる。
-/

namespace CmVerify.Items.Cm.Op11

open CmVerify.Gen
open CmVerify.Spec

/-- 三項演算子で選ぶ値の型 -/
structure Obj where
  /-- 検査の名前に使う語 -/
  tag : String
  /-- Cmの型 -/
  ty : String
  /-- 型の宣言と、値を出力するのに使う関数 -/
  decls : List String := []
  /-- 値を作る式（ポインタの型では、指す先の値を作る式） -/
  exprs : List String
  /-- 値を出力したときの文字列 -/
  texts : List String
  /-- 変数の値を出力する文字列の中身 -/
  shown : String → String
  /-- ポインタの型のときの、指す先の型（値は、指す先の変数のアドレスにする） -/
  target : Option String := none
  deriving Inhabited

namespace Obj

/-- 指す先の変数の宣言（`pre` は、変数の名前の先頭） -/
def targets (o : Obj) (pre : String) : List String :=
  match o.target with
  | some t => o.exprs.zipIdx.map fun (e, j) => s!"{t} {pre}{j} = {e};"
  | none => []

/-- `j` 番目の値を作る式 -/
def value (o : Obj) (pre : String) (j : Nat) : String :=
  if o.target.isSome then s!"&{pre}{j}" else o.exprs.getD j ""

/-- `j` 番目の値を作る式を、三項演算子の枝に書く形（アドレスを取る式は、括弧で囲む） -/
def branch (o : Obj) (pre : String) (j : Nat) : String :=
  if o.target.isSome then s!"(&{pre}{j})" else o.exprs.getD j ""

/-- `j` 番目の値を出力したときの文字列 -/
def text (o : Obj) (j : Nat) : String := o.texts.getD j ""

/-- 変数の値を出力する文 -/
def print (o : Obj) (var : String) : String := s!"println(\"{o.shown var}\");"

/-- 値を入れた変数 `k0`、`k1`、`k2` の宣言（指す先の変数の宣言を含む） -/
def locals (o : Obj) : List String :=
  o.targets "t" ++ (List.range 3).map fun j => s!"{o.ty} k{j} = {o.value "t" j};"

end Obj

private def pointDecl : String := "struct Point { int x; int y; }"
private def points : List String := ["Point { x: 1, y: 2 }", "Point { x: -3, y: 4 }", "Point { x: 2147483647, y: -2147483647 }"]
private def pointTexts : List String := ["1 2", "-3 4", "2147483647 -2147483647"]

/-- タグ付きのenumと、値を取り出す関数（`docs/tutorials/ja/types/enums.md` の例と同じ定義） -/
def optDecls : List String := [
  "enum Opt { None, Some(int) }",
  "int unwrap_or(Opt o, int fallback) { return match (o) { Opt::Some(v) => v, Opt::None => fallback, }; }" ]

/-- 確かめる型 -/
def objs : List Obj := [
  { tag := "string", ty := "string"
    exprs := ["\"left\"", "\"right side\"", "\"\""], texts := ["[left]", "[right side]", "[]"]
    shown := fun v => s!"[\{{v}}]" },
  { tag := "point", ty := "Point", decls := [pointDecl]
    exprs := points, texts := pointTexts
    shown := fun v => s!"\{{v}.x} \{{v}.y}" },
  -- 間に詰め物が入る構造体
  { tag := "wide", ty := "Wide", decls := ["struct Wide { tiny head; long v; tiny tail; }"]
    exprs := ["Wide { head: 1, v: 9000000000, tail: 2 }", "Wide { head: -3, v: -9000000000, tail: 4 }", "Wide { head: 5, v: 6, tail: -7 }"]
    texts := ["1 9000000000 2", "-3 -9000000000 4", "5 6 -7"]
    shown := fun v => s!"\{{v}.head} \{{v}.v} \{{v}.tail}" },
  -- レジスタに載らない大きさの構造体
  { tag := "big", ty := "Big", decls := ["struct Big { long a; long b; long c; long d; long e; }"]
    exprs := ["Big { a: 1, b: 2, c: 3, d: 4, e: 5 }", "Big { a: -1, b: -2, c: -3, d: -4, e: -5 }", "Big { a: 10, b: 20, c: 30, d: 40, e: 50 }"]
    texts := ["1 2 3 4 5", "-1 -2 -3 -4 -5", "10 20 30 40 50"]
    shown := fun v => s!"\{{v}.a} \{{v}.b} \{{v}.c} \{{v}.d} \{{v}.e}" },
  -- 文字列のフィールドを持つ構造体
  { tag := "named", ty := "Named", decls := ["struct Named { string name; int id; }"]
    exprs := ["Named { name: \"ann\", id: 1 }", "Named { name: \"bob\", id: 2 }", "Named { name: \"\", id: 3 }"]
    texts := ["[ann] 1", "[bob] 2", "[] 3"]
    shown := fun v => s!"[\{{v}.name}] \{{v}.id}" },
  -- 構造体のフィールドを持つ構造体
  { tag := "outer", ty := "Outer", decls := [pointDecl, "struct Outer { Point p; bool flag; }"]
    exprs := ["Outer { p: Point { x: 1, y: 2 }, flag: true }", "Outer { p: Point { x: 3, y: 4 }, flag: false }", "Outer { p: Point { x: 5, y: 6 }, flag: true }"]
    texts := ["1 2 true", "3 4 false", "5 6 true"]
    shown := fun v => s!"\{{v}.p.x} \{{v}.p.y} \{{v}.flag}" },
  -- 配列のフィールドを持つ構造体
  { tag := "holder", ty := "Holder", decls := ["struct Holder { int[3] xs; int n; }"]
    exprs := ["Holder { xs: [1, 2, 3], n: 3 }", "Holder { xs: [4, 5, 6], n: 6 }", "Holder { xs: [7, 8, 9], n: 9 }"]
    texts := ["1 2 3 3", "4 5 6 6", "7 8 9 9"]
    shown := fun v => s!"\{{v}.xs[0]} \{{v}.xs[1]} \{{v}.xs[2]} \{{v}.n}" },
  { tag := "array", ty := "int[3]"
    exprs := ["[1, 2, 3]", "[4, 5, 6]", "[-7, 8, -9]"], texts := ["1 2 3", "4 5 6", "-7 8 -9"]
    shown := fun v => s!"\{{v}[0]} \{{v}[1]} \{{v}[2]}" },
  { tag := "longs", ty := "long[2]"
    exprs := ["[9000000000, -1]", "[-9000000000, 2]", "[3, 4]"], texts := ["9000000000 -1", "-9000000000 2", "3 4"]
    shown := fun v => s!"\{{v}[0]} \{{v}[1]}" },
  { tag := "ptr", ty := "int*", target := some "int"
    exprs := ["11", "22", "33"], texts := ["11", "22", "33"]
    shown := fun v => s!"\{*{v}}" },
  { tag := "point_ptr", ty := "Point*", decls := [pointDecl], target := some "Point"
    exprs := points, texts := pointTexts
    shown := fun v => s!"\{{v}->x} \{{v}->y}" },
  -- 値だけのenum
  { tag := "color", ty := "Color", decls := ["enum Color { Red, Green, Blue }"]
    exprs := ["Color::Red", "Color::Green", "Color::Blue"], texts := ["0", "1", "2"]
    shown := fun v => s!"\{{v} as int}" },
  -- タグ付きのenum（データの無いバリアントを枝に直接書ける）
  { tag := "opt", ty := "Opt", decls := optDecls
    exprs := ["Opt::Some(9)", "Opt::None", "Opt::Some(-5)"], texts := ["9", "-1", "-5"]
    shown := fun v => s!"\{unwrap_or({v}, -1)}" } ]

/-- 真と偽の配列 -/
private def flags : String := "bool[2] cs = [true, false];"

/-- 真と偽の全ての組 -/
private def bools : List Bool := [true, false]

/-- 期待する行 -/
private def pick (o : Obj) (what : String) (c : Bool) (j k : Nat) : Line :=
  Line.exact (Logic.cond c (o.text j) (o.text k)) what

/-- 仮引数を選んで返す関数を、実行時の条件で呼ぶ -/
def selectObj (o : Obj) : ExecCase :=
  let f := s!"select_{o.tag}"
  { name := f
    decls := o.decls ++ [s!"{o.ty} {f}(bool c, {o.ty} a, {o.ty} b) \{ return c ? a : b; }"]
    body := [flags] ++ o.locals ++ [
      "for (int i = 0; i < 2; i++) {",
      s!"    {o.ty} r = {f}(cs[i], k0, k1);",
      s!"    {o.print "r"}",
      "}" ]
    expect := bools.map fun c => pick o s!"{f}({c}, k0, k1)" c 0 1 }

/-- 入れ子の三項演算子で、仮引数を選んで返す関数 -/
def nestObj (o : Obj) : ExecCase :=
  let f := s!"nest_else_{o.tag}"
  { name := f
    decls := o.decls ++ [s!"{o.ty} {f}(bool c, bool d, {o.ty} x, {o.ty} y, {o.ty} z) \{ return c ? x : d ? y : z; }"]
    body := [flags] ++ o.locals ++ [
      "for (int i = 0; i < 2; i++) {",
      "    for (int j = 0; j < 2; j++) {",
      s!"        {o.ty} r = {f}(cs[i], cs[j], k0, k1, k2);",
      s!"        {o.print "r"}",
      "    }",
      "}" ]
    expect := bools.flatMap fun c => bools.map fun d =>
      Line.exact (Logic.cond c (o.text 0) (Logic.cond d (o.text 1) (o.text 2))) s!"{f}({c}, {d}, k0, k1, k2)" }

/-- ローカル変数を選ぶ（入れ子を含む） -/
def localObj (o : Obj) : ExecCase :=
  let name := s!"local_{o.tag}"
  { name
    decls := o.decls
    body := [flags] ++ o.locals ++ [
      "for (int i = 0; i < 2; i++) {",
      s!"    {o.ty} r = cs[i] ? k0 : k1;",
      s!"    {o.print "r"}",
      "    for (int j = 0; j < 2; j++) {",
      s!"        {o.ty} n = cs[i] ? k2 : cs[j] ? k0 : k1;",
      s!"        {o.print "n"}",
      "    }",
      "}" ]
    expect := bools.flatMap fun c =>
      [pick o s!"{name}: {c} ? k0 : k1" c 0 1] ++ bools.map fun d =>
        Line.exact (Logic.cond c (o.text 2) (Logic.cond d (o.text 0) (o.text 1))) s!"{name}: {c} ? k2 : {d} ? k0 : k1" }

/-- 枝に、値を作る式を直接書く -/
def branchObj (o : Obj) : ExecCase :=
  let name := s!"branch_{o.tag}"
  { name
    decls := o.decls
    body := [flags] ++ o.targets "t" ++ [
      "for (int i = 0; i < 2; i++) {",
      s!"    {o.ty} r = cs[i] ? {o.branch "t" 0} : {o.branch "t" 1};",
      s!"    {o.print "r"}",
      "}" ]
    expect := bools.map fun c => pick o s!"{name}: {c} ? {o.branch "t" 0} : {o.branch "t" 1}" c 0 1 }

/-- 条件が定数（リテラルと、名前を付けた `const`） -/
def fixedObj (o : Obj) : ExecCase :=
  let name := s!"fixed_{o.tag}"
  let conds := [("true", true), ("false", false), ("K_T", true), ("K_F", false)]
  { name
    decls := boolConsts ++ o.decls
    body := o.locals ++ conds.zipIdx.flatMap fun ((c, _), j) =>
      [s!"{o.ty} r{j} = {c} ? k0 : k1;", o.print s!"r{j}"]
    expect := conds.map fun (c, v) => pick o s!"{name}: {c} ? k0 : k1" v 0 1 }

/--
グローバル変数の初期化子に書く。
ポインタの型では、グローバル変数のアドレスを枝に書く。
-/
def globalObj (o : Obj) : ExecCase :=
  let name := s!"global_{o.tag}"
  let pre := s!"g_{o.tag}_t"
  let conds := [("true", true), ("false", false), ("K_T", true), ("K_F", false)]
  let inits := conds.zipIdx.map fun ((c, _), j) =>
    s!"{o.ty} g_{o.tag}_{j} = {c} ? {o.branch pre 0} : {o.branch pre 1};"
  { name
    decls := boolConsts ++ o.decls ++ o.targets pre ++ inits
    body := conds.zipIdx.map fun (_, j) => o.print s!"g_{o.tag}_{j}"
    expect := conds.map fun (c, v) => pick o s!"{name}: {c} ? {o.branch pre 0} : {o.branch pre 1}" v 0 1 }

/--
無名の構造体のリテラルを、両方の枝に書く。
`docs/tutorials/ja/basics/control-flow.md` の「三項演算子」は、宣言、代入、引数の期待する型から型の名前が補われると定めている。
-/
def anonCase : ExecCase :=
  { name := "anon_point"
    decls := [pointDecl, "int point_code(Point p) { return p.x * 100 + p.y; }"]
    body := [flags,
      "for (int i = 0; i < 2; i++) {",
      "    Point p = cs[i] ? {x: 1, y: 2} : {x: 3, y: 4};",
      "    println(\"{p.x} {p.y}\");",
      "    Point q = Point { x: 0, y: 0 };",
      "    q = cs[i] ? {x: 5, y: 6} : {x: 7, y: 8};",
      "    println(\"{q.x} {q.y}\");",
      "    int code = point_code(cs[i] ? {x: 9, y: 10} : {x: 11, y: 12});",
      "    println(\"{code}\");",
      "}" ]
    expect := bools.flatMap fun c => [
      Line.exact (Logic.cond c "1 2" "3 4") s!"宣言: {c} ? \{x: 1, y: 2} : \{x: 3, y: 4}",
      Line.exact (Logic.cond c "5 6" "7 8") s!"代入: {c} ? \{x: 5, y: 6} : \{x: 7, y: 8}",
      Line.exact (toString (Logic.cond c (9 * 100 + 10) (11 * 100 + 12))) s!"引数: {c} ? \{x: 9, y: 10} : \{x: 11, y: 12}" ] }

/--
選んだ値は、代入した時点の値である（後で被演算子や枝の変数を書き換えても変わらない）。
-/
def snapshotCase : ExecCase :=
  { name := "snapshot"
    body := [
      "bool a = true;", "bool b = true;",
      "bool both = a && b;", "bool either = a || b;",
      "int x = 7;", "int y = 8;", "bool c = true;",
      "int chosen = c ? x : y;",
      "a = false;", "b = false;", "x = 70;", "y = 80;", "c = false;",
      "println(\"{both} {either} {chosen}\");",
      "println(\"{a && b} {a || b} {c ? x : y}\");" ]
    expect := [
      Line.exact s!"{Logic.land true true} {Logic.lor true true} {Logic.cond true 7 8}" "書き換える前に計算した値",
      Line.exact s!"{Logic.land false false} {Logic.lor false false} {Logic.cond false 70 80}" "書き換えた後に計算した値" ] }

/-- 文字列の前に `hi ` を付けて返す関数（枝に書く呼び出しに使う） -/
private def greetDecl : String := "string greet(string s) { return \"hi \" + s; }"

/-- 文字列を返す関数を、実行時の条件で呼んで出力する文 -/
private def callAndPrint (call : String) : List String :=
  [flags, "for (int i = 0; i < 2; i++) {", s!"    string r = {call};", "    println(\"[{r}]\");", "}"]

/--
枝の中で文字列を作る三項演算子（文字列の連結と、文字列を返す関数の呼び出し）。
選ばれた枝で作った値が、式の値になる。
文字列の連結は、枝の中で値を作るための道具として使う。
-/
def tempCases : List ExecCase := [
  { name := "concat_string"
    decls := ["string concat_string(bool c, string a, string b) { return c ? a + \"-big\" : b + \"-small\"; }"]
    body := callAndPrint "concat_string(cs[i], \"x\", \"y\")"
    expect := bools.map fun c =>
      Line.exact s!"[{Logic.cond c ("x" ++ "-big") ("y" ++ "-small")}]" s!"concat_string({c}, \"x\", \"y\")" },
  { name := "call_string"
    decls := [greetDecl, "string call_string(bool c, string a, string b) { return c ? greet(a) : greet(b); }"]
    body := callAndPrint "call_string(cs[i], \"ann\", \"bob\")"
    expect := bools.map fun c =>
      Line.exact s!"[{Logic.cond c ("hi " ++ "ann") ("hi " ++ "bob")}]" s!"call_string({c}, \"ann\", \"bob\")" },
  { name := "nest_concat_string"
    decls := ["string nest_concat_string(bool c, bool d, string a) { return c ? a + \"1\" : d ? a + \"2\" : a + \"3\"; }"]
    body := [flags,
      "for (int i = 0; i < 2; i++) {",
      "    for (int j = 0; j < 2; j++) {",
      "        string r = nest_concat_string(cs[i], cs[j], \"k\");",
      "        println(\"[{r}]\");",
      "    }",
      "}" ]
    expect := bools.flatMap fun c => bools.map fun d =>
      Line.exact s!"[{Logic.cond c ("k" ++ "1") (Logic.cond d ("k" ++ "2") ("k" ++ "3"))}]" s!"nest_concat_string({c}, {d}, \"k\")" },
  { name := "local_concat_string"
    body := [flags,
      "string base = \"b\";",
      "for (int i = 0; i < 2; i++) {",
      "    string r = cs[i] ? base + \"-big\" : base + \"-small\";",
      "    println(\"[{r}]\");",
      "}" ]
    expect := bools.map fun c =>
      Line.exact s!"[{Logic.cond c ("b" ++ "-big") ("b" ++ "-small")}]" s!"{c} ? base + \"-big\" : base + \"-small\"" } ]

/-- 数でない値を選ぶ検査の全て -/
def objectCases : List ExecCase :=
  objs.flatMap (fun o => [selectObj o, nestObj o, localObj o, branchObj o, fixedObj o, globalObj o]) ++
  [anonCase, snapshotCase] ++ tempCases

-- 型の名前は重ならず、どの型も3つの違う値を持つ
#guard (dedup (objs.map (·.tag))).length == objs.length
#guard objs.all fun o => o.exprs.length == 3 && (dedup o.texts).length == 3
-- 書き方
#guard (selectObj (objs.getD 0 default)).decls == ["string select_string(bool c, string a, string b) { return c ? a : b; }"]
#guard (selectObj (objs.getD 0 default)).expect.map (·.text) == ["[left]", "[right side]"]
#guard (nestObj (objs.getD 1 default)).expect.map (·.text) == ["1 2", "1 2", "-3 4", "2147483647 -2147483647"]
#guard (branchObj (objs.getD 9 default)).body == [
  "bool[2] cs = [true, false];", "int t0 = 11;", "int t1 = 22;", "int t2 = 33;",
  "for (int i = 0; i < 2; i++) {", "    int* r = cs[i] ? (&t0) : (&t1);", "    println(\"{*r}\");", "}" ]
#guard (globalObj (objs.getD 9 default)).decls == [
  "const bool K_T = true;", "const bool K_F = false;",
  "int g_ptr_t0 = 11;", "int g_ptr_t1 = 22;", "int g_ptr_t2 = 33;",
  "int* g_ptr_0 = true ? (&g_ptr_t0) : (&g_ptr_t1);", "int* g_ptr_1 = false ? (&g_ptr_t0) : (&g_ptr_t1);",
  "int* g_ptr_2 = K_T ? (&g_ptr_t0) : (&g_ptr_t1);", "int* g_ptr_3 = K_F ? (&g_ptr_t0) : (&g_ptr_t1);" ]
#guard (globalObj (objs.getD 9 default)).expect.map (·.text) == ["11", "22", "11", "22"]
#guard (localObj (objs.getD 7 default)).body.drop 1 == [
  "int[3] k0 = [1, 2, 3];", "int[3] k1 = [4, 5, 6];", "int[3] k2 = [-7, 8, -9];",
  "for (int i = 0; i < 2; i++) {", "    int[3] r = cs[i] ? k0 : k1;", "    println(\"{r[0]} {r[1]} {r[2]}\");",
  "    for (int j = 0; j < 2; j++) {", "        int[3] n = cs[i] ? k2 : cs[j] ? k0 : k1;", "        println(\"{n[0]} {n[1]} {n[2]}\");",
  "    }", "}" ]
#guard anonCase.expect.map (·.text) == ["1 2", "5 6", "910", "3 4", "7 8", "1112"]
#guard tempCases.map (fun c => c.expect.map (·.text)) ==
  [["[x-big]", "[y-small]"], ["[hi ann]", "[hi bob]"], ["[k1]", "[k1]", "[k2]", "[k3]"], ["[b-big]", "[b-small]"]]
#guard (tempCases.getD 0 default).body == [
  "bool[2] cs = [true, false];", "for (int i = 0; i < 2; i++) {", "    string r = concat_string(cs[i], \"x\", \"y\");",
  "    println(\"[{r}]\");", "}" ]
#guard snapshotCase.expect.map (·.text) == ["true true 7", "false false 80"]

end CmVerify.Items.Cm.Op11
