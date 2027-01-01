import CmVerify.Items.Cm.Diag01Misuse.Methods

/-!
# CM-DIAG-01 の誤った使い方の検査のうち、利用者が書いた関数の呼び出し

整数と文字列を1つずつ受け取る関数を、いろいろな形で呼ぶ。

- `accept_call_<呼び出しの形>`: 正しい実引数で呼ぶ（結果の値も確かめる）
- `reject_call_<呼び出しの形>_<誤り>`: 実引数の個数か型を、1か所だけ誤る

実引数の型は、`docs/design/CANONICAL_SPEC.md` の10.3節の表で「`as`必須」の組（`int` と `bool`、`int` と `char`、数値と `string`）と、構造体で誤る。
-/

namespace CmVerify.Items.Cm.Diag01Misuse

open CmVerify.Gen.Lines

structure Call where
  name : String
  /-- 呼び出しの式（`#A` は実引数の並び） -/
  form : String
  decls : List String := []
  before : List String := []
  /-- 最初の実引数の型が決まっていない（型パラメータの関数を、型引数を書かずに呼ぶ） -/
  free : Bool := false
  /-- 2つ目の実引数を省ける -/
  optional : Bool := false
  /-- 実引数に文字列リテラルを書けない（補間の中） -/
  named : Bool := false
  /-- 呼び出しを書く行（空なら、`main` の中で `int r` の初期化子に書く） -/
  line : String := ""

def both := "int both(int a, string b) { return a * 10 + b.len(); }"

def tool := "struct Tool { int k; }"

/-- 整数と文字列から、両方に依る値を作る本体 -/
def joined (head : String) : String := head ++ "(int a, string b) { return a * 10 + b.len(); }"

def toolPut := "impl Tool { " ++ joined "int put" ++ " }"

/-- インターフェースのメソッドとして持つ型 -/
def putter : List String := ["struct Hand { int k; }", "interface Put { int put(int a, string b); }", "impl Hand for Put { " ++ joined "int put" ++ " }"]

def calls : List Call := [
  { name := "function", form := "both(#A)", decls := [both] },
  { name := "later", form := "both_later(#A)" },  -- 呼び出しより後に宣言する（`laterDecl`）
  { name := "statement", form := "keep_call(#A)", decls := ["int g_kept = 0;", "void keep_call(int a, string b) { g_kept = a * 10 + b.len(); }"], line := "keep_call(#A);" },
  { name := "namespace", form := "call_tools::both(#A)", decls := ["namespace call_tools { " ++ joined "int both" ++ " }"] },
  { name := "default", form := "with_last(#A)", decls := ["int with_last(int a, string b = \"xyz\") { return a * 10 + b.len(); }"], optional := true },
  { name := "nested", form := "both(both(#A), \"abc\") - 390", decls := [both] },
  { name := "interpolation", form := "both(#A)", decls := [both], named := true },
  { name := "macro", form := "joined_macro(#A)", decls := ["macro int*(int, string) joined_macro = (int a, string b) => a * 10 + b.len();"] },
  { name := "method", form := "t.put(#A)", decls := [tool, toolPut], before := ["Tool t;"] },
  { name := "arrow", form := "p->put(#A)", decls := [tool, toolPut], before := ["Tool t;", "Tool* p = &t;"] },
  { name := "pointee", form := "(*p).put(#A)", decls := [tool, toolPut], before := ["Tool t;", "Tool* p = &t;"] },
  { name := "field_method", form := "c.inner.put(#A)", decls := [tool, toolPut, "struct Crate { Tool inner; }"], before := ["Crate c;"] },
  { name := "element_method", form := "ts[1].put(#A)", decls := [tool, toolPut], before := ["Tool t;", "Tool[2] ts = [t, t];"] },
  { name := "slice_method", form := "ts[1].put(#A)", decls := [tool, toolPut], before := ["Tool t;", "Tool[] ts = [t, t];"] },
  { name := "result_method", form := "made_tool().put(#A)", decls := [tool, toolPut, "Tool made_tool() { Tool t; return t; }"] },
  { name := "method_default", form := "t.last(#A)", decls := [tool, "impl Tool { int last(int a, string b = \"xyz\") { return a * 10 + b.len(); } }"], before := ["Tool t;"], optional := true },
  { name := "self_method", form := "self.put(#A)", decls := [tool, toolPut], before := ["Tool t;"], line := "int more() { return self.put(#A); }" },
  { name := "static", form := "Tool::made(#A)", decls := [tool, "impl Tool { " ++ joined "static int made" ++ " }"] },
  { name := "constructor", form := "(#A)", decls := ["struct Area { int k; }", "impl Area { self(int a, string b) { self.k = a * 10 + b.len(); } }"], line := "Area r(#A);" },
  { name := "primitive_method", form := "v.own_call(#A)", decls := ["impl int { " ++ joined "int own_call" ++ " }"], before := ["int v = 1;"] },
  { name := "enum_method", form := "h.put(#A)", decls := ["enum Shape { Nothing, Dot(int) }", "impl Shape { " ++ joined "int put" ++ " }"], before := ["Shape h = Shape::Nothing;"] },
  { name := "interface", form := "s.put(#A)", decls := putter, before := ["Hand t;", "Put s = t;"] },
  { name := "bound", form := "t.put(#A)", decls := putter, before := ["Hand t;"], line := "<T: Put> int bound(T t) { return t.put(#A); }" },
  { name := "generic", form := "mixed(#A)", decls := ["<T> int mixed(T a, string b) { return 40 + b.len(); }"], free := true },
  { name := "generic_default", form := "mixed_last(#A)", decls := ["<T> int mixed_last(T a, string b = \"xyz\") { return 40 + b.len(); }"], free := true, optional := true },
  { name := "generic_written", form := "mixed<int>(#A)", decls := ["<T> int mixed(T a, string b) { return 40 + b.len(); }"] },
  { name := "generic_method", form := "b.put(#A)", decls := ["struct Box<T> { T v; }", "impl<T> Box<T> { int put(T a, string b) { return 40 + b.len(); } }"], before := ["Box<int> b = Box<int>{v: 1};"] },
  { name := "generic_static", form := "Box<int>::made(#A)", decls := ["struct Box<T> { T v; }", "impl<T> Box<T> { static int made(T a, string b) { return 40 + b.len(); } }"] },
  { name := "pointer", form := "f(#A)", decls := [both], before := ["int*(int, string) f = both;"] },
  { name := "pointer_alias", form := "f(#A)", decls := [both, "typedef Joiner = int*(int, string);"], before := ["Joiner f = both;"] },
  { name := "pointer_field", form := "t.act(#A)", decls := [both, "struct Actor { int k; int*(int, string) act; }"], before := ["Actor t;", "t.act = both;"] },
  { name := "pointer_parameter", form := "f(#A)", decls := [both], line := "int apply_call(int*(int, string) f) { return f(#A); }" },
  { name := "lambda", form := "g(#A)", before := ["auto g = (int a, string b) => a * 10 + b.len();"] } ]

/-- 誤り（名前、実引数、最初の実引数の型の誤り、個数の不足） -/
def callSlips : List (String × List String × Bool × Bool) := [
  ("none", [], false, false), ("few", ["4"], false, true), ("many", ["4", "\"abc\"", "2"], false, false),
  ("first_text", ["\"q\"", "\"abc\""], true, false), ("first_bool", ["true", "\"abc\""], true, false), ("first_char", ["'c'", "\"abc\""], true, false), ("first_struct", ["z", "\"abc\""], true, false),
  ("second_number", ["4", "2"], false, false), ("second_bool", ["4", "true"], false, false), ("second_struct", ["4", "z"], false, false), ("swapped", ["\"abc\"", "4"], false, false) ]

/-- 補間の中では、文字列リテラルの代わりに変数を書く -/
def Call.args (c : Call) (args : List String) : String :=
  ", ".intercalate (if c.named then args.map fun a => if a == "\"abc\"" then "w" else if a == "\"q\"" then "u" else a else args)

/-- 呼び出しを書いた行と、宣言と本体 -/
def Call.parts (c : Call) (args : List String) (prints : Bool) : String × List String × List String :=
  let put (s : String) : String := s.replace "#A" (c.args args)
  let texts := if c.named then ["string w = \"abc\";", "string u = \"q\";"] else []
  let before := (if prints then [] else ["Spot z = Spot{x: 1};"]) ++ texts ++ c.before
  let shown (e : String) : List String := if prints then ["println(\"{" ++ e ++ "}\");"] else ["println(\"end\");"]
  match c.name with
  | "statement" => (put c.line, c.decls, before ++ [put c.line] ++ shown "g_kept")
  | "interpolation" => let line := "println(\"{" ++ put c.form ++ "}\");"; (line, c.decls, before ++ [line])
  | "constructor" => (put c.line, c.decls, before ++ [put c.line] ++ shown "r.k")
  | "self_method" => (put c.line, c.decls ++ ["impl Tool {\n" ++ put c.line ++ "\n}"], before ++ ["int r = t.more();"] ++ shown "r")
  | "bound" => (put c.line, c.decls ++ [put c.line], before ++ ["int r = bound(t);"] ++ shown "r")
  | "pointer_parameter" => (put c.line, c.decls ++ [put c.line], before ++ ["int r = apply_call(both);"] ++ shown "r")
  | _ => let line := s!"int r = {put c.form};"; (line, c.decls, before ++ [line] ++ shown "r")

/-- 呼び出しより後に置く宣言（`main` の後には置けないので、呼び出しを含む関数を先に置く） -/
def laterCase (args : List String) (prints : Bool) : String × List String × List String :=
  let line := s!"return both_later({", ".intercalate args});"
  (line, [spot, "int call_later(Spot z) {\n" ++ line ++ "\n}", joined "int both_later"], ["Spot z = Spot{x: 1};", "int r = call_later(z);", if prints then "println(\"{r}\");" else "println(\"end\");"])

def Call.parted (c : Call) (args : List String) (prints : Bool) : String × List String × List String :=
  if c.name == "later" then laterCase args prints else c.parts args prints

def callAccepted : List ExecCase := calls.map fun c =>
  let (_, decls, body) := c.parted ["4", "\"abc\""] true
  { name := s!"accept_call_{c.name}", decls, body, expect := [.exact "43" "両方の実引数から作った値"] }

def callRefused : List ExecCase := calls.flatMap fun c =>
  (callSlips.filter fun (_, _, first, few) => !(c.free && first) && !(c.optional && few)).map fun (slip, args, _, _) =>
    -- 呼び出しを別の関数の中に書く形では、`main` の変数 `z` が見えないので、構造体のリテラルを渡す
    let args := if ["self_method", "bound", "pointer_parameter"].contains c.name then args.map fun a => if a == "z" then "Spot{x: 1}" else a else args
    -- 型パラメータの関数では、入れ替えた実引数のうち、2つ目だけが誤りになる
    let (line, decls, body) := c.parted args false
    refused s!"reject_call_{c.name}_{slip}" (if c.name == "later" then decls else spot :: decls) body line

#guard calls.map (·.name) |>.Nodup
#guard (calls.find? (·.name == "method")).map (·.parted ["4", "2"] false) == some ("int r = t.put(4, 2);", [tool, toolPut], ["Spot z = Spot{x: 1};", "Tool t;", "int r = t.put(4, 2);", "println(\"end\");"])

end CmVerify.Items.Cm.Diag01Misuse
