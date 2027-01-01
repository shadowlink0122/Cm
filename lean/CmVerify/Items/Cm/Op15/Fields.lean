import CmVerify.Items.Cm.Op15.Unions

/-!
# CM-OP-15 の、構造体のフィールドに置いたユニオンと、ゼロ値のユニオンの検査

- `Eq` を導出した構造体のフィールドに置いたユニオンの値（`field_…`）
  - 普通の構造体（`Slot`）、ユニオンを型引数に渡したジェネリック構造体（`Box<IS>`）、インラインのユニオンのフィールドを持つ構造体（`Timed`）
  - フィールドどうしを比べた結果、構造体どうしを比べた結果、構造体を仮引数で受け取って比べた結果を、1行に並べて出力する
  - 構造体どうしの比較は、全てのフィールドが等しいときに等しい（`docs/tutorials/ja/advanced/with-keyword.md` の「フィールド型の対応範囲」は、ユニオン型のフィールドの `Eq` を「タグ+ペイロード比較」としている）
- 初期化子なしで宣言した、ゼロ値のユニオンどうし（`zero_…`）
  - どの変種がアクティブになるかは文書に無いが、2つのゼロ値は同じ値なので、どの変種がアクティブでも等しい
  - ゼロ値と、明示して作った値の比較は、扱わない
-/

namespace CmVerify.Items.Cm.Op15

open CmVerify.Gen
open CmVerify.Spec

/-- フィールドどうしを比べた結果から、構造体どうしの比較の結果を求める（全てのフィールドが等しいときに等しい） -/
def recordRes (rel : Rel) (fields : List (Res Bool)) : Res Bool :=
  let r := Variant.allEqual fields
  match rel with
  | .eq => r
  | .ne => { r with val := !r.val }

/-- ユニオンのフィールドを持ち、`Eq` を導出した構造体 -/
def slotDecl : String := "struct Slot with Eq { IS held; int id; }"

/-- ユニオンを型引数に渡すジェネリック構造体（`with-keyword.md` の「ユニオン・動的スライスの型引数」の例と同じ宣言） -/
def boxDecl : String := "#[derive(Eq)]\nstruct Box<T> { T v; }"

/-- 構造体どうしを、仮引数で受け取って比べる関数 -/
def recordCmpDecl (rel : Rel) (name ty : String) : String :=
  s!"bool {rel.name}_{name}({ty} x, {ty} y) \{ return x {rel.symbol} y; }"

/-- `int | string` のフィールドを持つ構造体どうしを比べる検査（`box` が真なら `Box<IS>`、偽なら `Slot`） -/
def holderCase (box : Bool) (rel : Rel) (c : PairClass) : ExecCase :=
  let s := isSubject
  let ps := s.pairs c
  let name := if box then "Box" else "Slot"
  let ty := if box then "Box<IS>" else "Slot"
  let field := if box then "v" else "held"
  let make := fun (v fn idx : String) =>
    if box then s!"    Box<IS> {v} = \{ v: {fn}({idx}) };" else s!"    Slot {v} = Slot\{held: {fn}({idx}), id: 7};"
  { name := s!"field_{rel.name}_{name}_{c.name}"
    decls := s.decls ++ [if box then boxDecl else slotDecl, recordCmpDecl rel name ty]
    body := [
      intTable "ls" (ps.map (·.1)),
      intTable "rs" (ps.map (·.2)),
      s!"for (int p = 0; p < {ps.length}; p++) \{",
      make "a" (s.makeName false) "ls[p]",
      make "b" (s.makeName true) "rs[p]",
      "    " ++ printExprs [s!"a.{field} {rel.symbol} b.{field}", s!"a {rel.symbol} b", s!"{rel.name}_{name}(a, b)"],
      "}" ]
    expect := ps.map fun (i, j) =>
      let held := Variant.eq (s.value i) (s.value j)
      let whole := recordRes rel (if box then [held] else [held, Sequence.intElem 32 7 7])
      lineOf [rel.eval (s.value i) (s.value j), whole, whole]
        s!"{ty} のフィールドに置いた {(s.sample i).note} と {(s.sample j).note} の {rel.symbol}（フィールドどうし、構造体どうし）" }

/-- インラインのユニオンのフィールドを持ち、`Eq` を導出した構造体 -/
def timedDecl : String := "struct Timed with Eq { int | null timeout; int id; }"

/-- 番号から、インラインのユニオン `int | null` の値を作る関数 -/
def timeoutDecl : String :=
  fnDecl "int | null timeout_of(int key)" ["if (key == 1) { return 10; }", "if (key == 2) { return 30; }", "return null;"]

/-- `timeout_of` が返す値（`null` の変種の番号は `1`） -/
def timeoutValue (key : Nat) : Variant.Value :=
  if key == 1 then { tag := 0, payload := .int 32 10 }
  else if key == 2 then { tag := 0, payload := .int 32 30 }
  else { tag := 1, payload := .none }

/-- インラインのユニオンのフィールドを持つ構造体どうしを、値の全ての組について比べる検査 -/
def timedCase (rel : Rel) : ExecCase :=
  let ps := allPairs 3
  { name := s!"field_{rel.name}_Timed"
    decls := [timedDecl, timeoutDecl, recordCmpDecl rel "Timed" "Timed"]
    body := [
      intTable "ls" (ps.map (·.1)),
      intTable "rs" (ps.map (·.2)),
      s!"for (int p = 0; p < {ps.length}; p++) \{",
      "    Timed a;",
      "    a.timeout = timeout_of(ls[p]);",
      "    a.id = 1;",
      "    Timed b;",
      "    b.timeout = timeout_of(rs[p]);",
      "    b.id = 1;",
      "    " ++ printExprs [s!"a.timeout {rel.symbol} b.timeout", s!"a {rel.symbol} b", s!"{rel.name}_Timed(a, b)"],
      "}" ]
    expect := ps.map fun (i, j) =>
      let held := Variant.eq (timeoutValue i) (timeoutValue j)
      let whole := recordRes rel [held, Sequence.intElem 32 1 1]
      lineOf [rel.eval (timeoutValue i) (timeoutValue j), whole, whole]
        s!"Timed のフィールド timeout に置いた、timeout_of({i}) と timeout_of({j}) の値の {rel.symbol}（フィールドどうし、構造体どうし）" }

/-- `int | string` のフィールドを持つ構造体の検査 -/
def holderCases : List ExecCase :=
  [false, true].flatMap fun box => Rel.all.flatMap fun rel => PairClass.all.map (holderCase box rel)

/-- インラインのユニオンのフィールドを持つ構造体の検査 -/
def timedCases : List ExecCase := Rel.all.map timedCase

-- 構造体どうしの比較は、フィールドのユニオンの値どうしの比較と同じ結果になる（ほかのフィールドは、どれも等しい）
#guard (holderCases ++ timedCases).all fun c => c.expect.all fun l =>
  l.text == "true true true" || l.text == "false false false"
#guard [false, true].all fun box => PairClass.all.all fun c =>
  (holderCase box .eq c).expect.all (·.text == (if c == .same then "true true true" else "false false false"))
-- `null` どうし、`10` どうし、`30` どうしだけが等しい
#guard (timedCase .eq).expect.map (·.text) == [
  "true true true", "false false false", "false false false",
  "false false false", "true true true", "false false false",
  "false false false", "false false false", "true true true" ]
#guard (holderCase true .eq .same).body.drop 2 == [
  "for (int p = 0; p < 8; p++) {",
  "    Box<IS> a = { v: mk_IS(ls[p]) };",
  "    Box<IS> b = { v: mk_IS_alt(rs[p]) };",
  "    println(\"{a.v == b.v} {a == b} {eq_Box(a, b)}\");",
  "}" ]
#guard (holderCase false .ne .same).body.drop 3 == [
  "    Slot a = Slot{held: mk_IS(ls[p]), id: 7};",
  "    Slot b = Slot{held: mk_IS_alt(rs[p]), id: 7};",
  "    println(\"{a.held != b.held} {a != b} {ne_Slot(a, b)}\");",
  "}" ]
#guard recordCmpDecl .eq "Box" "Box<IS>" == "bool eq_Box(Box<IS> x, Box<IS> y) { return x == y; }"

/-- ユニオン `s` のゼロ値の候補（変種ごとに、その変種がアクティブで、中身がゼロ値である値） -/
def zeroCandidates (s : Subject) : List Variant.Value :=
  s.arms.zipIdx.map fun (a, t) => { tag := t, payload := a.zero }

/-- 初期化子なしで宣言した、ゼロ値のユニオンどうしを比べる検査 -/
def zeroCase (s : Subject) (rel : Rel) : ExecCase :=
  let z := (zeroCandidates s).headD default
  { name := s!"zero_{rel.name}_{s.name}"
    decls := s.decls
    body := [
      s!"{s.name} u;",
      s!"{s.name} w;",
      s!"{s.name}[2] zs;",
      printExprs [s!"u {rel.symbol} w", s!"{s.cmpName rel}(u, w)", s!"zs[0] {rel.symbol} zs[1]"] ]
    expect := [
      resultLine (rel.eval z z) 3
        s!"初期化子なしで宣言した {s.name} の値どうしの {rel.symbol}（変数どうし、仮引数、配列の要素どうし）" ] }

/-- ユニオン `s` の、ゼロ値の検査 -/
def zeroCasesOf (s : Subject) : List ExecCase := Rel.all.map (zeroCase s)

-- どの変種がアクティブでも、ゼロ値どうしは等しい（期待値は、ゼロ値の変種の決め方によらない）
#guard allSubjects.all fun s => (zeroCandidates s).all fun z =>
  let r := Variant.eq z z
  !r.unspec && r.val && !(Variant.ne z z).val
#guard allSubjects.all fun s =>
  (zeroCase s .eq).expect.map (·.text) == ["true true true"] && (zeroCase s .ne).expect.map (·.text) == ["false false false"]
#guard (zeroCase figSubject .eq).body == [
  "Fig u;",
  "Fig w;",
  "Fig[2] zs;",
  "println(\"{u == w} {eq_Fig(u, w)} {zs[0] == zs[1]}\");" ]

end CmVerify.Items.Cm.Op15
