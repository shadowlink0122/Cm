import CmVerify.Items.Cm.Life03.Script

/-!
# `CM-LIFE-03` の、元と先が重なる複製

代入の右辺が、書き込む先の古い値を読む形を並べる。
右辺の値を全て求めてから書くので、書き込みの途中の値が、右辺に混ざってはいけない。

型は、値で渡す大きさ（16バイト以下）、ポインタで渡す大きさ、128バイトを超える大きさ、固定長配列から選ぶ。
-/

namespace CmVerify.Items.Cm.Life03

open CmVerify.Gen
open CmVerify.Gen.Zero (Kind note spaced twice fn)

/-- 成分を回転できる型 -/
structure Turner where
  tag : String
  type : String
  decls : List String
  /-- 成分のソース（`@` が場所） -/
  parts : List String
  /-- 成分から値を作る式 -/
  build : List String → String
  /-- 最初の値の成分の、ソースと表記（`n` 番目の値） -/
  given : Nat → List (String × String)
  deriving Inhabited

namespace Turner

/-- 場所 `v` の成分 -/
def at_ (t : Turner) (v : String) : List String := t.parts.map (·.replace "@" v)

/-- 1つ左へ回す -/
def rotate {α : Type} : List α → List α
  | [] => []
  | x :: xs => xs ++ [x]

/-- 値のソース -/
def source (t : Turner) (n : Nat := 0) : String := t.build ((t.given n).map (·.1))

/-- 値の表記（成分を、空白で区切って並べる） -/
def shown (t : Turner) (n : Nat := 0) : List String := (t.given n).map (·.2)

/-- 成分を回した値を作る式 -/
def turned (t : Turner) (v : String) : String := t.build (rotate (t.at_ v))

/-- 値を1行の文字列にする関数の名前 -/
def view (t : Turner) : String := s!"show_{t.tag}"

/-- 使う宣言（値を文字列にする関数と、成分を回した値を返す関数） -/
def helpers (t : Turner) : List String := t.decls ++ [
  fn s!"string {t.view}({t.type} v)" [s!"return {" + \" \" + ".intercalate ((t.at_ "v").map fun p => s!"to_text({p})")};"],
  fn s!"{t.type} turn_{t.tag}({t.type} v)" [s!"{t.type} r = {t.turned "v"};", "return r;"],
  fn s!"{t.type} turn_at_{t.tag}({t.type}* p)" [s!"{t.type} r = {t.turned "(*p)"};", "return r;"] ]

end Turner

/-- 数を文字列にする関数（成分の型によらず、同じ名前で書けるように、`long` で受け取る） -/
def toText : String := fn "string to_text(long n)" ["return \"{n}\";"]

def numbers (n count : Nat) : List (String × String) := (List.range count).map fun i => (toString ((n + 1) * 100 + i), toString ((n + 1) * 100 + i))

/-- 整数の成分だけを持つ型 -/
def turners : List Turner := [
  { tag := "point", type := "Point", decls := ["struct Point { int x; int y; }"], parts := ["@.x", "@.y"], build := fun ps => s!"Point \{ x: {ps.getD 0 ""}, y: {ps.getD 1 ""} }", given := fun n => numbers n 2 },
  { tag := "pair", type := "Pair", decls := ["struct Pair { long a; long b; }"], parts := ["@.a", "@.b"], build := fun ps => s!"Pair \{ a: {ps.getD 0 ""}, b: {ps.getD 1 ""} }", given := fun n => numbers n 2 },
  { tag := "triple", type := "Triple", decls := ["struct Triple { long a; long b; long c; }"], parts := ["@.a", "@.b", "@.c"]
    build := fun ps => s!"Triple \{ a: {ps.getD 0 ""}, b: {ps.getD 1 ""}, c: {ps.getD 2 ""} }", given := fun n => numbers n 3 },
  { tag := "row", type := "Row", decls := ["struct Row { long[18] cells; long last; }"], parts := ["@.cells[0]", "@.cells[17]", "@.last"]
    build := fun ps => s!"Row \{ cells: [{ps.getD 0 ""}, {", ".intercalate (List.replicate 16 "0")}, {ps.getD 1 ""}], last: {ps.getD 2 ""} }", given := fun n => numbers n 3 },
  { tag := "trio", type := "int[3]", decls := [], parts := ["@[0]", "@[1]", "@[2]"], build := fun ps => s!"[{", ".intercalate ps}]", given := fun n => numbers n 3 } ]

/-- 形の1つ -/
structure Form where
  name : String
  what : String
  /-- 使える型 -/
  allow : Turner → Bool := fun _ => true
  decls : Turner → List String := fun _ => []
  /-- 本体（結果の文字列 `r` へ、値を足す） -/
  body : Turner → List String
  /-- 読む順の、期待する成分の並び -/
  expect : Turner → List (List String)

/-- 値を読んで、結果の文字列へ足す文 -/
def see (t : Turner) (v : String) : String := s!"r = r + {t.view}({v}) + \" | \";"

/-- `n` 回だけ左へ回す -/
def spin (n : Nat) (xs : List String) : List String := n.repeat Turner.rotate xs

/-- 変数 `v` を、`n` 番目の値で作る文 -/
def var (t : Turner) (v : String) (n : Nat := 0) : String := s!"{t.type} {v} = {t.source n};"

/-- 構造体の型かどうか -/
def isStruct (t : Turner) : Bool := t.type.all Char.isAlphanum

def twinDecl (t : Turner) : String := s!"struct Twin_{t.tag} \{ {t.type} p; tiny gap; {t.type} q; }"
def twin (t : Turner) (p q : String) : String := s!"Twin_{t.tag} \{ p: {p}, gap: 3, q: {q} }"

/-- 書き込む場所を1つ選び、場所の古い値を読む右辺を2回書く形 -/
def spinning (name what : String) (setup : Turner → List String) (place : String) (rhs : Turner → String) (decls : Turner → List String := fun _ => []) (allow : Turner → Bool := fun _ => true) : Form :=
  { name, what, allow, decls
    body := fun t => setup t ++ [s!"{place} = {rhs t};", see t place, s!"{place} = {rhs t};", see t place]
    expect := fun t => [spin 1 (t.shown 0), spin 2 (t.shown 0)] }

/-- 右辺が、書き込む先の古い値を読む形 -/
def forms : List Form :=
  let global (t : Turner) : List String := [s!"{t.type} g_{t.tag} = {t.source 1};"]
  let array (t : Turner) : List String := [s!"{t.type}[3] xs = [{t.source 1}, {t.source 0}, {t.source 2}];"]
  let slice (t : Turner) : List String := [s!"{t.type}[] xs = [{t.source 1}, {t.source 0}, {t.source 2}];"]
  let box (t : Turner) : List String := [s!"Twin_{t.tag} o = {twin t (t.source 1) (t.source 0)};"]
  let pointer (t : Turner) : List String := [var t "a", s!"{t.type}* p = &a;"]
  let onTwin (t : Turner) : List String := [twinDecl t]
  let wide (t : Turner) : Bool := t.tag == "row" || t.tag == "trio"
  [ -- リテラルの成分が、書き込む先を読む
    spinning "literal_local" "変数を読むリテラルを、同じ変数へ代入した値" (fun t => [var t "a"]) "a" (fun t => t.turned "a"),
    spinning "literal_field" "フィールドを読むリテラルを、同じフィールドへ代入した値" box "o.q" (fun t => t.turned "o.q") onTwin,
    spinning "literal_array" "固定長配列の要素を読むリテラルを、同じ要素へ代入した値" array "xs[1]" (fun t => t.turned "xs[1]"),
    spinning "literal_slice" "スライスの要素を読むリテラルを、同じ要素へ代入した値" slice "xs[1]" (fun t => t.turned "xs[1]"),
    spinning "literal_pointer" "ポインタの指す先を読むリテラルを、同じ場所へ代入した値" pointer "*p" (fun t => t.turned "(*p)"),
    { name := "literal_global", what := "グローバル変数を読むリテラルを、同じ変数へ代入した値", decls := global
      body := fun t => [s!"g_{t.tag} = {t.source 0};", s!"g_{t.tag} = {t.turned s!"g_{t.tag}"};", see t s!"g_{t.tag}"], expect := fun t => [spin 1 (t.shown 0)] },
    { name := "literal_self", what := "`self` のフィールドを読むリテラルを、同じフィールドへ代入した値"
      decls := fun t => [twinDecl t, s!"impl Twin_{t.tag} \{ void roll() \{ self.q = {t.turned "self.q"}; } }"]
      body := fun t => box t ++ ["o.roll();", see t "o.q", see t "o.p"], expect := fun t => [spin 1 (t.shown 0), t.shown 1] },
    { name := "literal_halves", what := "2つのフィールドを入れ替えたリテラルを、同じ変数へ代入した値", decls := onTwin
      body := fun t => box t ++ [s!"o = {twin t "o.q" "o.p"};", see t "o.p", see t "o.q", s!"o = {twin t "o.q" (t.turned "o.p")};", see t "o.p", see t "o.q"]
      expect := fun t => [t.shown 0, t.shown 1, t.shown 1, spin 1 (t.shown 0)] },
    { name := "literal_elements", what := "要素の順を変えたリテラルを、同じ配列へ代入した値"
      body := fun t => array t ++ ["xs = [xs[2], xs[0], xs[1]];", see t "xs[0]", see t "xs[1]", see t "xs[2]"], expect := fun t => [t.shown 2, t.shown 1, t.shown 0] },
    -- 関数の戻り値を、実引数にした場所へ書く
    spinning "call_local" "変数を渡した関数の戻り値を、同じ変数へ代入した値" (fun t => [var t "a"]) "a" (fun t => s!"turn_{t.tag}(a)"),
    spinning "call_field" "フィールドを渡した関数の戻り値を、同じフィールドへ代入した値" box "o.q" (fun t => s!"turn_{t.tag}(o.q)") onTwin,
    spinning "call_array" "固定長配列の要素を渡した関数の戻り値を、同じ要素へ代入した値" array "xs[1]" (fun t => s!"turn_{t.tag}(xs[1])"),
    spinning "call_slice" "スライスの要素を渡した関数の戻り値を、同じ要素へ代入した値" slice "xs[1]" (fun t => s!"turn_{t.tag}(xs[1])"),
    spinning "call_pointer" "ポインタの指す先を渡した関数の戻り値を、同じ場所へ代入した値" pointer "*p" (fun t => s!"turn_{t.tag}(*p)"),
    spinning "call_address" "場所のアドレスを渡した関数の戻り値を、同じ場所へ代入した値" pointer "*p" (fun t => s!"turn_at_{t.tag}(p)"),
    spinning "call_nested" "入れ子の呼び出しの戻り値を、同じ変数へ代入した値" (fun t => [var t "a", s!"a = turn_{t.tag}(turn_{t.tag}(turn_{t.tag}(a)));"]) "a"
        (fun t => s!"turn_{t.tag}(turn_{t.tag}(a))") |> fun f => { f with expect := fun t => [spin 5 (t.shown 0), spin 7 (t.shown 0)] },
    { name := "call_global", what := "グローバル変数を読む関数の戻り値を、同じグローバル変数へ代入した値"
      decls := fun t => global t ++ [fn s!"{t.type} roll_{t.tag}()" [s!"{t.type} r = {t.turned s!"g_{t.tag}"};", "return r;"]]
      body := fun t => [s!"g_{t.tag} = {t.source 0};", s!"g_{t.tag} = roll_{t.tag}();", see t s!"g_{t.tag}", s!"g_{t.tag} = turn_{t.tag}(g_{t.tag});", see t s!"g_{t.tag}"]
      expect := fun t => [spin 1 (t.shown 0), spin 2 (t.shown 0)] },
    { name := "call_method", what := "メソッドの戻り値を、レシーバの変数へ代入した値", allow := isStruct
      decls := fun t => [s!"impl {t.type} \{ {t.type} turned() \{ {t.type} r = {t.turned "self"}; return r; } {t.type} direct() \{ return {t.turned "self"}; } }"]
      body := fun t => [var t "a", "a = a.turned();", see t "a", "a = a.direct();", see t "a"], expect := fun t => [spin 1 (t.shown 0), spin 2 (t.shown 0)] },
    { name := "call_loop", what := "結果の配列へループで書く関数の戻り値を、実引数の変数へ代入した値", allow := wide
      decls := fun t => if t.tag == "row" then [fn "Row back_row(Row v)" ["Row r = v;", "for (int i = 0; i < 18; i++) {", "    r.cells[i] = v.cells[17 - i];", "}", "r.last = v.last + 1;", "return r;"]]
        else [fn "int[3] back_trio(int[3] v)" ["int[3] r = v;", "for (int i = 0; i < 3; i++) {", "    r[i] = v[2 - i];", "}", "return r;"]]
      body := fun t => [var t "a", s!"a = back_{t.tag}(a);", see t "a"]
      expect := fun t => if t.tag == "row" then [["101", "100", "103"]] else [["102", "101", "100"]] },
    { name := "call_two", what := "2つの変数を渡した関数の戻り値を、片方の変数へ代入した値"
      decls := fun t => [fn s!"{t.type} blend_{t.tag}({t.type} v, {t.type} w)" [s!"{t.type} r = {t.build ((t.at_ "w").take 1 ++ (t.at_ "v").drop 1)};", "return r;"]]
      body := fun t => [var t "a", var t "b" 1, s!"a = blend_{t.tag}(a, b);", see t "a", s!"b = blend_{t.tag}(a, b);", see t "b", see t "a"]
      expect := fun t => let a := (t.shown 1).take 1 ++ (t.shown 0).drop 1; [a, a, a] },
    -- 入れ替え
    { name := "swap_local", what := "一時変数を使った、2つの変数の入れ替え"
      body := fun t => [var t "a", var t "b" 1, s!"{t.type} w = a;", "a = b;", "b = w;", see t "a", see t "b", see t "w"], expect := fun t => [t.shown 1, t.shown 0, t.shown 0] },
    { name := "swap_pointer", what := "ポインタを通した、2つの変数の入れ替え", decls := fun t => [fn s!"void swap_{t.tag}({t.type}* x, {t.type}* y)" [s!"{t.type} w = *x;", "*x = *y;", "*y = w;"]]
      body := fun t => [var t "a", var t "b" 1, s!"swap_{t.tag}(&a, &b);", see t "a", see t "b", s!"swap_{t.tag}(&a, &a);", see t "a"], expect := fun t => [t.shown 1, t.shown 0, t.shown 1] },
    { name := "swap_array", what := "固定長配列の要素の入れ替え"
      body := fun t => array t ++ [s!"{t.type} w = xs[0];", "xs[0] = xs[2];", "xs[2] = w;", see t "xs[0]", see t "xs[1]", see t "xs[2]"], expect := fun t => [t.shown 2, t.shown 0, t.shown 1] },
    { name := "swap_slice", what := "スライスの要素の入れ替え"
      body := fun t => slice t ++ [s!"{t.type} w = xs[0];", "xs[0] = xs[2];", "xs[2] = w;", see t "xs[0]", see t "xs[1]", see t "xs[2]"], expect := fun t => [t.shown 2, t.shown 0, t.shown 1] },
    { name := "swap_field", what := "同じ構造体の、2つのフィールドの入れ替え", decls := onTwin
      body := fun t => box t ++ [s!"{t.type} w = o.p;", "o.p = o.q;", "o.q = w;", see t "o.p", see t "o.q"], expect := fun t => [t.shown 0, t.shown 1] },
    { name := "swap_global", what := "グローバル変数とローカル変数の入れ替え", decls := global
      body := fun t => [s!"g_{t.tag} = {t.source 0};", var t "a" 2, s!"{t.type} w = g_{t.tag};", s!"g_{t.tag} = a;", "a = w;", see t s!"g_{t.tag}", see t "a"], expect := fun t => [t.shown 2, t.shown 0] },
    -- 同じ場所どうしの代入と、隣への代入
    { name := "same", what := "自分自身を代入した値", decls := onTwin
      body := fun t => [var t "a", "a = a;", see t "a"] ++ box t ++ ["o.q = o.q;", see t "o.q", s!"{t.type}* p = &o.q;", s!"{t.type}* q = &o.q;", "*p = *q;", see t "*p"], expect := fun t => [t.shown 0, t.shown 0, t.shown 0] },
    { name := "shift", what := "要素を1つずつ後ろへずらした配列"
      body := fun t => array t ++ ["for (int i = 2; i > 0; i--) {", "    xs[i] = xs[i - 1];", "}", s!"xs[0] = {t.turned "xs[1]"};", see t "xs[0]", see t "xs[1]", see t "xs[2]"], expect := fun t => [spin 1 (t.shown 1), t.shown 1, t.shown 0] },
    { name := "shift_slice", what := "要素を1つずつ前へずらしたスライス"
      body := fun t => slice t ++ ["for (int i = 0; i < 2; i++) {", "    xs[i] = xs[i + 1];", "}", s!"xs[2] = {t.turned "xs[1]"};", see t "xs[0]", see t "xs[1]", see t "xs[2]"], expect := fun t => [t.shown 0, t.shown 2, spin 1 (t.shown 2)] },
    { name := "push_own", what := "自分の要素を足し続けたスライス（領域が広がるときも、要素の値が残る）"
      body := fun t => [s!"{t.type}[] xs = [{t.source 0}, {t.source 1}];", "for (int i = 0; i < 9; i++) {", "    xs.push(xs[i]);", "}", see t "xs[2]", see t "xs[5]", see t "xs[9]", see t "xs[10]", see t "xs[0]"]
      expect := fun t => [t.shown 0, t.shown 1, t.shown 1, t.shown 0, t.shown 0] },
    -- ループと再帰
    { name := "loop", what := "反復ごとに、前の値と今の値を入れ替えながら進めた値"
      body := fun t => [var t "a", var t "b" 1, "for (int i = 0; i < 4; i++) {", s!"    {t.type} old = a;", "    a = b;", s!"    b = turn_{t.tag}(old);", "}", see t "a", see t "b"]
      expect := fun t => [spin 2 (t.shown 0), spin 2 (t.shown 1)] },
    { name := "recursion", what := "仮引数を書き換えながら再帰した、段ごとの値"
      decls := fun t => [fn s!"string dive_{t.tag}({t.type} v, int n)" [s!"if (n == 0) \{", "    return \"\";", "}", s!"{t.type} kept = v;", s!"v = {t.turned "v"};", s!"string inner = dive_{t.tag}(v, n - 1);", s!"return {t.view}(kept) + \" \" + {t.view}(v) + \" | \" + inner;"]]
      body := fun t => [var t "a", s!"r = r + dive_{t.tag}(a, 3);", see t "a"]
      expect := fun t => [t.shown 0 ++ spin 1 (t.shown 0), spin 1 (t.shown 0) ++ spin 2 (t.shown 0), spin 2 (t.shown 0) ++ spin 3 (t.shown 0), t.shown 0] } ]

/-- 形と型の組の検査 -/
def Form.case (f : Form) (t : Turner) : ExecCase :=
  twice s!"{f.name}_{t.tag}" (dedup (toText :: (t.helpers ++ f.decls t))) (f.body t) (String.join ((f.expect t).map fun xs => " ".intercalate xs ++ " | ")) f.what

def overlapCases : List ExecCase := forms.flatMap fun f => (turners.filter f.allow).map f.case

-- 回した値は、どの型でも、元の値と違う
#guard turners.all fun t => spin 1 (t.shown 0) != t.shown 0 && (t.shown 0).length == t.parts.length

end CmVerify.Items.Cm.Life03
