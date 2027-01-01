import CmVerify.Items.Cm.Cond01.Targets

/-!
# CM-COND-01 の、`#[target(…)]` を付ける宣言の種類

- `kind_<種類>_<順>`: native版とjs版を、両方の順（`first` はnative版が先、`last` はnative版が後）で並べて、native版が使われること
- `kind_<種類>_absent`: js版だけを書き、その中で、宣言の無い関数や型を使う（型検査より前に取り除くので、コンパイルできる）
- `kind_test_`: `#[test]` を付けた関数（テストのときだけ残る）
- `reject_kind_<種類>`: js版だけを書いた宣言を使うと、コンパイルエラーになる
-/

namespace CmVerify.Items.Cm.Cond01

/-- 宣言の種類（`t` は、名前に足す字） -/
structure Kind where
  name : String
  /-- 属性を付けない、共通の宣言（`tail` は、版の後ろに書く宣言） -/
  base : String → List String := fun _ => []
  tail : String → List String := fun _ => []
  /-- native版とjs版 -/
  ours : String → String
  theirs : String → String
  /-- 宣言のまとまりの中に書く種類の、囲みの始まりと終わり -/
  wrap : String → Option (String × String) := fun _ => none
  body : String → List String
  out : List String
  /-- js版だけを書くときの、宣言の無い名前を使う中身（使えない種類では、空にする） -/
  broken : String → String := fun _ => ""
  deriving Inhabited

def kinds : List Kind := [
  { name := "function", ours := fun t => s!"int pick_{t}() \{ return 1; }", theirs := fun t => s!"int pick_{t}() \{ return 2; }", body := fun t => [show' s!"\{pick_{t}()}"], out := ["1"], broken := fun t => s!"string pick_{t}() \{ return document_title(); }" },
  { name := "function_type", ours := fun t => s!"int wide_{t}() \{ return 7; }", theirs := fun t => s!"string wide_{t}() \{ return \"js\"; }", body := fun t => [s!"int n = wide_{t}();", show' "{n}"], out := ["7"], broken := fun t => s!"Document wide_{t}(Window w) \{ return w.document; }" },
  { name := "function_export", ours := fun t => s!"export int shown_{t}() \{ return 1; }", theirs := fun t => s!"export int shown_{t}() \{ return 2; }", body := fun t => [show' s!"\{shown_{t}()}"], out := ["1"], broken := fun t => s!"export string shown_{t}() \{ return document_title(); }" },
  { name := "function_static", ours := fun t => s!"static int near_{t}() \{ return 1; }", theirs := fun t => s!"static int near_{t}() \{ return 2; }", body := fun t => [show' s!"\{near_{t}()}"], out := ["1"], broken := fun t => s!"static string near_{t}() \{ return document_title(); }" },
  { name := "generic", ours := fun t => s!"<T> int count_{t}(T a) \{ return 1; }", theirs := fun t => s!"<T> int count_{t}(T a) \{ return 2; }", body := fun t => [show' s!"\{count_{t}(5)} \{count_{t}(1.5)}"], out := ["1 1"], broken := fun t => s!"<T> T count_{t}(T a) \{ return missing_function(a); }" },
  { name := "struct", ours := fun t => s!"struct Spot_{t} \{ int x; }", theirs := fun t => s!"struct Spot_{t} \{ string s; long x; }", body := fun t => [s!"Spot_{t} p = Spot_{t}\{x: 5};", show' ("{p.x} {sizeof(Spot_" ++ t ++ ")}")], out := ["5 4"], broken := fun t => s!"struct Spot_{t} \{ Window w; }" },
  { name := "struct_generic", ours := fun t => s!"struct Cell_{t}<T> \{ T v; }", theirs := fun t => s!"struct Cell_{t}<T> \{ T v; long w; }", body := fun t => [s!"Cell_{t}<int> p = Cell_{t}<int>\{v: 5};", show' ("{p.v} {sizeof(Cell_" ++ t ++ "<int>)}")], out := ["5 4"], broken := fun t => s!"struct Cell_{t}<T> \{ T v; Window w; }" },
  { name := "enum", ours := fun t => s!"enum Hue_{t} \{ Red, Blue }", theirs := fun t => s!"enum Hue_{t} \{ Red, Green, Blue }", body := fun t => [show' ("{Hue_" ++ t ++ "::Blue as int}")], out := ["1"], broken := fun t => s!"enum Hue_{t} \{ Red(Window), Blue }" },
  { name := "typedef", ours := fun t => s!"typedef Word_{t} = int;", theirs := fun t => s!"typedef Word_{t} = long;", body := fun t => [s!"Word_{t} v = 9;", show' "{sizeof(v)} {v}"], out := ["4 9"], broken := fun t => s!"typedef Word_{t} = Window;" },
  { name := "const", ours := fun t => s!"const int LIMIT_{t} = 3;", theirs := fun t => s!"const int LIMIT_{t} = 5;", body := fun t => [s!"int[LIMIT_{t}] a;", show' ("{a.len()} {LIMIT_" ++ t ++ "}")], out := ["3 3"], broken := fun t => s!"const int LIMIT_{t} = MISSING_LIMIT;" },
  { name := "global", ours := fun t => s!"int cell_{t} = 41;", theirs := fun t => s!"int cell_{t} = 42;", body := fun t => [s!"cell_{t} = cell_{t} + 1;", show' s!"\{cell_{t}}"], out := ["42"], broken := fun t => s!"string cell_{t} = document_title();" },
  { name := "interface", ours := fun t => s!"interface Probe_{t} \{ int base(); }", theirs := fun t => s!"interface Probe_{t} \{ int base(); int extra(); }"
    tail := fun t => [s!"struct Unit_{t} \{ int x; }", s!"impl Unit_{t} for Probe_{t} \{ int base() \{ return self.x; } }"], body := fun t => [s!"Probe_{t} p = Unit_{t}\{x: 4};", show' "{p.base()}"], out := ["4"] },
  { name := "impl", base := fun t => [s!"struct Gate_{t} \{ int x; }"], ours := fun t => s!"impl Gate_{t} \{ int read() \{ return self.x; } }", theirs := fun t => s!"impl Gate_{t} \{ int read() \{ return 0 - self.x; } }"
    body := fun t => [s!"Gate_{t} g = Gate_{t}\{x: 6};", show' "{g.read()}"], out := ["6"], broken := fun t => s!"impl Gate_{t} \{ string read() \{ return document_title(); } }" },
  { name := "impl_for", base := fun t => [s!"interface Ask_{t} \{ int ask(); }", s!"struct Desk_{t} \{ int x; }"], ours := fun t => s!"impl Desk_{t} for Ask_{t} \{ int ask() \{ return self.x; } }", theirs := fun t => s!"impl Desk_{t} for Ask_{t} \{ int ask() \{ return 0 - self.x; } }"
    body := fun t => [s!"Desk_{t} d = Desk_{t}\{x: 6};", s!"Ask_{t} g = d;", show' "{g.ask()}"], out := ["6"], broken := fun t => s!"impl Desk_{t} for Ask_{t} \{ int ask() \{ return missing_function(self); } }" },
  { name := "method", base := fun t => [s!"struct Lamp_{t} \{ int x; }"], wrap := fun t => some (s!"impl Lamp_{t} \{", "}"), ours := fun _ => "int read() { return self.x; }", theirs := fun _ => "int read() { return 0 - self.x; }"
    body := fun t => [s!"Lamp_{t} g = Lamp_{t}\{x: 6};", show' "{g.read()}"], out := ["6"], broken := fun _ => "string read() { return document_title(); }" },
  { name := "method_static", base := fun t => [s!"struct Rack_{t} \{ int x; }"], wrap := fun t => some (s!"impl Rack_{t} \{", "}"), ours := fun _ => "static int base() { return 1; }", theirs := fun _ => "static int base() { return 2; }"
    body := fun t => [show' s!"\{Rack_{t}::base()}"], out := ["1"], broken := fun _ => "static string base() { return document_title(); }" },
  { name := "method_for", base := fun t => [s!"interface Tell_{t} \{ int tell(); }", s!"struct Horn_{t} \{ int x; }"], wrap := fun t => some (s!"impl Horn_{t} for Tell_{t} \{", "}"), ours := fun _ => "int tell() { return self.x; }", theirs := fun _ => "int tell() { return 0 - self.x; }"
    body := fun t => [s!"Horn_{t} h = Horn_{t}\{x: 6};", s!"Tell_{t} g = h;", show' "{g.tell()}"], out := ["6"] },
  { name := "inner_function", wrap := fun t => some (s!"namespace depot_{t} \{", "}"), ours := fun _ => "int near() { return 1; }", theirs := fun _ => "int near() { return 2; }", body := fun t => [show' s!"\{depot_{t}::near()}"], out := ["1"], broken := fun _ => "string near() { return document_title(); }" },
  { name := "inner_struct", wrap := fun t => some (s!"namespace store_{t} \{", "}"), ours := fun _ => "struct Item { int x; }", theirs := fun _ => "struct Item { string x; }", body := fun t => [s!"store_{t}::Item p = store_{t}::Item\{x: 5};", "int n = p.x + 1;", show' "{n}"], out := ["6"], broken := fun _ => "struct Item { Window w; }" },
  { name := "extern", ours := fun _ => "extern \"C\" int abs(int x);", theirs := fun _ => "extern \"C\" int abs(int x, int y);", body := fun _ => [show' "{abs(-3)}"], out := ["3"] },
  { name := "extern_block", ours := fun _ => "extern \"C\" { int abs(int x); }", theirs := fun _ => "extern \"C\" { int abs(int x, int y); }", body := fun _ => [show' "{abs(-3)}"], out := ["3"] },
  { name := "extern_inner", wrap := fun _ => some ("extern \"C\" {", "}"), ours := fun _ => "int abs(int x);", theirs := fun _ => "int abs(int x, int y);", body := fun _ => [show' "{abs(-3)}"], out := ["3"] },
  { name := "use_inner", wrap := fun _ => some ("use libc {", "}"), ours := fun _ => "int abs(int x);", theirs := fun _ => "int abs(int x, int y);", body := fun _ => [show' "{abs(-3)}"], out := ["3"] },
  { name := "use_block", ours := fun _ => "use libc { int abs(int x); }", theirs := fun _ => "use js { int abs(int x, int y); }", body := fun _ => [show' "{abs(-3)}"], out := ["3"], broken := fun _ => "use js { void alert(string s); }" },
  { name := "macro", ours := fun t => s!"macro int SIZE_{t} = 4;", theirs := fun t => s!"macro int SIZE_{t} = 9;", body := fun t => [show' s!"\{SIZE_{t}}"], out := ["4"], broken := fun t => s!"macro Window SIZE_{t} = missing_function();" },
  { name := "constexpr", ours := fun t => s!"constexpr int fixed_{t}() \{ return 1; }", theirs := fun t => s!"constexpr int fixed_{t}() \{ return 2; }", body := fun t => [show' s!"\{fixed_{t}()}"], out := ["1"], broken := fun t => s!"constexpr string fixed_{t}() \{ return document_title(); }" },
  { name := "namespace", ours := fun t => s!"namespace port_{t} \{ int near() \{ return 1; } }", theirs := fun t => s!"namespace port_{t} \{ int near() \{ return 2; } }", body := fun t => [show' s!"\{port_{t}::near()}"], out := ["1"], broken := fun t => s!"namespace port_{t} \{ string near() \{ return document_title(); } }" },
  { name := "operator", base := fun t => [s!"struct Coin_{t} \{ int v; }"], wrap := fun t => some (s!"impl Coin_{t} for Add \{", "}"), ours := fun t => s!"operator Coin_{t} +(Coin_{t} other) \{ return Coin_{t}\{v: self.v + other.v}; }", theirs := fun t => s!"operator Coin_{t} +(Coin_{t} other) \{ return Coin_{t}\{v: 100}; }"
    body := fun t => [s!"Coin_{t} a = Coin_{t}\{v: 3};", s!"Coin_{t} b = Coin_{t}\{v: 4};", s!"Coin_{t} c = a + b;", show' "{c.v}"], out := ["7"] },
  { name := "declarator", ours := fun t => s!"struct Tile_{t} \{ int x; } tile_{t};", theirs := fun t => s!"struct Tile_{t} \{ long x; long y; } tile_{t};", body := fun t => [s!"tile_{t}.x = 5;", show' ("{tile_" ++ t ++ ".x} {sizeof(Tile_" ++ t ++ ")}")], out := ["5 4"], broken := fun t => s!"struct Tile_{t} \{ Window w; } tile_{t};" } ]

/-- 属性を付けた宣言を並べる（囲みがあれば、その中に書く） -/
def Kind.place (k : Kind) (t : String) (ds : List String) : List String :=
  match k.wrap t with
  | none => ds
  | some (a, z) => ["\n".intercalate ([a] ++ ds ++ [z])]

def kindCases : List ExecCase := kinds.flatMap fun k =>
  let ours := fun (t : String) => "#[target(native)]\n" ++ k.ours t
  let theirs := fun (t : String) => "#[target(js)]\n" ++ k.theirs t
  let expect := k.out.map fun l => Line.exact l "nativeの版だけが残る"
  let t := fun (s : String) => k.name ++ "_" ++ s
  [ { name := s!"kind_{k.name}_first", decls := k.base (t "first") ++ k.place (t "first") [ours (t "first"), theirs (t "first")] ++ k.tail (t "first"), body := k.body (t "first"), expect },
    { name := s!"kind_{k.name}_last", decls := k.base (t "last") ++ k.place (t "last") [theirs (t "last"), ours (t "last")] ++ k.tail (t "last"), body := k.body (t "last"), expect } ] ++
  if (k.broken "x").isEmpty then []
  else [{ name := s!"kind_{k.name}_absent", decls := k.base (t "absent") ++ k.place (t "absent") ["#[target(js)]\n" ++ k.broken (t "absent")], body := [show' "ok"], expect := [.exact "ok" "一致しない宣言は、型検査より前に取り除かれる"] }]

def testCases : List ExecCase := [
  { name := "kind_test_body", decls := ["#[test]\nvoid checks_page() { missing_function(document_title()); }"], body := [show' "ok"], expect := [.exact "ok" "`#[test]` の関数は、テストのときだけ残る"] },
  { name := "kind_test_same", decls := ["#[test]\nint chosen_test() { return 2; }", "int chosen_test() { return 1; }"], body := [show' "{chosen_test()}"], expect := [.exact "1" "`#[test]` の関数と、同じ名前の関数"] },
  { name := "kind_test_target", decls := ["#[test]\n#[target(native)]\nint chosen_both() { return 2; }", "#[target(native)]\nint chosen_both() { return 1; }"], body := [show' "{chosen_both()}"], expect := [.exact "1" "`#[test]` は、`#[target(native)]` と並べても、テストのときだけ残る"] },
  { name := "kind_test_symbol", decls := ["#ifdef TEST\nint chosen_symbol() { return 2; }\n#else\nint chosen_symbol() { return 1; }\n#end"], body := [show' "{chosen_symbol()}"], expect := [.exact "1" "`TEST` は、`cm compile` では定義されない"] } ]

/-- js版だけを書いた宣言を使う文 -/
def rejectKindCases : List ExecCase := (kinds.filter fun k => !["interface", "operator", "extern", "extern_block", "extern_inner", "use_inner"].contains k.name).map fun k =>
  let t := k.name ++ "_reject"
  { name := s!"reject_kind_{k.name}", decls := k.base t ++ k.place t ["#[target(js)]\n" ++ k.theirs t], body := k.body t, expect := [], ending := .reject ["error"] }

end CmVerify.Items.Cm.Cond01
