import CmVerify.Item

/-!
# CM-PROG-01 の、見つけた不具合を短くしたプログラム

疑似乱数のプログラムで見つけた不具合を、必要な構文だけに短くし、よく似た正しく動く形と並べる。
疑似乱数のプログラムには、ここに挙げた形が現れないようにしてある。

- `found_bool_<置き場所>_<書き方>`: 構造体の `bool` のフィールドの出力
- `found_step_<型>_<書き方>`: 型パラメータの型のフィールドの奥への `++` と `--`
- `found_address_<型>_<書き方>`: 型パラメータの型のフィールドの奥を指すポインタを通した書き込み
- `found_literal_<渡し方>_<リテラル>`: メソッドと関数の実引数に直接書く構造体リテラル
-/

namespace CmVerify.Items.Cm.Prog01

private def found (name what : String) (decls body want : List String) : ExecCase :=
  { name := s!"found_{name}", decls, body, expect := want.map fun w => Line.exact w what }

/-- `bool` のフィールドを持つ構造体の置き場所（名前、変数を作る文、構造体を読む式） -/
private def spots (s : String) : List (String × String × String) :=
  let item := s!"Item_{s}x\{id: id, sold: sold, open: true}"
  [ ("variable", s!"Item_{s}x it = {item};", "it"),
    ("array", s!"Item_{s}x[1] xs = [{item}];", "xs[0]"),
    ("array_two", s!"Item_{s}x[2] xs = [{item}, {item}];", "xs[1]"),
    ("slice", s!"Item_{s}x[] xs = [{item}];", "xs[0]"),
    ("array_set", s!"Item_{s}x[1] xs = [Item_{s}x\{id: 0, sold: true, open: true}]; xs[0] = {item};", "xs[0]") ]

/-- `bool` の値の書き方と、`false` と `true` の出力 -/
private def shows : List (String × (String → String) × String × String) := [
  ("plain", fun v => s!"println({v});", "false", "true"),
  ("text", fun v => "println(\"{" ++ v ++ "}\");", "false", "true"),
  ("concat", fun v => s!"println(\"sold=\" + {v});", "sold=false", "sold=true"),
  ("number", fun v => "println(\"{" ++ v ++ " as int}\");", "0", "1"),
  ("branch", fun v => s!"if ({v}) \{ println(\"yes\"); } else \{ println(\"no\"); }", "no", "yes") ]

private def boolCases : List ExecCase :=
  ((spots "").map (·.1)).flatMap fun place => shows.filterMap fun (way, print, no, yes) =>
    let s := s!"bool_{place}_{way}"
    (spots s).find? (·.1 == place) |>.map fun (_, make, v) =>
      -- 隣のフィールドも読む（読まないと、値を取り出す命令の形が変わり、不具合が表れない）
      found s "`bool` のフィールドの出力"
        [s!"struct Item_{s}x \{ int id; bool sold; bool open; }", s!"void show_{s}(int id, bool sold) \{\n    if (id < 0) \{ println(\"bad id\"); }\n    {make}\n    {print (v ++ ".sold")}\n    println({v}.open);\n}"]
        [s!"show_{s}(4, false);", s!"show_{s}(-1, true);"] [no, "true", "bad id", yes, "true"]

/-- 1を足すか引く文と、変えた後の `hits`、`marks[1]` の値（初めは `1` と `5`） -/
private def steps (p : String) : List (String × List String × String) := [
  ("post_up", [s!"{p}.hits++;"], "2 5"), ("pre_up", [s!"++{p}.hits;"], "2 5"), ("post_down", [s!"{p}.hits--;"], "0 5"), ("pre_down", [s!"--{p}.hits;"], "0 5"),
  ("element", [s!"{p}.marks[1]++;"], "1 6"), ("compound", [s!"{p}.hits += 1;"], "2 5"), ("assigned", [s!"{p}.hits = {p}.hits + 1;"], "2 5") ]

/-- 構造体を入れる場所（前に置く宣言、変数の宣言、`hits` までの式） -/
private def holders (s : String) : List (String × List String × List String × String) :=
  let count := s!"Count_{s}x"
  let value := s!"{count}\{hits: 1, marks: [4, 5]}"
  [ ("generic", [s!"struct Box_{s}x<T> \{ T value; int version; }"], [s!"Box_{s}x<{count}> b = Box_{s}x<{count}>\{value: {value}, version: 0};"], "b.value"),
    ("plain", [s!"struct Box_{s}x \{ {count} value; int version; }"], [s!"Box_{s}x b = Box_{s}x\{value: {value}, version: 0};"], "b.value") ]

private def stepCases : List ExecCase :=
  ((holders "").map (·.1)).flatMap fun holder => ((steps "").map (·.1)).filterMap fun way => do
    let s := s!"step_{holder}_{way}"
    let (_, decls, make, p) ← (holders s).find? (·.1 == holder)
    let (_, body, want) ← (steps p).find? (·.1 == way)
    found s "変えた後の値" (s!"struct Count_{s}x \{ int hits; int[2] marks; }" :: decls) (make ++ body ++ ["println(\"{" ++ p ++ ".hits} {" ++ p ++ ".marks[1]}\");"]) [want]

/-- ポインタを通して `7` を書く文と、その後の `hits`、`marks[1]` の値（初めは `1` と `5`） -/
private def writes (s p : String) : List (String × List String × String) := [
  ("field", [s!"int* q = &{p}.hits;", "*q = 7;"], "7 5"), ("argument", [s!"put_{s}(&{p}.hits);"], "7 5"), ("element", [s!"int* q = &{p}.marks[1];", "*q = 7;"], "1 7"),
  ("whole", [s!"Count_{s}x* q = &{p};", "q->hits = 7;"], "7 5"), ("twice", [s!"Count_{s}x* q = &{p};", "int* r = &q->hits;", "*r = 7;"], "7 5") ]

private def addressCases : List ExecCase :=
  ["generic", "generic_pointer", "plain", "plain_pointer"].flatMap fun holder => ((writes "" "").map (·.1)).filterMap fun way => do
    let s := s!"address_{holder}_{way}"
    let (_, decls, make, p) ← (holders s).find? (holder.startsWith ·.1)
    let ty := if holder.startsWith "generic" then s!"Box_{s}x<Count_{s}x>" else s!"Box_{s}x"
    let (make, to) := if holder.endsWith "pointer" then (make ++ [s!"{ty}* to = &b;"], "to->value") else (make, p)
    let (_, body, want) ← (writes s to).find? (·.1 == way)
    found s "書いた後の値" (s!"struct Count_{s}x \{ int hits; int[2] marks; }" :: decls ++ [s!"void put_{s}(int* q) \{ *q = 7; }"]) (make ++ body ++ ["println(\"{" ++ p ++ ".hits} {" ++ p ++ ".marks[1]}\");"]) [want]

/-- リテラルの渡し方（前に置く宣言、呼び出しの前の文、リテラル `v` を渡す式） -/
private def passes (s ty : String) : List (String × List String × List String × (String → String)) := [
  ("method", [s!"struct Reader_{s}x \{ int base; }\nimpl Reader_{s}x \{ int read({ty} b) \{ return self.base + b.value; } }"], [s!"Reader_{s}x r = Reader_{s}x\{base: 10};"], fun v => s!"r.read({v})"),
  ("static", [s!"struct Reader_{s}x \{ int base; }\nimpl Reader_{s}x \{ static int read({ty} b) \{ return 10 + b.value; } }"], [], fun v => s!"Reader_{s}x::read({v})"),
  ("function", [s!"int read_{s}({ty} b) \{ return 10 + b.value; }"], [], fun v => s!"read_{s}({v})") ]

private def literalCases : List ExecCase :=
  ["method", "static", "function"].flatMap fun how => ["generic", "generic_short", "plain", "plain_short", "generic_variable"].filterMap fun kind =>
    let s := s!"literal_{how}_{kind}"
    -- 型名を省いたリテラルは、メソッドの実引数には書けない（`docs/tutorials/ja/types/structs.md`）
    if how == "method" && kind.endsWith "short" then none else
    let generic := kind.startsWith "generic"
    let (ty, box) := if generic then (s!"Box_{s}x<int>", s!"struct Box_{s}x<T> \{ T value; int version; }") else (s!"Box_{s}x", s!"struct Box_{s}x \{ int value; int version; }")
    let fields := "{value: 4, version: 0}"
    let (pre, v) := if kind.endsWith "variable" then ([s!"{ty} b = {ty}{fields};"], "b") else if kind.endsWith "short" then ([], fields) else ([], ty ++ fields)
    (passes s ty).find? (·.1 == how) |>.map fun (_, decls, setup, call) => found s "リテラルを受け取った関数の値" (box :: decls) (setup ++ pre ++ [s!"int got = {call v};", "println(\"{got}\");"]) ["14"]

/-- 1を足す式の値（後置は変える前、前置は変えた後の値） -/
private def valueCases : List ExecCase :=
  [("generic", "struct Box_step_value_genericx<T> { T value; int version; }", "Box_step_value_genericx<Count_step_value_genericx>"), ("plain", "struct Box_step_value_plainx { Count_step_value_plainx value; int version; }", "Box_step_value_plainx")].map fun (k, box, ty) =>
    found s!"step_value_{k}" "式の値と、変えた後の値" [s!"struct Count_step_value_{k}x \{ int hits; int misses; }", box]
      [s!"{ty} b = {ty}\{value: Count_step_value_{k}x\{hits: 1, misses: 5}, version: 0};", "int old = b.value.hits++;", "int now = --b.value.misses;", "println(\"{old} {now} {b.value.hits} {b.value.misses}\");"] ["1 4 2 4"]

/-- コンパイルできない形を分ける（同じ実行ファイルに入れると、ほかの検査も分けて動かすことになる） -/
def foundBatches : List Batch := [{ name := "found", cases := boolCases ++ stepCases ++ valueCases ++ addressCases }, { name := "found-literal", cases := literalCases }]

end CmVerify.Items.Cm.Prog01
