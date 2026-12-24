import CmVerify.Items.Cm.Op14.Kinds

/-!
# CM-OP-14 の、定数の経路の検査

リテラルで書いた構造体とenumの値を、次の経路で比べる（実行時の表から作る値を使う他の検査と違い、コンパイル時に値が分かる）。

- `==` と `!=` の両側に、リテラルを直接書く
- リテラルで初期化したローカル変数
- ローカルの `const`
- グローバルの `const`
- グローバル変数

対象は、`Eq` を導出した構造体、利用者が `operator ==` を書いた構造体、`Eq` を実装していない構造体をフィールドに持つ構造体、値だけのenum、ペイロード付きのenumである。
どの対象でも、先頭の値を、残りの値のそれぞれと、`==` と `!=` で比べる。

リテラルを、型の違うペイロードへ渡して作ったenumの値（`long` のペイロードと `tiny` のペイロードへ渡した `-1`）と、同じ値を変数から渡して作った値の比較も、ここで確かめる。
-/

namespace CmVerify.Items.Cm.Op14

open CmVerify.Gen
open CmVerify.Spec

/-- 定数の経路で比べる対象 -/
structure ConstSubject where
  /-- 名前（検査の名前と、グローバルの名前に使う） -/
  name : String
  /-- Cmのソースでの型 -/
  ty : String
  /-- 型の宣言 -/
  decls : List String
  /-- 比べる値（Cmのリテラルと、意味論の値）。先頭の値を、残りの値のそれぞれと比べる -/
  values : List (String × Equal.Value)
  deriving Inhabited

/-- `int`、`long`、`string` のフィールドを持つ値（`Eq` を導出した構造体） -/
def constRec (x y : Int) (s : String) : String × Equal.Value :=
  (s!"CRec\{x: {x}, y: {y}, s: {textLit s}}", .record .derived [.int 32 x, .int 64 y, .text s])

/-- `Eq` を導出した構造体 -/
def constRecSubject : ConstSubject :=
  { name := "CRec"
    ty := "CRec"
    decls := ["struct CRec with Eq { int x; long y; string s; }"]
    values := [constRec 1 5000000000 "ab", constRec 1 5000000000 "ab", constRec 1 5000000000 "ac", constRec 1 705032704 "ab", constRec 2 5000000000 "ab"] }

/-- 鍵だけを比べる構造体の値 -/
def constKeyed (key note : Int) : String × Equal.Value :=
  (s!"Keyed\{key: {key}, note: {note}}", .record (.custom [0]) [.int 32 key, .int 32 note])

/-- 利用者が `operator ==` を書いた構造体（鍵だけを比べる） -/
def constKeyedSubject : ConstSubject :=
  { name := "Keyed"
    ty := "Keyed"
    decls := [keyedDecl]
    values := [constKeyed 1 10, constKeyed 1 10, constKeyed 1 99, constKeyed 2 10] }

/-- `Eq` を実装していない構造体をフィールドに持つ値 -/
def constOuter (x y k : Int) : String × Equal.Value :=
  (s!"COuter\{p: Plain\{x: {x}, y: {y}}, k: {k}}", .record .derived [.record .plain [.int 32 x, .int 64 y], .int 32 k])

/-- `Eq` を実装していない構造体をフィールドに持つ、`Eq` を導出した構造体 -/
def constOuterSubject : ConstSubject :=
  { name := "COuter"
    ty := "COuter"
    decls := plainKind.decls ++ ["struct COuter with Eq { Plain p; int k; }"]
    values := [constOuter 1 2 3, constOuter 1 2 3, constOuter 1 9 3, constOuter 1 2 4] }

/-- 値だけのenum -/
def constToneSubject : ConstSubject :=
  { name := "Tone"
    ty := "Tone"
    decls := [toneDecl]
    values := [("Tone::Mid", .variant 1 none), ("Tone::Mid", .variant 1 none), ("Tone::High", .variant 2 none), ("Tone::Low", .variant 0 none)] }

/-- `int` のペイロードを持つenum（`enums.md` の「等値比較（==）」の例と同じ宣言） -/
def constOptSubject : ConstSubject :=
  { name := "Opt"
    ty := "Opt"
    decls := ["enum Opt { None, Some(int) }"]
    values := [
      ("Opt::Some(5)", .variant 1 (some (.int 32 5))), ("Opt::Some(5)", .variant 1 (some (.int 32 5))),
      ("Opt::Some(6)", .variant 1 (some (.int 32 6))), ("Opt::None", .variant 0 none) ] }

/-- `string` のペイロードを持つenum（`enums.md` の「等値比較（==）」の例と同じ宣言） -/
def constMsgSubject : ConstSubject :=
  { name := "Msg"
    ty := "Msg"
    decls := ["enum Msg { Quit, Text(string) }"]
    values := [
      ("Msg::Text(\"abc\")", .variant 1 (some (.text "abc"))), ("Msg::Text(\"abc\")", .variant 1 (some (.text "abc"))),
      ("Msg::Text(\"abd\")", .variant 1 (some (.text "abd"))), ("Msg::Quit", .variant 0 none) ] }

/-- 定数の経路 -/
inductive ConstRoute where
  /-- `==` と `!=` の両側に、リテラルを直接書く -/
  | literal
  /-- リテラルで初期化したローカル変数 -/
  | localVar
  /-- ローカルの `const` -/
  | localConst
  /-- グローバルの `const` -/
  | globalConst
  /-- グローバル変数 -/
  | globalVar
  deriving Repr, BEq, DecidableEq, Inhabited

namespace ConstRoute

/-- 名前（検査の名前に使う） -/
def name : ConstRoute → String
  | .literal => "literal"
  | .localVar => "local"
  | .localConst => "local_const"
  | .globalConst => "global_const"
  | .globalVar => "global_var"

/-- 関数の中だけで書ける経路 -/
def locals : List ConstRoute := [.literal, .localVar, .localConst]

/-- グローバルの宣言を使う経路 -/
def globals : List ConstRoute := [.globalConst, .globalVar]

end ConstRoute

/-- 番号 `i` の値を入れる変数の名前（グローバルの名前は、対象ごとに変える） -/
def constName (r : ConstRoute) (s : ConstSubject) (i : Nat) : String :=
  match r with
  | .globalConst => s!"KC{i}_{s.name}"
  | .globalVar => s!"gv{i}_{s.name}"
  | _ => s!"a{i}"

/-- 経路 `r` で、対象 `s` の値を比べる検査 -/
def constCase (s : ConstSubject) (r : ConstRoute) : ExecCase :=
  let lits := s.values.map (·.1)
  let n := lits.length
  let rest := (List.range n).drop 1
  let binds := lits.zipIdx.map fun (lit, i) =>
    match r with
    | .globalConst | .localConst => s!"const {s.ty} {constName r s i} = {lit};"
    | _ => s!"{s.ty} {constName r s i} = {lit};"
  let first := s.values.headD ("", default)
  let cells := rest.flatMap fun i =>
    [s!"{constName r s 0} == {constName r s i}", s!"{constName r s 0} != {constName r s i}"]
  let body : List String := match r with
    | .literal =>
      rest.flatMap (fun i => [
        s!"bool e{i} = {first.1} == {lits.getD i ""};",
        s!"bool n{i} = {first.1} != {lits.getD i ""};" ]) ++
      ["println(\"" ++ " ".intercalate (rest.flatMap fun i => ["{" ++ s!"e{i}" ++ "}", "{" ++ s!"n{i}" ++ "}"]) ++ "\");"]
    | .localVar | .localConst => binds ++ ["println(\"" ++ " ".intercalate (cells.map fun c => "{" ++ c ++ "}") ++ "\");"]
    | .globalConst | .globalVar => ["println(\"" ++ " ".intercalate (cells.map fun c => "{" ++ c ++ "}") ++ "\");"]
  { name := s!"constant_{r.name}_{s.name}"
    decls := s.decls ++ (if ConstRoute.globals.contains r then binds else [])
    body
    expect := [
      lineOf (rest.flatMap fun i =>
        let v := (s.values.getD i ("", default)).2
        [Equal.eq first.2 v, Equal.ne first.2 v])
        s!"{s.name} の {first.1} と、残りの値のそれぞれとの == と !=（{r.name} の経路）" ] }

/-- 関数の中だけで書ける経路を通す対象 -/
def constSubjects : List ConstSubject :=
  [constRecSubject, constKeyedSubject, constOuterSubject, constToneSubject, constOptSubject, constMsgSubject]

/-- グローバルの宣言を使う経路を通す対象（構造体と、値だけのenum） -/
def globalSubjects : List ConstSubject := [constRecSubject, constKeyedSubject, constOuterSubject, constToneSubject]

/-- リテラル、ローカル変数、ローカルの `const` の検査と、構造体と値だけのenumのグローバルの検査 -/
def constCases : List ExecCase :=
  constSubjects.flatMap (fun s => ConstRoute.locals.map (constCase s)) ++
  globalSubjects.flatMap (fun s => ConstRoute.globals.map (constCase s))

/-- ペイロード付きのenumの、グローバルの `const` とグローバル変数どうしの比較の検査 -/
def globalEnumCases : List ExecCase := ConstRoute.globals.map (constCase constOptSubject)

/-- 大きさの違うペイロードを持つenumの宣言（`Padding.lean` のものと同じ） -/
def literalMixDecl : String := "enum Mix { Small(tiny), Big(long), Unit }"

/--
リテラルを `long` のペイロードへ渡して作った値と、同じ値を `long` の変数から渡して作った値の `==`。

`-1` は `int` のリテラルなので、`long` のペイロードへ渡すときに、暗黙の変換が要る。
-/
def literalPayloadCase : ExecCase :=
  let v : Equal.Value := .variant 1 (some (.int 64 (-1)))
  { name := "literal_payload_eq_Mix"
    decls := [literalMixDecl]
    body := [
      "long held = -1;",
      "Mix a = Mix::Big(-1);",
      "Mix b = Mix::Big(held);",
      "println(\"{a == b}\");" ]
    expect := [resultLine (Equal.eq v v) 1 "Mix::Big(-1) と、long の変数の -1 を渡した Mix::Big の =="] }

/--
リテラルを `tiny` のペイロードへ渡して作った値と、同じ値を `tiny` の変数から渡して作った値の `==`。

`-1` は `int` のリテラルなので、`tiny` のペイロードへ渡すときにも、ペイロードの型への変換が要る。
-/
def literalSmallPayloadCase : ExecCase :=
  let v : Equal.Value := .variant 0 (some (.int 8 (-1)))
  { name := "literal_small_payload_eq_Mix"
    decls := [literalMixDecl]
    body := [
      "tiny held = -1;",
      "Mix a = Mix::Small(-1);",
      "Mix b = Mix::Small(held);",
      "println(\"{a == b}\");" ]
    expect := [resultLine (Equal.eq v v) 1 "Mix::Small(-1) と、tiny の変数の -1 を渡した Mix::Small の =="] }

/-- リテラルを、型の違うペイロードへ渡して作った値の検査 -/
def literalPayloadCases : List ExecCase := [literalPayloadCase, literalSmallPayloadCase]

-- 生成するプログラムの形
#guard (constCase constOptSubject .literal).body == [
  "bool e1 = Opt::Some(5) == Opt::Some(5);",
  "bool n1 = Opt::Some(5) != Opt::Some(5);",
  "bool e2 = Opt::Some(5) == Opt::Some(6);",
  "bool n2 = Opt::Some(5) != Opt::Some(6);",
  "bool e3 = Opt::Some(5) == Opt::None;",
  "bool n3 = Opt::Some(5) != Opt::None;",
  "println(\"{e1} {n1} {e2} {n2} {e3} {n3}\");" ]
#guard (constCase constKeyedSubject .localConst).body == [
  "const Keyed a0 = Keyed{key: 1, note: 10};",
  "const Keyed a1 = Keyed{key: 1, note: 10};",
  "const Keyed a2 = Keyed{key: 1, note: 99};",
  "const Keyed a3 = Keyed{key: 2, note: 10};",
  "println(\"{a0 == a1} {a0 != a1} {a0 == a2} {a0 != a2} {a0 == a3} {a0 != a3}\");" ]
#guard (constCase constToneSubject .globalConst).decls == [
  "enum Tone { Low = 1, Mid = 2, High = 4, Top = 8, Deep = 16, Far = 32 }",
  "const Tone KC0_Tone = Tone::Mid;", "const Tone KC1_Tone = Tone::Mid;", "const Tone KC2_Tone = Tone::High;", "const Tone KC3_Tone = Tone::Low;" ]
#guard (constCase constToneSubject .globalConst).body ==
  ["println(\"{KC0_Tone == KC1_Tone} {KC0_Tone != KC1_Tone} {KC0_Tone == KC2_Tone} {KC0_Tone != KC2_Tone} {KC0_Tone == KC3_Tone} {KC0_Tone != KC3_Tone}\");"]
#guard (constCase constOptSubject .globalVar).decls ==
  ["enum Opt { None, Some(int) }", "Opt gv0_Opt = Opt::Some(5);", "Opt gv1_Opt = Opt::Some(5);", "Opt gv2_Opt = Opt::Some(6);", "Opt gv3_Opt = Opt::None;"]
-- 期待する行
#guard ((constCase constOptSubject .literal).expect.map (·.text)) == ["true false false true false true"]
#guard ((constCase constMsgSubject .localVar).expect.map (·.text)) == ["true false false true false true"]
#guard ((constCase constKeyedSubject .globalConst).expect.map (·.text)) == ["true false true false false true"]
#guard ((constCase constRecSubject .literal).expect.map (·.text)) == ["true false false true false true false true"]
#guard ((constCase constOuterSubject .globalVar).expect.map (·.text)) == ["true false false true false true"]
#guard literalPayloadCases.all fun c => (c.expect.map (·.text)) == ["true"]
-- `CRec` の4つ目の値は、`y` の下位32ビットだけが先頭の値と同じである
#guard (5000000000 : Int) % 4294967296 == 705032704
-- どの対象でも、全ての比較の結果が決まり、等しい組と等しくない組の両方がある
#guard constSubjects.all fun s =>
  let first := (s.values.headD ("", default)).2
  let rs := (s.values.drop 1).map fun v => Equal.eq first v.2
  rs.all (!·.unspec) && rs.any (·.val) && rs.any (!·.val)
-- 検査の数
#guard constCases.length == 6 * 3 + 4 * 2 && globalEnumCases.length == 2 && literalPayloadCases.length == 2

end CmVerify.Items.Cm.Op14
