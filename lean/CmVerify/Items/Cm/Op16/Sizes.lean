import CmVerify.Items.Cm.Op16.Chains
import CmVerify.Str

/-!
# CM-OP-16 の、配列の大きさに書いた式

配列の型の大きさ（`int[N * 2 + 1]` の `N * 2 + 1`）に定数の式を書き、配列の `len()` を出力する。
期待値は、大きさに書いた式の値（`Spec.Constant.arraySize`）である。

- 大きさの式は、`int` のリテラルと、名前を付けたグローバルの `const` で書く（`as` は、チュートリアルの「定数式」の表に無いので書かない）
- 1つの検査には、同じ種類の式を並べる
- 今のコンパイラで大きさが違うか、コンパイルできない式は、式ごとに1つの検査にする（1つの検査の失敗が、他の式の結果を隠さないようにする）
- 配列の型を書く場所は、ローカル変数、構造体のフィールド、仮引数、グローバルの `const`、グローバル変数、関数の戻り値の型である
-/

namespace CmVerify.Items.Cm.Op16

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Constant

/-- 大きさの式に使う、名前を付けたグローバルの `const` -/
def sizeConsts : List Decl := [
  decl "N" (.int .int) (k 2),
  decl "SIZE" (.int .int) (k 10),
  decl "DOUBLE_SIZE" (.int .int) (.bin .mul (ref "SIZE") (k 2)),
  decl "A" (.int .int) (k 10),
  decl "B" (.int .int) (k 20),
  decl "SUM" (.int .int) (.bin .add (ref "A") (ref "B")),
  decl "YES" .bool (.bool true),
  decl "IMIN" (.int .int) (.bin .sub (k (-2147483647)) (k 1)),
  decl "M1" (.int .int) (k (-1)),
  decl "M2" (.int .int) (k (-2)),
  decl "M7" (.int .int) (k (-7)),
  decl "M16" (.int .int) (k (-16)),
  decl "KQ" (.int .int) (.bin .div (ref "IMIN") (ref "M1")),
  decl "K32" (.int .int) (.bin .shl (k 1) (k 32)),
  decl "UA" (.int .uint) (.num .uint 4000000000),
  decl "UB" (.int .uint) (.num .uint 1000000000),
  decl "U3" (.int .uint) (k 3),
  decl "UMAX" (.int .uint) (.num .uint 4294967295),
  decl "UT" (.int .utiny) (k 200),
  decl "L5" (.int .long) (.num .long 5000000000),
  decl "LB" (.int .long) (.num .long 1000000000),
  decl "ULA" (.int .ulong) (.num .ulong 0xF000000000000000),
  decl "ULB" (.int .ulong) (.num .ulong 0x4000000000000000),
  -- 初期化子の値が、宣言の型へ変換されて変わる定数
  decl "NARROW" (.int .short) (k 70000),
  decl "MASK" (.int .uint) (.un .bnot (k 0)) ]

/-- 式が参照する `const` の名前 -/
def refsOf : Expr → List String
  | .ref name => [name]
  | .un _ a => refsOf a
  | .lnot a => refsOf a
  | .bin _ a b => refsOf a ++ refsOf b
  | .cmp _ a b => refsOf a ++ refsOf b
  | .land a b => refsOf a ++ refsOf b
  | .lor a b => refsOf a ++ refsOf b
  | .cond c x y => refsOf c ++ refsOf x ++ refsOf y
  | .cast _ a => refsOf a
  | _ => []

/-- 式が、直接か、他の `const` を通して参照する `const` の宣言（宣言の順） -/
def sizeDecls (e : Expr) : List String :=
  -- 宣言は、先に宣言した名前だけを参照するので、後ろから前へ1回たどれば足りる
  let keep := sizeConsts.reverse.foldl (init := refsOf e) fun acc d =>
    if acc.contains d.name then acc ++ refsOf d.init else acc
  (sizeConsts.filter fun d => keep.contains d.name).map fun d =>
    s!"const {d.ty.name} {d.name} = {initSource d.ty d.init};"

/-- 大きさの式のソース -/
def sizeText (e : Expr) : String := renderTop litLeaf e

/-- 大きさの式の値（正の整数にならない式は `0` にして、確認で弾く） -/
def sizeValue (e : Expr) : Nat := (arraySize sizeConsts e).getD 0

/-- 期待する1行 -/
def sizeLine (place : String) (e : Expr) : Line :=
  Line.exact (toString (sizeValue e)) s!"{place}: 大きさが {sizeText e} の配列の len()"

/-- ローカル変数の配列の大きさに、式を書く検査 -/
def localSizeCase (name : String) (es : List Expr) (elem : String := "int") : ExecCase :=
  { name
    decls := dedup (es.flatMap sizeDecls)
    body := es.zipIdx.flatMap fun (e, j) => [s!"{elem}[{sizeText e}] a{j};", s!"println(\"\{a{j}.len()}\");"]
    expect := es.map (sizeLine "ローカル変数") }

/-- 構造体のフィールドの配列の大きさに、式を書く検査（直後のフィールドの値も確かめる） -/
def fieldSizeCase (name : String) (es : List Expr) : ExecCase :=
  { name
    decls := dedup (es.flatMap sizeDecls) ++
      es.zipIdx.map fun (e, j) => s!"struct Holder_{name}_{j} \{ int[{sizeText e}] xs; long tail; }"
    body := es.zipIdx.flatMap fun (_, j) =>
      [s!"Holder_{name}_{j} h{j};", s!"h{j}.tail = 77;", s!"println(\"\{h{j}.xs.len()}\");", s!"println(\"\{h{j}.tail}\");"]
    expect := es.flatMap fun e => [sizeLine "構造体のフィールド" e, Line.exact "77" s!"大きさが {sizeText e} の配列の直後のフィールド"] }

/-- 仮引数の配列の大きさに、式を書く検査（大きさをリテラルで書いた配列を渡す） -/
def paramSizeCase (name : String) (es : List Expr) : ExecCase :=
  { name
    decls := dedup (es.flatMap sizeDecls) ++
      es.zipIdx.map fun (e, j) => s!"void {name}_show_{j}(int[{sizeText e}] a) \{ println(\"\{a.len()}\"); }"
    body := es.zipIdx.flatMap fun (e, j) => [s!"int[{sizeValue e}] arg{j};", s!"{name}_show_{j}(arg{j});"]
    expect := es.map (sizeLine "仮引数") }

/-- 算術の式 -/
def sizeArith : List Expr :=
  let nn := ref "N"
  [ .bin .add (.bin .mul nn (k 2)) (k 1), .bin .mul (.bin .add nn (k 1)) (k 2), .bin .mul nn nn,
    .bin .add (.un .neg nn) (k 10), .bin .div (k 10) nn, .bin .add (.bin .mod nn (k 3)) (k 1),
    .bin .sub (ref "DOUBLE_SIZE") (.bin .div (ref "SIZE") (k 2)), .bin .sub (ref "SUM") (ref "B") ]

/-- ビット演算とシフトの式 -/
def sizeBits : List Expr :=
  let nn := ref "N"
  [ .bin .bor (.bin .band nn (k 6)) (k 1), .bin .bxor nn (k 7), .bin .shl nn (k 2), .bin .shr (k 64) nn,
    .bin .add (.un .bnot nn) (k 10) ]

/-- 比較、論理演算、三項演算子の式 -/
def sizeLogic : List Expr :=
  let nn := ref "N"
  [ .cond (.cmp .gt nn (k 1)) (k 4) (k 9),
    .cond (.land (.cmp .eq nn (k 2)) (.cmp .lt nn (k 3))) (k 2) (k 7),
    .cond (.lnot (.cmp .gt nn (k 5))) (k 6) (k 1),
    .cond (ref "YES") (k 4) (k 2),
    .cond (.lor (ref "YES") (.cmp .gt nn (k 5))) (k 4) (k 2),
    .cond (.cmp .gt (ref "A") (ref "B")) (ref "A") (ref "B"),
    .cond (.cmp .ne (ref "SUM") (k 30)) (k 8) (k 3) ]

/-- 符号なしの型の、最上位のビットが立った値を使う式（`uint` と `utiny`） -/
def sizeUnsigned : List Expr :=
  [ .bin .div (ref "UA") (ref "UB"), .bin .add (.bin .mod (ref "UA") (ref "U3")) (k 2),
    .bin .add (.bin .shr (ref "UA") (k 30)) (k 1), .cond (.cmp .gt (ref "UA") (ref "UB")) (k 3) (k 5),
    .bin .shr (ref "UT") (k 5), .bin .shr (.bin .shl (ref "UT") (k 1)) (k 6) ]

/-- `long` の値を使う式 -/
def sizeLong : List Expr :=
  [ .bin .div (ref "L5") (ref "LB"), .bin .add (.bin .shr (ref "L5") (k 30)) (k 1),
    .cond (.cmp .gt (ref "L5") (ref "LB")) (k 2) (k 6) ]

/-- リテラルだけの式（`arrays.md` の `int[2 + 1]` と `int[(1 + 2) * 2]` を含む） -/
def sizeLiteral : List Expr :=
  [ .bin .add (k 2) (k 1), .bin .mul (.bin .add (k 1) (k 2)) (k 2), .bin .add (.bin .mod (k 7) (k 4)) (k 2),
    .bin .sub (.bin .shr (k 12) (k 1)) (k 1), .bin .shl (k 1) (k 3), .bin .bor (.bin .band (k 6) (k 3)) (k 1),
    .cond (.cmp .lt (k 3) (k 5)) (k 4) (k 9) ]

/-- 1つの式だけの検査（名前と式） -/
structure SizeSingle where
  name : String
  expr : Expr
  deriving Repr, Inhabited

/--
型の幅と符号で値が決まる式。
型を見ない64ビットの整数として計算すると、別の値になる。
-/
def sizeTyped : List SizeSingle := [
  -- 型の幅以上のシフト量（10.1節）
  { name := "shift_wide_literal", expr := .bin .add (.bin .shl (k 1) (k 32)) (k 2) },
  { name := "shift_wider_literal", expr := .bin .add (.bin .shl (k 1) (k 33)) (k 1) },
  { name := "shift_wide_named", expr := .bin .shl (ref "N") (k 33) },
  { name := "shift_const", expr := ref "K32" },
  { name := "shift_const_sum", expr := .bin .add (ref "K32") (k 2) },
  -- 単項の `-` と `~`（10.11節）
  { name := "neg_min", expr := .cond (.cmp .lt (.un .neg (ref "IMIN")) (k 0)) (k 3) (k 5) },
  { name := "not_unsigned", expr := .bin .add (.un .bnot (ref "UMAX")) (k 3) },
  { name := "neg_unsigned", expr := .cond (.cmp .gt (.un .neg (ref "UB")) (ref "UB")) (k 3) (k 5) },
  -- 最小値を `-1` で割る（10.10節）
  { name := "div_min", expr := .cond (.cmp .lt (.bin .div (ref "IMIN") (ref "M1")) (k 0)) (k 3) (k 5) },
  { name := "div_min_const", expr := .cond (.cmp .lt (ref "KQ") (k 0)) (k 3) (k 5) },
  -- 負の値の割り算、剰余、右シフト
  { name := "div_negative_literal", expr := .bin .div (k (-7)) (k (-2)) },
  { name := "div_negative", expr := .bin .div (ref "M7") (ref "M2") },
  { name := "mod_negative", expr := .bin .add (.bin .mod (ref "M7") (ref "M2")) (k 5) },
  { name := "shr_negative", expr := .bin .add (.bin .shr (ref "M16") (k 2)) (k 8) },
  -- `ulong` の、最上位のビットが立った値
  { name := "ulong_div", expr := .bin .div (ref "ULA") (ref "ULB") },
  { name := "ulong_compare", expr := .cond (.cmp .gt (ref "ULA") (ref "ULB")) (k 3) (k 5) },
  { name := "ulong_shift", expr := .bin .sub (.bin .shr (ref "ULA") (k 60)) (k 9) },
  -- 宣言の型へ変換されて値が変わった定数（`const short NARROW = 70000;` は `4464`、`const uint MASK = ~0;` は `4294967295`）
  { name := "const_narrowed", expr := .bin .div (ref "NARROW") (k 1000) },
  { name := "const_sign_changed", expr := .bin .shr (ref "MASK") (k 30) } ]

/-- 式を並べた検査（ローカル変数、構造体のフィールド、仮引数） -/
def sizeGroupCases : List ExecCase := [
  localSizeCase "size_arith" sizeArith,
  localSizeCase "size_bits" sizeBits,
  localSizeCase "size_logic" sizeLogic,
  localSizeCase "size_unsigned" sizeUnsigned,
  localSizeCase "size_long" sizeLong,
  localSizeCase "size_literal" sizeLiteral,
  localSizeCase "size_element_long" (sizeArith.take 3 ++ sizeUnsigned.take 2) "long",
  localSizeCase "size_element_utiny" (sizeBits.take 3 ++ sizeLogic.take 2) "utiny",
  localSizeCase "size_element_bool" (sizeLiteral.take 3 ++ sizeLong.take 1) "bool",
  localSizeCase "size_element_double" (sizeArith.drop 5 ++ sizeUnsigned.drop 4) "double",
  fieldSizeCase "sizefield_arith" sizeArith,
  fieldSizeCase "sizefield_unsigned" sizeUnsigned,
  fieldSizeCase "sizefield_literal" sizeLiteral,
  paramSizeCase "sizeparam_arith" sizeArith,
  paramSizeCase "sizeparam_logic" sizeLogic,
  paramSizeCase "sizeparam_literal" sizeLiteral ]

/-- チュートリアルの例（`const.md` の「配列サイズにconstを使用」と「定数式」、`arrays.md` の「基本的な使い方」） -/
def sizeTutorialCases : List ExecCase := [
  { name := "size_tutorial_const"
    decls := dedup ([ref "SIZE", ref "DOUBLE_SIZE", ref "SUM"].flatMap sizeDecls)
    body := [
      "int[SIZE] arr1;", "int[DOUBLE_SIZE] arr2;", "int[SUM] data;",
      "println(\"{arr1.size()}\");", "println(\"{arr2.size()}\");", "println(\"{data.size()}\");" ]
    expect := [
      Line.exact (toString (sizeValue (ref "SIZE"))) "const.md: int[SIZE] arr1; の arr1.size()",
      Line.exact (toString (sizeValue (ref "DOUBLE_SIZE"))) "const.md: int[DOUBLE_SIZE] arr2; の arr2.size()",
      Line.exact (toString (sizeValue (ref "SUM"))) "const.md: int[SUM] data; の data.size()" ] },
  { name := "size_tutorial_arrays"
    decls := sizeDecls (ref "N")
    body := [
      "int[2 + 1] a = [1, 2, 3];", "int[(1 + 2) * 2] b;", "int[N + 1] c;",
      "println(\"{a.len()}\");", "println(\"{b.len()}\");", "println(\"{c.len()}\");", "println(\"{a[2]}\");" ]
    expect := [
      Line.exact (toString (sizeValue (.bin .add (k 2) (k 1)))) "arrays.md: int[2 + 1] a の len()",
      Line.exact (toString (sizeValue (.bin .mul (.bin .add (k 1) (k 2)) (k 2)))) "arrays.md: int[(1 + 2) * 2] b の len()",
      Line.exact (toString (sizeValue (.bin .add (ref "N") (k 1)))) "arrays.md: int[N + 1] c の len()",
      Line.exact "3" "arrays.md: int[2 + 1] a = [1, 2, 3]; の a[2]" ] } ]

/-- 型の幅と符号で値が決まる式の検査（式ごとに1つ） -/
def sizeTypedCases : List ExecCase :=
  sizeTyped.map fun s => localSizeCase s!"size_{s.name}" [s.expr]

/--
グローバルの宣言と、関数の戻り値の型に書いた配列の大きさ。
配列の型の大きさは、初期化子の要素の数によらず、大きさに書いた式の値である（10.19節: 省いた末尾の要素はゼロ値になる）。
-/
def sizeGlobalCases : List ExecCase :=
  let sumFn := fun (stem : String) =>
    s!"int {stem}_sum(int[4] a) \{ int s = 0; for (int i = 0; i < 4; i++) \{ s += a[i]; } return s; }"
  [ -- グローバルの `const` の配列（大きさは、リテラルだけの式）
    { name := "gsize_const_literal"
      decls := ["const int[2 + 3] gsize_const_literal_K = [1, 2];"]
      body := [
        "println(\"{gsize_const_literal_K.len()}\");", "println(\"{gsize_const_literal_K[1]}\");",
        "println(\"{gsize_const_literal_K[4]}\");" ]
      expect := [
        Line.exact (toString (sizeValue (.bin .add (k 2) (k 3)))) "const int[2 + 3] K = [1, 2]; の K.len()",
        Line.exact "2" "K[1]", Line.exact "0" "K[4]（省いた末尾の要素）" ] },
    -- グローバルの `const` の配列（大きさは、名前を付けた定数）
    { name := "gsize_const_named"
      decls := ["const int gsize_const_named_N = 8;", "const int[gsize_const_named_N] gsize_const_named_K = [10, 20, 30, 40];"]
      body := ["println(\"{gsize_const_named_K.len()}\");"]
      expect := [Line.exact "8" "const int N = 8; const int[N] K = [10, 20, 30, 40]; の K.len()"] },
    -- グローバルの `const` の配列（大きさは、名前を付けた定数を含む式）
    { name := "gsize_const_expr"
      decls := ["const int gsize_const_expr_N = 2;", "const int[gsize_const_expr_N * 2 + 1] gsize_const_expr_K = [1, 2];"]
      body := ["println(\"{gsize_const_expr_K.len()}\");"]
      expect := [Line.exact "5" "const int N = 2; const int[N * 2 + 1] K = [1, 2]; の K.len()"] },
    -- グローバル変数の配列（大きさは、名前を付けた定数）
    { name := "gsize_var_named_len"
      decls := ["const int gsize_var_named_len_N = 8;", "int[gsize_var_named_len_N] gsize_var_named_len_g = [10, 20, 30, 40];"]
      body := ["println(\"{gsize_var_named_len_g.len()}\");"]
      expect := [Line.exact "8" "const int N = 8; int[N] g = [10, 20, 30, 40]; の g.len()"] },
    -- グローバル変数の配列を、大きさをリテラルで書いた仮引数へ渡す
    { name := "gsize_var_named_pass"
      decls := ["const int gsize_var_named_pass_N = 4;", "int[gsize_var_named_pass_N] gsize_var_named_pass_g = [10, 20, 30, 40];",
        sumFn "gsize_var_named_pass"]
      body := ["int total = gsize_var_named_pass_sum(gsize_var_named_pass_g);", "println(\"{total == 100}\");"]
      expect := [Line.exact "true" "const int N = 4; int[N] g = [10, 20, 30, 40]; を int[4] の仮引数へ渡したときの、要素の合計が 100 かどうか"] },
    -- 戻り値の型の配列（大きさは、リテラルだけの式）
    { name := "gsize_return_literal"
      decls := ["int[2 + 2] gsize_return_literal_make() { int[2 + 2] r = [1, 2, 3, 4]; return r; }"]
      body := ["int[2 + 2] m = gsize_return_literal_make();",
        "println(\"{m[0] == 1}\");", "println(\"{m[1] == 2}\");", "println(\"{m[2] == 3}\");", "println(\"{m[3] == 4}\");",
        "println(\"{m.len()}\");"]
      expect := ([0, 1, 2, 3].map fun j => Line.exact "true" s!"戻り値の型が int[2 + 2] の関数が返した配列の、要素 {j} が {j + 1} かどうか") ++
        [Line.exact (toString (sizeValue (.bin .add (k 2) (k 2)))) "受けた配列の len()"] } ]

/--
関数の戻り値の型に、名前を付けた定数で大きさを書いた配列。
今のコンパイラでは、返された配列の要素の値が、関数を呼ぶ場所によって変わるので、検査ごとに別のまとまりにする（まとめるプログラムの形を固定する）。
-/
def sizeReturnCases : List ExecCase :=
  [ -- 戻り値の型の配列（大きさは、名前を付けた定数）
    { name := "gsize_return_named"
      decls := ["const int gsize_return_named_N = 4;",
        "int[gsize_return_named_N] gsize_return_named_make() { int[gsize_return_named_N] r = [1, 2, 3, 4]; return r; }"]
      body := ["int[gsize_return_named_N] m = gsize_return_named_make();",
        "println(\"{m[0] == 1}\");", "println(\"{m[1] == 2}\");", "println(\"{m[2] == 3}\");", "println(\"{m[3] == 4}\");"]
      expect := [0, 1, 2, 3].map fun j => Line.exact "true" s!"戻り値の型が int[N]（N は 4）の関数が返した配列の、要素 {j} が {j + 1} かどうか" },
    -- 戻り値の型の配列（大きさは、名前を付けた定数を含む式）
    { name := "gsize_return_expr"
      decls := ["const int gsize_return_expr_N = 3;",
        "int[gsize_return_expr_N + 1] gsize_return_expr_make() { int[gsize_return_expr_N + 1] r = [1, 2, 3, 4]; return r; }"]
      body := ["int[gsize_return_expr_N + 1] m = gsize_return_expr_make();",
        "println(\"{m[0] == 1}\");", "println(\"{m[1] == 2}\");", "println(\"{m[2] == 3}\");", "println(\"{m[3] == 4}\");"]
      expect := [0, 1, 2, 3].map fun j => Line.exact "true" s!"戻り値の型が int[N + 1]（N は 3）の関数が返した配列の、要素 {j} が {j + 1} かどうか" } ]

/--
グローバル変数の配列の大きさに、式を書く検査。
今のコンパイラでは構文エラーになるので、検査ごとに別のまとまりにする。
-/
def sizeGlobalExprCases : List ExecCase := [
  { name := "gsize_var_expr"
    decls := ["const int gsize_var_expr_N = 2;", "int[gsize_var_expr_N + 1] gsize_var_expr_g = [10, 20, 30];"]
    body := ["println(\"{gsize_var_expr_g.len()}\");", "println(\"{gsize_var_expr_g[2]}\");"]
    expect := [Line.exact "3" "const int N = 2; int[N + 1] g = [10, 20, 30]; の g.len()", Line.exact "30" "g[2]"] },
  { name := "gsize_var_literal_expr"
    decls := ["int[2 + 1] gsize_var_literal_expr_g = [10, 20, 30];"]
    body := ["println(\"{gsize_var_literal_expr_g.len()}\");", "println(\"{gsize_var_literal_expr_g[2]}\");"]
    expect := [Line.exact (toString (sizeValue (.bin .add (k 2) (k 1)))) "int[2 + 1] g = [10, 20, 30]; の g.len()", Line.exact "30" "g[2]"] } ]

-- 名前を付けた定数の値
#guard (declare [] sizeConsts).map (fun (name, o) => (name, match o with
  | .val v => (valText v).getD "?"
  | _ => "?")) == [
  ("N", "2"), ("SIZE", "10"), ("DOUBLE_SIZE", "20"), ("A", "10"), ("B", "20"), ("SUM", "30"), ("YES", "true"),
  ("IMIN", "-2147483648"), ("M1", "-1"), ("M2", "-2"), ("M7", "-7"), ("M16", "-16"), ("KQ", "-2147483648"), ("K32", "1"),
  ("UA", "4000000000"), ("UB", "1000000000"), ("U3", "3"), ("UMAX", "4294967295"), ("UT", "200"),
  ("L5", "5000000000"), ("LB", "1000000000"), ("ULA", "17293822569102704640"), ("ULB", "4611686018427387904"),
  ("NARROW", "4464"), ("MASK", "4294967295") ]
-- 大きさの式の値（どれも正の整数になる）
#guard sizeArith.map sizeValue == [5, 6, 4, 8, 5, 3, 15, 10]
#guard sizeBits.map sizeValue == [3, 5, 8, 16, 7]
#guard sizeLogic.map sizeValue == [4, 2, 6, 4, 4, 20, 3]
#guard sizeUnsigned.map sizeValue == [4, 3, 4, 3, 6, 6]
#guard sizeLong.map sizeValue == [5, 5, 2]
#guard sizeLiteral.map sizeValue == [3, 6, 5, 5, 8, 3, 4]
-- 型の幅と符号で値が決まる式の値
--   `(1 << 32) + 2` は `3`、`(1 << 33) + 1` は `3`、`N << 33` は `4`、`K32` は `1`、`K32 + 2` は `3`（10.1節）
--   `-IMIN < 0` と `IMIN / M1 < 0` は真（10.11節と10.10節）、`~UMAX + 3` は `3`、`-UB > UB` は真（10.11節）
--   `-7 / -2` は `3`、`-7 % -2 + 5` は `4`、`(-16 >> 2) + 8` は `4`
--   `ULA / ULB` は `3`、`ULA > ULB` は真、`(ULA >> 60) - 9` は `6`
--   `NARROW / 1000` は `4`、`MASK >> 30` は `3`
#guard sizeTyped.map (fun s => sizeValue s.expr) == [3, 3, 4, 1, 3, 3, 3, 3, 3, 3, 3, 3, 4, 4, 3, 3, 6, 4, 3]
-- 大きさの式は、`as` を含まない
#guard (sizeArith ++ sizeBits ++ sizeLogic ++ sizeUnsigned ++ sizeLong ++ sizeLiteral ++ sizeTyped.map (·.expr)).all fun e =>
  !Str.hasSub (sizeText e) " as "
-- 参照する `const` だけを、宣言の順に書く
#guard sizeDecls (.cond (.cmp .lt (ref "KQ") (k 0)) (k 3) (k 5)) ==
  ["const int IMIN = (-2147483647) - 1;", "const int M1 = -1;", "const int KQ = IMIN / M1;"]
#guard sizeDecls (.bin .sub (ref "DOUBLE_SIZE") (.bin .div (ref "SIZE") (k 2))) ==
  ["const int SIZE = 10;", "const int DOUBLE_SIZE = SIZE * 2;"]
#guard sizeDecls (.bin .div (ref "ULA") (ref "ULB")) ==
  ["const ulong ULA = 0xf000000000000000;", "const ulong ULB = 4611686018427387904;"]
-- ローカル変数の配列の検査の形
#guard
  let c := localSizeCase "demo" [.bin .add (.bin .mul (ref "N") (k 2)) (k 1), .bin .add (.bin .shl (k 1) (k 32)) (k 2)]
  c.decls == ["const int N = 2;"] &&
  c.body == ["int[(N * 2) + 1] a0;", "println(\"{a0.len()}\");", "int[(1 << 32) + 2] a1;", "println(\"{a1.len()}\");"] &&
  c.expect.map (·.text) == ["5", "3"]
-- 構造体のフィールドと、仮引数の検査の形
#guard
  let c := fieldSizeCase "demo" [.bin .div (ref "UA") (ref "UB")]
  c.decls == ["const uint UA = 4000000000;", "const uint UB = 1000000000;", "struct Holder_demo_0 { int[UA / UB] xs; long tail; }"] &&
  c.body == ["Holder_demo_0 h0;", "h0.tail = 77;", "println(\"{h0.xs.len()}\");", "println(\"{h0.tail}\");"] &&
  c.expect.map (·.text) == ["4", "77"]
#guard
  let c := paramSizeCase "demo" [.bin .add (ref "N") (k 1)]
  c.decls == ["const int N = 2;", "void demo_show_0(int[N + 1] a) { println(\"{a.len()}\"); }"] &&
  c.body == ["int[3] arg0;", "demo_show_0(arg0);"] && c.expect.map (·.text) == ["3"]

end CmVerify.Items.Cm.Op16
