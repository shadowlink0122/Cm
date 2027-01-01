import CmVerify.Item

/-!
# CM-GEN-01 の、型引数が決まった後の実引数の変換

仮引数が `T` そのものの位置では、`T` が決まった後、`T` を具体的な型に置き換えたふつうの関数と同じ規則で、実引数を変換する（`docs/architecture/generics/instantiation-diagnostics.md`）。
`T` を決める方法と、`T` の型、渡す値の組を総当たりで調べる。

検査の名前は `fixed_<決める方法>_<型>_<値>` で、決める方法は次の6つである。

- `first`: 1つ目の実引数の変数の型で決まる（`second(base, 値)`）
- `given`: 型引数を明示する（`second<T>(base, 値)`）
- `alone`: 型引数を明示し、値だけを渡す（`same<T>(値)`）
- `local`: 関数の中で、`T` 型の変数と配列を通す（`hold(base, 値)`）
- `receiver`: 受け手の型で決まる（`cell.put(値)`）
- `later`: 型の決まらないリテラルの後ろの実引数で決まる（`first_of(値, base)`）

`reject_fixed_` は、変換できない値を渡して、コンパイルエラーになることを確かめる。
-/

namespace CmVerify.Items.Cm.Gen01Fixed

def say (s : String) : String := s!"println(\"{s}\");"

/-- 渡す値（`setup` は準備の文、`text` は式、`out` は表示、`open` は、それだけでは型の決まらないリテラル） -/
structure Given where
  tag : String
  setup : List String := []
  text : String
  out : String
  literal : Bool := false
  deriving Inhabited

/-- `T` の型 -/
structure Target where
  tag : String
  ty : String
  decls : List String := []
  /-- `T` 型の変数 `base` を作る文 -/
  base : List String
  /-- 結果 `r` を表示する文の中身 -/
  shown : String
  values : List Given
  /-- ジェネリック関数の型引数に明示できる型（ポインタやスライスは、呼び出しの型引数に書けない） -/
  writable : Bool := true
  /-- 構造体リテラルの型引数での書き方（空なら `ty` と同じ） -/
  inner : String := ""
  deriving Inhabited

def numDecls : List String := ["typedef Num = int | string;", "string tell_num(Num n) { if (n is int) { int v = n as int; return \"int {v}\"; } string s = n as string; return \"text {s}\"; }"]
def showDecls : List String := ["interface Show { int id(); }", "struct Part { int x; }", "struct Other { int x; int y; }", "impl Part for Show { int id() { return self.x; } }", "impl Other for Show { int id() { return self.y * 10; } }", "Part part_of(int x) { return Part{x: x}; }"]

def targets : List Target := [
  { tag := "union", ty := "Num", decls := numDecls ++ ["int seven() { return 7; }"], base := ["Num base = 1;"], shown := "{tell_num(r)}"
    values := [{ tag := "int_literal", text := "7", out := "int 7", literal := true }, { tag := "text_literal", text := "\"two\"", out := "text two" }, { tag := "int_variable", setup := ["int v = 7;"], text := "v", out := "int 7" }, { tag := "text_variable", setup := ["string v = \"two\";"], text := "v", out := "text two" },
      { tag := "call", text := "seven()", out := "int 7" }, { tag := "element", setup := ["int[] vs = [6, 7];"], text := "vs[1]", out := "int 7" }, { tag := "sum", setup := ["int v = 3;"], text := "v + 4", out := "int 7" }, { tag := "union_variable", setup := ["Num v = \"two\";"], text := "v", out := "text two" }] },
  { tag := "slice", ty := "int[]", decls := ["struct Bag { int[3] held; int k; }", "int[3] three() { int[3] a = [5, 6, 7]; return a; }"], base := ["int[] base = [1];"], shown := "{r.len()} {r[1]}", writable := false, inner := "[int]"
    values := [{ tag := "array_variable", setup := ["int[3] v = [5, 6, 7];"], text := "v", out := "3 6" }, { tag := "array_literal", text := "[5, 6]", out := "2 6" }, { tag := "slice_variable", setup := ["int[] v = [5, 6];"], text := "v", out := "2 6" }, { tag := "array_field", setup := ["Bag b;", "b.held = [5, 6, 7];"], text := "b.held", out := "3 6" }, { tag := "array_call", text := "three()", out := "3 6" }] },
  { tag := "pointer", ty := "int*", base := ["int n = 1;", "int* base = &n;"], shown := "{r == null}", writable := false
    values := [{ tag := "null", text := "null", out := "true", literal := true }, { tag := "address", setup := ["int m = 2;"], text := "&m", out := "false" }, { tag := "variable", setup := ["int m = 2;", "int* v = &m;"], text := "v", out := "false" }] },
  { tag := "long", ty := "long", base := ["long base = 1;"], shown := "{r} {sizeof(r)}"
    values := [{ tag := "int_variable", setup := ["int v = -7;"], text := "v", out := "-7 8" }, { tag := "utiny_variable", setup := ["utiny v = 250;"], text := "v", out := "250 8" }, { tag := "literal", text := "7", out := "7 8", literal := true }, { tag := "sum", setup := ["int v = 3;"], text := "v + 4", out := "7 8" }, { tag := "big_literal", text := "5000000000", out := "5000000000 8" }] },
  { tag := "double", ty := "double", base := ["double base = 1.5;"], shown := "{r} {sizeof(r)}"
    values := [{ tag := "int_variable", setup := ["int v = -7;"], text := "v", out := "-7 8" }, { tag := "float_variable", setup := ["float v = 2.5;"], text := "v", out := "2.5 8" }, { tag := "int_literal", text := "7", out := "7 8", literal := true }, { tag := "real_literal", text := "0.25", out := "0.25 8", literal := true }] },
  { tag := "interface", ty := "Show", decls := showDecls, base := ["Part p = Part{x: 1};", "Show base = p;"], shown := "{r.id()}"
    values := [{ tag := "struct_variable", setup := ["Part v = Part{x: 7};"], text := "v", out := "7" }, { tag := "other_struct", setup := ["Other v = Other{x: 1, y: 2};"], text := "v", out := "20" }, { tag := "struct_literal", text := "Part{x: 7}", out := "7" }, { tag := "call", text := "part_of(7)", out := "7" }, { tag := "interface_variable", setup := ["Show v = p;"], text := "v", out := "1" }] },
  { tag := "option", ty := "Option<int>", base := ["Option<int> base = Option::Some(1);"], shown := "{r.is_some()} {r.unwrap_or(9)}"
    values := [{ tag := "some", text := "Option::Some(7)", out := "true 7" }, { tag := "none", text := "Option::None", out := "false 9" }, { tag := "variable", setup := ["Option<int> v = Option::Some(7);"], text := "v", out := "true 7" }] },
  { tag := "struct", ty := "Spot", decls := ["struct Spot { int x; int y; }"], base := ["Spot base = Spot{x: 1, y: 2};"], shown := "{r.x} {r.y}"
    values := [{ tag := "unnamed_literal", text := "{x: 5, y: 6}", out := "5 6" }, { tag := "named_literal", text := "Spot{x: 5, y: 6}", out := "5 6" }, { tag := "variable", setup := ["Spot v = Spot{x: 5, y: 6};"], text := "v", out := "5 6" }] } ]

def shared : List String := [
  "<T> T second(T a, T b) { return b; }", "<T> T first_of(T a, T b) { return a; }", "<T> T same(T a) { return a; }", "<T> T hold(T a, T b) { T[2] xs; xs[0] = a; xs[1] = b; T kept = xs[1]; return kept; }",
  "struct Cell<T> { T v; }", "impl<T> Cell<T> { void put(T x) { self.v = x; } T get() { return self.v; } T swap(T x) { T old = self.v; self.v = x; return old; } }"]

/-- `T` を決める方法ごとの、呼び出しの文（結果を `r` に入れる） -/
def ways (t : Target) (v : Given) : List (String × List String) :=
  [("first", [s!"{t.ty} r = second(base, {v.text});"]), ("local", [s!"{t.ty} r = hold(base, {v.text});"]), ("receiver", [s!"Cell<{t.ty}> cell = Cell<{if t.inner.isEmpty then t.ty else t.inner}>\{v: base};", s!"cell.put({v.text});", s!"{t.ty} r = cell.get();"])] ++
  (if t.writable then [("given", [s!"{t.ty} r = second<{t.ty}>(base, {v.text});"]), ("alone", [s!"{t.ty} r = same<{t.ty}>({v.text});"])] else []) ++
  if v.literal then [("later", [s!"{t.ty} r = first_of({v.text}, base);"])] else []

/-- 型ごとの検査（宣言は、型ごとのまとまりで共有する） -/
def casesOf (t : Target) : List ExecCase := t.values.flatMap fun v => (ways t v).map fun (w, call) =>
  { name := s!"fixed_{w}_{t.tag}_{v.tag}", decls := shared ++ t.decls, body := t.base ++ v.setup ++ call ++ [say t.shown], expect := [.exact v.out s!"`T` が `{t.ty}` に決まった後の変換は、ふつうの関数の実引数と同じになる"] }

/-- 変換できない値 -/
def rejects : List (String × String × List String × String) := [
  ("union", "struct", ["Cell<int> v = Cell<int>{v: 1};"], "v"), ("union", "slice", ["int[] v = [1];"], "v"), ("slice", "text", ["string v = \"a\";"], "v"), ("slice", "int", ["int v = 1;"], "v"), ("slice", "other_element", ["string[] v = [\"a\"];"], "v"),
  ("pointer", "int", ["int v = 1;"], "v"), ("pointer", "other_pointer", ["string s = \"a\";", "string* v = &s;"], "v"), ("long", "text", ["string v = \"a\";"], "v"), ("double", "text", ["string v = \"a\";"], "v"), ("interface", "int", ["int v = 1;"], "v"), ("interface", "not_implemented", ["Cell<int> v = Cell<int>{v: 1};"], "v"),
  ("option", "int", ["int v = 1;"], "v"), ("option", "text", ["string v = \"a\";"], "v"), ("struct", "int", ["int v = 1;"], "v"), ("struct", "other_struct", ["Cell<int> v = Cell<int>{v: 1};"], "v") ]

def rejectCases : List ExecCase := rejects.flatMap fun (tag, name, setup, text) => match targets.find? (·.tag == tag) with
  | none => []
  | some t => (ways t { tag := name, setup, text, out := "" }).map fun (w, call) =>
    { name := s!"reject_fixed_{w}_{tag}_{name}", decls := shared ++ t.decls, body := t.base ++ setup ++ call, expect := [], ending := .reject ["error: ", " --> "] }

def batches (_ : Gen.Level) (_ : Nat) : List Batch := (targets.map fun t => { name := s!"fixed-{t.tag}", cases := casesOf t }) ++ [{ name := "fixed-reject", cases := rejectCases }]

def item : Item := { id := "CM-GEN-01", minCases := 234, exec := batches }

private def all : List ExecCase := (batches .quick 1).flatMap (·.cases)

#guard item.minCases == all.length
#guard (all.map (·.name)).eraseDups.length == all.length

end CmVerify.Items.Cm.Gen01Fixed
