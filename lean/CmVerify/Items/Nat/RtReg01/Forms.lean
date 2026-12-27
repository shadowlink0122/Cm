import CmVerify.Str

/-!
# NAT-RT-REG-01 の、定義の無い関数に当たるCmの書き方

表にはあるが、nativeのランタイムにもCライブラリにも定義が無い関数は、呼び出しが生成されると、利用者のプログラムがリンクできなくなる。
名前から対応すると分かるメソッドと、要素の型の全ての組を1つのプログラムに書き、リンクできて、期待した値になることを確かめる。

値の規則は `CM-BUILTIN-02` などの項目で確かめるので、ここでは、どの型でも同じ形の小さな例だけを使う。
-/

namespace CmVerify.Items.Nat.RtReg01

/-- 要素の型と、3つの値の式。`shown` は、2つ目の値を文字列補間で表示した文字列 -/
structure Elem where
  ty : String
  a : String
  b : String
  c : String
  shown : String

def number (ty : String) : Elem := { ty, a := s!"(1 as {ty})", b := s!"(2 as {ty})", c := s!"(3 as {ty})", shown := "2" }

def narrow : List Elem := ["tiny", "utiny", "short", "ushort", "int", "uint"].map number
def wide : List Elem := ["long", "ulong"].map number
def sized : List Elem := ["isize", "usize"].map number
def floats : List Elem := [{ ty := "float", a := "(1.5 as float)", b := "(2.5 as float)", c := "(3.5 as float)", shown := "2.5" }, { ty := "double", a := "1.5", b := "2.5", c := "3.5", shown := "2.5" }]
def bytes : List Elem := [{ ty := "bool", a := "true", b := "false", c := "true", shown := "false" }, { ty := "char", a := "'a'", b := "'b'", c := "'c'", shown := "b" }]
def texts : List Elem := [{ ty := "string", a := "\"a\"", b := "\"b\"", c := "\"c\"", shown := "b" }]

/-- 1つの書き方（`expr` の `@` は、固定長配列とスライスに置き換える） -/
structure Way where
  expr : String
  /-- 結果を入れる変数の型 -/
  ty : String := "auto"
  /-- 結果を出力する式（`v` が結果） -/
  view : String := "v"
  expect : String

/-- プログラム（対応する関数の名前と、ソース、期待する行） -/
structure Program where
  tag : String
  source : String
  expect : List String

/-- 1つの型の検査をする関数（固定長配列とスライスの両方で、全ての書き方を試す） -/
def section_ (tag : String) (e : Elem) (decls : List String) (ways : List Way) : String × List String :=
  let places := ["fs", "xs"]
  let lines := places.flatMap fun p => ways.zipIdx.map fun (w, i) => s!"    {w.ty} {p}{i} = {w.expr.replace "@" p};\n"
  let shown := places.flatMap fun p => ways.zipIdx.map fun (w, i) => s!"\{{w.view.replace "v" s!"{p}{i}"}}"
  ("\n".intercalate (decls ++ [s!"void {tag}_{e.ty}() \{\n    {e.ty}[3] fs = [{e.a}, {e.b}, {e.c}];\n    {e.ty}[] xs = [];\n    for (int i = 0; i < 3; i++) \{\n        xs.push(fs[i]);\n    }\n    int one = 1;\n{String.join lines}    println(\"{e.ty} {" ".intercalate shown}\");\n}"]),
    [s!"{e.ty} {" ".intercalate (places.flatMap fun _ => ways.map (·.expect))}"])

def program (tag : String) (elems : List Elem) (decls : Elem → List String) (ways : Elem → List Way) (globals : List String := []) : Program :=
  let parts := elems.map fun e => section_ tag e (decls e) (ways e)
  { tag, source := "\n".intercalate (globals ++ parts.map (·.1)) ++ "\nint main() {\n" ++ String.join (elems.map fun e => s!"    {tag}_{e.ty}();\n") ++ "    return 0;\n}\n", expect := parts.flatMap (·.2) }

/-- 2つ目の値かどうかを返す関数 -/
def isDecl (e : Elem) : List String := [s!"bool is_{e.ty}({e.ty} x) \{\n    return x == {e.b};\n}"]

/-- 真偽を返すコールバックの3つの書き方（名前つきの関数、ラムダ、変数をキャプチャするラムダ） -/
def tests (method : String) (e : Elem) (named lambda captured : String) (kinds : List Nat := [0, 1, 2]) (view : String := "v") (ty : String := "auto") : List Way :=
  let all : List Way := [{ expr := s!"@.{method}(is_{e.ty})", ty, view, expect := named }, { expr := s!"@.{method}(({e.ty} x) => x == {e.b})", ty, view, expect := lambda }, { expr := s!"@.{method}(({e.ty} x) => one == 1)", ty, view, expect := captured }]
  kinds.filterMap (all[·]?)

/-- `long` と `ulong` は、名前つきの関数を渡すとコンパイラが異常終了するメソッドがあるので、ラムダでキャプチャする形だけを使う -/
def kindsFor (e : Elem) : List Nat := if e.ty == "long" || e.ty == "ulong" then [2] else [0, 1, 2]

def basic : List Elem := narrow ++ floats ++ bytes

/-- スライスの要素の読み出し（添字が変数の場合、定数の場合、for-in、部分スライス、フィールドのスライス、書き込み） -/
def reads : Program :=
  let elems := basic ++ wide ++ sized ++ texts
  let one (e : Elem) := s!"struct Row_{e.ty} \{\n    {e.ty}[] items;\n}\nvoid read_{e.ty}() \{\n    {e.ty}[] xs = [];\n    xs.push({e.a});\n    xs.push({e.b});\n    xs.push({e.c});\n    int i = xs.len() as int - 2;\n    {e.ty} v = xs[i];\n    {e.ty} w = xs[1];\n    {e.ty} last = xs[0];\n    for ({e.ty} x in xs) \{\n        last = x;\n    }\n    {e.ty}[] part = xs[1:3];\n    {e.ty} u = part[i - 1];\n    Row_{e.ty} row = \{items: xs};\n    {e.ty} r = row.items[i];\n    xs[i + 1] = v;\n    {e.ty} s = xs[2];\n    println(\"{e.ty} \{v} \{w} \{last == xs[0]} \{u} \{r} \{s}\");\n}"
  { tag := "read", source := "\n".intercalate (elems.map one) ++ "\nstruct Point {\n    int x;\n    int y;\n}\nvoid read_other() {\n    Point[] ps = [];\n    ps.push(Point{x: 1, y: 2});\n    ps.push(Point{x: 3, y: 4});\n    int n = 7;\n    int*[] qs = [&n];\n    int[][] rows = [[1, 2], [3]];\n    int i = ps.len() as int - 1;\n    println(\"{ps[i].y} {*qs[i - 1]} {rows[i][0]}\");\n}\nint main() {\n" ++ String.join (elems.map fun e => s!"    read_{e.ty}();\n") ++ "    read_other();\n    return 0;\n}\n"
    expect := (elems.map fun e => s!"{e.ty} {e.shown} {e.shown} {if e.ty == "bool" then "true" else "false"} {e.shown} {e.shown} {e.shown}") ++ ["4 7 3"] }

/-- 文字列補間を含む出力（1個、2個、書式の指定つき、`print`） -/
def formats : Program :=
  let elems := basic ++ wide ++ sized ++ texts
  let one (e : Elem) := s!"void format_{e.ty}() \{\n    {e.ty} v = {e.b};\n    println(\"\{v}\");\n    println(\"[\{v}] \{v}\");\n    println(\"\{v:>8}|\");\n    print(\"\{v}\");\n    print(\"[\{v}] \{v:<8}|\");\n    println(\"\");\n}"
  let pad (s : String) := String.ofList (List.replicate (8 - s.length) ' ')
  { tag := "format", source := "\n".intercalate (elems.map one) ++ "\nint main() {\n" ++ String.join (elems.map fun e => s!"    format_{e.ty}();\n") ++ "    return 0;\n}\n"
    expect := elems.flatMap fun e => [e.shown, s!"[{e.shown}] {e.shown}", s!"{pad e.shown}{e.shown}|", s!"{e.shown}[{e.shown}] {e.shown}{pad e.shown}|"] }

def programs : List Program := [
  program "every" (basic ++ wide) isDecl fun e => tests "every" e "false" "false" "true" (kinds := kindsFor e),
  program "some" (basic ++ wide) isDecl fun e => tests "some" e "true" "true" "true" (kinds := kindsFor e),
  program "findIndex" (basic ++ wide) isDecl fun e => tests "findIndex" e "1" "1" "0" (kinds := kindsFor e),
  -- キャプチャするラムダを渡す `find` は、別の要素を返す
  program "find" (basic ++ wide) isDecl fun e => tests "find" e e.shown e.shown "" (kinds := [0, 1]),
  program "filter" (basic ++ wide) isDecl fun e => tests "filter" e "1" "1" "3" (view := "v.len()") (ty := s!"{e.ty}[]"),
  program "map" (basic ++ wide) (fun e => [s!"{e.ty} same_{e.ty}({e.ty} x) \{\n    return x;\n}"]) fun e =>
    [{ expr := s!"@.map(same_{e.ty})", ty := s!"{e.ty}[]", view := "v[1]", expect := e.shown }, { expr := s!"@.map(({e.ty} x) => x)", ty := s!"{e.ty}[]", view := "v[1]", expect := e.shown }] ++
      if e.ty == "int" then [{ expr := "@.map((int x) => x + one)", ty := "int[]", view := "v[1]", expect := "3" }] else [],
  program "reduce" (narrow ++ bytes) (fun e => [s!"int count_{e.ty}(int acc, {e.ty} x) \{\n    return acc + 1;\n}"]) fun e =>
    [{ expr := s!"@.reduce(count_{e.ty}, 0)", expect := "3" }, { expr := s!"@.reduce((int acc, {e.ty} x) => acc + 1, 0)", expect := "3" }, { expr := s!"@.reduce((int acc, {e.ty} x) => acc + one, 0)", expect := "3" }],
  program "first" (basic ++ wide ++ sized) (fun _ => []) fun e => [{ expr := "@.first()", expect := if e.ty == "bool" then "true" else if e.ty == "char" then "a" else if e.shown == "2" then "1" else "1.5" }],
  program "last" (basic ++ wide ++ sized) (fun _ => []) fun e => [{ expr := "@.last()", expect := if e.ty == "bool" then "true" else if e.ty == "char" then "c" else if e.shown == "2" then "3" else "3.5" }],
  program "includes" (basic ++ wide ++ sized ++ texts) (fun _ => []) fun e => [{ expr := s!"@.includes({e.b})", expect := "true" }, { expr := s!"@.contains({e.b})", expect := "true" }],
  program "indexOf" (basic ++ wide ++ sized ++ texts) (fun _ => []) fun e => [{ expr := s!"@.indexOf({e.b})", expect := "1" }],
  reads, formats ]

end CmVerify.Items.Nat.RtReg01
