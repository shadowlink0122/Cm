import CmVerify.Item
import CmVerify.Gen.Basic
import CmVerify.Spec.Union.Extract

/-!
# CM-CONV-11 の、ユニオンの型と、入れておく値

検査するユニオンの型（`Subject`）と、そこへ入れておく値（`Sample`）の表を置く。
値は、変種と型が完全に一致する変数へ入れてから、`as` を書いてユニオンへ入れる（値からユニオンへの変換そのものは、`CM-CONV-10` が確かめる）。

- 取り出した値の行の形は、`<変種の型>=<値>;` である（`int=42;`、`string=[hello];`、`Pt=3,-4;`、`int[]=3: 7 8 9;`）
- `is` の結果の行は、全ての変種の型についての結果を、宣言の順に空白で区切って並べたものである（`false true false`）
- 浮動小数は、ビット列を整数として出力する
- ユニオンの値を、`println` と文字列の補間へ直接渡さない
-/

namespace CmVerify.Items.Cm.Conv11

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Union
open CmVerify.Spec.Float (FloatTy)

/-- 文字列 `s` が、文字列 `part` を含むかどうか -/
def hasPart (s part : String) : Bool := (s.splitOn part).length > 1

/-- 検査の作り方の誤りの目印（規定しない値や、その値では書けない書き方が、検査に紛れたときに現れる） -/
def missing : String := "@none@"

/-- 1文字を、Cmの文字列リテラルの中に書く形にする -/
def litChar (c : Char) : String :=
  if c == '\\' then "\\\\"
  else if c == '"' then "\\\""
  else if c == '{' then "\\{"
  else if c == '}' then "\\}"
  else if c == '$' then "\\$"
  else String.singleton c

/-- 文字列の値を、Cmの文字列リテラルにする（制御文字を含まない値だけに使う） -/
def textLit (s : String) : String := "\"" ++ String.join (s.toList.map litChar) ++ "\""

#guard textLit "" == "\"\"" && textLit "ab" == "\"ab\"" && textLit "a{b}$" == "\"a\\{b\\}\\$\""

/-- 検査で使う構造体の、フィールドの名前と型 -/
def recordFields : String → List (String × Ty)
  | "Pt" => [("x", .int .int), ("y", .int .int)]
  | "Trio" => [("a", .int .long), ("b", .int .long), ("c", .int .long)]
  | "Dog" => [("id", .int .int)]
  | "CvLone" => [("x", .int .int), ("y", .int .int)]
  | "CvWrap<int>" => [("value", .int .int)]
  | _ => []

/-- ペイロード付きのenum `Shape` の、バリアントの名前 -/
def shapeArms : List String := ["Circle", "Square", "Empty"]

/-- Cmでの型の表記（出力する行の、変種の名前にも使う） -/
def tyName : Ty → String
  | .int t => t.name
  | .bool => "bool"
  | .float t => t.name
  | .text => "string"
  | .null => "null"
  | .record n => n
  | .choice n => n
  | .face n => n
  | .slice e => tyName e ++ "[]"
  | .array e n => tyName e ++ "[" ++ toString n ++ "]"
  | .pointer t => tyName t ++ "*"

/-- 型の名前を、関数や検査の名前の一部に使う語にする（ジェネリック構造体の型引数は、`_` でつなぐ） -/
def nameKey (n : String) : String := (n.replace "<" "_").replace ">" ""

#guard nameKey "Pt" == "Pt" && nameKey "CvWrap<int>" == "CvWrap_int"

/-- 型を、関数や検査の名前の一部に使う語にする -/
def tyKey : Ty → String
  | .int t => t.name
  | .bool => "bool"
  | .float t => t.name
  | .text => "string"
  | .null => "null"
  | .record n => nameKey n
  | .choice n => n
  | .face n => n
  | .slice e => "slice_" ++ tyKey e
  | .array e n => "array" ++ toString n ++ "_" ++ tyKey e
  | .pointer t => "ptr_" ++ tyKey t

#guard tyName (.slice (.int .int)) == "int[]" && tyName (.pointer (.int .long)) == "long*" && tyName (.array (.int .int) 3) == "int[3]"
#guard tyKey (.slice .text) == "slice_string" && tyKey (.pointer (.int .int)) == "ptr_int" && tyKey (.array (.int .int) 3) == "array3_int"

/-- 浮動小数のビット列を入れる整数の型 -/
def bitsTy (f : FloatTy) : String := if f.fmt.width == 32 then "uint" else "ulong"

/--
型 `t` の式 `x` の値の表記になる、Cmの文字列の式。
`x` には、変数か、変数の添字かフィールドを書く。
-/
def showExpr : Ty → String → String
  | .int .char, x => "cv_text_char(" ++ x ++ ")"
  | .int _, x => "\"{" ++ x ++ "}\""
  | .bool, x => "\"{" ++ x ++ "}\""
  | .float f, x => "cv_text_" ++ f.name ++ "(" ++ x ++ ")"
  | .text, x => "\"[{" ++ x ++ "}]\""
  | .null, _ => "\"\""
  | .record n, x => "cv_text_" ++ nameKey n ++ "(" ++ x ++ ")"
  | .choice n, x => "cv_text_" ++ n ++ "(" ++ x ++ ")"
  | .face n, x => "cv_text_" ++ n ++ "(" ++ x ++ ")"
  | .slice e, x => "cv_text_slice_" ++ tyKey e ++ "(" ++ x ++ ")"
  | .array e len, x =>
    " + \",\" + ".intercalate ((List.range len).map fun k => showExpr e (x ++ "[" ++ toString k ++ "]"))
  | .pointer t, x => "cv_text_ptr_" ++ tyKey t ++ "(" ++ x ++ ")"

#guard showExpr (.int .int) "x" == "\"{x}\"" && showExpr .text "b0" == "\"[{b0}]\""
#guard showExpr (.array (.int .int) 2) "x" == "\"{x[0]}\" + \",\" + \"{x[1]}\""

/-- 型を使うために要る宣言（構造体、enum、インターフェースと、値の表記を作る関数） -/
def tyDecls : Ty → List String
  | .int .char => ["string cv_text_char(char c) { int n = c as int; return \"{n}\"; }"]
  | .float f =>
    [ bitsTy f ++ " cv_bits_" ++ f.name ++ "(" ++ f.name ++ " d) { " ++ bitsTy f ++ "* p = (&d) as " ++ bitsTy f ++ "*; return *p; }",
      "string cv_text_" ++ f.name ++ "(" ++ f.name ++ " d) { " ++ bitsTy f ++ " b = cv_bits_" ++ f.name ++ "(d); return \"{b}\"; }" ]
  | .record "CvWrap<int>" =>
    [ "struct CvWrap<T> { T value; }",
      "string cv_text_CvWrap_int(CvWrap<int> r) { return \"{r.value}\"; }" ]
  | .record n =>
    [ "struct " ++ n ++ " { " ++ String.join ((recordFields n).map fun (f, t) => tyName t ++ " " ++ f ++ "; ") ++ "}",
      "string cv_text_" ++ n ++ "(" ++ n ++ " r) { return \"" ++
        ",".intercalate ((recordFields n).map fun (f, _) => "{r." ++ f ++ "}") ++ "\"; }" ]
  | .choice "Color" =>
    [ "enum Color { Red, Green = 5, Blue }",
      "string cv_text_Color(Color c) { int n = c as int; return \"{n}\"; }" ]
  | .choice "Shape" =>
    [ "enum Shape { Circle(int), Square(long), Empty }",
      "string cv_text_Shape(Shape s) {\n    match (s) {\n        Shape::Circle(r) => { return \"Circle({r})\"; }\n        Shape::Square(w) => { return \"Square({w})\"; }\n        Shape::Empty => { return \"Empty\"; }\n    }\n    return \"none\";\n}" ]
  | .face "Named" =>
    [ "interface Named { int tag(); }",
      "struct Dog { int id; }",
      "impl Dog for Named { int tag() { return self.id; } }",
      "string cv_text_Named(Named k) { int t = k.tag(); return \"{t}\"; }" ]
  | .slice e =>
    tyDecls e ++
      [ "string cv_text_slice_" ++ tyKey e ++ "(" ++ tyName e ++ "[] xs) {\n    string e = \"{xs.len()}:\";\n" ++
          "    for (int k = 0; k < xs.len(); k++) { e = e + \" \" + " ++ showExpr e "xs[k]" ++ "; }\n    return e;\n}" ]
  | .array e _ => tyDecls e
  | .pointer t =>
    tyDecls t ++
      [ "string cv_text_ptr_" ++ tyKey t ++ "(" ++ tyName t ++ "* p) { " ++ tyName t ++ " v = *p; return " ++ showExpr t "v" ++ "; }" ]
  | _ => []

#guard tyDecls (.record "Pt") == ["struct Pt { int x; int y; }", "string cv_text_Pt(Pt r) { return \"{r.x},{r.y}\"; }"]
#guard tyDecls (.float .float) == [
  "uint cv_bits_float(float d) { uint* p = (&d) as uint*; return *p; }",
  "string cv_text_float(float d) { uint b = cv_bits_float(d); return \"{b}\"; }" ]
#guard tyDecls (.pointer (.int .int)) == ["string cv_text_ptr_int(int* p) { int v = *p; return \"{v}\"; }"]
#guard tyDecls (.slice (.int .int)) == [
  "string cv_text_slice_int(int[] xs) {\n    string e = \"{xs.len()}:\";\n    for (int k = 0; k < xs.len(); k++) { e = e + \" \" + \"{xs[k]}\"; }\n    return e;\n}" ]

mutual
/-- 値の表記（`showExpr` の式が作る文字列と同じ形） -/
def valText : Val → String
  | .int _ v => toString v
  | .bool b => if b then "true" else "false"
  | .float _ bits => toString bits
  | .text s => "[" ++ s ++ "]"
  | .null => ""
  | .record _ fields => ",".intercalate (valTexts fields)
  | .choice "Shape" arm payload =>
    shapeArms.getD arm "none" ++ (if payload.isEmpty then "" else "(" ++ ",".intercalate (valTexts payload) ++ ")")
  | .choice _ arm _ => toString arm
  | .face _ inner => valText inner
  | .slice _ items => toString items.length ++ ":" ++ String.join ((valTexts items).map (" " ++ ·))
  | .array _ items => ",".intercalate (valTexts items)
  | .pointer _ cell => toString cell
/-- 値の並びの表記 -/
def valTexts : List Val → List String
  | [] => []
  | v :: vs => valText v :: valTexts vs
end

/-- 取り出した値の行（`<変種の型>=<値>;`） -/
def lineOf (v : Val) : String := tyName v.ty ++ "=" ++ valText v ++ ";"

#guard lineOf (.int .int 42) == "int=42;" && lineOf (.text "hello") == "string=[hello];" && lineOf .null == "null=;"
#guard lineOf (.record "Pt" [.int .int 3, .int .int (-4)]) == "Pt=3,-4;"
#guard lineOf (.slice (.int .int) [.int .int 7, .int .int 8, .int .int 9]) == "int[]=3: 7 8 9;"
#guard lineOf (.slice (.int .int) []) == "int[]=0:;" && lineOf (.slice .text [.text "a", .text "bc"]) == "string[]=2: [a] [bc];"
#guard lineOf (.array (.int .int) [.int .int 7, .int .int 8]) == "int[2]=7,8;" && lineOf (.pointer (.int .int) 31) == "int*=31;"
#guard lineOf (.face "Named" (.record "Dog" [.int .int 77])) == "Named=77;"
#guard lineOf (.choice "Color" 5 []) == "Color=5;" && lineOf (.choice "Shape" 1 [.int .long 9]) == "Shape=Square(9);"

/-- 型 `t` の式 `x` の値の行を出力する文 -/
def sayValue (t : Ty) (x : String) : String :=
  "println(\"" ++ tyName t ++ "=\" + " ++ showExpr t x ++ " + \";\");"

#guard sayValue (.int .int) "x" == "println(\"int=\" + \"{x}\" + \";\");"

/-- 入れておく値 -/
structure Sample where
  /-- 名前に使う語 -/
  word : String
  /-- 値 -/
  val : Val
  /-- 値を作る式（変種の型の変数の宣言の初期化子に書く） -/
  expr : String := ""
  /-- 式より前に置く文（指す先の変数など） -/
  pre : List String := []
  /-- 変数に入れられるかどうか（`null` は、変数に入れられない） -/
  var : Bool := true
  deriving Inhabited

namespace Sample

/-- 値の型 -/
def ty (s : Sample) : Ty := s.val.ty

/-- 値を返す関数へ書けるかどうか（式より前に置く文が、関数のローカル変数を指さない） -/
def movable (s : Sample) : Bool := s.pre.isEmpty

end Sample

/-- 整数の値を作る式 -/
def intExpr (t : IntTy) (v : Int) : String :=
  if t == .int then (if v == -2147483648 then "-2147483647 - 1" else toString v)
  else if t == .long then (if v == -9223372036854775808 then "-9223372036854775807 - 1" else toString v)
  else if v < 0 then "(" ++ toString v ++ ") as " ++ t.name
  else toString v ++ " as " ++ t.name

/-- 名前に使う、整数の値の語 -/
def intWord (v : Int) : String := if v < 0 then "m" ++ toString (-v) else toString v

/-- 整数の値 -/
def sInt (t : IntTy) (v : Int) : Sample :=
  { word := t.name ++ "_" ++ intWord v, val := .int t v, expr := intExpr t v }

/-- `char` の値（`lit` は、文字のリテラルで書くときの表記） -/
def sChar (code : Nat) (lit : Option String := none) : Sample :=
  { word := "char_" ++ toString code, val := .int .char code, expr := lit.getD (toString code ++ " as char") }

/-- `bool` の値 -/
def sBool (b : Bool) : Sample :=
  let t := if b then "true" else "false"
  { word := "bool_" ++ t, val := .bool b, expr := t }

/-- `string` の値 -/
def sText (word s : String) : Sample := { word := "text_" ++ word, val := .text s, expr := textLit s }

/-- 浮動小数の値（`text` は10進の表記、`bits` はビット列。`double` のほかの型は、`as` で型を決める） -/
def sFloat (f : FloatTy) (word text : String) (bits : Nat) : Sample :=
  { word := f.name ++ "_" ++ word, val := .float f bits,
    expr := if f == .double then text else text ++ " as " ++ f.name }

/-- `int` の値の並びの表記 -/
def intList (xs : List Int) : String := "[" ++ ", ".intercalate (xs.map toString) ++ "]"

/-- `int` のスライスの値 -/
def sSlice (word : String) (xs : List Int) : Sample :=
  { word := "slice_" ++ word, val := .slice (.int .int) (xs.map (.int .int ·)), expr := intList xs }

/-- `string` のスライスの値 -/
def sTexts (word : String) (xs : List String) : Sample :=
  { word := "texts_" ++ word, val := .slice .text (xs.map .text), expr := "[" ++ ", ".intercalate (xs.map textLit) ++ "]" }

/-- `int` の固定長の配列の値 -/
def sArray (word : String) (xs : List Int) : Sample :=
  { word := "array_" ++ word, val := .array (.int .int) (xs.map (.int .int ·)), expr := intList xs }

/-- 構造体 `Pt` の値 -/
def sPt (x y : Int) : Sample :=
  { word := "pt", val := .record "Pt" [.int .int x, .int .int y],
    expr := "Pt{x: " ++ toString x ++ ", y: " ++ toString y ++ "}" }

/-- 構造体 `Trio` の値 -/
def sTrio (a b c : Int) : Sample :=
  { word := "trio", val := .record "Trio" [.int .long a, .int .long b, .int .long c],
    expr := "Trio{a: " ++ toString a ++ ", b: " ++ toString b ++ ", c: " ++ toString c ++ "}" }

/-- ジェネリック構造体 `CvWrap<T>` を、`int` で特殊化した型の値 -/
def sWrap (v : Int) : Sample :=
  { word := "wrap", val := .record "CvWrap<int>" [.int .int v], expr := "CvWrap<int>{value: " ++ toString v ++ "}" }

/-- 整数の型 `t` へのポインタの値（指す先のローカル変数 `cell` に、`n` を入れておく。指す先の番号には、`n` を使う） -/
def sPointer (t : IntTy) (n : Nat) : Sample :=
  { word := "ptr_" ++ t.name, val := .pointer (.int t) n,
    pre := [t.name ++ " cell = " ++ toString n ++ ";"], expr := "&cell" }

/-- `null` -/
def sNull : Sample := { word := "null", val := .null, var := false }

/-- インターフェース `Named` の値（構造体 `Dog` を、ローカル変数 `holder` に作ってから、インターフェース値にする） -/
def sNamed (id : Int) : Sample :=
  { word := "named", val := .face "Named" (.record "Dog" [.int .int id]),
    pre := ["Dog holder = Dog{id: " ++ toString id ++ "};"], expr := "holder as Named" }

/-- ペイロードの無いenum `Color` の値（バリアントの番号には、バリアントの整数の値を使う） -/
def sColor (name : String) (n : Nat) : Sample :=
  { word := "color_" ++ name.toLower, val := .choice "Color" n [], expr := "Color::" ++ name }

/-- ペイロード付きのenum `Shape` の値 -/
def sShape (arm : Nat) (payload : Option (IntTy × Int)) : Sample :=
  let name := shapeArms.getD arm "Empty"
  { word := "shape_" ++ name.toLower,
    val := .choice "Shape" arm (payload.toList.map fun (t, v) => .int t v),
    expr := "Shape::" ++ name ++ (match payload with
      | some (_, v) => "(" ++ toString v ++ ")"
      | none => "") }

/-- ユニオンの型（検査の対象） -/
structure Subject where
  /-- `typedef` の名前（インラインのユニオンでは、関数や検査の名前にだけ使う） -/
  name : String
  /-- 変種の型（宣言に書く順） -/
  arms : List Ty
  /-- 型に `typedef` の名前を付けずに、使う場所へ変種の並びを直接書く（インラインのユニオン） -/
  inline : Bool := false
  /-- 宣言で、型の別名を使って書く変種（変種の型と、別名） -/
  alias : List (Ty × String) := []
  /-- 宣言には使わない型の別名（`is` と `as` の対象にだけ書く） -/
  extra : List (Ty × String) := []
  /-- 入れておく値 -/
  samples : List Sample := []
  deriving Inhabited

namespace Subject

/-- 意味論の型 -/
def ty (sub : Subject) : UnionTy := { arms := sub.arms }

/-- 検査の名前に使う語 -/
def key (sub : Subject) : String := sub.name.toLower

/-- 宣言での、変種の表記（別名で書く変種は、別名） -/
def armName (sub : Subject) (t : Ty) : String := ((sub.alias.find? (·.1 == t)).map (·.2)).getD (tyName t)

/-- 変種の並びの表記 -/
def armsText (sub : Subject) : String := " | ".intercalate (sub.arms.map sub.armName)

/-- 使う場所に書く、型の表記（インラインのユニオンは、変種の並び） -/
def spell (sub : Subject) : String := if sub.inline then sub.armsText else sub.name

/-- `as` の後ろに書く、型の表記（インラインのユニオンは、括弧で囲む） -/
def castTo (sub : Subject) : String := if sub.inline then "(" ++ sub.armsText ++ ")" else sub.name

/-- 型の宣言（別名と、`typedef` のユニオン。インラインのユニオンには、ユニオンの宣言が無い） -/
def typedefs (sub : Subject) : List String :=
  (sub.alias ++ sub.extra).map (fun (t, a) => "typedef " ++ a ++ " = " ++ tyName t ++ ";") ++
    (if sub.inline then [] else ["typedef " ++ sub.name ++ " = " ++ sub.armsText ++ ";"])

/-- ユニオンの型を使うために要る宣言の全て -/
def decls (sub : Subject) : List String := sub.arms.flatMap tyDecls ++ sub.typedefs

/--
変種の構造体の値を、1つずつ作る文。
値をプログラムのどこでも作らない構造体を変種に持つユニオンは、今のコンパイラでは `is` の結果が誤る。
この検証項目が確かめる動作ではないので、構造体の変種を持つユニオンの検査は、本体の先頭にこの文を置いて、その形を避ける。
-/
def keep (sub : Subject) : List String :=
  (sub.arms.filterMap fun t =>
    match t with
    | .record n => some n
    | _ => none).zipIdx.map fun (n, i) =>
      n ++ " keep" ++ toString i ++ " = " ++ n ++ "{" ++
        ", ".intercalate ((recordFields n).map fun (f, _) => f ++ ": 0") ++ "};"

/-- 値を入れたユニオンの値（値の型と同じ型の変種が無ければ `none`） -/
def put (sub : Subject) (s : Sample) : Option Value :=
  match sub.ty.find s.ty with
  | some _ => wrap sub.ty s.val
  | none => none

/--
値 `s` を、変種と同じ型の変数 `v` へ入れてから、ユニオンの型のローカル変数 `u` へ入れる文。
`null` は変数に入れられないので、`null as U` を書く。
-/
def hold (sub : Subject) (s : Sample) (u : String := "u") (v : String := "s") : List String :=
  if s.var then
    s.pre ++ [ tyName s.ty ++ " " ++ v ++ " = " ++ s.expr ++ ";",
               sub.spell ++ " " ++ u ++ " = " ++ v ++ " as " ++ sub.castTo ++ ";" ]
  else [sub.spell ++ " " ++ u ++ " = null as " ++ sub.castTo ++ ";"]

/-- 変種の構造体の値を作ってから、値 `s` を入れたユニオンの値を、ローカル変数 `u` に置く文 -/
def enter (sub : Subject) (s : Sample) (u : String := "u") : List String := sub.keep ++ sub.hold s u

/-- 値を返す関数へ書ける値 -/
def movables (sub : Subject) : List Sample := sub.samples.filter (·.movable)

/-- 番号で選んだ値を入れたユニオンの値を返す関数の名前 -/
def pickFn (sub : Subject) : String := "cv_pick_" ++ sub.name

/-- 値 `s` を入れたユニオンの値を返す文（変数の名前に、番号 `i` を付ける） -/
def giveBack (sub : Subject) (s : Sample) (i : Nat) : String :=
  if s.var then
    tyName s.ty ++ " m" ++ toString i ++ " = " ++ s.expr ++ "; return m" ++ toString i ++ " as " ++ sub.castTo ++ ";"
  else "return null as " ++ sub.castTo ++ ";"

/--
番号で選んだ値を入れたユニオンの値を返す関数の宣言。
値ごとに分岐を分けて、1つの基本ブロックに、ユニオンへの変換を1つだけ置く。
-/
def pickDecl (sub : Subject) : String :=
  let ms := sub.movables.zipIdx
  "\n".intercalate (
    [sub.spell ++ " " ++ sub.pickFn ++ "(int k) {"] ++
    ms.dropLast.map (fun (s, i) => "    if (k == " ++ toString i ++ ") { " ++ sub.giveBack s i ++ " }") ++
    (ms.getLast?.toList.map fun (s, i) => "    " ++ sub.giveBack s i) ++ ["}"])

/-- 値 `s` を入れたユニオンの値を返す関数の名前 -/
def makerFn (sub : Subject) (s : Sample) : String := "cv_mk_" ++ sub.key ++ "_" ++ s.word

/-- 値 `s` を入れたユニオンの値を返す関数の宣言（値を返す関数へ書ける値だけに使う） -/
def makerDecl (sub : Subject) (s : Sample) : String :=
  sub.spell ++ " " ++ sub.makerFn s ++ "() { " ++
    (if s.var then tyName s.ty ++ " made = " ++ s.expr ++ "; return made as " ++ sub.castTo ++ ";"
     else "return null as " ++ sub.castTo ++ ";") ++ " }"

/-- 全ての変種の `is` の結果を、宣言の順に並べた文字列の式（`e` は、ユニオンの値の式） -/
def flagsExpr (sub : Subject) (e : String) : String :=
  "\"" ++ " ".intercalate (sub.arms.map fun t => "{" ++ e ++ " is " ++ sub.armName t ++ "}") ++ "\""

/-- 全ての変種の `is` の結果を返す関数の名前 -/
def isFn (sub : Subject) : String := "cv_is_" ++ sub.name

/-- 全ての変種の `is` の結果を返す関数の宣言（ユニオンの値を、仮引数で受け取る） -/
def isDecl (sub : Subject) : String :=
  "string " ++ sub.isFn ++ "(" ++ sub.spell ++ " v) { return " ++ sub.flagsExpr "v" ++ "; }"

/-- 変種 `t` を取り出して、値の表記を返す関数の名前 -/
def getFn (sub : Subject) (t : Ty) : String := "cv_get_" ++ sub.name ++ "_" ++ tyKey t

/-- 変種 `t` を取り出して、値の表記を返す関数の宣言（ユニオンの値を、仮引数で受け取る） -/
def getDecl (sub : Subject) (t : Ty) : String :=
  "string " ++ sub.getFn t ++ "(" ++ sub.spell ++ " v) { " ++ tyName t ++ " x = v as " ++ sub.armName t ++ "; return " ++
    showExpr t "x" ++ "; }"

/-- 有効な変種の名前と値を1行にする関数の名前 -/
def showFn (sub : Subject) : String := "cv_show_" ++ sub.name

/-- 変種 `i`（型 `t`）が有効なときに、その名前と値を行へ足す文 -/
def showStmt (sub : Subject) (i : Nat) (t : Ty) : String :=
  let x := "x" ++ toString i
  let take := if t == .null then "" else tyName t ++ " " ++ x ++ " = v as " ++ sub.armName t ++ "; "
  "    if (v is " ++ sub.armName t ++ ") { " ++ take ++ "r = r + \"" ++ tyName t ++ "=\" + " ++ showExpr t x ++ " + \";\"; }"

/-- 有効な変種の名前と値を1行にする関数の宣言（全ての変種を `is` で調べ、真になった変種を `as` で取り出して並べる） -/
def showDecl (sub : Subject) : String :=
  "\n".intercalate (
    ["string " ++ sub.showFn ++ "(" ++ sub.spell ++ " v) {", "    string r = \"\";"] ++
    sub.arms.zipIdx.map (fun (t, i) => sub.showStmt i t) ++
    ["    return r;", "}"])

end Subject

/-- 全ての変種の `is` の結果を、宣言の順に並べた行 -/
def flagsText (sub : Subject) (x : Value) : String :=
  " ".intercalate (sub.arms.map fun t =>
    match holds sub.ty x t with
    | some true => "true"
    | some false => "false"
    | none => missing)

/-- 値 `s` を入れたユニオンの、全ての変種の `is` の結果の行（入れられない値は、誤りの目印） -/
def flagsOf (sub : Subject) (s : Sample) : String := ((sub.put s).map (flagsText sub)).getD missing

/-- 値 `s` を入れたユニオンから、型 `t` の変種を取り出した結果（入れられない値と、変種に無い型は `none`） -/
def takenOf (sub : Subject) (s : Sample) (t : Ty) : Option Taken := (sub.put s).bind fun x => take sub.ty x t

/-- 値 `s` を入れたユニオンから、有効な変種を取り出した値の行（入れられない値は、誤りの目印） -/
def valueLineOf (sub : Subject) (s : Sample) : String :=
  match takenOf sub s s.ty with
  | some (.value v) => lineOf v
  | _ => missing

/-- 単精度と倍精度の値のビット列 -/
def bitsF15 : Nat := 0x3FC00000
def bitsFNegZero : Nat := 0x80000000
def bitsF25 : Nat := 0x40200000
def bitsF35 : Nat := 0x40600000
def bitsFMax : Nat := 0x7F7FFFFF
def bitsD01 : Nat := 0x3FB999999999999A
def bitsDNeg225 : Nat := 0xC002000000000000
def bitsD45 : Nat := 0x4012000000000000
def bitsD65 : Nat := 0x401A000000000000
def bitsD75 : Nat := 0x401E000000000000

#guard Float.ofRat Float.binary32 3 2 false == bitsF15 && Float.zeroBits Float.binary32 true == bitsFNegZero
#guard Float.ofRat Float.binary32 5 2 false == bitsF25 && Float.ofRat Float.binary32 7 2 false == bitsF35
#guard Float.ofRat Float.binary32 (2 ^ 128 - 2 ^ 104) 1 false == bitsFMax
#guard Float.ofRat Float.binary64 1 10 false == bitsD01 && Float.ofRat Float.binary64 (-9) 4 false == bitsDNeg225
#guard Float.ofRat Float.binary64 9 2 false == bitsD45 && Float.ofRat Float.binary64 13 2 false == bitsD65
#guard Float.ofRat Float.binary64 15 2 false == bitsD75

/-- 80文字の文字列（短い文字列の最適化に収まらない長さ） -/
def longText : String := String.join (List.replicate 8 "0123456789")

/-- `typedef Tri = string | int | bool;`（チュートリアルの「ユニオン型」の `Value` と同じ変種） -/
def uTri : Subject :=
  { name := "Tri", arms := [.text, .int .int, .bool],
    samples := [sText "hello" "hello", sText "empty" "", sInt .int 42, sInt .int (-1), sBool true, sBool false] }

/-- `typedef Vi = int | string;`（チュートリアルの「実行時型判別」の `Value` と同じ変種） -/
def uVi : Subject :=
  { name := "Vi", arms := [.int .int, .text],
    samples := [sInt .int 2147483647, sInt .int (-2147483648), sText "spaced" "a b  c", sText "long" longText] }

/-- 整数の型 `t` の、境界の値と、上位のビットまで使う値 -/
def intSamples (t : IntTy) : List Sample :=
  let third : Int :=
    match t with
    | .tiny => -1
    | .utiny => 170
    | .short => -2
    | .ushort => 43690
    | .int => 305419896
    | .uint => 2863311530
    | .long | .isize => 81985529216486895
    | .ulong | .usize => 18364758544493064720
    | .char => 65
  [sInt t t.minVal, sInt t t.maxVal, sInt t third]

/-- `typedef Num = tiny | utiny | short | ushort | int | uint | long | ulong;`（幅と符号だけが違う、8つの整数の型） -/
def uNum : Subject :=
  { name := "Num", arms := IntTy.arith.map .int, samples := IntTy.arith.flatMap intSamples }

/-- `typedef Mix = bool | char | float | double | string;`（大きさと表し方の違う変種） -/
def uMix : Subject :=
  { name := "Mix", arms := [.bool, .int .char, .float .float, .float .double, .text],
    samples :=
      [ sBool true, sBool false, sChar 0, sChar 122 (some "'z'"), sChar 200,
        sFloat .float "1p5" "1.5" bitsF15, sFloat .float "negzero" "-0.0" bitsFNegZero,
        sFloat .double "0p1" "0.1" bitsD01, sFloat .double "m2p25" "-2.25" bitsDNeg225,
        sText "five" "five", sText "wide" "日本語 text" ] }

/-- `typedef Uf = ufloat | double | float | udouble;`（ビット列の形式が同じ変種を、2つずつ持つ） -/
def uUf : Subject :=
  { name := "Uf", arms := [.float .ufloat, .float .double, .float .float, .float .udouble],
    samples :=
      [ sFloat .ufloat "1p5" "1.5" bitsF15, sFloat .double "6p5" "6.5" bitsD65,
        sFloat .float "2p5" "2.5" bitsF25, sFloat .udouble "4p5" "4.5" bitsD45 ] }

/-- `typedef Agg = Pt | Trio | int[] | int* | null;`（大きさの違う構造体、スライス、ポインタ、`null`） -/
def uAgg : Subject :=
  { name := "Agg", arms := [.record "Pt", .record "Trio", .slice (.int .int), .pointer (.int .int), .null],
    samples :=
      [ sPt 3 (-4), sTrio 1 (-2) 9000000000, sSlice "empty" [], sSlice "one" [7], sSlice "three" [7, 8, 9],
        sPointer .int 31, sNull ] }

/-- `typedef Nu = int | null;` -/
def uNu : Subject :=
  { name := "Nu", arms := [.int .int, .null], samples := [sInt .int 0, sInt .int 31337, sNull] }

/-- `typedef Il = int | long;`（数値の変種が2つ） -/
def uIl : Subject :=
  { name := "Il", arms := [.int .int, .int .long],
    samples := [sInt .int 5, sInt .long 5, sInt .int (-7), sInt .long 9000000000] }

/-- `typedef Iu = int | uint;`（幅が同じで、符号だけが違う変種） -/
def uIu : Subject :=
  { name := "Iu", arms := [.int .int, .int .uint],
    samples := [sInt .int (-1), sInt .uint 4294967295, sInt .int 2147483647, sInt .uint 2147483648] }

/-- `typedef Ni = Named | int;`（インターフェースの変種） -/
def uNi : Subject :=
  { name := "Ni", arms := [.face "Named", .int .int], samples := [sNamed 77, sInt .int 6161, sInt .int (-5)] }

/-- `typedef Av = int[3] | string;`（固定長の配列の変種） -/
def uAv : Subject :=
  { name := "Av", arms := [.array (.int .int) 3, .text], samples := [sArray "three" [7, 8, 9], sText "arr" "arr"] }

/-- `typedef St = string[] | int;`（`string` のスライスの変種） -/
def uSt : Subject :=
  { name := "St", arms := [.slice .text, .int .int],
    samples := [sTexts "two" ["a", "bc"], sTexts "empty" [], sInt .int 3] }

/-- `typedef Pk = Pt | Trio | int* | Named | int;`（全ての変種を、型パターンに書けるユニオン） -/
def uPk : Subject :=
  { name := "Pk", arms := [.record "Pt", .record "Trio", .pointer (.int .int), .face "Named", .int .int],
    samples := [sPt 5 6, sTrio (-1) 2 (-9000000000), sPointer .int 41, sNamed 88, sInt .int 9] }

/-- 14個の変種を持つユニオン（8つの整数の型、`bool`、`char`、`float`、`double`、`string`、`null`） -/
def uAll : Subject :=
  { name := "All",
    arms := IntTy.arith.map .int ++ [.bool, .int .char, .float .float, .float .double, .text, .null],
    samples :=
      [ sInt .tiny (-5), sInt .utiny 200, sInt .short (-300), sInt .ushort 60000, sInt .int 70000,
        sInt .uint 3000000000, sInt .long (-5000000000), sInt .ulong 10000000000000000000,
        sBool true, sChar 65 (some "'A'"), sFloat .float "3p5" "3.5" bitsF35, sFloat .double "7p5" "7.5" bitsD75,
        sText "all" "all", sNull ] }

/-- `int | null`（インラインのユニオン） -/
def uInN : Subject :=
  { name := "InIn", arms := [.int .int, .null], inline := true, samples := [sInt .int 61001, sNull] }

/-- `int | string | null`（インラインのユニオン） -/
def uInT : Subject :=
  { name := "InIsn", arms := [.int .int, .text, .null], inline := true,
    samples := [sInt .int 61002, sText "inl" "inl", sNull] }

/-- `string | null`（インラインのユニオン） -/
def uInH : Subject :=
  { name := "InSn", arms := [.text, .null], inline := true, samples := [sText "inh" "inh", sNull] }

/-- 表の形で確かめるユニオンの型 -/
def subjects : List Subject :=
  [uTri, uVi, uNum, uMix, uUf, uAgg, uNu, uIl, uIu, uNi, uAv, uSt, uPk, uAll, uInN, uInT, uInH]

/-- ユニオンの型と、入れておく値の組の全て -/
def allPairs : List (Subject × Sample) := subjects.flatMap fun sub => sub.samples.map fun s => (sub, s)

-- どの値も、型が変種のどれかと完全に一致する（値からユニオンへの変換の規則のうち、型が一致する値の規則だけを使う）
#guard allPairs.all fun (sub, s) => (sub.ty.find s.ty).isSome
-- どの値も、ユニオンへ入れた値が決まり、その値はユニオンの型に合っている
#guard allPairs.all fun (sub, s) =>
  match sub.put s with
  | some x => fits sub.ty x && x.payload == s.val
  | none => false
-- どの変種にも、入れておく値が1つ以上ある
#guard subjects.all fun sub => sub.arms.all fun t => sub.samples.any (·.ty == t)
-- 同じユニオンの値の語は、重ならない
#guard subjects.all fun sub => (dedup (sub.samples.map (·.word))).length == sub.samples.length
-- ユニオンの名前は、重ならない
#guard (dedup (subjects.map (·.name))).length == subjects.length
-- 同じ型の変種を2つ持つユニオンは無い
#guard subjects.all fun sub => (dedup sub.arms).length == sub.arms.length
-- ユニオンの型は、変種の個数が2つ、3つ、それより多いものを含む
#guard [2, 3, 5, 8, 14].all fun n => subjects.any (·.arms.length == n)
-- 整数の値は、型の範囲の中にある
#guard allPairs.all fun (_, s) =>
  match s.val with
  | .int t v => decide (t.minVal ≤ v) && decide (v ≤ t.maxVal)
  | _ => true

#guard uTri.decls == ["typedef Tri = string | int | bool;"]
#guard uTri.hold (sInt .int 42) == ["int s = 42;", "Tri u = s as Tri;"]
#guard uNu.hold sNull == ["Nu u = null as Nu;"]
#guard uInN.hold (sInt .int 61001) == ["int s = 61001;", "int | null u = s as (int | null);"]
#guard uInN.hold sNull == ["int | null u = null as (int | null);"]
#guard uAgg.hold (sPointer .int 31) == ["int cell = 31;", "int* s = &cell;", "Agg u = s as Agg;"]
#guard uNi.hold (sNamed 77) == ["Dog holder = Dog{id: 77};", "Named s = holder as Named;", "Ni u = s as Ni;"]
#guard uAgg.keep == ["Pt keep0 = Pt{x: 0, y: 0};", "Trio keep1 = Trio{a: 0, b: 0, c: 0};"] && uTri.keep == []
#guard uNu.pickDecl ==
  "Nu cv_pick_Nu(int k) {\n    if (k == 0) { int m0 = 0; return m0 as Nu; }\n    if (k == 1) { int m1 = 31337; return m1 as Nu; }\n    return null as Nu;\n}"
#guard uInN.pickDecl ==
  "int | null cv_pick_InIn(int k) {\n    if (k == 0) { int m0 = 61001; return m0 as (int | null); }\n    return null as (int | null);\n}"
#guard uTri.makerDecl (sInt .int 42) == "Tri cv_mk_tri_int_42() { int made = 42; return made as Tri; }"
#guard uNu.makerDecl sNull == "Nu cv_mk_nu_null() { return null as Nu; }"
#guard uTri.isDecl == "string cv_is_Tri(Tri v) { return \"{v is string} {v is int} {v is bool}\"; }"
#guard uTri.getDecl (.int .int) == "string cv_get_Tri_int(Tri v) { int x = v as int; return \"{x}\"; }"
#guard flagsOf uTri (sInt .int 42) == "false true false" && flagsOf uNu sNull == "false true"
#guard valueLineOf uTri (sText "hello" "hello") == "string=[hello];" && valueLineOf uNu sNull == "null=;"
#guard valueLineOf uNum (sInt .long (-9223372036854775808)) == "long=-9223372036854775808;"

end CmVerify.Items.Cm.Conv11
