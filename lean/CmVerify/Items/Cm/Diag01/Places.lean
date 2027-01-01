import CmVerify.Items.Cm.Diag01.Names

/-!
# CM-DIAG-01 のうち、合わない型の値を、値を書ける場所へ書いた検査

型の合わない値が、書く場所によらずコンパイルエラーになることを、同じ場所に合う値を書いた形と対にして確かめる。

- `reject_<場所>_<型>_<値>`: 合わない値を書いたもの
- `accept_<場所>_<型>`: 同じ場所に、合う値を書いたもの
- `accept_<場所>_int_from_literals`、`accept_<場所>_string_from_literals`: 同じ場所に、リテラル型の値を、元の型の値として書いたもの

根拠は次のとおりである。

- `docs/design/CANONICAL_SPEC.md` の10.3節（`int` と `char`、`int` と `bool`、数値と `string` の変換には `as` が要る。変換の決まりは、宣言、代入、引数、デフォルト引数、`return`、構造体のフィールドに当たる）
- 同じ文書の10.16節（ペイロード付きenumのユニットバリアントは、`int` の変数や引数へ渡せない。データを持つバリアントの名前だけを、値として書けない）
- `docs/tutorials/ja/types/enums.md` の「異なるEnum型間の代入」（名前の違うenumは、別の型である）
- `docs/tutorials/ja/types/typedef.md` の「リテラル型」（取りうる値を、書いたリテラルに制限し、不正な値の代入をコンパイル時に検出する。文字列のリテラル型は `string` として、整数のリテラル型は `int` として扱う）
-/

namespace CmVerify.Items.Cm.Diag01

/-- 合わない値の式と、文書が定めている診断の文（文面を定めていないものは空） -/
structure Bad where
  tag : String
  expr : String
  diag : List String := []

/-- 値の型と、合う値、合わない値 -/
structure Target where
  tag : String
  type : String
  decls : List String := []
  /-- 合う値の式と、出力する文字列 -/
  good : String × String
  /-- 代入の前に入れておく、別の合う値の式 -/
  other : String
  /-- 値 `v` を文字列にする式 -/
  shown : String := "\"{v}\""
  bads : List Bad

def targets : List Target := [
  { tag := "int", type := "int", decls := [optionDecl], good := ("7", "7"), other := "1"
    bads := [⟨"string", "\"x\"", []⟩, ⟨"char", "'x'", []⟩, ⟨"bool", "true", []⟩, ⟨"unit_variant", "Opt::None", []⟩, ⟨"option_none", "Option::None", []⟩] },
  { tag := "char", type := "char", good := ("'a'", "a"), other := "'b'", bads := [⟨"int", "65", []⟩, ⟨"string", "\"a\"", []⟩] },
  { tag := "bool", type := "bool", good := ("true", "true"), other := "false", bads := [⟨"int", "1", []⟩, ⟨"string", "\"true\"", []⟩] },
  { tag := "string", type := "string", good := ("\"a\"", "a"), other := "\"b\"", bads := [⟨"int", "5", []⟩, ⟨"double", "1.5", []⟩] },
  { tag := "double", type := "double", good := ("1.5", "1.5"), other := "2.5", bads := [⟨"string", "\"x\"", []⟩] },
  { tag := "long", type := "long", good := ("9000000000", "9000000000"), other := "8000000000", bads := [⟨"string", "\"x\"", []⟩] },
  { tag := "payload_enum", type := "Opt", decls := [optionDecl], good := ("Opt::Some(3)", "ok"), other := "Opt::None", shown := "v == Opt::Some(3) ? \"ok\" : \"ng\""
    bads := [⟨"bare_name", "Opt::Some", ["Enum variant 'Opt::Some' has a payload and cannot be used without arguments"]⟩] },
  { tag := "enum", type := "Hue", decls := ["enum Hue { Red, Blue }", "enum Tone { Red, Blue }"], good := ("Hue::Blue", "ok"), other := "Hue::Red", shown := "v == Hue::Blue ? \"ok\" : \"ng\"", bads := [⟨"other_enum", "Tone::Blue", []⟩] },
  { tag := "int_literals", type := "Code", decls := ["typedef Code = 200 | 404;"], good := ("404", "404"), other := "200", bads := [⟨"outside", "201", []⟩] },
  { tag := "string_literals", type := "Verb", decls := ["typedef Verb = \"GET\" | \"POST\";"], good := ("\"POST\"", "POST"), other := "\"GET\"", bads := [⟨"outside", "\"PUT\"", []⟩] },
  { tag := "struct", type := "Meter", decls := ["struct Meter { int n; }", "struct Foot { int n; }", "Foot a_foot() { return Foot{n: 3}; }"], good := ("Meter{n: 5}", "5"), other := "Meter{n: 1}", shown := "\"{v.n}\""
    bads := [⟨"other_literal", "Foot{n: 3}", []⟩, ⟨"other_result", "a_foot()", []⟩] },
  -- リテラル型の値は、元の型の値として書ける
  { tag := "int_from_literals", type := "int", decls := ["typedef Code = 200 | 404;", "Code a_code() { return 404; }"], good := ("a_code()", "404"), other := "1", bads := [] },
  { tag := "string_from_literals", type := "string", decls := ["typedef Verb = \"GET\" | \"POST\";", "Verb a_verb() { return \"POST\"; }"], good := ("a_verb()", "POST"), other := "\"b\"", bads := [] } ]

/-- 値を書く場所。`#T` は型、`#V` は値、`#G` は別の合う値、`#N` は検査ごとに違う名前の部分 -/
structure Place where
  name : String
  decls : List String := []
  body : List String

def places : List Place :=
  let held := "struct Held#N { #T item; }"
  [ { name := "local", body := ["#T a = #V;", "say#N(a);"] },
    { name := "static", body := ["static #T a = #V;", "say#N(a);"] },
    { name := "global", decls := ["#T g_a#N = #V;"], body := ["say#N(g_a#N);"] },
    { name := "global_const", decls := ["const #T G_A#N = #V;"], body := ["say#N(G_A#N);"] },
    { name := "assign", body := ["#T a = #G;", "a = #V;", "say#N(a);"] },
    { name := "pointer_write", body := ["#T a = #G;", "#T* p = &a;", "*p = #V;", "say#N(*p);"] },
    { name := "field_assign", decls := [held], body := ["Held#N h = Held#N{item: #G};", "h.item = #V;", "say#N(h.item);"] },
    { name := "element_assign", body := ["#T[2] a = [#G, #G];", "a[1] = #V;", "say#N(a[1]);"] },
    { name := "argument", body := ["say#N(#V);"] },
    { name := "second_argument", decls := ["void two#N(int k, #T v) { say#N(v); }"], body := ["two#N(1, #V);"] },
    { name := "method", decls := ["struct Tool#N { int k; }", "impl Tool#N {\n    void take(#T v) { say#N(v); }\n}"], body := ["Tool#N t;", "t.take(#V);"] },
    { name := "static_method", decls := ["struct Tool#N { int k; }", "impl Tool#N {\n    static void take(#T v) { say#N(v); }\n}"], body := ["Tool#N::take(#V);"] },
    { name := "constructor", decls := [held, "impl Held#N {\n    self(#T v) { self.item = v; }\n}"], body := ["Held#N h(#V);", "say#N(h.item);"] },
    { name := "default", decls := ["void take#N(#T v = #V) { say#N(v); }"], body := ["take#N();"] },
    { name := "return", decls := ["#T make#N() { return #V; }"], body := ["say#N(make#N());"] },
    { name := "field", decls := [held], body := ["Held#N h = Held#N{item: #V};", "say#N(h.item);"] },
    { name := "element", body := ["#T[2] a = [#G, #V];", "say#N(a[1]);"] },
    { name := "push", body := ["#T[] a = [];", "a.push(#V);", "say#N(a[0]);"] },
    { name := "payload", decls := ["enum Pack#N { Empty, Full(#T) }"], body := ["Pack#N p = Pack#N::Full(#V);", "match (p) {", "    Pack#N::Full(v) => say#N(v),", "    Pack#N::Empty => println(\"empty\"),", "}"] },
    { name := "ternary", body := ["bool yes = true;", "#T a = yes ? #V : #G;", "say#N(a);"] },
    { name := "match_arm", body := ["int k = 1;", "#T a = match (k) { 1 => #V, _ => #G };", "say#N(a);"] },
    { name := "lambda", decls := ["typedef Make#N = #T*(int);"], body := ["Make#N f = (int k) => { return #V; };", "say#N(f(1));"] } ]

def fill (t : Target) (value id : String) (s : String) : String := (((s.replace "#T" t.type).replace "#V" value).replace "#G" t.other).replace "#N" id

def placeCase (p : Place) (t : Target) (name id value : String) (ending : Ending) (expect : List Line) : ExecCase :=
  { name, decls := t.decls ++ [s!"void say{id}({t.type} v) \{ println({t.shown}); }"] ++ p.decls.map (fill t value id), body := p.body.map (fill t value id), expect, ending }

def placeAccepted (p : Place) (t : Target) : ExecCase := placeCase p t s!"accept_{p.name}_{t.tag}" s!"_{p.name}_{t.tag}" t.good.1 .normal [.exact t.good.2 "書いた値"]

def placeRefused (p : Place) (t : Target) (b : Bad) : ExecCase := placeCase p t s!"reject_{p.name}_{t.tag}_{b.tag}" s!"_{p.name}_{t.tag}" b.expr (.reject (diagnosed ++ b.diag)) []

/-- 正しい形は、型ごとに分ける -/
def placeBatches : List Batch :=
  targets.map (fun t => { name := s!"place-{t.tag}", cases := places.map (placeAccepted · t) }) ++
  [{ name := "place-refused", cases := targets.flatMap fun t => t.bads.flatMap fun b => places.map (placeRefused · t b) }]

end CmVerify.Items.Cm.Diag01
