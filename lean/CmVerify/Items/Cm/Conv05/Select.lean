import CmVerify.Items.Cm.Conv05.FromInt

/-!
# CM-CONV-05 の、`switch` と `match` の対象にするenumの値と整数

チュートリアルにある形で、enumの値と `int` の値を、バリアントの名前で場合分けする。

- `match_enum_<enum>`: enumの値を、式形式の `match` で、バリアントの番号にする（`docs/tutorials/ja/types/enums.md` の「match式での利用」の形）
- `switch_enum_<enum>`: enumの値を、`switch` の `case(Enum::Member)` で、バリアントの番号にする（同じ文書の「switch文での利用」の形）
- `match_name_<enum>`: バリアントの名前を、実引数に直接書いて、同じ関数へ渡す
- `match_int_<enum>`: `int` の値を、バリアントの名前のパターンで照合する（`docs/tutorials/ja/advanced/match.md` の「Enum値パターン」と「Enumとワイルドカード」の形）
  - どのバリアントの値でもない `int` の値は、`_` のアームが選ばれる
- `switch_int_<enum>`: `int` の値を、`switch` の `case(Enum::Member)` で照合する
  - チュートリアルの `switch` の例は、判別式がenumの値のものだけである
  - 10.16節の「`int`と互換」から、バリアントの名前を `int` の値として `case` に書けるものとした
  - どのバリアントの値でもない `int` の値は、`else` のブロックが選ばれる
- `match_print_<enum>`: enumの値を、文形式の `match` で場合分けして、バリアントの名前を出力する

`match` の網羅性と、アームの評価の順は、`CM-FLOW` の項目で確かめる。
-/

namespace CmVerify.Items.Cm.Conv05

open CmVerify.Gen
open CmVerify.Spec

/-- enumの配列の要素を順に `use` の式に渡して出力する本体 -/
def eachVariant (e : EnumDecl) (use : String → String) : List String := [
  s!"{e.ty}[{e.size}] xs = {e.arrayLiteral};",
  s!"for (int i = 0; i < {e.size}; i++) \{",
  "    " ++ printOf (use "xs[i]"),
  "}" ]

/-- バリアントの番号の行（宣言の順に `0` から） -/
def ordinalLines (e : EnumDecl) (how : String) : List Line :=
  e.members.zipIdx.map fun (m, i) => Line.exact (toString i) s!"{e.variant m.1} の、{how} でのバリアントの番号"

/-- enumの値を、式形式の `match` で、バリアントの番号にする -/
def matchEnumCase (e : EnumDecl) : ExecCase :=
  { name := s!"match_enum_{e.tag}"
    decls := [e.source, ordinalSource e]
    body := eachVariant e fun x => s!"ordinal_{e.tag}({x})"
    expect := ordinalLines e "match" }

/-- enumの値を、`switch` で、バリアントの番号にする -/
def switchEnumCase (e : EnumDecl) : ExecCase :=
  { name := s!"switch_enum_{e.tag}"
    decls := [e.source, slotSource e]
    body := eachVariant e fun x => s!"slot_{e.tag}({x})"
    expect := ordinalLines e "switch" }

/-- バリアントの名前を、実引数に直接書く -/
def matchNameCase (e : EnumDecl) : ExecCase :=
  { name := s!"match_name_{e.tag}"
    decls := [e.source, ordinalSource e]
    body := perVariant e fun v _ => [printOf s!"ordinal_{e.tag}({v})"]
    expect := ordinalLines e "match" }

/-- `int` の値を、バリアントの名前のパターンで照合して、バリアントの番号（どれでもなければ `-1`）を返す関数 -/
def kindSource (e : EnumDecl) : String :=
  let arms := e.names.zipIdx.map fun (n, i) => s!"{e.variant n} => {i},"
  s!"int kind_{e.tag}(int n) \{ return match (n) \{ {" ".intercalate arms} _ => -1, }; }"

/-- 照合する `int` の値（バリアントの値と、どのバリアントの値でもない値） -/
def kindInputs (e : EnumDecl) : List Int := e.values ++ strangers e

/-- バリアントの値と同じ `int` の値が選ぶ、バリアントの番号の行（どのバリアントの値でもなければ `-1`） -/
def kindLine (e : EnumDecl) (n : Int) : Line :=
  -- バリアントは、`int` としての値で照合される
  let hit := (e.members.zipIdx.find? fun (m, _) => (asInt e m.2).val == BitVec.ofInt 32 n).map (·.2)
  match hit with
  | some i => Line.exact (toString i) s!"{n} が一致するバリアントの番号"
  | none => Line.exact "-1" s!"{n} は、どのバリアントにも一致しない"

/-- `int` の値を、バリアントの名前のパターンで照合する -/
def matchIntCase (e : EnumDecl) : ExecCase :=
  let ns := kindInputs e
  { name := s!"match_int_{e.tag}"
    decls := [e.source, kindSource e]
    body := [
      s!"int[{ns.length}] ns = [{", ".intercalate (ns.map lit)}];",
      s!"for (int i = 0; i < {ns.length}; i++) \{",
      "    " ++ printOf s!"kind_{e.tag}(ns[i])",
      "}" ]
    expect := ns.map (kindLine e) }

/-- `int` の値を、`switch` の `case` に書いたバリアントの名前で照合して、バリアントの番号（どれでもなければ `-1`）を返す関数 -/
def branchSource (e : EnumDecl) : String :=
  let arms := e.names.zipIdx.map fun (n, i) => s!"case({e.variant n}) \{ r = {i}; }"
  s!"int branch_{e.tag}(int n) \{ int r = -2; switch (n) \{ {" ".intercalate arms} else \{ r = -1; } } return r; }"

/-- `int` の値を、`switch` の `case(Enum::Member)` で照合する -/
def switchIntCase (e : EnumDecl) : ExecCase :=
  let ns := kindInputs e
  { name := s!"switch_int_{e.tag}"
    decls := [e.source, branchSource e]
    body := [
      s!"int[{ns.length}] ns = [{", ".intercalate (ns.map lit)}];",
      s!"for (int i = 0; i < {ns.length}; i++) \{",
      "    " ++ printOf s!"branch_{e.tag}(ns[i])",
      "}" ]
    expect := ns.map (kindLine e) }

/-- enumの値を、文形式の `match` で場合分けして、バリアントの名前を出力する関数 -/
def showSource (e : EnumDecl) : String :=
  let arms := e.names.map fun n => s!"{e.variant n} => println(\"{n}\"),"
  s!"void show_{e.tag}({e.ty} d) \{ match (d) \{ {" ".intercalate arms} } }"

/-- enumの値を、文形式の `match` で場合分けする -/
def matchPrintCase (e : EnumDecl) : ExecCase :=
  { name := s!"match_print_{e.tag}"
    decls := [e.source, showSource e]
    body := [
      s!"{e.ty}[{e.size}] xs = {e.arrayLiteral};",
      s!"for (int i = 0; i < {e.size}; i++) \{",
      s!"    show_{e.tag}(xs[i]);",
      "}" ]
    expect := e.names.map fun n => Line.exact n s!"{e.variant n} を渡したときの出力" }

/-- `switch` と `match` の検査の全て -/
def selectCases : List ExecCase :=
  convEnums.flatMap fun e =>
    [matchEnumCase e, switchEnumCase e, matchNameCase e, matchIntCase e, switchIntCase e, matchPrintCase e]

-- 関数の定義
#guard kindSource levelEnum ==
  "int kind_level(int n) { return match (n) { Level::Low => 0, Level::Mid => 1, Level::High => 2, _ => -1, }; }"
#guard showSource levelEnum ==
  "void show_level(Level d) { match (d) { Level::Low => println(\"Low\"), Level::Mid => println(\"Mid\"), Level::High => println(\"High\"), } }"
-- 期待する行
#guard (matchEnumCase levelEnum).expect.map (·.text) == ["0", "1", "2"]
#guard kindInputs levelEnum == [-5, -4, 100, -6, 2, -3, 3]
#guard (matchIntCase levelEnum).expect.map (·.text) == ["0", "1", "2", "-1", "-1", "-1", "-1"]
#guard branchSource levelEnum ==
  "int branch_level(int n) { int r = -2; switch (n) { case(Level::Low) { r = 0; } case(Level::Mid) { r = 1; } case(Level::High) { r = 2; } else { r = -1; } } return r; }"
#guard (switchIntCase levelEnum).expect.map (·.text) == ["0", "1", "2", "-1", "-1", "-1", "-1"]
#guard (switchIntCase edgeEnum).expect.map (·.text) ==
  ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "-1", "-1", "-1", "-1"]
#guard (matchPrintCase levelEnum).expect.map (·.text) == ["Low", "Mid", "High"]
#guard selectCases.all fun c => c.expect.all (!·.isUnspec)

end CmVerify.Items.Cm.Conv05
