import CmVerify.Items.Cm.Mem02.Init
import CmVerify.Items.Cm.Mem02.Pass

/-!
# CM-MEM-02 の、配列の大きさの書き方を変える検査

配列の大きさを、数字のほかの書き方で書いた配列が、数字で書いた配列と同じ形になることを確かめる。

根拠は、`docs/tutorials/ja/basics/arrays.md` の「基本的な使い方」である。

- 「配列サイズにはコンパイル時定数の整数式も書けます（コンパイル時に畳まれます）。const名や `sizeof` を含む式も使えます。」
- 例: `const int N = 2;` のとき、`int[2 + 1] a` は「int[3] と同じ」、`int[(1 + 2) * 2] b` は `int[6]`、`int[N + 1] c` は `int[3]`、`int[sizeof(int)] d` は `int[4]`
- `sizeof` に書ける型は、例の注釈の「プリミティブ・ポインタ・その固定長配列」だけにする

`docs/tutorials/ja/advanced/const.md` の「配列サイズにconstを使用」は、`const int SIZE = 10;` と `const int DOUBLE_SIZE = SIZE * 2;` を大きさにした配列を、`int[10]` と `int[20]` としている。
大きさに使う定数は、同じ文書の「制限事項」のとおり、グローバルの `const` だけにする。

大きさの式の値（`sizeof(int)` が `4` であることなど）は、`CM-MEM-01` と `CM-OP-16` が確かめている。
この項目は、形が決まった配列の、長さと、要素の読み書きを確かめる。

書く場所ごとの検査は、次のとおりである。

- ローカル変数、`static` 変数、構造体のフィールド、グローバル変数: `Places.lean` の `len_` と `fill_` を、書き方を変えた形で作る
- 仮引数（`sized_param_`）: 大きさを数字で書いたローカル変数の配列を渡し、関数の中で、長さと全ての要素を読み、1つの要素へ書く
- 戻り値の型（`sized_return_`）: 関数が、全ての要素へ書いた配列を返し、受け取った側で、長さと全ての要素を読む
- グローバル変数を値で渡す形（`sized_global_take_`）: グローバル変数の配列を、大きさを数字で書いた仮引数へ渡して、全ての要素を読む
- グローバル変数を、要素の数の少ないリテラルで初期化する形（`len_partial_global_`）: 長さは、リテラルの要素の数ではなく、型に書いた大きさである
-/

namespace CmVerify.Items.Cm.Mem02

open CmVerify.Gen
open CmVerify.Spec

/-- 大きさに使う定数の宣言 -/
def constCols : String := "const int COLS = 4;"
/-- 大きさに使う定数の宣言 -/
def constRows : String := "const int ROWS = 3;"
/-- 大きさに使う定数の宣言 -/
def constDepth : String := "const int DEPTH = 2;"
/-- 大きさに使う定数の宣言 -/
def constLayers : String := "const int LAYERS = 5;"
/-- 他の定数の式で決まる定数の宣言 -/
def constArea : String := "const int AREA = COLS * ROWS;"

/-- 大きさの書き方を変えた形（`dims` は、型に書いた順の、大きさと書き方） -/
def spelled (tag : String) (dims : List (Nat × String)) (decls : List String) : Shape :=
  { tag, dims := dims.map fun (n, src) => { n, src }, decls }

/-- 名前付きの定数だけで書いた形 -/
def namedShapes : List Shape := [
  spelled "named_4" [(4, "COLS")] [constCols],
  spelled "derived_12" [(12, "AREA")] [constCols, constRows, constArea],
  spelled "named_4x3" [(4, "COLS"), (3, "ROWS")] [constCols, constRows],
  spelled "inner_named_4x3" [(4, "COLS"), (3, "3")] [constCols],
  spelled "outer_named_4x3" [(4, "4"), (3, "ROWS")] [constRows],
  spelled "named_2x3x5" [(2, "DEPTH"), (3, "ROWS"), (5, "LAYERS")] [constDepth, constRows, constLayers] ]

/-- 式で書いた形 -/
def exprShapes : List Shape := [
  spelled "sum_4" [(4, "ROWS + 1")] [constRows],
  spelled "plus_3" [(3, "2 + 1")] [],
  spelled "paren_6" [(6, "(1 + 2) * 2")] [],
  spelled "sizeof_int_4" [(4, "sizeof(int)")] [],
  spelled "sizeof_pointer_8" [(8, "sizeof(int*)")] [],
  spelled "sizeof_array_3" [(3, "sizeof(tiny[3])")] [],
  spelled "sizeof_sum_10" [(10, "sizeof(long) + DEPTH")] [constDepth],
  spelled "sum_4x3" [(4, "ROWS + 1"), (3, "COLS - 1")] [constCols, constRows],
  spelled "sizeof_4x3" [(4, "sizeof(int)"), (3, "sizeof(tiny[3])")] [] ]

/-- 書き方を変えた全ての形 -/
def spelledShapes : List Shape := namedShapes ++ exprShapes

/-- 大きさの書き方を変えた仮引数へ、配列を渡す -/
def sizedParamCase (e : Elem) (sh : Shape) : ExecCase :=
  let name := s!"sized_param_{e.tag}_{sh.tag}"
  let num := sh.numeric
  let idx := midIndex sh
  let a0 := filled e sh
  let k := otherCode e (a0.get? idx |>.getD none) (sh.count + 6)
  let a1 := (a0.set? idx (some k)).getD a0
  let fn := s!"show_{name}"
  { name
    imports := ["std::io::print"]
    decls := e.decls ++ sh.decls ++ [
      fnDecl s!"void {fn}({arrayTy e sh} m)" (
        lenShow sh "m" ++ dumpLoop "p" e sh "m" ++
        [s!"{access "m" (idx.map toString)} = {e.gen (toString k)};"] ++ dumpLoop "q" e sh "m") ]
    body := [s!"{arrayTy e num} a;"] ++ fillLoop "w" e num "a" ++ [s!"{fn}(a);"] ++ dumpLoop "r" e num "a"
    expect :=
      lenExpect a0 ++ dumpLines e a0 "関数が受け取った配列" ++ dumpLines e a1 "関数の中で書き換えた後の配列" ++
      dumpLines e a0 "関数が書き換えた後の、呼び出した側の配列" }

/-- 大きさの書き方を変えた型を、関数の戻り値の型に書く -/
def sizedReturnCase (e : Elem) (sh : Shape) : ExecCase :=
  let name := s!"sized_return_{e.tag}_{sh.tag}"
  let ty := arrayTy e sh
  let fn := s!"make_{name}"
  let a0 := filled e sh
  { name
    imports := ["std::io::print"]
    decls := e.decls ++ sh.decls ++ [
      fnDecl s!"{ty} {fn}()" ([s!"{ty} made;"] ++ fillLoop "w" e sh "made" ++ ["return made;"]) ]
    body := [s!"{ty} a = {fn}();"] ++ lenShow sh "a" ++ dumpLoop "r" e sh "a"
    expect := lenExpect a0 ++ dumpLines e a0 "関数が返した配列" }

/-- 大きさの書き方を変えたグローバル変数の配列を、大きさを数字で書いた仮引数へ渡す -/
def sizedGlobalTakeCase (e : Elem) (sh : Shape) : ExecCase :=
  let name := s!"sized_global_take_{e.tag}_{sh.tag}"
  let num := sh.numeric
  let g0 := filled e sh globalShift
  let fn := s!"show_{name}"
  { name
    imports := ["std::io::print"]
    decls := e.decls ++ sh.decls ++ [
      s!"{arrayTy e sh} g_{name} = {fullLiteral e sh g0};",
      fnDecl s!"void {fn}({arrayTy e num} m)" (dumpLoop "p" e num "m") ]
    body := [s!"{fn}(g_{name});"]
    expect := dumpLines e g0 "関数が受け取った、グローバル変数の配列" }

/-- 大きさの書き方を変えたグローバル変数の配列を、要素の数の少ないリテラルで初期化して、長さを読む -/
def sizedGlobalPartialLenCase (e : Elem) (sh : Shape) : ExecCase :=
  let name := s!"len_partial_global_{e.tag}_{sh.tag}"
  let lit := (Cut.outer 2).apply (fullLit e sh globalShift)
  { name
    decls := e.decls ++ sh.decls ++ [s!"{arrayTy e sh} g_{name} = {lit.text e};"]
    body := lenShow sh s!"g_{name}"
    expect := lenExpect (zeroed sh) }

/-- 名前で引いた、書き方を変えた形 -/
def spelledShape (tag : String) : Shape := (spelledShapes.find? (·.tag == tag)).getD default

-- 書き方を変えた形の、型の表記
#guard spelledShapes.map (·.suffix) == [
  "[COLS]", "[AREA]", "[COLS][ROWS]", "[COLS][3]", "[4][ROWS]", "[DEPTH][ROWS][LAYERS]",
  "[ROWS + 1]", "[2 + 1]", "[(1 + 2) * 2]", "[sizeof(int)]", "[sizeof(int*)]", "[sizeof(tiny[3])]",
  "[sizeof(long) + DEPTH]", "[ROWS + 1][COLS - 1]", "[sizeof(int)][sizeof(tiny[3])]" ]
-- 名前は重ならない
#guard (dedup (spelledShapes.map (·.tag))).length == spelledShapes.length
-- 名前の末尾は、数字で書いた形の名前と同じである（大きさを取り違えないようにする）
#guard spelledShapes.all fun sh => sh.tag.endsWith s!"_{sh.numeric.tag}"
-- 使う定数は、全て宣言してある
#guard spelledShapes.all fun sh =>
  ["COLS", "ROWS", "DEPTH", "LAYERS", "AREA"].all fun c =>
    !sh.dims.any (fun d => hasText d.src c) || sh.decls.any (hasText · s!"const int {c} =")
-- 要素の数の少ないリテラルで初期化する宣言の例
#guard (sizedGlobalPartialLenCase .utiny (spelledShape "named_4")).decls.getLast? == some
  "utiny[COLS] g_len_partial_global_utiny_named_4 = [83, 85];"
#guard ((sizedGlobalPartialLenCase .utiny (spelledShape "named_4")).expect.map (·.text)) == ["4 4 4 1"]
-- 関数の宣言の例
#guard ((sizedReturnCase .int (spelledShapes.getD 0 default)).decls.getLast?.map (·.splitOn "\n" |>.take 2)) == some
  ["int[COLS] make_sized_return_int_named_4() {", "    int[COLS] made;"]

end CmVerify.Items.Cm.Mem02
