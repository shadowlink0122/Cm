import CmVerify.Item
import CmVerify.Gen.Basic
import CmVerify.Spec.Union

/-!
# CM-CONV-10 の、ユニオンの型と、入れる値

検査するユニオンの型（`Subject`）と、そこへ入れる値（`Sample`）の表を置く。
ユニオンの型ごとに、有効な変種の名前と値を1行にする関数（`cv_show_<名前>`）を作り、期待する行は、`Spec.Union.wrap` の結果から同じ形で作る。

- 行の形は、`<変種の型>=<値>;` である（`int=42;`、`string=[hello];`、`null=;`、`Pt=3,4;`、`int[]=3: 7 8 9;`）
- 関数は、全ての変種を `is` で調べて、真になった変種を全て並べる（有効な変種が1つだけなら、期待する行と同じになる）
  - ペイロード付きのenumの変種だけは、`is` で調べずに、他の変種がどれも真でないときに `as` で取り出して出力する（理由は `lateArm` に書く）
- 浮動小数は、ビット列を整数として出力する
- ユニオンの値を、`println` と文字列の補間へ直接渡さない
-/

namespace CmVerify.Items.Cm.Conv10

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
  | "Qt" => [("x", .int .int), ("y", .int .int)]
  | "Trio" => [("a", .int .long), ("b", .int .long), ("c", .int .long)]
  | "Dog" => [("id", .int .int)]
  | _ => []

/-- 検査で使うペイロード付きのenumの、バリアントの名前（ペイロードの無いenumは、空の並び） -/
def choiceArms : String → List String
  | "Shape" => ["Circle", "Square", "Empty"]
  | _ => []

/-- ペイロード付きのenumかどうか -/
def hasPayload (name : String) : Bool := !(choiceArms name).isEmpty

/--
`is` で調べずに、他の変種がどれも有効でないときに `as` で取り出して確かめる変種かどうか（ペイロード付きのenum）。

今の `cm` では、この変種への `is` が、`bool` の1バイトの領域へenumの大きさの値を書くコードになり、結果が最適化レベルで変わる。
-/
def lateArm : Ty → Bool
  | .choice name => hasPayload name
  | _ => false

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

/-- 浮動小数のビット列を入れる整数の型 -/
def bitsTy (f : FloatTy) : String := if f.fmt.width == 32 then "uint" else "ulong"

/-- 型を使うために要る宣言（構造体、enum、インターフェース、ビット列を読む関数） -/
def tyDecls : Ty → List String
  | .float f =>
    [bitsTy f ++ " cv_bits_" ++ f.name ++ "(" ++ f.name ++ " d) { " ++ bitsTy f ++ "* p = (&d) as " ++ bitsTy f ++ "*; return *p; }"]
  | .record n =>
    ["struct " ++ n ++ " { " ++ String.join ((recordFields n).map fun (f, t) => tyName t ++ " " ++ f ++ "; ") ++ "}"]
  | .choice "Color" =>
    [ "enum Color { Red, Green = 5, Blue }",
      "string cv_text_Color(Color c) { int n = c as int; return \"{n}\"; }" ]
  | .choice "Shape" =>
    [ "enum Shape { Circle(int), Square(long), Empty }",
      "string cv_text_Shape(Shape s) {\n    match (s) {\n        Shape::Circle(r) => { return \"Circle({r})\"; }\n        Shape::Square(w) => { return \"Square({w})\"; }\n        Shape::Empty => { return \"Empty\"; }\n    }\n    return \"none\";\n}" ]
  | .face "Named" =>
    [ "interface Named { int tag(); }",
      "struct Dog { int id; }",
      "impl Dog for Named { int tag() { return self.id; } }" ]
  | .slice e => tyDecls e
  | .array e _ => tyDecls e
  | .pointer t => tyDecls t
  | _ => []

#guard tyDecls (.record "Pt") == ["struct Pt { int x; int y; }"]
#guard tyDecls (.float .float) == ["uint cv_bits_float(float d) { uint* p = (&d) as uint*; return *p; }"]
#guard tyDecls (.float .double) == ["ulong cv_bits_double(double d) { ulong* p = (&d) as ulong*; return *p; }"]

/-- 64ビットの整数を、下位の32ビットの値と、上位の32ビットの種類（全て0、全て1、それ以外）に分けた表記 -/
def splitText (v : Int) : String :=
  let lo := v % 4294967296
  let hi := (v - lo) / 4294967296
  toString lo ++ "/" ++ (if hi == 0 then "zero" else if hi == -1 then "ones" else "other")

#guard splitText (-7) == "4294967289/ones" && splitText 4294967289 == "4294967289/zero"
#guard splitText 5000000000 == "705032704/other" && splitText 0 == "0/zero" && splitText (-1) == "4294967295/ones"

/-- 入れる値 -/
structure Sample where
  /-- 名前に使う語 -/
  word : String
  /-- 値 -/
  val : Val
  /-- 値を作る式（変数の宣言の初期化子に書く） -/
  expr : String := ""
  /-- 式より前に置く文（指す先の変数など） -/
  pre : List String := []
  /-- 変数に入れられるかどうか（`null` は、変数に入れられない） -/
  var : Bool := true
  /-- 場所へ直接書けるリテラル -/
  lit : Option String := none
  deriving Inhabited

namespace Sample

/-- 値の型のCmでの表記 -/
def tyText (s : Sample) : String := tyName s.val.ty

/-- 値を返す関数の宣言（式より前に置く文が無い値だけに使う） -/
def maker (s : Sample) (fn : String) : String :=
  s.tyText ++ " " ++ fn ++ "() { " ++ s.tyText ++ " made = " ++ s.expr ++ "; return made; }"

end Sample

/-- 整数の値を作る式 -/
def intExpr (t : IntTy) (v : Int) : String :=
  if t == .int then (if v == -2147483648 then "-2147483647 - 1" else toString v)
  else if t == .long then (if v == -9223372036854775808 then "-9223372036854775807 - 1" else toString v)
  else if v < 0 then "(" ++ toString v ++ ") as " ++ t.name
  else toString v ++ " as " ++ t.name

/-- 名前に使う、整数の値の語 -/
def intWord (v : Int) : String := if v < 0 then "m" ++ toString (-v) else toString v

/-- 整数の値（`int` の範囲のリテラルで書ける値は、場所へ直接書ける） -/
def sInt (t : IntTy) (v : Int) : Sample :=
  { word := t.name ++ "_" ++ intWord v, val := .int t v, expr := intExpr t v,
    lit := if t == .int && v != -2147483648 then some (toString v) else none }

/-- `char` の値（文字のリテラルで書ける値は、場所へ直接書ける） -/
def sChar (code : Nat) (lit : Option String := none) : Sample :=
  { word := "char_" ++ toString code, val := .int .char code,
    expr := lit.getD (toString code ++ " as char"), lit }

/-- `bool` の値 -/
def sBool (b : Bool) : Sample :=
  let t := if b then "true" else "false"
  { word := "bool_" ++ t, val := .bool b, expr := t, lit := some t }

/-- `string` の値 -/
def sText (word s : String) : Sample :=
  { word := "text_" ++ word, val := .text s, expr := textLit s, lit := some (textLit s) }

/-- 浮動小数の値（`text` は10進の表記、`bits` はビット列。`double` のほかの型は、`as` で型を決める） -/
def sFloat (f : FloatTy) (word text : String) (bits : Nat) : Sample :=
  { word := f.name ++ "_" ++ word, val := .float f bits,
    expr := if f == .double then text else text ++ " as " ++ f.name }

/-- `int` の値の並びの表記 -/
def intList (xs : List Int) : String := "[" ++ ", ".intercalate (xs.map toString) ++ "]"

/-- `int` のスライスの値 -/
def sSlice (word : String) (xs : List Int) : Sample :=
  { word := "slice_" ++ word, val := .slice (.int .int) (xs.map (.int .int ·)), expr := intList xs }

/-- `int` の固定長の配列の値 -/
def sArray (word : String) (xs : List Int) : Sample :=
  { word := "array_" ++ word, val := .array (.int .int) (xs.map (.int .int ·)), expr := intList xs }

/-- 構造体 `Pt` の値 -/
def sPt (x y : Int) : Sample :=
  { word := "pt", val := .record "Pt" [.int .int x, .int .int y],
    expr := "Pt{x: " ++ toString x ++ ", y: " ++ toString y ++ "}" }

/-- 構造体 `Trio` の値 -/
def sTrio (word : String) (a b c : Int) : Sample :=
  { word := "trio_" ++ word, val := .record "Trio" [.int .long a, .int .long b, .int .long c],
    expr := "Trio{a: " ++ toString a ++ ", b: " ++ toString b ++ ", c: " ++ toString c ++ "}" }

/-- `int` へのポインタの値（指す先のローカル変数 `cell` に、`n` を入れておく。指す先の番号には、`n` を使う） -/
def sPointer (n : Nat) : Sample :=
  { word := "ptr", val := .pointer (.int .int) n, pre := ["int cell = " ++ toString n ++ ";"], expr := "&cell" }

/-- `null` -/
def sNull : Sample := { word := "null", val := .null, var := false, lit := some "null" }

/-- インターフェース `Named` の値（構造体 `Dog` を、名前 `holder` のローカル変数に作ってから包む） -/
def sNamed (holder : String) (id : Int) : Sample :=
  { word := "named", val := .face "Named" (.record "Dog" [.int .int id]),
    pre := ["Dog " ++ holder ++ " = Dog{id: " ++ toString id ++ "};"], expr := holder }

/-- ペイロードの無いenum `Color` の値（バリアントの番号には、バリアントの整数の値を使う） -/
def sColor (name : String) (n : Nat) : Sample :=
  { word := "color_" ++ name.toLower, val := .choice "Color" n [], expr := "Color::" ++ name }

/-- ペイロード付きのenum `Shape` の値 -/
def sShape (arm : Nat) (payload : Option (IntTy × Int)) : Sample :=
  let name := (choiceArms "Shape").getD arm "Empty"
  { word := "shape_" ++ name.toLower,
    val := .choice "Shape" arm (payload.toList.map fun (t, v) => .int t v),
    expr := "Shape::" ++ name ++ (match payload with
      | some (_, v) => "(" ++ toString v ++ ")"
      | none => "") }

/-- ユニオンの型（検査の対象） -/
structure Subject where
  /-- `typedef` の名前 -/
  name : String
  /-- 変種の型（宣言に書く順） -/
  arms : List Ty
  /-- `string` の変種の中身を読まない（今の `cm` で、整数が `string` の変種として入る組に使う。中身を読むと異常終了する） -/
  shy : Bool := false
  /-- `long` の変種を、下位の32ビットの値と、上位の32ビットの種類に分けて出力する（今の `cm` で、上位が実行のたびに変わる組に使う） -/
  split : Bool := false
  /-- 型に `typedef` の名前を付けずに、使う場所へ変種の並びを直接書く（インラインのユニオン） -/
  inline : Bool := false
  /-- 宣言で、型の別名を使って書く変種（変種の型と、別名） -/
  alias : List (Ty × String) := []
  /-- 代入の前に入れておく値（2つ。確かめる値と変種の違う方を使う） -/
  seedA : Sample
  seedB : Sample
  deriving Inhabited

namespace Subject

/-- 意味論の型 -/
def ty (sub : Subject) : UnionTy := { arms := sub.arms }

/-- 変種の並びの表記（別名で書く変種は、別名で書く） -/
def armsText (sub : Subject) : String :=
  " | ".intercalate (sub.arms.map fun t => ((sub.alias.find? (·.1 == t)).map (·.2)).getD (tyName t))

/-- 使う場所に書く、型の表記（インラインのユニオンは、変種の並び） -/
def spell (sub : Subject) : String := if sub.inline then sub.armsText else sub.name

/-- 型の宣言（別名と、`typedef` のユニオン。インラインのユニオンには、ユニオンの宣言が無い） -/
def typedefs (sub : Subject) : List String :=
  sub.alias.map (fun (t, a) => "typedef " ++ a ++ " = " ++ tyName t ++ ";") ++
    (if sub.inline then [] else ["typedef " ++ sub.name ++ " = " ++ sub.armsText ++ ";"])

/-- 有効な変種の名前と値を1行にする関数の名前 -/
def showFn (sub : Subject) : String := "cv_show_" ++ sub.name

/-- 変種 `i`（型 `t`）が有効なときに、その名前と値を行へ足す文 -/
def armStmt (sub : Subject) (i : Nat) (t : Ty) : String :=
  let n := toString i
  let x := "x" ++ n
  let T := tyName t
  let take := T ++ " " ++ x ++ " = v as " ++ T ++ "; "
  let plain := (take, "\"" ++ T ++ "={" ++ x ++ "};\"")
  let (pre, expr) : String × String :=
    match t with
    | .int .char => (take ++ "int c" ++ n ++ " = " ++ x ++ " as int; ", "\"char={c" ++ n ++ "};\"")
    | .int .long =>
      if sub.split then
        (take ++ "long h" ++ n ++ " = " ++ x ++ " >> 32; long l" ++ n ++ " = " ++ x ++ " & 4294967295; string w" ++ n ++
           " = \"other\"; if (h" ++ n ++ " == 0) { w" ++ n ++ " = \"zero\"; } if (h" ++ n ++ " == -1) { w" ++ n ++ " = \"ones\"; } ",
         "\"long={l" ++ n ++ "}/\" + w" ++ n ++ " + \";\"")
      else plain
    | .int _ => plain
    | .bool => plain
    | .float f =>
      (take ++ bitsTy f ++ " b" ++ n ++ " = cv_bits_" ++ T ++ "(" ++ x ++ "); ", "\"" ++ T ++ "={b" ++ n ++ "};\"")
    | .text => if sub.shy then ("", "\"string=;\"") else (take, "\"string=[{" ++ x ++ "}];\"")
    | .null => ("", "\"null=;\"")
    | .record name =>
      (take, "\"" ++ T ++ "=" ++ ",".intercalate ((recordFields name).map fun (f, _) => "{" ++ x ++ "." ++ f ++ "}") ++ ";\"")
    | .choice name => (take, "\"" ++ T ++ "=\" + cv_text_" ++ name ++ "(" ++ x ++ ") + \";\"")
    | .face _ => (take, "\"" ++ T ++ "={" ++ x ++ ".tag()};\"")
    | .slice _ =>
      (take ++ "string e" ++ n ++ " = \"\"; for (int k" ++ n ++ " = 0; k" ++ n ++ " < " ++ x ++ ".len(); k" ++ n ++ "++) { e" ++ n ++
         " = e" ++ n ++ " + \" {" ++ x ++ "[k" ++ n ++ "]}\"; } ",
       "\"" ++ T ++ "={" ++ x ++ ".len()}:\" + e" ++ n ++ " + \";\"")
    | .array _ len =>
      (take, "\"" ++ T ++ "=" ++ ",".intercalate ((List.range len).map fun k => "{" ++ x ++ "[" ++ toString k ++ "]}") ++ ";\"")
    | .pointer _ => (take, "\"" ++ T ++ "={*" ++ x ++ "};\"")
  let cond := if lateArm t then "r.len() == 0" else "v is " ++ T
  "    if (" ++ cond ++ ") { " ++ pre ++ "r = r + " ++ expr ++ "; }"

/-- 有効な変種の名前と値を1行にする関数の宣言（`is` で調べない変種は、他の変種の後で確かめる） -/
def showDecl (sub : Subject) : String :=
  let arms := sub.arms.zipIdx
  "\n".intercalate (
    ["string " ++ sub.showFn ++ "(" ++ sub.spell ++ " v) {", "    string r = \"\";"] ++
    (arms.filter (fun (t, _) => !lateArm t) ++ arms.filter (fun (t, _) => lateArm t)).map (fun (t, i) => sub.armStmt i t) ++
    ["    return r;", "}"])

/-- ユニオンの型を使うために要る宣言の全て -/
def decls (sub : Subject) : List String :=
  sub.arms.flatMap tyDecls ++ sub.typedefs ++ [sub.showDecl]

/-- 式 `e` のユニオンの値の行を出力する文 -/
def say (sub : Subject) (e : String) : String := "println(" ++ sub.showFn ++ "(" ++ e ++ "));"

/-- 値 `s` を確かめる検査で、代入の前に入れておく値（`s` と型の違う方） -/
def seedFor (sub : Subject) (s : Sample) : Sample :=
  if sub.seedA.val.ty == s.val.ty then sub.seedB else sub.seedA

end Subject

mutual
/-- 値の表記（`cv_show_<名前>` が出力する形） -/
def valText (sub : Subject) : Val → String
  | .int t v => if sub.split && t == .long then splitText v else toString v
  | .bool b => if b then "true" else "false"
  | .float _ bits => toString bits
  | .text s => if sub.shy then "" else "[" ++ s ++ "]"
  | .null => ""
  | .record _ fields => ",".intercalate (valTexts sub fields)
  | .choice "Shape" arm payload =>
    (choiceArms "Shape").getD arm "none" ++
      (if payload.isEmpty then "" else "(" ++ ",".intercalate (valTexts sub payload) ++ ")")
  | .choice _ arm _ => toString arm
  | .face _ inner => valText sub inner
  | .slice _ items => toString items.length ++ ":" ++ String.join ((valTexts sub items).map (" " ++ ·))
  | .array _ items => ",".intercalate (valTexts sub items)
  | .pointer _ cell => toString cell
/-- 値の並びの表記 -/
def valTexts (sub : Subject) : List Val → List String
  | [] => []
  | v :: vs => valText sub v :: valTexts sub vs
end

/-- ユニオンの値の行（`cv_show_<名前>` が出力する形） -/
def render (sub : Subject) (x : Value) : String :=
  match sub.arms[x.tag]? with
  | some t => tyName t ++ "=" ++ valText sub x.payload ++ ";"
  | none => missing

/-- 値を入れたユニオンの値の行（規定しない組は `none`） -/
def wantOf (sub : Subject) (s : Sample) : Option String := (wrap sub.ty s.val).map (render sub)

/-- 単精度の `1.5`、`-0.0`、`2.5` と、倍精度の `0.1`、`-2.25`、`6.5` のビット列 -/
def bitsF15 : Nat := 0x3FC00000
def bitsFNegZero : Nat := 0x80000000
def bitsF25 : Nat := 0x40200000
def bitsD01 : Nat := 0x3FB999999999999A
def bitsDNeg225 : Nat := 0xC002000000000000
def bitsD65 : Nat := 0x401A000000000000
def bitsD75 : Nat := 0x401E000000000000
def bitsD25 : Nat := 0x4004000000000000

/-- 単精度の `3.5` と、倍精度の `4.5` のビット列 -/
def bitsF35 : Nat := 0x40600000
def bitsD45 : Nat := 0x4012000000000000

#guard Float.ofRat Float.binary32 3 2 false == bitsF15 && Float.zeroBits Float.binary32 true == bitsFNegZero
#guard Float.ofRat Float.binary32 5 2 false == bitsF25 && Float.ofRat Float.binary64 1 10 false == bitsD01
#guard Float.ofRat Float.binary64 (-9) 4 false == bitsDNeg225 && Float.ofRat Float.binary64 13 2 false == bitsD65
#guard Float.ofRat Float.binary64 15 2 false == bitsD75 && Float.ofRat Float.binary64 5 2 false == bitsD25
#guard Float.ofRat Float.binary32 7 2 false == bitsF35 && Float.ofRat Float.binary64 9 2 false == bitsD45

/-- `typedef Tri = string | int | bool;`（チュートリアルの `Value` と同じ変種） -/
def uTri : Subject :=
  { name := "Tri", arms := [.text, .int .int, .bool],
    seedA := sText "seed_tri" "seed-tri", seedB := sInt .int 1234567 }

/-- `typedef Num = tiny | utiny | short | ushort | int | uint | long | ulong;`（幅と符号だけが違う変種） -/
def uNum : Subject :=
  { name := "Num", arms := IntTy.arith.map .int,
    seedA := sInt .long 1234567890123, seedB := sInt .ushort 4660 }

/-- `typedef Mix = bool | char | float | double | string;` -/
def uMix : Subject :=
  { name := "Mix", arms := [.bool, .int .char, .float .float, .float .double, .text],
    seedA := sText "seed_mix" "seed-mix", seedB := sFloat .double "6p5" "6.5" bitsD65 }

/--
`typedef Uf = ufloat | double | float | udouble;`（負の値を入れない浮動小数の型の変種）。

`float` と `ufloat`、`double` と `udouble` は、値の表し方が同じで、型だけが違う。
`float` の変種を `ufloat` の変種の後に、`udouble` の変種を `double` の変種の後に書いて、値の表し方だけで変種を選ぶ誤りを見つける。
-/
def uUf : Subject :=
  { name := "Uf", arms := [.float .ufloat, .float .double, .float .float, .float .udouble],
    seedA := sFloat .double "7p5" "7.5" bitsD75, seedB := sFloat .ufloat "3p5" "3.5" bitsF35 }

/-- `typedef Agg = Pt | Trio | int[] | int* | null;`（大きさの違う構造体、スライス、ポインタ、`null`） -/
def uAgg : Subject :=
  { name := "Agg", arms := [.record "Pt", .record "Trio", .slice (.int .int), .pointer (.int .int), .null],
    seedA := sTrio "seed" 101 102 103, seedB := sSlice "seed" [51, 52] }

/-- `typedef Nu = int | null;` -/
def uNu : Subject :=
  { name := "Nu", arms := [.int .int, .null], seedA := sInt .int 31337, seedB := sNull }

/-- `typedef Il = int | long;`（チュートリアルの「タプル風パターン」と同じ変種） -/
def uIl : Subject :=
  { name := "Il", arms := [.int .int, .int .long],
    seedA := sInt .long 2234567890123, seedB := sInt .int 7654321 }

/-- `typedef Sl = string | long;`（数値の変種が1つで、先頭でない位置にある。10.3節の拡大で入る値を確かめる） -/
def uSl : Subject :=
  { name := "Sl", arms := [.text, .int .long], shy := true, split := true,
    seedA := sText "seed_sl" "seed-sl", seedB := sInt .long 4234567890123 }

/-- `typedef Si = string | int;`（数値の変種が1つで、先頭でない位置にある） -/
def uSi : Subject :=
  { name := "Si", arms := [.text, .int .int], shy := true,
    seedA := sText "seed_si" "seed-si", seedB := sInt .int 6234567 }

/-- `typedef Is = int | string;`（`null` の変種を持たない。型エラーを確かめる検査で使う） -/
def uIs : Subject :=
  { name := "Is", arms := [.int .int, .text],
    seedA := sText "seed_is" "seed-is", seedB := sInt .int 5234567 }

/-- `typedef Ds = double | string;` -/
def uDs : Subject :=
  { name := "Ds", arms := [.float .double, .text], shy := true,
    seedA := sText "seed_ds" "seed-ds", seedB := sFloat .double "7p5" "7.5" bitsD75 }

/-- `typedef Fs = float | string;` -/
def uFs : Subject :=
  { name := "Fs", arms := [.float .float, .text], shy := true,
    seedA := sText "seed_fs" "seed-fs", seedB := sFloat .float "2p5" "2.5" bitsF25 }

/-- `typedef Sz = isize | usize | string;`（ポインタと同じ幅の整数の変種） -/
def uSz : Subject :=
  { name := "Sz", arms := [.int .isize, .int .usize, .text],
    seedA := sText "seed_sz" "seed-sz", seedB := sInt .usize 5234567890123 }

/-- `typedef Zi = string | isize;`（数値の変種が `isize` だけで、先頭でない位置にある） -/
def uZi : Subject :=
  { name := "Zi", arms := [.text, .int .isize], shy := true,
    seedA := sText "seed_zi" "seed-zi", seedB := sInt .isize 6234567890123 }

/-- `typedef Zu = string | usize;`（数値の変種が `usize` だけで、先頭でない位置にある） -/
def uZu : Subject :=
  { name := "Zu", arms := [.text, .int .usize], shy := true,
    seedA := sText "seed_zu" "seed-zu", seedB := sInt .usize 7234567890123 }

/-- `typedef Ni = Named | int;`（インターフェースの変種。10.18節） -/
def uNi : Subject :=
  { name := "Ni", arms := [.face "Named", .int .int], seedA := sInt .int 6161, seedB := sNamed "spare" 44 }

/-- `typedef Av = int[3] | string;`（固定長の配列の変種） -/
def uAv : Subject :=
  { name := "Av", arms := [.array (.int .int) 3, .text],
    seedA := sText "seed_av" "seed-av", seedB := sArray "seed" [91, 92, 93] }

/-- `typedef Ec = Color | string;`（ペイロードの無いenumの変種） -/
def uEc : Subject :=
  { name := "Ec", arms := [.choice "Color", .text], seedA := sText "seed_ec" "seed-ec", seedB := sColor "Blue" 6 }

/-- `typedef Es = Shape | int;`（ペイロード付きのenumの変種） -/
def uEs : Subject :=
  { name := "Es", arms := [.choice "Shape", .int .int], seedA := sInt .int 4242, seedB := sShape 0 (some (.int, 5)) }

/-- `typedef Fl = bool | char | int;`（定数として見たときの値が同じになる、`char` と `int` の変種を持つ） -/
def uFl : Subject :=
  { name := "Fl", arms := [.bool, .int .char, .int .int], seedA := sBool false, seedB := sInt .int 51001 }

/-- `typedef Sn = string | null;` -/
def uSn : Subject :=
  { name := "Sn", arms := [.text, .null], seedA := sText "seed_sn" "seed-sn", seedB := sNull }

/-- `typedef Sb = string | bool;`（数値の変種を持たない） -/
def uSb : Subject :=
  { name := "Sb", arms := [.text, .bool], seedA := sText "seed_sb" "seed-sb", seedB := sBool true }

/-- `typedef Cs = char | string;`（数値の変種を持たない） -/
def uCs : Subject :=
  { name := "Cs", arms := [.int .char, .text], seedA := sText "seed_cs" "seed-cs", seedB := sChar 98 (some "'b'") }

/-- `int | null`（インラインのユニオン。チュートリアルの「インラインユニオン型」の例の型） -/
def uInN : Subject :=
  { name := "InN", arms := [.int .int, .null], inline := true, seedA := sInt .int 61001, seedB := sNull }

/-- `int | string | null`（インラインのユニオン。チュートリアルの例の「3型以上のユニオン」） -/
def uInT : Subject :=
  { name := "InT", arms := [.int .int, .text, .null], inline := true,
    seedA := sInt .int 61002, seedB := sText "seed_int" "seed-int" }

/-- `string | null`（インラインのユニオン。チュートリアルの例の、構造体のフィールドの型） -/
def uInH : Subject :=
  { name := "InH", arms := [.text, .null], inline := true, seedA := sText "seed_inh" "seed-inh", seedB := sNull }

/-- `typedef Ak = CvCount | string;`（`typedef CvCount = int;`。整数の変種を、型の別名で書く） -/
def uAk : Subject :=
  { name := "Ak", arms := [.int .int, .text], alias := [(.int .int, "CvCount")],
    seedA := sText "seed_ak" "seed-ak", seedB := sInt .int 71001 }

/-- `typedef An = null | CvCount;`（別名で書いた整数の変種の前に、`null` の変種がある） -/
def uAn : Subject :=
  { name := "An", arms := [.null, .int .int], alias := [(.int .int, "CvCount")], seedA := sInt .int 71002, seedB := sNull }

/-- `typedef Al = CvLabel | int;`（`typedef CvLabel = string;`。`string` の変種を、型の別名で書く） -/
def uAl : Subject :=
  { name := "Al", arms := [.text, .int .int], alias := [(.text, "CvLabel")],
    seedA := sInt .int 71003, seedB := sText "seed_al" "seed-al" }

/-- `typedef Ap = CvSpot | int;`（`typedef CvSpot = Pt;`。構造体の変種を、型の別名で書く） -/
def uAp : Subject :=
  { name := "Ap", arms := [.record "Pt", .int .int], alias := [(.record "Pt", "CvSpot")],
    seedA := sInt .int 71004, seedB := sPt 81 82 }

/-- 型が変種と一致する値の組（全て） -/
def exactAll : List (Subject × Sample) :=
  [ (uTri, sText "hello" "hello"), (uTri, sText "empty" ""),
    (uTri, sText "long" "the quick brown fox jumps over the lazy dog 0123456789"),
    (uTri, sText "kana" "こんにちは、世界"),
    (uTri, sInt .int 42), (uTri, sInt .int (-1)), (uTri, sInt .int 2147483647), (uTri, sInt .int (-2147483648)),
    (uTri, sBool true), (uTri, sBool false),
    (uNum, sInt .tiny (-128)), (uNum, sInt .tiny 100), (uNum, sInt .utiny 255), (uNum, sInt .short (-32768)),
    (uNum, sInt .ushort 65535), (uNum, sInt .int 123456), (uNum, sInt .int (-2147483648)),
    (uNum, sInt .uint 4294967295), (uNum, sInt .long (-9223372036854775808)), (uNum, sInt .long 5000000000),
    (uNum, sInt .ulong 18446744073709551615), (uNum, sInt .ulong 9223372036854775808),
    (uMix, sBool true), (uMix, sChar 97 (some "'a'")), (uMix, sChar 200),
    (uMix, sFloat .float "1p5" "1.5" bitsF15), (uMix, sFloat .float "negzero" "-0.0" bitsFNegZero),
    (uMix, sFloat .double "0p1" "0.1" bitsD01), (uMix, sFloat .double "neg2p25" "-2.25" bitsDNeg225),
    (uMix, sText "mix" "mix"),
    (uUf, sFloat .ufloat "1p5" "1.5" bitsF15), (uUf, sFloat .double "6p5" "6.5" bitsD65),
    (uUf, sFloat .float "2p5" "2.5" bitsF25), (uUf, sFloat .udouble "4p5" "4.5" bitsD45),
    (uAgg, sPt (-3) 2000000000), (uAgg, sTrio "big" (-1) 5000000000 9223372036854775807),
    (uAgg, sSlice "three" [7, 8, 9]), (uAgg, sSlice "none" []), (uAgg, sPointer 77), (uAgg, sNull),
    (uNu, sInt .int 9), (uNu, sNull),
    (uIl, sInt .int 10), (uIl, sInt .int (-7)), (uIl, sInt .long 5000000000), (uIl, sInt .long (-8)),
    (uSz, sInt .isize (-9223372036854775807)), (uSz, sInt .isize 5000000001),
    (uSz, sInt .usize 18446744073709551614), (uSz, sInt .usize 12) ]

/-- 型が変種と一致する値の組（変種の型ごとに1つ。代入と実引数で使う） -/
def exactTypes : List (Subject × Sample) :=
  [ (uTri, sText "hello" "hello"), (uTri, sInt .int 42), (uTri, sBool true),
    (uNum, sInt .tiny (-128)), (uNum, sInt .utiny 255), (uNum, sInt .short (-32768)), (uNum, sInt .ushort 65535),
    (uNum, sInt .int (-2147483648)), (uNum, sInt .uint 4294967295), (uNum, sInt .long (-9223372036854775808)),
    (uNum, sInt .ulong 18446744073709551615),
    (uMix, sBool true), (uMix, sChar 97 (some "'a'")), (uMix, sFloat .float "1p5" "1.5" bitsF15),
    (uMix, sFloat .double "0p1" "0.1" bitsD01), (uMix, sText "mix" "mix"),
    (uUf, sFloat .ufloat "1p5" "1.5" bitsF15), (uUf, sFloat .double "6p5" "6.5" bitsD65),
    (uUf, sFloat .float "2p5" "2.5" bitsF25), (uUf, sFloat .udouble "4p5" "4.5" bitsD45),
    (uAgg, sPt (-3) 2000000000), (uAgg, sTrio "big" (-1) 5000000000 9223372036854775807),
    (uAgg, sSlice "three" [7, 8, 9]), (uAgg, sPointer 77), (uAgg, sNull),
    (uNu, sInt .int 9), (uNu, sNull), (uIl, sInt .int (-7)), (uIl, sInt .long 5000000000),
    (uSz, sInt .isize (-9223372036854775807)), (uSz, sInt .usize 18446744073709551614) ]

/--
型が変種と一致する値の組（少数。文書が変換を書いていない場所で使う）。

定数として見たときの値が、どの2つも違う（グローバル変数と `static` 変数の初期化子に、値の同じ定数を並べない）。
-/
def exactFew : List (Subject × Sample) :=
  [ (uTri, sText "hello" "hello"), (uTri, sInt .int 42),
    (uNum, sInt .long (-9223372036854775808)), (uNum, sInt .utiny 255),
    (uMix, sFloat .double "0p1" "0.1" bitsD01),
    (uAgg, sTrio "big" (-1) 5000000000 9223372036854775807), (uAgg, sSlice "three" [7, 8, 9]),
    (uNu, sNull) ]

/-- 型が変種と一致する値の組（`as` を書いた式を、場所へ書く検査で使う） -/
def exactCast : List (Subject × Sample) :=
  [ (uTri, sText "hello" "hello"), (uTri, sInt .int 42), (uMix, sFloat .double "0p1" "0.1" bitsD01),
    (uAgg, sTrio "big" (-1) 5000000000 9223372036854775807), (uNu, sNull) ]

/--
型が変種と一致しない数値の組（10.3節の拡大で、ただ1つの数値の変種へ入る）。

幅の狭い整数を整数の変種へ入れる組は、数値の変種が先頭でないユニオン（`string | long`、`string | int`）だけにする。
今の `cm` では、どの変種のタグも選ばれずに先頭の変種のタグが書かれるので、数値の変種が先頭でなければ、結果が機械の種類と最適化レベルによらない。
数値の変種が先頭のユニオン（`long | string`、`int | string`）では、タグは正しく、ペイロードの上位に、初期化されていない領域の内容が残る。
残る内容は、機械の種類、最適化レベル、場所で変わり、期待と同じ値になることもあるので、検査にしない（項目の文書に、確かめた値を書く）。

符号付きの型の値は負の値に、符号なしの型の値は最上位のビットが立った値にして、符号拡張とゼロ拡張の取り違えを見つける。
-/
def widenAll : List (Subject × Sample) :=
  [ (uSl, sInt .int (-9)), (uSl, sInt .short (-300)), (uSl, sInt .tiny (-5)), (uSl, sInt .uint 4294967295),
    (uSi, sInt .tiny (-3)), (uSi, sInt .short (-301)), (uSi, sInt .ushort 65535),
    (uDs, sInt .int (-11)), (uDs, sFloat .float "1p5" "1.5" bitsF15), (uDs, sInt .long 9007199254740993),
    (uFs, sInt .int 16777217),
    (uDs, sInt .isize (-9007199254740993)), (uDs, sInt .usize 18446744073709551615),
    (uFs, sInt .isize (-16777217)), (uFs, sInt .usize 16777219),
    (uSl, sInt .isize (-5000000009)), (uZi, sInt .long (-5000000011)), (uZi, sInt .int (-13)), (uZi, sInt .uint 4294967294),
    (uZu, sInt .ulong 18446744073709551613), (uZu, sInt .uint 4294967293) ]

/-- 固定長の配列を、スライスの変種へ入れる組 -/
def arrayToSlice : List (Subject × Sample) := [(uAgg, sArray "three" [7, 8, 9])]

/--
固定長の配列を、同じ型の固定長の配列の変種へ入れる組。

先頭の要素は、変種の番号（`0` と `1`）と違う値にする（今の `cm` では、実引数に書いた配列の変数の中身が、タグとペイロードとして読まれる。先頭の要素が `1` だと、残りの要素が文字列のポインタとして読まれて、異常終了する）。
-/
def arrayExact : List (Subject × Sample) := [(uAv, sArray "exact" [5, 6, 7])]

/-- インターフェースの変種を持つユニオンの組と、固定長の配列の変種を持つユニオンへ文字列を入れる組 -/
def specialRest : List (Subject × Sample) :=
  [(uNi, sNamed "holder" 33), (uNi, sInt .int 5), (uAv, sText "av" "array-text")]

/-- インターフェースの変種、固定長の配列の変種を持つユニオンの組 -/
def specialAll : List (Subject × Sample) := specialRest ++ arrayExact

/-- グローバル変数の初期化子へ、浮動小数の定数をそのまま書く組（今の `cm` では、コンパイラが異常終了する） -/
def globalDouble : List (Subject × Sample) :=
  [(uDs, { sFloat .double "2p5" "2.5" bitsD25 with lit := some "2.5" })]

/-- enumの変種を持つユニオンの組 -/
def enumAll : List (Subject × Sample) :=
  [ (uEc, sColor "Green" 5), (uEc, sText "ec" "enum-text"),
    (uEs, sShape 1 (some (.long, 123456789012))), (uEs, sShape 2 none), (uEs, sInt .int 77) ]

/-- インラインのユニオンの組 -/
def inlineAll : List (Subject × Sample) :=
  [ (uInN, sInt .int 42), (uInN, sNull),
    (uInT, sInt .int 7), (uInT, sText "three" "three"), (uInT, sNull),
    (uInH, sText "host" "host"), (uInH, sNull) ]

/-- 変種を型の別名で書いたユニオンへ、別名で書いた変種の型の値を入れる組 -/
def aliasNamed : List (Subject × Sample) :=
  [ (uAk, sInt .int 5), (uAn, sInt .int 6), (uAl, sText "label" "label"), (uAp, sPt 3 4) ]

/-- 変種を型の別名で書いたユニオンへ、元の型で書いた変種の型の値を入れる組 -/
def aliasDirect : List (Subject × Sample) :=
  [ (uAk, sText "key" "key"), (uAn, sNull), (uAl, sInt .int 8), (uAp, sInt .int 9) ]

/--
型が変種と一致する値の組（今の `cm` で、コンパイルできないか、値が変換されない場所で使う。検査ごとに別のプログラムにするので、数を絞る）。
-/
def exactAlone : List (Subject × Sample) :=
  [ (uTri, sText "hello" "hello"), (uTri, sInt .int 42), (uAgg, sTrio "big" (-1) 5000000000 9223372036854775807),
    (uNu, sNull) ]

/-- 検査で使う全ての組 -/
def everyPair : List (Subject × Sample) :=
  exactAll ++ widenAll ++ arrayToSlice ++ specialAll ++ enumAll ++ inlineAll ++ aliasNamed ++ aliasDirect ++ globalDouble

/-- 検査で使う全てのユニオンの型 -/
def subjects : List Subject :=
  [ uTri, uNum, uMix, uUf, uAgg, uNu, uIl, uSl, uSi, uIs, uDs, uFs, uSz, uZi, uZu, uNi, uAv, uEc, uEs, uFl, uSn, uSb, uCs,
    uInN, uInT, uInH, uAk, uAn, uAl, uAp ]

/-- 定数として見たときの値（整数、`char`、`null`、`bool`、文字列、浮動小数のビット列。定数で書けない値は `none`） -/
def constKey : Val → Option String
  | .int _ v => some (toString v)
  | .null => some "0"
  | .bool b => some (if b then "true" else "false")
  | .text s => some ("\"" ++ s)
  | .float _ bits => some ("f" ++ toString bits)
  | _ => none

-- 全ての組は、結果が規定されていて、結果はユニオンの型に合っている
#guard everyPair.all fun (sub, s) =>
  match wrap sub.ty s.val with
  | some x => fits sub.ty x
  | none => false
-- 代入の前に入れておく値も、結果が規定されていて、2つは変種が違う
#guard subjects.all fun sub =>
  match wrap sub.ty sub.seedA.val, wrap sub.ty sub.seedB.val with
  | some a, some b => a.tag != b.tag
  | _, _ => false
-- 型が変種と一致する組は、値の型と同じ型の変種へ入る
#guard (exactAll ++ specialAll ++ enumAll ++ inlineAll ++ aliasNamed ++ aliasDirect ++ globalDouble).all fun (sub, s) =>
  (sub.ty.find s.val.ty).isSome
-- 型が変種と一致しない組は、値の型と同じ型の変種が無い
#guard (widenAll ++ arrayToSlice).all fun (sub, s) => (sub.ty.find s.val.ty).isNone
-- 少数の組は、全ての組に含まれる
#guard exactFew.all fun (sub, s) => exactAll.any fun (sub', s') => sub.name == sub'.name && s.word == s'.word
#guard (exactAlone ++ exactCast).all fun (sub, s) => exactFew.any fun (sub', s') => sub.name == sub'.name && s.word == s'.word
#guard exactTypes.all fun (sub, s) => exactAll.any fun (sub', s') => sub.name == sub'.name && s.word == s'.word
-- 変種の型ごとの組は、全ての組に出てくる変種の型を、全て含む
#guard exactAll.all fun (sub, s) => exactTypes.any fun (sub', s') => sub.name == sub'.name && s.val.ty == s'.val.ty
-- グローバル変数と `static` 変数の初期化子に定数で書く値（少数の組の値と、その型の、代入の前に入れておく値）は、定数として見たときの値が同じなら、ユニオンの型も値の型も同じである
#guard
  let used := subjects.filter fun sub => exactFew.any (·.1.name == sub.name)
  let keys := (exactFew ++ used.flatMap fun sub => [(sub, sub.seedA), (sub, sub.seedB)]).filterMap fun (sub, s) =>
    (constKey s.val).map fun k => (sub.name ++ "/" ++ s.tyText, k)
  let values := dedup (keys.map (·.2))
  values.all fun v => (dedup ((keys.filter (·.2 == v)).map (·.1))).length == 1
-- 確かめる値と、代入の前に入れておく値は、定数として見たときの値が違う（1つの式に並べて書く）
#guard everyPair.all fun (sub, s) =>
  match constKey s.val, constKey (sub.seedFor s).val with
  | some a, some b => a != b
  | _, _ => true
-- 確かめる値と、代入の前に入れておく値は、型が違う
#guard everyPair.all fun (sub, s) => (sub.seedFor s).val.ty != s.val.ty
-- 名前に使う語は、ユニオンの型の中で重ならない
#guard subjects.all fun sub =>
  let words := (everyPair.filter (·.1.name == sub.name)).map (·.2.word)
  (dedup words).length == words.length
-- 期待する行の例
#guard wantOf uTri (sText "hello" "hello") == some "string=[hello];"
#guard wantOf uTri (sInt .int 42) == some "int=42;" && wantOf uTri (sBool true) == some "bool=true;"
#guard wantOf uNum (sInt .utiny 255) == some "utiny=255;"
#guard wantOf uMix (sChar 97) == some "char=97;" && wantOf uMix (sFloat .float "1p5" "1.5" bitsF15) == some "float=1069547520;"
#guard wantOf uAgg (sPt (-3) 2000000000) == some "Pt=-3,2000000000;" && wantOf uAgg sNull == some "null=;"
#guard wantOf uAgg (sSlice "three" [7, 8, 9]) == some "int[]=3: 7 8 9;" && wantOf uAgg (sSlice "none" []) == some "int[]=0:;"
#guard wantOf uAgg (sArray "three" [7, 8, 9]) == some "int[]=3: 7 8 9;" && wantOf uAgg (sPointer 77) == some "int*=77;"
#guard wantOf uSl (sInt .int (-9)) == some "long=4294967287/ones;" && wantOf uSl (sInt .short (-300)) == some "long=4294966996/ones;"
#guard wantOf uSl (sInt .tiny (-5)) == some "long=4294967291/ones;" && wantOf uSl uSl.seedB == some "long=4025103563/other;"
#guard wantOf uSi (sInt .tiny (-3)) == some "int=-3;" && wantOf uSi (sInt .short (-301)) == some "int=-301;"
#guard wantOf uSl (sInt .uint 4294967295) == some "long=4294967295/zero;" && wantOf uSi (sInt .ushort 65535) == some "int=65535;"
#guard wantOf uSi uSi.seedA == some "string=;" && wantOf uIs uIs.seedA == some "string=[seed-is];"
#guard wantOf uUf (sFloat .ufloat "1p5" "1.5" bitsF15) == some "ufloat=1069547520;"
#guard wantOf uUf (sFloat .float "2p5" "2.5" bitsF25) == some ("float=" ++ toString bitsF25 ++ ";")
#guard wantOf uUf (sFloat .udouble "4p5" "4.5" bitsD45) == some ("udouble=" ++ toString bitsD45 ++ ";")
#guard (sFloat .ufloat "1p5" "1.5" bitsF15).expr == "1.5 as ufloat" && (sFloat .double "6p5" "6.5" bitsD65).expr == "6.5"
-- 値の表し方が同じで型だけが違う変種は、型の違う方が、先に書いてある
#guard uUf.ty.find (.float .float) == some 2 && uUf.ty.find (.float .ufloat) == some 0
#guard uUf.ty.find (.float .udouble) == some 3 && uUf.ty.find (.float .double) == some 1
-- 幅の狭い整数を整数の変種へ入れる組のユニオンは、先頭の変種が数値でない
#guard widenAll.all fun (sub, s) =>
  match s.val, sub.arms.head? with
  | .int _ _, some first => sub.ty.numericArms.all (fun i => (sub.arms[i]?).all fun t => t matches .float _) || !first.numeric
  | _, _ => true
#guard wantOf uDs (sInt .int (-11)) == some ("double=" ++ toString (0xC026000000000000 : Nat) ++ ";")
#guard wantOf uDs (sInt .long 9007199254740993) == some ("double=" ++ toString (0x4340000000000000 : Nat) ++ ";")
#guard wantOf uDs (sFloat .float "1p5" "1.5" bitsF15) == some ("double=" ++ toString (0x3FF8000000000000 : Nat) ++ ";")
#guard wantOf uFs (sInt .int 16777217) == some ("float=" ++ toString (0x4B800000 : Nat) ++ ";")
#guard wantOf uDs (sInt .isize (-9007199254740993)) == some ("double=" ++ toString (0xC340000000000000 : Nat) ++ ";")
#guard wantOf uDs (sInt .usize 18446744073709551615) == some ("double=" ++ toString (0x43F0000000000000 : Nat) ++ ";")
#guard wantOf uFs (sInt .usize 16777219) == some ("float=" ++ toString (0x4B800002 : Nat) ++ ";")
#guard wantOf uZi (sInt .int (-13)) == some "isize=-13;" && wantOf uZu (sInt .uint 4294967293) == some "usize=4294967293;"
#guard wantOf uNi (sNamed "holder" 33) == some "Named=33;" && wantOf uAv (sArray "exact" [5, 6, 7]) == some "int[3]=5,6,7;"
#guard wantOf uEc (sColor "Green" 5) == some "Color=5;" && wantOf uEs (sShape 2 none) == some "Shape=Empty;"
#guard wantOf uEs (sShape 1 (some (.long, 123456789012))) == some "Shape=Square(123456789012);"
#guard globalDouble.map (fun (sub, s) => wantOf sub s) == [some ("double=" ++ toString bitsD25 ++ ";")]
-- 固定長の配列の変種へ入れる配列は、先頭の要素が変種の番号と違う
#guard arrayExact.all fun (sub, s) =>
  match s.val with
  | .array _ (.int _ first :: _) => first < 0 || first >= sub.arms.length
  | _ => false
-- 関数の形
#guard uNu.typedefs == ["typedef Nu = int | null;"] && uAgg.typedefs == ["typedef Agg = Pt | Trio | int[] | int* | null;"]
#guard uInT.typedefs == [] && uInT.spell == "int | string | null" && uNu.spell == "Nu"
#guard uAn.typedefs == ["typedef CvCount = int;", "typedef An = null | CvCount;"]
#guard uAp.typedefs == ["typedef CvSpot = Pt;", "typedef Ap = CvSpot | int;"]
#guard uNu.showDecl ==
  "string cv_show_Nu(Nu v) {\n    string r = \"\";\n    if (v is int) { int x0 = v as int; r = r + \"int={x0};\"; }\n    if (v is null) { r = r + \"null=;\"; }\n    return r;\n}"
-- ペイロード付きのenumの変種は、`is` で調べずに、他の変種の後で確かめる
#guard uEs.showDecl ==
  "string cv_show_Es(Es v) {\n    string r = \"\";\n    if (v is int) { int x1 = v as int; r = r + \"int={x1};\"; }\n    if (r.len() == 0) { Shape x0 = v as Shape; r = r + \"Shape=\" + cv_text_Shape(x0) + \";\"; }\n    return r;\n}"
#guard !hasPart uEs.showDecl "is Shape" && hasPart uEc.showDecl "if (v is Color)"

end CmVerify.Items.Cm.Conv10
