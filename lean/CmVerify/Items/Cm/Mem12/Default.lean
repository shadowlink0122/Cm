import CmVerify.Items.Cm.Mem12.Kinds

/-!
# CM-MEM-12 の `default` のメンバの読み書き

`docs/design/CANONICAL_SPEC.md` の6.1節は、`default` のメンバについて、`w = 20;` が `w.value = 20` と、`int x = w;` が `x = w.value` と同じだと定めている。

- `write_`: 代入する値の型と作り方ごとの、`w = 値`
- `read_`: メンバの型と宣言の形ごとの、`型 x = w`
- `convert_`: 値の型とメンバの型が違って、広げる変換が入る形
- `place_`: 構造体の置き場所ごとの読み書き
- `nested_`: `default` のメンバの型が、`default` のメンバを持つ構造体の形
- `generic_`: ジェネリック構造体の `default` のメンバ
- `whole_`: 構造体どうしの代入は、全てのメンバを写す
-/

namespace CmVerify.Items.Cm.Mem12

/-- 代入する値の作り方（名前、宣言、前に書く文、式） -/
structure Source where
  tag : String
  decls : List String := []
  setup : List String := []
  value : String

def give (k : Kind) : String := s!"{k.ty} give_{k.tag}() \{ return {k.new.1}; }"

/-- どの型でも確かめる作り方 -/
def commonSources (k : Kind) : List Source := [
  { tag := "value", value := k.new.1 }, { tag := "variable", setup := [s!"{k.ty} v = {k.new.1};"], value := "v" }, { tag := "call", decls := [give k], value := s!"give_{k.tag}()" } ]

/-- 名前の付いた型と、比べるための基本の型だけで確かめる作り方 -/
def namedSources (k : Kind) : List Source := [
  { tag := "cast", value := s!"{k.new.1} as {k.ty}" },
  { tag := "pointer", setup := [s!"{k.ty} v = {k.new.1};", s!"{k.ty}* p = &v;"], value := "*p" },
  { tag := "field", decls := [s!"struct Part_{k.tag} \{ int a; {k.ty} v; }"], setup := [s!"Part_{k.tag} h = Part_{k.tag}\{a: 3, v: {k.new.1}};"], value := "h.v" },
  { tag := "element", setup := [s!"{k.ty}[2] xs = [{k.old.1}, {k.new.1}];"], value := "xs[1]" },
  { tag := "slice", setup := [s!"{k.ty}[] xs = [{k.old.1}, {k.new.1}];"], value := "xs[1]" },
  { tag := "ternary", setup := [s!"{k.ty} v = {k.new.1};", s!"{k.ty} u = {k.old.1};", "bool c = w.before == 1;"], value := "c ? v : u" } ]

def start (k : Kind) : String := s!"{k.wrap} w = {k.make 1 k.old.1};"

def writeCase (k : Kind) (s : Source) : ExecCase :=
  { name := s!"write_{k.tag}_{s.tag}", decls := k.base ++ s.decls, body := [start k] ++ s.setup ++ [s!"w = {s.value};", k.all "w"]
    expect := [.exact k.changed s!"`w = {s.value};` の後の全てのメンバ（`default` のメンバの型は `{k.ty}`）"] }

def namedKinds : List Kind := [int, text, hue, meter, label, num]

def writeCases : List ExecCase := (plain ++ composite).flatMap (fun k => (commonSources k).map (writeCase k)) ++ namedKinds.flatMap fun k => (namedSources k).map (writeCase k)

/-- 読み出しの形（名前、文） -/
def readCases : List ExecCase :=
  (plain ++ composite).map (fun k =>
    { name := s!"read_{k.tag}_declare", decls := k.base, body := [start k, s!"w.value = {k.new.1};", s!"{k.ty} x = w;", "println(\"" ++ k.view "x" ++ "\");"], expect := [.exact k.new.2 s!"`{k.ty} x = w;`"] }) ++
  namedKinds.flatMap fun k => [
    { name := s!"read_{k.tag}_const", decls := k.base, body := [start k, s!"const {k.ty} x = w;", "println(\"" ++ k.view "x" ++ "\");"], expect := [.exact k.old.2 s!"`const {k.ty} x = w;`"] },
    { name := s!"read_{k.tag}_static", decls := k.base ++ [s!"void keep_{k.tag}({k.wrap} w) \{ static {k.ty} x = w; println(\"" ++ k.view "x" ++ "\"); }"], body := [start k, s!"keep_{k.tag}(w);", s!"w.value = {k.new.1};", s!"keep_{k.tag}(w);"]
      expect := [.exact k.old.2 s!"`static {k.ty} x = w;`", .exact k.old.2 "`static` 変数の、2回目の呼び出しの値"] } ]

/-- 広げる変換（書き込み: メンバの型、値の型、値、表示） -/
def widenings : List (String × String × String × String) := [
  ("long", "int", "-7", "-7"), ("long", "uint", "4000000000", "4000000000"), ("int", "tiny", "-7", "-7"), ("int", "utiny", "200", "200"), ("int", "short", "-300", "-300"), ("ulong", "uint", "4000000000", "4000000000"),
  ("double", "int", "-7", "-7"), ("double", "float", "1.5", "1.5"), ("float", "short", "-7", "-7") ]

def widenDecls (member : String) : List String := [s!"struct Wide_{member} \{ int before; default {member} value; int after; }"]

def convertCases : List ExecCase :=
  (widenings.flatMap fun (to, src, v, shown) => [
    { name := s!"convert_write_{to}_{src}", decls := widenDecls to, body := [s!"Wide_{to} w = Wide_{to}\{before: 1, value: 1 as {to}, after: 2};", s!"{src} v = {v} as {src};", "w = v;", "println(\"{w.before} {w.value} {w.after}\");"]
      expect := [.exact s!"1 {shown} 2" s!"`{src}` の値を、`{to}` の `default` のメンバへ書く"] },
    { name := s!"convert_read_{to}_{src}", decls := widenDecls src, body := [s!"Wide_{src} w = Wide_{src}\{before: 1, value: {v} as {src}, after: 2};", s!"{to} x = w;", "println(\"{w.before} {x} {w.after}\");"]
      expect := [.exact s!"1 {shown} 2" s!"`{src}` の `default` のメンバを、`{to}` の変数へ読む"] } ]) ++
  ([("long", "20"), ("double", "20"), ("short", "20"), ("uint", "20"), ("float", "1.5")].map fun (to, v) =>
    { name := s!"convert_literal_{to}", decls := widenDecls to, body := [s!"Wide_{to} w = Wide_{to}\{before: 1, value: 1 as {to}, after: 2};", s!"w = {v};", "println(\"{w.before} {w.value} {w.after}\");"], expect := [.exact s!"1 {v} 2" s!"リテラル `{v}` を、`{to}` の `default` のメンバへ書く"] }) ++
  [ { name := "convert_union_int", decls := num.base, body := [start text |>.replace "Wrap_string" "Wrap_union" |>.replace "make_string" "make_union", "w = 20;", num.all "w"], expect := [.exact "1 20 2 t" "`int` の値を、ユニオンの `default` のメンバへ書く"] } ]

/-- 構造体の置き場所。`target` は、構造体を指す式 -/
structure Place where
  tag : String
  decls : List String := []
  setup : List String := []
  target : String
  /-- 構造体を表示する式（`target` と違うときだけ） -/
  shown : Option String := none
  /-- `before` の値 -/
  base : Nat := 1
  /-- ほかのデータを表示する文と、その出力 -/
  around : List (String × String) := []

/-- 型の名前（構造体そのものか、`typedef` の別名）ごとの、構造体の置き場所 -/
def places (k : Kind) (ty pre : String) : List Place :=
  let o := k.old.1; let make := fun n => k.make n o
  let third := fun (f : Nat → String) => (k.all (f 0), k.same 11) :: [(k.all (f 2), k.same 31)]
  [ { tag := "local", setup := [s!"{ty} w = {make 1};"], target := "w" },
    { tag := "field", decls := [s!"struct Hold{pre}_{k.tag} \{ int a; {ty} w; int b; }"], setup := [s!"Hold{pre}_{k.tag} h = Hold{pre}_{k.tag}\{a: 7, w: {make 1}, b: 8};"], target := "h.w", around := [("println(\"{h.a} {h.b}\");", "7 8")] },
    { tag := "array", setup := [s!"{ty}[3] ws = [{make 11}, {make 21}, {make 31}];"], target := "ws[1]", base := 21, around := third fun i => s!"ws[{i}]" },
    { tag := "slice", setup := [s!"{ty}[] ws = [{make 11}, {make 21}, {make 31}];"], target := "ws[1]", base := 21, around := third fun i => s!"ws[{i}]" },
    { tag := "pointer", setup := [s!"{ty} w = {make 1};", s!"{ty}* p = &w;"], target := "*p", shown := some "w" },
    { tag := "pointer_index", setup := [s!"{ty}[3] ws = [{make 11}, {make 21}, {make 31}];", s!"{ty}* p = &ws[0];"], target := "p[1]", shown := some "ws[1]", base := 21, around := third fun i => s!"ws[{i}]" },
    { tag := "global", decls := [s!"{ty} global{pre}_{k.tag} = {k.wrap}\{before: 1, value: {o}, after: 2, tag: \"t\"};"], target := s!"global{pre}_{k.tag}" } ]

def placeCase (k : Kind) (pre : String) (extra : List String) (p : Place) : List ExecCase :=
  let name := s!"{pre}_{p.tag}_{k.tag}"
  -- 書く検査と読む検査が、同じグローバル変数を使わないように、読む方の名前を変える
  let own := fun (s : String) => s.replace "global" "kept"
  [ { name := s!"place_write_{name}", decls := k.base ++ extra ++ p.decls, body := p.setup ++ [s!"{p.target} = {k.new.1};", k.all (p.shown.getD p.target)] ++ p.around.map (·.1)
      expect := .exact (k.changed p.base) s!"`{p.target} = 値` の後の構造体" :: p.around.map fun (_, s) => .exact s "書いていないデータ" },
    { name := s!"place_read_{name}", decls := k.base ++ extra ++ p.decls.map own, body := p.setup ++ [s!"{k.ty} x = {own p.target};", "println(\"" ++ k.view "x" ++ "\");"], expect := [.exact k.old.2 s!"`{k.ty} x = {own p.target};`"] } ]

/-- 関数の仮引数、`self`、`static` 変数、ループ、`if`、ラムダの中での読み書き -/
def bodyCases (k : Kind) : List ExecCase :=
  let n := k.new.1; let w := k.wrap; let t := k.tag; let show1 := "println(\"" ++ k.view "x" ++ "\");"
  let case := fun (tag : String) (decls body : List String) (lines : List Line) => ({ name := s!"place_{tag}_{t}", decls := k.base ++ decls, body, expect := lines } : ExecCase)
  [ case "write_parameter" [s!"void into_parameter_{t}({w} w) \{ w = {n}; {k.all "w"} }"] [start k, s!"into_parameter_{t}(w);", k.all "w"] [.exact k.changed "仮引数へ書いた値", .exact k.same "呼び出し側の構造体"],
    case "read_parameter" [s!"{k.ty} from_parameter_{t}({w} w) \{ {k.ty} x = w; return x; }"] [start k, s!"{k.ty} x = from_parameter_{t}(w);", show1] [.exact k.old.2 "仮引数から読んだ値"],
    case "write_self_field" [s!"struct Owner_{t} \{ int id; {w} w; }", s!"impl Owner_{t} \{ void put() \{ self.w = {n}; } {k.ty} get() \{ {k.ty} x = self.w; return x; } }"] [s!"Owner_{t} o = Owner_{t}\{id: 9, w: {k.make 1 k.old.1}};", "o.put();", k.all "o.w", "println(\"{o.id}\");", s!"{k.ty} x = o.get();", show1]
      [.exact k.changed "メソッドの中で書いた値", .exact "9" "書いていないフィールド", .exact k.new.2 "メソッドの中で読んだ値"],
    case "write_self" [s!"impl {w} \{ void put_self() \{ self = {n}; } {k.ty} get_self() \{ {k.ty} x = self; return x; } }"] [start k, "w.put_self();", k.all "w", s!"{k.ty} x = w.get_self();", show1] [.exact k.changed "`self = 値` の後の構造体", .exact k.new.2 s!"`{k.ty} x = self;`"],
    case "write_static" [s!"void into_static_{t}({k.ty} v) \{ static {w} s = {k.make 1 k.old.1}; {k.all "s"} s = v; }"] [s!"into_static_{t}({n});", s!"into_static_{t}({n});"] [.exact k.same "`static` 変数の初めの値", .exact k.changed "`static` 変数へ書いた値"],
    case "write_loop" [] [s!"{k.ty}[3] xs = [{k.old.1}, {k.old.1}, {n}];", start k, "for (int i = 0; i < 3; i++) { w = xs[i]; }", k.all "w"] [.exact k.changed "ループの中で書いた値"],
    case "write_branch" [] [start k, s!"if (w.before == 1) \{ w = {n}; } else \{ w.before = 9; }", k.all "w"] [.exact k.changed "`if` の中で書いた値"],
    case "write_lambda" [] [s!"auto f = (int n) => \{ {w} w = {w}\{before: 1, value: {k.old.1}, after: 2, tag: \"t\"}; w = {n}; {k.all "w"} return n; };", "println(\"{f(3)}\");"] [.exact k.changed "ラムダの中で書いた値", .exact "3" "ラムダの戻り値"],
    case "read_call" [] [s!"{k.ty} x = {k.make 1 n};", show1] [.exact k.new.2 "関数の戻り値から読んだ値"],
    case "read_ternary" [] [start k, s!"{w} u = {k.make 3 n};", "bool c = w.before == 2;", s!"{k.ty} x = c ? w : u;", show1] [.exact k.new.2 "三項演算子で選んだ構造体から読んだ値"],
    case "read_unwrap" [] [s!"Option<{w}> o = Option::Some({k.make 1 n});", s!"{k.ty} x = o.unwrap();", show1] [.exact k.new.2 "`unwrap()` の結果から読んだ値"],
    case "read_global_initializer" [s!"{w} origin_{t} = {w}\{before: 1, value: {k.old.1}, after: 2, tag: \"t\"};", s!"{k.ty} copied_{t} = origin_{t};"] ["println(\"" ++ k.view s!"copied_{t}" ++ "\");"] [.exact k.old.2 "グローバル変数の初期化子で読んだ値"] ]

/-- 構造体の別名（`typedef Other = Wrap;`）を通した読み書き -/
def aliasDecls (k : Kind) : List String := [s!"typedef Other_{k.tag} = {k.wrap};"]

def aliasCases (k : Kind) : List ExecCase :=
  let a := s!"Other_{k.tag}"
  (places k a "Other").flatMap (placeCase k "alias" (aliasDecls k)) ++ [
    { name := s!"place_read_alias_call_{k.tag}", decls := k.base ++ aliasDecls k ++ [s!"{a} make_other_{k.tag}() \{ return {k.make 1 k.new.1}; }"], body := [s!"{k.ty} x = make_other_{k.tag}();", "println(\"" ++ k.view "x" ++ "\");"], expect := [.exact k.new.2 "別名を返す関数の結果から読んだ値"] },
    { name := s!"place_read_alias_cast_{k.tag}", decls := k.base ++ aliasDecls k, body := [start k, s!"{k.ty} x = w as {a};", "println(\"" ++ k.view "x" ++ "\");"], expect := [.exact k.old.2 "別名への `as` の結果から読んだ値"] } ]

def placeCases : List ExecCase := [int, text].flatMap fun k => (places k k.wrap "").flatMap (placeCase k "plain" []) ++ bodyCases k ++ aliasCases k

/-- `default` のメンバの型が、`default` のメンバを持つ構造体 -/
def nestedDecls : List String := ["struct Inner { int pad; default int v; }", "struct Outer { int before; default Inner inner; string tag; }", "Outer make_outer() { return Outer{before: 1, inner: Inner{pad: 2, v: 5}, tag: \"t\"}; }"]

def nestedShow : String := "println(\"{o.before} {o.inner.pad} {o.inner.v} {o.tag}\");"

def nestedCases : List ExecCase := [
  { name := "nested_member_write", decls := nestedDecls, body := ["Outer o = make_outer();", "o.inner = 20;", nestedShow], expect := [.exact "1 2 20 t" "`o.inner = 20;`"] },
  { name := "nested_member_read", decls := nestedDecls, body := ["Outer o = make_outer();", "int x = o.inner;", "println(\"{x}\");"], expect := [.exact "5" "`int x = o.inner;`"] },
  { name := "nested_struct_write", decls := nestedDecls, body := ["Outer o = make_outer();", "Inner i = Inner{pad: 8, v: 9};", "o = i;", nestedShow], expect := [.exact "1 8 9 t" "`Inner` の値の代入"] },
  { name := "nested_struct_read", decls := nestedDecls, body := ["Outer o = make_outer();", "Inner i = o;", "println(\"{i.pad} {i.v}\");"], expect := [.exact "2 5" "`Inner i = o;`"] } ]

def genericCases : List ExecCase :=
  [("int", "5", "20", "5", "20"), ("string", "\"old\"", "\"new\"", "old", "new"), ("double", "1.5", "2.25", "1.5", "2.25")].flatMap fun (ty, old, new, oldText, newText) =>
    let decls := ["struct Cell<T> { int before; default T value; string tag; }"]
    let first := s!"Cell<{ty}> c = Cell<{ty}>\{before: 1, value: {old}, tag: \"t\"};"
    [ { name := s!"generic_write_{ty}", decls, body := [first, s!"c = {new};", "println(\"{c.before} {c.value} {c.tag}\");"], expect := [.exact s!"1 {newText} t" s!"`Cell<{ty}>` への代入"] },
      { name := s!"generic_read_{ty}", decls, body := [first, s!"{ty} x = c;", "println(\"{x}\");"], expect := [.exact oldText s!"`{ty} x = c;`"] } ]

def wholeCases : List ExecCase := [int, text].flatMap fun k => [
  { name := s!"whole_copy_{k.tag}", decls := k.base, body := [start k, s!"{k.wrap} v = {k.make 11 k.new.1};", "w = v;", k.all "w", s!"v = {k.old.1};", k.all "w", k.all "v"]
    expect := [.exact (k.changed 11) "構造体どうしの代入の後", .exact (k.changed 11) "代入の元へ書いた後の、代入の先", .exact (k.same 11) "代入の元"] },
  { name := s!"whole_declare_{k.tag}", decls := k.base, body := [s!"{k.wrap} v = {k.make 11 k.new.1};", s!"{k.wrap} w = v;", s!"v = {k.old.1};", k.all "w", k.all "v"], expect := [.exact (k.changed 11) "構造体で初期化した変数", .exact (k.same 11) "元の変数"] },
  { name := s!"whole_chain_{k.tag}", decls := k.base, body := [start k, s!"{k.ty} v = {k.old.1};", s!"w = v = {k.new.1};", k.all "w", "println(\"" ++ k.view "v" ++ "\");"], expect := [.exact k.changed "`w = v = 値;` の後の構造体", .exact k.new.2 "`w = v = 値;` の後の変数"] } ]

def defaultCases : List ExecCase := writeCases ++ readCases ++ convertCases ++ placeCases ++ nestedCases ++ genericCases ++ wholeCases

end CmVerify.Items.Cm.Mem12
