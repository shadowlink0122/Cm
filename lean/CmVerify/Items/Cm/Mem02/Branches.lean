import CmVerify.Item

/-!
# CM-MEM-02 のうち、三項演算子と式形式の `match` の枝に書いた配列リテラルの検査

枝に書いた配列リテラルが、枝の外に書いたときと同じ配列になることを確かめる。

根拠は次のとおりである。

- `docs/tutorials/ja/basics/arrays.md` の「基本的な使い方」と「要素の型検査」（リテラルの要素は、宣言した要素の型の値になり、省いた末尾の要素は `0` になる）
- `docs/tutorials/ja/basics/variables.md` のグローバル変数の初期化子（条件が定数の三項演算子で、配列を選べる）
- `docs/design/CANONICAL_SPEC.md` の10.3節（受理した変換を、変換しないまま通さない）

検査の名前は `branch_<ternary|match>_<場所>_<要素の型>_<選ぶ枝>` である。
枝のリテラルの要素が配列の要素より少ない形と、構造体の名前を書かない形は、枝での扱いを文書が決めていないので、名前を `undecided_branch_` で始め、コンパイルエラーでも合格にする。
どの検査も、配列の前後に宣言した変数が変わらないことも確かめる。
-/

namespace CmVerify.Items.Cm.Mem02

/-- 枝に書く配列リテラルの対 -/
structure Halves where
  name : String
  /-- 配列の型の、要素と大きさ -/
  elem : String
  dims : String := "[3]"
  /-- 2つの枝のリテラルと、その要素を並べた文字列 -/
  one : String × String
  two : String × String
  /-- 配列 `a` の要素を並べた文字列の式 -/
  shown : String := "\"{a[0]} {a[1]} {a[2]}\""
  decls : List String := []
  /-- 枝での扱いを、文書が決めているか -/
  decided : Bool := true

/-- 全ての場所で確かめる対（要素が `int` のリテラルから、そのままの型で作るものと、広げるもの） -/
def mainHalves : List Halves := [
  { name := "int", elem := "int", one := ("[1, 2, 3]", "1 2 3"), two := ("[4, 5, 6]", "4 5 6") },
  { name := "long", elem := "long", one := ("[1, 2, 3]", "1 2 3"), two := ("[4, 5, 6]", "4 5 6") } ]

/-- ローカル変数の宣言だけで確かめる対 -/
def otherHalves : List Halves :=
  let whole := fun (t : String) => { name := t, elem := t, one := ("[1, 2, 3]", "1 2 3"), two := ("[4, 5, 6]", "4 5 6") : Halves }
  let square := "\"{a[0][0]} {a[0][1]} {a[1][0]} {a[1][1]}\""
  [whole "tiny", whole "utiny", whole "short", whole "ushort", whole "uint", whole "ulong", whole "isize", whole "usize",
    { name := "double", elem := "double", one := ("[1.5, 2.5, 3.5]", "1.5 2.5 3.5"), two := ("[4.5, 5.5, 6.5]", "4.5 5.5 6.5") },
    { name := "float", elem := "float", one := ("[1.5, 2.5, 3.5]", "1.5 2.5 3.5"), two := ("[4.5, 5.5, 6.5]", "4.5 5.5 6.5") },
    { name := "double_whole", elem := "double", one := ("[1, 2, 3]", "1 2 3"), two := ("[4, 5, 6]", "4 5 6") },
    { name := "long_typed", elem := "long", one := ("[1 as long, 2, 3]", "1 2 3"), two := ("[4 as long, 5, 6]", "4 5 6") },
    { name := "long_wide", elem := "long", one := ("[9000000001, 2, 3]", "9000000001 2 3"), two := ("[9000000004, 5, 6]", "9000000004 5 6") },
    { name := "bool", elem := "bool", one := ("[true, false, true]", "true false true"), two := ("[false, true, true]", "false true true") },
    { name := "char", elem := "char", one := ("['a', 'b', 'c']", "a b c"), two := ("['x', 'y', 'z']", "x y z") },
    { name := "string", elem := "string", one := ("[\"a\", \"b\", \"c\"]", "a b c"), two := ("[\"x\", \"y\", \"z\"]", "x y z") },
    { name := "struct", elem := "Spot", one := ("[Spot{at: 1}, Spot{at: 2}, Spot{at: 3}]", "1 2 3"), two := ("[Spot{at: 4}, Spot{at: 5}, Spot{at: 6}]", "4 5 6")
      shown := "\"{a[0].at} {a[1].at} {a[2].at}\"", decls := ["struct Spot { int at; }"] },
    { name := "struct_unnamed", elem := "Spot", one := ("[{at: 1}, {at: 2}, {at: 3}]", "1 2 3"), two := ("[{at: 4}, {at: 5}, {at: 6}]", "4 5 6")
      shown := "\"{a[0].at} {a[1].at} {a[2].at}\"", decls := ["struct Spot { int at; }"], decided := false },
    { name := "partial", elem := "int", one := ("[1, 2]", "1 2 0"), two := ("[4, 5]", "4 5 0"), decided := false },
    { name := "partial_first", elem := "int", one := ("[1, 2]", "1 2 0"), two := ("[4, 5, 6]", "4 5 6"), decided := false },
    { name := "partial_second", elem := "int", one := ("[1, 2, 3]", "1 2 3"), two := ("[4, 5]", "4 5 0"), decided := false },
    { name := "rows", elem := "int", dims := "[2][2]", one := ("[[1, 2], [3, 4]]", "1 2 3 4"), two := ("[[5, 6], [7, 8]]", "5 6 7 8"), shown := square },
    { name := "rows_long", elem := "long", dims := "[2][2]", one := ("[[1, 2], [3, 4]]", "1 2 3 4"), two := ("[[5, 6], [7, 8]]", "5 6 7 8"), shown := square } ]

/-- 枝を選ぶ式を書く場所。`#A` は配列の型、`#E` は式、`#C` は配列の空の値、`#N` は検査ごとに違う名前の部分、`#S` は配列 `a` を文字列にする式 -/
structure HalfPlace where
  name : String
  decls : List String := []
  body : List String

def halfPlaces : List HalfPlace :=
  let kept := "struct Kept#N { int left; #A items; int right; }"
  let say := "println(show#N(a));"
  [ { name := "local", body := ["int before = 1111;", "#A a = #E;", "int after = 2222;", say, "println(\"{before} {after}\");"] },
    { name := "assign", body := ["int before = 1111;", "#A a;", "int after = 2222;", "a = #E;", say, "println(\"{before} {after}\");"] },
    { name := "argument", body := ["int before = 1111;", "println(show#N(#E));", "println(\"{before} 2222\");"] },
    { name := "method", decls := ["struct Tool#N { int k; }", "impl Tool#N {\n    string take(#A a) { return show#N(a); }\n}"], body := ["Tool#N t = Tool#N{k: 1111};", "println(t.take(#E));", "println(\"{t.k} 2222\");"] },
    { name := "return", decls := ["#A make#N(int k) { return #E; }"], body := ["int before = 1111;", "#A a = make#N(k);", "int after = 2222;", say, "println(\"{before} {after}\");"] },
    { name := "field", decls := [kept], body := ["Kept#N h = Kept#N{left: 1111, items: #E, right: 2222};", "println(show#N(h.items));", "println(\"{h.left} {h.right}\");"] },
    { name := "field_assign", decls := [kept], body := ["Kept#N h = Kept#N{left: 1111, right: 2222};", "h.items = #E;", "println(show#N(h.items));", "println(\"{h.left} {h.right}\");"] } ]

/-- 選ぶ式（`k` が `1` のとき、先頭の枝を選ぶ） -/
def halfExpr (kind : String) (h : Halves) : String :=
  if kind == "ternary" then s!"k == 1 ? {h.one.1} : {h.two.1}" else s!"match (k) \{ 1 => {h.one.1}, _ => {h.two.1} }"

/-- 名前と終わり方（文書が決めていない形は、コンパイルエラーでもよい） -/
def Halves.settle (h : Halves) (id : String) (c : ExecCase) : ExecCase :=
  if h.decided then { c with name := "branch" ++ id } else { c with name := "undecided_branch" ++ id, ending := .rejectOr ["error: ", " --> "] }

def halfCase (kind : String) (p : HalfPlace) (h : Halves) (k : Nat) : ExecCase :=
  let id := s!"_{kind}_{p.name}_{h.name}_{k}"
  let array := h.elem ++ h.dims
  let fill := fun (t : String) => ((t.replace "#A" array).replace "#E" (halfExpr kind h)).replace "#N" id
  h.settle id { name := "", decls := h.decls ++ [s!"string show{id}({array} a) \{ return {h.shown}; }"] ++ p.decls.map fill, body := s!"int k = {k};" :: p.body.map fill
                expect := [.exact (if k == 1 then h.one.2 else h.two.2) "選んだ枝の要素", .exact "1111 2222" "前後の変数"] }

/-- グローバル変数の初期化子（条件は定数） -/
def halfGlobal (h : Halves) (k : Nat) : ExecCase :=
  let id := s!"_ternary_global_{h.name}_{k}"
  let array := h.elem ++ h.dims
  h.settle id { name := "", decls := h.decls ++ [s!"string show{id}({array} a) \{ return {h.shown}; }", s!"int g_before{id} = 1111;", s!"{array} g_a{id} = {if k == 1 then "true" else "false"} ? {h.one.1} : {h.two.1};", s!"int g_after{id} = 2222;"]
                body := ["println(show" ++ id ++ "(g_a" ++ id ++ "));", "println(\"{g_before" ++ id ++ "} {g_after" ++ id ++ "}\");"]
                expect := [.exact (if k == 1 then h.one.2 else h.two.2) "選んだ枝の要素", .exact "1111 2222" "前後の変数"] }

/-- まとまりは、場所と要素の型ごとに分ける -/
def halfBatches : List Batch :=
  let each := fun (ps : List HalfPlace) (hs : List Halves) => ps.flatMap fun p => hs.map fun h => { name := s!"branch-{p.name}-{h.name}", cases := ["ternary", "match"].flatMap fun kind => [1, 2].map fun k => halfCase kind p h k : Batch }
  each halfPlaces mainHalves ++ each (halfPlaces.take 1) otherHalves ++ (mainHalves ++ otherHalves).map fun h => { name := s!"branch-global-{h.name}", cases := [1, 2].map fun k => halfGlobal h k }

def halfCases : List ExecCase := halfBatches.flatMap (·.cases)

end CmVerify.Items.Cm.Mem02
