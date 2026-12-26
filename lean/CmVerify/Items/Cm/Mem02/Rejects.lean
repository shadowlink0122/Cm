import CmVerify.Items.Cm.Mem02.Sizes

/-!
# CM-MEM-02 の、コンパイラが拒否する添字と取り出しの検査

範囲の外の定数の添字と、要素の数が合わない部分配列の取り出しが、コンパイルエラーになることを確かめる。

根拠は、次のとおりである。

- `docs/tutorials/ja/basics/arrays.md` の「要素のアクセス」: 「固定長配列への範囲外の定数添字（負値を含む）はコンパイルエラーになります」
- `docs/tutorials/ja/basics/arrays.md` の「低次元部分配列の取り出し」: 例の注釈「要素数が合わない取り出しは型エラーになる」と、`// int[2] bad = cube[2][1];  // error: expected 'int[2]', got 'int[3]'`

検査は、次の3種類である。

- `reject_index_`: 範囲の外の定数の添字（1次元の配列を、ローカル変数、`static` 変数、グローバル変数、仮引数、フィールド、構造体の配列の要素のフィールドに置いたものと、取り出した部分配列。多次元の配列の、それぞれの次元の添字）
- `reject_sub_`: 要素の数や形が合わない部分配列の取り出し
- `control_`: 同じプログラムの、範囲の中の添字と、形の合う取り出し（コンパイルできて、動く）

照合する診断は、`error: ` と、型検査の診断がソースの位置を示す行の ` --> ` と、診断の文面の一部である。

- 1次元の配列の添字の診断の文面（`Array index 5 is out of bounds for an array of size 5`）は、文書に無いので、実際の出力から取った
- 多次元の配列の添字は、今の `cm` が診断を出さないので、文面を確かめられない。`error: ` と ` --> ` だけを照合する（同じプログラムの、範囲の中の添字を書いた対照の検査がコンパイルできるので、エラーは、添字によるものに限られる）
- 取り出しの診断の文面（`expected 'int[2]', got 'int[3]'`）は、チュートリアルの例の注釈に書かれている

プログラムは、拒否される式のほかに、警告やエラーになる所を持たない形にする（照合する ` --> ` が、他の診断の位置の行と一致しないようにするため）。
負の定数の添字は、`CM-MEM-03`（添字に使う整数の型と、負の値）が扱うので、この項目では確かめない。
-/

namespace CmVerify.Items.Cm.Mem02

open CmVerify.Gen
open CmVerify.Spec

/-- 範囲の外の定数の添字の診断に含まれるはずの文字列（`index` は添字、`size` はその次元の大きさ） -/
def indexDiags (index size : Nat) : List String :=
  ["error: ", " --> ", s!"Array index {index} is out of bounds for an array of size {size}"]

/-- 文面を確かめられない診断に含まれるはずの文字列（型検査の診断であることだけを確かめる） -/
def plainDiags : List String := ["error: ", " --> "]

/-- 型の合わない宣言の診断に含まれるはずの文字列 -/
def mismatchDiags (expected got : String) : List String :=
  ["error: ", " --> ", s!"expected '{expected}', got '{got}'"]

/-- 範囲の外の定数の添字を書いたプログラムと、同じ形で範囲の中の添字を書いたプログラム -/
structure IndexProbe where
  /-- 検査の名前に使う名前 -/
  name : String
  /-- トップレベルの宣言（`$I` を、添字に置き換える） -/
  decls : List String := []
  /-- 検査の本体（`$I` を、添字に置き換える） -/
  body : List String
  /-- 範囲の外の添字 -/
  bad : Nat
  /-- その次元の大きさ -/
  size : Nat
  /-- 範囲の中の添字を書いたときの出力 -/
  good : String
  deriving Inhabited

/-- 配列のフィールドを持つ構造体（拒否の検査に使う） -/
def cellsDecl : String := "struct Cells {\n    long before;\n    int[5] cells;\n    long after;\n}"

/-- 1次元の配列への、定数の添字の読み書き -/
def lineProbes : List IndexProbe := [
  { name := "read_local", body := ["int[5] a;", "a[2] = 7;", "int x = a[$I];", "println(\"{x} {a[2]}\");"],
    bad := 5, size := 5, good := "0 7" },
  { name := "write_local", body := ["int[5] a;", "a[$I] = 7;", "println(\"{a[4]} {a[0]}\");"],
    bad := 5, size := 5, good := "7 0" },
  { name := "write_local_far", body := ["int[5] a;", "a[$I] = 7;", "println(\"{a[4]} {a[0]}\");"],
    bad := 100, size := 5, good := "7 0" },
  { name := "write_local_one", body := ["int[1] a;", "a[$I] = 7;", "println(\"{a[0]}\");"],
    bad := 1, size := 1, good := "7" },
  { name := "read_local_long", body := ["long[3] a;", "a[1] = 7 as long;", "long x = a[$I];", "println(\"{x} {a[1]}\");"],
    bad := 3, size := 3, good := "0 7" },
  { name := "write_local_hundreds", body := ["tiny[300] a;", "a[$I] = 7 as tiny;", "println(\"{a[299]} {a[0]}\");"],
    bad := 300, size := 300, good := "7 0" },
  { name := "write_static", body := ["static int[5] a;", "a[$I] = 7;", "println(\"{a[4]} {a[0]}\");"],
    bad := 5, size := 5, good := "7 0" },
  { name := "write_global", decls := ["int[5] g_reject_cells = [1, 2, 3, 4, 5];"],
    body := ["g_reject_cells[$I] = 7;", "println(\"{g_reject_cells[4]} {g_reject_cells[0]}\");"],
    bad := 5, size := 5, good := "7 1" },
  { name := "write_param",
    decls := ["void reject_poke(int[5] m) {\n    m[$I] = 7;\n    println(\"{m[4]} {m[0]}\");\n}"],
    body := ["int[5] a;", "reject_poke(a);"],
    bad := 5, size := 5, good := "7 0" },
  { name := "write_field", decls := [cellsDecl],
    body := ["Cells h;", "h.cells[$I] = 7;", "println(\"{h.cells[4]} {h.cells[0]}\");"],
    bad := 5, size := 5, good := "7 0" },
  { name := "write_member_field", decls := [cellsDecl],
    body := ["Cells[3] hs;", "hs[1].cells[$I] = 7;", "println(\"{hs[1].cells[4]} {hs[1].cells[0]}\");"],
    bad := 5, size := 5, good := "7 0" },
  { name := "write_member", decls := [cellsDecl],
    body := ["Cells[3] hs;", "hs[$I].before = 7 as long;", "println(\"{hs[2].before} {hs[0].before}\");"],
    bad := 3, size := 3, good := "7 0" },
  { name := "write_named_size", decls := [constCols],
    body := ["int[COLS] a;", "a[$I] = 7;", "println(\"{a[3]} {a[0]}\");"],
    bad := 4, size := 4, good := "7 0" },
  { name := "write_row",
    body := ["int[4][3] m;", "int[4] row = m[1];", "row[$I] = 7;", "println(\"{row[3]} {row[0]}\");"],
    bad := 4, size := 4, good := "7 0" } ]

/-- 多次元の配列への、定数の添字の読み書き（それぞれの次元の添字を、1つずつ範囲の外にする） -/
def gridProbes : List IndexProbe := [
  { name := "write_outer_4x3", body := ["int[4][3] m;", "m[$I][0] = 7;", "println(\"{m[2][0]} {m[0][0]}\");"],
    bad := 3, size := 3, good := "7 0" },
  { name := "write_inner_4x3", body := ["int[4][3] m;", "m[0][$I] = 7;", "println(\"{m[0][3]} {m[1][0]}\");"],
    bad := 4, size := 4, good := "7 0" },
  { name := "read_outer_4x3",
    body := ["int[4][3] m;", "m[2][1] = 7;", "int x = m[$I][1];", "println(\"{x} {m[2][1]}\");"],
    bad := 3, size := 3, good := "7 7" },
  { name := "read_inner_4x3",
    body := ["int[4][3] m;", "m[1][3] = 7;", "int x = m[1][$I];", "println(\"{x} {m[1][3]}\");"],
    bad := 4, size := 4, good := "7 7" },
  { name := "write_outer_2x3x5", body := ["int[2][3][5] c;", "c[$I][0][0] = 7;", "println(\"{c[4][0][0]} {c[0][0][0]}\");"],
    bad := 5, size := 5, good := "7 0" },
  { name := "write_middle_2x3x5", body := ["int[2][3][5] c;", "c[0][$I][0] = 7;", "println(\"{c[0][2][0]} {c[1][0][0]}\");"],
    bad := 3, size := 3, good := "7 0" },
  { name := "write_inner_2x3x5", body := ["int[2][3][5] c;", "c[0][0][$I] = 7;", "println(\"{c[0][0][1]} {c[0][1][0]}\");"],
    bad := 2, size := 2, good := "7 0" },
  { name := "sub_outer_4x3",
    body := ["int[4][3] m;", "m[2][0] = 7;", "int[4] row = m[$I];", "println(\"{row[0]} {row[3]}\");"],
    bad := 3, size := 3, good := "7 0" } ]

/-- 文の中の `$I` を、添字に置き換える -/
def withIndex (i : Nat) (ls : List String) : List String := ls.map (·.replace "$I" (toString i))

/-- 範囲の外の定数の添字を、コンパイラが拒否する（`diags` は、診断に含まれるはずの文字列） -/
def rejectIndexCase (p : IndexProbe) (diags : List String := indexDiags p.bad p.size) : ExecCase :=
  { name := s!"reject_index_{p.name}"
    decls := withIndex p.bad p.decls
    body := withIndex p.bad p.body
    expect := []
    ending := .reject diags }

/-- 同じプログラムの、範囲の中でいちばん大きい添字（コンパイルできて、動く） -/
def controlIndexCase (p : IndexProbe) : ExecCase :=
  { name := s!"control_index_{p.name}"
    decls := (withIndex (p.size - 1) p.decls).map (·.replace "reject_" "control_")
    body := (withIndex (p.size - 1) p.body).map (·.replace "reject_" "control_")
    expect := [.exact p.good "範囲の中の添字で読み書きした値"] }

/-- 形の合わない部分配列の取り出しと、形の合う取り出し -/
structure SubProbe where
  /-- 検査の名前に使う名前 -/
  name : String
  /-- 元の配列の型 -/
  source : String
  /-- 元の配列の、書く要素と、取り出す部分配列と、取り出した配列の読む要素 -/
  store : String
  pick : String
  read : String
  /-- 宣言に書く、合わない型と、取り出した配列の本当の型 -/
  wrong : String
  right : String
  deriving Inhabited

/-- 形の合わない部分配列の取り出し -/
def subProbes : List SubProbe := [
  -- チュートリアルの例（`int[2] bad = cube[2][1];`）
  { name := "row_shorter", source := "int[3][3][3]", store := "[2][1][0]", pick := "[2][1]", read := "[0]",
    wrong := "int[2]", right := "int[3]" },
  { name := "row_longer", source := "int[3][3][3]", store := "[2][1][0]", pick := "[2][1]", read := "[0]",
    wrong := "int[4]", right := "int[3]" },
  { name := "plane_swapped", source := "int[2][3][5]", store := "[4][2][0]", pick := "[4]", read := "[2][0]",
    wrong := "int[3][2]", right := "int[2][3]" },
  { name := "row_from_plane", source := "int[4][3]", store := "[2][0]", pick := "[2]", read := "[0]",
    wrong := "int[3]", right := "int[4]" } ]

/-- 部分配列を取り出すプログラム（`ty` は、宣言に書く型） -/
def subBody (p : SubProbe) (ty : String) : List String := [
  s!"{p.source} src;",
  s!"src{p.store} = 7;",
  s!"{ty} got = src{p.pick};",
  "println(\"{got" ++ p.read ++ "}\");" ]

/-- 形の合わない部分配列の取り出しを、コンパイラが拒否する -/
def rejectSubCase (p : SubProbe) : ExecCase :=
  { name := s!"reject_sub_{p.name}"
    body := subBody p p.wrong
    expect := []
    ending := .reject (mismatchDiags p.wrong p.right) }

/-- 同じプログラムの、形の合う取り出し（コンパイルできて、動く） -/
def controlSubCase (p : SubProbe) : ExecCase :=
  { name := s!"control_sub_{p.name}"
    body := subBody p p.right
    expect := [.exact "7" "形の合う宣言で取り出した配列の要素"] }

/-- 1次元の配列の、範囲の外の定数の添字を拒否する検査 -/
def rejectLineCases : List ExecCase := lineProbes.map fun p => rejectIndexCase p

/-- 多次元の配列の、範囲の外の定数の添字を拒否する検査 -/
def rejectGridCases : List ExecCase := gridProbes.map fun p => rejectIndexCase p plainDiags

/-- 形の合わない部分配列の取り出しを拒否する検査 -/
def rejectSubCases : List ExecCase := subProbes.map rejectSubCase

/-- 範囲の中の添字と、形の合う取り出しの検査 -/
def controlCases : List ExecCase :=
  (lineProbes ++ gridProbes).map controlIndexCase ++ subProbes.map controlSubCase

-- 拒否の検査は、単独のプログラムになる
#guard (rejectLineCases ++ rejectGridCases ++ rejectSubCases).all (·.alone)
#guard controlCases.all fun c => !c.alone
-- 範囲の外の添字は、その次元の大きさ以上である
#guard (lineProbes ++ gridProbes).all fun p => p.bad ≥ p.size
-- 拒否の検査と、対照の検査は、添字だけが違う
#guard (lineProbes ++ gridProbes).all fun p =>
  (rejectIndexCase p).body.length == (controlIndexCase p).body.length &&
  (rejectIndexCase p).body != (controlIndexCase p).body
-- 診断の例
#guard indexDiags 5 5 == ["error: ", " --> ", "Array index 5 is out of bounds for an array of size 5"]
#guard (rejectLineCases.head?.map (·.ending)) == some (.reject (indexDiags 5 5))
#guard rejectGridCases.all fun c => c.ending == .reject plainDiags
#guard (rejectSubCase (subProbes.getD 0 default)).body == [
  "int[3][3][3] src;", "src[2][1][0] = 7;", "int[2] got = src[2][1];", "println(\"{got[0]}\");" ]
#guard (rejectSubCase (subProbes.getD 0 default)).ending == .reject ["error: ", " --> ", "expected 'int[2]', got 'int[3]'"]

end CmVerify.Items.Cm.Mem02
