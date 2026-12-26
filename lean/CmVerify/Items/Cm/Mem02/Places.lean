import CmVerify.Items.Cm.Mem02.Code

/-!
# CM-MEM-02 の、配列を置く場所と、読み書きの検査

配列を置く場所（ローカル変数、`static` 変数、グローバル変数、構造体のフィールド、構造体の配列の要素のフィールド）ごとに、宣言と、配列を指す式を作り、次の検査を作る。

- `fill_`: 全ての添字の組へ、位置から決まる違う値を書き、全てを読む
- `poke_`: 1つの要素へ書き、書く前と後で、配列の全体を出力する（他の要素は変わらない）
- `reread_`: 1つの要素へ続けて2回書き、書くたびに、すぐ読む
- `zero_`: 初期化子の無い宣言の、全ての要素を読む（ゼロ値である）
- `len_`: `len()`、`size()`、`length()`、`dim()` の値と、部分配列のそれらの値

配列の前後には、別の変数（`long`）を置いて、配列への書き込みで値が変わらないことを確かめる。

- ローカル変数は、配列の宣言の前と後に、`long` の変数を宣言する
- 構造体のフィールドは、配列のフィールドの前と後に、`long` のフィールドを置く
- グローバル変数は、配列の宣言の前と後に、`long` のグローバル変数を宣言する
- 前後の変数は、配列へ書いた後で読む（`fill_` は、配列へ書く前にも1回読む）
-/

namespace CmVerify.Items.Cm.Mem02

open CmVerify.Gen
open CmVerify.Spec

/-- 配列を置く場所 -/
inductive Spot where
  /-- ローカル変数 -/
  | local
  /-- 関数の中の `static` 変数 -/
  | static
  /-- グローバル変数 -/
  | global
  /-- ローカル変数の構造体のフィールド -/
  | field
  /-- 構造体の配列（ローカル変数）の要素のフィールド -/
  | member
  deriving Repr, BEq, Inhabited

namespace Spot

/-- 検査の名前に使う名前 -/
def tag : Spot → String
  | .local => "local"
  | .static => "static"
  | .global => "global"
  | .field => "field"
  | .member => "member"

/-- 全ての場所 -/
def all : List Spot := [.local, .static, .global, .field, .member]

end Spot

/-- 場所に置いた配列 -/
structure Place where
  /-- トップレベルの宣言 -/
  decls : List String
  /-- 検査の本体の先頭に置く文 -/
  setup : List String
  /-- 配列を指す式 -/
  path : String
  /-- 配列の前後に置いた変数を指す式（置かない場所は、無い） -/
  guards : Option (String × String)
  /-- 最初の中身（初期化子の無い宣言はゼロ値、グローバル変数は初期化子の値） -/
  initial : Grid (Option Nat)
  deriving Inhabited

/-- 配列のフィールドを持つ構造体の名前 -/
def holderName (e : Elem) (sh : Shape) : String := s!"Hold{e.tag.capitalize}{sh.camel}"

/-- 配列のフィールドを持つ構造体の宣言（配列の前後に、`long` のフィールドを置く） -/
def holderDecl (e : Elem) (sh : Shape) : String :=
  "\n".intercalate [
    s!"struct {holderName e sh} \{",
    "    long before;",
    s!"    {arrayTy e sh} cells;",
    "    long after;",
    "}" ]

/-- グローバル変数の初期化子に入れる値の、番号のずらし方 -/
def globalShift : Nat := 40

/-- 場所 `spot` に、要素の型 `e`、形 `sh` の配列を置く（`uniq` は、グローバル変数の名前に使う、検査ごとに違う名前） -/
def place (spot : Spot) (e : Elem) (sh : Shape) (uniq : String) : Place :=
  match spot with
  | .local =>
    { decls := e.decls ++ sh.decls
      setup := [
        s!"long before = {beforeValue} as long;",
        s!"{arrayTy e sh} a;",
        s!"long after = {afterValue} as long;" ]
      path := "a"
      guards := some ("before", "after")
      initial := zeroed sh }
  | .static =>
    { decls := e.decls ++ sh.decls
      setup := [s!"static {arrayTy e sh} a;"]
      path := "a"
      guards := none
      initial := zeroed sh }
  | .global =>
    let g := filled e sh globalShift
    { decls := e.decls ++ sh.decls ++ [
        s!"long g_before_{uniq} = {beforeValue} as long;",
        s!"{arrayTy e sh} g_{uniq} = {fullLiteral e sh g};",
        s!"long g_after_{uniq} = {afterValue} as long;" ]
      setup := []
      path := s!"g_{uniq}"
      guards := some (s!"g_before_{uniq}", s!"g_after_{uniq}")
      initial := g }
  | .field =>
    { decls := e.decls ++ sh.decls ++ [holderDecl e sh]
      setup := [
        s!"{holderName e sh} h;",
        s!"h.before = {beforeValue} as long;",
        s!"h.after = {afterValue} as long;" ]
      path := "h.cells"
      guards := some ("h.before", "h.after")
      initial := zeroed sh }
  | .member =>
    { decls := e.decls ++ sh.decls ++ [holderDecl e sh]
      setup := [
        s!"{holderName e sh}[3] hs;",
        s!"hs[1].before = {beforeValue} as long;",
        s!"hs[1].after = {afterValue} as long;" ]
      path := "hs[1].cells"
      guards := some ("hs[1].before", "hs[1].after")
      initial := zeroed sh }

/-- 前後に置いた変数を出力する文 -/
def guardShow (p : Place) : List String :=
  match p.guards with
  | some (b, a) => [printAll [b, a]]
  | none => []

/-- 前後に置いた変数の値の行 -/
def guardExpect (p : Place) (what : String) : List Line :=
  match p.guards with
  | some _ => [guardLine what]
  | none => []

/-- 全ての要素へ書く文と、全ての要素を出力する文の書き方 -/
inductive Style where
  /-- ループの変数の添字で書き、ループの変数の添字で読む -/
  | loop
  /-- 定数の添字で書き、定数の添字で読む -/
  | const
  /-- 式の添字で書き、ループの変数の添字で読む -/
  | expr
  /-- ループの変数の添字で書き、定数の添字で読む -/
  | loopConst
  /-- 定数の添字で書き、ループの変数の添字で読む -/
  | constLoop
  deriving Repr, BEq, Inhabited

namespace Style

/-- 検査の名前に使う名前 -/
def tag : Style → String
  | .loop => "loop"
  | .const => "const"
  | .expr => "expr"
  | .loopConst => "loop_const"
  | .constLoop => "const_loop"

/-- 全ての要素へ書く文 -/
def fill (s : Style) (e : Elem) (sh : Shape) (path : String) (shift : Nat := 0) : List String :=
  match s with
  | .loop | .loopConst => fillLoop "w" e sh path shift
  | .const | .constLoop => fillConst e sh path shift
  | .expr => fillExpr "w" e sh path shift

/-- 全ての要素を出力する文（`label` は、ループの変数の名前に使う） -/
def dump (s : Style) (label : String) (e : Elem) (sh : Shape) (path : String) : List String :=
  match s with
  | .loop | .expr | .constLoop => dumpLoop label e sh path
  | .const | .loopConst => dumpConst e sh path

end Style

/-- 検査の名前の、場所から後ろの部分 -/
def caseTail (spot : Spot) (e : Elem) (sh : Shape) : String := s!"{spot.tag}_{e.tag}_{sh.tag}"

/-- 全ての添字の組へ、位置から決まる違う値を書き、全てを読む -/
def fillCase (spot : Spot) (style : Style) (e : Elem) (sh : Shape) : ExecCase :=
  let name := s!"fill_{style.tag}_{caseTail spot e sh}"
  let p := place spot e sh name
  { name
    imports := ["std::io::print"]
    decls := p.decls
    body := p.setup ++ guardShow p ++ style.fill e sh p.path ++ style.dump "r" e sh p.path ++ guardShow p
    expect :=
      guardExpect p "書く前の、前後に置いた変数" ++
      dumpLines e (filled e sh) "全ての要素へ書いた後の配列" ++
      guardExpect p "書いた後の、前後に置いた変数" }

/-- 添字の書き方 -/
inductive IndexForm where
  /-- 定数 -/
  | lit
  /-- 値を入れた `int` の変数 -/
  | var
  deriving Repr, BEq, Inhabited

namespace IndexForm

/-- 検査の名前に使う名前 -/
def tag : IndexForm → String
  | .lit => "lit"
  | .var => "var"

/-- 添字に使う変数を宣言する文 -/
def setup (f : IndexForm) (label : String) (idx : List Nat) : List String :=
  match f with
  | .lit => []
  | .var => idx.zipIdx.map fun (i, k) => s!"int {label}{k} = {i};"

/-- 添字の式の並び -/
def exprs (f : IndexForm) (label : String) (idx : List Nat) : List String :=
  match f with
  | .lit => idx.map toString
  | .var => (List.range idx.length).map fun k => s!"{label}{k}"

end IndexForm

/-- 番号 `old` の値と違う表記になる、`start` 以降で最初の番号 -/
def otherCode (e : Elem) (old : Option Nat) (start : Nat) : Nat :=
  ((List.range 50).map (start + ·)).find? (fun k => e.shown (some (codeAt e k)) != e.shown old)
    |>.map (codeAt e ·) |>.getD (codeAt e start)

/-- 1つの要素へ書き、書く前と後で、配列の全体を出力する -/
def pokeCase (spot : Spot) (form : IndexForm) (e : Elem) (sh : Shape) (idx : List Nat) : ExecCase :=
  let name := s!"poke_{form.tag}_{caseTail spot e sh}_at_{indexTag idx}"
  let p := place spot e sh name
  let g0 := filled e sh
  let k := otherCode e (g0.get? idx |>.getD none) (sh.count + 6)
  let g1 := (g0.set? idx (some k)).getD g0
  { name
    imports := ["std::io::print"]
    decls := p.decls
    body := p.setup ++ fillLoop "w" e sh p.path ++ dumpLoop "r" e sh p.path ++
      form.setup "p" idx ++
      [s!"{access p.path (form.exprs "p" idx)} = {e.gen (toString k)};"] ++
      dumpLoop "s" e sh p.path ++ guardShow p
    expect :=
      dumpLines e g0 "書く前の配列" ++ dumpLines e g1 "1つの要素へ書いた後の配列" ++
      guardExpect p "前後に置いた変数" }

/-- 1つの要素へ続けて2回書き、書くたびに、すぐ読む -/
def rereadCase (spot : Spot) (form : IndexForm) (e : Elem) (sh : Shape) (idx : List Nat) : ExecCase :=
  let name := s!"reread_{form.tag}_{caseTail spot e sh}_at_{indexTag idx}"
  let p := place spot e sh name
  let g0 := filled e sh
  let k1 := otherCode e (g0.get? idx |>.getD none) (sh.count + 6)
  let k2 := otherCode e (some k1) (sh.count + 9)
  let g2 := (g0.set? idx (some k2)).getD g0
  let target := access p.path (form.exprs "p" idx)
  { name
    imports := ["std::io::print"]
    decls := p.decls
    body := p.setup ++ fillLoop "w" e sh p.path ++ form.setup "p" idx ++ [
      s!"{target} = {e.gen (toString k1)};",
      s!"{e.ty} first = {target};",
      s!"{target} = {e.gen (toString k2)};",
      s!"{e.ty} second = {target};",
      printLine (e.render "first" ++ " " ++ e.render "second") ] ++
      dumpLoop "r" e sh p.path
    expect :=
      [.exact s!"{e.shown (some k1)} {e.shown (some k2)}" "書いた直後に読んだ2つの値"] ++
      dumpLines e g2 "2回書いた後の配列" }

/-- 初期化子の無い宣言の、全ての要素を読む -/
def zeroCase (spot : Spot) (e : Elem) (sh : Shape) : ExecCase :=
  let name := s!"zero_{caseTail spot e sh}"
  let p := place spot e sh name
  { name
    imports := ["std::io::print"]
    decls := p.decls
    body := p.setup ++ dumpLoop "r" e sh p.path ++ guardShow p
    expect := dumpLines e p.initial "初期化子の無い宣言の配列" ++ guardExpect p "前後に置いた変数" }

/-- 式 `x` の `len()`、`size()`、`length()`、`dim()` -/
def lenExprs (x : String) : List String := [s!"{x}.len()", s!"{x}.size()", s!"{x}.length()", s!"{x}.dim()"]

/-- 配列 `g` の `len()`、`size()`、`length()`、`dim()` の値 -/
def lenValues (g : Grid (Option Nat)) : List Nat := [g.len, g.len, g.len, g.dim]

/-- 配列と、外側から添字 `0` で取り出した部分配列の、長さと次元数を出力する文（部分配列ごとに1行） -/
def lenShow (sh : Shape) (path : String) : List String :=
  (List.range sh.rank).map fun k => printAll (lenExprs (access path (List.replicate k "0")))

/-- 配列と、その部分配列の、長さと次元数の行 -/
def lenExpect (g : Grid (Option Nat)) : List Line :=
  (List.range g.dim).map fun k =>
    let s := if k == 0 then some g else g.sub? (List.replicate k 0)
    .exact (" ".intercalate (((s.map lenValues).getD []).map toString))
      (if k == 0 then "配列の長さと次元数" else s!"添字を {k} 個付けた部分配列の長さと次元数")

/-- `len()`、`size()`、`length()`、`dim()` の値 -/
def lenCase (spot : Spot) (e : Elem) (sh : Shape) : ExecCase :=
  let name := s!"len_{caseTail spot e sh}"
  let p := place spot e sh name
  { name
    decls := p.decls
    body := p.setup ++ lenShow sh p.path
    expect := lenExpect p.initial }

-- 場所ごとの宣言の例
#guard (place .local .int (Shape.plain [4, 3]) "x").setup == [
  "long before = 72623859790382856 as long;", "int[4][3] a;", "long after = 1230066625199609624 as long;" ]
#guard holderDecl .long (Shape.plain [2, 3, 5]) ==
  "struct HoldLong2x3x5 {\n    long before;\n    long[2][3][5] cells;\n    long after;\n}"
#guard (place .global .bool (Shape.plain [2, 2]) "x").decls.getLast? == some "long g_after_x = 1230066625199609624 as long;"
#guard (place .global .utiny (Shape.plain [2, 2]) "x").decls.contains "utiny[2][2] g_x = [[83, 85], [87, 89]];"
-- 1つの要素へ書く検査は、書く前と違う値を書く
#guard Elem.all.all fun e =>
  let sh := Shape.plain [4, 3]
  (Grid.indices sh.sizes).all fun idx =>
    let old := (filled e sh).get? idx |>.getD none
    e.shown (some (otherCode e old (sh.count + 6))) != e.shown old
-- 続けて2回書く検査は、2回とも違う値を書く
#guard Elem.all.all fun e =>
  let sh := Shape.plain [4, 3]
  let old := (filled e sh).get? [1, 2] |>.getD none
  let k1 := otherCode e old (sh.count + 6)
  e.shown (some (otherCode e (some k1) (sh.count + 9))) != e.shown (some k1)
-- 長さと次元数の例（`int[2][3][5]` は、外側から5個、3個、2個）
#guard (lenExpect (zeroed (Shape.plain [2, 3, 5]))).map (·.text) == ["5 5 5 3", "3 3 3 2", "2 2 2 1"]
#guard lenShow (Shape.plain [4, 3]) "a" == [
  "println(\"{a.len()} {a.size()} {a.length()} {a.dim()}\");",
  "println(\"{a[0].len()} {a[0].size()} {a[0].length()} {a[0].dim()}\");" ]

end CmVerify.Items.Cm.Mem02
