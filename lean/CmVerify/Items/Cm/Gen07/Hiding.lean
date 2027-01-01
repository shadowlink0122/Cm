import CmVerify.Items.Cm.Gen07.Rows

/-!
# CM-GEN-07 の、同じ名前の変数とマクロの検査

内側で宣言した変数は、同じ名前のマクロを、その有効範囲の中だけで隠す（`docs/design/CANONICAL_SPEC.md` の10.14節）。

- `hide_<場所>_<マクロの種類>`: 仮引数、ローカル変数、束縛などの名前が、マクロと同じ名前である
  - 場所の外では、マクロの値に戻る（`block`、`for`、`for_in`、`binding`、`payload`）
- `beside_<名前>`: フィールド、enumの値、メソッドのように、変数でない名前は、マクロと同じでも関係が無い
- `text_<名前>`: 補間を含む文字列のマクロの中の名前は、使う場所の変数に関わらず、宣言した場所の名前を指す
-/

namespace CmVerify.Items.Cm.Gen07

/-- マクロの種類（`N_@` は、マクロと変数の名前である） -/
structure Twin where
  tag : String
  /-- マクロの宣言と、マクロの値の表記 -/
  decl : String
  outside : String
  /-- 変数の型、値、値の表記と、もう1つの値 -/
  ty : String
  lit : String
  inside : String
  deriving Inhabited

def twins : List Twin := [
  { tag := "int", decl := "macro int N_@ = 100;", outside := "100", ty := "int", lit := "3", inside := "3" },
  { tag := "made", decl := "macro int N_@ = 90 + 10;", outside := "100", ty := "int", lit := "3", inside := "3" },
  { tag := "string", decl := "macro string N_@ = \"macro\";", outside := "macro", ty := "string", lit := "\"local\"", inside := "local" },
  { tag := "bool", decl := "macro bool N_@ = true;", outside := "true", ty := "bool", lit := "false", inside := "false" },
  { tag := "double", decl := "macro double N_@ = 2.5;", outside := "2.5", ty := "double", lit := "0.5", inside := "0.5" },
  { tag := "other", decl := "macro string N_@ = \"macro\";", outside := "macro", ty := "int", lit := "3", inside := "3" },
  { tag := "function", decl := "macro int*(int) N_@ = (int x) => x + 100;", outside := "", ty := "int", lit := "3", inside := "3" } ]

/-- 名前を隠す場所（変数の型 `T`、値 `V` から、宣言と文を作る。`true` の行は、最後にマクロの値も表示する） -/
def scopes : List (String × Bool × (String → String → List String × List String)) := [
  ("parameter", true, fun t v => ([s!"void f_@({t} N_@) \{ println(\"\{N_@}\"); }"], [s!"f_@({v});"])),
  ("method", true, fun t v => (["struct Host_@ { int id; }", s!"impl Host_@ \{ void f({t} N_@) \{ println(\"\{N_@}\"); } }"], ["Host_@ h = Host_@{id: 1};", s!"h.f({v});"])),
  ("static_method", true, fun t v => (["struct Host_@ { int id; }", s!"impl Host_@ \{ static void f({t} N_@) \{ println(\"\{N_@}\"); } }"], [s!"Host_@::f({v});"])),
  ("constructor", true, fun t v => ([s!"struct Host_@ \{ {t} v; }", s!"impl Host_@ \{ self({t} N_@) \{ self.v = N_@; } }"], [s!"Host_@ h({v});", "println(\"{h.v}\");"])),
  ("generic", true, fun t v => (["<T> T f_@(T N_@) { return N_@; }"], [s!"{t} r = f_@({v});", "println(\"{r}\");"])),
  ("lambda", true, fun t v => ([], [s!"{t}*({t}) f = ({t} N_@) => N_@;", s!"{t} r = f({v});", "println(\"{r}\");"])),
  ("macro_function", true, fun t v => ([s!"macro {t}*({t}) f_@ = ({t} N_@) => N_@;"], [s!"{t} r = f_@({v});", "println(\"{r}\");"])),
  ("local", false, fun t v => ([], [s!"{t} N_@ = {v};", "println(\"{N_@}\");"])),
  ("written", false, fun t v => ([], [s!"{t} N_@ = {v};", s!"{t} saved = N_@;", s!"N_@ = saved;", "println(\"{N_@}\");"])),
  ("block", true, fun t v => ([], ["{", s!"    {t} N_@ = {v};", "    println(\"{N_@}\");", "}"])),
  ("for_in", true, fun t v => ([], [s!"{t}[1] list = [{v}];", s!"for ({t} N_@ in list) \{ println(\"\{N_@}\"); }"])),
  ("binding", true, fun t v => ([], [s!"{t} x = {v};", "string s = match (x) { N_@ => \"{N_@}\", };", "println(s);"])),
  ("payload", true, fun t v => ([], [s!"Option<{t}> o = Option::Some({v});", "match (o) { Option::Some(N_@) => { println(\"{N_@}\"); } Option::None => { println(\"none\"); } }"])) ]

/-- 名前を隠す検査 -/
def hideCase (s : String × Bool × (String → String → List String × List String)) (w : Twin) : Row :=
  let (name, after, code) := s
  let (decls, body) := code w.ty w.lit
  let reads := after && !w.outside.isEmpty
  once s!"{name}_{w.tag}" (w.decl :: decls) (body ++ if reads then ["println(\"{N_@}\");"] else []) (w.inside :: if reads then [w.outside] else [])

/-- 全ての種類を書く場所（ほかの場所では、値がリテラルに置き換わる種類のうち、`int` だけを書く） -/
def wholeScopes : List String := ["parameter", "block"]

def hideRows : List Row := scopes.flatMap fun s =>
  (twins.filter fun w => wholeScopes.contains s.1 || !["string", "bool", "other"].contains w.tag).map (hideCase s)

/-- 数を数える変数のように、値を書き換える変数の検査 -/
def countRows : List Row := [
  once "for_int" ["macro int N_@ = 100;"] ["int s = 0;", "for (int N_@ = 0; N_@ < 4; N_@++) { s += N_@; }", "println(\"{s} {N_@}\");"] ["6 100"],
  once "for_made" ["macro int N_@ = 90 + 10;"] ["int s = 0;", "for (int N_@ = 0; N_@ < 4; N_@++) { s += N_@; }", "println(\"{s} {N_@}\");"] ["6 100"],
  once "counter_int" ["macro int N_@ = 100;"] ["int N_@ = 1;", "N_@ += 2;", "N_@++;", "println(\"{N_@}\");"] ["4"],
  once "counter_made" ["macro int N_@ = 90 + 10;"] ["int N_@ = 1;", "N_@ += 2;", "N_@++;", "println(\"{N_@}\");"] ["4"],
  once "operator_int" ["macro int o_@ = 100;", "struct Host_@ { int v; }", "impl Host_@ for Add { operator Host_@ +(Host_@ o_@) { return Host_@{v: self.v + o_@.v}; } }"] ["Host_@ a = Host_@{v: 1};", "Host_@ b = Host_@{v: 2};", "Host_@ c = a + b;", "Host_@ d = a + a;", "Host_@ e = b + b;", "println(\"{c.v} {d.v} {e.v} {o_@}\");"] ["3 2 4 100"],
  once "before_macro" ["int f_@(int N_@) { return N_@; }", "macro int N_@ = 100;"] ["println(\"{f_@(3)} {N_@}\");"] ["3 100"] ]

/-- 変数でない名前 -/
def besideRows : List Row := [
  once "field" ["macro int N_@ = 100;", "struct Host_@ { int N_@; int b; }"] ["Host_@ h = Host_@{N_@: 3, b: N_@};", "h.b += h.N_@;", "println(\"{h.N_@} {h.b} {N_@}\");"] ["3 103 100"],
  once "enum_value" ["macro int N_@ = 100;", "enum Side_@ { M_@, N_@ }"] ["println(\"{Side_@::N_@ as int} {N_@}\");"] ["1 100"],
  once "method" ["macro int N_@ = 100;", "struct Host_@ { int v; }", "impl Host_@ { int N_@() { return self.v; } }"] ["Host_@ h = Host_@{v: 3};", "println(\"{h.N_@()} {N_@}\");"] ["3 100"],
  once "namespace_function" ["macro int N_@ = 100;", "namespace area_@ { int N_@() { return 3; } }"] ["println(\"{area_@::N_@()} {N_@}\");"] ["3 100"],
  once "text" ["macro int N_@ = 100;"] ["println(\"N_@ {{N_@}} {N_@}\");"] ["N_text {N_text} 100"],
  once "derived_name" ["macro int other = 100;", "#[derive(Eq)]\nstruct Host_@ { int v; string s; }"] ["Host_@ a = Host_@{v: 1, s: \"x\"};", "Host_@ b = Host_@{v: 1, s: \"x\"};", "Host_@ c = Host_@{v: 2, s: \"x\"};", "println(\"{a == b} {a == c} {other}\");"] ["true false 100"] ]

/-- 補間を含む文字列のマクロ -/
def textScopeRows : List Row := [
  once "plain" ["macro int X_@ = 7;", "macro string TEXT_@ = \"x={X_@}\";", "string f_@(int y) { return \"{TEXT_@} y={y}\"; }"] ["println(\"{f_@(3)}\");"] ["x=7 y=3"],
  once "parameter" ["macro int X_@ = 7;", "macro string TEXT_@ = \"x={X_@}\";", "void f_@(int X_@) { println(TEXT_@); }"] ["f_@(3);"] ["x=7"],
  once "local" ["const int X_@ = 7;", "macro string TEXT_@ = \"x={X_@}\";"] ["string X_@ = \"local\";", "println(TEXT_@);", "println(X_@);"] ["x=7", "local"],
  once "changed" ["int x_@ = 7;", "macro string TEXT_@ = \"x={x_@}\";"] ["string a = TEXT_@;", "x_@ = 8;", "string b = TEXT_@;", "println(\"{a} {b}\");"] ["x=7 x=7"] ]

def hidingCases : List ExecCase := (hideRows ++ countRows).flatMap (·.cases "hide") ++ besideRows.flatMap (·.cases "beside") ++ textScopeRows.flatMap (·.cases "text")

end CmVerify.Items.Cm.Gen07
