import CmVerify.Items.Cm.Op14.Kinds

/-!
# CM-OP-14 の、派生した `==` と `!=` の検査

`with Eq` か `#[derive(Eq)]` を付けた構造体どうしの `==` と `!=` を、フィールドの型ごとに確かめる。

- フィールドの型ごとに、同じ型のフィールドを3つ持つ構造体を作る（先頭、中ほど、末尾のどのフィールドの違いも見つけることを確かめるため）
- 構造体の値は、フィールドの値の番号の並び（`triples`）から選び、番号の表を持つ関数が実行時に作る
- 全ての値の組を比べる（同じ番号の組は、別々に作った同じ内容の値どうしになる）
- 1つの組につき、次の3つの書き方で求めた結果を、1行に並べて出力する
  - 仮引数で受け取って比べる
  - ローカル変数どうしを比べる
  - 配列の要素に入れてから、要素どうしを比べる
- `string` を含むフィールドは、左をリテラルから、右を実行時の連結から作る検査も行う（作り方の違う、同じ内容の文字列）
-/

namespace CmVerify.Items.Cm.Op14

open CmVerify.Gen
open CmVerify.Spec

/-- 自動実装の書き方 -/
inductive Syntax where
  /-- `struct S with Eq { ... }` -/
  | withEq
  /-- `#[derive(Eq)] struct S { ... }` -/
  | attr
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Syntax

/-- 構造体の名前の先頭に付ける語 -/
def stem : Syntax → String
  | .withEq => "W3"
  | .attr => "D3"

/-- 検査の名前に付ける語 -/
def label : Syntax → String
  | .withEq => "with"
  | .attr => "derive"

/-- 両方の書き方 -/
def all : List Syntax := [.withEq, .attr]

end Syntax

/--
構造体の値の集まり（フィールドの値の番号の並び）。

- 基準の並び
- 基準と、先頭のフィールドだけが違う並び
- 基準と、中ほどのフィールドだけが違う並び
- 基準と、末尾のフィールドだけが違う並び
- 基準と同じ値を、違う順に並べたもの
- 境界の値の並び（2つ）

`bool` は番号の偶奇で値が決まるので、違うフィールドの番号は、偶奇も変わるように選ぶ。
-/
def triples : List (List Nat) := [[0, 1, 2], [3, 1, 2], [0, 4, 2], [0, 1, 3], [1, 2, 0], [4, 5, 4], [5, 4, 5]]

/--
浮動小数の特別な値のフィールドを持つ構造体の値の集まり（番号は、`1.5`、`0.0`、`-0.0`、`NaN`、別のビット列の `NaN`、正の無限大の順）。

- `0.0` と `-0.0` だけが違う並びの組（中ほど、先頭と末尾）
- `NaN` を持つ並び（同じビット列どうし、違うビット列どうし、`NaN` でない値との組）
- 無限大を持つ並び
-/
def specialTriples : List (List Nat) := [[0, 1, 0], [0, 2, 0], [0, 3, 0], [0, 4, 0], [5, 1, 2], [5, 2, 1], [0, 5, 0], [3, 1, 0]]

#guard triples.all (·.length == 3) && specialTriples.all (·.length == 3)
#guard (dedup triples).length == triples.length && (dedup specialTriples).length == specialTriples.length

/-- 構造体の名前 -/
def tripleTy (sx : Syntax) (k : Kind) : String := s!"{sx.stem}_{k.name}"

/-- 構造体の宣言（同じ型のフィールドを3つ持つ） -/
def tripleDecl (sx : Syntax) (k : Kind) : String :=
  let fields := s!"{k.ty} a; {k.ty} b; {k.ty} c;"
  match sx with
  | .withEq => s!"struct {tripleTy sx k} with Eq \{ {fields} }"
  | .attr => s!"#[derive(Eq)]\nstruct {tripleTy sx k} \{ {fields} }"

/-- 構造体を作る関数の名前（`joined` は、文字列を実行時の連結で作る作り方） -/
def tripleMaker (sx : Syntax) (k : Kind) (joined : Bool) : String :=
  s!"make_{tripleTy sx k}{if joined then "_joined" else ""}"

/-- 番号 `n` の並びの値を持つ構造体を作る関数 -/
def tripleMakerDecl (sx : Syntax) (k : Kind) (joined : Bool) (pool : List (List Nat)) : String :=
  let src := if joined then k.altOr else k.src
  let ty := tripleTy sx k
  fnDecl s!"{ty} {tripleMaker sx k joined}(int n)" (
    src.tables ++ [
      intTable "cells" (flatten pool),
      "int c0 = cells[n * 3 + 0];",
      "int c1 = cells[n * 3 + 1];",
      "int c2 = cells[n * 3 + 2];",
      s!"{ty} r = {ty}\{a: {src.value "c0"}, b: {src.value "c1"}, c: {src.value "c2"}};",
      "return r;" ])

/-- 仮引数で受け取って比べる関数の名前 -/
def tripleFn (sx : Syntax) (k : Kind) (rel : Rel) : String := s!"{rel.name}_{tripleTy sx k}"

/-- 仮引数で受け取って比べる関数 -/
def tripleFnDecl (sx : Syntax) (k : Kind) (rel : Rel) : String :=
  s!"bool {tripleFn sx k rel}({tripleTy sx k} x, {tripleTy sx k} y) \{ return x {rel.symbol} y; }"

/-- 番号の並びの指す、構造体の値 -/
def tripleValue (k : Kind) (idx : List Nat) : Equal.Value := .record .derived (idx.map k.atom)

/--
派生した `==` か `!=` の検査。

`mixed` が真のときは、左の値をリテラルから、右の値を実行時の連結から作る（`string` を含む種類だけ）。
-/
def derivedCase (sx : Syntax) (k : Kind) (pool : List (List Nat)) (rel : Rel) (mixed : Bool) : ExecCase :=
  let ty := tripleTy sx k
  let ps := allPairs pool.length
  let fn := tripleFn sx k rel
  { name := s!"derived_{rel.name}_{sx.label}_{k.name}{if mixed then "_mixed" else ""}"
    decls := k.decls ++ [tripleDecl sx k] ++
      dedup [tripleMakerDecl sx k false pool, tripleMakerDecl sx k mixed pool] ++ [tripleFnDecl sx k rel]
    body := pairBody ty (tripleMaker sx k false) (tripleMaker sx k mixed) fn rel ps
    expect := ps.map fun (i, j) =>
      let l := pool.getD i []
      let r := pool.getD j []
      resultLine (rel.eval (tripleValue k l) (tripleValue k r)) 3 s!"{ty} の {k.describe l} {rel.symbol} {k.describe r}" }

/-- 1つの種類の検査（両方の書き方と、両方の演算子。別の作り方を持つ種類は、作り方を混ぜた検査も足す） -/
def derivedCasesWith (k : Kind) (pool : List (List Nat)) : List ExecCase :=
  Syntax.all.flatMap fun sx => Rel.all.flatMap fun rel =>
    [derivedCase sx k pool rel false] ++ (if k.alt.isSome then [derivedCase sx k pool rel true] else [])

/-- 普通の値の種類の検査 -/
def derivedCases (k : Kind) : List ExecCase := derivedCasesWith k triples

/-- 浮動小数の特別な値の種類の検査 -/
def derivedSpecialCases (k : Kind) : List ExecCase := derivedCasesWith k specialTriples

/-- 整数、`char`、`bool` のフィールド -/
def intFieldKinds : List Kind := IntTy.all.map intKind ++ [boolKind]

/-- 浮動小数（普通の値）のフィールドと、浮動小数を含む、`Eq` を実装していない入れ子の構造体のフィールド -/
def floatFieldKinds : List Kind := FTy.all.map floatKind ++ [readingKind, arrayKind (floatKind .double) 2, sliceKind (floatKind .float)]

/-- `string` を含むフィールド -/
def textFieldKinds : List Kind := [textKind, labelKind, arrayKind textKind 2, sliceKind textKind]

/-- 入れ子の構造体と、値だけのenumのフィールド -/
def nestedFieldKinds : List Kind := [innerKind, plainKind, keyedKind, toneKind]

/-- 整数の配列とスライスのフィールド -/
def seqFieldKinds : List Kind :=
  [arrayKind (intKind .int) 3, arrayKind (intKind .tiny) 3, arrayKind (intKind .long) 2, arrayKind boolKind 3,
    sliceKind (intKind .int), sliceKind (intKind .ulong)]

/-- 浮動小数の特別な値を持つフィールド（直接のフィールド、`Eq` を導出した入れ子の構造体、配列、スライス） -/
def specialFieldKinds : List Kind :=
  [specialKind .double, specialKind .float, boxKind "Meter" true (specialKind .double) [1, 1, 1, 1, 1, 1],
    arrayKindWith (specialKind .double) 2 wrapParts, sliceWrapKind (specialKind .float)]

/-- 型の違うフィールドを並べた構造体の、1つのフィールド -/
structure MixedField where
  /-- フィールドの名前 -/
  name : String
  /-- フィールドの型 -/
  ty : String
  /-- 基準の値と、違う値を並べた表の宣言（値を作る関数の中に置く） -/
  table : String
  /-- 表の番号の式から、フィールドの値の式を作る -/
  expr : String → String
  /-- 基準の値と、違う値（意味論の値） -/
  values : List Equal.Value
  deriving Inhabited

/--
型の違うフィールドを並べた構造体のフィールド。

- 大きさの違う型を交互に並べる（フィールドの間に詰め物ができる）
- `long` の違う値は、下位32ビットが基準の値と同じである
- `double` の値は、ビット列の表から読む
-/
def mixedFields : List MixedField := [
  { name := "a", ty := "tiny", table := table "tiny" "va" ["1", "-1"], expr := fun i => s!"va[{i}]"
    values := [.int 8 1, .int 8 (-1)] },
  { name := "s", ty := "string", table := table "string" "vs" [textLit "ab", textLit "ac"], expr := fun i => s!"vs[{i}]"
    values := [.text "ab", .text "ac"] },
  { name := "b", ty := "long", table := table "long" "vb" ["5000000000", "705032704"], expr := fun i => s!"vb[{i}]"
    values := [.int 64 5000000000, .int 64 705032704] },
  { name := "f", ty := "bool", table := table "bool" "vf" ["true", "false"], expr := fun i => s!"vf[{i}]"
    values := [.bool true, .bool false] },
  { name := "t", ty := "Tone", table := table "Tone" "vt" ["Tone::Mid", "Tone::High"], expr := fun i => s!"vt[{i}]"
    values := [.variant 1 none, .variant 2 none] },
  { name := "d", ty := "double"
    table := table "ulong" "vd" [toString (dyadicBits Equal.binary64 false 3 (-1)), toString (dyadicBits Equal.binary64 false 5 (-1))]
    expr := fun i => s!"double_of_bits(vd[{i}])"
    values := [.float Equal.binary64 (dyadicBits Equal.binary64 false 3 (-1)), .float Equal.binary64 (dyadicBits Equal.binary64 false 5 (-1))] },
  { name := "c", ty := "char", table := table "char" "vc" ["'a'", "'b'"], expr := fun i => s!"vc[{i}]"
    values := [.int 8 97, .int 8 98] },
  { name := "xs", ty := "int[2]", table := table "int" "vx" ["2", "3"], expr := fun i => s!"[1, vx[{i}]]"
    values := [.seq [.int 32 1, .int 32 2], .seq [.int 32 1, .int 32 3]] },
  { name := "p", ty := "Plain", table := table "long" "vp" ["2", "3"], expr := fun i => s!"Plain\{x: 1, y: vp[{i}]}"
    values := [.record .plain [.int 32 1, .int 64 2], .record .plain [.int 32 1, .int 64 3]] } ]

/-- 型の違うフィールドを並べた構造体の名前 -/
def mixedTy (sx : Syntax) : String := s!"Mixed{sx.stem}"

/-- 型の違うフィールドを並べた構造体の宣言 -/
def mixedDecl (sx : Syntax) : String :=
  let fields := " ".intercalate (mixedFields.map fun f => s!"{f.ty} {f.name};")
  match sx with
  | .withEq => s!"struct {mixedTy sx} with Eq \{ {fields} }"
  | .attr => s!"#[derive(Eq)]\nstruct {mixedTy sx} \{ {fields} }"

/-- 番号 `n` と、フィールドの番号 `k` が同じときに `1`、違うときに `0` を返す関数 -/
def differsDecl : String := "int differs(int n, int k) { if (n == k) { return 1; } return 0; }"

/--
番号 `n` の値を作る関数。

- `n` が `1` からフィールドの数までのときは、`n` 番目のフィールドだけが基準の値と違う
- それ以外のとき（`0` と、フィールドの数より大きい番号）は、全てのフィールドが基準の値である
-/
def mixedMakerDecl (sx : Syntax) : String :=
  let ty := mixedTy sx
  let inits := mixedFields.zipIdx.map fun (f, j) => s!"{f.name}: {f.expr s!"differs(n, {j + 1})"}"
  fnDecl s!"{ty} make_{ty}(int n)" (
    mixedFields.map (·.table) ++ [s!"{ty} r = {ty}\{{", ".intercalate inits}};", "return r;"])

/-- 番号 `n` の値 -/
def mixedValue (n : Nat) : Equal.Value :=
  .record .derived (mixedFields.zipIdx.map fun (f, j) => f.values.getD (if n == j + 1 then 1 else 0) default)

/-- 番号 `n` の値の説明 -/
def mixedLabel (n : Nat) : String :=
  match mixedFields[n - 1]? with
  | some f => if n == 0 then "基準の値" else s!"{f.name} だけが違う値"
  | none => "基準の値"

/-- 値の番号（基準の値、フィールドを1つずつ変えた値、別に作った基準の値） -/
def mixedPool : List Nat := List.range (mixedFields.length + 2)

/-- 型の違うフィールドを並べた構造体の、派生した `==` か `!=` の検査 -/
def mixedCase (sx : Syntax) (rel : Rel) : ExecCase :=
  let ty := mixedTy sx
  let fn := s!"{rel.name}_{ty}"
  let ps := allPairs mixedPool.length
  { name := s!"derived_{rel.name}_{sx.label}_mixed"
    decls := [FTy.double.helper, toneDecl] ++ plainKind.decls ++ [mixedDecl sx, differsDecl, mixedMakerDecl sx,
      s!"bool {fn}({ty} x, {ty} y) \{ return x {rel.symbol} y; }"]
    body := pairBody ty s!"make_{ty}" s!"make_{ty}" fn rel ps
    expect := ps.map fun (i, j) =>
      resultLine (rel.eval (mixedValue i) (mixedValue j)) 3 s!"{ty} の {mixedLabel i} {rel.symbol} {mixedLabel j}" }

/-- 型の違うフィールドを並べた構造体の検査 -/
def mixedCases : List ExecCase := Syntax.all.flatMap fun sx => Rel.all.map (mixedCase sx)

-- 生成する宣言の形
#guard tripleDecl .withEq (intKind .int) == "struct W3_int with Eq { int a; int b; int c; }"
#guard tripleDecl .attr textKind == "#[derive(Eq)]\nstruct D3_string { string a; string b; string c; }"
#guard tripleFnDecl .withEq (intKind .int) .ne == "bool ne_W3_int(W3_int x, W3_int y) { return x != y; }"
#guard tripleMakerDecl .withEq (intKind .int) false triples == "\n".intercalate [
  "W3_int make_W3_int(int n) {",
  "    int[6] atoms = [0, 1, 2147483647, -2147483648, 16777217, -1];",
  "    int[21] cells = [0, 1, 2, 3, 1, 2, 0, 4, 2, 0, 1, 3, 1, 2, 0, 4, 5, 4, 5, 4, 5];",
  "    int c0 = cells[n * 3 + 0];",
  "    int c1 = cells[n * 3 + 1];",
  "    int c2 = cells[n * 3 + 2];",
  "    W3_int r = W3_int{a: atoms[c0], b: atoms[c1], c: atoms[c2]};",
  "    return r;",
  "}" ]
#guard (derivedCase .withEq (intKind .int) triples .eq false).body.getLast? == some "}"
#guard (derivedCase .withEq (intKind .int) triples .eq false).body[6]? ==
  some "    println(\"{eq_W3_int(x, y)} {x == y} {box[0] == box[1]}\");"
-- 基準の並びと、1つのフィールドだけが違う並びは、どの種類でも等しくない
#guard (intFieldKinds ++ floatFieldKinds ++ textFieldKinds ++ [innerKind, plainKind, toneKind] ++ seqFieldKinds).all fun k =>
  [1, 2, 3].all fun i =>
    let r := Equal.eq (tripleValue k (triples.getD 0 [])) (tripleValue k (triples.getD i []))
    !r.unspec && !r.val
-- 鍵だけを比べる構造体のフィールドでは、鍵が同じ値に替えた並び（先頭と中ほど）は等しく、鍵の違う値に替えた並び（末尾）は等しくない
#guard [1, 2].all fun i => (Equal.eq (tripleValue keyedKind (triples.getD 0 [])) (tripleValue keyedKind (triples.getD i []))).val
#guard !(Equal.eq (tripleValue keyedKind (triples.getD 0 [])) (tripleValue keyedKind (triples.getD 3 []))).val
-- 派生した実装のフィールドの比較は、浮動小数の特別な値でも、結果が決まる
#guard specialFieldKinds.all fun k => (allPairs specialTriples.length).all fun (i, j) =>
  !(Equal.eq (tripleValue k (specialTriples.getD i [])) (tripleValue k (specialTriples.getD j []))).unspec
-- `0.0` と `-0.0` だけが違う並びは等しく、`NaN` を持つ並びは自分自身とも等しくない
#guard (Equal.eq (tripleValue (specialKind .double) [0, 1, 0]) (tripleValue (specialKind .double) [0, 2, 0])).val
#guard (Equal.eq (tripleValue (specialKind .double) [5, 1, 2]) (tripleValue (specialKind .double) [5, 2, 1])).val
#guard !(Equal.eq (tripleValue (specialKind .double) [0, 3, 0]) (tripleValue (specialKind .double) [0, 3, 0])).val
#guard (Equal.ne (tripleValue (specialKind .float) [0, 3, 0]) (tripleValue (specialKind .float) [0, 3, 0])).val

-- 型の違うフィールドを並べた構造体の宣言と、値を作る関数の形
#guard mixedDecl .withEq ==
  "struct MixedW3 with Eq { tiny a; string s; long b; bool f; Tone t; double d; char c; int[2] xs; Plain p; }"
#guard mixedMakerDecl .withEq == "\n".intercalate [
  "MixedW3 make_MixedW3(int n) {",
  "    tiny[2] va = [1, -1];",
  "    string[2] vs = [\"ab\", \"ac\"];",
  "    long[2] vb = [5000000000, 705032704];",
  "    bool[2] vf = [true, false];",
  "    Tone[2] vt = [Tone::Mid, Tone::High];",
  "    ulong[2] vd = [4609434218613702656, 4612811918334230528];",
  "    char[2] vc = ['a', 'b'];",
  "    int[2] vx = [2, 3];",
  "    long[2] vp = [2, 3];",
  "    MixedW3 r = MixedW3{a: va[differs(n, 1)], s: vs[differs(n, 2)], b: vb[differs(n, 3)], f: vf[differs(n, 4)], t: vt[differs(n, 5)], d: double_of_bits(vd[differs(n, 6)]), c: vc[differs(n, 7)], xs: [1, vx[differs(n, 8)]], p: Plain{x: 1, y: vp[differs(n, 9)]}};",
  "    return r;",
  "}" ]
-- どのフィールドも、基準の値と違う値が等しくない
#guard mixedFields.all fun f => f.values.length == 2 &&
  !(Equal.eqAt .field (f.values.getD 0 default) (f.values.getD 1 default)).val
-- 基準の値どうし（番号0と、最後の番号）は等しく、フィールドを1つ変えた値は、他のどの番号の値とも等しくない
#guard mixedPool.length == 11 && (Equal.eq (mixedValue 0) (mixedValue 10)).val
#guard (allPairs mixedPool.length).all fun (i, j) =>
  let r := Equal.eq (mixedValue i) (mixedValue j)
  let base := fun (n : Nat) => n == 0 || n == 10
  !r.unspec && r.val == (i == j || (base i && base j))

end CmVerify.Items.Cm.Op14
