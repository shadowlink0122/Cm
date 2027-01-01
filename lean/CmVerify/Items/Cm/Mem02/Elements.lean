import CmVerify.Item

/-!
# CM-MEM-02 のうち、配列リテラルの要素の型の検査

`docs/tutorials/ja/basics/arrays.md` の「要素の型検査」は、配列リテラルの各要素が、宣言した要素の型と互換でなければならず、合わない型を混ぜるとコンパイルエラーになると定めている。
合わない型の組は、`docs/design/CANONICAL_SPEC.md` の10.3節の表（`int` と `char`、`int` と `bool`、数値と `string` の変換には `as` が要る）から選ぶ。

- `reject_element_<場所>_<型>_<要素>`: 要素の1つだけが、合わない型の値のもの
- `accept_element_<場所>_<型>_<要素>`: 同じ場所の、その要素も合う型の値のもの

同じ節は、多次元の配列の内側の要素も、再帰的に検査すると定めている。
-/

namespace CmVerify.Items.Cm.Mem02

/-- 要素の型と、合う値、合わない値 -/
structure ElemKind where
  tag : String
  type : String
  /-- 合う値の式と、出力する文字列（2つ） -/
  one : String × String
  two : String × String
  /-- 合わない値の式 -/
  bad : String
  /-- 値 `v` を文字列にする式 -/
  shown : String := "\"{v}\""
  decls : List String := []

/-- 全ての場所で確かめる組 -/
def mainKinds : List ElemKind := [
  { tag := "int_string", type := "int", one := ("11", "11"), two := ("22", "22"), bad := "\"x\"" },
  { tag := "string_int", type := "string", one := ("\"a\"", "a"), two := ("\"b\"", "b"), bad := "5" } ]

/-- 主な場所だけで確かめる組 -/
def otherKinds : List ElemKind := [
  { tag := "int_char", type := "int", one := ("11", "11"), two := ("22", "22"), bad := "'x'" },
  { tag := "int_bool", type := "int", one := ("11", "11"), two := ("22", "22"), bad := "true" },
  { tag := "bool_int", type := "bool", one := ("true", "true"), two := ("false", "false"), bad := "5" },
  { tag := "char_int", type := "char", one := ("'a'", "a"), two := ("'b'", "b"), bad := "5" },
  { tag := "char_string", type := "char", one := ("'a'", "a"), two := ("'b'", "b"), bad := "\"x\"" },
  { tag := "double_string", type := "double", one := ("1.5", "1.5"), two := ("2.5", "2.5"), bad := "\"x\"" },
  { tag := "double_bool", type := "double", one := ("1.5", "1.5"), two := ("2.5", "2.5"), bad := "true" },
  { tag := "struct_int", type := "Spot", one := ("Spot{at: 11}", "11"), two := ("Spot{at: 22}", "22"), bad := "5", shown := "\"{v.at}\"", decls := ["struct Spot { int at; }"] },
  { tag := "enum_string", type := "Hue", one := ("Hue::Red", "red"), two := ("Hue::Blue", "blue"), bad := "\"x\"", shown := "v == Hue::Red ? \"red\" : \"blue\"", decls := ["enum Hue { Red, Blue }"] } ]

/-- 配列リテラルを書く場所。`#T` は要素の型、`#L` は調べるリテラル、`#G` は合うリテラル、`#N` は検査ごとに違う名前の部分 -/
structure Slot where
  name : String
  decls : List String := []
  body : List String

def slots : List Slot :=
  let held := "struct Held#N { #T[2] items; }"
  [ { name := "local", body := ["#T[2] a = #L;", "show#N(a);"] },
    { name := "static", body := ["static #T[2] a = #L;", "show#N(a);"] },
    { name := "const", body := ["const #T[2] a = #L;", "show#N(a);"] },
    { name := "global", decls := ["#T[2] g_a#N = #L;"], body := ["show#N(g_a#N);"] },
    { name := "const_global", decls := ["const #T[2] G_A#N = #L;"], body := ["show#N(G_A#N);"] },
    { name := "assign", body := ["#T[2] a = #G;", "a = #L;", "show#N(a);"] },
    { name := "field_assign", decls := [held], body := ["Held#N h = Held#N{items: #G};", "h.items = #L;", "show#N(h.items);"] },
    { name := "row_assign", body := ["#T[2][2] rows = [#G, #G];", "rows[1] = #L;", "show#N(rows[1]);"] },
    { name := "argument", body := ["show#N(#L);"] },
    { name := "method", decls := ["struct Tool#N { int k; }", "impl Tool#N {\n    void take(#T[2] a) { show#N(a); }\n}"], body := ["Tool#N t;", "t.take(#L);"] },
    { name := "static_method", decls := ["struct Tool#N { int k; }", "impl Tool#N {\n    static void take(#T[2] a) { show#N(a); }\n}"], body := ["Tool#N::take(#L);"] },
    { name := "constructor", decls := [held, "impl Held#N {\n    self(#T[2] a) { self.items = a; }\n}"], body := ["Held#N h(#L);", "show#N(h.items);"] },
    { name := "default", decls := ["void take#N(#T[2] a = #L) { show#N(a); }"], body := ["take#N();"] },
    { name := "return", decls := ["#T[2] make#N() { return #L; }"], body := ["#T[2] a = make#N();", "show#N(a);"] },
    { name := "field", decls := [held], body := ["Held#N h = Held#N{items: #L};", "show#N(h.items);"] },
    { name := "nested", body := ["#T[2][2] rows = [#G, #L];", "show#N(rows[1]);"] },
    { name := "nested_argument", decls := ["void take#N(#T[2][2] a) { show#N(a[1]); }"], body := ["take#N([#G, #L]);"] },
    { name := "push", body := ["#T[2][] all = [];", "all.push(#L);", "show#N(all[0]);"] },
    { name := "payload", decls := ["typedef Row#N = #T[2];", "enum Pack#N { Items(Row#N), Empty }"], body := ["Pack#N p = Pack#N::Items(#L);", "match (p) {", "    Pack#N::Items(x) => show#N(x),", "    Pack#N::Empty => println(\"empty\"),", "}"] },
    { name := "slice_local", body := ["#T[] a = #L;", "show_all#N(a);"] },
    { name := "slice_assign", body := ["#T[] a = #G;", "a = #L;", "show_all#N(a);"] },
    { name := "slice_argument", body := ["show_all#N(#L);"] },
    { name := "slice_return", decls := ["#T[] make#N() { return #L; }"], body := ["#T[] a = make#N();", "show_all#N(a);"] },
    { name := "slice_field", decls := ["struct Held#N { #T[] items; }"], body := ["Held#N h = Held#N{items: #L};", "show_all#N(h.items);"] } ]

/-- 主な場所 -/
def mainSlots : List String := ["local", "global", "assign", "argument", "return", "slice_argument"]

/-- 1つの場所と型の、1つのプログラム（`first` は、合わない値を先頭に置くか） -/
def elementCase (s : Slot) (k : ElemKind) (first good : Bool) : ExecCase :=
  let id := s!"_{s.name}_{k.tag}" ++ (if first then "_first" else "")
  let lit := fun (a b : String) => s!"[{a}, {b}]"
  let used := if good then lit k.one.1 k.two.1 else if first then lit k.bad k.two.1 else lit k.one.1 k.bad
  let fill := fun (t : String) => (((t.replace "#T" k.type).replace "#L" used).replace "#G" (lit k.two.1 k.one.1)).replace "#N" id
  let text := s!"string text{id}({k.type} v) \{ return {k.shown}; }"
  let shows := if s.name.startsWith "slice_" then s!"void show_all{id}({k.type}[] a) \{ println(text{id}(a[0])); println(text{id}(a[1])); println(\"\{a.len()}\"); }"
    else s!"void show{id}({k.type}[2] a) \{ println(text{id}(a[0])); println(text{id}(a[1])); }"
  let lines := [.exact k.one.2 "1つ目の要素", .exact k.two.2 "2つ目の要素"] ++ (if s.name.startsWith "slice_" then [.exact "2" "スライスの長さ"] else [])
  { name := (if good then "accept" else "reject") ++ s!"_element{id}", decls := k.decls ++ [text, shows] ++ s.decls.map fill, body := s.body.map fill
    expect := if good then lines else [], ending := if good then .normal else .reject ["error: "] }

/-- 確かめる場所と型の組 -/
def elementPairs : List (Slot × ElemKind × Bool) :=
  (slots.flatMap fun s => mainKinds.map fun k => (s, k, false)) ++ ((slots.filter fun s => mainSlots.contains s.name).flatMap fun s => otherKinds.map (fun k => (s, k, false)) ++ mainKinds.map fun k => (s, k, true))

def elementRefusals : List ExecCase := elementPairs.map fun (s, k, first) => elementCase s k first false
/-- 正しい形（先頭に合わない値を置く組は、もう一方の組と同じ形になるので、作らない） -/
def elementAccepted : List ExecCase := (elementPairs.filter fun (_, _, first) => !first).map fun (s, k, first) => elementCase s k first true

/-- 正しい形は、要素の型ごとに分ける（値で受け渡す配列の、要素の型が違う関数を、1つのプログラムに並べない） -/
def elementBatches : List Batch :=
  (mainKinds ++ otherKinds).map (fun k => { name := s!"element-{k.tag}", cases := (elementPairs.filter fun (_, k', first) => k'.tag == k.tag && !first).map fun (s, k, first) => elementCase s k first true }) ++
  [{ name := "element-refused", cases := elementRefusals }]

#guard (elementBatches.map (·.cases.length)).foldl (· + ·) 0 == elementRefusals.length + elementAccepted.length

end CmVerify.Items.Cm.Mem02
