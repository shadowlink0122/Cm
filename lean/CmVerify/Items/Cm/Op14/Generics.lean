import CmVerify.Items.Cm.Op14.Kinds

/-!
# CM-OP-14 の、ジェネリックな構造体とenumの `==` と `!=` の検査

文書に例のある範囲で、少数の検査を置く。

- `Eq` を導出したジェネリック構造体（`with-keyword.md` の「ジェネリック構造体」の `Pair<T, U>` と `Box<T>`）
  - 型引数を入れた後のフィールドの型で比べる（`int` と `string` の組、`long`、`string`、`int[]`）
- `impl S<T> for Eq` で `operator ==` を書いたジェネリック構造体（`operators.md` の「ジェネリック構造体の比較演算子impl」の `Vec2<T>`）
- 組み込みのジェネリックenum（`Option<int>` と `Result<int, string>`）
  - `with-keyword.md` は、この2つも「ペイロード付きenumとして扱われます」と書いている
  - ペイロードの無いバリアントの名前（`Option::None`）との比較
  - ペイロードを持つバリアントの名前だけ（`Option::Some`）との比較（10.7節と10.16節の、タグだけの比較）
-/

namespace CmVerify.Items.Cm.Op14

open CmVerify.Gen
open CmVerify.Spec

/-- `Eq` を導出した、2つの型引数を持つ構造体（`with-keyword.md` の例と同じ宣言） -/
def pairStructDecl : String := "#[derive(Eq)]\nstruct Pair<T, U> { T first; U second; }"

/-- `first` の値（番号0と1は、`first` だけが違う） -/
def pairFirsts : List Int := [1, 2, 1, 1, 3, 1]

/-- `second` にする文字列の番号（番号0と2は、`second` だけが違う） -/
def pairPicks : List Nat := [0, 0, 1, 2, 4, 5]

/-- `Pair<int, string>` の値 -/
def pairOfKind : Kind :=
  let tables := [table "int" "firsts" (pairFirsts.map toString), intTable "picks" pairPicks]
  { name := "PairIntText"
    ty := "Pair<int, string>"
    decls := [pairStructDecl]
    atoms := (pairFirsts.zip pairPicks).map fun (n, c) => Equal.Value.record .derived [.int 32 n, .text (textWhole.getD c "")]
    labels := (pairFirsts.zip pairPicks).map fun (n, c) => s!"Pair\{first: {n}, second: {textLit (textWhole.getD c "")}}"
    src :=
      { tables := textTables ++ tables
        value := fun i => s!"Pair<int, string>\{first: firsts[{i}], second: texts[picks[{i}]]}" }
    alt := some
      { tables := textParts ++ tables
        value := fun i => s!"Pair<int, string>\{first: firsts[{i}], second: heads[picks[{i}]] + tails[picks[{i}]]}" } }

/-- `Eq` を導出した、1つの型引数を持つ構造体（`with-keyword.md` の例と同じ宣言） -/
def boxStructDecl : String := "#[derive(Eq)]\nstruct Box<T> { T v; }"

/--
種類 `e` の値を型引数にした `Box<T>` の値。

値は、`with-keyword.md` の例と同じく、型を書いた変数宣言の初期化子（`Box<int[]> p = { v: ... };`）の形で書く。
-/
def boxOfKind (name : String) (e : Kind) : Kind :=
  let ty := s!"Box<{e.ty}>"
  let wrap : Source → Source := fun src => { tables := src.tables, value := fun i => s!"\{ v: {src.value i} }" }
  { name
    ty
    decls := e.decls ++ [boxStructDecl]
    atoms := e.atoms.map fun v => Equal.Value.record .derived [v]
    labels := e.labels.map fun l => s!"Box\{v: {l}}"
    src := wrap e.src
    alt := e.alt.map wrap }

/-- `operator ==` を書いたジェネリック構造体（`operators.md` の例の、`Eq` の部分と同じ宣言） -/
def vecStructDecl : String := "\n".intercalate [
  "struct Vec2<T> { T x; T y; }",
  "impl Vec2<T> for Eq {",
  "    operator bool ==(Vec2<T> other) {",
  "        return self.x == other.x && self.y == other.y;",
  "    }",
  "}" ]

/-- 種類 `e` の値を型引数にした `Vec2<T>` の値（`x` と `y` の番号の組） -/
def vecParts : List (Nat × Nat) := [(0, 1), (3, 1), (0, 3), (1, 0), (4, 5), (0, 1)]

/-- 種類 `e` の値を型引数にした `Vec2<T>` の値 -/
def vecOfKind (name : String) (e : Kind) : Kind :=
  let ty := s!"Vec2<{e.ty}>"
  let tables := [intTable "xs" (vecParts.map (·.1)), intTable "ys" (vecParts.map (·.2))]
  let wrap : Source → Source := fun src =>
    { tables := src.tables ++ tables
      value := fun i => s!"{ty}\{x: {src.value s!"xs[{i}]"}, y: {src.value s!"ys[{i}]"}}" }
  { name
    ty
    decls := e.decls ++ [vecStructDecl]
    atoms := vecParts.map fun (a, b) => Equal.Value.record (.custom [0, 1]) [e.atom a, e.atom b]
    labels := vecParts.map fun (a, b) => s!"Vec2\{x: {e.label a}, y: {e.label b}}"
    src := wrap e.src
    alt := e.alt.map wrap }

/-- ジェネリック構造体の値 -/
def genericStructKinds : List Kind :=
  [pairOfKind, boxOfKind "BoxLong" (intKind .long), boxOfKind "BoxText" textKind, boxOfKind "BoxInts" (sliceKind (intKind .int)),
    vecOfKind "VecInt" (intKind .int), vecOfKind "VecText" textKind]

/-- `Option<int>` の値（タグと、ペイロードの値の番号。`None` のタグを `0`、`Some` のタグを `1` とする） -/
def optionPool : List (Nat × Nat) := [(1, 0), (1, 1), (0, 0), (1, 3), (1, 5), (0, 0)]

/-- タグと値から `Option<int>` を作る関数 -/
def optionOfDecl : String := "\n".intercalate [
  "Option<int> option_of(int tag, int v) {",
  "    if (tag == 1) { return Option::Some(v); }",
  "    return Option::None;",
  "}" ]

/-- `Option<int>` の値 -/
def optionKind : Kind :=
  let e := intKind .int
  { name := "OptionInt"
    ty := "Option<int>"
    decls := [optionOfDecl]
    atoms := optionPool.map fun (t, c) => if t == 1 then Equal.Value.variant 1 (some (e.atom c)) else Equal.Value.variant 0 none
    labels := optionPool.map fun (t, c) => if t == 1 then s!"Option::Some({e.label c})" else "Option::None"
    src :=
      { tables := e.src.tables ++ [intTable "tags" (optionPool.map (·.1)), intTable "picks" (optionPool.map (·.2))]
        value := fun i => s!"option_of(tags[{i}], atoms[picks[{i}]])" } }

/-- `Result<int, string>` の値（タグ、`Ok` の値、`Err` にする文字列の番号。`Ok` のタグを `0`、`Err` のタグを `1` とする） -/
def resultPool : List (Nat × Int × Nat) := [(0, 1, 0), (0, 2, 0), (1, 1, 0), (1, 1, 1), (0, 1, 1), (1, 2, 0)]

/-- タグと値から `Result<int, string>` を作る関数 -/
def resultOfDecl : String := "\n".intercalate [
  "Result<int, string> result_of(int tag, int v, string e) {",
  "    if (tag == 1) { return Result::Err(e); }",
  "    return Result::Ok(v);",
  "}" ]

/-- `Result<int, string>` の値（`Err` の文字列は、リテラルの表から読む作り方と、実行時の連結で作る作り方を持つ） -/
def resultKind : Kind :=
  let tables := [
    intTable "tags" (resultPool.map (·.1)),
    table "int" "nums" (resultPool.map fun (_, n, _) => toString n),
    intTable "picks" (resultPool.map fun (_, _, c) => c) ]
  { name := "ResultIntText"
    ty := "Result<int, string>"
    decls := [resultOfDecl]
    atoms := resultPool.map fun (t, n, c) =>
      if t == 1 then Equal.Value.variant 1 (some (.text (textWhole.getD c ""))) else Equal.Value.variant 0 (some (.int 32 n))
    labels := resultPool.map fun (t, n, c) =>
      if t == 1 then s!"Result::Err({textLit (textWhole.getD c "")})" else s!"Result::Ok({n})"
    src := { tables := textTables ++ tables, value := fun i => s!"result_of(tags[{i}], nums[{i}], texts[picks[{i}]])" }
    alt := some
      { tables := textParts ++ tables
        value := fun i => s!"result_of(tags[{i}], nums[{i}], heads[picks[{i}]] + tails[picks[{i}]])" } }

/--
`Option<int>` の値と、バリアントの名前の `==` か `!=` の検査。

- `variant` は、バリアントの名前（`None` か `Some`）
- 値を左に書いた比較と、名前を左に書いた比較を、1行に並べて出力する
-/
def optionNameCase (variant : String) (tag : Nat) (rel : Rel) : ExecCase :=
  let k := optionKind
  { name := s!"generic_enum_name_{rel.name}_Option{variant}"
    decls := k.decls ++ [atomMakerDecl k false]
    body := [
      s!"for (int n = 0; n < {k.atoms.length}; n++) \{",
      s!"    Option<int> x = {atomMaker k false}(n);",
      "    println(\"{" ++ s!"x {rel.symbol} Option::{variant}" ++ "} {" ++ s!"Option::{variant} {rel.symbol} x" ++ "}\");",
      "}" ]
    expect := (List.range k.atoms.length).map fun i =>
      resultLine (rel.evalTag (k.atom i) tag) 2 s!"{k.label i} {rel.symbol} Option::{variant}" }

/-- ジェネリック構造体の検査 -/
def genericStructCases : List ExecCase := genericStructKinds.flatMap (directCases "generic")

/-- 組み込みのジェネリックenumの、値どうしの比較と、ペイロードの無いバリアントの名前との比較の検査 -/
def genericEnumCases : List ExecCase :=
  directCases "generic_enum" optionKind ++ directCases "generic_enum" resultKind ++ Rel.all.map (optionNameCase "None" 0)

/-- 組み込みのジェネリックenumの値と、ペイロードを持つバリアントの名前だけとの比較の検査（タグだけを比べる） -/
def genericTagCases : List ExecCase := Rel.all.map (optionNameCase "Some" 1)

-- 生成する式の形
#guard pairOfKind.src.value "n" == "Pair<int, string>{first: firsts[n], second: texts[picks[n]]}"
#guard (boxOfKind "BoxInts" (sliceKind (intKind .int))).src.value "n" == "{ v: slice_int(n) }"
#guard (boxOfKind "BoxText" textKind).altOr.value "n" == "{ v: heads[n] + tails[n] }"
#guard atomMakerDecl (boxOfKind "BoxLong" (intKind .long)) false == "\n".intercalate [
  "Box<long> make_BoxLong(int n) {",
  "    long[6] atoms = [0, 1, 9223372036854775807, -9223372036854775808, 72057594037927937, -1];",
  "    Box<long> r = { v: atoms[n] };",
  "    return r;",
  "}" ]
#guard (vecOfKind "VecInt" (intKind .int)).src.value "n" == "Vec2<int>{x: atoms[xs[n]], y: atoms[ys[n]]}"
#guard optionKind.src.value "n" == "option_of(tags[n], atoms[picks[n]])"
#guard resultKind.altOr.value "n" == "result_of(tags[n], nums[n], heads[picks[n]] + tails[picks[n]])"
#guard (optionNameCase "None" 0 .eq).body[2]? == some "    println(\"{x == Option::None} {Option::None == x}\");"
#guard (optionNameCase "Some" 1 .ne).body[2]? == some "    println(\"{x != Option::Some} {Option::Some != x}\");"
-- 値は6つずつある
#guard (genericStructKinds ++ [optionKind, resultKind]).all fun k => k.atoms.length == 6 && k.labels.length == 6
-- どの値でも、全ての組で結果が決まる
#guard (genericStructKinds ++ [optionKind, resultKind]).all fun k =>
  (allPairs 6).all fun (i, j) => !(Equal.eq (k.atom i) (k.atom j)).unspec
-- `Pair<int, string>` の値には、`first` だけが違う組と、`second` だけが違う組がある
#guard !(Equal.eq (pairOfKind.atom 0) (pairOfKind.atom 1)).val && !(Equal.eq (pairOfKind.atom 0) (pairOfKind.atom 2)).val
-- `Vec2<T>` の値には、`x` だけが違う組、`y` だけが違う組、別々に作った同じ内容の組がある
#guard [vecOfKind "VecInt" (intKind .int), vecOfKind "VecText" textKind].all fun k =>
  !(Equal.eq (k.atom 0) (k.atom 1)).val && !(Equal.eq (k.atom 0) (k.atom 2)).val && (Equal.eq (k.atom 0) (k.atom 5)).val
-- `Option<int>` と `Result<int, string>` の値には、別々に作った同じ内容の組と、タグだけが違う組がある
#guard (Equal.eq (optionKind.atom 2) (optionKind.atom 5)).val && !(Equal.eq (optionKind.atom 0) (optionKind.atom 2)).val
#guard (Equal.eq (resultKind.atom 0) (resultKind.atom 4)).val && !(Equal.eq (resultKind.atom 0) (resultKind.atom 2)).val
#guard !(Equal.eq (resultKind.atom 2) (resultKind.atom 3)).val && (Equal.eq (resultKind.atom 2) (resultKind.atom 5)).val
-- バリアントの名前との比較の期待値は、タグだけで決まる
#guard ((optionNameCase "None" 0 .eq).expect.map (·.text)) ==
  ["false false", "false false", "true true", "false false", "false false", "true true"]
#guard ((optionNameCase "Some" 1 .eq).expect.map (·.text)) ==
  ["true true", "true true", "false false", "true true", "true true", "false false"]

end CmVerify.Items.Cm.Op14
