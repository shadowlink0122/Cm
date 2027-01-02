import CmVerify.Item
import CmVerify.Gen.Batches

/-!
# 演算子の右の値の表と、算術、ビット、シフトの演算子の検査

検査の名前は `operand_<右の値>_<演算子>` と `operand_<右の値>_<演算子>_assign`（複合代入）である。

- 変換の要らない値と、数値の変換（10.3節）の要る値は、受理して正しい値になる
- ほかの変換の要る値（配列からスライスなど）は、演算子の実引数についての決まりが無いので、コンパイルエラーか、正しい値のどちらかとする（名前の先頭に `undecided_` が付く）

左の構造体は8バイトで、結果の2つ目のフィールドは、左の値から作る（結果の一部だけが写される誤りも、値に出る）。
-/

namespace CmVerify.Items.Cm.Call07Operand

open CmVerify.Gen

/-- 右の値の型と書き方 -/
structure Right where
  tag : String
  title : String
  decls : List String := []
  /-- 演算子が宣言する右の型 -/
  ty : String
  /-- 仮引数 `k` から整数を作る式 -/
  key : String := "k"
  /-- 右の値の準備の文 -/
  pre : List String := []
  expr : String
  /-- `key` の値 -/
  value : Int := 7
  /-- 受理することを、文書が決めているか（偽なら、コンパイルエラーでもよい） -/
  accepted : Bool := true
  deriving Inhabited

def faceDecls : List String := ["interface Face { int area(); }", "struct Square { int side; int z; }", "impl Square for Face { int area() { return self.side; } }"]
def unionDecls : List String := ["typedef Num = int | string;"]
def loadDecls : List String := ["enum Load { Empty, Count(int) }", "int load_key(Load v) { return match (v) { Load::Empty => 9, Load::Count(n) => n }; }"]
def sideDecls : List String := ["struct Side { long z; int h; }", "Side make_side(int v) { return Side{z: 1, h: v}; }"]
def sevenDecls : List String := ["int seven(int v) { return v + 6; }"]
/-- スライスと配列の鍵（長さと最後の要素の両方を見る） -/
def sliceKey : String := "(k.len() * 100 + k[2])"

/-- 数値と文字の右の値 -/
def scalarRights : List Right := [
  { tag := "int_variable", title := "`int` の変数", ty := "int", pre := ["int r = 7;"], expr := "r" },
  { tag := "int_short", title := "`short` の変数を、`int` を取る演算子へ", ty := "int", pre := ["short r = 7;"], expr := "r" },
  { tag := "int_sum", title := "括弧の中の足し算", ty := "int", pre := ["int r = 3;"], expr := "(r + 4)" },
  { tag := "int_ternary", title := "三項演算子", ty := "int", pre := ["bool r = true;"], expr := "(r ? 7 : 8)" },
  { tag := "int_call", title := "関数の戻り値", decls := sevenDecls, ty := "int", expr := "seven(1)" },
  { tag := "int_alias", title := "別名の型の変数", decls := ["typedef Meters = int;"], ty := "Meters", pre := ["Meters r = 7;"], expr := "r" },
  { tag := "long_variable", title := "`int` の変数を、`long` を取る演算子へ", ty := "long", key := "(k as int)", pre := ["int r = 7;"], expr := "r" },
  { tag := "long_literal", title := "整数リテラルを、`long` を取る演算子へ", ty := "long", key := "(k as int)", expr := "7" },
  { tag := "uint_utiny", title := "`utiny` の変数を、`uint` を取る演算子へ", ty := "uint", key := "(k as int)", pre := ["utiny r = 7;"], expr := "r" },
  { tag := "short_literal", title := "整数リテラルを、`short` を取る演算子へ", ty := "short", key := "(k as int)", expr := "7" },
  { tag := "double_variable", title := "`int` の変数を、`double` を取る演算子へ", ty := "double", key := "((k * 2.0) as int)", pre := ["int r = 7;"], expr := "r", value := 14 },
  { tag := "double_literal", title := "整数リテラルを、`double` を取る演算子へ", ty := "double", key := "((k * 2.0) as int)", expr := "7", value := 14 },
  { tag := "double_float", title := "`float` の変数を、`double` を取る演算子へ", ty := "double", key := "((k * 2.0) as int)", pre := ["float r = 3.5;"], expr := "r" },
  { tag := "char_literal", title := "文字リテラル", ty := "char", key := "((k as int) - 48)", expr := "'7'" },
  { tag := "bool_expression", title := "比較の式", ty := "bool", key := "(k ? 7 : 1)", pre := ["int r = 7;"], expr := "(r > 3)" },
  { tag := "string_literal", title := "文字列リテラル", ty := "string", key := "k.len()", expr := "\"abcdefg\"" },
  { tag := "string_sum", title := "括弧の中の文字列の連結", ty := "string", key := "k.len()", pre := ["string r = \"abc\";"], expr := "(r + \"defg\")" } ]

/-- 配列とスライスの右の値 -/
def arrayRights : List Right := [
  { tag := "slice_variable", title := "スライスの変数", ty := "int[]", key := sliceKey, pre := ["int[] r = [1, 2, 7];"], expr := "r", value := 307 },
  { tag := "slice_literal", title := "配列リテラルを、スライスを取る演算子へ", ty := "int[]", key := sliceKey, expr := "[1, 2, 7]", value := 307, accepted := false },
  { tag := "slice_fixed", title := "固定長配列の変数を、スライスを取る演算子へ", ty := "int[]", key := sliceKey, pre := ["int[3] r = [1, 2, 7];"], expr := "r", value := 307, accepted := false },
  { tag := "fixed_variable", title := "固定長配列の変数", ty := "int[3]", key := "k[2]", pre := ["int[3] r = [1, 2, 7];"], expr := "r" },
  { tag := "fixed_literal", title := "配列リテラルを、固定長配列を取る演算子へ", ty := "int[3]", key := "k[2]", expr := "[1, 2, 7]" },
  { tag := "fixed_long", title := "`int` の配列リテラルを、`long` の固定長配列を取る演算子へ", ty := "long[3]", key := "(k[2] as int)", expr := "[1, 2, 7]", accepted := false },
  { tag := "pointer_address", title := "変数のアドレス", ty := "int*", key := "*k", pre := ["int r = 7;"], expr := "&r" },
  { tag := "pointer_null", title := "型を付けた `null`", ty := "int*", key := "(k == null ? 7 : 1)", expr := "(null as int*)" },
  { tag := "pointer_bare_null", title := "`null` を、ポインタを取る演算子へ", ty := "int*", key := "(k == null ? 7 : 1)", expr := "null", accepted := false },
  { tag := "pointer_array", title := "固定長配列の変数を、ポインタを取る演算子へ", ty := "int*", key := "k[1]", pre := ["int[2] r = [1, 7];"], expr := "r", accepted := false } ]

/-- 構造体、enum、ユニオン、インターフェース、関数の右の値 -/
def namedRights : List Right := [
  { tag := "struct_call", title := "構造体を返す関数の戻り値", decls := sideDecls, ty := "Side", key := "k.h", expr := "make_side(7)" },
  { tag := "struct_literal", title := "構造体リテラル", decls := sideDecls, ty := "Side", key := "k.h", expr := "Side{z: 1, h: 7}" },
  { tag := "struct_bare", title := "型の名前を省いた構造体リテラル", decls := sideDecls, ty := "Side", key := "k.h", expr := "{z: 1, h: 7}", accepted := false },
  { tag := "generic_literal", title := "ジェネリック構造体のリテラル", decls := ["struct Cell<Item> { Item v; int z; }"], ty := "Cell<int>", key := "k.v", expr := "Cell<int>{v: 7, z: 1}" },
  { tag := "enum_variant", title := "enumのバリアント", decls := ["enum Level { Low = 1, High = 7 }"], ty := "Level", key := "(k as int)", expr := "Level::High" },
  { tag := "payload_value", title := "ペイロード付きのバリアント", decls := loadDecls, ty := "Load", key := "load_key(k)", expr := "Load::Count(7)" },
  { tag := "payload_empty", title := "ペイロードの無いバリアント", decls := loadDecls, ty := "Load", key := "load_key(k)", expr := "Load::Empty", value := 9 },
  { tag := "option_variable", title := "`Option` の変数", ty := "Option<int>", key := "k.unwrap_or(0)", pre := ["Option<int> r = Option::Some(7);"], expr := "r" },
  { tag := "option_some", title := "`Option::Some`", ty := "Option<int>", key := "k.unwrap_or(0)", expr := "Option::Some(7)" },
  { tag := "option_none", title := "`Option::None`", ty := "Option<int>", key := "k.unwrap_or(7)", expr := "Option::None" },
  { tag := "result_ok", title := "`Result::Ok`", ty := "Result<int, string>", key := "k.unwrap_or(0)", expr := "Result::Ok(7)" },
  { tag := "union_variable", title := "ユニオンの変数", decls := unionDecls, ty := "Num", key := "(k as int)", pre := ["Num r = 7 as Num;"], expr := "r" },
  { tag := "union_cast", title := "`as` でユニオンにした値", decls := unionDecls, ty := "Num", key := "(k as int)", expr := "(7 as Num)" },
  { tag := "union_literal", title := "変種の型のリテラルを、ユニオンを取る演算子へ", decls := unionDecls, ty := "Num", key := "(k as int)", expr := "7", accepted := false },
  { tag := "union_variant", title := "変種の型の変数を、ユニオンを取る演算子へ", decls := unionDecls, ty := "Num", key := "(k as int)", pre := ["int r = 7;"], expr := "r", accepted := false },
  { tag := "face_variable", title := "インターフェースの変数", decls := faceDecls, ty := "Face", key := "k.area()", pre := ["Face r = Square{side: 7, z: 1};"], expr := "r" },
  { tag := "face_struct", title := "実装した構造体の変数を、インターフェースを取る演算子へ", decls := faceDecls, ty := "Face", key := "k.area()", pre := ["Square r = Square{side: 7, z: 1};"], expr := "r", accepted := false },
  { tag := "face_literal", title := "実装した構造体のリテラルを、インターフェースを取る演算子へ", decls := faceDecls, ty := "Face", key := "k.area()", expr := "Square{side: 7, z: 1}", accepted := false },
  { tag := "function_name", title := "関数の名前", decls := sevenDecls, ty := "int*(int)", key := "k(1)", expr := "seven" },
  { tag := "function_variable", title := "関数ポインタの変数", decls := sevenDecls, ty := "int*(int)", key := "k(1)", pre := ["int*(int) r = seven;"], expr := "r" },
  { tag := "function_lambda", title := "ラムダ", ty := "int*(int)", key := "k(1)", expr := "((int v) => v + 6)" } ]

def rights : List Right := scalarRights ++ arrayRights ++ namedRights

/-- 演算子（記号、名前、本体で左の値に掛ける数） -/
def ops : List (String × String × Int) :=
  [("+", "add", 10), ("-", "sub", 11), ("*", "mul", 12), ("/", "div", 13), ("%", "mod", 14), ("&", "band", 15), ("|", "bor", 16), ("^", "bxor", 17), ("<<", "shl", 18), (">>", "shr", 19)]

/-- 左の構造体の名前 -/
def owner (r : Right) : String := s!"By_{r.tag}"

/-- 全ての演算子を定義した構造体の宣言 -/
def decls (r : Right) : List String :=
  let n := owner r
  r.decls ++ [s!"struct {n} \{ int n; int c; }",
    s!"impl {n} \{\n" ++ "\n".intercalate (ops.map fun (o, _, m) => s!"    operator {n} {o}({r.ty} k) \{ return {n}\{n: self.n * {m} + {r.key}, c: self.c + 1}; }") ++ "\n}"]

def operandCase (r : Right) (o : String × String × Int) (assign : Bool) : ExecCase :=
  let n := owner r
  let (sym, name, m) := o
  let tag := s!"operand_{r.tag}_{name}{if assign then "_assign" else ""}"
  let want := 5 * m + r.value
  let body := [s!"{n} a = {n}\{n: 5, c: 2};"] ++ r.pre ++
    (if assign then [s!"a {sym}= {r.expr};", "println(\"{a.n} {a.c}\");"] else [s!"{n} x = a {sym} {r.expr};", "println(\"{x.n} {x.c} {a.n}\");"])
  let expect : List Line := [.exact (if assign then s!"{want} 3" else s!"{want} 3 5") s!"演算子 `{sym}{if assign then "=" else ""}` の右が、{r.title}"]
  if r.accepted then { name := tag, decls := decls r, body, expect } else .undecided tag (decls r) body expect

def casesOf (rs : List Right) : List ExecCase := rs.flatMap fun r => ops.flatMap fun o => [operandCase r o false, operandCase r o true]

def operandCases : List ExecCase := casesOf rights

end CmVerify.Items.Cm.Call07Operand
