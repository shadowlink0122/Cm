import CmVerify.Item
import CmVerify.Spec.Format.Test
import CmVerify.Spec.Index
import CmVerify.Spec.Interp.Test
import CmVerify.Str

/-!
# CM-BUILTIN-04 の、値の型と書式の指定の組

値の型と、書式の指定の組を、次の経路で確かめる。

- `print_`: 値を関数の仮引数で受け取り、`println` の引数のリテラルに埋め込む
- `text_`: 値を関数の仮引数で受け取り、変数の初期化子のリテラルに埋め込む（長さと内容を、値を直接渡す `println` で出力する）
- `const_`: 値を `const` の変数に入れる（コンパイルの時に計算される経路。書式の指定は、3つに1つを使う）

期待する行は、`Spec/Format.lean` で求める。
-/

namespace CmVerify.Items.Cm.Builtin04

open CmVerify.Gen
open CmVerify.Spec

/-- 完全に一致する行の並び -/
def exacts (ls : List String) : List Line := ls.map (Line.exact ·)

def written (name : String) (decls body expect : List String) (imports : List String := []) : ExecCase :=
  { name, imports, decls, body, expect := exacts expect }

/-- プレースホルダ -/
def hole (e : String) (s : Format.Spec := {}) : String := let t := s.text; "{" ++ e ++ (if t == "" then "" else ":" ++ t) ++ "}"

/-- 補間を使わずに、長さと内容を出力する関数 -/
def showDecl : String := "void show(string s) {\n    println(s.len());\n    println(s);\n}"

/-- `show` が出力する行 -/
def shown (v : String) : List String := [toString (Text.len v), v]

/-! ## 整数 -/

/-- 整数の値の文字列 -/
def intText (ty : Index.IndexTy) (s : Format.Spec) (v : Int) : String := Format.int s (Format.radixBits ty.width) v

/-- 整数の型の値を作る式 -/
def intLit (ty : Index.IndexTy) (v : Int) : String :=
  if v == ty.minVal && v < 0 then s!"((({v + 1}) as {ty.name}) - (1 as {ty.name}))" else s!"(({v}) as {ty.name})"

/-- 整数の値（端の値、0、桁数の違う値） -/
def intValues (ty : Index.IndexTy) : List Int :=
  dedup [ty.minVal, ty.maxVal, 0, if ty.signed then -42 else 200, if ty.signed then -1 else 7, 105]

/-- 整数に使う書式の指定 -/
def intSpecs : List Format.Spec := [
  {}, { kind := some .hex }, { kind := some .hexUpper }, { kind := some .binary }, { kind := some .octal },
  { width := 6 }, { width := 6, align := some (' ', .left) }, { width := 6, align := some (' ', .center) }, { width := 6, align := some (' ', .right) },
  { width := 6, zero := true }, { width := 7, align := some ('*', .right) }, { width := 7, align := some ('_', .left) }, { width := 8, align := some ('#', .center) },
  { width := 8, kind := some .hex }, { width := 8, zero := true, kind := some .hexUpper }, { width := 9, align := some (' ', .left), kind := some .hex }, { width := 9, align := some ('.', .center), kind := some .octal },
  { width := 24 }, { width := 24, zero := true }, { width := 1 }, { width := 70, align := some ('=', .center), kind := some .binary }, { width := 40, zero := true, kind := some .binary }]

/-! ## 浮動小数 -/

/-- 浮動小数の型 -/
structure FloatTy where
  name : String
  format : Float.Format
  signed : Bool
  deriving Inhabited

def floatTys : List FloatTy := [⟨"double", Float.binary64, true⟩, ⟨"float", Float.binary32, true⟩, ⟨"udouble", Float.binary64, false⟩, ⟨"ufloat", Float.binary32, false⟩]

/-- 10進のリテラルの値（分子と分母） -/
structure Dec where
  text : String
  num : Int
  den : Nat
  deriving Inhabited

/-- 浮動小数の値（丸めの境目、桁の繰り上がり、大きい値と小さい値） -/
def floatValues : List Dec := [
  ⟨"0.0", 0, 1⟩, ⟨"0.5", 1, 2⟩, ⟨"1.5", 3, 2⟩, ⟨"2.5", 5, 2⟩, ⟨"-0.5", -1, 2⟩, ⟨"-2.5", -5, 2⟩, ⟨"2.675", 2675, 1000⟩, ⟨"9.9999", 99999, 10000⟩,
  ⟨"-1.005", -1005, 1000⟩, ⟨"123456.789", 123456789, 1000⟩, ⟨"0.1", 1, 10⟩, ⟨"3.14159265", 314159265, 100000000⟩, ⟨"0.045", 45, 1000⟩, ⟨"99.5", 995, 10⟩,
  ⟨"100.0", 100, 1⟩, ⟨"0.00001", 1, 100000⟩, ⟨"0.0000001", 1, 10000000⟩, ⟨"10000000000.0", 10 ^ 10, 1⟩, ⟨"1000000000000000.0", 10 ^ 15, 1⟩, ⟨"1000000000000000000000.0", 10 ^ 21, 1⟩, ⟨"-7.25", -29, 4⟩]

/-- リテラルを `double` にしてから、型 `t` へ変換した値のビット列 -/
def FloatTy.bits (t : FloatTy) (d : Dec) : Nat :=
  let b := Float.ofRat Float.binary64 d.num d.den false
  match Float.decode Float.binary64 b with
  | .fin neg m e => let (n, k) := Float.toRat neg m e; Float.ofRat t.format n k false
  | _ => b

def floatSpecs : List Format.Spec := [
  {}, { prec := some 0 }, { prec := some 1 }, { prec := some 2 }, { prec := some 3 }, { prec := some 6 }, { prec := some 10 },
  { kind := some .scientific }, { prec := some 2, kind := some .scientific }, { prec := some 0, kind := some .scientific },
  { width := 12, prec := some 2 }, { width := 12, zero := true, prec := some 2 }, { width := 12, align := some (' ', .left), prec := some 3 }, { width := 13, align := some ('*', .center), prec := some 1 },
  { width := 16, align := some ('_', .right), prec := some 3, kind := some .scientific }, { width := 30 }, { width := 30, align := some (' ', .left) }]

/-! ## 値の組と、検査 -/

/-- 1つの型の、値と書式の指定の組 -/
structure Kind where
  /-- 検査の名前に使う名前 -/
  tag : String
  ty : String
  /-- 型を使うために要る宣言 -/
  uses : List String := []
  specs : List Format.Spec
  /-- 値を作る式と、指定ごとの文字列（文書から1つに決まらなければ `none`） -/
  vals : List (String × (Format.Spec → Option String))
  deriving Inhabited

/-- NaNと無限大と `-0.0` を作る関数 -/
def specialDecls : List String := ["double limitless() {\n    double z = 0.0;\n    return 1.0 / z;\n}", "double nothing() { return limitless() - limitless(); }", "double below() { return -1.0 / limitless(); }"]

/-- 有限でない値の種類（`float` の値は、`double` の値から変換する） -/
def specialKind (t : FloatTy) (vals : List (String × Nat)) (specs : List Format.Spec) (tag : String) : Kind :=
  { tag := s!"{tag}_{t.name}", ty := t.name, uses := specialDecls, specs, vals := vals.map fun (e, bits) => (s!"({e} as {t.name})", fun s => Format.float s t.format bits) }

def specialKinds : List Kind := (floatTys.filter (·.signed)).flatMap fun t => [
  specialKind t [("limitless()", Spec.Float.infBits t.format false), ("(-limitless())", Spec.Float.infBits t.format true), ("nothing()", Spec.Float.nanBits t.format)]
    [{}, { prec := some 2 }, { kind := some .scientific }, { width := 8 }, { width := 8, align := some (' ', .left) }, { width := 9, align := some ('*', .center), prec := some 1 }] "special",
  specialKind t [("below()", Spec.Float.zeroBits t.format true)] [{}, { width := 4 }, { width := 4, zero := true }, { width := 5, align := some ('*', .left) }] "minus_zero"]

def intKind (ty : Index.IndexTy) : Kind := { tag := ty.name, ty := ty.name, specs := intSpecs, vals := (intValues ty).map fun v => (intLit ty v, fun s => some (intText ty s v)) }
def floatKind (t : FloatTy) : Kind :=
  { tag := t.name, ty := t.name, specs := floatSpecs, vals := (floatValues.filter fun d => t.signed || d.num ≥ 0).map fun d => (s!"(({d.text}) as {t.name})", fun s => Format.float s t.format (t.bits d)) }

/-- 整列を書いた、文字列の値に使う指定 -/
def textSpecs : List Format.Spec := {} :: [(' ', Format.Align.left, 7), (' ', .right, 7), (' ', .center, 7), ('*', .left, 8), ('-', .right, 9), ('=', .center, 10), ('.', .center, 2)].map fun (c, a, w) => { width := w, align := some (c, a) }

/-- 文字列として埋め込む値の型 -/
def textKind (tag ty : String) (uses : List String) (vals : List (String × String)) : Kind :=
  { tag, ty, uses, specs := textSpecs, vals := vals.map fun (e, v) => (e, fun s => Format.text s v) }

/-- 文字コードにできる整数の型 -/
def codeKind (ty : Index.IndexTy) : Kind := { tag := s!"code_{ty.name}", ty := ty.name, specs := [{ kind := some .char }], vals := [65, 48, 32, 126, 97].map fun v => (intLit ty v, fun s => some (intText ty s v)) }

/-- 表から、文字列の決まらない値を除く -/
def Kind.settled (k : Kind) : Kind := { k with vals := k.vals.filter fun (_, f) => k.specs.all fun s => (f s).isSome }

def kinds : List Kind := (Index.IndexTy.all.map intKind ++ floatTys.map floatKind ++ specialKinds ++ [
  textKind "bool" "bool" [] [("true", "true"), ("false", "false")],
  textKind "char" "char" [] [("'A'", "A"), ("' '", " "), ("'~'", "~"), ("'%'", "%"), ("(48 as char)", "0")],
  textKind "string" "string" [] [("\"\"", ""), ("\"abc\"", "abc"), ("\"aé😀\"", "aé😀"), ("\"日本語テキスト\"", "日本語テキスト"), ("\"100%d %s\"", "100%d %s"), ("\"long enough text\"", "long enough text")],
  { textKind "enum" "Level" ["enum Level { LOW, MID = 7, HIGH, UNDER = -3 }"] [("Level::LOW", "0"), ("Level::MID", "7"), ("Level::HIGH", "8"), ("Level::UNDER", "-3")] with specs := [{}] },
  { textKind "union" "Mixed" ["typedef Mixed = int | string | double | bool | char;"] [("(-5 as Mixed)", "-5"), ("(\"xy\" as Mixed)", "xy"), ("(2.5 as Mixed)", "2.5"), ("(true as Mixed)", "true"), ("('A' as Mixed)", "A")] with specs := [{}] },
  { textKind "wide_union" "Wide" ["typedef Wide = long | utiny | float;"] [("(5000000000 as Wide)", "5000000000"), ("((200 as utiny) as Wide)", "200"), ("((0.1 as float) as Wide)", "0.1")] with specs := [{}] },
  { textKind "alias_text" "Name" ["typedef Name = string;"] [("\"aé\"", "aé")] with specs := textSpecs.take 4 },
  { intKind (Index.IndexTy.all.find? (·.name == "long")).get! with tag := "alias_long", ty := "Count", uses := ["typedef Count = long;"] },
  { floatKind floatTys.head! with tag := "alias_double", ty := "Real", uses := ["typedef Real = double;"] }] ++ (Index.IndexTy.all.filter fun t => ["int", "uint", "long", "ulong"].contains t.name).map codeKind).map Kind.settled

/-- 値を受け取って、指定ごとに1行を出力する関数 -/
def Kind.printDecl (k : Kind) : String := s!"void print_{k.tag}({k.ty} v) \{\n" ++ String.join (k.specs.map fun s => "    println(\"[" ++ hole "v" s ++ "]\");\n") ++ "}"
def Kind.textDecl (k : Kind) : String := s!"void text_{k.tag}({k.ty} v) \{\n" ++ String.join (k.specs.zipIdx.map fun (s, i) => s!"    string s{i} = \"[" ++ hole "v" s ++ s!"]\";\n    show(s{i});\n") ++ "}"

def Kind.cases (k : Kind) : List ExecCase :=
  k.vals.zipIdx.flatMap fun ((e, f), i) => [
    written s!"print_{k.tag}_{i}" (k.uses ++ [k.printDecl]) [s!"print_{k.tag}({e});"] (k.specs.map fun s => "[" ++ (f s).getD "?" ++ "]"),
    written s!"text_{k.tag}_{i}" (k.uses ++ [showDecl, k.textDecl]) [s!"text_{k.tag}({e});"] (k.specs.flatMap fun s => shown ("[" ++ (f s).getD "?" ++ "]"))]

/-- 値を `const` の変数に入れて、値ごとに1行を出力する検査 -/
def Kind.constCase (k : Kind) : ExecCase :=
  let specs := k.specs.zipIdx.filterMap fun (s, i) => if i % 3 == 0 then some s else none
  written s!"const_{k.tag}" k.uses (k.vals.zipIdx.flatMap fun ((e, _), i) => [s!"const {k.ty} c{i} = {e};", "println(\"" ++ "|".intercalate (specs.map fun s => hole s!"c{i}" s) ++ "\");"])
    (k.vals.map fun (_, f) => "|".intercalate (specs.map fun s => (f s).getD "?"))

/-- 並びを `n` 個ずつに分け、それぞれから作った検査を、1つのプログラムにまとめる -/
def chunked (name : String) (n : Nat) (xs : List α) (make : α → List ExecCase) : List Batch :=
  (List.range ((xs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i}", cases := ((xs.drop (i * n)).take n).flatMap make }

def kindBatches : List Batch := chunked "kinds" 5 kinds (·.cases) ++ [{ name := "const", cases := kinds.map (·.constCase) }]

end CmVerify.Items.Cm.Builtin04
