import CmVerify.Item

/-!
# 配列リテラルと構造体リテラルを書く場所

要素の型が決まっている場所へ、要素が4つの配列リテラルを書く形の表である。
同じ場所に、フィールドが4つの構造体リテラルを書く形も、この表から作る（`recordPlaces`）。
要素の変換を確かめる項目（`CM-CONV-06`、`CM-CONV-09`、`CM-CONV-10`）が、同じ表を使う。

ひな形の中の目印は、使う側が置き換える。

- `@ELEM`: 要素の型の名前
- `@ROW`: 確かめるリテラル
- `@OLD`: 先に入れておく値のリテラル（関数の中に書く）
- `@FIRST`: 先に入れておく値のリテラル（定数だけから成り、関数の外にも書ける）
- `@PARAM`、`@ARG`: 補助の関数の中にリテラルを書く形で、リテラルの要素が使う変数を受け取る仮引数と、その実引数（前に他の仮引数があるときは `@CPARAM`、`@CARG`）
- `@TAG`: 検査の関数ごとに違う名前
-/

namespace CmVerify.Gen

/-- リテラルを書く場所の1つ -/
structure RowPlace where
  /-- 検査の名前に使う語 -/
  tag : String
  /-- どこに書く形か -/
  title : String
  /-- トップレベルの宣言のひな形 -/
  decls : List String := []
  /-- リテラルを書いて、`out` で読めるようにする文のひな形 -/
  body : List String
  /-- 結果の配列か構造体を読む式 -/
  out : String := "a"
  /-- 関数の外の宣言か、`static` の宣言に書くので、要素に変数を書けない場所かどうか -/
  constant : Bool := false
  /-- 先に別の値を入れておく場所かどうか -/
  over : Bool := false
  /-- 配列リテラルでなく、構造体リテラルを書く形かどうか -/
  record : Bool := false
  deriving Inhabited

/-- 4つの要素の式から、リテラルを作る -/
def RowPlace.literal (p : RowPlace) (cells : List String) : String :=
  if p.record then "Four_@TAGx{" ++ ", ".intercalate (List.zipWith (fun f c => s!"{f}: {c}") ["p", "q", "r", "s"] cells) ++ "}" else "[" ++ ", ".intercalate cells ++ "]"

/-- 結果の4つの要素を読む式 -/
def RowPlace.reads (p : RowPlace) : List String :=
  if p.record then ["p", "q", "r", "s"].map fun f => s!"{p.out}.{f}" else (List.range 4).map fun i => s!"{p.out}[{i}]"

/-- 検査の名前の始まり -/
def RowPlace.name (p : RowPlace) : String := (if p.record then "record_" else "row_") ++ p.tag

/-- 前後に値を置いた、配列のフィールドを持つ構造体 -/
def rackDecl (cells : String) : String := "struct Rack_@TAGx { int n; " ++ cells ++ " cells; int m; }"

/-- 変数の宣言 -/
def declaredRows : List RowPlace := [
  { tag := "declared", title := "固定長配列の宣言", body := ["@ELEM[4] a = @ROW;"] },
  { tag := "declared_slice", title := "スライスの宣言", body := ["@ELEM[] a = @ROW;"] },
  { tag := "declared_const", title := "`const` の宣言", body := ["const @ELEM[4] a = @ROW;"] },
  { tag := "declared_rows", title := "多次元配列の宣言の、内側のリテラル", body := ["@ELEM[4][2] m = [@ROW, @ROW];", "@ELEM[4] a = m[1];"] },
  { tag := "declared_alias", title := "固定長配列に付けた別名の宣言", decls := ["typedef Row_@TAGx = @ELEM[4];"], body := ["Row_@TAGx a = @ROW;"] },
  { tag := "declared_static", title := "`static` の宣言", body := ["static @ELEM[4] a = @ROW;"], constant := true },
  { tag := "declared_global", title := "グローバル変数の宣言", decls := ["@ELEM[4] row_@TAG = @ROW;"], body := ["@ELEM[4] a = row_@TAG;"], constant := true },
  { tag := "declared_global_slice", title := "グローバル変数のスライスの宣言", decls := ["@ELEM[] row_@TAG = @ROW;"], body := [], out := "row_@TAG", constant := true },
  { tag := "field", title := "構造体リテラルのフィールド", decls := [rackDecl "@ELEM[4]"], body := ["Rack_@TAGx r = Rack_@TAGx{n: 1, cells: @ROW, m: 2};"], out := "r.cells" },
  { tag := "field_bare", title := "型の名前を省いた構造体リテラルのフィールド", decls := [rackDecl "@ELEM[4]"], body := ["Rack_@TAGx r = {n: 1, cells: @ROW, m: 2};"], out := "r.cells" },
  { tag := "field_slice", title := "構造体リテラルのスライスのフィールド", decls := [rackDecl "@ELEM[]"], body := ["Rack_@TAGx r = Rack_@TAGx{n: 1, cells: @ROW, m: 2};"], out := "r.cells" } ]

/-- 既にある値への代入 -/
def assignedRows : List RowPlace := [
  { tag := "assigned", title := "ローカル変数への代入", body := ["@ELEM[4] a = @OLD;", "a = @ROW;"], over := true },
  { tag := "assigned_slice", title := "同じ長さのスライスの変数への代入", body := ["@ELEM[] a = @OLD;", "a = @ROW;"], over := true },
  { tag := "assigned_parameter", title := "仮引数への代入", decls := ["@ELEM[4] put_@TAG(@ELEM[4] v@CPARAM) { v = @ROW; return v; }"], body := ["@ELEM[4] b = @OLD;", "@ELEM[4] a = put_@TAG(b@CARG);"], over := true },
  { tag := "assigned_static", title := "`static` 変数への代入", body := ["static @ELEM[4] a = @FIRST;", "a = @ROW;"] },
  { tag := "assigned_global", title := "グローバル変数への代入", decls := ["@ELEM[4] row_@TAG = @FIRST;"], body := ["row_@TAG = @ROW;", "@ELEM[4] a = row_@TAG;"] },
  { tag := "assigned_field", title := "フィールドへの代入", decls := [rackDecl "@ELEM[4]"], body := ["Rack_@TAGx r = Rack_@TAGx{n: 1, cells: @OLD, m: 2};", "r.cells = @ROW;"], out := "r.cells", over := true },
  { tag := "assigned_slice_field", title := "同じ長さのスライスのフィールドへの代入", decls := [rackDecl "@ELEM[]"], body := ["Rack_@TAGx r = Rack_@TAGx{n: 1, cells: @OLD, m: 2};", "r.cells = @ROW;"], out := "r.cells", over := true },
  { tag := "assigned_self", title := "メソッドの中での、`self` のフィールドへの代入", decls := [rackDecl "@ELEM[4]", "impl Rack_@TAGx { void fill(@PARAM) { self.cells = @ROW; } }"], body := ["Rack_@TAGx r = Rack_@TAGx{n: 1, cells: @OLD, m: 2};", "r.fill(@ARG);"], out := "r.cells", over := true },
  { tag := "assigned_row", title := "多次元配列の行への代入", body := ["@ELEM[4][2] m = [@OLD, @OLD];", "m[1] = @ROW;", "@ELEM[4] a = m[1];"], over := true },
  { tag := "assigned_rows", title := "多次元配列への代入の、内側のリテラル", body := ["@ELEM[4][2] m = [@OLD, @OLD];", "m = [@OLD, @ROW];", "@ELEM[4] a = m[1];"], over := true },
  { tag := "assigned_pointee", title := "ポインタの先への代入", decls := ["void put_@TAG(@ELEM[4]* p@CPARAM) { *p = @ROW; }"], body := ["@ELEM[4] a = @OLD;", "put_@TAG(&a@CARG);"], over := true },
  { tag := "assigned_branch", title := "分岐の中での代入", decls := ["int four_@TAG() { return 4; }"], body := ["@ELEM[4] a = @OLD;", "int k = four_@TAG();", "if (k == 4) { a = @ROW; }"], over := true } ]

/-- 関数の実引数 -/
def passedRows : List RowPlace := [
  { tag := "passed", title := "関数の実引数", decls := ["@ELEM[4] same_@TAG(@ELEM[4] v) { return v; }"], body := ["@ELEM[4] a = same_@TAG(@ROW);"] },
  { tag := "passed_second", title := "関数の2つ目の実引数", decls := ["@ELEM[4] second_@TAG(int n, @ELEM[4] v) { return v; }"], body := ["@ELEM[4] a = second_@TAG(1, @ROW);"] },
  { tag := "passed_slice", title := "スライスの仮引数への実引数", decls := ["@ELEM[] same_@TAG(@ELEM[] v) { return v; }"], body := ["@ELEM[] a = same_@TAG(@ROW);"] },
  { tag := "passed_method", title := "メソッドの実引数", decls := ["struct Tool_@TAGx { int n; }", "impl Tool_@TAGx { @ELEM[4] same(@ELEM[4] v) { return v; } }"], body := ["Tool_@TAGx t = Tool_@TAGx{n: 1};", "@ELEM[4] a = t.same(@ROW);"] },
  { tag := "passed_static", title := "静的メソッドの実引数", decls := ["struct Tool_@TAGx { int n; }", "impl Tool_@TAGx { static @ELEM[4] same(@ELEM[4] v) { return v; } }"], body := ["@ELEM[4] a = Tool_@TAGx::same(@ROW);"] },
  { tag := "passed_constructor", title := "コンストラクタの実引数", decls := ["struct Made_@TAGx { @ELEM[4] cells; }", "impl Made_@TAGx { self(@ELEM[4] v) { self.cells = v; } }"], body := ["Made_@TAGx r(@ROW);"], out := "r.cells" },
  { tag := "passed_default", title := "デフォルト引数", decls := ["@ELEM[4] second_@TAG(int n, @ELEM[4] v = @ROW) { return v; }"], body := ["@ELEM[4] a = second_@TAG(1);"], constant := true },
  { tag := "pushed", title := "配列のスライスへの `push`", body := ["@ELEM[4][] g = [@OLD];", "g.push(@ROW);", "@ELEM[4] a = g[1];"], over := true } ]

/-- 関数の戻り値と、値を選ぶ式 -/
def returnedRows : List RowPlace := [
  { tag := "returned", title := "`return` の値", decls := ["@ELEM[4] make_@TAG(@PARAM) { return @ROW; }"], body := ["@ELEM[4] a = make_@TAG(@ARG);"] },
  { tag := "returned_slice", title := "スライスを返す関数の `return` の値", decls := ["@ELEM[] make_@TAG(@PARAM) { return @ROW; }"], body := ["@ELEM[] a = make_@TAG(@ARG);"] },
  { tag := "returned_method", title := "メソッドの `return` の値", decls := ["struct Tool_@TAGx { int n; }", "impl Tool_@TAGx { @ELEM[4] make(@PARAM) { return @ROW; } }"], body := ["Tool_@TAGx t = Tool_@TAGx{n: 1};", "@ELEM[4] a = t.make(@ARG);"] },
  { tag := "returned_lambda", title := "ラムダの本体の中の宣言", body := ["auto f = (int z) => { @ELEM[4] v = @ROW; return v; };", "@ELEM[4] a = f(1);"] },
  { tag := "ternary", title := "三項演算子の枝", decls := ["int four_@TAG() { return 4; }"], body := ["int k = four_@TAG();", "@ELEM[4] a = k == 4 ? @ROW : @OLD;"], over := true },
  { tag := "match", title := "式の形の `match` のアーム", decls := ["int four_@TAG() { return 4; }"], body := ["int k = four_@TAG();", "@ELEM[4] a = match (k) { 4 => @ROW, _ => @OLD, };"], over := true },
  { tag := "payload", title := "`Option` のペイロード", body := ["Option<@ELEM[4]> o = Option::Some(@ROW);", "@ELEM[4] b = @OLD;", "@ELEM[4] a = o.unwrap_or(b);"], over := true } ]

def rowPlaces : List RowPlace := declaredRows ++ assignedRows ++ passedRows ++ returnedRows

/-- 同じ場所に、フィールドが4つの構造体リテラルを書く形（スライスの場所には書けない） -/
def recordPlaces : List RowPlace :=
  let fill (t : String) : String := t.replace "@ELEM[4]" "Four_@TAGx"
  (rowPlaces.filter fun p => (p.decls ++ p.body).all fun t => (t.splitOn "@ELEM[]").length == 1).map fun p =>
    { p with record := true, decls := "struct Four_@TAGx { @ELEM p; @ELEM q; @ELEM r; @ELEM s; }" :: p.decls.map fill, body := p.body.map fill }

-- 場所の名前は、重ならない
#guard rowPlaces.length == 38 && (rowPlaces.map (·.tag)).eraseDups.length == 38
#guard recordPlaces.length == 31

end CmVerify.Gen
