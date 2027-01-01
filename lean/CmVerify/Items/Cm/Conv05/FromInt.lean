import CmVerify.Items.Cm.Conv05.Functions
import CmVerify.Items.Cm.Conv05.Paths

/-!
# CM-CONV-05 の、整数からenumへの変換

バリアントの値と同じ整数を、`as` を書く形と書かない形でenumへ変換し、数として同じ値を持つバリアントになることを確かめる。
enum（`Level` と `Edge`）ごとに、次の検査を作る。

変換した結果を `int` へ戻して出力する検査（バリアントの値ごとに1行）は、次のとおりである。

- `into_aslit_<enum>`、`into_implit_<enum>`: 整数のリテラルで、enumのローカル変数を初期化する（`as` を書く形と、書かない形）
- `into_asvar_<enum>`、`into_impvar_<enum>`: `int` のローカル変数で、enumのローカル変数を初期化する
- `into_localconst_<enum>`: 整数のリテラルを `as` で変換して、ローカルの `const` を初期化する
- `into_globalconst_<enum>`、`into_impglobalconst_<enum>`: グローバルの `const` を初期化する
- `into_globalinit_<enum>`、`into_impglobalinit_<enum>`: グローバル変数を初期化する
- `into_array_<enum>`: 整数のリテラルを、enumの配列リテラルの要素に書く
- `into_field_<enum>`: 整数のリテラルを、構造体リテラルのenumのフィールドに書く
- `into_store_<enum>`: 整数のリテラルを、enumのローカル変数へ代入する
- `into_pass_<enum>`: 整数のリテラルを、enumの仮引数へ渡す

変換した結果がどのバリアントかを確かめる検査は、次のとおりである。

- `which_equal_<enum>`: 変換した値を、全てのバリアントの名前と `==` で比べる
- `which_match_<enum>`: 変換した値を、式形式の `match` で、バリアントの番号にする
- `which_switch_<enum>`: 変換した値を、`switch` で、バリアントの番号にする

どのバリアントの値でもない整数からの変換は、結果を規定しない。
次の検査は、プログラムが止まらずに、`int` の値を1行ずつ出力することだけを確かめる。

- `unknown_as_<enum>`、`unknown_implicit_<enum>`: `int` の値を、`as` を書く形と書かない形で変換する
- `unknown_wide_<enum>`: `int` に収まらない `long` と `uint` の値を変換する（下位32ビットは、バリアントの値と同じ）
-/

namespace CmVerify.Items.Cm.Conv05

open CmVerify.Gen
open CmVerify.Spec

/-- バリアントの値と同じ整数ごとの文を、宣言の順に並べる -/
def perValue (e : EnumDecl) (f : String → Nat → List String) : List String :=
  e.values.zipIdx.flatMap fun (v, i) => f (lit v) i

/-- enumの値をそのまま返す関数 -/
def sameSource (e : EnumDecl) : String := s!"{e.ty} same_{e.tag}({e.ty} d) \{ return d; }"

/-- 整数からenumへ変換する経路（型は使わない） -/
def intoPaths : List Path := [
  { tag := "into_aslit"
    decls := fun _ _ => []
    body := fun e _ => perValue e fun v i => [s!"{e.ty} a{i} = {v} as {e.ty};", printOf s!"a{i} as int"] },
  { tag := "into_implit"
    decls := fun _ _ => []
    body := fun e _ => perValue e fun v i => [s!"{e.ty} a{i} = {v};", printOf s!"a{i} as int"] },
  { tag := "into_asvar"
    decls := fun _ _ => []
    body := fun e _ => perValue e fun v i =>
      [s!"int n{i} = {v};", s!"{e.ty} a{i} = n{i} as {e.ty};", printOf s!"a{i} as int"] },
  { tag := "into_impvar"
    decls := fun _ _ => []
    body := fun e _ => perValue e fun v i => [s!"int n{i} = {v};", s!"{e.ty} a{i} = n{i};", printOf s!"a{i} as int"] },
  { tag := "into_localconst"
    decls := fun _ _ => []
    body := fun e _ => perValue e fun v i => [s!"const {e.ty} k{i} = {v} as {e.ty};", printOf s!"k{i} as int"] },
  { tag := "into_globalconst"
    decls := fun e _ => perValue e fun v i => [s!"const {e.ty} FK_{e.tag}_{i} = {v} as {e.ty};"]
    body := fun e _ => perValue e fun _ i => [printOf s!"FK_{e.tag}_{i} as int"] },
  { tag := "into_impglobalconst"
    decls := fun e _ => perValue e fun v i => [s!"const {e.ty} FI_{e.tag}_{i} = {v};"]
    body := fun e _ => perValue e fun _ i => [printOf s!"FI_{e.tag}_{i} as int"] },
  { tag := "into_globalinit"
    decls := fun e _ => perValue e fun v i => [s!"{e.ty} fv_{e.tag}_{i} = {v} as {e.ty};"]
    body := fun e _ => perValue e fun _ i => [printOf s!"fv_{e.tag}_{i} as int"] },
  { tag := "into_impglobalinit"
    decls := fun e _ => perValue e fun v i => [s!"{e.ty} fw_{e.tag}_{i} = {v};"]
    body := fun e _ => perValue e fun _ i => [printOf s!"fw_{e.tag}_{i} as int"] },
  { tag := "into_array"
    decls := fun _ _ => []
    body := fun e _ => [
      s!"{e.ty}[{e.size}] xs = [{", ".intercalate (e.values.map lit)}];",
      s!"for (int i = 0; i < {e.size}; i++) \{",
      "    " ++ printOf "xs[i] as int",
      "}" ] },
  { tag := "into_field"
    decls := fun e _ => [boxSource e]
    body := fun e _ => perValue e fun v i =>
      [s!"Box_{e.tag} b{i} = Box_{e.tag} \{ head: 1, item: {v}, tail: 2 };", printOf s!"b{i}.item as int"] },
  { tag := "into_store"
    decls := fun _ _ => []
    body := fun e _ =>
      s!"{e.ty} d = {e.variant (e.names.headD "")};" :: perValue e fun v _ => [s!"d = {v};", printOf "d as int"] },
  { tag := "into_pass"
    decls := fun e _ => [sameSource e]
    body := fun e _ => perValue e fun v _ => [printOf s!"same_{e.tag}({v}) as int"] } ]

/-- 整数からenumへ変換する経路の検査 -/
def intoCase (p : Path) (e : EnumDecl) : ExecCase :=
  { name := s!"{p.tag}_{e.tag}"
    decls := e.source :: p.decls e .int
    body := p.body e .int
    expect := e.values.map (ofLine e .int) }

/-- 式形式の `match` で、バリアントの番号（宣言の順に `0` から）を返す関数 -/
def ordinalSource (e : EnumDecl) : String :=
  let arms := e.names.zipIdx.map fun (n, i) => s!"{e.variant n} => {i},"
  s!"int ordinal_{e.tag}({e.ty} d) \{ return match (d) \{ {" ".intercalate arms} }; }"

/-- `switch` で、バリアントの番号を返す関数 -/
def slotSource (e : EnumDecl) : String :=
  let arms := e.names.zipIdx.map fun (n, i) => s!"case({e.variant n}) \{ return {i}; }"
  s!"int slot_{e.tag}({e.ty} d) \{ switch (d) \{ {" ".intercalate arms} } return -1; }"

/-- 値が `v` の整数を変換した結果の、バリアントの番号の行 -/
def ordinalLine (e : EnumDecl) (v : Int) (what : String) : Line :=
  let r := ofRes e .int v
  match Spec.Enum.index e.values r.val.toInt with
  | some i => if r.unspec then unspecLine .int what else Line.exact (toString i) what
  | none => unspecLine .int what

/-- `int` の配列の値を順に変換して、`use` の式を出力する本体 -/
def whichBody (e : EnumDecl) (use : String) : List String := [
  s!"int[{e.size}] ns = [{", ".intercalate (e.values.map lit)}];",
  s!"for (int i = 0; i < {e.size}; i++) \{",
  s!"    {e.ty} d = ns[i] as {e.ty};",
  "    " ++ use,
  "}" ]

/-- 変換した値を、全てのバリアントの名前と `==` で比べる -/
def whichEqualCase (e : EnumDecl) : ExecCase :=
  let cells := e.names.map fun n => s!"\{d == {e.variant n}}"
  { name := s!"which_equal_{e.tag}"
    decls := [e.source]
    body := whichBody e s!"println(\"{" ".intercalate cells}\");"
    expect := e.values.map fun v =>
      let r := ofRes e .int v
      let row := e.bits.map fun b => if r.val == b then "true" else "false"
      if r.unspec then Line.unspec "bool の値の並び" (fun _ => true) s!"{v} を変換した値と、全てのバリアントの =="
      else Line.exact (" ".intercalate row) s!"{v} を変換した値と、全てのバリアントの ==" }

/-- 変換した値を、式形式の `match` で、バリアントの番号にする -/
def whichMatchCase (e : EnumDecl) : ExecCase :=
  { name := s!"which_match_{e.tag}"
    decls := [e.source, ordinalSource e]
    body := whichBody e (printOf s!"ordinal_{e.tag}(d)")
    expect := e.values.map fun v => ordinalLine e v s!"{v} を変換した値の、match でのバリアントの番号" }

/-- 変換した値を、`switch` で、バリアントの番号にする -/
def whichSwitchCase (e : EnumDecl) : ExecCase :=
  { name := s!"which_switch_{e.tag}"
    decls := [e.source, slotSource e]
    body := whichBody e (printOf s!"slot_{e.tag}(d)")
    expect := e.values.map fun v => ordinalLine e v s!"{v} を変換した値の、switch でのバリアントの番号" }

/-- どのバリアントの値でもない `int` の値（バリアントの値の前後から選ぶ） -/
def strangers (e : EnumDecl) : List Int :=
  ((dedup (e.values.flatMap fun v => [v + 1, v - 1, v + 7])).filter fun n =>
    inType .int n && !e.values.contains n).take 4

/-- どのバリアントの値でもない `int` の値を、`as` で変換する -/
def unknownAsCase (e : EnumDecl) : ExecCase :=
  let ns := strangers e
  { name := s!"unknown_as_{e.tag}"
    decls := [e.source]
    body := [
      s!"int[{ns.length}] ns = [{", ".intercalate (ns.map lit)}];",
      s!"for (int i = 0; i < {ns.length}; i++) \{",
      s!"    {e.ty} d = ns[i] as {e.ty};",
      "    " ++ printOf "d as int",
      "}" ]
    expect := ns.map (ofLine e .int) }

/-- どのバリアントの値でもない `int` の値を、`as` を書かずに変換する -/
def unknownImplicitCase (e : EnumDecl) : ExecCase :=
  let ns := strangers e
  { name := s!"unknown_implicit_{e.tag}"
    decls := [e.source]
    body := [
      s!"int[{ns.length}] ns = [{", ".intercalate (ns.map lit)}];",
      s!"for (int i = 0; i < {ns.length}; i++) \{",
      s!"    {e.ty} d = ns[i];",
      "    " ++ printOf "d as int",
      "}" ]
    expect := ns.map (ofLine e .int) }

/-- `2^32` を足した `long` の値と、負の値のビット列を符号なしで読んだ `uint` の値（どちらも、数としてはバリアントの値でない） -/
def unknownWideCase (e : EnumDecl) : ExecCase :=
  let longs := e.values.map (· + 4294967296)
  let uints := (e.values.filter (· < 0)).map (· + 4294967296)
  { name := s!"unknown_wide_{e.tag}"
    decls := e.source :: ((fromFn e .long).source ++ (fromFn e .uint).source)
    body := [
      s!"long[{longs.length}] ws = [{", ".intercalate (longs.map lit)}];",
      s!"for (int i = 0; i < {longs.length}; i++) \{",
      "    " ++ printOf s!"from_long_{e.tag}(ws[i]) as int",
      "}",
      s!"uint[{uints.length}] us = [{", ".intercalate (uints.map lit)}];",
      s!"for (int j = 0; j < {uints.length}; j++) \{",
      "    " ++ printOf s!"from_uint_{e.tag}(us[j]) as int",
      "}" ]
    expect := longs.map (ofLine e .long) ++ uints.map (ofLine e .uint) }

/-- 整数からenumへの変換の検査の全て -/
def intoCases : List ExecCase :=
  convEnums.flatMap fun e =>
    intoPaths.map (intoCase · e) ++ [whichEqualCase e, whichMatchCase e, whichSwitchCase e]

/-- 結果を規定しない変換の検査の全て -/
def unknownCases : List ExecCase :=
  convEnums.flatMap fun e => [unknownAsCase e, unknownImplicitCase e, unknownWideCase e]

-- 経路の名前は、他の経路と重ならない
#guard (dedup ((paths ++ intoPaths).map (·.tag))).length == paths.length + intoPaths.length
-- 検査の本体
#guard ((intoPaths.find? (·.tag == "into_aslit")).map fun p => (intoCase p levelEnum).body.take 2) == some [
  "Level a0 = (-5) as Level;",
  "println(\"{a0 as int}\");" ]
#guard ((intoPaths.find? (·.tag == "into_store")).map fun p => (intoCase p levelEnum).body.take 3) == some [
  "Level d = Level::Low;",
  "d = (-5);",
  "println(\"{d as int}\");" ]
#guard ordinalSource levelEnum ==
  "int ordinal_level(Level d) { return match (d) { Level::Low => 0, Level::Mid => 1, Level::High => 2, }; }"
#guard slotSource levelEnum ==
  "int slot_level(Level d) { switch (d) { case(Level::Low) { return 0; } case(Level::Mid) { return 1; } case(Level::High) { return 2; } } return -1; }"
#guard (whichEqualCase levelEnum).body == [
  "int[3] ns = [(-5), (-4), 100];",
  "for (int i = 0; i < 3; i++) {",
  "    Level d = ns[i] as Level;",
  "    println(\"{d == Level::Low} {d == Level::Mid} {d == Level::High}\");",
  "}" ]
-- 期待する行: バリアントの値と同じ整数は、そのバリアントになる
#guard intoPaths.all fun p => (intoCase p levelEnum).expect.map (·.text) == ["-5", "-4", "100"]
#guard (whichEqualCase levelEnum).expect.map (·.text) == ["true false false", "false true false", "false false true"]
#guard (whichMatchCase levelEnum).expect.map (·.text) == ["0", "1", "2"]
#guard (whichSwitchCase edgeEnum).expect.map (·.text) == ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9"]
#guard intoCases.all fun c => c.expect.all (!·.isUnspec)
-- どのバリアントの値でもない整数からの変換は、どの行も値を規定しない
#guard strangers levelEnum == [-6, 2, -3, 3]
#guard unknownCases.all fun c => !c.expect.isEmpty && c.expect.all (·.isUnspec)
#guard (unknownWideCase levelEnum).body.take 1 == ["long[3] ws = [4294967291, 4294967292, 4294967396];"]
#guard (unknownWideCase levelEnum).expect.length == 5

end CmVerify.Items.Cm.Conv05
