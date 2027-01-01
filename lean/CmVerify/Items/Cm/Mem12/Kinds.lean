import CmVerify.Item

/-!
# CM-MEM-12 の `default` のメンバの型と、構造体の置き場所

型ごとに、初めの値と後で書く値を決めて、どちらの値かを出力で見分ける。
構造体には、`default` のメンバの前と後にもメンバを置いて、ほかのメンバが変わらないことも確かめる。
-/

namespace CmVerify.Items.Cm.Mem12

/-- `default` のメンバの型（値は、式と、表示の組） -/
structure Kind where
  tag : String
  ty : String
  decls : List String := []
  old : String × String
  new : String × String
  /-- 値の式を表示する、文字列の補間 -/
  view : String → String := fun e => "{" ++ e ++ "}"
  deriving Inhabited

private def number (ty old new : String) : Kind := { tag := ty, ty, old := (s!"{old} as {ty}", old), new := (s!"{new} as {ty}", new) }

def int : Kind := { tag := "int", ty := "int", old := ("5", "5"), new := ("20", "20") }

def text : Kind := { tag := "string", ty := "string", old := ("\"old\"", "old"), new := ("\"new\"", "new") }

def hue : Kind := { tag := "enum", ty := "Hue", decls := ["enum Hue { Red, Green = 7, Blue }"], old := ("Hue::Blue", "8"), new := ("Hue::Green", "7"), view := fun e => "{" ++ e ++ " as int}" }

def meter : Kind := { tag := "named", ty := "Meter", decls := ["typedef Meter = int;"], old := ("5", "5"), new := ("20", "20") }

def label : Kind := { tag := "named_text", ty := "Label", decls := ["typedef Label = string;"], old := ("\"old\"", "old"), new := ("\"new\"", "new") }

def num : Kind := { tag := "union", ty := "Num", decls := ["typedef Num = int | string;"], old := ("5", "5"), new := ("\"new\"", "new") }

/-- 基本の型、値だけのenum、別名、ユニオン、ポインタ、配列、スライス、関数ポインタ -/
def plain : List Kind := [
  int, number "tiny" "-5" "-20", number "utiny" "200" "250", number "short" "-300" "301", number "ushort" "65000" "65001", number "uint" "4000000000" "4000000001",
  number "long" "4294967301" "4294967399", number "ulong" "4294967301" "4294967399", number "isize" "-5" "-20", number "usize" "7" "8",
  number "float" "1.5" "2.25", { tag := "double", ty := "double", old := ("1.5", "1.5"), new := ("2.25", "2.25") }, { tag := "bool", ty := "bool", old := ("false", "false"), new := ("true", "true") },
  { tag := "char", ty := "char", old := ("'a'", "a"), new := ("'z'", "z") }, text, hue, meter, label, num,
  { tag := "pointer", ty := "int*", decls := ["int kept_first = 31;", "int kept_second = 32;"], old := ("&kept_first", "31"), new := ("&kept_second", "32"), view := fun e => "{*" ++ e ++ "}" },
  { tag := "array", ty := "int[3]", old := ("[1, 2, 3]", "1:3"), new := ("[4, 5, 6]", "4:6"), view := fun e => "{" ++ e ++ "[0]}:{" ++ e ++ "[2]}" },
  { tag := "slice", ty := "int[]", old := ("[1, 2]", "2:2"), new := ("[3, 4, 5]", "3:4"), view := fun e => "{" ++ e ++ ".len()}:{" ++ e ++ "[1]}" },
  { tag := "function", ty := "Step", decls := ["typedef Step = int*(int);", "int step_up(int n) { return n + 1; }", "int step_down(int n) { return n - 1; }", "int run_step(Step f) { return f(10); }"], old := ("step_up", "11"), new := ("step_down", "9"), view := fun e => "{run_step(" ++ e ++ ")}" } ]

/-- メンバを持つ型（構造体、`Option`、`Result`、ペイロード付きenum、ジェネリック構造体） -/
def composite : List Kind := [
  { tag := "struct", ty := "Spot", decls := ["struct Spot { int x; int y; }"], old := ("Spot{x: 1, y: 2}", "1:2"), new := ("Spot{x: 3, y: 4}", "3:4"), view := fun e => "{" ++ e ++ ".x}:{" ++ e ++ ".y}" },
  { tag := "option", ty := "Option<int>", old := ("Option::Some(5)", "5"), new := ("Option::Some(20)", "20"), view := fun e => "{" ++ e ++ ".unwrap_or(0)}" },
  { tag := "result", ty := "Result<int, string>", old := ("Result::Ok(5)", "5"), new := ("Result::Ok(20)", "20"), view := fun e => "{" ++ e ++ ".unwrap_or(0)}" },
  { tag := "payload", ty := "Shape", decls := ["enum Shape { Dot, Line(int) }", "int length_of(Shape s) { match (s) { Shape::Dot => { return 0; } Shape::Line(n) => { return n; } } return -1; }"], old := ("Shape::Line(5)", "5"), new := ("Shape::Line(20)", "20"), view := fun e => "{length_of(" ++ e ++ ")}" },
  { tag := "generic", ty := "Both<int>", decls := ["struct Both<T> { T a; T b; }"], old := ("Both<int>{a: 1, b: 2}", "1:2"), new := ("Both<int>{a: 3, b: 4}", "3:4"), view := fun e => "{" ++ e ++ ".a}:{" ++ e ++ ".b}" } ]

namespace Kind

def wrap (k : Kind) : String := s!"Wrap_{k.tag}"

/-- 構造体の値を作る式（`before` が `n`、`after` が `n + 1` になる） -/
def make (k : Kind) (n : Nat) (v : String) : String := s!"make_{k.tag}({n}, {v})"

/-- 構造体の宣言と、値を作る関数 -/
def base (k : Kind) : List String := k.decls ++ [s!"struct {k.wrap} \{ int before; default {k.ty} value; int after; string tag; }", s!"{k.wrap} make_{k.tag}(int n, {k.ty} v) \{ return {k.wrap}\{before: n, value: v, after: n + 1, tag: \"t\"}; }"]

/-- 構造体の全てのメンバの表示 -/
def all (k : Kind) (w : String) : String := "println(\"{" ++ w ++ ".before} " ++ k.view s!"{w}.value" ++ " {" ++ w ++ ".after} {" ++ w ++ ".tag}\");"

/-- `default` のメンバだけが変わったときの、全てのメンバの表示 -/
def changed (k : Kind) (n : Nat := 1) : String := s!"{n} {k.new.2} {n + 1} t"

def same (k : Kind) (n : Nat := 1) : String := s!"{n} {k.old.2} {n + 1} t"

end Kind

end CmVerify.Items.Cm.Mem12
