import CmVerify.Items.Cm.Op15.Kinds

/-!
# CM-OP-15 の、ユニオンの値と変種の値の `==` と `!=` の検査

ユニオンの値と、ユニオンでない値（変種の値）を比べる。

- 値の型が、変種の型と完全に同じ場合（`value_…`）
  - 変種の型ごとに、その型の値のそれぞれを、ユニオンの全ての値と比べる
  - 変種の値は、別の作り方で作って、関数の戻り値として受け取る
  - 仮引数で受け取って比べた結果、ユニオンを左に書いた結果、ユニオンを右に書いた結果を、1行に並べて出力する
  - リテラルと比べる形（`x == 1`、`1 == x`、`x == "hello"`）も確かめる
- 値の型が、どの変種の型とも完全には同じでなく、拡大の変換でただ1つの変種の型に届く場合（`widen_…`）
  - `long | string` の値と、`int` と `uint` の値、整数のリテラル
  - `int | string` の値と、`short` の値
  - 期待値は、値を変種の型へ変換してから比べた結果である（`CmVerify/Spec/Variant.lean` の「仕様に明記が無く、次のように決めた」）
  - 変換した値が等しくなる組（`same`）と、等しくならない組（`differ`）を、別々の検査にする
- `null` を変種に持つユニオンの値と、`null` のリテラル（`null_…`）
  - `typedef` で名前を付けたユニオン、インラインのユニオン（関数の戻り値）、構造体のフィールド
  - `null` を持つ値（`none`）と、他の変種を持つ値（`value`）を、別々の検査にする
-/

namespace CmVerify.Items.Cm.Op15

open CmVerify.Gen
open CmVerify.Spec

/-- 番号 `t` の変種の型の値を作って返す関数の名前 -/
def Subject.rawName (s : Subject) (t : Nat) : String := s!"raw_{s.name}_{(s.arm t).label}"

/-- 番号 `t` の変種の型の値を、別の作り方で作って返す関数（その変種を持つ値と同じ内容の値を、順に返す） -/
def Subject.rawDecl (s : Subject) (t : Nat) : String :=
  let idx := s.ofArm t
  fnDecl s!"{(s.arm t).ty} {s.rawName t}(int k)" (idx.zipIdx.map fun (i, j) =>
    let stmts := " ".intercalate ((s.sample i).alt s!"v{j}" ++ [s!"return v{j};"])
    if j + 1 < idx.length then s!"if (k == {j}) \{ {stmts} }" else stmts)

/-- ユニオンの値と、番号 `t` の変種の型の値を、仮引数で受け取って比べる関数の名前 -/
def Subject.withName (s : Subject) (t : Nat) (rel : Rel) : String := s!"{rel.name}_{s.name}_{(s.arm t).label}"

/-- ユニオンの値と、番号 `t` の変種の型の値を、仮引数で受け取って比べる関数 -/
def Subject.withDecl (s : Subject) (t : Nat) (rel : Rel) : String :=
  s!"bool {s.withName t rel}({s.name} x, {(s.arm t).ty} v) \{ return x {rel.symbol} v; }"

#guard isSubject.rawDecl 1 ==
  "string raw_IS_string(int k) {\n    if (k == 0) { string v0 = join(\"hel\", \"lo\"); return v0; }\n    if (k == 1) { string v1 = join(\"\", \"\"); return v1; }\n    if (k == 2) { string v2 = join(\"hel\", \"lp\"); return v2; }\n    if (k == 3) { string v3 = join(\"\", \"1\"); return v3; }\n    string v4 = join(\"こん\", \"にちは\"); return v4;\n}"
#guard figSubject.withDecl 2 .ne == "bool ne_Fig_slice(Fig x, int[] v) { return x != v; }"
#guard figSubject.rawName 0 == "raw_Fig_Pt"

/-- ユニオン `s` の全ての値を、番号 `t` の変種の型の値のそれぞれと比べる検査 -/
def valueCase (s : Subject) (t : Nat) (rel : Rel) : ExecCase :=
  let idx := s.ofArm t
  { name := s!"value_{rel.name}_{s.name}_{(s.arm t).label}"
    decls := s.decls ++ [s.rawDecl t, s.withDecl t rel]
    body := [
      s!"for (int j = 0; j < {idx.length}; j++) \{",
      s!"    {(s.arm t).ty} v = {s.rawName t}(j);",
      s!"    for (int k = 0; k < {s.size}; k++) \{",
      s!"        {s.name} x = {s.makeName false}(k);",
      "        " ++ printExprs [s!"{s.withName t rel}(x, v)", s!"x {rel.symbol} v", s!"v {rel.symbol} x"],
      "    }",
      "}" ]
    expect := idx.flatMap fun i => (List.range s.size).map fun k =>
      resultLine (rel.evalWith (s.value k) t (s.sample i).payload) 3
        s!"{s.name} の {(s.sample k).note} と、{(s.arm t).ty} の値 {(s.sample i).note} の {rel.symbol}" }

/-- ユニオン `s` の、`null` でない全ての変種についての検査 -/
def valueCasesOf (s : Subject) : List ExecCase :=
  Rel.all.flatMap fun rel => (List.range s.arms.length).filterMap fun t =>
    if s.arm t == nullArm then none else some (valueCase s t rel)

/-- リテラルと、それが表す変種の値 -/
structure Lit where
  /-- Cmのソースでの表記 -/
  src : String
  /-- リテラルの型と同じ型の変種の番号 -/
  tag : Nat
  payload : Variant.Payload
  deriving Inhabited

/--
ユニオン `s` の全ての値を、リテラルのそれぞれと比べる検査。

比較の結果は、`bool` の変数に入れてから出力する（出力の文字列の波括弧の中には、文字列リテラルを書けない）。
-/
def literalCase (s : Subject) (lits : List Lit) (rel : Rel) : ExecCase :=
  let cells := lits.zipIdx.flatMap fun (l, i) =>
    [(s!"a{i}", s!"x {rel.symbol} {l.src}"), (s!"b{i}", s!"{l.src} {rel.symbol} x")]
  { name := s!"value_literal_{rel.name}_{s.name}"
    decls := s.decls
    body := [
      s!"for (int k = 0; k < {s.size}; k++) \{",
      s!"    {s.name} x = {s.makeName false}(k);" ] ++
      cells.map (fun (n, e) => s!"    bool {n} = {e};") ++
      ["    " ++ printExprs (cells.map (·.1)), "}"]
    expect := (List.range s.size).map fun k =>
      lineOf (lits.flatMap fun l => List.replicate 2 (rel.evalWith (s.value k) l.tag l.payload))
        s!"{s.name} の {(s.sample k).note} と、リテラル {", ".intercalate (lits.map (·.src))} の {rel.symbol}（ユニオンを左に書いた結果と、右に書いた結果）" }

/-- `int | string` の値と比べるリテラル -/
def isLits : List Lit := [
  { src := "1", tag := 0, payload := .int 32 1 },
  { src := "-1", tag := 0, payload := .int 32 (-1) },
  { src := textLit "hello", tag := 1, payload := .text "hello" },
  { src := textLit "", tag := 1, payload := .text "" } ]

/-- `bool | char | int` の値と比べるリテラル -/
def flagLits : List Lit := [
  { src := "true", tag := 0, payload := .bool true },
  { src := "false", tag := 0, payload := .bool false },
  { src := "'a'", tag := 1, payload := .int 8 97 },
  { src := "'\\x01'", tag := 1, payload := .int 8 1 },
  { src := "97", tag := 2, payload := .int 32 97 },
  { src := "1", tag := 2, payload := .int 32 1 },
  { src := "0", tag := 2, payload := .int 32 0 } ]

/-- リテラルと比べる検査 -/
def literalCases : List ExecCase :=
  Rel.all.flatMap fun rel => [literalCase isSubject isLits rel, literalCase flagSubject flagLits rel]

#guard (literalCase isSubject isLits .eq).body == [
  "for (int k = 0; k < 8; k++) {",
  "    IS x = mk_IS(k);",
  "    bool a0 = x == 1;",
  "    bool b0 = 1 == x;",
  "    bool a1 = x == -1;",
  "    bool b1 = -1 == x;",
  "    bool a2 = x == \"hello\";",
  "    bool b2 = \"hello\" == x;",
  "    bool a3 = x == \"\";",
  "    bool b3 = \"\" == x;",
  "    println(\"{a0} {b0} {a1} {b1} {a2} {b2} {a3} {b3}\");",
  "}" ]
-- チュートリアルの `a == 1`（`a` は `1`）は真で、`2` を持つ値と `1` の `==` は偽である
#guard ((literalCase isSubject isLits .eq).expect.map (·.text)).take 2 ==
  ["true true false false false false false false", "false false false false false false false false"]
-- `"hello"` を持つ値は、`"hello"` とだけ等しい
#guard (((literalCase isSubject isLits .eq).expect.map (·.text)).getD 3 "") == "false false false false true true false false"
-- `'a'` を持つ値は `'a'` とだけ等しく、`97` を持つ値は `97` とだけ等しい
#guard (((literalCase flagSubject flagLits .eq).expect.map (·.text)).drop 6) == [
  "false false false false true true false false false false false false false false",
  "false false false false false false false false true true false false false false" ]

/-- 拡大の変換で、ただ1つの変種の型に届く値との比較 -/
structure Widen where
  subject : Subject
  /-- 比べる値の型 -/
  src : String
  /-- 届く先の変種の番号 -/
  tag : Nat
  /-- 届く先の変種の型の幅 -/
  width : Nat
  /-- 比べる値 -/
  vals : List Int
  deriving Inhabited

namespace Widen

/-- 値 `v` を、届く先の変種の型へ変換した中身（拡大の変換は、値を変えない） -/
def payload (w : Widen) (v : Int) : Variant.Payload := .int w.width v

/-- 番号 `j` の値 -/
def val (w : Widen) (j : Nat) : Int := w.vals.getD j 0

/-- ユニオンの値の番号と、比べる値の番号の組（`same` が真なら、変換した値が等しくなる組） -/
def pairs (w : Widen) (same : Bool) : List (Nat × Nat) :=
  ((List.range w.subject.size).flatMap fun k => (List.range w.vals.length).map fun j => (k, j)).filter fun (k, j) =>
    (Variant.eqWith (w.subject.value k) w.tag (w.payload (w.val j))).val == same

/-- 仮引数で受け取って比べる関数の名前 -/
def fnName (w : Widen) (rel : Rel) : String := s!"{rel.name}_{w.subject.name}_{w.src}"

/-- 仮引数で受け取って比べる関数 -/
def cmpDecl (w : Widen) (rel : Rel) : String :=
  s!"bool {w.fnName rel}({w.subject.name} x, {w.src} v) \{ return x {rel.symbol} v; }"

end Widen

/-- 分け方の名前 -/
def sameName (same : Bool) : String := if same then "same" else "differ"

/-- 拡大の変換で届く値と比べる検査 -/
def widenCase (w : Widen) (rel : Rel) (same : Bool) : ExecCase :=
  let s := w.subject
  let ps := w.pairs same
  { name := s!"widen_{rel.name}_{s.name}_{w.src}_{sameName same}"
    decls := s.decls ++ [w.cmpDecl rel]
    body := [
      intTable "ks" (ps.map (·.1)),
      intTable "js" (ps.map (·.2)),
      table w.src "vals" (w.vals.map toString),
      s!"for (int p = 0; p < {ps.length}; p++) \{",
      s!"    {s.name} x = {s.makeName false}(ks[p]);",
      s!"    {w.src} v = vals[js[p]];",
      "    " ++ printExprs [s!"{w.fnName rel}(x, v)", s!"x {rel.symbol} v", s!"v {rel.symbol} x"],
      "}" ]
    expect := ps.map fun (k, j) =>
      resultLine (rel.evalWith (s.value k) w.tag (w.payload (w.val j))) 3
        s!"{s.name} の {(s.sample k).note} と、{w.src} の {w.val j} の {rel.symbol}（{(s.arm w.tag).ty} へ変換してから比べる）" }

/-- `long | string` の値と、`int` の値（`int→long` は、10.3節の拡大の変換） -/
def widenLsInt : Widen := { subject := lsSubject, src := "int", tag := 0, width := 64, vals := [5, -1, 6] }

/-- `long | string` の値と、`uint` の値（`uint→long` は、10.3節の拡大の変換。`uint` の `4294967295` は、`long` の `4294967295` になる） -/
def widenLsUint : Widen := { subject := lsSubject, src := "uint", tag := 0, width := 64, vals := [5, 4294967295] }

/-- `int | string` の値と、`short` の値（`short→int` は、10.3節の拡大の変換） -/
def widenIsShort : Widen := { subject := isSubject, src := "short", tag := 0, width := 32, vals := [1, -1, 3] }

/-- 拡大の変換で届く値との比較 -/
def widens : List Widen := [widenLsInt, widenLsUint, widenIsShort]

/-- `long | string` の値と、整数のリテラル `5` を比べる関数 -/
def widenLitDecl (rel : Rel) : String := s!"bool lit_{rel.name}_LS(LS x) \{ return x {rel.symbol} 5; }"

/-- `long | string` の値と、整数のリテラル `5` を比べる検査（`5` は `int` のリテラルで、`long` へ変換してから比べる） -/
def widenLiteralCase (rel : Rel) (same : Bool) : ExecCase :=
  let s := lsSubject
  let ks := (List.range s.size).filter fun k => (Variant.eqWith (s.value k) 0 (.int 64 5)).val == same
  { name := s!"widen_literal_{rel.name}_LS_{sameName same}"
    decls := s.decls ++ [widenLitDecl rel]
    body := [
      intTable "ks" ks,
      s!"for (int p = 0; p < {ks.length}; p++) \{",
      s!"    LS x = {s.makeName false}(ks[p]);",
      "    " ++ printExprs [s!"lit_{rel.name}_LS(x)", s!"x {rel.symbol} 5", s!"5 {rel.symbol} x"],
      "}" ]
    expect := ks.map fun k =>
      resultLine (rel.evalWith (s.value k) 0 (.int 64 5)) 3
        s!"LS の {(s.sample k).note} と、整数のリテラル 5 の {rel.symbol}（long へ変換してから比べる）" }

/-- 拡大の変換で届く値との比較の検査 -/
def widenCases : List ExecCase :=
  Rel.all.flatMap fun rel => [true, false].flatMap fun same =>
    widens.map (widenCase · rel same) ++ [widenLiteralCase rel same]

-- どの検査にも、組が1つ以上ある
#guard widenCases.all (!·.expect.isEmpty)
-- 変換した値が等しくなる組は `==` が真で、ほかの組は偽である（`!=` は、その逆になる）
#guard widenCases.all fun c =>
  let eq := hasPart c.name "_eq_"
  let same := c.name.endsWith "_same"
  c.expect.all (·.text == (if eq == same then "true true true" else "false false false"))
-- `long` の `5` と `int` の `5`、`long` の `-1` と `int` の `-1` は等しく、`long` の `4294967295` と `int` の `-1`、`long` の `4294967301` と `int` の `5` は等しくない
#guard widenLsInt.pairs true == [(0, 0), (1, 1)] && (widenLsInt.pairs false).contains (2, 1) && (widenLsInt.pairs false).contains (3, 0)
-- `long` の `4294967295` と `uint` の `4294967295` は等しく、`long` の `-1` と `uint` の `4294967295` は等しくない
#guard widenLsUint.pairs true == [(0, 0), (2, 1)] && (widenLsUint.pairs false).contains (1, 1)
-- `int` の `1` と `short` の `1`、`int` の `-1` と `short` の `-1` は等しい
#guard widenIsShort.pairs true == [(0, 0), (2, 1)]
#guard (widenCase widenLsUint .ne true).body == [
  "int[2] ks = [0, 2];",
  "int[2] js = [0, 1];",
  "uint[2] vals = [5, 4294967295];",
  "for (int p = 0; p < 2; p++) {",
  "    LS x = mk_LS(ks[p]);",
  "    uint v = vals[js[p]];",
  "    println(\"{ne_LS_uint(x, v)} {x != v} {v != x}\");",
  "}" ]

/-- `null` を変種に持つ、名前を付けたユニオン -/
def nullSubjects : List Subject := [nuSubject, mtSubject, triSubject]

/-- ユニオンの値と `null` のリテラルを比べる関数 -/
def noneDecl (s : Subject) (rel : Rel) : String :=
  s!"bool none_{rel.name}_{s.name}({s.name} x) \{ return x {rel.symbol} null; }"

/-- 分け方の名前（`null` を持つ値か、他の変種を持つ値か） -/
def holdsName (holds : Bool) : String := if holds then "none" else "value"

/-- ユニオン `s` の値（`holds` が真なら `null` を持つ値、偽なら他の変種を持つ値）と、`null` のリテラルを比べる検査 -/
def noneCase (s : Subject) (rel : Rel) (holds : Bool) : ExecCase :=
  let ks := (List.range s.size).filter fun k => ((s.sample k).tag == s.nullTag) == holds
  { name := s!"null_{rel.name}_{s.name}_{holdsName holds}"
    decls := s.decls ++ [noneDecl s rel]
    body := [
      intTable "ks" ks,
      s!"for (int p = 0; p < {ks.length}; p++) \{",
      s!"    {s.name} x = {s.makeName false}(ks[p]);",
      "    " ++ printExprs [s!"none_{rel.name}_{s.name}(x)", s!"x {rel.symbol} null", s!"null {rel.symbol} x"],
      "}" ]
    expect := ks.map fun k =>
      resultLine (rel.evalWith (s.value k) s.nullTag .none) 3
        s!"{s.name} の {(s.sample k).note} と、null のリテラルの {rel.symbol}" }

/-- インラインのユニオン `int | null` を返す関数（見つからないことを `null` で返す、表引きの形） -/
def lookupDecl : String := fnDecl "int | null lookup(int key)" ["if (key == 1) { return 10; }", "return null;"]

/-- インラインのユニオンの値と `null` のリテラルを比べる関数 -/
def inlineNoneDecl (rel : Rel) : String := s!"bool inline_none_{rel.name}(int | null n) \{ return n {rel.symbol} null; }"

/-- `int | null` の値（`null` の変種の番号は `1`） -/
def inlineValue (holds : Bool) : Variant.Value :=
  if holds then { tag := 1, payload := .none } else { tag := 0, payload := .int 32 10 }

/-- 関数の戻り値として受け取った、インラインのユニオンの値と、`null` のリテラルを比べる検査 -/
def inlineNoneCase (rel : Rel) (holds : Bool) : ExecCase :=
  { name := s!"null_{rel.name}_inline_{holdsName holds}"
    decls := [lookupDecl, inlineNoneDecl rel]
    body := [
      intTable "keys" [if holds then 2 else 1],
      "for (int p = 0; p < 1; p++) {",
      "    int | null x = lookup(keys[p]);",
      "    " ++ printExprs [s!"inline_none_{rel.name}(x)", s!"x {rel.symbol} null", s!"null {rel.symbol} x"],
      "}" ]
    expect := [
      resultLine (rel.evalWith (inlineValue holds) 1 .none) 3
        s!"int | null の {if holds then "null" else "10"} と、null のリテラルの {rel.symbol}" ] }

/-- インラインのユニオンのフィールドを持つ構造体（チュートリアルの「インラインユニオン型」の注釈と同じ形） -/
def configDecl : String := "struct Config { int | null timeout; int id; }"

/-- 構造体のフィールドに置いた、インラインのユニオンの値と、`null` のリテラルを比べる検査 -/
def fieldNoneCase (rel : Rel) (holds : Bool) : ExecCase :=
  let v : Variant.Value := if holds then { tag := 1, payload := .none } else { tag := 0, payload := .int 32 30 }
  { name := s!"null_{rel.name}_field_{holdsName holds}"
    decls := [configDecl]
    body := [
      "Config cfg;",
      s!"cfg.timeout = {if holds then "null" else "30"};",
      "cfg.id = 1;",
      printExprs [s!"cfg.timeout {rel.symbol} null", s!"null {rel.symbol} cfg.timeout"] ]
    expect := [
      resultLine (rel.evalWith v 1 .none) 2
        s!"フィールドに置いた int | null の {if holds then "null" else "30"} と、null のリテラルの {rel.symbol}" ] }

/-- `null` のリテラルとの比較の検査 -/
def noneCases : List ExecCase :=
  Rel.all.flatMap fun rel => [true, false].flatMap fun holds =>
    nullSubjects.map (noneCase · rel holds) ++ [inlineNoneCase rel holds, fieldNoneCase rel holds]

-- どの検査にも、値が1つ以上ある
#guard noneCases.all (!·.expect.isEmpty)
-- `null` を持つ値と `null` の `==` は真で、他の変種を持つ値との `==` は偽である（`!=` は、その逆になる）
#guard noneCases.all fun c =>
  let eq := hasPart c.name "_eq_"
  let holds := c.name.endsWith "_none"
  c.expect.all fun l => (l.text.splitOn " ").all (· == boolText (eq == holds))
#guard (noneCase triSubject .eq false).body == [
  "int[4] ks = [1, 2, 3, 4];",
  "for (int p = 0; p < 4; p++) {",
  "    Tri x = mk_Tri(ks[p]);",
  "    println(\"{none_eq_Tri(x)} {x == null} {null == x}\");",
  "}" ]
#guard lookupDecl == "int | null lookup(int key) {\n    if (key == 1) { return 10; }\n    return null;\n}"

end CmVerify.Items.Cm.Op15
