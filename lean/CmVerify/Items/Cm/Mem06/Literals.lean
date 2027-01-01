import CmVerify.Items.Cm.Mem06.Kinds

/-!
# CM-MEM-06 のうち、入れ子のスライスのリテラルを書く場所

スライスのスライスが要る場所に、リテラル（`[[1, 2], [3]]`）を直接書いて、同じ行と要素を持つ値になることを確かめる。

- 期待する値は、リテラルに書いた行と要素そのものである（変数の初期化子に書いたときと同じ）
- 検査の名前は `literal_<場所>_<中身>` で、書く場所と、中身の4種を組み合わせる
- 受け取った値は、`differs_<中身>` が、外側の長さ、行の長さ、要素の順に比べて、違う所の番号を返す（全て合えば `0`）
  - 長さが違えば要素を読まないので、壊れた長さで読み続けることがない
- `for-in` の対象に書いた、行の長さが揃わないリテラルは、求められる型が無いので、コンパイルエラーになってもよい（`undecided_for_in_<中身>`）
-/

namespace CmVerify.Items.Cm.Mem06

/-- リテラルの中身 -/
structure Filling where
  tag : String
  /-- 要素の型 -/
  type : String
  /-- 行ごとの要素 -/
  rows : List (List String)
  /-- 三項演算子などの、選ばれない側に書くリテラル -/
  other : String
  deriving Inhabited

def Filling.text (f : Filling) : String := "[" ++ ", ".intercalate (f.rows.map fun r => "[" ++ ", ".intercalate r ++ "]") ++ "]"

/-- 違う所の番号を返す関数の定義 -/
def Filling.judge (f : Filling) : String :=
  let checks := [s!"v.len() != {f.rows.length}"] ++ (f.rows.zipIdx.map fun (r, i) => s!"v[{i}].len() != {r.length}") ++
    f.rows.zipIdx.flatMap fun (r, i) => r.zipIdx.map fun (e, j) => s!"v[{i}][{j}] != {e}"
  "\n".intercalate ([s!"int differs_{f.tag}({f.type}[][] v) \{"] ++ (checks.zipIdx 1).map (fun (c, k) => s!"    if ({c}) \{ return {k}; }") ++ ["    return 0;", "}"])

/-- 行の長さが違うもの、揃っているもの、空の行を含むもの、1つずつのもの -/
def fillings : List Filling := [
  { tag := "ragged", type := "long", rows := [["1", "4294967298"], ["-3"]], other := "[[9], [8, 7], [6]]" },
  { tag := "even", type := "string", rows := [["\"a\"", "\"bc\""], ["\"\"", "\"def\""]], other := "[[\"z\"]]" },
  { tag := "hollow", type := "int", rows := [["10", "20", "30"], [], ["40"]], other := "[[5], [6]]" },
  { tag := "tall", type := "double", rows := [["0.5"], ["-1.25"], ["3.75"]], other := "[[7.5, 8.5]]" }]

/-- リテラルを書く場所（作るのは、宣言と、検査の関数の本体の行） -/
structure LiteralPlace where
  name : String
  make : Filling → List String × List String

def literalPlaces : List LiteralPlace :=
  let out := fun (f : Filling) (e : String) => s!"int d = differs_{f.tag}({e}); println(\"\{d}\");"
  let rows := fun (f : Filling) => s!"{f.type}[][]"
  let page := fun (f : Filling) => s!"struct Page_{f.tag} \{ tiny head; {rows f} rows; }"
  let named := fun (f : Filling) => s!"typedef Rows_{f.tag} = {rows f};"
  let judge := fun (f : Filling) => [s!"struct Judge_{f.tag} \{ int seen; }",
    s!"impl Judge_{f.tag} \{\n    self({rows f} v) \{ self.seen = differs_{f.tag}(v); }\n    int check({rows f} v) \{ return self.seen + differs_{f.tag}(v); }\n    static int judge(int k, {rows f} v) \{ return k + differs_{f.tag}(v); }\n}"]
  [ -- 変数
    ⟨"local", fun f => ([], [s!"{rows f} v = {f.text};", out f "v"])⟩,
    ⟨"const_local", fun f => ([], [s!"const {rows f} v = {f.text};", out f "v"])⟩,
    ⟨"static", fun f => ([], [s!"static {rows f} v = {f.text};", out f "v"])⟩,
    ⟨"global", fun f => ([s!"{rows f} g_rows_{f.tag} = {f.text};"], [out f s!"g_rows_{f.tag}"])⟩,
    ⟨"global_const", fun f => ([s!"const {rows f} ROWS_{f.tag} = {f.text};"], [out f s!"ROWS_{f.tag}"])⟩,
    ⟨"macro", fun f => ([s!"macro {rows f} MADE_{f.tag} = {f.text};"], [out f s!"MADE_{f.tag}"])⟩,
    ⟨"assign", fun f => ([], [s!"{rows f} v = [];", s!"v = {f.text};", out f "v"])⟩,
    ⟨"pointer", fun f => ([], [s!"{rows f} v = [];", s!"{rows f}* p = &v;", s!"*p = {f.text};", out f "v"])⟩,
    -- 関数
    ⟨"argument", fun f => ([], [out f f.text])⟩,
    ⟨"default", fun f => ([s!"int given_{f.tag}({rows f} v = {f.text}) \{ return differs_{f.tag}(v); }"], [s!"int d = given_{f.tag}();", "println(\"{d}\");"])⟩,
    ⟨"returned", fun f => ([s!"{rows f} make_{f.tag}() \{ return {f.text}; }"], [s!"{rows f} v = make_{f.tag}();", out f "v"])⟩,
    ⟨"method", fun f => (judge f, [s!"Judge_{f.tag} j = Judge_{f.tag}\{seen: 0};", s!"int d = j.check({f.text});", "println(\"{d}\");"])⟩,
    ⟨"static_method", fun f => (judge f, [s!"int d = Judge_{f.tag}::judge(0, {f.text});", "println(\"{d}\");"])⟩,
    ⟨"constructor", fun f => (judge f, [s!"Judge_{f.tag} j({f.text});", "println(\"{j.seen}\");"])⟩,
    ⟨"lambda", fun f => ([named f, s!"typedef Make_{f.tag} = Rows_{f.tag}*();"], [s!"Make_{f.tag} m = () => {f.text};", s!"{rows f} v = m();", out f "v"])⟩,
    ⟨"generic_function", fun f => ([named f, "<U> U keep_it(U v) { return v; }"], [s!"{rows f} v = keep_it<Rows_{f.tag}>({f.text});", out f "v"])⟩,
    -- フィールドとペイロード
    ⟨"field", fun f => ([page f], [s!"Page_{f.tag} p = Page_{f.tag}\{head: 1, rows: {f.text}};", out f "p.rows"])⟩,
    ⟨"field_short", fun f => ([page f], [s!"Page_{f.tag} p = \{head: 1, rows: {f.text}};", out f "p.rows"])⟩,
    ⟨"field_global", fun f => ([page f, s!"Page_{f.tag} g_page_{f.tag} = Page_{f.tag}\{head: 1, rows: {f.text}};"], [out f s!"g_page_{f.tag}.rows"])⟩,
    ⟨"field_static", fun f => ([page f], [s!"static Page_{f.tag} p = Page_{f.tag}\{head: 1, rows: {f.text}};", out f "p.rows"])⟩,
    ⟨"field_returned", fun f => ([page f, s!"Page_{f.tag} open_{f.tag}() \{ return Page_{f.tag}\{head: 1, rows: {f.text}}; }"], [s!"Page_{f.tag} p = open_{f.tag}();", out f "p.rows"])⟩,
    ⟨"field_argument", fun f => ([page f, s!"int turn_{f.tag}(Page_{f.tag} p) \{ return differs_{f.tag}(p.rows); }"], [s!"int d = turn_{f.tag}(Page_{f.tag}\{head: 1, rows: {f.text}});", "println(\"{d}\");"])⟩,
    ⟨"field_nested", fun f => ([page f, s!"struct Book_{f.tag} \{ tiny head; Page_{f.tag} page; }"], [s!"Book_{f.tag} b = \{head: 2, page: \{head: 1, rows: {f.text}}};", out f "b.page.rows"])⟩,
    ⟨"field_element", fun f => ([page f], [s!"Page_{f.tag}[] ps = [Page_{f.tag}\{head: 1, rows: {f.other}}, Page_{f.tag}\{head: 2, rows: {f.text}}];", out f "ps[1].rows"])⟩,
    ⟨"field_assign", fun f => ([page f], [s!"Page_{f.tag} p = Page_{f.tag}\{head: 1, rows: []};", s!"p.rows = {f.text};", out f "p.rows"])⟩,
    ⟨"field_generic", fun f => ([named f, "struct Crate<U> { tiny head; U v; }"], [s!"Crate<Rows_{f.tag}> c = Crate<Rows_{f.tag}>\{head: 1, v: {f.text}};", out f "c.v"])⟩,
    ⟨"payload", fun f => ([named f, s!"enum Cell_{f.tag} \{ Blank, Full(Rows_{f.tag}) }"],
      [s!"Cell_{f.tag} c = Cell_{f.tag}::Full({f.text});", "match (c) {", s!"    Cell_{f.tag}::Full(v) => " ++ "{ " ++ out f "v" ++ " }", s!"    Cell_{f.tag}::Blank => " ++ "{ println(\"blank\"); }", "}"])⟩,
    ⟨"option", fun f => ([], [s!"Option<{rows f}> o = Option::Some({f.text});", "match (o) {", "    Option::Some(v) => { " ++ out f "v" ++ " }", "    Option::None => { println(\"none\"); }", "}"])⟩,
    ⟨"union", fun f => ([s!"typedef Mix_{f.tag} = {rows f} | bool;"], [s!"Mix_{f.tag} m = {f.text} as Mix_{f.tag};", s!"{rows f} v = m as {rows f};", out f "v"])⟩,
    -- 要素
    ⟨"push", fun f => ([], [s!"{f.type}[][][] all = [];", s!"all.push({f.text});", out f "all[0]"])⟩,
    ⟨"rows_push", fun f => ([], [s!"{rows f} v = [];"] ++ f.rows.map (fun r => "v.push([" ++ ", ".intercalate r ++ "]);") ++ [out f "v"])⟩,
    ⟨"deep", fun f => ([], [s!"{f.type}[][][] all = [{f.other}, {f.text}];", out f "all[1]"])⟩,
    ⟨"element", fun f => ([], [s!"{f.type}[][][2] all = [{f.other}, {f.text}];", s!"{rows f} v = all[1];", out f "v"])⟩,
    -- 式の途中
    ⟨"for_in", fun f => ([], [s!"{rows f} v = [];", s!"for ({f.type}[] r in {f.text}) \{ v.push(r); }", out f "v"])⟩,
    ⟨"ternary", fun f => ([s!"{rows f} pick_{f.tag}(bool first) \{\n    {rows f} v = first ? {f.text} : {f.other};\n    return v;\n}"], [s!"{rows f} v = pick_{f.tag}(true);", out f "v"])⟩,
    ⟨"match", fun f => ([s!"{rows f} chosen_{f.tag}(int k) \{\n    {rows f} v = match (k) \{ 1 => {f.text}, _ => {f.other} };\n    return v;\n}"], [s!"{rows f} v = chosen_{f.tag}(1);", out f "v"])⟩ ]

def literalCases (s : LiteralPlace) : List ExecCase := fillings.map fun f =>
  let (decls, body) := s.make f
  let free := s.name == "for_in" && (f.rows.map (·.length)).any (· != (f.rows.headD []).length)
  let name := (if free then "undecided_" else "literal_") ++ s!"{s.name}_{f.tag}"
  { name, decls := [f.judge] ++ decls, body, expect := [Line.exact "0" name], ending := if free then .rejectOr ["error: "] else .normal }

/-- 場所ごとに、別のプログラムにする（壊れた値を読んで異常終了する検査が、他の場所の検査を巻き込まないため） -/
def literalBatches : List Batch := literalPlaces.map fun s => { name := "literal-" ++ s.name.replace "_" "-", cases := literalCases s }

end CmVerify.Items.Cm.Mem06
