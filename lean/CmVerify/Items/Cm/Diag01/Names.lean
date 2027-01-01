import CmVerify.Item

/-!
# CM-DIAG-01 のうち、同じ名前の変数の再宣言と、名前の有効範囲の検査

`docs/design/CANONICAL_SPEC.md` の10.14節が、同じ関数の中の再宣言と、名前の有効範囲を定めている。

- `reject_again_<外側の宣言>_<内側の宣言>`: 見えている変数と同じ名前の変数を、もう一度宣言したもの（診断の文も、10.14節のとおりか確かめる）
- `accept_again_<外側の宣言>_<内側の宣言>`: 内側の名前だけを変えたもの
- `reject_outside_`、`accept_outside_`: 内側の宣言の変数を、有効範囲を抜けた後に読んだものと、外側の変数を読んだもの
- `accept_later_`、`accept_sibling_`: 有効範囲を抜けた後と、並んだ別の範囲での、同じ名前の宣言
- `accept_hidden_`: グローバル変数と同じ名前の宣言（宣言の有効範囲の外と、初期化子の中では、グローバル変数を指す）
- `reject_twice_`、`accept_twice_`: 仮引数の並びの中と、ファイルの最も外側での、同じ名前の宣言

内側の宣言は `2` を、外側の変数は `1` を、グローバル変数は `42` を持たせ、どの変数を読んだかが出力で分かるようにする。
-/

namespace CmVerify.Items.Cm.Diag01

/-- 関数の定義（検査ごとに1つの文字列にする） -/
def func (head : String) (lines : List String) : String := head ++ " {\n" ++ "\n".intercalate lines ++ "\n}"

/-- 位置つきの診断（コード生成の内部の検査で止まったときは、`-->` の行が付かない） -/
def diagnosed : List String := ["error: ", " --> "]

/-- 変数 `v` の宣言と、その有効範囲。中に置く文の前後に付ける文で表す -/
structure Outer where
  name : String
  params : String := ""
  args : String := ""
  before : List String := []
  after : List String := []
  /-- 中に置く文の直下での再宣言が、同じスコープでの再宣言になる -/
  same : Bool := true

def optionDecl := "enum Opt { None, Some(int) }"
def unionDecl := "typedef Num = int | string;"

def outers : List Outer := [
  { name := "local", before := ["int v = 1;"] },
  { name := "const", before := ["const int v = 1;"] },
  { name := "static", before := ["static int v = 1;"] },
  { name := "param", params := "int v", args := "1" },
  { name := "for_init", before := ["for (int v = 1; v < 2; v++) {"], after := ["}"] },
  { name := "for_in", before := ["int[1] one = [1];", "for (int v in one) {"], after := ["}"] },
  { name := "match_name", before := ["int k = 1;", "match (k) {", "v => {"], after := ["},", "}"] },
  { name := "match_payload", before := ["Opt o = Opt::Some(1);", "match (o) {", "Opt::Some(v) => {"], after := ["},", "Opt::None => {},", "}"] },
  { name := "match_type", before := ["Num u = 1 as Num;", "match (u) {", "int v => {"], after := ["},", "string t => {},", "}"] },
  { name := "lambda_param", before := ["void*(int) g = (int v) => {"], after := ["};", "g(1);"] },
  { name := "lambda_body", before := ["int v = 1;", "void*(int) g = (int p) => {"], after := ["};", "g(3);"], same := false } ]

/-- 変数 `#X` の宣言。`#K` は、同じ関数に2回書くときに違う名前にする部分 -/
structure Inner where
  name : String
  /-- 直下に書く宣言（入れ子の範囲を作らない） -/
  direct : Bool := false
  lines : List String

/-- 内側の変数の値を出力する文 -/
def printed := "println(\"x {#X}\");"

def inners : List Inner := [
  { name := "same", direct := true, lines := ["int #X = 2;", printed] },
  { name := "other_type", direct := true, lines := ["string #X = \"2\";", printed] },
  { name := "auto", direct := true, lines := ["auto #X = 2;", printed] },
  { name := "block", lines := ["{", "int #X = 2;", printed, "}"] },
  { name := "if", lines := ["if (true) {", "int #X = 2;", printed, "}"] },
  { name := "else", lines := ["if (false) { println(\"no\"); } else {", "int #X = 2;", printed, "}"] },
  { name := "while", lines := ["int turn#K = 0;", "while (turn#K < 1) {", "int #X = 2;", printed, "turn#K++;", "}"] },
  { name := "switch", lines := ["int pick#K = 7;", "switch (pick#K) {", "case(7) {", "int #X = 2;", printed, "}", "else { println(\"no\"); }", "}"] },
  { name := "for_init", lines := ["for (int #X = 2; #X < 3; #X++) {", printed, "}"] },
  { name := "for_body", lines := ["for (int i#K = 0; i#K < 1; i#K++) {", "int #X = 2;", printed, "}"] },
  { name := "for_in", lines := ["int[1] two#K = [2];", "for (int #X in two#K) {", printed, "}"] },
  { name := "for_in_auto", lines := ["int[1] two#K = [2];", "for (#X in two#K) {", printed, "}"] },
  { name := "match_name", lines := ["int kk#K = 2;", "match (kk#K) {", "#X => { println(\"x {#X}\"); },", "}"] },
  { name := "match_payload", lines := ["Opt oo#K = Opt::Some(2);", "match (oo#K) {", "Opt::Some(#X) => { println(\"x {#X}\"); },", "Opt::None => {},", "}"] },
  { name := "match_type", lines := ["Num uu#K = 2 as Num;", "match (uu#K) {", "int #X => { println(\"x {#X}\"); },", "string tt#K => {},", "}"] },
  { name := "lambda_param", lines := ["void*(int) h#K = (int #X) => {", printed, "};", "h#K(2);"] },
  { name := "lambda_local", lines := ["void*(int) h#K = (int q#K) => {", "int #X = 2;", printed, "};", "h#K(5);"] } ]

def Inner.at (i : Inner) (x : String) (k : String := "") : List String := i.lines.map fun l => (l.replace "#X" x).replace "#K" k

def nested : List Inner := inners.filter (!·.direct)

/-- 1つの関数に文を並べて、`main` から呼ぶ -/
def nameCase (name id : String) (lines : List String) (expect : List String) (ending : Ending := .normal) (params args : String := "") (decls : List String := []) : ExecCase :=
  { name, decls := [optionDecl, unionDecl] ++ decls ++ [func s!"void run_{id}({params})" lines], body := [s!"run_{id}({args});"], expect := expect.map (Line.exact · "変数の値"), ending }

/-- 外側の変数の値を出力する文 -/
def seen := "println(\"v {v}\");"

def inScope := "Variable 'v' is already declared in this scope"
def enclosing := "Variable 'v' is already declared in an enclosing scope"

def again (o : Outer) (i : Inner) : List ExecCase :=
  let id := s!"{o.name}_{i.name}"
  let lines (x : String) := o.before ++ i.at x ++ [seen] ++ o.after
  [ nameCase s!"accept_again_{id}" id (lines "w") ["x 2", "v 1"] .normal o.params o.args,
    nameCase s!"reject_again_{id}" id (lines "v") [] (.reject (diagnosed ++ [if i.direct && o.same then inScope else enclosing])) o.params o.args ]

/-- 有効範囲を抜けた後の読み取り、宣言、並んだ範囲での宣言、グローバル変数と同じ名前の宣言 -/
def leaving (i : Inner) : List ExecCase :=
  let id := i.name
  [ nameCase s!"accept_outside_{id}" s!"outside_{id}" (["int v = 1;"] ++ i.at "w" ++ [seen]) ["x 2", "v 1"],
    nameCase s!"reject_outside_{id}" s!"outside_{id}" (["int v = 1;"] ++ i.at "w" ++ ["println(\"v {w}\");"]) [] (.reject diagnosed),
    nameCase s!"accept_later_{id}" s!"later_{id}" (i.at "v" ++ ["int v = 1;", seen]) ["x 2", "v 1"],
    nameCase s!"accept_sibling_{id}" s!"sibling_{id}" (i.at "v" "_a" ++ i.at "v" "_b") ["x 2", "x 2"],
    nameCase s!"accept_hidden_{id}" s!"hidden_{id}" ([s!"println(\"v \{g_{id}}\");"] ++ i.at s!"g_{id}" ++ [s!"println(\"v \{g_{id}}\");"]) ["v 42", "x 2", "v 42"] (decls := [s!"int g_{id} = 42;"]) ]

/-- 決まりに反する形と、1か所だけを直した正しい形（`#X` に、それぞれを入れる） -/
structure Rule where
  name : String
  decls : List String := []
  body : List String := []
  wrong : String
  right : String
  want : List String
  /-- 文書が定めている診断の文（定めていないものは空） -/
  diag : List String := []
  /-- 構文エラーになる（型検査の診断と違い、`-->` の行が付かない） -/
  syntaxError : Bool := false

def Rule.cases (r : Rule) (group : String) : List ExecCase :=
  let put (x : String) (l : List String) := l.map (·.replace "#X" x)
  [ { name := s!"accept_{group}_{r.name}", decls := put r.right r.decls, body := put r.right r.body, expect := r.want.map (Line.exact · "正しい形の値") },
    { name := s!"reject_{group}_{r.name}", decls := put r.wrong r.decls, body := put r.wrong r.body, expect := [], ending := .reject ((if r.syntaxError then ["error: "] else diagnosed) ++ r.diag) } ]

/-- 宣言の前の読み書きと、仮引数の並びの中、ファイルの最も外側での、同じ名前の宣言 -/
def twice : List Rule :=
  let two (name : String) (decls body : List String) (want : List String) : Rule := { name, decls, body, wrong := "v", right := "w", want }
  let globals (name first second : String) (read : String) : Rule := { name, decls := [first, second], body := [s!"println(\"\{tw_{name}} \{{read}}\");"], wrong := s!"tw_{name}", right := s!"tw_{name}_b", want := ["1 2"] }
  [ two "function" ["int tw_fn(int v, int #X) { return v * 10; }"] ["println(\"{tw_fn(1, 2)}\");"] ["10"],
    two "function_types" ["int tw_types(int v, string #X) { return v * 10; }"] ["string b = \"b\";", "println(\"{tw_types(1, b)}\");"] ["10"],
    two "function_apart" ["int tw_apart(int v, int k, int #X) { return v * 10 + k; }"] ["println(\"{tw_apart(1, 2, 3)}\");"] ["12"],
    two "function_default" ["int tw_default(int v, int #X = 5) { return v * 10; }"] ["println(\"{tw_default(1)}\");"] ["10"],
    two "generic" ["<T> T tw_generic(T v, T #X) { return v; }"] ["println(\"{tw_generic(1, 2)}\");"] ["1"],
    two "method" ["struct TwM { int k; }", "impl TwM {\nint get(int v, int #X) { return v * 10; }\n}"] ["TwM m;", "println(\"{m.get(1, 2)}\");"] ["10"],
    two "static_method" ["struct TwS { int k; }", "impl TwS {\nstatic int get(int v, int #X) { return v * 10; }\n}"] ["println(\"{TwS::get(1, 2)}\");"] ["10"],
    two "constructor" ["struct TwC { int k; }", "impl TwC {\nself(int v, int #X) { self.k = v; }\n}"] ["TwC c(1, 2);", "println(\"{c.k}\");"] ["1"],
    two "lambda" [] ["int*(int, int) f = (int v, int #X) => { return v * 10; };", "println(\"{f(1, 2)}\");"] ["10"],
    globals "global" "int tw_global = 1;" "int #X = 2;" "#X",
    globals "global_const" "const int tw_global_const = 1;" "const int #X = 2;" "#X",
    globals "global_mixed" "const int tw_global_mixed = 1;" "int #X = 2;" "#X",
    globals "global_types" "int tw_global_types = 1;" "string #X = \"2\";" "#X",
    globals "global_apart" "int tw_global_apart = 1;\nint tw_between() { return tw_global_apart; }" "int #X = 2;" "#X" ]

/-- 宣言より前の読み書きと、初期化子の中の同じ名前 -/
def order : List ExecCase := [
  nameCase "reject_before_read" "before_read" [seen, "int v = 1;"] [] (.reject diagnosed),
  nameCase "accept_before_read" "before_read" ["int v = 1;", seen] ["v 1"],
  nameCase "reject_before_write" "before_write" ["v = 2;", "int v = 1;", seen] [] (.reject diagnosed),
  nameCase "accept_before_write" "before_write" ["int v = 1;", "v = 2;", seen] ["v 2"],
  nameCase "reject_before_self" "before_self" ["int v = v + 1;", seen] [] (.reject diagnosed),
  nameCase "accept_before_global" "before_global" ["println(\"v {g_before}\");", "int g_before = 1;", "println(\"v {g_before}\");"] ["v 42", "v 1"] (decls := ["int g_before = 42;"]),
  nameCase "accept_before_global_self" "before_global_self" ["int g_self = g_self + 1;", "println(\"v {g_self}\");"] ["v 43"] (decls := ["int g_self = 42;"]),
  nameCase "accept_before_global_block" "before_global_block" ["{", "int g_block = g_block + 1;", "println(\"v {g_block}\");", "}", "println(\"v {g_block}\");"] ["v 43", "v 42"] (decls := ["int g_block = 42;"]) ]

def againCases : List ExecCase := outers.flatMap fun o => inners.flatMap (again o)
def leavingCases : List ExecCase := nested.flatMap leaving
def twiceCases : List ExecCase := twice.flatMap (·.cases "twice")

def nameCases : List ExecCase := againCases ++ leavingCases ++ twiceCases ++ order

end CmVerify.Items.Cm.Diag01
