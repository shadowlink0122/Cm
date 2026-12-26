import CmVerify.Item

/-!
# 制御の流れの検査で、`int` の他に使う型

型ごとに、区別できる4つの値と、値を出力する方法を並べる。
制御の流れの検証項目が、枝やアームの値の型を変えるときに使う。
-/

namespace CmVerify.Gen.Flow

/-- 本体の文と、期待する行から、検査を作る -/
def written (name : String) (body : List String) (lines : List String) (decls : List String := []) (imports : List String := []) : ExecCase :=
  { name, body, decls, imports, expect := lines.map fun l => Line.exact l name }

/-- 枝やアームの値にする型 -/
structure ValueType where
  /-- 検査の名前に使う名前 -/
  name : String
  /-- 型のソース -/
  type : String
  /-- 4つの値の、ソースと、出力する文字列 -/
  values : List (String × String)
  /-- 変数 `x` の値を出力する文字列（`println` に渡す） -/
  shown : String := "{x}"
  /-- 型と、値を作るのに要る宣言 -/
  decls : List String := []
  deriving Inhabited

/-- `k` 番目の値のソース -/
def ValueType.source (t : ValueType) (k : Nat) : String := (t.values.getD k default).1

/-- `k` 番目の値を出力した行 -/
def ValueType.line (t : ValueType) (k : Nat) : String := (t.values.getD k default).2

/-- 値を受け取って出力する関数の名前 -/
def ValueType.show (t : ValueType) : String := s!"show_{t.name}"

/-- 値を受け取って出力する関数 -/
def ValueType.showText (t : ValueType) : String := s!"void {t.show}({t.type} x) \{\n    println(\"{t.shown}\");\n}"

/-- 使う型 -/
def valueTypes : List ValueType :=
  let plain := fun (type : String) (values : List Int) =>
    ({ name := type, type, values := values.map fun v => (toString v, toString v) } : ValueType)
  [ plain "int" [7, -8, 2147483647, 0],
    plain "tiny" [7, -128, 127, 0],
    -- リテラルの型は値の大きさで変わるので、枝の型が揃うように、全ての値を変換しておく
    { name := "ulong", type := "ulong", values := ["7", "18446744073709551615", "4294967296", "0"].map fun v => (s!"{v} as ulong", v) },
    plain "bool" [] |> fun t => { t with values := [("true", "true"), ("false", "false"), ("true", "true"), ("false", "false")] },
    { name := "char", type := "char", values := [("'a'", "97"), ("'Z'", "90"), ("' '", "32"), ("'~'", "126")], shown := "{x as int}" },
    -- 浮動小数を文字列にするときの桁の選び方は決まっていないので、4倍した整数で確かめる
    { name := "double", type := "double", values := [("1.5", "6"), ("-2.25", "-9"), ("1024.0", "4096"), ("0.0", "0")], shown := "{(x * 4.0) as int}" },
    { name := "string", type := "string", values := [("\"one\"", "[one]"), ("\"\"", "[]"), ("\"three\"", "[three]"), ("\"four\"", "[four]")], shown := "[{x}]" },
    { name := "struct", type := "Duo", shown := "{x.left} {x.right}", decls := ["struct Duo { tiny left; long right; }"]
      values := [("Duo { left: 1, right: 4294967296 }", "1 4294967296"), ("Duo { left: -3, right: -4 }", "-3 -4"), ("Duo { left: 5, right: 6 }", "5 6"),
        ("Duo { left: 0, right: 0 }", "0 0")] },
    { name := "enum", type := "Level", shown := "{x as int}", decls := ["enum Level { Low = 3, Mid = 10, High, Top = 40 }"]
      values := [("Level::Low", "3"), ("Level::Mid", "10"), ("Level::High", "11"), ("Level::Top", "40")] },
    { name := "payload", type := "Shape", shown := "{shape_text(x)}"
      decls := ["enum Shape { Nothing, Circle(int), Name(string) }",
        "string shape_text(Shape s) {\n    match (s) {\n        Shape::Nothing => { return \"nothing\"; }\n        Shape::Circle(r) => { return \"circle {r}\"; }\n        Shape::Name(t) => { return \"name {t}\"; }\n    }\n}"]
      values := [("Shape::Circle(5)", "circle 5"), ("Shape::Nothing", "nothing"), ("Shape::Name(\"nm\")", "name nm"), ("Shape::Circle(-6)", "circle -6")] },
    { name := "option", type := "Option<int>", shown := "{x.is_some()} {x.unwrap_or(-1)}"
      values := [("Option::Some(5)", "true 5"), ("Option::None", "false -1"), ("Option::Some(-6)", "true -6"), ("Option::Some(0)", "true 0")] },
    { name := "pointer", type := "int*", shown := "{*x}", decls := ["int g_first = 5;", "int g_second = 6;", "int g_third = 7;", "int g_fourth = 8;"]
      values := [("&g_first", "5"), ("&g_second", "6"), ("&g_third", "7"), ("&g_fourth", "8")] },
    { name := "slice", type := "int[]", shown := "{x.len()} {x[0]}", decls := ["int[] row(int n, int first) {\n    int[] r = [];\n    for (int i = 0; i < n; i++) { r.push(first + i); }\n    return r;\n}"]
      values := [("row(1, 5)", "1 5"), ("row(2, 6)", "2 6"), ("row(3, 7)", "3 7"), ("row(4, 8)", "4 8")] } ]

end CmVerify.Gen.Flow
