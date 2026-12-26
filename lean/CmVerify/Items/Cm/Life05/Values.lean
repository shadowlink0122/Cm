import CmVerify.Gen.Zero.Body

/-!
# `CM-LIFE-05` の、デストラクタを持たない値と、型の変換を伴う `move` の検査

- デストラクタを持たない値も、`move` の後の値は、`move` の前の値と同じである
  - 初期化、代入、実引数、戻り値、フィールド、配列の要素への `move` を、型ごとに確かめる
- 宣言した型と `move` する値の型が違うときは、`move` を付けない初期化と同じ変換をする
-/

namespace CmVerify.Items.Cm.Life05

open CmVerify.Gen
open CmVerify.Gen.Zero

/-! ## 型ごとの値 -/

/-- 値を渡して、`move` で返す関数 -/
def passDecl (k : Kind) : String := fn s!"{k.type} pass_{k.tag}({k.type} v)" ["return move v;"]

/-- 値の移動先ごとに、読んだ値を並べる検査 -/
def valueCase (k₀ : Kind) : ExecCase :=
  -- ポインタの配列の変数は、直接書くと構文エラーになるので、別名で宣言する
  let k := if k₀.tag == "struct_pointer" then k₀.byName "PointRef" else k₀
  let t := k.type
  twice s!"value_{k.tag}" (k.helpers ++ [holder k, passDecl k]) (
    [s!"{t} a = {k.source};", s!"{t} b = move a;", note k "b",
     s!"{t} c;", "c = move b;", note k "c",
     s!"{t} d = pass_{k.tag}(move c);", note k "d",
     s!"In_{k.tag} h = In_{k.tag}\{front: 1, v: move d, back: 2};", note k "h.v",
     s!"{t}[2] xs = [{k.source}, {k.source}];", "xs[1] = move h.v;", note k "xs[1]"])
    (spaced (List.replicate 5 k.given)) "初期化、代入、実引数と戻り値、フィールド、要素へ `move` した値"

/-- 分岐の中で `move` する検査（通る経路と、通らない経路） -/
def valueBranch (k : Kind) : ExecCase :=
  let t := k.type
  { name := s!"value_if_{k.tag}"
    decls := k.helpers ++ [fn s!"string value_if_{k.tag}(int n)" ["string r = \"\";", s!"{t} a = {k.source};", s!"{t} b;", "if (n == 1) {", "    b = move a;", "}", note k "b", "return r;"]]
    body := [s!"println(value_if_{k.tag}(1));", s!"println(value_if_{k.tag}(0));"]
    expect := [.exact (k.given ++ " ") "分岐の中で `move` した値", .exact (k.zero ++ " ") "分岐を通らないときの、初期化子の無い変数のゼロ値"] }

/-! ## 型の変換 -/

/-- 変換の1つ（`source` の型の値を、`target` の型の変数へ入れる） -/
structure Conversion where
  name : String
  decls : List String := []
  source : String
  value : String
  target : String
  /-- 代入の前に入れておく、別の値 -/
  other : String
  /-- 変換した値 `v` を文字列にする関数の本体 -/
  view : List String
  expect : String
  deriving Inhabited

def showDecls : List String := ["interface Show { int peek(); void bump(); }", "struct Tally { int n; }", "impl Tally for Show {\n    int peek() { return self.n; }\n    void bump() { self.n += 100; }\n}"]
def mixDecls : List String := ["typedef Mix = int | string;"]
def mixView : List String := ["if (v is int) { int k = v as int; return \"int {k}\"; }", "string s = v as string;", "return \"text {s}\";"]

/-- 縮小にならない暗黙の変換 -/
def conversions : List Conversion := [
  { name := "int_double", source := "int", value := "7", target := "double", other := "0.25", view := ["return \"{v / 2.0}\";"], expect := "3.5" },
  { name := "int_long", source := "int", value := "-3", target := "long", other := "1", view := ["long k = v * 3000000000;", "return \"{k}\";"], expect := "-9000000000" },
  { name := "tiny_int", source := "tiny", value := "-5", target := "int", other := "1", view := ["int k = v * 1000;", "return \"{k}\";"], expect := "-5000" },
  { name := "utiny_long", source := "utiny", value := "200", target := "long", other := "1", view := ["long k = v * 30000000;", "return \"{k}\";"], expect := "6000000000" },
  { name := "uint_ulong", source := "uint", value := "4000000000", target := "ulong", other := "1", view := ["ulong k = v * 2;", "return \"{k}\";"], expect := "8000000000" },
  { name := "float_double", source := "float", value := "1.5", target := "double", other := "0.25", view := ["return \"{v}\";"], expect := "1.5" },
  { name := "int_union", decls := mixDecls, source := "int", value := "42", target := "Mix", other := "\"x\"", view := mixView, expect := "int 42" },
  { name := "string_union", decls := mixDecls, source := "string", value := "\"abc\"", target := "Mix", other := "1", view := mixView, expect := "text abc" },
  { name := "array_slice", source := "int[3]", value := "[7, 8, 9]", target := "int[]", other := "[1]", view := ["v.push(4);", "int k = v.len() as int;", "return \"{k} {v[0]} {v[2]} {v[3]}\";"], expect := "4 7 9 4" },
  { name := "struct_interface", decls := showDecls, source := "Tally", value := "Tally{n: 1}", target := "Show", other := "Tally{n: 50}", view := ["v.bump();", "int k = v.peek();", "return \"{k}\";"], expect := "101" }]

/-- 変換を書く場所ごとの検査 -/
def conversionCases (c : Conversion) : List ExecCase :=
  let (s, t) := (c.source, c.target)
  let view := fn s!"string view_{c.name}({t} v)" c.view
  let one := fun (at'' : String) (decls body : List String) =>
    twice s!"convert_{at''}_{c.name}" (c.decls ++ [view] ++ decls) (body ++ [s!"r = r + view_{c.name}(v) + \" \";"]) (spaced [c.expect]) "`move` を付けない初期化と同じ変換をした値"
  [ one "init" [] [s!"{s} a = {c.value};", s!"{t} v = move a;"],
    one "assign" [] [s!"{s} a = {c.value};", s!"{t} v = {c.other};", "v = move a;"],
    one "arg" [fn s!"string take_{c.name}({t} w)" [s!"return view_{c.name}(w);"]] [s!"{s} a = {c.value};", s!"{t} v = {c.value};", s!"r = r + take_{c.name}(move a) + \" \";"],
    one "return" [fn s!"{t} give_{c.name}({s} a)" ["return move a;"]] [s!"{s} a = {c.value};", s!"{t} v = give_{c.name}(move a);"],
    one "field" [s!"struct Hold_{c.name} \{ tiny front; {t} v; tiny back; }"] [s!"{s} a = {c.value};", s!"Hold_{c.name} h = Hold_{c.name}\{front: 1, v: move a, back: 2};", s!"{t} v = h.v;"] ]

/-- 実引数の検査は、変換した値を2回読む -/
def fixArg (c : Conversion) (e : ExecCase) : ExecCase :=
  if e.name == s!"convert_arg_{c.name}" then { e with expect := e.expect.map fun l => match l with
    | .exact _ what => .exact (spaced [c.expect, c.expect]) what
    | l => l } else e

def valueBatches : List Batch :=
  grouped "value" 10 (plainKinds.map valueCase) ++ grouped "value-if" 10 (mainKinds.map valueBranch) ++
  grouped "convert" 10 (conversions.flatMap fun c => (conversionCases c).map (fixArg c))

end CmVerify.Items.Cm.Life05
