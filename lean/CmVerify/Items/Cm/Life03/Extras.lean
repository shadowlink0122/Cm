import CmVerify.Items.Cm.Life03.Places

/-!
# `CM-LIFE-03` の、場所の一覧に無い複製

`clone()`、ジェネリック関数の中での書き換え、同じ値の実引数、文字列の連結と、複合代入を確かめる。
-/

namespace CmVerify.Items.Cm.Life03

open CmVerify.Gen
open CmVerify.Gen.Zero (Kind note spaced twice fn)
open CmVerify.Spec.Copy (Value Op)

/-- 文、文の後の操作、文が読む変数の番号の並び -/
structure Part where
  lines : List String
  ops : List Op := []
  reads : List Nat := []

/-- 文と操作の組を並べた検査 -/
def scripted (name what : String) (k : Kind) (decls : List String) (parts : List Part) : ExecCase := Id.run do
  let mut state : Spec.Copy.State := {}
  let mut lines := []
  let mut texts := []
  for p in parts do
    state := Spec.Copy.run state p.ops
    lines := lines ++ p.lines
    texts := texts ++ p.reads.map fun i => show_ (Spec.Copy.read state i)
  return twice s!"{name}_{k.tag}" (declsFor k (k.helpers ++ decls) lines) lines (spaced texts) what

/-! ## `clone()` -/

/-- `clone()` を自動で実装した構造体 -/
def cloners : List Subject :=
  let new (tag type : String) (decls : List String) (source : String) (view : List String) : Kind :=
    { tag, type, family := .aggregate, ty := .slice, decls, source, value := .null, view }
  let push (code : String) (path : List Nat) (v : Value) : Change := { code, path, value := v, push := true }
  let mix (n : Int) (s : String) (cells : List Int) (b : Value) : Value := .struct [num n, txt s, ints cells, b]
  let shelf (items : List Int) (names : List String) (rest : List Value) : Value := .struct ([.elems (items.map num), .elems (names.map txt)] ++ rest)
  let shelfView (last : String) : List String := ["string s = \"(<\";", "for (int i = 0; i < v.items.len(); i++) { if (i > 0) { s = s + \" \"; } s = s + \"{v.items[i]}\"; }", "s = s + \"> <\";",
    "for (int i = 0; i < v.names.len(); i++) { if (i > 0) { s = s + \" \"; } s = s + \"{v.names[i].len()}:\" + v.names[i]; }", s!"return s + \"{last}\";"]
  [ { kind := new "dot" "Dot" ["#[derive(Clone)]\nstruct Dot { int x; long y; }"] "Dot { x: 1, y: 5000000002 }" ["return \"({v.x} {v.y})\";"], first := .struct [num 1, num 5000000002]
      steps := [(true, part "@.x = 90;" [0] (num 90)), (false, part "@.y = 91 as long;" [1] (num 91)), (false, all "Dot { x: 3, y: 4 }" (pt 3 4)), (true, all "Dot { x: 5, y: 6 }" (pt 5 6))] },
    { kind := new "mix" "Mix" ["#[derive(Clone)]\nstruct Spot { int x; int y; }", "#[derive(Clone)]\nstruct Mix { int n; string s; int[3] cells; Spot at; }"] s!"Mix \{ n: 1, s: \"m\", cells: [2, 3, 4], at: Spot \{ x: 5, y: 6 } }"
        ["return \"({v.n} {v.s.len()}:{v.s} <{v.cells[0]} {v.cells[1]} {v.cells[2]}> ({v.at.x} {v.at.y}))\";"], first := mix 1 "m" [2, 3, 4] (pt 5 6)
      steps := [(true, part "@.cells[1] = 90;" [2, 1] (num 90)), (false, part "@.at.y = 91;" [3, 1] (num 91)), (true, part "@.s = \"zz\";" [1] (txt "zz")), (false, part "@.cells = [7, 8, 9];" [2] (ints [7, 8, 9]))] },
    { kind := new "shelf" "Shelf" ["#[derive(Clone)]\nstruct Shelf { int[] items; string[] names; }"] "Shelf { items: [5, 6], names: [\"a\", \"bc\"] }" (shelfView ">)"), first := shelf [5, 6] ["a", "bc"] []
      steps := [(true, part "@.items[0] = 90;" [0, 0] (num 90)), (false, push "@.items.push(91);" [0] (num 91)), (false, part "@.names[1] = \"q\";" [1, 1] (txt "q")), (true, push "@.names.push(\"new\");" [1] (txt "new")),
        (true, part "@.items = [1];" [0] (.elems [num 1])), (false, part "@.names = [];" [1] (.elems []))] },
    -- スライスでないフィールドを持つもの
    { kind := new "ledger" "Ledger" ["#[derive(Clone)]\nstruct Ledger { int[] items; string[] names; int n; }"] "Ledger { items: [5, 6], names: [\"a\", \"bc\"], n: 7 }" (shelfView "> {v.n})"), first := shelf [5, 6] ["a", "bc"] [num 7]
      steps := [(true, part "@.items[0] = 90;" [0, 0] (num 90)), (false, part "@.n = 91;" [2] (num 91))] } ]

/-- `clone()` で複製する場所 -/
def clones : List Place :=
  let most (k : Kind) : Bool := k.tag != "ledger"
  [
  { name := "clone_init", what := "`clone()` で初期化した変数の値", clone := true, copy := fun k i => ([s!"{k.type} b{i} = a.clone();"], [s!"b{i}"]) },
  { name := "clone_assign", what := "`clone()` の戻り値を代入した変数の値", allow := most, clone := true, copy := fun k i => ([filled k s!"b{i}", s!"b{i} = a.clone();"], [s!"b{i}"]) },
  { name := "clone_field", what := "`clone()` の戻り値をフィールドに入れた値", allow := most, clone := true, decls := fun k => [boxDecl k], copy := fun k i => ([s!"{boxName k} b{i} = {boxOf k "a.clone()"};"], [s!"b{i}.v"]) },
  { name := "clone_push", what := "`clone()` の戻り値を `push` した値", allow := most, clone := true, setup := fun k => [s!"{k.type} a = {k.source};", s!"{k.type}[] xs = [];"], copy := fun _ i => (["xs.push(a.clone());"], [s!"xs[{i}]"]) },
  { name := "clone_param", what := "`clone()` の戻り値を、仮引数と戻り値で複製した値", allow := most, clone := true, decls := fun k => [echo k], copy := fun k i => ([s!"{k.type} b{i} = {echoName k}(a.clone());"], [s!"b{i}"]) },
  { name := "clone_twice", what := "`clone()` で複製した値を、もう一度 `clone()` で複製した値", allow := most, clone := true
    copy := fun k i => ([s!"{k.type} c{i} = a.clone();", s!"{k.type} b{i} = c{i}.clone();"], [s!"b{i}", s!"c{i}"]) } ]

/-! ## 関数の中での書き換え -/

/-- 全体を書く、番号 `i` の値 -/
def wholeOf (s : Subject) (i : Nat) : String × Value :=
  let c := (((s.steps.map (·.2)).filter fun c => c.path.isEmpty).getD i default)
  (((c.code.dropEnd 1).toString.drop 4).toString, c.value)

/-- ジェネリック関数の中で、仮引数とポインタの指す先を書き換えて、古い値を返す -/
def genericCases (s : Subject) : List ExecCase :=
  let k := s.kind
  let (other, value) := wholeOf s 0
  let two := [{ lines := [s!"{k.type} a = {k.source};", s!"{k.type} w = {other};"], ops := [.make s.first, .make value] : Part }]
  let reads (vs : List String) := vs.map fun v => note k v
  [ scripted "generic_param" "ジェネリック関数の中で、別の値を代入した仮引数と、呼び出した側の変数の値" k ["<T> T swap_in(T v, T w) {\n    T old = v;\n    v = w;\n    w = old;\n    return v;\n}"]
      (two ++ [{ lines := [s!"{k.type} b = swap_in(a, w);"] ++ reads ["a", "w", "b"], ops := [.copy 1], reads := [0, 1, 2] }]),
    scripted "generic_replace" "ポインタの指す先を書き換えるジェネリック関数が返した、古い値" k ["<T> T replace(T* p, T w) {\n    T old = *p;\n    *p = w;\n    return old;\n}"]
      (two ++ [{ lines := [s!"{k.type} b = replace(&a, w);"] ++ reads ["a", "w", "b"], ops := [.copy 0, .assign 0 1], reads := [0, 1, 2] },
        { lines := [s!"{k.type} c = replace(&w, b);"] ++ reads ["a", "w", "b", "c"], ops := [.copy 1, .assign 1 2], reads := [0, 1, 2, 3] }]),
    scripted "generic_swap" "2つのポインタの指す先を入れ替えるジェネリック関数の後の値" k ["<T> void exchange(T* p, T* q) {\n    T old = *p;\n    *p = *q;\n    *q = old;\n}"]
      (two ++ [{ lines := ["exchange(&a, &w);"] ++ reads ["a", "w"], ops := [.copy 0, .assign 0 1, .assign 1 2], reads := [0, 1] },
        { lines := ["exchange(&a, &a);"] ++ reads ["a", "w"], reads := [0, 1] }]) ]

/-- 同じ変数を2つの仮引数へ渡して、片方だけを書き換える -/
def pairCase (s : Subject) : ExecCase :=
  let k := s.kind
  let c := ((s.steps.filter (·.1)).map (·.2)).headD default
  let n := s!"both_{k.tag}"
  scripted "param_both" "同じ変数を渡した2つの仮引数の、片方を書き換えた後の値" k
    [fn s!"string {n}({k.type} v, {k.type} w)" ["string r = \"\";", c.on "v", note k "v", note k "w", "return r;"]]
    [{ lines := [s!"{k.type} a = {k.source};"], ops := [.make s.first] },
      { lines := [s!"r = r + {n}(a, a);", note k "a"], ops := [.copy 0, .copy 0, c.op 1], reads := [1, 2, 0] },
      { lines := [s!"r = r + {n}(a, a);"], ops := [.copy 0, .copy 0, c.op 3], reads := [3, 4] }]

/-! ## 文字列と複合代入 -/

/-- 本体と、期待する出力をそのまま書く検査 -/
def plainCase (name what : String) (decls lines : List String) (expect : String) : ExecCase := twice name decls lines expect what

/-- 文字列の連結は、元の文字列を変えない -/
def stringCases : List ExecCase := [
  plainCase "string_append" "`+=` で足した文字列と、足す前に複製した文字列" [] ["string a = \"ab\";", "string b = a;", "a += \"cd\";", "string c = a;", "b += \"-\";", "c += a;", "r = a + \"|\" + b + \"|\" + c;"] "abcd|ab-|abcdabcd",
  plainCase "string_plus" "`+` で作った文字列と、元の文字列" [] ["string a = \"ab\";", "string b = a + a;", "string c = b;", "a = a + b;", "b = \"\";", "r = a + \"|\" + b + \"|\" + c;"] "ababab||abab",
  plainCase "string_loop" "反復ごとに複製した、伸びていく文字列" [] ["string[] keep = [];", "string s = \"\";", "for (int i = 0; i < 5; i++) {", "    s += \"{i}\";", "    keep.push(s);", "}", "for (int i = 0; i < 5; i++) {", "    r = r + keep[i] + \" \";", "}"]
    "0 01 012 0123 01234 ",
  plainCase "string_param" "仮引数へ足した文字列と、呼び出した側の文字列" ["string grow(string v) {\n    v += \"!\";\n    v = v + v;\n    return v;\n}"] ["string a = \"hi\";", "string b = grow(a);", "string c = grow(b);", "r = a + \"|\" + b + \"|\" + c;"] "hi|hi!hi!|hi!hi!!hi!hi!!",
  plainCase "string_field" "構造体の複製の、文字列のフィールドへ足した値" ["struct Tag { string name; int n; }"] ["Tag a = Tag { name: \"t\", n: 1 };", "Tag b = a;", "b.name += \"u\";", "Tag c = b;", "a.name = a.name + b.name;", "b.name = \"\";", "r = a.name + \"|\" + b.name + \"|\" + c.name;"] "ttu||tu" ]

/-- 複合代入と増減の右辺で読んだ値は、後の書き換えの影響を受けない -/
def compoundCases : List ExecCase :=
  let one (t : String) : ExecCase := plainCase s!"compound_{t}" "複合代入と増減の右辺から作った値" ["struct Pack_c { int n; int m; }"]
    [s!"{t} a = 5;", s!"{t} b = a;", s!"{t} two = 2;", "b += a;", s!"{t} c = b;", "a *= two;", "b -= a;", s!"{t} d = a++;", s!"{t} e = ++a;", "c += c;", "r = \"{a} {b} {c} {d} {e}\";"] "12 0 20 10 12"
  ["tiny", "utiny", "short", "uint", "int", "long", "ulong"].map one

/-- 文書の例 -/
def exampleCases : List ExecCase := [
  -- `functions.md` の「値渡し」と「ポインタ渡し」
  plainCase "example_increment" "値渡しの関数と、ポインタ渡しの関数を呼び出した後の値" ["void increment(int n) {\n    n++;\n}", "void increment_at(int* n) {\n    (*n)++;\n}"]
    ["int x = 10;", "increment(x);", "r = \"{x}\";", "increment_at(&x);", "r = r + \" {x}\";"] "10 11",
  -- `functions.md` の「固定長配列の引数」
  plainCase "example_fill" "固定長配列を値で渡した後と、ポインタで渡した後の要素" ["void fill_copy(int[3] xs) {\n    xs[0] = 777;\n}", "void fill_ptr(int* xs) {\n    xs[0] = 777;\n}"]
    ["int[3] a = [1, 2, 3];", "fill_copy(a);", "r = \"{a[0]} {a[1]}\";", "fill_ptr(a);", "r = r + \" {a[0]} {a[1]}\";"] "1 2 777 2",
  -- `arrays.md` の「低次元部分配列の取り出し」
  plainCase "example_cube" "取り出した部分配列を書き換えた後の、元の配列の要素" []
    ["int[3][3][3] cube;", "cube[2][1][0] = 7;", "int[3] row = cube[2][1];", "auto plane = cube[2];", "row[0] = 99;", "r = \"{row[0]} {cube[2][1][0]}\";", "plane[1][0] = 98;", "r = r + \" {plane[1][0]} {cube[2][1][0]} {row[0]}\";",
      "cube[2][1][0] = 5;", "r = r + \" {plane[1][0]} {cube[2][1][0]} {row[0]}\";"] "99 7 98 7 99 98 5 99",
  -- `structs.md` の「値渡し」
  plainCase "example_modify" "仮引数のフィールドを書き換えた後の、呼び出した側のフィールド" ["struct Point { int x; int y; }", "impl Point { self(int x, int y) { self.x = x; self.y = y; } }", "void modify(Point p) {\n    p.x = 100;\n}"]
    ["Point p1(10, 20);", "modify(p1);", "r = \"{p1.x} {p1.y}\";"] "10 20",
  -- `with-keyword.md` の「Clone」
  plainCase "example_clone" "`clone()` で複製した値を書き換えた後の、元の値" ["#[derive(Clone)]\nstruct Shape { int center_x; int center_y; int radius; }"]
    ["Shape s1;", "s1.radius = 10;", "Shape s2 = s1.clone();", "s2.radius = 30;", "r = \"{s1.radius} {s2.radius} {s2.center_x}\";"] "10 30 0",
  -- `slices.md` の「スライス専用メソッド」
  plainCase "example_push" "ループの中で `push` したリテラルと、後で書き換えた変数の要素" ["struct Point { int x; int y; }", "enum Figure { Circle(int), Dot }"]
    ["Point[] ps = [];", "Figure[] ss = [];", "int[2][] rows = [];", "Point p = Point { x: 5, y: 6 };", "ps.push(p);", "p.x = 50;", "for (int i = 0; i < 3; i++) {", "    ps.push(Point { x: i, y: i * i });", "    ss.push(Figure::Circle(i + 7));", "    rows.push([i, i + 10]);", "}",
      "for (int i = 0; i < 3; i++) {", "    int c = match (ss[i]) { Figure::Circle(n) => n, Figure::Dot => -1 };", "    r = r + \"({ps[i].x} {ps[i].y}) {c} {rows[i][0]} {rows[i][1]} | \";", "}", "r = r + \"{ps[3].x} {ps[3].y} {p.x}\";"]
    "(5 6) 7 0 10 | (0 0) 8 1 11 | (1 1) 9 2 12 | 2 4 50" ]

/-- 場所の一覧に無い複製の検査 -/
def extraCases : List ExecCase :=
  let ss := mainSubjects.filter fun s => !isArray s.kind
  ss.flatMap genericCases ++ (mainSubjects ++ sharers).map pairCase ++ stringCases ++ compoundCases ++ exampleCases

end CmVerify.Items.Cm.Life03
