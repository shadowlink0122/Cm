import CmVerify.Gen.Lines

/-!
# CM-DIAG-01 の診断の行の検査のうち、複数の行に分けて書いた宣言と式

宣言や式を1行に書くと、診断が宣言の先頭を指しても、誤りのある行を指したように見える。
ここでは、誤りを、宣言や式の途中の行に1つだけ書く。

- `open_spread_<形>`: 正しい形。受理されて動く
- `where_spread_<形>_<誤り>`: 誤りのある形。診断は、誤りを書いた行を指す
-/

namespace CmVerify.Items.Cm.Diag01Where

open CmVerify.Gen.Lines

/-- 複数の行に分けた形。`@` が、誤りを書く場所に、`#N` が、形ごとに違う名前の部分になる -/
structure Spread where
  name : String
  decls : List String := []
  body : List String := []
  /-- 正しい中身 -/
  right : String
  /-- 誤った中身 -/
  wrongs : List (String × String)
  /-- 正しい形の出力 -/
  shown : List String := []

/-- 文の中の改行の後に置く空白 -/
def wrap (lines : List String) : String := "\n        ".intercalate lines

/-- 型を書く場所の誤り -/
def typeFaults : List (String × String) := [("unknown", "Nope"), ("few", "Pair<int>"), ("argument", "Pair<int, Nope>")]
/-- 数の式を書く場所の誤り（宣言していない名前と、型の合わない値） -/
def valueFaults : List (String × String) := [("name", "nope"), ("text", "t")]
def nameFaults : List (String × String) := valueFaults.take 1

/-- 型の宣言と、関数の宣言 -/
def spreadDecls : List Spread := [
  { name := "field", decls := ["struct Hold_#N {\n    int a;\n    @ b;\n    int c;\n}"], right := "long", wrongs := typeFaults },
  { name := "field_generic", decls := ["struct Hold_#N<T> {\n    T a;\n    @ b;\n}"], right := "long", wrongs := typeFaults },
  { name := "field_pointer", decls := ["struct Hold_#N {\n    int a;\n    @* b;\n}"], right := "long", wrongs := typeFaults },
  { name := "payload", decls := ["enum Load_#N {\n    Empty,\n    Full(@),\n    Last\n}"], right := "long", wrongs := typeFaults ++ [("count", "int, int")] },
  { name := "interface_parameter", decls := ["interface Face_#N {\n    int id();\n    int take(@ x);\n}"], right := "long", wrongs := typeFaults },
  { name := "interface_result", decls := ["interface Face_#N {\n    int id();\n    @ give(int n);\n}"], right := "long", wrongs := typeFaults },
  { name := "function_parameter", decls := ["int pick_#N(\n    int a,\n    @ b,\n    int c\n) {\n    return a;\n}"], right := "long", wrongs := typeFaults },
  { name := "generic_parameter", decls := ["<T> int pick_#N(\n    T a,\n    @ b\n) {\n    return 1;\n}"], right := "long", wrongs := typeFaults },
  { name := "generic_result", decls := ["<T>\n@ pick_#N(T a, int n) {\n    return pick_#N(a, n);\n}"], right := "long", wrongs := typeFaults },
  { name := "extern_block", decls := ["extern \"C\" {\n    int ext_first_#N(int x);\n    int ext_second_#N(@* x);\n}"], right := "long", wrongs := typeFaults },
  { name := "union", decls := ["typedef Any_#N = bool\n    | @\n    | string;"], right := "long", wrongs := typeFaults },
  { name := "default", decls := ["int pick_#N(\n    int a,\n    int b = @\n) {\n    return a + b;\n}"], body := ["println(\"{pick_#N(1)}\");"], right := "2", wrongs := nameFaults ++ [("parameter", "a")], shown := ["3"] },
  { name := "global_array", decls := ["int[3] g_all_#N = [\n    1,\n    @,\n    3\n];"], body := ["println(\"{g_all_#N[1]}\");"], right := "2", wrongs := nameFaults, shown := ["2"] },
  { name := "global_struct", decls := ["Spot g_spot_#N = Spot{\n    a: 1,\n    b: @\n};"], body := ["println(\"{g_spot_#N.b}\");"], right := "2", wrongs := nameFaults, shown := ["2"] },
  { name := "global_sum", decls := ["const int TOTAL_#N = 1\n    + @;"], body := ["println(\"{TOTAL_#N}\");"], right := "2", wrongs := nameFaults, shown := ["3"] },
  { name := "method_body", decls := ["struct Tool_#N { int k; }\nimpl Tool_#N {\n    int first() { return 1; }\n    int second() {\n        int r = self.k;\n        return r + @;\n    }\n}"], body := ["Tool_#N q = Tool_#N{k: 1};", "println(\"{q.second()}\");"], right := "2", wrongs := nameFaults, shown := ["3"] } ]

/-- 関数の本体の文 -/
def spreadBodies : List Spread := [
  { name := "local_argument", body := ["Pair<" ++ wrap ["int,", "@", "> p;"]], right := "long", wrongs := [("unknown", "Nope"), ("few", "Pair<int>")] },
  { name := "call", body := ["int r = take(" ++ wrap ["1,", "@,", "3"] ++ "\n    );"], right := "2", wrongs := valueFaults },
  { name := "method_call", body := ["Spot s = Spot{a: 1, b: 2};", "int r = s.add(" ++ wrap ["1,", "@"] ++ "\n    );"], right := "2", wrongs := valueFaults },
  { name := "static_call", body := ["int r = Spot::join(" ++ wrap ["1,", "@"] ++ "\n    );"], right := "2", wrongs := valueFaults },
  { name := "struct_literal", body := ["Spot s = Spot{" ++ wrap ["a: 1,", "b: @"] ++ "\n    };"], right := "2", wrongs := nameFaults },
  { name := "bare_literal", body := ["Spot s = {" ++ wrap ["a: 1,", "b: @"] ++ "\n    };"], right := "2", wrongs := nameFaults },
  { name := "literal_field", body := ["Spot s = Spot{" ++ wrap ["a: 1,", "@: 2"] ++ "\n    };"], right := "b", wrongs := [("name", "zz"), ("twice", "a")] },
  { name := "array_literal", body := ["int[3] r = [" ++ wrap ["1,", "@,", "3"] ++ "\n    ];"], right := "2", wrongs := valueFaults },
  { name := "slice_literal", body := ["int[] r = [" ++ wrap ["1,", "@,", "3"] ++ "\n    ];"], right := "2", wrongs := valueFaults },
  { name := "sum", body := ["int r = v" ++ wrap ["", "+ 1", "+ @;"]], right := "2", wrongs := nameFaults },
  { name := "difference", body := ["int r = v" ++ wrap ["", "- 1", "- @;"]], right := "2", wrongs := valueFaults },
  { name := "both", body := ["bool r = yes" ++ wrap ["", "&& @;"]], right := "yes", wrongs := valueFaults },
  { name := "ternary", body := ["int r = yes" ++ wrap ["", "? 1", ": @;"]], right := "2", wrongs := nameFaults },
  { name := "index", body := ["int r = xs[" ++ wrap ["@"] ++ "\n    ];"], right := "1", wrongs := valueFaults },
  { name := "paren", body := ["int r = (" ++ wrap ["@"] ++ "\n    );"], right := "1", wrongs := nameFaults },
  { name := "assign", body := ["int r = 1;", "r =" ++ wrap ["", "@;"]], right := "2", wrongs := nameFaults },
  { name := "condition", body := ["if (yes" ++ wrap ["", "&& @"] ++ ") {\n        println(\"a\");\n    }"], right := "yes", wrongs := valueFaults, shown := ["a"] },
  { name := "for_limit", body := ["for (int i = 0;" ++ wrap ["", "i < @;", "i++"] ++ ") {\n        println(\"{i}\");\n    }"], right := "2", wrongs := nameFaults, shown := ["0", "1"] },
  { name := "match_arm", body := ["int r = match (v) {" ++ wrap ["2 => 3,", "_ => @,"] ++ "\n    };"], right := "2", wrongs := nameFaults },
  { name := "lambda_parameter", body := ["auto f = (" ++ wrap ["int a,", "@ b"] ++ "\n    ) => a;"], right := "long", wrongs := [("few", "Pair<int>")] },
  { name := "lambda_body", body := ["auto f = (int a) => {" ++ wrap ["int b = a;", "return b + @;"] ++ "\n    };"], right := "2", wrongs := nameFaults },
  { name := "callee", body := ["int r = 1" ++ wrap ["", "+ @(1, 2, 3);"]], right := "take", wrongs := nameFaults },
  { name := "member", body := ["Spot s = Spot{a: 1, b: 2};", "int r = s" ++ wrap ["", ".@;"]], right := "b", wrongs := [("name", "zz")] },
  { name := "method_chain", body := ["Spot s = Spot{a: 1, b: 2};", "int r = s" ++ wrap ["", ".next()", ".@();"]], right := "sum", wrongs := nameFaults },
  { name := "array_chain", body := ["int[] r = xs" ++ wrap ["", ".map((int x) => x + 1)", ".@((int x) => x + 1);"]], right := "map", wrongs := nameFaults },
  { name := "print", body := ["println(" ++ wrap ["\"{@}\""] ++ "\n    );"], right := "v", wrongs := nameFaults, shown := ["1"] },
  { name := "text_sum", body := ["string r = \"{v}\"" ++ wrap ["", "+ \"{@}\";"]], right := "v", wrongs := nameFaults },
  { name := "text_lines", body := ["string r = `first\n${@}\nlast`;", "println(r);"], right := "v", wrongs := nameFaults, shown := ["first", "1", "last"] },
  { name := "text_lines_second", body := ["string r = `${v}\n${@}\nlast`;", "println(r);"], right := "v", wrongs := nameFaults, shown := ["1", "1", "last"] } ]

def spreads : List Spread := spreadDecls ++ spreadBodies

/-- どのプログラムにも置く宣言と文 -/
def spreadShared : List String := [
  "struct Pair<T, U> { T first; U second; }", "struct Spot { int a; int b; }",
  "impl Spot {\n    int add(int x, int y) { return self.a + x + y; }\n    static int join(int x, int y) { return x * 10 + y; }\n    Spot next() { return Spot{a: self.a + 1, b: self.b}; }\n    int sum() { return self.a + self.b; }\n}",
  "int take(int x, int y, int z) { return x + y + z; }"]
def spreadLocals : List String := ["int v = 1;", "bool yes = true;", "string t = \"x\";", "int[] xs = [1, 2, 3];"]

def Spread.put (s : Spread) (name part : String) (expect : List String) : ExecCase :=
  let fill (text : String) := (text.replace "@" part).replace "#N" s.name
  { name, decls := spreadShared ++ s.decls.map fill, body := spreadLocals ++ s.body.map fill ++ ["println(\"end\");"], expect := (expect ++ ["end"]).map (Line.exact ·) }

def openSpreadCases : List ExecCase := spreads.map fun s => s.put s!"open_spread_{s.name}" s.right s.shown

/-- 誤りのある行は、正しい形と最初に違う行である -/
def spreadCases : List ExecCase := spreads.flatMap fun s => s.wrongs.map fun (tag, part) =>
  let name := s!"where_spread_{s.name}_{tag}"
  pointing name (s.put name part []) (firstChange (s.put name s.right []) (s.put name part []))

end CmVerify.Items.Cm.Diag01Where
