import CmVerify.Items.Cm.Call10.Base

/-!
# CM-CALL-10: 2つのファイルに、同じ名前の宣言がある検査

モジュールの中の名前はモジュールの宣言を、取り込む側の名前は取り込む側の宣言を指すことを、宣言の種類と取り込み方の組で確かめる。
2つの宣言は、中身を違うものにして、取り違えると出力が変わるようにする。

- `same_` — 関数、マクロ、グローバル変数。公開していなければ、必ず別のものになる
- `undecided_same_` — 定数と型。公開していなくても取り込む側から参照できると文書が定めているので、名前の重なりをコンパイルエラーにしてもよい（受理するなら、別のものにする）

公開した宣言の検査（`_exported`）は、取り込む側が、その名前を選んでいないか、別名を付けて取り込む形だけにする。
-/

namespace CmVerify.Items.Cm.Call10

open CmVerify.Gen

/-- 宣言の種類（`inside` と `reader` はモジュールの宣言と関数の本体、`outside`、`setup`、`text` はもう片方の宣言、文、出力する文字列の中身） -/
structure Kind where
  name : String
  inside : List String
  reader : String
  outside : List String
  setup : List String := []
  text : String
  /-- モジュールの関数の値と、もう片方の宣言から求めた値 -/
  want : String × String

/-- 公開していなければ、必ず別のものになる宣言 -/
def separate : List Kind := [
  { name := "function", inside := ["int same(int n) { return n + 10; }"], reader := "return same(1);", outside := ["int same(int n) { return n + 20; }"], text := "{same(1)}", want := ("11", "21") },
  { name := "function_type", inside := ["int same(int n) { return n + 10; }"], reader := "return same(1);", outside := ["string same(string s) { return s + \"!\"; }"]
    setup := ["string own = same(\"a\");"], text := "{own}", want := ("11", "a!") },
  { name := "generic", inside := ["<T> int same(T v) { return 10; }"], reader := "return same(1);", outside := ["<T> int same(T v) { return 20; }"], setup := ["int own = same(1);"], text := "{own}", want := ("10", "20") },
  { name := "macro", inside := ["macro int same = 10;"], reader := "return same + 1;", outside := ["macro int same = 20;"], text := "{same}", want := ("11", "20") },
  { name := "variable", inside := ["int same = 10;"], reader := "same = same + 1; return same;", outside := ["int same = 20;"], setup := ["same = same + 5;"], text := "{same}", want := ("11", "25") },
  { name := "variable_type", inside := ["int[3] same = [1, 2, 3];"], reader := "return same[2];", outside := ["string same = \"own\";"], text := "{same}", want := ("3", "own") } ]

/-- 名前の重なりを、コンパイルエラーにしてもよい宣言 -/
def shared : List Kind := [
  { name := "constant", inside := ["const int same = 10;"], reader := "return same + 1;", outside := ["const int same = 20;"], text := "{same}", want := ("11", "20") },
  { name := "constant_type", inside := ["const long same = 5000000000;"], reader := "return (same / 1000000000) as int;", outside := ["const int same = 20;"], text := "{same}", want := ("5", "20") },
  { name := "struct", inside := ["struct Same { int a; int b; }"], reader := "Same s = Same{a: 1, b: 10}; return s.b;", outside := ["struct Same { long z; int b; }"]
    setup := ["Same s = Same{z: 5, b: 20};"], text := "{s.z} {s.b}", want := ("10", "5 20") },
  { name := "struct_order", inside := ["struct Same { int a; int b; }"], reader := "Same s = Same{a: 1, b: 10}; return s.b;", outside := ["struct Same { int b; int a; }"]
    setup := ["Same s = Same{b: 20, a: 5};"], text := "{s.a} {s.b}", want := ("10", "5 20") },
  { name := "struct_generic", inside := ["struct Same<T> { T a; int b; }"], reader := "Same<int> s = Same<int>{a: 1, b: 10}; return s.b;", outside := ["struct Same<T> { int z; T a; }"]
    setup := ["Same<int> s = Same<int>{z: 5, a: 20};"], text := "{s.z} {s.a}", want := ("10", "5 20") },
  { name := "method", inside := ["struct Same { int a; }", "impl Same { int get() { return self.a + 10; } }"], reader := "Same s = Same{a: 1}; return s.get();"
    outside := ["struct Same { int a; }", "impl Same { int get() { return self.a + 20; } }"], setup := ["Same s = Same{a: 1};"], text := "{s.get()}", want := ("11", "21") },
  { name := "enum", inside := ["enum Same { X = 10, Y = 11 }"], reader := "return Same::X as int;", outside := ["enum Same { Y = 19, X = 20 }"], setup := ["int own = Same::X as int;"], text := "{own}", want := ("10", "20") },
  { name := "enum_member", inside := ["enum Same { X = 10 }"], reader := "return Same::X as int;", outside := ["enum Same { Z = 20 }"], setup := ["int own = Same::Z as int;"], text := "{own}", want := ("10", "20") },
  { name := "enum_payload", inside := ["enum Same { None, Some(int) }"], reader := "Same s = Same::Some(10); match (s) { Same::Some(n) => { return n; }, _ => { return -1; }, } return -2;", outside := ["enum Same { Some(int), None }"]
    setup := ["Same s = Same::Some(20);", "int own = 0;", "match (s) { Same::Some(n) => { own = n; }, _ => { own = -1; }, }"], text := "{own}", want := ("10", "20") },
  { name := "typedef", inside := ["typedef Same = long;"], reader := "Same s = 5000000000; return (s / 1000000000) as int;", outside := ["typedef Same = int;"], setup := ["Same s = 20;"], text := "{s}", want := ("5", "20") },
  { name := "union", inside := ["typedef Same = int | string;"], reader := "Same s = 10; return s is int ? s as int : -1;", outside := ["typedef Same = string | int;"]
    setup := ["Same s = 20;", "int own = s is int ? s as int : -1;"], text := "{own}", want := ("10", "20") },
  { name := "interface", inside := ["interface Same { int get(); }", "struct Inner { int a; }", "impl Inner for Same { int get() { return self.a; } }", "int ask_inner(Same s) { return s.get(); }"]
    reader := "Inner i = Inner{a: 10}; return ask_inner(i);"
    outside := ["interface Same { int put(int n); }", "struct Outer { int a; }", "impl Outer for Same { int put(int n) { return self.a + n; } }", "int ask_outer(Same s) { return s.put(1); }"]
    setup := ["Outer i = Outer{a: 19};"], text := "{ask_outer(i)}", want := ("10", "20") } ]

/-- 取り込みの書き方（`import` の右側と、関数の名前の前に付ける修飾） -/
def forms : List (String × (String → String → String) × (String → String)) := [
  ("star", fun file _ => s!"./{file}::*", fun _ => ""),
  ("select", fun file name => s!"./{file}::\{{name}}", fun _ => ""),
  ("alias", fun file _ => s!"./{file} as {file}_m", fun file => s!"{file}_m::") ]

/-- 名前 `Same` か `same` を宣言する行だけに `export` を付ける -/
def exposed (decls : List String) : List String := decls.map fun d => if (d.splitOn "{").head!.toLower.splitOn "same" |>.length |> (· > 1) then exported d else d

/-- 種類と、置き方の組の検査 -/
def sameCase (undecided : Bool) (k : Kind) (tag : String) (files : List (String × List String)) (imports decls body : List String) (expect : String) : Program :=
  { name := s!"{if undecided then "undecided_" else ""}same_{k.name}_{tag}", files, imports, decls, body, expect := [expect]
    ending := if undecided then .rejectOr ["error: "] else .normal }

/-- モジュールの宣言と、取り込む側の宣言 -/
def callerCases (undecided : Bool) (k : Kind) : List Program :=
  let expect := s!"{k.want.1} {k.want.2}"
  let left := fun (decls : List String) => ("left", decls ++ [s!"export int from_left() \{ {k.reader} }"])
  let body := fun (call : String) => [s!"int a = {call};"] ++ k.setup ++ [say ("{a} " ++ k.text)]
  -- 公開していない宣言
  forms.map (fun (tag, form, pre) => sameCase undecided k tag [left k.inside] [form "left" "from_left"] k.outside (body (pre "left" ++ "from_left()")) expect) ++
  -- 公開した宣言（取り込む側は、その名前を選んでいない）
  (forms.drop 1).map (fun (tag, form, pre) => sameCase undecided k (tag ++ "_exported") [left (exposed k.inside)] [form "left" "from_left"] k.outside (body (pre "left" ++ "from_left()")) expect) ++
  -- 直接には取り込まないモジュールの宣言
  [sameCase undecided k "indirect" [left (exposed k.inside), ("middle", ["import ./left::{from_left};", "export int from_middle() { return from_left(); }"])] ["./middle::{from_middle}"] k.outside (body "from_middle()") expect]

/-- 2つのモジュールの宣言（取り込む側は、どちらの名前も使わない） -/
def pairCases (undecided : Bool) (k : Kind) : List Program :=
  let files := [("left", k.inside ++ [s!"export int from_left() \{ {k.reader} }"]),
    ("right", k.outside ++ [s!"export string from_right() \{ {" ".intercalate k.setup} return \"{k.text}\"; }"])]
  (forms.drop 1).map fun (tag, form, pre) =>
    sameCase undecided k ("pair_" ++ tag) files [form "left" "from_left", form "right" "from_right"] []
      [s!"int a = {pre "left"}from_left();", s!"string b = {pre "right"}from_right();", say "{a} {b}"] s!"{k.want.1} {k.want.2}"

def sameCases : List Program :=
  separate.flatMap (fun k => callerCases false k ++ pairCases false k) ++ shared.flatMap fun k => callerCases true k ++ pairCases true k

-- 2つの値は違う（取り違えると、出力が変わる）
#guard (separate ++ shared).all fun k => k.want.1 != k.want.2
#guard (dedup ((separate ++ shared).map (·.name))).length == (separate ++ shared).length
-- `export` は、名前の重なる宣言だけに付く
#guard exposed ["struct Inner { int a; }", "interface Same { int get(); }", "impl Same { int get() { return 1; } }", "macro int same = 10;"] ==
  ["struct Inner { int a; }", "export interface Same { int get(); }", "impl Same { int get() { return 1; } }", "macro int same = 10;"]

end CmVerify.Items.Cm.Call10
