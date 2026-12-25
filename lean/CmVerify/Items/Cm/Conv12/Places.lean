import CmVerify.Items.Cm.Conv12.Exprs

/-!
# CM-CONV-12 の、コンストラクタを呼ぶ場所を変えた検査

宣言の形のコンストラクタの呼び出しを、いろいろな場所に書き、どの場所でも、個数の合うコンストラクタが呼ばれて、実引数の値が届くことを確かめる。

- 構造体 `Pl` は、3つのコンストラクタ（引数なし、1個、2個）を持つ
- 期待する値は、`CmVerify/Spec/Construct.lean` の `bare` と `call` が選んだコンストラクタの本体を、Leanで書いた関数（`plFields`）で求める

検査は次のとおりである。

- `place_const`: `const` を付けた宣言
- `place_for_init`: `for` の初期化の部分
- `place_loop`: ループの本体（反復ごとに、違う実引数で呼ぶ）
- `place_function`、`place_recursion`: 関数の中と、再帰する関数の中
- `place_method`、`place_static_method`、`place_constructor`: メソッド、静的メソッド、別の構造体のコンストラクタの中
- `place_branch`: `if` と `else` のブロックの中
- `place_wide_decl`、`place_wide_init`、`place_wide_run`: 型の混ざった16個の仮引数を持つコンストラクタ（レジスタに収まらない実引数も、正しく届くこと）
-/

namespace CmVerify.Items.Cm.Conv12

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Construct

/-- 構造体 `Pl` と、コンストラクタと、メソッドの宣言 -/
def plDecls : List String := [
  "struct Pl { int a; int b; }",
  "\n".intercalate [
    "impl Pl {",
    "    self() { self.a = 1; self.b = 2; }",
    "    overload self(int a0) { self.a = a0; self.b = 20; }",
    "    overload self(int a0, int a1) { self.a = a0; self.b = a1; }",
    "    int doubled() { Pl inner(self.a * 2, self.b * 2); return inner.a + inner.b; }",
    "    static int fresh(int k) { Pl made(k); return made.a + made.b; }",
    "}" ] ]

/-- `Pl` のコンストラクタの一覧 -/
def plCtors : Ctors := [[], [.int .int], [.int .int, .int .int]]

/-- 定義の順で `i` 番目のコンストラクタの本体が、フィールド `a` と `b` に入れる値 -/
def plBody (i : Nat) (args : List Int) : Option (Int × Int) :=
  match i, args with
  | 0, [] => some (1, 2)
  | 1, [a0] => some (a0, 20)
  | 2, [a0, a1] => some (a0, a1)
  | _, _ => none

/-- `Pl x(args);` で作った値のフィールド `a` と `b`（`args` が空のときは、`Pl x;`） -/
def plFields (args : List Int) : Option (Int × Int) :=
  let o := if args.isEmpty then bare plCtors else Construct.call plCtors (args.map fun _ => .int .int)
  match o with
  | some (.calls i) => plBody i args
  | _ => none

/-- `a` と `b` を空白で区切った文字列 -/
def plText (args : List Int) : String :=
  match plFields args with
  | some (a, b) => s!"{a} {b}"
  | none => "規定しない"

/-- `a` と `b` から計算した値（`f` は、2つの値から結果を作る関数） -/
def plCalc (args : List Int) (f : Int → Int → Int) : String :=
  match plFields args with
  | some (a, b) => toString (f a b)
  | none => "規定しない"

/-- `const` を付けた宣言 -/
def placeConst : ExecCase :=
  { name := "place_const"
    decls := plDecls
    body := [
      "const Pl c1(5);",
      "println(\"{c1.a} {c1.b}\");",
      "const Pl c2 = Pl(6, 7);",
      "println(\"{c2.a} {c2.b}\");",
      "const Pl c3;",
      "println(\"{c3.a} {c3.b}\");" ]
    expect := [
      Line.exact (plText [5]) "const Pl c1(5); の a、b",
      Line.exact (plText [6, 7]) "const Pl c2 = Pl(6, 7); の a、b",
      Line.exact (plText []) "const Pl c3; の a、b" ] }

/-- `for` の初期化の部分 -/
def placeForInit : ExecCase :=
  { name := "place_for_init"
    decls := plDecls
    body := [
      "for (Pl r(2); r.a < 5; r.a = r.a + 1) {",
      "    println(\"{r.a} {r.b}\");",
      "}" ]
    expect := ([0, 1, 2] : List Int).map fun (step : Int) =>
      Line.exact (match plFields [2] with
        | some (a, b) => s!"{a + step} {b}"
        | none => "規定しない") s!"{step + 1} 回目の反復の a、b" }

/-- ループの本体 -/
def placeLoop : ExecCase :=
  { name := "place_loop"
    decls := plDecls
    body := [
      "for (int i = 0; i < 3; i++) {",
      "    Pl r(i, i * 10);",
      "    println(\"{r.a} {r.b}\");",
      "}" ]
    expect := [0, 1, 2].map fun (i : Int) => Line.exact (plText [i, i * 10]) s!"i が {i} の反復の a、b" }

/-- 関数の中 -/
def placeFunction : ExecCase :=
  { name := "place_function"
    decls := plDecls ++ ["int pl_sum(int k) { Pl r(k, k + 1); return r.a * 100 + r.b; }"]
    body := [
      "int first = pl_sum(3);",
      "int second = pl_sum(40);",
      "println(\"{first} {second}\");" ]
    expect := [
      Line.exact s!"{plCalc [3, 4] fun a b => a * 100 + b} {plCalc [40, 41] fun a b => a * 100 + b}" "pl_sum(3)、pl_sum(40)" ] }

/-- 再帰する関数の中（`k` から `0` まで、反復ごとに `Pl r(k);` を作る） -/
def placeRecursion : ExecCase :=
  let total := [4, 3, 2, 1].foldl (fun (acc : Option Int) (k : Int) =>
    acc.bind fun s => (plFields [k]).map fun (a, _) => s + a) ((plFields [0]).map fun (_, b) => b)
  { name := "place_recursion"
    decls := plDecls ++ ["int pl_depth(int k) { Pl r(k); if (k == 0) { return r.b; } return r.a + pl_depth(k - 1); }"]
    body := ["int total = pl_depth(4);", "println(\"{total}\");"]
    expect := [Line.exact (match total with
      | some t => toString t
      | none => "規定しない") "pl_depth(4)"] }

/-- メソッドの中 -/
def placeMethod : ExecCase :=
  { name := "place_method"
    decls := plDecls
    body := ["Pl base(3, 4);", "int got = base.doubled();", "println(\"{got}\");"]
    expect := [Line.exact (plCalc [3 * 2, 4 * 2] fun a b => a + b) "Pl base(3, 4); の base.doubled()"] }

/-- 静的メソッドの中 -/
def placeStaticMethod : ExecCase :=
  { name := "place_static_method"
    decls := plDecls
    body := ["int got = Pl::fresh(9);", "println(\"{got}\");"]
    expect := [Line.exact (plCalc [9] fun a b => a + b) "Pl::fresh(9)"] }

/-- 別の構造体のコンストラクタの中 -/
def placeConstructor : ExecCase :=
  { name := "place_constructor"
    decls := plDecls ++ [
      "struct PlOuter { int total; }",
      "impl PlOuter { self(int a0) { Pl inner(a0, a0 + 1); self.total = inner.a * 10 + inner.b; } }" ]
    body := ["PlOuter o(5);", "println(\"{o.total}\");"]
    expect := [Line.exact (plCalc [5, 6] fun a b => a * 10 + b) "PlOuter o(5); の total"] }

/-- `if` と `else` のブロックの中 -/
def placeBranch : ExecCase :=
  { name := "place_branch"
    decls := plDecls
    body := [
      "for (int i = 0; i < 2; i++) {",
      "    if (i == 0) {",
      "        Pl left(8);",
      "        println(\"{left.a} {left.b}\");",
      "    } else {",
      "        Pl right(9, 10);",
      "        println(\"{right.a} {right.b}\");",
      "    }",
      "}" ]
    expect := [
      Line.exact (plText [8]) "if のブロックの Pl left(8); の a、b",
      Line.exact (plText [9, 10]) "else のブロックの Pl right(9, 10); の a、b" ] }

/-- 16個の仮引数の型と値（種類の名前と、その種類の値の番号） -/
def wideSlots : List (String × Nat) := [
  ("tiny", 0), ("utiny", 0), ("short", 0), ("ushort", 0), ("int", 0), ("uint", 0), ("long", 0), ("ulong", 0),
  ("bool", 0), ("char", 0), ("float", 1), ("double", 2), ("string", 0), ("int", 1), ("long", 1), ("tiny", 1) ]

/-- 16個の仮引数の、種類と値 -/
def wideEntries : List (Kind × Val) :=
  wideSlots.filterMap fun (name, i) => (kindOf name).bind fun k => k.vals[i]?.map fun v => (k, v)

/-- 16個の仮引数を持つ構造体と、コンストラクタの宣言 -/
def wideDecls : List String :=
  let fields := String.join (wideEntries.zipIdx.map fun ((k, _), i) => s!" {k.ty} f{i};")
  let sets := String.join (wideEntries.zipIdx.map fun (_, i) => s!" self.f{i} = a{i};")
  [ s!"struct Wide \{{fields} }",
    s!"impl Wide \{ self({paramList (wideEntries.map fun (k, _) => k.ty)}) \{{sets} } }" ]

/-- 変数 `x` の16個のフィールドを、1行に出力する文 -/
def wideShow (x : String) : List String :=
  let parts := wideEntries.zipIdx.map fun ((k, _), i) => k.render s!"{x}.f{i}" (toString i)
  parts.flatMap (·.1) ++ ["println(\"" ++ " ".intercalate (parts.flatMap (·.2)) ++ "\");"]

/-- 期待する行 -/
def wideLine (what : String) : Line :=
  Line.exact (" ".intercalate (wideEntries.map fun (_, v) => v.shown)) what

/-- 16個の変数を宣言する文 -/
def wideSetup : List String := wideEntries.zipIdx.map fun ((k, v), i) => s!"{k.ty} w{i} = {v.expr};"

/-- 16個の仮引数を持つコンストラクタを、変数を実引数にして呼ぶ検査 -/
def placeWide (f : Form) : ExecCase :=
  let call := f.stmt "Wide" "x" ((List.range wideEntries.length).map fun i => s!"w{i}")
  { name := s!"place_wide_{f.name}"
    decls := wideDecls
    body := wideSetup ++ [call] ++ wideShow "x"
    expect := [wideLine "16個のフィールド"] }

/-- 16個の仮引数を持つコンストラクタを、関数の仮引数で受けた値で呼ぶ検査 -/
def placeWideRun : ExecCase :=
  let n := wideEntries.length
  let inner := [Form.decl.stmt "Wide" "x" ((List.range n).map fun i => s!"a{i}")] ++ wideShow "x"
  { name := "place_wide_run"
    decls := wideDecls ++ [
      s!"void wide_via({paramList (wideEntries.map fun (k, _) => k.ty)}) \{ {" ".intercalate inner} }" ]
    body := wideSetup ++ [s!"wide_via({", ".intercalate ((List.range n).map fun i => s!"w{i}")});"]
    expect := [wideLine "関数の仮引数で受けて渡した、16個のフィールド"] }

/-- コンストラクタを呼ぶ場所を変えた検査 -/
def placeCases : List ExecCase := [
  placeConst, placeForInit, placeLoop, placeFunction, placeRecursion, placeMethod, placeStaticMethod,
  placeConstructor, placeBranch ]

/-- 16個の仮引数を持つコンストラクタの検査 -/
def wideCases : List ExecCase := [placeWide .decl, placeWide .init, placeWideRun]

-- `Pl` の3つの呼び出しは、意味論の定義で、個数の合うコンストラクタを呼ぶ
#guard plFields [] == some (1, 2) && plFields [5] == some (5, 20) && plFields [6, 7] == some (6, 7)
-- 期待する行の例
#guard placeConst.expect.map (·.text) == ["5 20", "6 7", "1 2"]
#guard placeForInit.expect.map (·.text) == ["2 20", "3 20", "4 20"]
#guard placeLoop.expect.map (·.text) == ["0 0", "1 10", "2 20"]
#guard placeFunction.expect.map (·.text) == ["304 4041"]
#guard placeRecursion.expect.map (·.text) == ["30"]
#guard placeMethod.expect.map (·.text) == ["14"]
#guard placeStaticMethod.expect.map (·.text) == ["29"]
#guard placeConstructor.expect.map (·.text) == ["56"]
#guard placeBranch.expect.map (·.text) == ["8 20", "9 10"]
-- 期待する行に、規定しない値は無い
#guard (placeCases ++ wideCases).all fun c => c.expect.all fun l => !hasText l.text "規定しない"
-- 16個の仮引数は、全て用意できている
#guard wideEntries.length == 16
#guard (wideLine "").text ==
  "-128 255 -32768 65535 -2147483648 4294967295 -9223372036854775808 18446744073709551615 true q -3 4194305 [hello] 2147483647 9223372036854775807 127"
-- 意味論の定義で、16個の同じ型の実引数は、ただ1つのコンストラクタを呼ぶ
#guard
  let tys := wideEntries.map fun (k, _) => k.spec
  Construct.call [tys] tys == some (.calls 0)

end CmVerify.Items.Cm.Conv12
