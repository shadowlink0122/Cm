import CmVerify.Gen.Zero.Body
import CmVerify.Spec.Copy.Test

/-!
# `CM-LIFE-03` の、値の型と書き換え

複製する値の型ごとに、最初の値と、複製の後で片方だけを書き換える文を並べる。
文と、`CmVerify/Spec/Copy.lean` の操作を、組にして持つ。
-/

namespace CmVerify.Items.Cm.Life03

open CmVerify.Gen
open CmVerify.Gen.Zero (Kind kinds kind fn render)
open CmVerify.Spec
open CmVerify.Spec.Copy (Value Op)

/-- 複製の定義の値の表記（`CmVerify/Gen/Zero.lean` の `render` と同じ形） -/
partial def show_ : Value → String
  | .leaf t => t
  | .struct fs => "(" ++ " ".intercalate (fs.map show_) ++ ")"
  | .variant t ps => " ".intercalate (s!"v{t}" :: ps.map show_)
  | .array xs => "<" ++ " ".intercalate (xs.map show_) ++ ">"
  | .elems xs => "<" ++ " ".intercalate (xs.map show_) ++ ">"
  | .slice _ => "?"

/-- 型の一覧の値を、複製の定義の値にする -/
partial def ofValue : Zero.Value → Value
  | .struct fs => .struct (fs.map ofValue)
  | .variant t none => .variant t []
  | .variant t (some p) => .variant t [ofValue p]
  | .seq xs => .array (xs.map ofValue)
  | v => .leaf (render v)

/-- 書き換えの1つ -/
structure Change where
  /-- 文（`@` を、書き換える場所に置き換える） -/
  code : String
  /-- 値の中の場所 -/
  path : List Nat
  value : Value
  /-- 代入でなく、スライスの後ろへ足すかどうか -/
  push : Bool := false
  deriving Inhabited

namespace Change

/-- 場所 `v` を書き換える文 -/
def on (c : Change) (v : String) : String := c.code.replace "@" v

/-- 変数 `i` への操作 -/
def op (c : Change) (i : Nat) : Op := if c.push then .push i c.path c.value else .write i c.path c.value

end Change

/-- 後ろに `[n]`、`[]`、`*` を付けて宣言するときの、型の名前（利用者の型の配列とポインタは、そのまま書くと式と区別が付かないので、別名で書く） -/
def base (k : Kind) : String :=
  if (k.type.toList.headD 'a').isUpper && k.type.toList.any (fun c => c == '*' || c == '[') then s!"T_{k.tag}" else k.type

/-- 関数ポインタの型の中に書く、型の名前（配列とポインタは、別名で書く） -/
def plainName (k : Kind) : String := if k.type.toList.any fun c => c == '*' || c == '[' then s!"T_{k.tag}" else k.type

/-- 別名の宣言 -/
def aliasDecl (k : Kind) : List String := [s!"typedef T_{k.tag} = {k.type};"]

/-- 複製する値の型と、書き換え -/
structure Subject where
  kind : Kind
  /-- 最初の値 -/
  first : Value
  /-- 複製を1つ作るたびに行う書き換え（`true` は複製の側、`false` は元の側） -/
  steps : List (Bool × Change)
  deriving Inhabited

def num (n : Int) : Value := .leaf (toString n)
def txt (s : String) : Value := .leaf s!"{s.utf8ByteSize}:{s}"

/-- 一部を書く文 -/
def part (code : String) (path : List Nat) (value : Value) : Change := { code, path, value }

/-- 全体を書く文 -/
def all (source : String) (value : Value) : Change := { code := s!"@ = {source};", path := [], value }

/-- 複製の一部、元の一部、元の全体、複製の全体を、順に書き換える型 -/
def subject (k : Kind) (a b c d : Change) : Subject := { kind := k, first := ofValue k.value, steps := [(true, a), (false, b), (false, c), (true, d)] }

/-- 一覧にある型 -/
def listed (tag : String) (a b c d : Change) : Subject := subject (kind tag) a b c d

/-- 全体だけを書き換える型 -/
def wholly (k : Kind) (vs : List (String × Value)) : Subject :=
  let at_ (i : Nat) : Change := let (s, v) := vs.getD i default; all s v
  subject k (at_ 0) (at_ 1) (at_ 2) (at_ 3)

/-- 整数の型（`int` でない型は、グローバル変数へも同じ幅で書くように、`as` を付ける） -/
def integer (tag : String) : Subject :=
  let k := kind tag
  wholly k ([5, 6, 7, 8].map fun n => (if k.type == "int" then toString n else s!"{n} as {k.type}", num n))

/-- 浮動小数の型 -/
def floating (tag : String) (f : Float.Format) : Subject :=
  let k := kind tag
  wholly k ([(3, "1.5"), (5, "2.5"), (7, "3.5"), (9, "4.5")].map fun (n, s) => (if k.type == "double" then s else s!"{s} as {k.type}", .leaf (toString (Float.ofRat f n 2 false))))

/-- グローバル変数の宣言を足す -/
def withDecls (s : Subject) (ds : List String) : Subject := { s with kind := { s.kind with decls := s.kind.decls ++ ds } }

def pt (x y : Int) : Value := .struct [num x, num y]
def ptSource (x y : Int) : String := s!"Point \{ x: {x}, y: {y} }"
def bigOf (a : Int) (s : String) (c : Int) : Value := .struct [num a, txt s, num c]
def bigCode (a : Int) (s : String) (c : Int) : String := s!"Big \{ a: {a}, s: \"{s}\", c: {c} }"
def ints (xs : List Int) : Value := .array (xs.map num)
def list (xs : List Int) : String := s!"[{", ".intercalate (xs.map toString)}]"

/-- `Deep` の値 -/
def deepOf (t : Int) (b : Value) (cells : List Int) (on : String) (items : List Int) (bits : Nat) : Value :=
  .struct [num t, b, ints cells, .leaf on, ints items, .leaf (toString bits)]

/-- 分けて書き換えない型と、一覧にある集約の型 -/
def listedSubjects : List Subject :=
  ["tiny", "utiny", "short", "ushort", "int", "uint", "long", "ulong", "isize", "usize"].map integer ++ [
  wholly (kind "bool") [("false", .leaf "false"), ("false", .leaf "false"), ("true", .leaf "true"), ("false", .leaf "false")],
  wholly (kind "char") [("'a'", num 97), ("'b'", num 98), ("'c'", num 99), ("'d'", num 100)],
  floating "float" Float.binary32, floating "ufloat" Float.binary32, floating "double" Float.binary64, floating "udouble" Float.binary64,
  wholly (kind "string") [("\"one\"", txt "one"), ("\"two words\"", txt "two words"), ("\"\"", txt ""), ("\"four\"", txt "four")],
  wholly (kind "digit") [("0", num 0), ("1", num 1), ("0", num 0), ("1", num 1)],
  withDecls (wholly (kind "pointer") ([71, 72, 73, 74].map fun n => (s!"&g_to{n}", .leaf s!"to {n}"))) ([71, 72, 73, 74].map fun n => s!"int g_to{n} = {n};"),
  withDecls (wholly (kind "void_pointer") ([71, 72, 73, 74].map fun n => (s!"(&g_to{n}) as void*", .leaf s!"to {n}"))) ([71, 72, 73, 74].map fun n => s!"int g_to{n} = {n};"),
  withDecls (wholly (kind "struct_pointer") ([81, 82, 83, 84].map fun n => (s!"&g_at{n}", .leaf s!"to {n}"))) ([81, 82, 83, 84].map fun n => s!"Point g_at{n} = Point \{ x: 1, y: {n} };"),
  wholly (kind "color") [("Color::Green", .variant 1 []), ("Color::Red", .variant 0 []), ("Color::Green", .variant 1 []), ("Color::Red", .variant 0 [])],
  listed "point" (part "@.x = 90;" [0] (num 90)) (part "@.y = 91;" [1] (num 91)) (all (ptSource 92 93) (pt 92 93)) (all (ptSource 94 95) (pt 94 95)),
  listed "big" (part "@.c = 90 as long;" [2] (num 90)) (part "@.s = \"other\";" [1] (txt "other")) (all (bigCode 1 "n" 2) (bigOf 1 "n" 2)) (all (bigCode 3 "" 4) (bigOf 3 "" 4)),
  listed "deep" (part "@.inner.c = 90 as long;" [1, 2] (num 90)) (part "@.cells[1] = 91;" [2, 1] (num 91))
    (all s!"Deep \{ t: 7, inner: {bigCode 1 "n" 2}, cells: [7, 8, 9], on: false, items: [6], d: 1.5 }" (deepOf 7 (bigOf 1 "n" 2) [7, 8, 9] "false" [6] 4609434218613702656))
    (all s!"Deep \{ t: 8, inner: {bigCode 3 "" 4}, cells: [4, 5, 6], on: false, items: [], d: 2.5 }" (deepOf 8 (bigOf 3 "" 4) [4, 5, 6] "false" [] 4612811918334230528)),
  wholly (kind "num") [("5 as Num", .variant 0 [num 5]), ("\"three\" as Num", .variant 1 [txt "three"]), ("7 as Num", .variant 0 [num 7]), ("\"\" as Num", .variant 1 [txt ""])],
  wholly (kind "sum") [(s!"{bigCode 1 "n" 2} as Sum", .variant 0 [bigOf 1 "n" 2]), ("6 as Sum", .variant 1 [num 6]), (s!"{bigCode 3 "" 4} as Sum", .variant 0 [bigOf 3 "" 4]), ("8 as Sum", .variant 1 [num 8])],
  wholly (kind "shape") [("Shape::Circle(5)", .variant 0 [num 5]), ("Shape::Dot", .variant 2 []), ("Shape::Named(\"x\")", .variant 1 [txt "x"]), ("Shape::Circle(8)", .variant 0 [num 8])],
  wholly (kind "slot") [("Slot::Empty", .variant 0 []), (s!"Slot::Full({bigCode 1 "n" 2})", .variant 1 [bigOf 1 "n" 2]), ("Slot::Empty", .variant 0 []), (s!"Slot::Full({bigCode 3 "" 4})", .variant 1 [bigOf 3 "" 4])],
  wholly (kind "crate") [(s!"Crate::Full({bigCode 1 "n" 2})", .variant 0 [bigOf 1 "n" 2]), ("Crate::Code(6)", .variant 1 [num 6]), (s!"Crate::Full({bigCode 3 "" 4})", .variant 0 [bigOf 3 "" 4]), ("Crate::Code(8)", .variant 1 [num 8])],
  listed "trio" (part "@[1] = 90;" [1] (num 90)) (part "@[2] = 91;" [2] (num 91)) (all "[92, 93, 94]" (ints [92, 93, 94])) (all "[95, 96, 97]" (ints [95, 96, 97])),
  listed "grid" (part "@[2][1] = 90 as long;" [2, 1] (num 90)) (part "@[0][0] = 91 as long;" [0, 0] (num 91))
    (all "[[1, 2], [3, 4], [5, 7]]" (.array [ints [1, 2], ints [3, 4], ints [5, 7]])) (all "[[7, 2], [8, 4], [9, 7]]" (.array [ints [7, 2], ints [8, 4], ints [9, 7]])),
  listed "words" (part "@[0] = \"zz\";" [0] (txt "zz")) (part "@[1] = \"yyy\";" [1] (txt "yyy")) (all "[\"x\", \"\"]" (.array [txt "x", txt ""])) (all "[\"\", \"w\"]" (.array [txt "", txt "w"])),
  listed "points" (part "@[1].y = 90;" [1, 1] (num 90)) (part "@[0].x = 91;" [0, 0] (num 91))
    (all s!"[{ptSource 92 93}, {ptSource 94 95}]" (.array [pt 92 93, pt 94 95])) (all s!"[{ptSource 5 6}, {ptSource 7 8}]" (.array [pt 5 6, pt 7 8])) ]

/-- 数を並べる文（`n` 個の要素の全てを、空白で区切って `s` へ足す） -/
def cellsView (v : String) (n : Nat) : List String := [s!"for (int i = 0; i < {n}; i++) \{ if (i > 0) \{ s = s + \" \"; } s = s + \"\{{v}[i]}\"; }"]

/-- 1から始まる数の並び -/
def upTo (n : Nat) (from_ : Int := 1) : List Int := (List.range n).map fun (i : Nat) => from_ + (i : Int)

/-- 大きさと形で、コピーの方法が変わる型と、一覧に無い種類の型 -/
def otherSubjects : List Subject :=
  let zeroNum : Zero.Ty := .num
  let new (tag type : String) (decls : List String) (source : String) (value : Zero.Value) (view : List String) : Kind :=
    { tag, type, family := .aggregate, ty := zeroNum, decls, source, value, view }
  let nums (xs : List Int) : Zero.Value := .seq (xs.map .num)
  [ -- 3バイト
    subject (new "rgb" "Rgb" ["struct Rgb { utiny r; utiny g; utiny b; }"] "Rgb { r: 200, g: 201, b: 202 }" (.struct [.num 200, .num 201, .num 202]) ["return \"({v.r} {v.g} {v.b})\";"])
      (part "@.g = 90 as utiny;" [1] (num 90)) (part "@.b = 91 as utiny;" [2] (num 91)) (all "Rgb { r: 1, g: 2, b: 3 }" (.struct [num 1, num 2, num 3])) (all "Rgb { r: 4, g: 5, b: 6 }" (.struct [num 4, num 5, num 6])),
    -- 値で渡せる、いちばん大きい構造体（16バイト）
    subject (new "pair" "Pair" ["struct Pair { long a; long b; }"] "Pair { a: -5000000001, b: 5000000002 }" (.struct [.num (-5000000001), .num 5000000002]) ["return \"({v.a} {v.b})\";"])
      (part "@.b = 90 as long;" [1] (num 90)) (part "@.a = 91 as long;" [0] (num 91)) (all "Pair { a: 1, b: 2 }" (pt 1 2)) (all "Pair { a: 3, b: 4 }" (pt 3 4)),
    -- 128バイトを超える構造体
    subject (new "wide" "Wide" ["struct Wide { long[20] cells; string s; int last; }"] s!"Wide \{ cells: {list (upTo 20 5000000001)}, s: \"w\", last: -1 }"
        (.struct [nums (upTo 20 5000000001), .text "w", .num (-1)]) (["string s = \"(<\";"] ++ cellsView "v.cells" 20 ++ ["return s + \"> {v.s.len()}:{v.s} {v.last})\";"]))
      (part "@.cells[19] = 90 as long;" [0, 19] (num 90)) (part "@.last = 91;" [2] (num 91))
      (all s!"Wide \{ cells: {list (upTo 20)}, s: \"\", last: 2 }" (.struct [ints (upTo 20), txt "", num 2])) (all s!"Wide \{ cells: {list (upTo 20 31)}, s: \"q\", last: 3 }" (.struct [ints (upTo 20 31), txt "q", num 3])),
    -- 128バイトを超える固定長配列
    subject (new "table" "int[40]" [] (list (upTo 40)) (nums (upTo 40)) (["string s = \"<\";"] ++ cellsView "v" 40 ++ ["return s + \">\";"]))
      (part "@[39] = 90;" [39] (num 90)) (part "@[0] = 91;" [0] (num 91)) (all (list (upTo 40 101)) (ints (upTo 40 101))) (all (list (upTo 40 201)) (ints (upTo 40 201))),
    -- ジェネリック構造体
    subject (new "cell" "Cell<long>" ["struct Cell<T> { T v; int n; }"] "Cell<long> { v: 5000000001, n: 4 }" (.struct [.num 5000000001, .num 4]) ["return \"({v.v} {v.n})\";"])
      (part "@.v = 90 as long;" [0] (num 90)) (part "@.n = 91;" [1] (num 91)) (all "Cell<long> { v: 1, n: 2 }" (pt 1 2)) (all "Cell<long> { v: 3, n: 4 }" (pt 3 4)),
    -- ジェネリックenum
    wholly (new "maybe" "Option<int>" [] "Option::Some(3)" (.variant 1 (some (.num 3))) ["match (v) {", "    Option::Some(n) => { return \"v1 {n}\"; }", "    Option::None => { return \"v0\"; }", "}"])
      [("Option::Some(5)", .variant 1 [num 5]), ("Option::None", .variant 0 []), ("Option::Some(7)", .variant 1 [num 7]), ("Option::None", .variant 0 [])],
    -- 関数ポインタのフィールドを持つ構造体
    subject (new "hook" "Hook" ["int plus_one(int n) { return n + 1; }", "int plus_two(int n) { return n + 2; }", "int plus_ten(int n) { return n + 10; }", "struct Hook { int*(int) f; int n; }"]
        "Hook { f: plus_one, n: 5 }" (.struct [.num 101, .num 5]) ["int*(int) f = v.f;", "int m = f(100);", "return \"({m} {v.n})\";"])
      (part "@.n = 90;" [1] (num 90)) (part "@.f = plus_two;" [0] (num 102)) (all "Hook { f: plus_ten, n: 7 }" (pt 110 7)) (all "Hook { f: plus_two, n: 8 }" (pt 102 8)) ]

/-- スライスを持たない型の全て（複製は、元と独立している） -/
def subjects : List Subject := listedSubjects ++ otherSubjects

/-- 名前で選んだ型 -/
def subjectOf (tag : String) : Subject := (subjects.find? (·.kind.tag == tag)).getD default

/-- 場所や書き方を変えるときに使う、代表の型 -/
def mainSubjects : List Subject := ["int", "long", "double", "string", "pointer", "rgb", "pair", "big", "wide", "num", "shape", "crate", "trio", "points", "cell", "hook"].map subjectOf

/-- `Bag` の値 -/
def bagOf (id : Int) (items : List Int) (tag : String) : Value := .struct [num id, .elems (items.map num), txt tag]
def bagCode (id : Int) (items : List Int) (tag : String) : String := s!"Bag \{ id: {id}, items: {list items}, tag: \"{tag}\" }"
def bagDecl : String := "struct Bag { int id; int[] items; string tag; }"
def bagText : String := fn "string bag_text(Bag v)" ["string s = \"({v.id} <\";", "for (int i = 0; i < v.items.len(); i++) { if (i > 0) { s = s + \" \"; } s = s + \"{v.items[i]}\"; }", "return s + \"> {v.tag.len()}:{v.tag})\";"]

/-- スライスのフィールドを持つ構造体と、それを含む型（素の複製は、スライスのデータを共有する） -/
def sharers : List Subject :=
  let new (tag type : String) (decls : List String) (source : String) (view : List String) : Kind :=
    { tag, type, family := .aggregate, ty := .slice, decls := [bagDecl, bagText] ++ decls, source, value := .null, view }
  let push (code : String) (path : List Nat) (n : Int) : Change := { code, path, value := num n, push := true }
  [ { kind := new "bag" "Bag" [] (bagCode 1 [5, 6] "t") ["return bag_text(v);"], first := bagOf 1 [5, 6] "t"
      steps := [(true, part "@.items[0] = 90;" [1, 0] (num 90)), (false, push "@.items.push(91);" [1] 91), (true, push "@.items.push(92);" [1] 92), (false, part "@.id = 93;" [0] (num 93)),
        (false, all (bagCode 2 [7] "u") (bagOf 2 [7] "u")), (true, all (bagCode 3 [] "") (bagOf 3 [] ""))] },
    { kind := new "nest" "Nest" ["struct Nest { tiny t; Bag inner; int n; }"] s!"Nest \{ t: 4, inner: {bagCode 1 [5, 6] "t"}, n: 9 }" ["return \"({v.t} \" + bag_text(v.inner) + \" {v.n})\";"]
      first := .struct [num 4, bagOf 1 [5, 6] "t", num 9]
      steps := [(true, part "@.inner.items[1] = 90;" [1, 1, 1] (num 90)), (false, push "@.inner.items.push(91);" [1, 1] 91), (true, part "@.n = 92;" [2] (num 92)),
        (false, part s!"@.inner = {bagCode 2 [7] "u"};" [1] (bagOf 2 [7] "u")), (true, part "@.inner.tag = \"z\";" [1, 2] (txt "z"))] },
    { kind := new "bags" "Bag[2]" [] s!"[{bagCode 1 [5, 6] "t"}, {bagCode 2 [7] "u"}]" ["return \"<\" + bag_text(v[0]) + \" \" + bag_text(v[1]) + \">\";"], first := .array [bagOf 1 [5, 6] "t", bagOf 2 [7] "u"]
      steps := [(true, part "@[1].items[0] = 90;" [1, 1, 0] (num 90)), (false, push "@[0].items.push(91);" [0, 1] 91), (true, part "@[1].id = 92;" [1, 0] (num 92)),
        (false, part s!"@[0] = {bagCode 3 [8, 9] "s"};" [0] (bagOf 3 [8, 9] "s"))] } ]

-- 型の名前は重ならない
#guard (dedup ((subjects ++ sharers).map (·.kind.tag))).length == (subjects ++ sharers).length
-- 値の表記は、型の一覧の表記と同じである
#guard subjects.all fun s => show_ s.first == render s.kind.value
-- どの型にも、複製の側と元の側の書き換えがある
#guard (subjects ++ sharers).all fun s => s.steps.any (·.1) && s.steps.any fun t => !t.1
-- 代表の型は、どれも、一覧にある
#guard mainSubjects.all fun s => s.kind.tag != ""

end CmVerify.Items.Cm.Life03
