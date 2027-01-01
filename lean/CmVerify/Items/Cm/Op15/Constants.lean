import CmVerify.Items.Cm.Op15.Kinds

/-!
# CM-OP-15 の、定数の経路の検査

リテラルから作ったユニオンの値を、次の経路で比べる（実行時に値を作る他の検査と違い、コンパイル時に値が分かる）。

- `as` で変換したリテラルで初期化したローカル変数（`IS a = 1 as IS;`）
- `as` を書かずに、リテラルで初期化したローカル変数（`IS a = 1;`）
- ローカルの `const`
- グローバル変数
- グローバルの `const`
- ユニオンの仮引数へ、リテラルを直接渡す（`eq_IS(1, 2)`）
- `==` と `!=` の両側に、変換したリテラルを直接書く（`(1 as IS) == (2 as IS)`）

どの経路でも、先頭の値を、残りの値のそれぞれと、`==` と `!=` で比べる。

ビットの並びが同じで、変種の違う2つの定数（`'a'` と `97`、`true` と `1`、`null` と `0`、`int` の `5` と `long` の `5`）の比較も、ここで確かめる。

- 2つの値を続けて作る形（`adjacent`）と、間に出力を挟んで作る形（`apart`）の両方を確かめる
- グローバル変数に置く形と、別のユニオンの型へ同じ値の定数を変換した直後に作る形も確かめる

上の経路の検査では、1つの関数の中と、グローバルの初期化子の全体で、値の同じ定数を、違う変種や違うユニオンの型へ変換しないようにしている（理由は `Kinds.lean` の見出しの注釈に書いた）。
グローバルの初期化子は、項目の全体で、定数の値ごとに、変換先のユニオンの型と変種が1通りになるようにする（`'a'` と `97` をグローバルに置く検査だけが、わざと同じ値にしている）。
-/

namespace CmVerify.Items.Cm.Op15

open CmVerify.Gen
open CmVerify.Spec

/-- 定数の経路で比べる対象 -/
structure ConstSubject where
  /-- 名前（検査の名前と、グローバルの名前に使う） -/
  name : String
  /-- ユニオンの型 -/
  subject : Subject
  /-- 比べる値（Cmのリテラルと意味論の値の組で、先頭の値を、残りの値のそれぞれと比べる） -/
  values : List (String × Variant.Value)
  deriving Inhabited

/-- `int | string` の、`int` の値を先頭にした並び（チュートリアルの「ユニオンの等値比較」の例と同じ値） -/
def constIsInt : ConstSubject :=
  { name := "IS_int"
    subject := isSubject
    values := [
      ("1", { tag := 0, payload := .int 32 1 }), ("1", { tag := 0, payload := .int 32 1 }),
      ("2", { tag := 0, payload := .int 32 2 }), (textLit "hello", { tag := 1, payload := .text "hello" }) ] }

/-- `int | string` の、`string` の値を先頭にした並び -/
def constIsText : ConstSubject :=
  { name := "IS_text"
    subject := isSubject
    values := [
      (textLit "hello", { tag := 1, payload := .text "hello" }), (textLit "hello", { tag := 1, payload := .text "hello" }),
      (textLit "hellp", { tag := 1, payload := .text "hellp" }), ("1", { tag := 0, payload := .int 32 1 }) ] }

/-- `int | null` の、`null` を先頭にした並び -/
def constNu : ConstSubject :=
  { name := "NU"
    subject := nuSubject
    values := [
      ("null", { tag := 1, payload := .none }), ("null", { tag := 1, payload := .none }),
      ("3", { tag := 0, payload := .int 32 3 }) ] }

/-- 定数の経路で比べる対象 -/
def constSubjects : List ConstSubject := [constIsInt, constIsText, constNu]

/-- 定数の経路 -/
inductive ConstRoute where
  /-- `as` で変換したリテラルで初期化したローカル変数 -/
  | literal
  /-- `as` を書かずに、リテラルで初期化したローカル変数 -/
  | implicit
  /-- ローカルの `const` -/
  | localConst
  /-- グローバル変数 -/
  | globalVar
  /-- グローバルの `const` -/
  | globalConst
  /-- ユニオンの仮引数へ、リテラルを直接渡す -/
  | args
  /-- `==` と `!=` の両側に、変換したリテラルを直接書く -/
  | direct
  deriving Repr, BEq, DecidableEq, Inhabited

namespace ConstRoute

/-- 名前（検査の名前に使う） -/
def name : ConstRoute → String
  | .literal => "literal"
  | .implicit => "implicit"
  | .localConst => "local_const"
  | .globalVar => "global_var"
  | .globalConst => "global_const"
  | .args => "args"
  | .direct => "direct"

/-- 全ての経路 -/
def all : List ConstRoute := [.literal, .implicit, .localConst, .globalVar, .globalConst, .args, .direct]

/-- グローバルの宣言を使う経路かどうか -/
def isGlobal : ConstRoute → Bool
  | .globalVar | .globalConst => true
  | _ => false

end ConstRoute

/-- 番号 `i` の値を入れる変数の名前（グローバルの名前は、対象ごとに変える） -/
def constName (r : ConstRoute) (s : ConstSubject) (i : Nat) : String :=
  match r with
  | .globalConst => s!"KC{i}_{s.name}"
  | .globalVar => s!"gv{i}_{s.name}"
  | _ => s!"a{i}"

/-- 番号 `i` の値を、変数に入れる文 -/
def constBind (r : ConstRoute) (s : ConstSubject) (i : Nat) : String :=
  let ty := s.subject.name
  let lit := (s.values.getD i default).1
  match r with
  | .implicit => s!"{ty} {constName r s i} = {lit};"
  | .localConst | .globalConst => s!"const {ty} {constName r s i} = {lit} as {ty};"
  | _ => s!"{ty} {constName r s i} = {lit} as {ty};"

/-- 経路 `r` で、対象 `s` の先頭の値を、残りの値のそれぞれと比べる検査 -/
def constCase (s : ConstSubject) (r : ConstRoute) : ExecCase :=
  let u := s.subject
  let ty := u.name
  let n := s.values.length
  let rest := (List.range n).drop 1
  let lit := fun (i : Nat) => (s.values.getD i default).1
  let val := fun (i : Nat) => (s.values.getD i default).2
  let binds := (List.range n).map (constBind r s)
  let body : List String := match r with
    | .args =>
      rest.flatMap fun i => [
        s!"bool e{i} = {u.cmpName .eq}({lit 0}, {lit i});",
        s!"bool n{i} = {u.cmpName .ne}({lit 0}, {lit i});",
        printExprs [s!"e{i}", s!"n{i}"] ]
    | .direct =>
      rest.flatMap fun i => [
        s!"bool e{i} = ({lit 0} as {ty}) == ({lit i} as {ty});",
        s!"bool n{i} = ({lit 0} as {ty}) != ({lit i} as {ty});",
        printExprs [s!"e{i}", s!"n{i}"] ]
    | _ =>
      (if r.isGlobal then [] else binds) ++ rest.map fun i =>
        let a := constName r s 0
        let b := constName r s i
        printExprs [s!"{a} == {b}", s!"{a} != {b}", s!"{u.cmpName .eq}({a}, {b})", s!"{u.cmpName .ne}({a}, {b})"]
  let cells := fun (i : Nat) =>
    let pair := [Variant.eq (val 0) (val i), Variant.ne (val 0) (val i)]
    match r with
    | .args | .direct => pair
    | _ => pair ++ pair
  { name := s!"constant_{r.name}_{s.name}"
    decls := u.decls ++ (if r.isGlobal then binds else [])
    body
    expect := rest.map fun i =>
      lineOf (cells i) s!"{ty} の {lit 0} と {lit i} の == と !=（{r.name} の経路）" }

/-- 定数の経路の検査 -/
def constRouteCases : List ExecCase := constSubjects.flatMap fun s => ConstRoute.all.map (constCase s)

-- チュートリアルの例と同じ結果になる（`1` と `1` は等しく、`1` と `2`、`1` と `"hello"` は等しくない）
#guard ConstRoute.all.all fun r =>
  (constCase constIsInt r).expect.map (fun l => (l.text.splitOn " ").take 2) ==
    [["true", "false"], ["false", "true"], ["false", "true"]]
#guard (constCase constIsText .literal).expect.map (·.text) ==
  ["true false true false", "false true false true", "false true false true"]
#guard (constCase constNu .args).expect.map (·.text) == ["true false", "false true"]
#guard (constCase constIsInt .literal).body == [
  "IS a0 = 1 as IS;",
  "IS a1 = 1 as IS;",
  "IS a2 = 2 as IS;",
  "IS a3 = \"hello\" as IS;",
  "println(\"{a0 == a1} {a0 != a1} {eq_IS(a0, a1)} {ne_IS(a0, a1)}\");",
  "println(\"{a0 == a2} {a0 != a2} {eq_IS(a0, a2)} {ne_IS(a0, a2)}\");",
  "println(\"{a0 == a3} {a0 != a3} {eq_IS(a0, a3)} {ne_IS(a0, a3)}\");" ]
#guard (constCase constNu .implicit).body.take 3 == ["NU a0 = null;", "NU a1 = null;", "NU a2 = 3;"]
#guard (constCase constIsText .globalConst).decls.drop isSubject.decls.length == [
  "const IS KC0_IS_text = \"hello\" as IS;",
  "const IS KC1_IS_text = \"hello\" as IS;",
  "const IS KC2_IS_text = \"hellp\" as IS;",
  "const IS KC3_IS_text = 1 as IS;" ]
#guard (constCase constIsText .globalConst).body.take 1 ==
  ["println(\"{KC0_IS_text == KC1_IS_text} {KC0_IS_text != KC1_IS_text} {eq_IS(KC0_IS_text, KC1_IS_text)} {ne_IS(KC0_IS_text, KC1_IS_text)}\");"]
#guard (constCase constIsInt .args).body.drop 6 == [
  "bool e3 = eq_IS(1, \"hello\");",
  "bool n3 = ne_IS(1, \"hello\");",
  "println(\"{e3} {n3}\");" ]
#guard (constCase constNu .direct).body.take 2 ==
  ["bool e1 = (null as NU) == (null as NU);", "bool n1 = (null as NU) != (null as NU);"]

/-- `int | long`（`int` の `5` と `long` の `5` は、下位のビットの並びが同じになる） -/
def ilSubject : Subject :=
  { name := "IL"
    arms := [intArm "int" 32, intArm "long" 64]
    samples := [intSample 0 "int" 32 5, intSample 1 "long" 64 5] }

/-- ビットの並びが同じで、変種の違う2つの定数 -/
structure Twin where
  /-- 名前（検査の名前に使う） -/
  name : String
  subject : Subject
  /-- 1つ目の値を、変数 `x` に作る文 -/
  first : List String
  /-- 2つ目の値を、変数 `y` に作る文 -/
  second : List String
  x : Variant.Value
  y : Variant.Value
  /-- 説明 -/
  note : String
  deriving Inhabited

/-- `char` の `'a'` と、`int` の `97` -/
def twinCharInt : Twin :=
  { name := "Flag_char_int"
    subject := flagSubject
    first := ["Flag x = 'a' as Flag;"]
    second := ["Flag y = 97 as Flag;"]
    x := { tag := 1, payload := .int 8 97 }
    y := { tag := 2, payload := .int 32 97 }
    note := "char の 'a' と int の 97" }

/-- `bool` の `true` と、`int` の `1` -/
def twinBoolInt : Twin :=
  { name := "Flag_bool_int"
    subject := flagSubject
    first := ["Flag x = true as Flag;"]
    second := ["Flag y = 1 as Flag;"]
    x := { tag := 0, payload := .bool true }
    y := { tag := 2, payload := .int 32 1 }
    note := "bool の true と int の 1" }

/-- `null` と、`int` の `0` -/
def twinNullInt : Twin :=
  { name := "NU_null_int"
    subject := nuSubject
    first := ["NU x = null as NU;"]
    second := ["NU y = 0 as NU;"]
    x := { tag := 1, payload := .none }
    y := { tag := 0, payload := .int 32 0 }
    note := "null と int の 0" }

/-- `int` の `5` と、`long` の `5`（変種と同じ型の変数に入れてから、変換する） -/
def twinIntLong : Twin :=
  { name := "IL_int_long"
    subject := ilSubject
    first := ["int n = 5;", "IL x = n as IL;"]
    second := ["long w = 5;", "IL y = w as IL;"]
    x := { tag := 0, payload := .int 32 5 }
    y := { tag := 1, payload := .int 64 5 }
    note := "int の 5 と long の 5" }

/-- ビットの並びが同じで、変種の違う定数の組 -/
def twins : List Twin := [twinCharInt, twinBoolInt, twinNullInt, twinIntLong]

/-- 2つの値を作る間に挟む出力 -/
def betweenText : String := "made the first value"

/-- 2つの値を作る間に挟む文 -/
def betweenStmt : String := s!"println(\"{betweenText}\");"

/-- 作り方の名前（続けて作るか、間に出力を挟むか） -/
def nearName (adjacent : Bool) : String := if adjacent then "adjacent" else "apart"

/-- ビットの並びが同じで、変種の違う2つの定数を、ローカル変数に作って比べる検査 -/
def twinCase (t : Twin) (adjacent : Bool) : ExecCase :=
  let u := t.subject
  { name := s!"constant_{nearName adjacent}_{t.name}"
    decls := u.decls
    body := t.first ++ (if adjacent then [] else [betweenStmt]) ++ t.second ++
      [printExprs ["x == y", "x != y", s!"{u.cmpName .eq}(x, y)", s!"{u.cmpName .ne}(x, y)"]]
    expect := (if adjacent then [] else [Line.exact betweenText "2つの値を作る間の出力"]) ++ [
      lineOf [Variant.eq t.x t.y, Variant.ne t.x t.y, Variant.eq t.x t.y, Variant.ne t.x t.y]
        s!"{u.name} の {t.note} の == と !=（{if adjacent then "続けて作る" else "間に出力を挟んで作る"}）" ] }

/-- `char` の `'a'` と `int` の `97` を、グローバル変数に置いて比べる検査 -/
def twinGlobalCase : ExecCase :=
  let t := twinCharInt
  let u := t.subject
  { name := s!"constant_global_{t.name}"
    decls := u.decls ++ ["Flag gx_char = 'a' as Flag;", "Flag gx_int = 97 as Flag;"]
    body := [
      printExprs ["gx_char == gx_int", "gx_char != gx_int", s!"{u.cmpName .eq}(gx_char, gx_int)", s!"{u.cmpName .ne}(gx_char, gx_int)"] ]
    expect := [
      lineOf [Variant.eq t.x t.y, Variant.ne t.x t.y, Variant.eq t.x t.y, Variant.ne t.x t.y]
        s!"グローバル変数に置いた、{u.name} の {t.note} の == と !=" ] }

/--
別のユニオンの型（`IS`）へ `1` を変換した後に、`Flag` へ `1` を変換して作った値を、実行時に作った `Flag` の値と比べる検査。

`Flag` の値は `int` の `1` なので、`bool` の `true` と `char` の `'\x01'` とは等しくなく、`int` の `1` と等しい。
-/
def otherUnionCase (adjacent : Bool) : ExecCase :=
  let f : Variant.Value := { tag := 2, payload := .int 32 1 }
  let a : Variant.Value := { tag := 0, payload := .int 32 1 }
  let ks := [0, 1, 2]
  { name := s!"constant_{nearName adjacent}_other_union"
    decls := isSubject.decls ++ flagSubject.decls
    body := [intTable "ks" ks, "IS a = 1 as IS;"] ++ (if adjacent then [] else [betweenStmt]) ++ [
      "Flag f = 1 as Flag;",
      s!"for (int p = 0; p < {ks.length}; p++) \{",
      "    Flag g = mk_Flag(ks[p]);",
      "    " ++ printExprs ["f == g", "f != g", "eq_Flag(f, g)", "a == 1"],
      "}" ]
    expect := (if adjacent then [] else [Line.exact betweenText "2つの値を作る間の出力"]) ++ ks.map fun k =>
      let g := flagSubject.value k
      lineOf [Variant.eq f g, Variant.ne f g, Variant.eq f g, Variant.eqWith a 0 (.int 32 1)]
        s!"1 as Flag と、実行時に作った {(flagSubject.sample k).note} の == と !=、1 as IS と 1 の ==（{if adjacent then "続けて作る" else "間に出力を挟んで作る"}）" }

/-- ビットの並びが同じで、変種の違う定数の検査 -/
def twinCases : List ExecCase :=
  [true, false].flatMap (fun adjacent => twins.map (twinCase · adjacent) ++ [otherUnionCase adjacent]) ++ [twinGlobalCase]

/-- 定数の経路の検査の全て -/
def constCases : List ExecCase := constRouteCases ++ twinCases

-- ビットの並びが同じでも、変種の違う値は等しくない
#guard twins.all fun t => [true, false].all fun adjacent =>
  ((twinCase t adjacent).expect.map (·.text)).getLast? == some "false true false true"
#guard twinGlobalCase.expect.map (·.text) == ["false true false true"]
#guard (otherUnionCase true).expect.map (·.text) ==
  ["false true false true", "false true false true", "true false true true"]
#guard (twinCase twinIntLong false).body == [
  "int n = 5;",
  "IL x = n as IL;",
  "println(\"made the first value\");",
  "long w = 5;",
  "IL y = w as IL;",
  "println(\"{x == y} {x != y} {eq_IL(x, y)} {ne_IL(x, y)}\");" ]
#guard (otherUnionCase true).body == [
  "int[3] ks = [0, 1, 2];",
  "IS a = 1 as IS;",
  "Flag f = 1 as Flag;",
  "for (int p = 0; p < 3; p++) {",
  "    Flag g = mk_Flag(ks[p]);",
  "    println(\"{f == g} {f != g} {eq_Flag(f, g)} {a == 1}\");",
  "}" ]

/-- グローバルの初期化子（変数の名前を除いた、型と値の部分） -/
def globalInits : List (String × String) :=
  (constCases.flatMap (·.decls)).filterMap fun d =>
    match d.splitOn " = " with
    | [head, init] =>
      if hasPart d "(" || head.startsWith "typedef " then none
      else some (((head.splitOn " ").filter (· != "const")).headD "", (init.splitOn " as ").headD init)
    | _ => none

-- グローバルの初期化子は、わざと同じ値にした `'a'` と `97` のほかは、値ごとに、変換先のユニオンの型が1通りである
-- （`'a'` は `97`、`null` は `0` と同じ値の定数として扱われるので、それぞれ1つの値として数える）
#guard
  let key := fun (v : String) => if v == "'a'" then "97" else if v == "null" then "0" else v
  let inits := globalInits.filter fun (_, v) => key v != "97"
  !inits.isEmpty && inits.all fun (ty, v) => inits.all fun (ty', v') => key v != key v' || ty == ty'
-- 同じ型のグローバルの初期化子で、値の同じものは、変種も同じである（`IS` は `1`、`2`、文字列、`NU` は `null`、`3` だけ）
#guard (dedup globalInits) == [
  ("IS", "1"), ("IS", "2"), ("IS", "\"hello\""), ("IS", "\"hellp\""), ("NU", "null"), ("NU", "3"), ("Flag", "'a'"), ("Flag", "97") ]

end CmVerify.Items.Cm.Op15
