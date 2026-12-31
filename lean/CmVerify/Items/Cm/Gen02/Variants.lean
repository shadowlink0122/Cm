import CmVerify.Gen.Generic

/-!
# CM-GEN-02 のうち、型パラメータを変種に書いたユニオンの検査

`docs/tutorials/ja/types/typedef.md` の「インラインユニオン型」は、`typedef` を使わずに、型の宣言の中へユニオン型を直接書けるとしている。
構造体のフィールドと関数の戻り値に、型パラメータを変種に持つユニオン（`T | null`、`T | string`、`A | B`）を書き、入れた値の変種と中身が、型引数で書いた形と同じになることを確かめる。

- `variant_field_<形>_<型>`: ジェネリック構造体のフィールド
- `variant_result_<形>_<型>`: ジェネリック関数の戻り値
- `variant_plain_<形>_<型>`: 型引数を当てはめた形を直接書いた、ジェネリックでない構造体（対照）
-/

namespace CmVerify.Items.Cm.Gen02

open CmVerify.Gen
open CmVerify.Gen.Generic

/-- 型引数と、2つの値（式と、出力する文字列） -/
structure Piece where
  tag : String
  type : String
  one : String × String
  two : String × String
  decls : List String := []
  /-- 値 `#` を文字列の補間に書く形 -/
  shown : String := "{#}"

def pieces : List Piece := [
  { tag := "int", type := "int", one := ("5", "5"), two := ("-7", "-7") },
  { tag := "tiny", type := "tiny", one := ("5 as tiny", "5"), two := ("-7 as tiny", "-7") },
  { tag := "long", type := "long", one := ("5000000009", "5000000009"), two := ("-5000000009", "-5000000009") },
  { tag := "double", type := "double", one := ("1.5", "1.5"), two := ("-2.25", "-2.25") },
  { tag := "bool", type := "bool", one := ("true", "true"), two := ("false", "false") },
  { tag := "string", type := "string", one := ("\"ab\"", "ab"), two := ("\"xyz\"", "xyz") },
  { tag := "struct", type := "Spot", one := ("Spot{x: 3, y: 4000000001}", "3 4000000001"), two := ("Spot{x: 5, y: 6}", "5 6"), decls := ["struct Spot { int x; long y; }"], shown := "{#.x} {#.y}" } ]

def piece (tag : String) : Piece := (pieces.find? (·.tag == tag)).getD { tag, type := tag, one := ("", ""), two := ("", "") }

/-- 2つの型パラメータへ渡す型の組 -/
def pairs : List (Piece × Piece) := [("int", "string"), ("string", "int"), ("int", "long"), ("long", "int"), ("double", "bool"), ("struct", "int"), ("int", "struct")].map fun (a, b) => (piece a, piece b)

/-- 変数 `v` の値を補間に書く形 -/
def Piece.at (p : Piece) (v : String) : String := p.shown.replace "#" v

/-- 値の無いことを `null` で表す入れ物。`union` は、フィールドの型の書き方 -/
def nullable (name form : String) (union : String) (generic : Bool) (p : Piece) : ExecCase :=
  let id := s!"{form}_{p.tag}"
  let T := if generic then "T" else p.type
  let own := if generic then s!"Slot_{form}" else s!"Slot_{id}"
  let used := if generic then s!"{own}<{p.type}>" else own
  let mark := if generic then "<T>" else ""
  { name := s!"variant_{name}_{id}"
    decls := p.decls ++ [s!"struct {own}{mark} \{ {union.replace "T" T} v; }",
      s!"impl{mark} {own}{mark} \{\n    void put({T} x) \{ self.v = x; }\n    void clear() \{ self.v = null; }\n    bool empty() \{ return self.v is null; }\n    bool has() \{ return self.v is {T}; }\n" ++
      s!"    {T} take({T} other) \{ if (self.v is {T}) \{ return self.v as {T}; } return other; }\n}"]
    body := [s!"{used} s;", s!"{p.type} one = {p.one.1};", s!"{p.type} two = {p.two.1};", "s.put(one);", "println(\"{s.empty()} {s.has()}\");", s!"{p.type} a = s.take(two);", s!"println(\"{p.at "a"}\");",
      "s.clear();", "println(\"{s.empty()} {s.has()}\");", s!"{p.type} b = s.take(two);", s!"println(\"{p.at "b"}\");"]
    expect := lines ["false true", p.one.2, "true false", p.two.2] }

/-- 型引数か `string` のどちらかを持つ入れ物 -/
def noted (generic : Bool) (p : Piece) : ExecCase :=
  let T := if generic then "T" else p.type
  let own := if generic then "Note" else s!"Note_{p.tag}"
  let used := if generic then s!"{own}<{p.type}>" else own
  let mark := if generic then "<T>" else ""
  { name := s!"variant_{if generic then "field" else "plain"}_text_{p.tag}"
    decls := p.decls ++ [s!"struct {own}{mark} \{ {T} | string v; }",
      s!"impl{mark} {own}{mark} \{\n    void put({T} x) \{ self.v = x; }\n    void write(string s) \{ self.v = s; }\n    bool has() \{ return self.v is {T}; }\n    bool written() \{ return self.v is string; }\n" ++
      s!"    {T} take() \{ return self.v as {T}; }\n    string text() \{ return self.v as string; }\n}"]
    body := [s!"{used} s;", s!"{p.type} one = {p.one.1};", "s.put(one);", "println(\"{s.has()} {s.written()}\");", s!"{p.type} a = s.take();", s!"println(\"{p.at "a"}\");",
      "s.write(\"memo\");", "println(\"{s.has()} {s.written()} {s.text()}\");"]
    expect := lines ["true false", p.one.2, "false true memo"] }

/-- 2つの型引数のどちらかを持つ入れ物 -/
def either (generic : Bool) (p q : Piece) : ExecCase :=
  let id := s!"{p.tag}_{q.tag}"
  let (A, B) := if generic then ("A", "B") else (p.type, q.type)
  let own := if generic then "Either" else s!"Either_{id}"
  let used := if generic then s!"{own}<{p.type}, {q.type}>" else own
  let mark := if generic then "<A, B>" else ""
  { name := s!"variant_{if generic then "field" else "plain"}_either_{id}"
    decls := dedup (p.decls ++ q.decls) ++ [s!"struct {own}{mark} \{ {A} | {B} v; }",
      s!"impl{mark} {own}{mark} \{\n    void left({A} x) \{ self.v = x; }\n    void right({B} x) \{ self.v = x; }\n    bool is_left() \{ return self.v is {A}; }\n    bool is_right() \{ return self.v is {B}; }\n" ++
      s!"    {A} take_left() \{ return self.v as {A}; }\n    {B} take_right() \{ return self.v as {B}; }\n}"]
    body := [s!"{used} s;", s!"{p.type} one = {p.one.1};", s!"{q.type} two = {q.two.1};", "s.left(one);", "println(\"{s.is_left()} {s.is_right()}\");", s!"{p.type} a = s.take_left();", s!"println(\"{p.at "a"}\");",
      "s.right(two);", "println(\"{s.is_left()} {s.is_right()}\");", s!"{q.type} b = s.take_right();", s!"println(\"{q.at "b"}\");"]
    expect := lines ["true false", p.one.2, "false true", q.two.2] }

/-- 結果を受け取る変数の型（構造体の名前で始まるユニオンは、ローカル変数の宣言に書けないので `auto` にする） -/
def received (first rest : String) : String := if first == "Spot" then "auto" else s!"{first} | {rest}"

/-- 戻り値の型に書いた `T | null` と `A | B` -/
def resultNullable (p : Piece) : ExecCase :=
  { name := s!"variant_result_nullable_{p.tag}", decls := p.decls ++ ["<T> T | null first_or_null(T[] xs) {\n    if (xs.len() == 0) { return null; }\n    return xs[0];\n}"]
    body := [s!"{p.type}[] xs = [];", s!"{received p.type "null"} r = first_or_null(xs);", s!"println(\"\{r is null} \{r is {p.type}}\");", s!"xs.push({p.one.1});", "r = first_or_null(xs);", s!"println(\"\{r is null} \{r is {p.type}}\");",
      s!"{p.type} a = r as {p.type};", s!"println(\"{p.at "a"}\");"]
    expect := lines ["true false", "false true", p.one.2] }

def resultEither (p q : Piece) : ExecCase :=
  { name := s!"variant_result_either_{p.tag}_{q.tag}", decls := dedup (p.decls ++ q.decls) ++ ["<A, B> A | B choose(bool left, A a, B b) {\n    if (left) { return a; }\n    return b;\n}"]
    body := [s!"{p.type} one = {p.one.1};", s!"{q.type} two = {q.two.1};", s!"{received p.type q.type} r = choose(true, one, two);", s!"println(\"\{r is {p.type}} \{r is {q.type}}\");", s!"{p.type} a = r as {p.type};", s!"println(\"{p.at "a"}\");",
      "r = choose(false, one, two);", s!"println(\"\{r is {p.type}} \{r is {q.type}}\");", s!"{q.type} b = r as {q.type};", s!"println(\"{q.at "b"}\");"]
    expect := lines ["true false", p.one.2, "false true", q.two.2] }

def variantCases : List ExecCase :=
  let texts := pieces.filter (·.tag != "string")
  pieces.map (nullable "field" "nullable" "T | null" true) ++ pieces.map (nullable "field" "null_first" "null | T" true) ++ texts.map (noted true) ++ pairs.map (fun (p, q) => either true p q) ++
  pieces.map resultNullable ++ pairs.map (fun (p, q) => resultEither p q) ++
  pieces.map (nullable "plain" "nullable" "T | null" false) ++ texts.map (noted false) ++ pairs.map (fun (p, q) => either false p q)

/-- 今の `cm` で、同じプログラムの他の検査を巻き込む（コンパイルできない）形 -/
def variantBreaking : List String :=
  (variantCases.map (·.name)).filter fun n => ["variant_field_", "variant_result_either_"].any (n.startsWith ·) || ["variant_result_nullable_int", "variant_result_nullable_struct"].contains n

#guard variantCases.length == 61 && variantBreaking.length == 36

end CmVerify.Items.Cm.Gen02
