import CmVerify.Items.Cm.Op14.Kinds

/-!
# CM-OP-14 の、ペイロード付きのenumの `==` と `!=` の検査

ペイロードの型ごとに、次の形のenumを作り、値どうしの比較と、バリアントの名前との比較を確かめる。

```
enum E { U, A(T), V, B(T) }
```

- `U` と `V` は、ペイロードの無いバリアントである（タグは `0` と `2`）
- `A` と `B` は、同じ型のペイロードを持つバリアントである（タグは `1` と `3`）
  - 同じペイロードで、タグだけが違う値の組を作れる
- 値は、タグとペイロードの番号の表を持つ関数が、実行時に作る
  - ペイロードは、型を書いた変数に入れてから、バリアントへ渡す（リテラルを直接渡さない）
- 値どうしの比較は、全ての値の組を、3つの書き方で求める（`Kinds.lean` の `pairBody`）
- バリアントの名前との比較は、値ごとに、4つの名前との比較を1行に並べる
-/

namespace CmVerify.Items.Cm.Op14

open CmVerify.Gen
open CmVerify.Spec

/-- バリアントの名前（タグの順） -/
def variantNames : List String := ["U", "A", "V", "B"]

/-- ペイロードを持つバリアントのタグかどうか -/
def hasPayload (tag : Nat) : Bool := tag == 1 || tag == 3

/--
enumの値の集まり（タグと、ペイロードの値の番号）。

- 同じタグで、ペイロードの違う値（`A` の番号0と番号1、`B` の番号0と番号1）
- 同じペイロードで、タグの違う値（`A` の番号0と `B` の番号0）
- ペイロードの無い、2つのバリアント
- 境界の値のペイロード（番号3と番号5）
-/
def enumPool : List (Nat × Nat) := [(1, 0), (1, 1), (3, 0), (3, 1), (0, 0), (2, 0), (1, 3), (3, 5)]

/--
浮動小数の特別な値をペイロードに持つ値の集まり（番号は、`1.5`、`0.0`、`-0.0`、`NaN`、別のビット列の `NaN`、正の無限大の順）。

- `A` のペイロードに、6つの値を1つずつ
- `B` のペイロードに `NaN`（タグの違う `NaN` どうしを作る）
- ペイロードの無いバリアント
-/
def specialEnumPool : List (Nat × Nat) := [(1, 0), (1, 1), (1, 2), (1, 3), (1, 4), (1, 5), (3, 3), (0, 0)]

/-- enumの名前 -/
def enumTy (k : Kind) : String := s!"E_{k.name}"

/-- enumの宣言 -/
def enumDecl (k : Kind) : String := s!"enum {enumTy k} \{ U, A({k.ty}), V, B({k.ty}) }"

/-- 値を作る関数の名前（`joined` は、文字列を実行時の連結で作る作り方） -/
def enumMaker (k : Kind) (joined : Bool) : String := s!"make_{enumTy k}{if joined then "_joined" else ""}"

/-- 番号 `n` の値を作る関数 -/
def enumMakerDecl (k : Kind) (joined : Bool) (pool : List (Nat × Nat)) : String :=
  let src := if joined then k.altOr else k.src
  let ty := enumTy k
  fnDecl s!"{ty} {enumMaker k joined}(int n)" (
    src.tables ++ [
      intTable "tags" (pool.map (·.1)),
      intTable "picks" (pool.map (·.2)),
      "int t = tags[n];",
      "int c = picks[n];",
      s!"{k.ty} v = {src.value "c"};",
      s!"if (t == 1) \{ return {ty}::A(v); }",
      s!"if (t == 2) \{ return {ty}::V; }",
      s!"if (t == 3) \{ return {ty}::B(v); }",
      s!"return {ty}::U;" ])

/-- 仮引数で受け取って比べる関数の名前 -/
def enumFn (k : Kind) (rel : Rel) : String := s!"{rel.name}_{enumTy k}"

/-- 仮引数で受け取って比べる関数 -/
def enumFnDecl (k : Kind) (rel : Rel) : String :=
  s!"bool {enumFn k rel}({enumTy k} x, {enumTy k} y) \{ return x {rel.symbol} y; }"

/-- タグとペイロードの番号の指す、enumの値 -/
def enumValue (k : Kind) (e : Nat × Nat) : Equal.Value :=
  if hasPayload e.1 then .variant e.1 (some (k.atom e.2)) else .variant e.1 none

/-- タグとペイロードの番号の指す値の説明 -/
def enumLabel (k : Kind) (e : Nat × Nat) : String :=
  let name := variantNames.getD e.1 "?"
  if hasPayload e.1 then s!"{enumTy k}::{name}({k.label e.2})" else s!"{enumTy k}::{name}"

/--
enumの値どうしの `==` か `!=` の検査。

`mixed` が真のときは、左の値をリテラルから、右の値を実行時の連結から作る（`string` を含む種類だけ）。
-/
def enumCase (k : Kind) (pool : List (Nat × Nat)) (rel : Rel) (mixed : Bool) : ExecCase :=
  let ps := allPairs pool.length
  { name := s!"enum_{rel.name}_{k.name}{if mixed then "_mixed" else ""}"
    decls := k.decls ++ [enumDecl k] ++
      dedup [enumMakerDecl k false pool, enumMakerDecl k mixed pool] ++ [enumFnDecl k rel]
    body := pairBody (enumTy k) (enumMaker k false) (enumMaker k mixed) (enumFn k rel) rel ps
    expect := ps.map fun (i, j) =>
      let l := pool.getD i (0, 0)
      let r := pool.getD j (0, 0)
      resultLine (rel.eval (enumValue k l) (enumValue k r)) 3 s!"{enumLabel k l} {rel.symbol} {enumLabel k r}" }

/-- enumの値と、バリアントの名前を比べる式（`flipped` が真なら、名前を左に書く） -/
def tagExpr (k : Kind) (rel : Rel) (flipped : Bool) (name : String) : String :=
  if flipped then s!"{enumTy k}::{name} {rel.symbol} x" else s!"x {rel.symbol} {enumTy k}::{name}"

/--
enumの値と、バリアントの名前の `==` か `!=` の検査（タグだけを比べる）。

値ごとに、4つのバリアントの名前との比較を、1行に並べて出力する。
-/
def enumTagCase (k : Kind) (pool : List (Nat × Nat)) (rel : Rel) (flipped : Bool) : ExecCase :=
  let exprs := variantNames.map (tagExpr k rel flipped)
  { name := s!"enum_tag_{rel.name}_{k.name}{if flipped then "_flipped" else ""}"
    decls := k.decls ++ [enumDecl k, enumMakerDecl k false pool]
    body := [
      s!"for (int n = 0; n < {pool.length}; n++) \{",
      s!"    {enumTy k} x = {enumMaker k false}(n);",
      "    println(\"" ++ " ".intercalate (exprs.map fun e => "{" ++ e ++ "}") ++ "\");",
      "}" ]
    expect := pool.map fun e =>
      lineOf ((List.range variantNames.length).map fun tag => rel.evalTag (enumValue k e) tag)
        s!"{enumLabel k e} と、4つのバリアントの名前との {rel.symbol}" }

/-- 1つのペイロードの種類の検査（値どうしの比較と、バリアントの名前との比較） -/
def enumCasesWith (k : Kind) (pool : List (Nat × Nat)) : List ExecCase :=
  Rel.all.flatMap fun rel =>
    [enumCase k pool rel false] ++ (if k.alt.isSome then [enumCase k pool rel true] else []) ++ [enumTagCase k pool rel false]

/-- 普通の値のペイロードの検査 -/
def enumCases (k : Kind) : List ExecCase := enumCasesWith k enumPool

/-- 浮動小数の特別な値のペイロードの検査（`NaN` どうしと、`0.0` と `-0.0` の組は、結果を規定しない） -/
def enumSpecialCases (k : Kind) : List ExecCase := enumCasesWith k specialEnumPool

/-- バリアントの名前を左に書いた比較の検査 -/
def enumFlippedCases (k : Kind) : List ExecCase := Rel.all.map fun rel => enumTagCase k enumPool rel true

/-- 整数、`char`、`bool` のペイロード -/
def intPayloadKinds : List Kind := IntTy.all.map intKind ++ [boolKind]

/-- 浮動小数（普通の値）のペイロード -/
def floatPayloadKinds : List Kind := FTy.all.map floatKind ++ [readingKind]

/-- `string` を含むペイロード -/
def textPayloadKinds : List Kind := [textKind, labelKind]

/-- 構造体、入れ子のenum、数値のスライスのペイロード -/
def nestedPayloadKinds : List Kind := [rectKind, plainKind, gapKind, innerKind, optKind, toneKind, intListKind]

/-- 浮動小数の特別な値のペイロード -/
def specialPayloadKinds : List Kind := [specialKind .double, specialKind .float]

-- 生成する宣言の形
#guard enumDecl (intKind .int) == "enum E_int { U, A(int), V, B(int) }"
#guard enumDecl intListKind == "enum E_IntList { U, A(IntList), V, B(IntList) }"
#guard enumFnDecl textKind .ne == "bool ne_E_string(E_string x, E_string y) { return x != y; }"
#guard enumMakerDecl (intKind .tiny) false enumPool == "\n".intercalate [
  "E_tiny make_E_tiny(int n) {",
  "    tiny[6] atoms = [0, 1, 127, -128, 3, -1];",
  "    int[8] tags = [1, 1, 3, 3, 0, 2, 1, 3];",
  "    int[8] picks = [0, 1, 0, 1, 0, 0, 3, 5];",
  "    int t = tags[n];",
  "    int c = picks[n];",
  "    tiny v = atoms[c];",
  "    if (t == 1) { return E_tiny::A(v); }",
  "    if (t == 2) { return E_tiny::V; }",
  "    if (t == 3) { return E_tiny::B(v); }",
  "    return E_tiny::U;",
  "}" ]
#guard (enumTagCase (intKind .int) enumPool .eq false).body == [
  "for (int n = 0; n < 8; n++) {",
  "    E_int x = make_E_int(n);",
  "    println(\"{x == E_int::U} {x == E_int::A} {x == E_int::V} {x == E_int::B}\");",
  "}" ]
#guard (enumTagCase (intKind .int) enumPool .ne true).body[2]? ==
  some "    println(\"{E_int::U != x} {E_int::A != x} {E_int::V != x} {E_int::B != x}\");"
-- バリアントの名前との比較の期待値は、ペイロードによらず、タグだけで決まる
#guard ((enumTagCase (intKind .int) enumPool .eq false).expect.map (·.text)) == [
  "false true false false", "false true false false", "false false false true", "false false false true",
  "true false false false", "false false true false", "false true false false", "false false false true" ]
-- 値どうしの比較の期待値（`int` のペイロードの、先頭の値と、全ての値の組）
#guard (((enumCase (intKind .int) enumPool .eq false).expect.take 8).map (·.text)) == [
  "true true true", "false false false", "false false false", "false false false",
  "false false false", "false false false", "false false false", "false false false" ]
-- 普通の値のペイロードの比較は、全ての組で結果が決まる
#guard (intPayloadKinds ++ floatPayloadKinds ++ textPayloadKinds ++ nestedPayloadKinds).all fun k =>
  (allPairs enumPool.length).all fun (i, j) =>
    !(Equal.eq (enumValue k (enumPool.getD i (0, 0))) (enumValue k (enumPool.getD j (0, 0)))).unspec
-- 浮動小数の特別な値のペイロードで、結果を規定しない組は、タグの同じ `NaN` どうしの組（5つ）と、`0.0` と `-0.0` の組（2つ）だけである
#guard specialPayloadKinds.all fun k =>
  ((allPairs specialEnumPool.length).filter fun (i, j) =>
    (Equal.eq (enumValue k (specialEnumPool.getD i (0, 0))) (enumValue k (specialEnumPool.getD j (0, 0)))).unspec) ==
  [(1, 2), (2, 1), (3, 3), (3, 4), (4, 3), (4, 4), (6, 6)]
-- タグの違う `NaN` どうしは、等しくない
#guard specialPayloadKinds.all fun k =>
  let r := Equal.eq (enumValue k (1, 3)) (enumValue k (3, 3))
  !r.unspec && !r.val

end CmVerify.Items.Cm.Op14
