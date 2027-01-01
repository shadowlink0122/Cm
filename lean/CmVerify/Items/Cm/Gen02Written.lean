import CmVerify.Item

/-!
# CM-GEN-02 の、型引数の誤りを書く場所と、グローバル変数の型にだけ使う特殊化

- `reject_written_<誤り>_<書き方>`: 型引数の誤りは、型を直接書いても、`typedef` の別名を通しても、もとの型についてのコンパイルエラーになる（`docs/architecture/generics/instantiation-diagnostics.md`）
- `global_<形>_<型>`: グローバル変数の型にだけ使った特殊化も、正しい並びで置かれて、定数の初期値を読める（`docs/architecture/generics/monomorphization.md`）
-/

namespace CmVerify.Items.Cm.Gen02Written

def say (s : String) : String := s!"println(\"{s}\");"

/-- 型引数の誤り（`decls` は宣言、`ty` は誤りのある型、`names` は診断に含まれる名前） -/
structure Wrong where
  tag : String
  ty : String
  names : List String
  /-- ローカル変数の型に書いたときだけ、検査される誤りか（文書の「変数宣言での検証」） -/
  localOnly : Bool := false
  /-- 同じ決まりの別の型なので、4つの書き方だけを調べる -/
  brief : Bool := false
  deriving Inhabited

def base : List String := ["struct Pair<T, U> { T first; U second; }", "struct Box<T> { T v; }", "struct Spot { int x; }", "enum Either<T, U> { Left(T), Right(U) }", "enum Color { Red, Blue }", "typedef Num = int;", "interface Show { int id(); }"]

def wrongs : List Wrong := [
  { tag := "few", ty := "Pair<int>", names := ["Pair"] }, { tag := "many", ty := "Pair<int, int, int>", names := ["Pair"] }, { tag := "without", ty := "Pair", names := ["Pair"], localOnly := true },
  { tag := "unknown", ty := "Pair<int, Nope>", names := ["Nope"] }, { tag := "unknown_first", ty := "Box<Nope>", names := ["Nope"] }, { tag := "unknown_base", ty := "Nope<int>", names := ["Nope"] },
  { tag := "inner_few", ty := "Box<Pair<int>>", names := ["Pair"] }, { tag := "inner_many", ty := "Pair<int, Box<int, int>>", names := ["Box"] }, { tag := "inner_unknown", ty := "Box<Pair<int, Nope>>", names := ["Nope"] },
  { tag := "plain_struct", ty := "Spot<int>", names := ["Spot"] }, { tag := "plain_enum", ty := "Color<int>", names := ["Color"] }, { tag := "plain_alias", ty := "Num<int>", names := ["Num"] }, { tag := "plain_interface", ty := "Show<int>", names := ["Show"], brief := true },
  { tag := "enum_few", ty := "Either<int>", names := ["Either"] }, { tag := "enum_many", ty := "Either<int, int, int>", names := ["Either"], brief := true }, { tag := "enum_unknown", ty := "Either<int, Nope>", names := ["Nope"] },
  { tag := "option_many", ty := "Option<int, int>", names := ["Option"], brief := true }, { tag := "option_unknown", ty := "Option<Nope>", names := ["Nope"], brief := true }, { tag := "result_few", ty := "Result<int>", names := ["Result"], brief := true } ]

/-- 誤りのある型の書き方（宣言と、`main` の中の文） -/
def spellings (w : Wrong) : List (String × List String × List String) :=
  [("local", [], [s!"{w.ty} x;"]), ("alias", [s!"typedef Bad = {w.ty};"], ["Bad x;"]), ("alias_twice", [s!"typedef Bad = {w.ty};", "typedef Worse = Bad;"], ["Worse x;"])] ++
  if w.localOnly then [] else
    [("array", [], [s!"{w.ty}[2] x;"]), ("slice", [], [s!"{w.ty}[] x = [];"]), ("parameter", [s!"void take({w.ty} x) \{ }"], []), ("result", [s!"{w.ty} make() \{ {w.ty} x; return x; }"], []), ("field", [s!"struct Held \{ {w.ty} x; int y; }"], []), ("alias_parameter", [s!"typedef Bad = {w.ty};", "void take(Bad x) { }"], []), ("alias_field", [s!"typedef Bad = {w.ty};", "struct Held { Bad x; int y; }"], [])]

def wrongCases : List ExecCase := wrongs.flatMap fun w => ((spellings w).filter fun (how, _) => !w.brief || ["local", "alias", "parameter", "field"].contains how).map fun (how, decls, body) =>
  { name := s!"reject_written_{w.tag}_{how}", decls := base ++ decls, body := body ++ [say "ok"], expect := [], ending := .reject (["error: ", " --> "] ++ w.names) }

/-- スカラーの型と、2つの値（書き方と表示） -/
structure Value where
  tag : String
  ty : String
  one : String
  oneOut : String
  two : String
  twoOut : String
  deriving Inhabited

def values : List Value := [
  ⟨"tiny", "tiny", "-5", "-5", "127", "127"⟩, ⟨"utiny", "utiny", "250", "250", "1", "1"⟩, ⟨"short", "short", "-300", "-300", "32767", "32767"⟩, ⟨"ushort", "ushort", "65535", "65535", "2", "2"⟩, ⟨"int", "int", "-70000", "-70000", "2147483647", "2147483647"⟩,
  ⟨"long", "long", "5000000000", "5000000000", "-7", "-7"⟩, ⟨"double", "double", "2.5", "2.5", "-0.25", "-0.25"⟩, ⟨"float", "float", "1.5", "1.5", "-8.75", "-8.75"⟩, ⟨"bool", "bool", "true", "true", "false", "false"⟩, ⟨"string", "string", "\"ab\"", "ab", "\"\"", ""⟩]

/-- グローバル変数の形（`%T` は型、`%1` と `%2` は値、`%N` は検査ごとに違う名前）。型は `typedef` の別名で書く -/
def globalForms : List (String × List String × List String × (Value → List String)) := [
  ("single", ["struct Cell%N<T> { T v; int n; }", "typedef Named%N = Cell%N<%T>;", "Named%N held%N = Cell%N<%T>{v: %1, n: 3};"], ["{held%N.v} {held%N.n}"], fun v => [s!"{v.oneOut} 3"]),
  ("array", ["struct Cell%N<T> { T v; int n; }", "typedef Named%N = Cell%N<%T>;", "Named%N[3] held%N = [Cell%N<%T>{v: %1, n: 3}, Cell%N<%T>{v: %2, n: 4}, Cell%N<%T>{v: %1, n: 5}];"], ["{held%N[0].v} {held%N[0].n} {held%N[1].v}", "{held%N[1].n} {held%N[2].v} {held%N[2].n}"], fun v => [s!"{v.oneOut} 3 {v.twoOut}", s!"4 {v.oneOut} 5"]),
  ("named_array", ["struct Cell%N<T> { T v; int n; }", "typedef Named%N = Cell%N<%T>[2];", "Named%N held%N = [Cell%N<%T>{v: %1, n: 3}, Cell%N<%T>{v: %2, n: 4}];"], ["{held%N[0].v} {held%N[0].n}", "{held%N[1].v} {held%N[1].n}"], fun v => [s!"{v.oneOut} 3", s!"{v.twoOut} 4"]),
  ("pair", ["struct Duo%N<A, B> { A a; B b; }", "typedef Named%N = Duo%N<%T, utiny>;", "Named%N[3] held%N = [Duo%N<%T, utiny>{a: %1, b: 250}, Duo%N<%T, utiny>{a: %2, b: 8}, Duo%N<%T, utiny>{a: %1, b: 10}];"], ["{held%N[0].a} {held%N[0].b} {held%N[1].a}", "{held%N[1].b} {held%N[2].a} {held%N[2].b}"], fun v => [s!"{v.oneOut} 250 {v.twoOut}", s!"8 {v.oneOut} 10"]),
  ("swapped", ["struct Duo%N<A, B> { A a; B b; }", "typedef Named%N = Duo%N<utiny, %T>;", "Named%N[2] held%N = [Duo%N<utiny, %T>{a: 250, b: %1}, Duo%N<utiny, %T>{a: 8, b: %2}];"], ["{held%N[0].a} {held%N[0].b} {held%N[1].a} {held%N[1].b}"], fun v => [s!"250 {v.oneOut} 8 {v.twoOut}"]),
  ("nested", ["struct Cell%N<T> { T v; int n; }", "struct Duo%N<A, B> { A a; B b; }", "typedef Named%N = Cell%N<Duo%N<tiny, %T>>;", "Named%N held%N = Cell%N{v: Duo%N{a: -11, b: %1}, n: 12};"], ["{held%N.v.a} {held%N.v.b} {held%N.n}"], fun v => [s!"-11 {v.oneOut} 12"]),
  ("fixed_field", ["struct Row%N<T> { T[3] v; int n; }", "typedef Named%N = Row%N<%T>;", "Named%N held%N = Row%N<%T>{v: [%1, %2, %1], n: 12};"], ["{held%N.v[0]} {held%N.v[1]} {held%N.v[2]} {held%N.n}"], fun v => [s!"{v.oneOut} {v.twoOut} {v.oneOut} 12"]),
  ("size", ["struct Cell%N<T> { tiny n; T v; }", "typedef Named%N = Cell%N<%T>;", "Named%N held%N = Cell%N<%T>{n: 3, v: %1};"], ["{sizeof(held%N) == sizeof(Cell%N<%T>)} {held%N.n}"], fun _ => ["true 3"]),
  ("write", ["struct Cell%N<T> { T v; int n; }", "typedef Named%N = Cell%N<%T>;", "Named%N[2] held%N = [Cell%N<%T>{v: %1, n: 3}, Cell%N<%T>{v: %1, n: 4}];", "void change%N() { held%N[1].v = %2; held%N[0].n = 9; }"], ["@change%N();", "{held%N[0].v} {held%N[0].n}", "{held%N[1].v} {held%N[1].n}"], fun v => [s!"{v.oneOut} 9", s!"{v.twoOut} 4"]) ]

def fill (n : String) (v : Value) (s : String) : String := ((((s.replace "%N" n).replace "%T" v.ty).replace "%1" v.one).replace "%2" v.two)

def globalCases : List ExecCase := globalForms.zipIdx.flatMap fun ((form, decls, shown, out), i) => values.zipIdx.map fun (v, j) =>
  let n := s!"{i}x{j}"
  { name := s!"global_{form}_{v.tag}", decls := decls.map (fill n v), body := shown.map fun s => if s.startsWith "@" then fill n v ((s.drop 1).toString) else say (fill n v s)
    expect := (out v).map fun l => .exact l "グローバル変数の型にだけ使った特殊化の、定数の初期値を読む" }

/-- 型を直接書く形と、別名の別名 -/
def directCases : List ExecCase := [
  { name := "global_direct_twice", decls := ["struct Plain0<T> { T v; int n; }", "typedef Inner0 = Plain0<int>;", "typedef Outer0 = Inner0;", "Outer0 plain0 = Plain0<int>{v: 7, n: 3};"], body := [say "{plain0.v} {plain0.n}"], expect := [.exact "7 3" "別名の別名で書いたグローバル変数"] },
  { name := "global_direct_single", decls := ["struct Plain1<T> { T v; int n; }", "Plain1<int> plain1 = Plain1<int>{v: 7, n: 3};"], body := [say "{plain1.v} {plain1.n}"], expect := [.exact "7 3" "ジェネリック構造体のグローバル変数"] },
  { name := "global_direct_const", decls := ["struct Plain2<T> { T v; int n; }", "const Plain2<int> PLAIN2 = Plain2<int>{v: 7, n: 3};"], body := [say "{PLAIN2.v} {PLAIN2.n}"], expect := [.exact "7 3" "ジェネリック構造体のグローバルの定数"] },
  { name := "global_direct_array", decls := ["struct Plain3<T> { T v; int n; }", "Plain3<int>[2] plain3 = [Plain3<int>{v: 7, n: 3}, Plain3<int>{v: 8, n: 4}];"], body := [say "{plain3[1].v} {plain3[1].n}"], expect := [.exact "8 4" "ジェネリック構造体の固定長配列のグローバル変数"] } ]

/-- `size` 件ずつのまとまりに分ける -/
def grouped (name : String) (size : Nat) (cs : List ExecCase) : List Batch :=
  (List.range ((cs.length + size - 1) / size)).map fun i => { name := s!"{name}-{i}", cases := (cs.drop (i * size)).take size }

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [{ name := "written", cases := wrongCases }] ++ grouped "global" 50 globalCases ++ [{ name := "direct", cases := directCases }]

def item : Item := { id := "CM-GEN-02", minCases := 247, exec := batches }

private def all : List ExecCase := (batches .quick 1).flatMap (·.cases)

#guard item.minCases == all.length
#guard (all.map (·.name)).eraseDups.length == all.length

end CmVerify.Items.Cm.Gen02Written
