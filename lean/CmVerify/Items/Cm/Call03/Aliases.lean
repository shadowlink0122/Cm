import CmVerify.Items.Cm.Call03.Extras

/-!
# CM-CALL-03 の、`typedef` の別名を通した検査

別名は、元の型と同じ型である（`docs/tutorials/ja/types/typedef.md` の「構造体のエイリアス」）。

- `alias_use_` — `impl` は元の型に書き、別名で宣言した変数、仮引数、戻り値、要素のメソッドを呼ぶ
- `alias_call_` — `impl` は元の型に書き、静的メソッドを、別名の名前で呼ぶ
- `alias_impl_` — `impl` の対象に、別名を書く
-/

namespace CmVerify.Items.Cm.Call03

open CmVerify.Gen

/-- 別名を付けた構造体 -/
def pointDecls : List String := ["struct Point { int x; int y; }", "typedef Position = Point;"]

/-- `sum()` の値 -/
def sumOf (p : Int × Int) : Int := p.1 * 10 + p.2

/-- `sum()` と、`self` へ書く `move_by()` の宣言（`target` は、`impl` の対象） -/
def sumImpl (target : String) : String := s!"impl {target} \{ int sum() \{ return self.x * 10 + self.y; } void move_by(int d) \{ self.x = self.x + d; } }"

/-- 今の `cm` で正しく動く検査 -/
def aliasRows : List Row := [
  ("alias_use_struct", pointDecls ++ [sumImpl "Point", "int sum_of(Position p) { return p.sum(); }", "Position made_at(int x) { return Position{x: x, y: 9}; }"],
    ["Position p = Position{x: 3, y: 4};", "p.move_by(2);", "Point q = p;", "q.move_by(1);", "Position r = made_at(6);", "Position[2] ps = [q, r];", say "{p.sum()} {q.sum()} {sum_of(p)} {r.sum()} {ps[1].sum()}"],
    [" ".intercalate ([(5, 4), (6, 4), (5, 4), (6, 9), (6, 9)].map (toString ∘ sumOf))]),
  ("alias_use_enum", ["enum Hue { Red = 3, Green = 70000 }", "typedef Tone = Hue;", "impl Hue { int code(int k) { return self as int + k; } }"], ["Tone t = Hue::Green;", say "{t.code(1)}"], ["70001"]),
  ("alias_use_primitive", ["typedef Meter = int;", "impl int { int twice_of(int k) { return self * 2 + k; } }"], ["Meter m = 21;", say "{m.twice_of(1)}"], ["43"]),
  ("alias_use_interface", ["struct Leg { int x; int y; }", "typedef Walk = Leg;", "interface Sized { int size(); }", "impl Leg for Sized { int size() { return self.x + self.y; } }", "int size_of(Sized s) { return s.size(); }"],
    ["Walk w = Walk{x: 30, y: 4};", say "{w.size()} {size_of(w)}"], ["34 34"]) ]

/-- 今の `cm` で誤る検査（検査ごとに、別のプログラムにする） -/
def aliasOddRows : List Row :=
  let var := "Position p = Position{x: 3, y: 4};"
  let origin (target result : String) := s!"impl {target} \{ static {result} origin(int d) \{ return {result}\{x: d, y: 8}; } }"
  let put := say "{p.x} {p.y}"
  [ ("alias_use_result", pointDecls ++ [sumImpl "Point", "Position made_at(int x) { return Position{x: x, y: 9}; }"], [say "{made_at(6).sum()}"], [toString (sumOf (6, 9))]),
    ("alias_call_static", pointDecls ++ [origin "Point" "Point"], ["Position p = Position::origin(7);", put], ["7 8"]),
    ("alias_impl_method", pointDecls ++ [sumImpl "Position"], [var, "p.move_by(2);", say "{p.sum()}"], [toString (sumOf (5, 4))]),
    ("alias_impl_static", pointDecls ++ [origin "Position" "Position"], ["Position p = Position::origin(7);", put], ["7 8"]),
    ("alias_impl_static_original", pointDecls ++ [origin "Position" "Point"], ["Point p = Point::origin(7);", put], ["7 8"]),
    ("alias_impl_interface", pointDecls ++ ["interface Sized { int size(); }", "impl Position for Sized { int size() { return self.x + self.y; } }", "int size_of(Sized s) { return s.size(); }"], [var, say "{size_of(p)}"], ["7"]),
    ("alias_impl_constructor", pointDecls ++ ["impl Position { self(int n) { self.x = n; self.y = n + 1; } }"], ["Position p(7);", put], ["7 8"]),
    ("alias_impl_destructor", ["struct Res { int id; }", "typedef Handle = Res;", "impl Handle { ~self() { println(\"close {self.id}\"); } }"], ["Res a = Res{id: 1};", "Handle b = Handle{id: 2};", say "use {a.id} {b.id}"], ["use 1 2", "close 2", "close 1"]),
    ("alias_impl_operator", pointDecls ++ ["impl Position { operator Position +(Position o) { return Position{x: self.x + o.x, y: self.y * o.y}; } }"], [var, "Position q = Position{x: 5, y: 6};", "Position r = p + q;", say "{r.x} {r.y}"], ["8 24"]),
    ("alias_impl_enum", ["enum Hue { Red = 3, Green = 70000 }", "typedef Tone = Hue;", "impl Tone { int code(int k) { return self as int + k; } }"], ["Tone t = Hue::Green;", say "{t.code(1)}"], ["70001"]),
    ("alias_impl_primitive", ["typedef Meter = int;", "impl Meter { int twice_of(int k) { return self * 2 + k; } }"], ["Meter m = 21;", say "{m.twice_of(1)}"], ["43"]) ]

end CmVerify.Items.Cm.Call03
