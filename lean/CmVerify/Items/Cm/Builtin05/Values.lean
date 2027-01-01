import CmVerify.Item
import CmVerify.Spec.Format.Test
import CmVerify.Spec.Index
import CmVerify.Spec.Print.Test
import CmVerify.Str

/-!
# CM-BUILTIN-05 の、値の型と、値を渡す形

- `direct_`: 全ての型の値を、関数の仮引数で受け取り、`println` と `print` へ直接渡す
- `print_`: `ufloat` と `udouble` の値を、`print` だけへ渡す
- `many_`: 1つの型の多くの値を、配列に入れて順に出力する
- `form_`: 値を取り出す形（変数、`const`、フィールド、要素、ポインタの先、呼び出しなど）と、値の型の組

どの値も、改行つきの出力（`println`）と、改行なしの出力（`print`）の両方で確かめる。
値の文字列は、`Spec/Format.lean` の、書式の指定が無い場合の規則で求める。
-/

namespace CmVerify.Items.Cm.Builtin05

open CmVerify.Gen
open CmVerify.Spec

def exacts (ls : List String) : List Line := ls.map (Line.exact ·)
def printImport : List String := ["std::io::print"]

def written (name : String) (decls body expect : List String) (imports : List String := []) : ExecCase :=
  { name, imports := printImport ++ imports, decls, body, expect := exacts expect }

/-! ## 値の表 -/

/-- 1つの型の値（値を作る式と、出力される文字列） -/
structure Kind where
  tag : String
  ty : String
  /-- 型を使うために要る宣言 -/
  uses : List String := []
  vals : List (String × String)
  deriving Inhabited

/-- 整数の型の値を作る式 -/
def intLit (ty : Index.IndexTy) (v : Int) : String :=
  if v == ty.minVal && v < 0 then s!"((({v + 1}) as {ty.name}) - (1 as {ty.name}))" else s!"(({v}) as {ty.name})"

def intKind (ty : Index.IndexTy) : Kind :=
  { tag := ty.name, ty := ty.name, vals := (dedup [ty.minVal, ty.maxVal, 0, if ty.signed then -1 else 1, if ty.signed then -90 else 200]).map fun v => (intLit ty v, Format.int {} ty.width v) }

/-- 整数の型の、桁数の変わり目の値 -/
def intMany (ty : Index.IndexTy) : List Int :=
  let tens := (List.range 20).map fun (k : Nat) => ((10 ^ k : Nat) : Int)
  let all := tens.flatMap (fun t => [t - 1, t, -t, 1 - t, t * 7 + 3]) ++ [ty.minVal, ty.minVal + 1, ty.maxVal, ty.maxVal - 1]
  dedup (all.filter fun v => ty.minVal ≤ v && v ≤ ty.maxVal)

/-- 10進のリテラルと、その値（分子と分母） -/
structure Dec where
  text : String
  num : Int
  den : Nat
  deriving Inhabited

/-- 浮動小数の型（名前、形式、負の値を持つか） -/
structure FloatTy where
  name : String
  format : Float.Format
  signed : Bool
  deriving Inhabited

def floatTys : List FloatTy := [⟨"double", Float.binary64, true⟩, ⟨"float", Float.binary32, true⟩, ⟨"udouble", Float.binary64, false⟩, ⟨"ufloat", Float.binary32, false⟩]

def floatValues : List Dec := [
  ⟨"0.0", 0, 1⟩, ⟨"0.5", 1, 2⟩, ⟨"-2.25", -9, 4⟩, ⟨"0.1", 1, 10⟩, ⟨"3.14159265", 314159265, 100000000⟩, ⟨"100.0", 100, 1⟩, ⟨"-7.0", -7, 1⟩, ⟨"123456.789", 123456789, 1000⟩,
  ⟨"0.00001", 1, 100000⟩, ⟨"0.0000002", 2, 10000000⟩, ⟨"10000000000.0", 10 ^ 10, 1⟩, ⟨"3000000000000000000000.0", 3 * 10 ^ 21, 1⟩]

/-- リテラルを `double` にしてから、型 `t` へ変換した値のビット列 -/
def FloatTy.bits (t : FloatTy) (d : Dec) : Nat :=
  let b := Float.ofRat Float.binary64 d.num d.den false
  match Float.decode Float.binary64 b with
  | .fin neg m e => let (n, k) := Float.toRat neg m e; Float.ofRat t.format n k false
  | _ => b

/-- NaNと無限大と `-0.0` を作る関数 -/
def specialDecls : List String := ["double limitless() {\n    double z = 0.0;\n    return 1.0 / z;\n}", "double nothing() { return limitless() - limitless(); }", "double below() { return -1.0 / limitless(); }"]

def floatKind (t : FloatTy) : Kind :=
  { tag := t.name, ty := t.name, vals := (floatValues.filter fun d => t.signed || d.num ≥ 0).filterMap fun d => (Format.float {} t.format (t.bits d)).map fun s => (s!"(({d.text}) as {t.name})", s) }

def specialKind (t : FloatTy) : Kind :=
  let value := fun (e : String) (bits : Nat) => (s!"({e} as {t.name})", (Format.float {} t.format bits).getD "?")
  { tag := s!"special_{t.name}", ty := t.name, uses := specialDecls, vals := [value "limitless()" (Spec.Float.infBits t.format false), value "(-limitless())" (Spec.Float.infBits t.format true), value "nothing()" (Spec.Float.nanBits t.format), value "below()" (Spec.Float.zeroBits t.format true)] }

def boolKind : Kind := { tag := "bool", ty := "bool", vals := [("true", "true"), ("false", "false")] }
def charKind : Kind := { tag := "char", ty := "char", vals := [("'A'", "A"), ("' '", " "), ("'~'", "~"), ("'%'", "%"), ("(48 as char)", "0"), ("'{'", "{")] }
def stringKind : Kind := { tag := "string", ty := "string", vals := [("\"abc\"", "abc"), ("\"\"", ""), ("\"aé日😀\"", "aé日😀"), ("\"100%d %s %n\"", "100%d %s %n"), ("\"\\{x\\} {{y}} \\{\\}\"", "{x} {y} {}"), ("\"\\\\n 'q' \\\"r\\\"\"", "\\n 'q' \"r\"")] }
def enumKind : Kind := { tag := "enum", ty := "Level", uses := ["enum Level { LOW, MID = 7, HIGH, UNDER = -3 }"], vals := [("Level::LOW", "0"), ("Level::MID", "7"), ("Level::HIGH", "8"), ("Level::UNDER", "-3")] }
def unionKind : Kind := { tag := "union", ty := "Mixed", uses := ["typedef Mixed = int | string;"], vals := [("(-5 as Mixed)", "-5"), ("(\"xy\" as Mixed)", "xy")] }

/-- 型の別名と、リテラル型 -/
def aliasKinds : List Kind := [
  { tag := "alias_long", ty := "Count", uses := ["typedef Count = long;"], vals := [("(-9000000000 as Count)", "-9000000000"), ("(17 as Count)", "17")] },
  { tag := "alias_uint", ty := "Mask", uses := ["typedef Mask = uint;"], vals := [("(4000000000 as Mask)", "4000000000"), ("(3 as Mask)", "3")] },
  { tag := "alias_text", ty := "Name", uses := ["typedef Name = string;"], vals := [("\"aé\"", "aé"), ("\"\"", "")] },
  { tag := "alias_flag", ty := "Flag", uses := ["typedef Flag = bool;"], vals := [("true", "true"), ("false", "false")] },
  { tag := "alias_real", ty := "Real", uses := ["typedef Real = double;"], vals := [("0.1", "0.1"), ("-2.5", "-2.5")] },
  { tag := "literal_int", ty := "Port", uses := ["typedef Port = 80 | 443;"], vals := [("80", "80"), ("443", "443")] },
  { tag := "literal_text", ty := "Verb", uses := ["typedef Verb = \"GET\" | \"PUT\";"], vals := [("\"GET\"", "GET"), ("\"PUT\"", "PUT")] } ]

/-- `println` へ直接渡せる型（`ufloat` と `udouble` は、`println` ではコンパイルできないので、別に確かめる） -/
def kinds : List Kind :=
  Index.IndexTy.all.map intKind ++ ((floatTys.filter (·.signed)).flatMap fun t => [floatKind t, specialKind t]) ++ [boolKind, charKind, stringKind, enumKind] ++ aliasKinds

def unsignedFloats : List Kind := (floatTys.filter (!·.signed)).map floatKind

/-! ## 仮引数で受け取った値 -/

/-- 値を受け取って、`println` と `print` へ渡す関数 -/
def Kind.outDecl (k : Kind) : String := s!"void out_{k.tag}({k.ty} v) \{\n    println(v);\n    print(v);\n    print(v);\n    println(\"|\");\n}"

def directCases : List ExecCase := (kinds ++ [unionKind]).flatMap fun k =>
  k.vals.zipIdx.map fun ((e, v), i) => written s!"direct_{k.tag}_{i}" (k.uses ++ [k.outDecl]) [s!"out_{k.tag}({e});"] [v, v ++ v ++ "|"]

/-- `ufloat` と `udouble` は、`print` で全ての値を、`println` で1つずつの値を確かめる -/
def unsignedCases : List ExecCase := unsignedFloats.flatMap fun k =>
  [ written s!"print_{k.tag}" (k.uses ++ [s!"void only_{k.tag}({k.ty} v) \{\n    print(v);\n    println(\"|\");\n}"]) (k.vals.map fun (e, _) => s!"only_{k.tag}({e});") (k.vals.map (·.2 ++ "|")),
    written s!"println_{k.tag}" k.uses [s!"{k.ty} v = {(k.vals[1]!).1};", "println(v);"] [(k.vals[1]!).2] ]

/-! ## 多くの値 -/

/-- 値の並びを配列に入れて、順に出力する検査 -/
def manyCase (name ty : String) (vals : List (String × String)) : ExecCase :=
  written s!"many_{name}" [] [s!"{ty}[] row = [{", ".intercalate (vals.map (·.1))}];", s!"for ({ty} v in row) \{", "    println(v);", "}", s!"for (int i = 0; i < {vals.length}; i++) \{", "    print(row[i]);", "    print(\" \");", "}", "println(\"\");"]
    (vals.map (·.2) ++ [String.join (vals.map (·.2 ++ " "))])

def manyCases : List ExecCase :=
  (Index.IndexTy.all.map fun ty => manyCase ty.name ty.name ((intMany ty).map fun v => (intLit ty v, Format.int {} ty.width v))) ++
  [ -- 表示できる全てのASCIIの文字
    written "many_char" [] ["for (int i = 32; i < 127; i++) {", "    print(i as char);", "}", "println(\"|\");", "for (int i = 33; i < 127; i++) {", "    if (i != 35) {", "        println(i as char);", "    }", "}"]
      ([String.ofList ((List.range 95).map fun i => Char.ofNat (i + 32)) ++ "|"] ++ (((List.range 94).map (· + 33)).filter (· != 35)).map fun i => (Char.ofNat i).toString),
    written "many_text" [] ["string base = \"aé日😀 \";", "string row = base.repeat(4000);", "println(row);", "print(row);", "print(row);", "println(\"|\");"]
      (let long := String.join (List.replicate 4000 "aé日😀 "); [long, long ++ long ++ "|"]) ]

/-! ## 値を取り出す形 -/

/-- 値を取り出す形（名前、型ごとの宣言、文、出力） -/
structure Form where
  tag : String
  decls : Kind → List String := fun _ => []
  body : (k : Kind) → (a b : String) → List String
  /-- 出力（`a` と `b` は、2つの値の文字列） -/
  expect : (a b : String) → List String := fun a b => [a, b ++ "|"]
  covers : Kind → Bool := fun _ => true
  deriving Inhabited

/-- 1つ目の式を `println` へ、2つ目の式を `print` へ渡す文 -/
def out2 (x y : String) : List String := [s!"println({x});", s!"print({y});", "println(\"|\");"]

def holdDecl (k : Kind) : String := s!"struct Hold_{k.tag} \{ {k.ty} v; int n; {k.ty} w; }"
def holdVar (k : Kind) (a b : String) : String := s!"Hold_{k.tag} h = Hold_{k.tag}\{v: {a}, n: 1, w: {b}};"

/-- 型の別名の並びの要素は、別名のまま扱われる不具合があるので、要素の型を書かない形では使わない -/
def Kind.isAlias (k : Kind) : Bool := aliasKinds.any (·.tag == k.tag)

def forms : List Form := [
  { tag := "local", body := fun k a b => [s!"{k.ty} x = {a};", s!"{k.ty} y = {b};"] ++ out2 "x" "y" },
  { tag := "const", body := fun k a b => [s!"const {k.ty} x = {a};", s!"const {k.ty} y = {b};"] ++ out2 "x" "y" },
  { tag := "static", body := fun k a b => [s!"static {k.ty} x = {a};", s!"static {k.ty} y = {b};"] ++ out2 "x" "y" },
  { tag := "global", decls := fun k => if k.ty == "char" then ["char g_char = (65 as char);", "const char G_char = (32 as char);"] else [s!"{k.ty} g_{k.tag} = {(k.vals[0]!).1};", s!"const {k.ty} G_{k.tag} = {(k.vals[1]!).1};"], body := fun k _ _ => out2 s!"g_{k.tag}" s!"G_{k.tag}" },
  { tag := "field", decls := fun k => [holdDecl k], body := fun k a b => holdVar k a b :: out2 "h.v" "h.w" },
  { tag := "arrow", decls := fun k => [holdDecl k], body := fun k a b => [holdVar k a b, s!"Hold_{k.tag}* q = &h;"] ++ out2 "q->v" "(*q).w" },
  { tag := "array", body := fun k a b => s!"{k.ty}[2] row = [{a}, {b}];" :: out2 "row[0]" "row[1]" },
  { tag := "slice", body := fun k a b => [s!"{k.ty}[] row = [{a}, {b}];", "int last = 1;"] ++ out2 "row[last - 1]" "row[last]" },
  { tag := "deref", body := fun k a b => [s!"{k.ty} x = {a};", s!"{k.ty} y = {b};", s!"{k.ty}* p = &x;", s!"{k.ty}* q = &y;"] ++ out2 "*p" "*q" },
  { tag := "call", decls := fun k => [s!"{k.ty} made_{k.tag}(bool first) \{\n    if (first) \{\n        return {(k.vals[0]!).1};\n    }\n    return {(k.vals[1]!).1};\n}"], body := fun k _ _ => out2 s!"made_{k.tag}(true)" s!"made_{k.tag}(false)" },
  { tag := "method", decls := fun k => [holdDecl k, s!"impl Hold_{k.tag} \{\n    {k.ty} first() \{ return self.v; }\n    void show() \{\n        print(self.w);\n        println(self.v);\n    }\n}"], body := fun k a b => [holdVar k a b, "println(h.first());", "h.show();"], expect := fun a b => [a, b ++ a] },
  { tag := "ternary", body := fun k a b => [s!"{k.ty} x = {a};", s!"{k.ty} y = {b};", "bool yes = true;"] ++ out2 "yes ? x : y" "!yes ? x : y" },
  { tag := "loop", body := fun k a b => [s!"{k.ty}[2] row = [{a}, {b}];", s!"for ({k.ty} x in row) \{", "    print(x);", "    println(x);", "}"], expect := fun a b => [a ++ a, b ++ b] },
  { tag := "match", body := fun k a b => [s!"Option<{k.ty}> some = Option::Some({b});", "match (some) {", "    Option::Some(x) => {", "        print(x);", "        println(x);", "    }", "    Option::None => { println(\"none\"); }", "}", s!"println(some.unwrap_or({a}));"], expect := fun _ b => [b ++ b, b] },
  { tag := "lambda", body := fun k a b => [s!"{k.ty} kept = {a};", s!"auto show = ({k.ty} x) => \{", "    print(x);", "    println(kept);", "};", s!"show({b});", "show(kept);"], expect := fun a b => [b ++ a, a ++ a], covers := fun k => !["isize", "usize"].contains k.ty } ]

def Form.case (f : Form) (k : Kind) : ExecCase :=
  let (a, va) := k.vals[0]!
  let (b, vb) := k.vals[1]!
  written s!"form_{f.tag}_{k.tag}" (k.uses ++ f.decls k) (f.body k a b) (f.expect va vb)

def formCases (f : Form) : List ExecCase := (kinds.filter f.covers).map f.case

/-- 並びを `n` 個ずつに分け、それぞれから作った検査を、1つのプログラムにまとめる -/
def chunked (name : String) (n : Nat) (xs : List α) (make : α → List ExecCase) : List Batch :=
  (List.range ((xs.length + n - 1) / n)).map fun i => { name := s!"{name}-{i}", cases := ((xs.drop (i * n)).take n).flatMap make }

def valueBatches : List Batch := [{ name := "direct", cases := directCases ++ unsignedCases }, { name := "many", cases := manyCases }] ++ chunked "forms" 3 forms formCases

end CmVerify.Items.Cm.Builtin05
