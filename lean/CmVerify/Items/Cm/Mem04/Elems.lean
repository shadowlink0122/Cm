import CmVerify.Item
import CmVerify.Spec.Bounds.Test
import CmVerify.Spec.Float

/-!
# CM-MEM-04 の、要素の型の表と、型ごとに作る検査

要素の型ごとに、5個の違う値、Cmでの作り方、出力の書き方を1つの表に置き、その表から、同じ形の検査を作る。

- 値は、型の幅の上半分のビットが立つ値と、負の値を含む
- 値は、番号ごとに分岐した関数 `mk_<型>` で作る（値の同じ定数を続けて変換しても、互いに影響しないようにする）
- 出力は、関数 `str_<型>` で1つの文字列にする（浮動小数はビット列、文字列は長さと内容、ユニオンとenumは変種の番号と中身）
-/

namespace CmVerify.Items.Cm.Mem04

open CmVerify.Spec
open CmVerify.Spec.Bounds (Ty Value)

/-- 値の表記（Cmの側の `str_<型>` と同じ形にする） -/
def render : Value → String
  | .num n => toString n
  | .bool b => toString b
  | .bits n => toString n
  | .text s => s!"{s.length}:{s}"
  | .null => "null"
  | .pointsTo n => s!"to {n}"
  | .unit => "-"
  | .struct fs => "(" ++ " ".intercalate (shows fs) ++ ")"
  | .variant t p => s!"v{t} " ++ render p
  | .seq xs => "<" ++ " ".intercalate (shows xs) ++ ">"
where
  shows : List Value → List String
    | [] => []
    | v :: vs => render v :: shows vs

/-- 要素の型 -/
structure Elem where
  /-- 検査の名前に使う短い名前 -/
  tag : String
  /-- Cmでの型の書き方 -/
  name : String
  ty : Ty
  /-- 使う型の宣言 -/
  decls : List String := []
  /-- 値のCmでの書き方と、その値 -/
  vals : List (String × Value)
  /-- `str_<型>` の本体 -/
  text : List String
  /-- 空のスライスの `first()` と `last()` を確かめる型（構造体、ユニオン、enumの要素では、nativeで使えない） -/
  hasEnds : Bool := true
  deriving Inhabited

namespace Elem

/-- `k` 番目の値 -/
def val (e : Elem) (k : Nat) : Value := (e.vals.getD k default).2

/-- 範囲の外の読み出しが返す値の表記（値を定めない型は `none`） -/
def missing (e : Elem) : Option String := (Bounds.missing e.ty).map render

/-- 関数の宣言を1つの文字列にする -/
def fn (head : String) (body : List String) : String :=
  "\n".intercalate ([head ++ " {"] ++ body.map ("    " ++ ·) ++ ["}"])

/-- 値を作る関数、値を文字列にする関数、スライスの全体を出力する関数 -/
def helpers (e : Elem) : List String :=
  let arms := e.vals.dropLast.zipIdx.map fun ((src, _), k) => s!"if (k == {k}) \{ return {src}; }"
  e.decls ++ [
    fn s!"{e.name} mk_{e.tag}(int k)" (arms ++ [s!"return {(e.vals.getLastD default).1};"]),
    fn s!"string str_{e.tag}({e.name} v)" e.text,
    fn s!"void dump_{e.tag}({e.name}[] v)" [
      "string s = \"{v.len()}:\";",
      s!"for (int i = 0; i < v.len(); i++) \{ {e.name} w = v[i]; string t = str_{e.tag}(w); s = s + \" \" + t; }",
      "println(s);"] ]

end Elem

/-- 整数の型 -/
def intElem (name : String) (vals : List Int) (ends : Bool := true) : Elem :=
  { tag := name, name, ty := .num, hasEnds := ends
    vals := vals.map fun v => (toString v, .num v), text := ["return \"{v}\";"] }

/-- 浮動小数の型（値は、2進で正確に表せる分数。ビット列で照合する） -/
def floatElem (name bits : String) (f : Float.Format) (vals : List (String × Int × Nat)) : Elem :=
  { tag := name, name, ty := .float
    vals := vals.map fun (src, n, d) => (src, .bits (Float.ofRat f n d false))
    text := [s!"{bits}* p = (&v) as {bits}*;", "return \"{*p}\";"] }

def pointDecl : String := "struct Point { int x; int y; }"
def pointStr : String := "string point_text(Point v) { return \"({v.x} {v.y})\"; }"
def bigDecl : String := "struct Big { long a; string s; long c; }"
def bigStr : String := "string big_text(Big v) { return \"({v.a} {v.s.len()}:{v.s} {v.c})\"; }"

/-- `Point` の値 -/
def point (x y : Int) : String × Value := (s!"Point\{x: {x}, y: {y}}", .struct [.num x, .num y])

/-- `Big` の値 -/
def big (a : Int) (s : String) (c : Int) : String × Value :=
  (s!"Big\{a: {a}, s: \"{s}\", c: {c}}", .struct [.num a, .text s, .num c])

/-- ユニオンの値 -/
def asUnion (ty : String) (tag : Nat) (v : String × Value) : String × Value := (s!"({v.1}) as {ty}", .variant tag v.2)

/-- enumの値 -/
def asEnum (ctor : String) (tag : Nat) (v : String × Value) : String × Value := (s!"{ctor}({v.1})", .variant tag v.2)

def int (v : Int) : String × Value := (toString v, .num v)
def str (s : String) : String × Value := (s!"\"{s}\"", .text s)

def pointTy : Ty := .struct [.num, .num]
def bigTy : Ty := .struct [.num, .text, .num]

/-- 数の配列の値 -/
def row (xs : List Int) : String × Value := (toString xs, .seq (xs.map .num))

/-- 要素の型の全て -/
def elems : List Elem := [
  intElem "tiny" [-128, 127, 5, -1, 66],
  intElem "utiny" [200, 255, 5, 1, 129],
  intElem "short" [-32768, 32767, 300, -1, 4660],
  intElem "ushort" [40000, 65535, 300, 1, 4660],
  intElem "int" [-2147483647, 2147483647, 70000, -1, 305419896],
  intElem "uint" [4000000000, 4294967295, 70000, 1, 305419896],
  intElem "long" [-5000000001, 9223372036854775807, 70000, -1, 1311768467463790320],
  intElem "ulong" [18446744073709551615, 5000000001, 70000, 1, 9223372036854775808],
  intElem "isize" [-5000000001, 9223372036854775807, 70000, -1, 1311768467463790320],
  intElem "usize" [5000000001, 9223372036854775807, 70000, 1, 1311768467463790320],
  { tag := "bool", name := "bool", ty := .bool
    vals := [true, true, false, true, true].map fun b => (toString b, .bool b), text := ["return \"{v}\";"] },
  { tag := "char", name := "char", ty := .num
    vals := [('A', 65), ('z', 122), ('0', 48), ('~', 126), ('m', 109)].map fun (c, n) => (s!"'{c}'", .num n)
    text := ["int n = v as int;", "return \"{n}\";"] },
  floatElem "float" "uint" Float.binary32 [("1.5", 3, 2), ("-2.25", -9, 4), ("1024.125", 8193, 8), ("-0.5", -1, 2), ("7.0", 7, 1)],
  floatElem "double" "ulong" Float.binary64 [("1.5", 3, 2), ("-2.25", -9, 4), ("1024.125", 8193, 8), ("-0.5", -1, 2), ("7.0", 7, 1)],
  floatElem "ufloat" "uint" Float.binary32 [("1.5", 3, 2), ("2.25", 9, 4), ("1024.125", 8193, 8), ("0.5", 1, 2), ("7.0", 7, 1)],
  floatElem "udouble" "ulong" Float.binary64 [("1.5", 3, 2), ("2.25", 9, 4), ("1024.125", 8193, 8), ("0.5", 1, 2), ("7.0", 7, 1)],
  { tag := "string", name := "string", ty := .text
    vals := [str "alpha", str "b", str "", str "delta-delta", str "eps"], text := ["return \"{v.len()}:{v}\";"] },
  { tag := "point", name := "Point", ty := pointTy, decls := [pointDecl, pointStr], hasEnds := false
    vals := [point 11 (-12), point (-21) 22, point 31 32, point 41 42, point (-51) (-52)]
    text := ["return point_text(v);"] },
  { tag := "big", name := "Big", ty := bigTy, decls := [bigDecl, bigStr], hasEnds := false
    vals := [big (-5000000001) "p" 12, big 21 "qq" 5000000002, big 31 "" 32, big 41 "ssss" 42, big 51 "t" (-52)]
    text := ["return big_text(v);"] },
  { tag := "deep", name := "Deep", hasEnds := false
    ty := .struct [.num, bigTy, .array 3 .num, .bool, .slice .num]
    decls := [bigDecl, bigStr, "struct Deep { tiny t; Big inner; int[3] cells; bool on; int[] items; }"]
    vals := [(1, 5000000001, true), (-2, 22, false), (3, -33, true), (-4, 44, true), (5, -55, false)].map
      fun ((t, a, on) : Int × Int × Bool) =>
        (s!"Deep\{t: {t}, inner: {(big a "in" t).1}, cells: [{a % 100}, {t}, 7], on: {on}, items: [{t}, 8]}",
          .struct [.num t, (big a "in" t).2, (row [a % 100, t, 7]).2, .bool on, (row [t, 8]).2])
    text := [
      "string s = \"({v.t} \" + big_text(v.inner);",
      "s = s + \" <{v.cells[0]} {v.cells[1]} {v.cells[2]}> {v.on} <\";",
      "for (int i = 0; i < v.items.len(); i++) { if (i > 0) { s = s + \" \"; } s = s + \"{v.items[i]}\"; }",
      "return s + \">)\";"] },
  { tag := "num", name := "Num", ty := .union [.num, .text], decls := ["typedef Num = int | string;"], hasEnds := false
    vals := [asUnion "Num" 0 (int (-70001)), asUnion "Num" 1 (str "two"), asUnion "Num" 0 (int 3),
      asUnion "Num" 1 (str "four"), asUnion "Num" 0 (int 5)]
    text := ["if (v is int) { int n = v as int; return \"v0 {n}\"; }",
      "string s = v as string;", "return \"v1 {s.len()}:{s}\";"] },
  { tag := "sum", name := "Sum", ty := .union [bigTy, .num], hasEnds := false
    decls := [bigDecl, bigStr, "typedef Sum = Big | int;"]
    vals := [asUnion "Sum" 0 (big 5000000001 "u" 1), asUnion "Sum" 1 (int (-7)), asUnion "Sum" 0 (big 2 "vv" (-2)),
      asUnion "Sum" 1 (int 8), asUnion "Sum" 0 (big 3 "www" 3)]
    text := ["if (v is Big) { Big b = v as Big; return \"v0 \" + big_text(b); }", "int n = v as int;", "return \"v1 {n}\";"] },
  { tag := "shape", name := "Shape", ty := .enum [.num, .text, .unit], hasEnds := false
    decls := ["enum Shape { Circle(int), Named(string), Dot }"]
    vals := [asEnum "Shape::Circle" 0 (int (-70001)), asEnum "Shape::Named" 1 (str "ab"), ("Shape::Dot", .variant 2 .unit),
      asEnum "Shape::Circle" 0 (int 4), asEnum "Shape::Named" 1 (str "cde")]
    text := ["match (v) {", "    Shape::Circle(r) => { return \"v0 {r}\"; }",
      "    Shape::Named(s) => { return \"v1 {s.len()}:{s}\"; }", "    Shape::Dot => { return \"v2 -\"; }", "}", "return \"?\";"] },
  { tag := "slot", name := "Slot", ty := .enum [.unit, bigTy], hasEnds := false
    decls := [bigDecl, bigStr, "enum Slot { Empty, Full(Big) }"]
    vals := [asEnum "Slot::Full" 1 (big 5000000001 "x" 1), ("Slot::Empty", .variant 0 .unit), asEnum "Slot::Full" 1 (big 2 "yy" 2),
      asEnum "Slot::Full" 1 (big 3 "" 3), asEnum "Slot::Full" 1 (big (-4) "z" 4)]
    text := ["match (v) {", "    Slot::Empty => { return \"v0 -\"; }",
      "    Slot::Full(b) => { return \"v1 \" + big_text(b); }", "}", "return \"?\";"] },
  { tag := "wide", name := "Wide", ty := .enum [bigTy, .num], hasEnds := false
    decls := [bigDecl, bigStr, "enum Wide { Full(Big), Code(int) }"]
    vals := [asEnum "Wide::Code" 1 (int 9), asEnum "Wide::Full" 0 (big 5000000001 "k" (-1)), asEnum "Wide::Code" 1 (int (-10)),
      asEnum "Wide::Full" 0 (big 3 "mm" 3), asEnum "Wide::Code" 1 (int 11)]
    text := ["match (v) {", "    Wide::Full(b) => { return \"v0 \" + big_text(b); }",
      "    Wide::Code(n) => { return \"v1 {n}\"; }", "}", "return \"?\";"] },
  { tag := "pair", name := "int[2]", ty := .array 2 .num
    vals := [row [-70001, 12], row [21, 70002], row [31, 32], row [41, -42], row [51, 52]]
    text := ["return \"<{v[0]} {v[1]}>\";"] },
  { tag := "trio", name := "long[3]", ty := .array 3 .num
    vals := [row [-5000000001, 12, 13], row [21, 5000000002, 23], row [31, 32, -5000000003], row [41, 42, 43], row [51, 52, 53]]
    text := ["return \"<{v[0]} {v[1]} {v[2]}>\";"] },
  { tag := "points", name := "Point[2]", ty := .array 2 pointTy, decls := [pointDecl, pointStr]
    vals := [(1, 2), (-3, 4), (5, -6), (7, 8), (9, 10)].map fun ((a, b) : Int × Int) =>
      (s!"[{(point a b).1}, {(point b a).1}]", .seq [(point a b).2, (point b a).2])
    text := ["return \"<\" + point_text(v[0]) + \" \" + point_text(v[1]) + \">\";"] },
  { tag := "pointer", name := "int*", ty := .pointer
    decls := ["int[5] pool = [11, -22, 33, 44, 55];"]
    vals := [11, -22, 33, 44, 55].zipIdx.map fun ((n, k) : Int × Nat) => (s!"&pool[{k}]", .pointsTo n)
    text := ["if (v == null) { return \"null\"; }", "return \"to {*v}\";"] } ]

/-- 名前で引いた要素の型 -/
def elem (tag : String) : Elem := (elems.find? (·.tag == tag)).getD default

/-! ## 型ごとに作る検査 -/

/-- 範囲の外の添字（長さ3のスライスと配列に使う） -/
def outside : List Int := [3, 4, 7, 1000000, 2147483647, -1, -2, -3, -2147483648]

/-- 添字の並びを配列に入れて、ループで回す文（`int` の最小値は、リテラルを直接書かずに式で作る） -/
def overIndices (idx : List Int) (body : List String) : List String :=
  let src := fun (i : Int) => if i == -2147483648 then "-2147483647 - 1" else toString i
  [s!"int[{idx.length}] at = [{", ".intercalate (idx.map src)}];",
    s!"for (int n = 0; n < {idx.length}; n++) \{", "    int i = at[n];"] ++ body.map ("    " ++ ·) ++ ["}"]

/-- 値の番号の並びを `push` して作ったスライスの宣言 -/
def build (e : Elem) (var : String) (ks : List Nat) : List String :=
  s!"{e.name}[] {var} = [];" :: ks.map fun k => s!"{var}.push(mk_{e.tag}({k}));"

/-- `dump_<型>` の行 -/
def dumped (xs : List Value) (what : String) : Line :=
  .exact (s!"{xs.length}:" ++ String.join (xs.map (" " ++ render ·))) what

/-- 読み出しの値の行（値を定めない読み出しは、検査に書かない） -/
def readText (e : Elem) (xs : List Value) (i : Int) : String :=
  ((Bounds.read e.ty xs i).map render).getD "(規定しない)"

/-- 読み出し: 範囲の中と外の添字を、変数へ受ける形と、実引数に直接書く形で読む -/
def readCase (e : Elem) : ExecCase :=
  let idx := [0, 2] ++ outside ++ [1]
  let xs := [0, 1, 2].map e.val
  { name := s!"read_{e.tag}", decls := e.helpers
    body := build e "xs" [0, 1, 2] ++ overIndices idx [
      s!"{e.name} v = xs[i];", s!"string a = str_{e.tag}(v);", s!"string b = str_{e.tag}(xs[i]);", "println(\"{a} {b}\");"]
    expect := idx.map fun i => let t := readText e xs i; .exact s!"{t} {t}" s!"xs[{i}]" }

/-- 長さの外で容量の中の添字: `pop`、`remove`、`clear` の後に、前の要素が残っている位置を読む -/
def staleCase (e : Elem) : ExecCase :=
  let look := fun (i : Int) => [s!"{e.name} v{i.toNat} = xs[k + {i}];", s!"println(str_{e.tag}(v{i.toNat}));"]
  let a := [0, 1, 2].map e.val
  let b := Bounds.remove a 0
  { name := s!"stale_{e.tag}", decls := e.helpers
    body := build e "xs" [0, 1, 2, 3, 4] ++ ["int k = xs.len() - 5;", "xs.pop();", "xs.pop();"] ++
      ([2, 3, 4, 5].flatMap look) ++ ["xs.remove(0);", s!"{e.name} r = xs[k + 2];", s!"println(str_{e.tag}(r));",
        s!"dump_{e.tag}(xs);", "xs.clear();", s!"{e.name} c = xs[k];", s!"println(str_{e.tag}(c));", s!"dump_{e.tag}(xs);"]
    expect := [2, 3, 4, 5].map (fun i => .exact (readText e a i) s!"popの後のxs[{i}]") ++
      [.exact (readText e b 2) "removeの後のxs[2]", dumped b "removeの後", .exact (readText e [] 0) "clearの後のxs[0]", dumped [] "clearの後"] }

/-- 書き込み: 範囲の外への代入が、長さ、要素、前後に置いたスライスを変えず、後の読み出しにも現れない -/
def writeCase (e : Elem) : ExecCase :=
  let (lo, xs, hi) := ([3, 2, 1].map e.val, [0, 1, 2].map e.val, [1, 3, 0].map e.val)
  let after := outside.foldl (fun s i => Bounds.write s i (e.val 4)) xs
  let last := Bounds.write after 1 (e.val 4)
  let reads := e.missing.isSome
  { name := s!"write_{e.tag}", decls := e.helpers
    body := build e "lo" [3, 2, 1] ++ build e "xs" [0, 1, 2] ++ build e "hi" [1, 3, 0] ++
      overIndices outside ([s!"xs[i] = mk_{e.tag}(4);"] ++
        if reads then [s!"{e.name} v = xs[i];", s!"println(str_{e.tag}(v));"] else []) ++
      ["lo", "xs", "hi"].map (fun v => s!"dump_{e.tag}({v});") ++ [s!"xs[1] = mk_{e.tag}(4);", s!"dump_{e.tag}(xs);"]
    expect := (if reads then outside.map fun i => .exact (readText e xs i) s!"書いた後のxs[{i}]" else []) ++
      [dumped lo "前のスライス", dumped after "書いたスライス", dumped hi "後ろのスライス", dumped last "範囲の中へ書いた後"] }

/-- 削除: 範囲の外の `remove` と `delete` が何もせず、範囲の中では要素を1つ消す -/
def removeCase (e : Elem) : ExecCase :=
  let xs := outside.foldl Bounds.remove ([0, 1, 2].map e.val)
  { name := s!"remove_{e.tag}", decls := e.helpers
    body := build e "xs" [0, 1, 2] ++
      overIndices outside ["if (n % 2 == 0) { xs.remove(i); } else { xs.delete(i); }", "if (n % 2 == 1) { xs.remove(i); } else { xs.delete(i); }"] ++
      [s!"dump_{e.tag}(xs);", "xs.remove(1);", s!"dump_{e.tag}(xs);", "xs.delete(2);", s!"xs.push(mk_{e.tag}(4));", s!"dump_{e.tag}(xs);"]
    expect := [dumped xs "範囲の外の削除の後", dumped (Bounds.remove xs 1) "範囲の中の削除の後",
      dumped (Bounds.remove (Bounds.remove xs 1) 2 ++ [e.val 4]) "長さと同じ添字の削除と、pushの後"] }

/-- 空のスライス: `pop`、`first`、`last`、`remove`、`delete` と、その後の `push` -/
def emptyCase (e : Elem) : ExecCase :=
  let zero := e.missing
  let popped := fun (v : String) => if zero.isSome then [s!"{e.name} {v} = xs.pop();", s!"println(str_{e.tag}({v}));"] else ["xs.pop();"]
  let zeroLine := fun (what : String) => (zero.map fun z => Line.exact z what).toList
  let ends := e.hasEnds && zero.isSome
  { name := s!"empty_{e.tag}", decls := e.helpers
    body := build e "xs" [] ++ popped "a" ++ popped "b" ++
      (if ends then [s!"{e.name} f = xs.first();", s!"{e.name} l = xs.last();", s!"println(str_{e.tag}(f));", s!"println(str_{e.tag}(l));"] else []) ++
      [s!"dump_{e.tag}(xs);", "xs.remove(0);", "xs.delete(-1);", s!"dump_{e.tag}(xs);", s!"xs.push(mk_{e.tag}(1));", s!"dump_{e.tag}(xs);",
        s!"{e.name} g = xs.pop();", s!"println(str_{e.tag}(g));"] ++ popped "h" ++ [s!"dump_{e.tag}(xs);"]
    expect := zeroLine "空のpop" ++ zeroLine "2回目の空のpop" ++ (if ends then zeroLine "空のfirst" ++ zeroLine "空のlast" else []) ++
      [dumped [] "空のpopの後", dumped [] "空のままの削除の後", dumped [e.val 1] "pushの後", .exact (render (e.val 1)) "要素のあるpop"] ++ zeroLine "空に戻った後のpop" ++ [dumped [] "最後"] }

/-- `get`: 範囲の中の値と、範囲の外の `None`（`fixed` なら固定長配列） -/
def getCase (e : Elem) (fixed : Bool) : ExecCase :=
  let idx := [0, 1, 2] ++ outside
  let xs := [0, 1, 2].map e.val
  { name := s!"get_{if fixed then "array" else "slice"}_{e.tag}", decls := e.helpers
    body := (if fixed then [s!"{e.name}[3] xs = [mk_{e.tag}(0), mk_{e.tag}(1), mk_{e.tag}(2)];"] else build e "xs" [0, 1, 2]) ++
      overIndices idx [s!"Option<{e.name}> o = xs.get(i);", "bool some = o.is_some();", "bool none = o.is_none();", "match (o) {",
        s!"    Option::Some(v) => \{ string s = str_{e.tag}(v); println(\"\{some} \{none} \{s}\"); }",
        "    Option::None => { println(\"{some} {none}\"); }", "}"]
    expect := idx.map fun i =>
      match Bounds.get xs i with
      | some v => .exact s!"true false {render v}" s!"get({i})"
      | none => .exact "false true" s!"get({i})" }

/-- 値を定めない読み出しを含まない型 -/
def readable : List Elem := elems.filter (·.missing.isSome)

-- 値の番号は5つで、名前は重ならない
#guard elems.all (·.vals.length == 5)
#guard (Gen.dedup (elems.map (·.tag))).length == elems.length
-- 書き込みと削除の検査は、書く値と、書く前の要素が違う（書き込みが届いたら必ず見える）
#guard elems.all fun e => e.tag == "bool" || [0, 1, 2].all fun k => e.val k != e.val 4
-- ゼロ値の表記の例
#guard (elem "deep").missing == some "(0 (0 0: 0) <0 0 0> false <>)"
#guard (elem "sum").missing == some "v0 (0 0: 0)"
#guard (elem "slot").missing == some "v0 -"
#guard (elem "string").missing == none

end CmVerify.Items.Cm.Mem04
