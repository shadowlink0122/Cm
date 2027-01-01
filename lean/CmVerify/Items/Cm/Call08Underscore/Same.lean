import CmVerify.Items.Cm.Call08Underscore.Pairs

/-!
# CM-CALL-08 の、リンクでの名前が同じになる2つの定義

- `reject_same_<組>`: 片方が黙って置き換わらずに、2つの定義の名前を示したコンパイルエラーになる
- `undecided_same_<組>`: 名前の端の `_` のために、つないだ名前が同じになる組は、コンパイルエラーになるか、2つの定義がそれぞれ使われる
- `same_<組>`: リンクでの名前が同じになりそうでも、別の名前になる組
-/

namespace CmVerify.Items.Cm.Call08Underscore

def same (name : String) (decls body : List String) (names : List String) : ExecCase :=
  { name := s!"reject_same_{name}", decls, body, expect := [], ending := .reject (["error: ", "is defined more than once"] ++ names) }

def sameCases : List ExecCase := [
  same "method_namespace" ["struct Holder1 { int x; }", "impl Holder1 { int method() { return self.x; } }", "namespace Holder1 { int method() { return 100; } }"] ["Holder1 h = Holder1{x: 7};", say "{h.method()} {Holder1::method()}"] ["Holder1.method"],
  same "method_namespace_first" ["namespace Holder2 { int method() { return 100; } }", "struct Holder2 { int x; }", "impl Holder2 { int method() { return self.x; } }"] ["Holder2 h = Holder2{x: 7};", say "{h.method()} {Holder2::method()}"] ["Holder2.method"],
  same "static_namespace" ["struct Holder3 { int x; }", "impl Holder3 { static int method() { return 1; } }", "namespace Holder3 { int method() { return 100; } }"] [say "{Holder3::method()}"] ["Holder3.method"],
  same "constructor_method" ["struct Holder4 { int x; }", "impl Holder4 { self(int v) { self.x = v; } }", "impl Holder4 { void ctor(int v) { self.x = v * 10; } }"] ["Holder4 h(7);", say "{h.x}"] ["Holder4"],
  same "destructor_method" ["struct Holder5 { int x; }", "impl Holder5 { ~self() { println(\"gone\"); } }", "impl Holder5 { void dtor() { println(\"called\"); } }"] ["Holder5 h = Holder5{x: 7};", say "{h.x}"] ["Holder5"],
  same "destructor_namespace" ["struct Holder6 { int x; }", "impl Holder6 { ~self() { println(\"gone\"); } }", "namespace Holder6 { void dtor() { println(\"called\"); } }"] ["Holder6 h = Holder6{x: 7};", say "{h.x}"] ["Holder6"],
  same "constructor_namespace" ["struct Holder7 { int x; }", "impl Holder7 { self(int v) { self.x = v; } }", "namespace Holder7 { int ctor(int v) { return v; } }"] ["Holder7 h(7);", say "{h.x}"] ["Holder7"],
  same "interface_namespace" ["interface Show8 { int id(); }", "struct Holder8 { int x; }", "impl Holder8 for Show8 { int id() { return self.x; } }", "namespace Holder8 { int id() { return 100; } }"] ["Holder8 h = Holder8{x: 7};", say "{h.id()} {Holder8::id()}"] ["Holder8.id"],
  same "enum_namespace" ["interface Show9 { int id(); }", "enum Holder9 { Red, Blue }", "impl Holder9 for Show9 { int id() { return 1; } }", "namespace Holder9 { int id() { return 100; } }"] ["Holder9 h = Holder9::Blue;", say "{h.id()}"] ["Holder9.id"] ]

def openSame (name : String) (decls body : List String) (out : List String) : ExecCase :=
  { name := s!"undecided_same_{name}", decls, body, expect := out.map fun l => .exact l "2つの定義が、それぞれ使われる", ending := .rejectOr ["error: ", "is defined more than once"] }

def openCases : List ExecCase := [
  openSame "method_edges" ["struct Twin1 { int v; }", "struct Twin1_ { int v; }", "impl Twin1 { int _x() { return self.v; } }", "impl Twin1_ { int x() { return self.v * 10; } }"] ["Twin1 a = Twin1{v: 1};", "Twin1_ b = Twin1_{v: 2};", say "{a._x()} {b.x()}"] ["1 20"],
  openSame "static_edges" ["struct Twin2 { int v; }", "struct Twin2_ { int v; }", "impl Twin2 { static int _x() { return 1; } }", "impl Twin2_ { static int x() { return 2; } }"] [say "{Twin2::_x()} {Twin2_::x()}"] ["1 2"],
  openSame "namespace_edges" ["namespace twin3 { int _x() { return 1; } }", "namespace twin3_ { int x() { return 2; } }"] [say "{twin3::_x()} {twin3_::x()}"] ["1 2"] ]

def apartCases : List ExecCase := [
  { name := "same_apart_function", decls := ["struct Near1 { int x; }", "impl Near1 { self(int v) { self.x = v; } ~self() { println(\"gone {self.x}\"); } }", "int Near1_ctor(int v) { return v * 10; }", "int Near1_dtor() { return 3; }"]
    body := ["Near1 h(7);", say "{h.x} {Near1_ctor(2)} {Near1_dtor()}"], expect := [.exact "7 20 3" "コンストラクタとデストラクタに似た名前の関数", .exact "gone 7" "デストラクタが1回だけ実行される"] },
  { name := "same_apart_method", decls := ["struct Near2 { int x; }", "impl Near2 { self(int v) { self.x = v; } int construct() { return self.x + 1; } int destroy() { return self.x + 2; } }"]
    body := ["Near2 h(7);", say "{h.construct()} {h.destroy()}"], expect := [.exact "8 9" "コンストラクタとデストラクタの名前でないメソッド"] } ]

end CmVerify.Items.Cm.Call08Underscore
