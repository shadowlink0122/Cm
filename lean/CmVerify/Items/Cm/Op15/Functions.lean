import CmVerify.Items.Cm.Op15.Kinds

/-!
# CM-OP-15 の、関数ポインタの `==` と `!=` の検査

関数ポインタどうしの比較と、関数ポインタと `null` の比較を確かめる。

- 同じ関数を指す値どうし（`same`）と、別の関数を指す値どうし（`differ`）を、別々の検査にする
  - 仮引数で受け取って比べた結果、ローカル変数どうしを比べた結果、配列の要素どうしを比べた結果、構造体のフィールドどうしを比べた結果を、1行に並べて出力する
  - 関数の名前と比べる形（`f == step_a`）も確かめる
- 関数ポインタの表から、同じ関数を探す処理を確かめる（表に無い関数は、見つからない）
- `null` との比較（初期化子なしで宣言した変数、関数を入れた変数、構造体のフィールド、配列の要素）を確かめる
- 初期化子なしで宣言した変数どうしと、関数を入れた変数との比較を確かめる

比べる関数は、引数に足す値だけが違う5つの関数（`x + 256`、`x + 512`、`x + 768`、`x + 1024`、`x + 1280`）である。
どの2つも動作が違うので、関数のアドレスで比べる読み方でも、同じ関数かどうかで比べる読み方でも、別の関数を指す値どうしは等しくない。
足す値を256の倍数にしている理由は、`docs/design/v0.18.0/lean-items/cm-op-15.md` の「既知の失敗」に書く（今のnativeが別の関数を等しいと判定する結果を、機械の種類と最適化レベルによらず同じにするためである）。

関数の値は、番号を受け取る関数（`pick_step`）で作り、番号は、関数の中の表から渡す。
-/

namespace CmVerify.Items.Cm.Op15

open CmVerify.Gen
open CmVerify.Spec

/-- 関数ポインタの型 -/
def fnTy : String := "int*(int)"

/-- 比べる関数の名前（番号の順） -/
def stepNames : List String := ["step_a", "step_b", "step_c", "step_d", "step_e"]

/-- 探す表に入れる関数の数（最後の関数は、表に入れない） -/
def tableSize : Nat := 4

/-- 番号 `i` の関数が、引数に足す値 -/
def stepAdd (i : Nat) : Nat := 256 * (i + 1)

/-- 比べる関数の宣言 -/
def stepDecls : List String :=
  stepNames.zipIdx.map fun (n, i) => s!"int {n}(int x) \{ return x + {stepAdd i}; }"

/-- 番号から、関数を指す値を作る関数 -/
def pickDecl : String :=
  fnDecl s!"{fnTy} pick_step(int k)" [
    table fnTy "steps" stepNames,
    "return steps[k];" ]

/-- 2つの関数ポインタを仮引数で受け取って比べる関数 -/
def fnCmpDecl (rel : Rel) : String := s!"bool {rel.name}_fn({fnTy} f, {fnTy} g) \{ return f {rel.symbol} g; }"

/-- 関数ポインタのフィールドを持つ構造体 -/
def handlerDecl : String := s!"struct Handler \{ {fnTy} f; int id; }"

/-- 関数と、関数を指す値を作る関数 -/
def fnBase : List String := stepDecls ++ [pickDecl]

#guard stepDecls.take 2 == ["int step_a(int x) { return x + 256; }", "int step_b(int x) { return x + 512; }"]
#guard pickDecl ==
  "int*(int) pick_step(int k) {\n    int*(int)[5] steps = [step_a, step_b, step_c, step_d, step_e];\n    return steps[k];\n}"
#guard fnCmpDecl .eq == "bool eq_fn(int*(int) f, int*(int) g) { return f == g; }"
#guard handlerDecl == "struct Handler { int*(int) f; int id; }"

/-- 関数の番号の組（`same` が真なら同じ関数の組、偽なら別の関数の組） -/
def fnPairs (same : Bool) : List (Nat × Nat) := (allPairs stepNames.length).filter fun (i, j) => (i == j) == same

/-- 分け方の名前（同じ関数か、別の関数か） -/
def sameFnName (same : Bool) : String := if same then "same" else "differ"

/-- 関数ポインタどうしを、関数の全ての組について比べる検査 -/
def fnPairCase (rel : Rel) (same : Bool) : ExecCase :=
  let ps := fnPairs same
  { name := s!"fnptr_{rel.name}_{sameFnName same}"
    decls := fnBase ++ [fnCmpDecl rel, handlerDecl]
    body := [
      intTable "ls" (ps.map (·.1)),
      intTable "rs" (ps.map (·.2)),
      s!"for (int p = 0; p < {ps.length}; p++) \{",
      s!"    {fnTy} f = pick_step(ls[p]);",
      s!"    {fnTy} g = pick_step(rs[p]);",
      s!"    {fnTy}[2] box = [f, g];",
      "    Handler h = Handler{f: f, id: 1};",
      "    Handler k = Handler{f: g, id: 2};",
      "    " ++ printExprs [s!"{rel.name}_fn(f, g)", s!"f {rel.symbol} g", s!"box[0] {rel.symbol} box[1]", s!"h.f {rel.symbol} k.f"],
      "}" ]
    expect := ps.map fun (i, j) =>
      resultLine (rel.evalRef (.to i) (.to j)) 4
        s!"{stepNames.getD i ""} を指す値と {stepNames.getD j ""} を指す値の {rel.symbol}" }

/-- 関数ポインタを、関数 `step_a` の名前と比べる関数 -/
def fnNameDecl (rel : Rel) : String := s!"bool first_{rel.name}_fn({fnTy} f) \{ return f {rel.symbol} step_a; }"

/-- 関数ポインタを、関数 `step_a` の名前と比べる検査（`same` が真なら `step_a` を指す値、偽なら他の関数を指す値） -/
def fnNameCase (rel : Rel) (same : Bool) : ExecCase :=
  let ks := (List.range stepNames.length).filter fun i => (i == 0) == same
  { name := s!"fnptr_name_{rel.name}_{sameFnName same}"
    decls := fnBase ++ [fnNameDecl rel]
    body := [
      intTable "ks" ks,
      s!"for (int p = 0; p < {ks.length}; p++) \{",
      s!"    {fnTy} f = pick_step(ks[p]);",
      "    " ++ printExprs [s!"first_{rel.name}_fn(f)", s!"f {rel.symbol} step_a", s!"step_a {rel.symbol} f"],
      "}" ]
    expect := ks.map fun i =>
      resultLine (rel.evalRef (.to i) (.to 0)) 3 s!"{stepNames.getD i ""} を指す値と、関数の名前 step_a の {rel.symbol}" }

/-- 表の中で、`target` と等しい最初の位置（無ければ `-1`） -/
def findIn (tbl : List Variant.Ref) (target : Variant.Ref) : Int :=
  match tbl.findIdx? fun r => (Variant.refEq r target).val with
  | some i => Int.ofNat i
  | none => -1

/-- 関数ポインタの表から、同じ関数の位置を探す関数（表は、先頭の4つの関数） -/
def findDecl : String :=
  fnDecl s!"int find_step({fnTy} target)" [
    table fnTy "steps" (stepNames.take tableSize),
    s!"for (int i = 0; i < {tableSize}; i++) \{",
    "    if (steps[i] == target) { return i; }",
    "}",
    "return -1;" ]

/-- 関数ポインタの表から、同じ関数を探す検査（最後の関数は表に無いので、見つからない） -/
def fnFindCase : ExecCase :=
  let n := stepNames.length
  let tbl := (List.range tableSize).map Variant.Ref.to
  { name := "fnptr_find"
    decls := fnBase ++ [findDecl]
    body := [
      intTable "ks" (List.range n),
      s!"for (int p = 0; p < {n}; p++) \{",
      s!"    {fnTy} f = pick_step(ks[p]);",
      "    " ++ printExprs ["find_step(f)"],
      "}" ]
    expect := (List.range n).map fun i =>
      Line.exact (toString (findIn tbl (.to i))) s!"表の中の、{stepNames.getD i ""} と等しい最初の位置（無ければ -1）" }

#guard fnFindCase.expect.map (·.text) == ["0", "1", "2", "3", "-1"]

/--
5つの関数が、どれも違う動作をすることを確かめる検査（関数ポインタを通して呼び、結果を出力する）。

別の関数を指す値どうしが等しくないことの前提である。
-/
def fnDistinctCase : ExecCase :=
  let n := stepNames.length
  { name := "fnptr_distinct"
    decls := fnBase
    body := [
      intTable "ks" (List.range n),
      s!"for (int p = 0; p < {n}; p++) \{",
      s!"    {fnTy} f = pick_step(ks[p]);",
      "    " ++ printExprs ["f(1)"],
      "}" ]
    expect := (List.range n).map fun i =>
      Line.exact (toString (1 + stepAdd i)) s!"{stepNames.getD i ""} を指す値を通して呼んだ結果" }

#guard (dedup (fnDistinctCase.expect.map (·.text))).length == stepNames.length

/-- 関数ポインタを仮引数で受け取って、`null` と比べる関数 -/
def fnNoneDecl (rel : Rel) : String := s!"bool none_{rel.name}_fn({fnTy} f) \{ return f {rel.symbol} null; }"

/-- 関数ポインタの値を表す式と、その値 -/
def fnNullExprs : List (String × Variant.Ref × String) := [
  ("fz", .null, "初期化子なしで宣言した変数"),
  ("fa", .to 0, "step_a を入れた変数"),
  ("hz.f", .null, "初期化子なしで宣言した構造体のフィールド"),
  ("ha.f", .to 2, "step_c を入れたフィールド"),
  ("slots[0]", .null, "初期化子なしで宣言した配列の要素"),
  ("slots[1]", .to 0, "step_a を代入した要素") ]

/-- 関数ポインタを、`null` と比べる検査（ゼロ値は `null`。`docs/design/CANONICAL_SPEC.md` の10.6節） -/
def fnNullCase (rel : Rel) : ExecCase :=
  { name := s!"fnptr_null_{rel.name}"
    decls := fnBase ++ [handlerDecl, fnNoneDecl rel]
    body := [
      intTable "ks" [0, 2],
      s!"{fnTy} fz;",
      s!"{fnTy} fa = pick_step(ks[0]);",
      "Handler hz;",
      "Handler ha = Handler{f: pick_step(ks[1]), id: 1};",
      s!"{fnTy}[2] slots;",
      "slots[1] = pick_step(ks[0]);" ] ++
      fnNullExprs.map fun (e, _, _) =>
        printExprs [s!"none_{rel.name}_fn({e})", s!"{e} {rel.symbol} null", s!"null {rel.symbol} {e}"]
    expect := fnNullExprs.map fun (e, r, note) =>
      resultLine (rel.evalRef r .null) 3 s!"関数ポインタの {e}（{note}）と null の {rel.symbol}" }

/-- 初期化子なしで宣言した関数ポインタの変数どうしと、関数を入れた変数との比較 -/
def fnZeroPairs : List (String × String × Variant.Ref × Variant.Ref) := [
  ("fz", "fy", .null, .null),
  ("fz", "fa", .null, .to 0),
  ("fa", "fz", .to 0, .null) ]

/-- 初期化子なしで宣言した関数ポインタの変数（値は `null`）どうしと、関数を入れた変数を比べる検査 -/
def fnZeroCase (rel : Rel) : ExecCase :=
  { name := s!"fnptr_zero_{rel.name}"
    decls := fnBase ++ [fnCmpDecl rel]
    body := [
      intTable "ks" [0],
      s!"{fnTy} fz;",
      s!"{fnTy} fy;",
      s!"{fnTy} fa = pick_step(ks[0]);" ] ++
      fnZeroPairs.map fun (a, b, _, _) => printExprs [s!"{rel.name}_fn({a}, {b})", s!"{a} {rel.symbol} {b}"]
    expect := fnZeroPairs.map fun (a, b, ra, rb) =>
      resultLine (rel.evalRef ra rb) 2 s!"関数ポインタの {a} と {b} の {rel.symbol}（fz と fy は初期化子なしで宣言した変数、fa は step_a）" }

/-- 関数ポインタの検査 -/
def fnCases : List ExecCase :=
  Rel.all.flatMap (fun rel =>
    [true, false].flatMap (fun same => [fnPairCase rel same, fnNameCase rel same]) ++
    [fnNullCase rel, fnZeroCase rel]) ++
  [fnFindCase, fnDistinctCase]

-- 同じ関数を指す値どうしの `==` は真で、別の関数を指す値どうしの `==` は偽である（`!=` は、その逆になる）
#guard [true, false].all fun same =>
  (fnPairCase .eq same).expect.all (·.text == (if same then "true true true true" else "false false false false")) &&
  (fnPairCase .ne same).expect.all (·.text == (if same then "false false false false" else "true true true true")) &&
  (fnNameCase .eq same).expect.all (·.text == (if same then "true true true" else "false false false")) &&
  (fnNameCase .ne same).expect.all (·.text == (if same then "false false false" else "true true true"))
#guard (fnPairs true).length == 5 && (fnPairs false).length == 20
-- ゼロ値の関数ポインタと `null` の `==` は真で、関数を入れた値と `null` の `==` は偽である
#guard (fnNullCase .eq).expect.map (·.text) ==
  ["true true true", "false false false", "true true true", "false false false", "true true true", "false false false"]
-- ゼロ値の関数ポインタどうしは等しく、関数を入れた値とは等しくない
#guard (fnZeroCase .eq).expect.map (·.text) == ["true true", "false false", "false false"]
#guard (fnPairCase .eq true).body == [
  "int[5] ls = [0, 1, 2, 3, 4];",
  "int[5] rs = [0, 1, 2, 3, 4];",
  "for (int p = 0; p < 5; p++) {",
  "    int*(int) f = pick_step(ls[p]);",
  "    int*(int) g = pick_step(rs[p]);",
  "    int*(int)[2] box = [f, g];",
  "    Handler h = Handler{f: f, id: 1};",
  "    Handler k = Handler{f: g, id: 2};",
  "    println(\"{eq_fn(f, g)} {f == g} {box[0] == box[1]} {h.f == k.f}\");",
  "}" ]
#guard findDecl ==
  "int find_step(int*(int) target) {\n    int*(int)[4] steps = [step_a, step_b, step_c, step_d];\n    for (int i = 0; i < 4; i++) {\n        if (steps[i] == target) { return i; }\n    }\n    return -1;\n}"

end CmVerify.Items.Cm.Op15
