import CmVerify.Gen.Zero.Body
import CmVerify.Spec.Receiver.Test

/-!
# `CM-LIFE-04` の、レシーバの型とメソッド

構造体の種類ごとに、`self` を書き換えるメソッドを並べる。
メソッドの本体の文と、`CmVerify/Spec/Receiver.lean` の文（`self` の中の場所と、書く値）を、組にして持つ。
-/

namespace CmVerify.Items.Cm.Life04

open CmVerify.Gen
open CmVerify.Gen.Zero (fn)
open CmVerify.Spec.Receiver

/-- 値の表記（`text_<型>` の返す文字列と、同じ形にする） -/
partial def show_ : Value → String
  | .num n => toString n
  | .text s => s!"{s.utf8ByteSize}:{s}"
  | .word s => s
  | .parts vs => "(" ++ " ".intercalate (vs.map show_) ++ ")"

/-- メソッドの1つ（戻り値は無い） -/
structure Method where
  name : String
  params : String := "int d"
  code : List String
  /-- `d` が決まったときの、呼び出しの実引数 -/
  args : Int → String := toString
  /-- `d` が決まったときの、本体の効果 -/
  body : Int → List Step
  deriving Inhabited

namespace Method

/-- 呼び出しの、レシーバより後ろの部分 -/
def call (m : Method) (d : Int) : String := s!"{m.name}({m.args d})"

def decl (m : Method) : List String := [s!"void {m.name}({m.params}) \{"] ++ m.code.map ("    " ++ ·) ++ ["}"]

end Method

/-- レシーバの型 -/
structure Subject where
  /-- 検査の名前に使う名前 -/
  tag : String
  type : String
  /-- 型と、メソッドが使う関数とグローバル変数の宣言 -/
  decls : List String
  /-- 値を1行の文字列にする関数の本体（仮引数は `v`） -/
  view : List String
  /-- `i` 番目の値の、ソースと値。隣の場所へ違う値を入れて、取り違えと、はみ出しを見つける -/
  make : Nat → String × Value
  /-- 全ての置き場所で呼び出すメソッド（`go` は全体に散らばるフィールドを、`part` は一部だけを書き換える） -/
  go : Method
  part : Method
  /-- 更新の書き方ごとのメソッド -/
  forms : List Method := []
  /-- メソッドのほかに、本体が使うメソッドの宣言 -/
  helpers : List String := []
  /-- `impl` の書き出し -/
  head : String := s!"impl {type}"
  /-- 値の複製が独立しているかどうか（スライスのフィールドは、複製と共有される） -/
  copies : Bool := true
  /-- グローバル変数を宣言できる型かどうか -/
  global : Bool := true
  deriving Inhabited

namespace Subject

def src (s : Subject) (i : Nat) : String := (s.make i).1
def val (s : Subject) (i : Nat) : Value := (s.make i).2

/-- 値を1行の文字列にする式 -/
def text (s : Subject) (e : String) : String := s!"text_{s.tag}({e})"

/-- 使う宣言の全て。メソッドから同じ型の別のメソッドを呼ぶ `again_go` と `again_part` を足す -/
def all (s : Subject) : List String :=
  let again (m : Method) : List String := [s!"void again_{m.name}(int d) \{ self.{m.name}(d); }"]
  let body := (s.go :: s.part :: s.forms).flatMap Method.decl ++ again s.go ++ again s.part ++ s.helpers
  s.decls ++ [fn s.head body, fn s!"string text_{s.tag}({s.type} v)" s.view]

end Subject

/-! ## 本体の文の効果 -/

def numAt (v : Value) (p : Path) : Int := match get v p with
  | some (.num n) => n
  | _ => 0

def textAt (v : Value) (p : Path) : String := match get v p with
  | some (.text s) => s
  | _ => ""

def partsAt (v : Value) (p : Path) : List Value := match get v p with
  | some (.parts vs) => vs
  | _ => []

/-- 決まった値を書く -/
def set (p : Path) (v : Value) : Step := ⟨p, fun _ => v⟩

/-- 前の値から計算した整数を書く -/
def upd (p : Path) (f : Int → Int) : Step := ⟨p, fun self => .num (f (numAt self p))⟩

/-- `self` の値から計算した整数を書く -/
def eval (p : Path) (f : Value → Int) : Step := ⟨p, fun self => .num (f self)⟩

/-- 文字列の後ろへ足す -/
def cat (p : Path) (t : String) : Step := ⟨p, fun self => .text (textAt self p ++ t)⟩

/-- `self` の中の別の場所の値を書く -/
def from_ (p src : Path) : Step := ⟨p, fun self => (get self src).getD default⟩

/-- 要素の並びを書き換える -/
def list (p : Path) (f : List Value → List Value) : Step := ⟨p, fun self => .parts (f (partsAt self p))⟩

/-- `bool` の値を反対にする -/
def flip (p : Path) : Step := ⟨p, fun self => .word (if get self p == some (.word "true") then "false" else "true")⟩

/-- 2つの場所の値を入れ替える -/
def swap (p q : Path) : Step := ⟨[], fun self => put (put self p ((get self q).getD default)) q ((get self p).getD default)⟩

/-- `n` 回繰り返す -/
def times (n : Nat) (f : Nat → List Step) : List Step := (List.range n).flatMap f

def nums (xs : List Int) : Value := .parts (xs.map .num)
def point (x y : Int) : Value := nums [x, y]
def pointSrc (x y : Int) : String := s!"Point \{ x: {x}, y: {y} }"
def pointDecl : String := "struct Point { int x; int y; }"
def listSrc (xs : List String) : String := s!"[{", ".intercalate xs}]"

/-! ## 型の一覧 -/

/-- 4バイトの構造体（計算と制御構文の中の更新を並べる） -/
def one : Subject :=
  let op (name sign : String) (arg : String) (f : Int → Int → Int) : Method := { name, code := [s!"self.n {sign}= {arg};"], body := fun d => [upd [0] (f · d)] }
  let bits (f : Nat → Nat → Nat) (n m : Int) : Int := Int.ofNat (f n.toNat m.toNat)
  { tag := "one", type := "One", decls := ["struct One { int n; }"], view := ["return \"({v.n})\";"]
    make := fun i => (s!"One \{ n: {100 + i} }", nums [100 + i])
    go := { name := "go", code := ["self.n += d;"], body := fun d => [upd [0] (· + d)] }
    part := { name := "part", code := ["self.n = self.n * 3 - d;"], body := fun d => [upd [0] (· * 3 - d)] }
    helpers := ["int grown(int d) { self.n += d; return self.n * 2; }"]
    forms := [
      { name := "inc", code := ["self.n++;"], body := fun _ => [upd [0] (· + 1)] },
      { name := "pre_inc", code := ["++self.n;"], body := fun _ => [upd [0] (· + 1)] },
      { name := "dec", code := ["self.n--;"], body := fun _ => [upd [0] (· - 1)] },
      { name := "pre_dec", code := ["--self.n;"], body := fun _ => [upd [0] (· - 1)] },
      op "sub" "-" "d" (· - ·), op "mul" "*" "d + 1" (fun n d => n * (d + 1)), op "div" "/" "d + 1" (fun n d => n / (d + 1)), op "rem" "%" "60 - d * 20" (fun n d => n % (60 - d * 20)),
      op "bit_and" "&" "103 - d * 30" (fun n d => bits Nat.land n (103 - d * 30)), op "bit_or" "|" "d + 8" (fun n d => bits Nat.lor n (d + 8)), op "bit_xor" "^" "d + 90" (fun n d => bits Nat.xor n (d + 90)),
      op "shift_left" "<<" "d" (fun n d => n * 2 ^ d.toNat), op "shift_right" ">>" "d" (fun n d => n / 2 ^ d.toNat),
      { name := "add_itself", code := ["self.n = self.n + self.n;"], body := fun _ => [upd [0] (· * 2)] },
      { name := "from_local", code := ["int t = self.n;", "t += d;", "self.n = t;"], body := fun d => [upd [0] (· + d)] },
      { name := "in_for", code := ["for (int i = 0; i < 4; i++) {", "    if (i == 2) { continue; }", "    self.n += i * d;", "}"], body := fun d => [upd [0] (· + 4 * d)] },
      { name := "in_while", code := ["while (self.n < 300) {", "    self.n += 90;", "}", "self.n -= 1;"]
        body := fun _ => [upd [0] fun n => (if n < 300 then n + ((300 - n + 89) / 90) * 90 else n) - 1] },
      { name := "in_branch", code := ["if (d == 1) {", "    self.n += 10;", "} else {", "    self.n -= 7;", "}"], body := fun d => [upd [0] fun n => if d == 1 then n + 10 else n - 7] },
      { name := "in_switch", code := ["switch (d) {", "    case(1) { self.n += 10; }", "    case(2) { self.n -= 7; }", "    else { self.n = 0; }", "}"], body := fun d => [upd [0] fun n => if d == 1 then n + 10 else n - 7] },
      { name := "in_match", code := ["match (d) {", "    1 => { self.n += 10; }", "    _ => { self.n -= 7; }", "}"], body := fun d => [upd [0] fun n => if d == 1 then n + 10 else n - 7] },
      { name := "before_return", code := ["self.n += d;", "if (d == 2) {", "    self.n *= 2;", "    return;", "}", "self.n += 50;"], body := fun d => [upd [0] fun n => if d == 2 then (n + d) * 2 else n + d + 50] },
      { name := "deferred", code := ["defer self.n += d;", "self.n *= 3;"], body := fun d => [upd [0] (· * 3), upd [0] (· + d)] },
      { name := "recursive", code := ["if (d == 0) { return; }", "self.n += d;", "self.recursive(d - 1);", "self.n *= 2;"]
        body := fun d => (times d.toNat fun i => [upd [0] (· + (d - i))]) ++ times d.toNat fun _ => [upd [0] (· * 2)] },
      { name := "from_result", code := ["self.n = self.grown(d) + 5;"], body := fun d => [upd [0] (· + d), upd [0] (· * 2 + 5)] } ] }

/-- 8バイトの構造体（フィールドの間の移動と、ポインタを通した更新を並べる） -/
def pointOf : Subject :=
  { tag := "point", type := "Point"
    decls := [pointDecl, "Point g_other = Point { x: 71, y: 72 };", "int g_noted = 0;", fn "void note_point(Point p)" ["g_noted = p.x;", "p.x = -1;"],
      fn "void shift_point(Point* p, int d)" ["p->x += d;", "(*p).y -= d;"], fn "void shift_int(int* p, int d)" ["*p = *p + d;"]]
    view := ["return \"({v.x} {v.y})\";"]
    make := fun i => (pointSrc (10 + i) (20 + i), point (10 + i) (20 + i))
    go := { name := "go", code := ["self.x += d;", "self.y -= d * 10;"], body := fun d => [upd [0] (· + d), upd [1] (· - d * 10)] }
    part := { name := "part", code := ["self.y = d;"], body := fun d => [set [1] (.num d)] }
    forms := [
      { name := "exchange", code := ["int t = self.x;", "self.x = self.y;", "self.y = t;"], body := fun _ => [swap [0] [1]] },
      { name := "in_order", code := ["self.x = self.x + self.y;", "self.y = self.x * 2;"], body := fun _ => [eval [0] fun v => numAt v [0] + numAt v [1], eval [1] fun v => numAt v [0] * 2] },
      { name := "from_value", params := "Point o", args := fun d => pointSrc d (d + 1), code := ["self.x = o.y;", "self.y = o.x;"], body := fun d => [set [0] (.num (d + 1)), set [1] (.num d)] },
      { name := "from_pointer", params := "Point* o", args := fun _ => "&g_other", code := ["self.x = o->x;", "self.y += (*o).y;"], body := fun _ => [set [0] (.num 71), upd [1] (· + 72)] },
      { name := "from_copy", code := ["Point o = Point { x: self.y, y: self.x };", "o.x += d;", "self.x = o.x;", "self.y = o.y;"], body := fun d => [swap [0] [1], upd [0] (· + d)] },
      { name := "field_pointer", code := ["int* p = &self.x;", "*p = *p + d;", "self.y = self.x;", "*p = 5;"], body := fun d => [upd [0] (· + d), from_ [1] [0], set [0] (.num 5)] },
      { name := "self_pointer", code := ["Point* p = &self;", "p->x = d;", "self.y += self.x;", "(*p).x = self.y;"], body := fun d => [set [0] (.num d), eval [1] fun v => numAt v [1] + numAt v [0], from_ [0] [1]] },
      { name := "pass_value", code := ["note_point(self);", "self.x += g_noted;"], body := fun _ => [upd [0] (· * 2)] },
      { name := "pass_pointer", code := ["shift_point(&self, d);", "self.x *= 2;"], body := fun d => [upd [0] (· + d), upd [1] (· - d), upd [0] (· * 2)] },
      { name := "pass_field", code := ["shift_int(&self.y, d);", "self.x = self.y;"], body := fun d => [upd [1] (· + d), from_ [0] [1]] } ] }

/-- 3バイトの構造体 -/
def rgb : Subject :=
  let wrap (n : Int) : Int := n % 256
  { tag := "rgb", type := "Rgb", decls := ["struct Rgb { utiny r; utiny g; utiny b; }"], view := ["return \"({v.r} {v.g} {v.b})\";"]
    make := fun i => (s!"Rgb \{ r: {200 + i}, g: {100 + i}, b: {50 + i} }", nums [200 + i, 100 + i, 50 + i])
    go := { name := "go", code := ["self.r += (d * 40) as utiny;", "self.g = d as utiny;", "self.b -= d as utiny;"], body := fun d => [upd [0] fun n => wrap (n + d * 40), set [1] (.num d), upd [2] (· - d)] }
    part := { name := "part", code := ["self.g += 1 as utiny;"], body := fun _ => [upd [1] (· + 1)] }
    forms := [ { name := "rotate", code := ["utiny t = self.r;", "self.r = self.g;", "self.g = self.b;", "self.b = t;"], body := fun _ => [swap [0] [1], swap [1] [2]] } ] }

/-- 16バイトの構造体 -/
def pair : Subject :=
  { tag := "pair", type := "Pair", decls := ["struct Pair { long a; long b; }"], view := ["return \"({v.a} {v.b})\";"]
    make := fun i => (s!"Pair \{ a: {5000000000 + i}, b: {i + 1} }", nums [5000000000 + i, i + 1])
    go := { name := "go", code := ["self.a += (d as long) * 3000000000;", "self.b = self.a - self.b;"], body := fun d => [upd [0] (· + d * 3000000000), eval [1] fun v => numAt v [0] - numAt v [1]] }
    part := { name := "part", code := ["self.b = 0 - (d as long);"], body := fun d => [set [1] (.num (-d))] }
    forms := [ { name := "exchange", code := ["long t = self.a;", "self.a = self.b;", "self.b = t;"], body := fun _ => [swap [0] [1]] } ] }

/-- 文字列のフィールドを持つ、24バイトの構造体 -/
def big : Subject :=
  { tag := "big", type := "Big", decls := ["struct Big { long a; string s; long c; }"], view := ["return \"({v.a} {v.s.len()}:{v.s} {v.c})\";"]
    make := fun i => (s!"Big \{ a: {5000000001 + i}, s: \"b{i}\", c: {7 + i} }", .parts [.num (5000000001 + i), .text s!"b{i}", .num (7 + i)])
    go := { name := "go", code := ["self.a += d as long;", "self.s = self.s + \"+\";", "self.c -= 1 as long;"], body := fun d => [upd [0] (· + d), cat [1] "+", upd [2] (· - 1)] }
    part := { name := "part", code := ["self.s += \"yz\";"], body := fun _ => [cat [1] "yz"] }
    forms := [
      { name := "text_set", code := ["if (d == 1) { self.s = \"new\"; } else { self.s = \"other one\"; }"], body := fun d => [set [1] (.text (if d == 1 then "new" else "other one"))] },
      { name := "text_param", params := "string t", args := fun d => s!"\"p{d}\"", code := ["self.s = t;"], body := fun d => [set [1] (.text s!"p{d}")] },
      { name := "text_double", code := ["self.s = self.s + self.s;"], body := fun _ => [⟨[1], fun v => .text (textAt v [1] ++ textAt v [1])⟩] },
      { name := "text_number", code := ["self.s = \"n{d}\";"], body := fun d => [set [1] (.text s!"n{d}")] },
      { name := "text_empty", code := ["self.s = \"\";", "if (d == 2) { self.s += \"e\"; }"], body := fun d => [set [1] (.text (if d == 2 then "e" else ""))] } ] }

/-- 数値の全ての幅のフィールドを持つ構造体（浮動小数は、4倍した整数で表す） -/
def mixed : Subject :=
  { tag := "mixed", type := "Mixed", decls := ["struct Mixed { tiny t; long l; bool b; double w; short s; float f; char c; uint u; ulong q; }"]
    view := ["long w = (v.w * 4.0) as long;", "long f = (v.f * 4.0) as long;", "int c = v.c as int;", "return \"({v.t} {v.l} {v.b} {w} {v.s} {f} {c} {v.u} {v.q})\";"]
    make := fun i => (s!"Mixed \{ t: {i + 1}, l: {6000000000 + i}, b: {i % 2 == 0}, w: {i}.25, s: {300 + i}, f: {i}.5, c: 'a', u: {4000000000 + i}, q: {i + 9} }",
      .parts [.num (i + 1), .num (6000000000 + i), .word (toString (i % 2 == 0)), .num (4 * i + 1), .num (300 + i), .num (4 * i + 2), .num 97, .num (4000000000 + i), .num (i + 9)])
    go :=
      { name := "go"
        code := ["self.t += d as tiny;", "self.l *= 3 as long;", "self.b = !self.b;", "self.w += 0.25;", "self.s = (0 - d) as short;", "self.f *= 2.0 as float;", "self.c = 'z';", "self.u = self.u / (2 as uint);", "self.q += 1 as ulong;"]
        body := fun d => [upd [0] (· + d), upd [1] (· * 3), flip [2], upd [3] (· + 1), set [4] (.num (-d)), upd [5] (· * 2), set [6] (.num 122), upd [7] (· / 2), upd [8] (· + 1)] }
    part := { name := "part", code := ["self.f = 2.5 as float;"], body := fun _ => [set [5] (.num 10)] }
    forms := [
      { name := "tiny_dec", code := ["self.t--;"], body := fun _ => [upd [0] (· - 1)] },
      { name := "long_sub", code := ["self.l -= 5000000000;"], body := fun _ => [upd [1] (· - 5000000000)] },
      { name := "bool_set", code := ["self.b = d == 2;"], body := fun d => [set [2] (.word (toString (d == 2)))] },
      { name := "double_div", code := ["self.w = self.w * 4.0 + 1.0;"], body := fun _ => [upd [3] (· * 4 + 4)] },
      { name := "short_neg", code := ["self.s = (0 - self.s) as short;"], body := fun _ => [upd [4] (0 - ·)] },
      { name := "float_sub", code := ["self.f -= 0.25 as float;"], body := fun _ => [upd [5] (· - 1)] },
      { name := "char_set", code := ["if (d == 1) { self.c = 'A'; } else { self.c = 'B'; }"], body := fun d => [set [6] (.num (64 + d))] },
      { name := "uint_inc", code := ["self.u++;"], body := fun _ => [upd [7] (· + 1)] },
      { name := "ulong_mul", code := ["self.q *= 1000000007 as ulong;"], body := fun _ => [upd [8] (· * 1000000007)] } ] }

/-- 128バイトを超える構造体 -/
def wide : Subject :=
  let row (i : Nat) : List Int := (List.range 20).map fun (j : Nat) => (100 * i + j : Int)
  { tag := "wide", type := "Wide", decls := ["struct Wide { long[20] w; int n; }"]
    view := ["string s = \"((\";", "for (int i = 0; i < 20; i++) { if (i > 0) { s = s + \" \"; } s = s + \"{v.w[i]}\"; }", "return s + \") {v.n})\";"]
    make := fun i => (s!"Wide \{ w: {listSrc ((row i).map toString)}, n: {40 + i} }", .parts [nums (row i), .num (40 + i)])
    go := { name := "go", code := ["self.w[d] = 1000 as long;", "self.w[19] += d as long;", "self.n++;"], body := fun d => [set [0, d.toNat] (.num 1000), upd [0, 19] (· + d), upd [1] (· + 1)] }
    part := { name := "part", code := ["self.w[0] = self.w[19];"], body := fun _ => [from_ [0, 0] [0, 19]] }
    forms := [
      { name := "fill", code := ["for (int i = 0; i < 20; i++) {", "    self.w[i] = (i * d + 3) as long;", "}"], body := fun d => times 20 fun i => [set [0, i] (.num (i * d + 3))] },
      { name := "reverse", code := ["for (int i = 0; i < 10; i++) {", "    long t = self.w[i];", "    self.w[i] = self.w[19 - i];", "    self.w[19 - i] = t;", "}"], body := fun _ => times 10 fun i => [swap [0, i] [0, 19 - i]] } ] }

/-- 配列と構造体のフィールドを持つ構造体 -/
def board : Subject :=
  { tag := "board", type := "Board", decls := [pointDecl, "struct Board { int id; int[4] cells; Point at; Point[2] ends; long[2][2] grid; string[2] names; tiny last; }"]
    view := ["string s = \"({v.id} ({v.cells[0]} {v.cells[1]} {v.cells[2]} {v.cells[3]}) ({v.at.x} {v.at.y}) (({v.ends[0].x} {v.ends[0].y}) ({v.ends[1].x} {v.ends[1].y}))\";",
      "s = s + \" (({v.grid[0][0]} {v.grid[0][1]}) ({v.grid[1][0]} {v.grid[1][1]}))\";", "return s + \" ({v.names[0].len()}:{v.names[0]} {v.names[1].len()}:{v.names[1]}) {v.last})\";"]
    make := fun i =>
      let n : Int := 10 * i
      (s!"Board \{ id: {n}, cells: [{n + 1}, {n + 2}, {n + 3}, {n + 4}], at: {pointSrc (n + 5) (n + 6)}, ends: [{pointSrc (n + 7) (n + 8)}, {pointSrc (n + 9) (n + 10)}], grid: [[{n + 11}, {n + 12}], [{n + 13}, {n + 14}]], names: [\"a{i}\", \"b{i}\"], last: {n + 15} }",
        .parts [.num n, nums [n + 1, n + 2, n + 3, n + 4], point (n + 5) (n + 6), .parts [point (n + 7) (n + 8), point (n + 9) (n + 10)], .parts [nums [n + 11, n + 12], nums [n + 13, n + 14]],
          .parts [.text s!"a{i}", .text s!"b{i}"], .num (n + 15)])
    go :=
      { name := "go"
        code := ["self.id += d;", "self.cells[d] += 5;", "self.at.x = d;", "self.ends[1].y -= d;", "self.grid[d % 2][0] = 7 as long;", "self.names[1] = self.names[0] + \"+\";", "self.last = d as tiny;"]
        body := fun d => [upd [0] (· + d), upd [1, d.toNat] (· + 5), set [2, 0] (.num d), upd [3, 1, 1] (· - d), set [4, (d % 2).toNat, 0] (.num 7), ⟨[5, 1], fun v => .text (textAt v [5, 0] ++ "+")⟩, set [6] (.num d)] }
    part := { name := "part", code := ["self.cells[0] = self.cells[3];", "self.at.y++;"], body := fun _ => [from_ [1, 0] [1, 3], upd [2, 1] (· + 1)] }
    forms := [
      { name := "cell_inc", code := ["self.cells[3]++;", "self.cells[d]--;"], body := fun d => [upd [1, 3] (· + 1), upd [1, d.toNat] (· - 1)] },
      { name := "cell_shift", code := ["self.cells[d] = self.cells[d - 1] * 3;"], body := fun d => [eval [1, d.toNat] fun v => numAt v [1, (d - 1).toNat] * 3] },
      { name := "cells_all", code := ["self.cells = [d * 9, d + 1, d + 2, d + 3];"], body := fun d => [set [1] (nums [d * 9, d + 1, d + 2, d + 3])] },
      { name := "cells_loop", code := ["for (int i = 0; i < 4; i++) {", "    self.cells[i] += i * d;", "}"], body := fun d => times 4 fun i => [upd [1, i] (· + i * d)] },
      { name := "at_all", code := ["self.at = Point { x: d, y: d * 2 };"], body := fun d => [set [2] (point d (d * 2))] },
      { name := "at_from_element", code := ["self.at = self.ends[d % 2];"], body := fun d => [from_ [2] [3, (d % 2).toNat]] },
      { name := "end_from_field", code := ["self.ends[d % 2] = self.at;"], body := fun d => [from_ [3, (d % 2).toNat] [2]] },
      { name := "end_field", code := ["self.ends[d % 2].x += 100;"], body := fun d => [upd [3, (d % 2).toNat, 0] (· + 100)] },
      { name := "ends_all", code := [s!"self.ends = [Point \{ x: d, y: 1 }, Point \{ x: 2, y: d }];"], body := fun d => [set [3] (.parts [point d 1, point 2 d])] },
      { name := "grid_cell", code := ["self.grid[d % 2][1] += 3 as long;"], body := fun d => [upd [4, (d % 2).toNat, 1] (· + 3)] },
      { name := "grid_row", code := ["self.grid[0] = self.grid[1];", "self.grid[1][d % 2] += 1 as long;"], body := fun d => [from_ [4, 0] [4, 1], upd [4, 1, (d % 2).toNat] (· + 1)] },
      { name := "name_set", code := ["self.names[d % 2] = \"w{d}\";"], body := fun d => [set [5, (d % 2).toNat] (.text s!"w{d}")] },
      { name := "name_add", code := ["self.names[0] += \"!\";"], body := fun _ => [cat [5, 0] "!"] } ] }

/-- スライスのフィールドを持つ構造体 -/
def bag : Subject :=
  let slice (what : String) (each : String) : List String := [s!"s = s + \" (\";", s!"for (int i = 0; i < v.{what}.len(); i++) \{ if (i > 0) \{ s = s + \" \"; } s = s + {each}; }", "s = s + \")\";"]
  { tag := "bag", type := "Bag", decls := [pointDecl, "struct Bag { int id; int[] xs; string[] ss; Point[] ps; int tail; }"], copies := false
    view := ["string s = \"({v.id}\";"] ++ slice "xs" "\"{v.xs[i]}\"" ++ slice "ss" "\"{v.ss[i].len()}:{v.ss[i]}\"" ++ slice "ps" "\"({v.ps[i].x} {v.ps[i].y})\"" ++ ["return s + \" {v.tail})\";"]
    make := fun i =>
      let n : Int := 10 * i
      (s!"Bag \{ id: {n}, xs: [{n + 1}, {n + 2}], ss: [\"s{i}\"], ps: [{pointSrc (n + 3) (n + 4)}], tail: {n + 5} }", .parts [.num n, nums [n + 1, n + 2], .parts [.text s!"s{i}"], .parts [point (n + 3) (n + 4)], .num (n + 5)])
    go :=
      { name := "go", code := ["self.id++;", "self.xs.push(d * 10);", "self.ss.push(\"n{d}\");", "self.ps.push(Point { x: d, y: d + 1 });", "self.tail -= d;"]
        body := fun d => [upd [0] (· + 1), list [1] (· ++ [.num (d * 10)]), list [2] (· ++ [.text s!"n{d}"]), list [3] (· ++ [point d (d + 1)]), upd [4] (· - d)] }
    part := { name := "part", code := ["self.xs[0] = d;", "self.ps[0].y = d;"], body := fun d => [set [1, 0] (.num d), set [3, 0, 1] (.num d)] }
    forms := [
      { name := "pop_one", code := ["self.xs.pop();"], body := fun _ => [list [1] List.dropLast] },
      { name := "push_many", code := ["for (int i = 0; i < 9; i++) {", "    self.xs.push(i * d);", "}"], body := fun d => [list [1] (· ++ (List.range 9).map fun (i : Nat) => .num (i * d))] },
      { name := "clear_all", code := ["self.xs.clear();", "self.xs.push(d);"], body := fun d => [set [1] (nums [d])] },
      { name := "list_set", code := ["self.xs = [d, 8, 9];"], body := fun d => [set [1] (nums [d, 8, 9])] },
      { name := "last_element", code := ["self.xs[self.xs.len() - 1] += d;"], body := fun d => [upd [1, 1] (· + d)] },
      { name := "text_element", code := ["self.ss[0] += \"!\";"], body := fun _ => [cat [2, 0] "!"] },
      { name := "struct_element", code := ["self.ps[0] = Point { x: d, y: 0 };", "self.ps[0].y += d;"], body := fun d => [set [3, 0] (point d d)] } ] }

/-- ジェネリック構造体 -/
def cell : Subject :=
  { tag := "cell", type := "Cell<long>", decls := ["struct Cell<T> { T v; T w; int n; }"], head := "impl<T> Cell<T>", global := false, view := ["return \"({v.v} {v.w} {v.n})\";"]
    make := fun i => (s!"Cell<long> \{ v: {7000000000 + i}, w: {i + 1}, n: {30 + i} }", nums [7000000000 + i, i + 1, 30 + i])
    go := { name := "go", code := ["T t = self.v;", "self.v = self.w;", "self.w = t;", "self.n += d;"], body := fun d => [swap [0] [1], upd [2] (· + d)] }
    part := { name := "part", code := ["self.w = self.v;"], body := fun _ => [from_ [1] [0]] }
    forms := [ { name := "store", params := "T v", args := fun d => toString (8000000000 + d), code := ["self.v = v;", "self.n++;"], body := fun d => [set [0] (.num (8000000000 + d)), upd [2] (· + 1)] } ] }

/-- enum、ユニオン、ポインタ、関数ポインタのフィールドを持つ構造体 -/
def link : Subject :=
  { tag := "link", type := "Link"
    decls := ["enum Mode { Off, On, Auto }", "typedef Num = int | string;", "enum Shape { Circle(int), Named(string), Dot }", "int g_five = 5;", "int g_six = 6;", "int plus_one(int n) { return n + 1; }", "int plus_two(int n) { return n + 2; }",
      "struct Link { Mode m; Num n; Shape s; int* p; int*(int) f; bool ok; }", fn "string num_text(Num v)" ["if (v is int) { int n = v as int; return \"v0 {n}\"; }", "string s = v as string;", "return \"v1 {s.len()}:{s}\";"],
      fn "string shape_text(Shape v)" ["match (v) {", "    Shape::Circle(r) => { return \"v0 {r}\"; }", "    Shape::Named(s) => { return \"v1 {s.len()}:{s}\"; }", "    Shape::Dot => { return \"v2\"; }", "}"]]
    view := ["int m = v.m as int;", "int* p = v.p;", "int*(int) f = v.f;", "int r = f(100);", "return \"({m} \" + num_text(v.n) + \" \" + shape_text(v.s) + \" {*p} {r} {v.ok})\";"]
    make := fun i => (s!"Link \{ m: Mode::On, n: {i + 1} as Num, s: Shape::Circle({i + 2}), p: &g_five, f: plus_one, ok: {i % 2 == 0} }",
      .parts [.num 1, .word s!"v0 {i + 1}", .word s!"v0 {i + 2}", .num 5, .num 101, .word (toString (i % 2 == 0))])
    go :=
      { name := "go", code := ["self.m = Mode::Auto;", "self.n = \"two\" as Num;", "self.s = Shape::Named(\"nm\");", "self.p = &g_six;", "self.f = plus_two;", "self.ok = !self.ok;"]
        body := fun _ => [set [0] (.num 2), set [1] (.word "v1 3:two"), set [2] (.word "v1 2:nm"), set [3] (.num 6), set [4] (.num 102), flip [5]] }
    part := { name := "part", code := ["self.n = d as Num;", "self.s = Shape::Dot;"], body := fun d => [set [1] (.word s!"v0 {d}"), set [2] (.word "v2")] }
    forms := [
      { name := "mode_set", code := ["if (d == 1) { self.m = Mode::Off; } else { self.m = Mode::Auto; }"], body := fun d => [set [0] (.num (if d == 1 then 0 else 2))] },
      { name := "shape_set", code := ["self.s = Shape::Circle(d * 7);"], body := fun d => [set [2] (.word s!"v0 {d * 7}")] },
      { name := "pointer_set", code := ["if (d == 1) { self.p = &g_six; } else { self.p = &g_five; }"], body := fun d => [set [3] (.num (if d == 1 then 6 else 5))] },
      { name := "function_set", code := ["if (d == 1) { self.f = plus_two; } else { self.f = plus_one; }"], body := fun d => [set [4] (.num (if d == 1 then 102 else 101))] } ] }

/-- 構造体を3段に入れ子にした構造体 -/
def deep : Subject :=
  let leaf (n : Int) : String := s!"Leaf \{ a: {n}, v: {pointSrc (n + 1) (n + 2)}, b: {n + 3} }"
  let leafVal (n : Int) : Value := .parts [.num n, point (n + 1) (n + 2), .num (n + 3)]
  { tag := "deep", type := "Deep", decls := [pointDecl, "struct Leaf { short a; Point v; utiny b; }", "struct Twig { int k; Leaf i; long z; }", "struct Deep { tiny t; Twig m; Leaf[2] xs; int n; }", fn "string leaf_text(Leaf v)" ["return \"({v.a} ({v.v.x} {v.v.y}) {v.b})\";"]]
    view := ["return \"({v.t} ({v.m.k} \" + leaf_text(v.m.i) + \" {v.m.z}) (\" + leaf_text(v.xs[0]) + \" \" + leaf_text(v.xs[1]) + \") {v.n})\";"]
    make := fun i =>
      let n : Int := 20 * i
      (s!"Deep \{ t: {n + 1}, m: Twig \{ k: {n + 2}, i: {leaf (n + 3)}, z: {n + 7} }, xs: [{leaf (n + 8)}, {leaf (n + 12)}], n: {n + 16} }",
        .parts [.num (n + 1), .parts [.num (n + 2), leafVal (n + 3), .num (n + 7)], .parts [leafVal (n + 8), leafVal (n + 12)], .num (n + 16)])
    go :=
      { name := "go", code := ["self.m.i.v.x += d;", "self.m.i.b = d as utiny;", "self.m.z = d as long;", "self.xs[d % 2].v.y -= d;", "self.t++;"]
        body := fun d => [upd [1, 1, 1, 0] (· + d), set [1, 1, 2] (.num d), set [1, 2] (.num d), upd [2, (d % 2).toNat, 1, 1] (· - d), upd [0] (· + 1)] }
    part := { name := "part", code := ["self.m.i.a++;", "self.n = self.m.k;"], body := fun _ => [upd [1, 1, 0] (· + 1), from_ [3] [1, 0]] }
    forms := [
      { name := "set_point", code := ["self.m.i.v = Point { x: d, y: 0 };"], body := fun d => [set [1, 1, 1] (point d 0)] },
      { name := "set_leaf", code := ["self.m.i = Leaf { a: d as short, v: Point { x: 1, y: d }, b: 2 };"], body := fun d => [set [1, 1] (.parts [.num d, point 1 d, .num 2])] },
      { name := "copy_leaf", code := ["self.xs[d % 2] = self.m.i;"], body := fun d => [from_ [2, (d % 2).toNat] [1, 1]] },
      { name := "set_twig", code := ["self.m = Twig { k: d, i: self.xs[0], z: 3 };"], body := fun d => [⟨[1], fun v => .parts [.num d, (get v [2, 0]).getD default, .num 3]⟩] } ] }

/-- 浮動小数だけの構造体（4倍した整数で表す） -/
def ratio : Subject :=
  { tag := "ratio", type := "Ratio", decls := ["struct Ratio { double x; float y; double z; }"]
    view := ["long x = (v.x * 4.0) as long;", "long y = (v.y * 4.0) as long;", "long z = (v.z * 4.0) as long;", "return \"({x} {y} {z})\";"]
    make := fun i => (s!"Ratio \{ x: {i + 1}.25, y: {i + 2}.5, z: {i + 3}.75 }", nums [4 * i + 5, 4 * i + 10, 4 * i + 15])
    go := { name := "go", code := ["self.x += 0.25;", "self.y *= 2.0 as float;", "self.z = self.x;"], body := fun _ => [upd [0] (· + 1), upd [1] (· * 2), from_ [2] [0]] }
    part := { name := "part", code := ["self.z -= 0.5;"], body := fun _ => [upd [2] (· - 2)] } }

def subjects : List Subject := [one, pointOf, rgb, pair, big, mixed, wide, board, bag, cell, link, deep, ratio]

-- 型の名前は重ならない
#guard (dedup (subjects.map (·.tag))).length == subjects.length
-- 1つの型のメソッドの名前は重ならない
#guard subjects.all fun s => let names := (s.go :: s.part :: s.forms).map (·.name); (dedup names).length == names.length
/-- 続けて呼び出すと、どの呼び出しも値を変えるかどうか -/
def changes (v : Value) : List (Method × Int) → Bool
  | [] => true
  | (m, d) :: rest => let w := run v (m.body d); w != v && changes w rest

/-- 置き場所ごとの検査で、続けて呼び出すメソッドと実引数 -/
def Subject.script (s : Subject) : List (Method × Int) := [(s.go, 1), (s.part, 7), (s.go, 2)]

/-- 更新の書き方ごとの検査で、続けて呼び出す実引数 -/
def Method.script (m : Method) : List (Method × Int) := [(m, 1), (m, 2)]

-- どの呼び出しも、値を変える
#guard subjects.all fun s => changes (s.val 0) s.script && s.forms.all fun m => changes (s.val 0) m.script
-- 隣に置く値は、互いに違う
#guard subjects.all fun s => (dedup ((List.range 4).map s.val)).length == 4

end CmVerify.Items.Cm.Life04
