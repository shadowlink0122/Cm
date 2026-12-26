import CmVerify.Items.Cm.Call09.Base

/-!
# CM-CALL-09 の、構造体を宣言する場所と、使い方の検査

- `struct_` — 名前空間の中と、構造体やenumの中に宣言した構造体を、リテラル、引数、フィールド、配列、ジェネリクスの型引数などの場所で使う
- `member_` — その構造体に、メソッド、静的メソッド、コンストラクタ、デストラクタ、演算子、インターフェースの実装を付けて使う

トップレベルに宣言した同じ構造体と同じ結果になることを、フィールドの値と、隣に置いた値で確かめる。
使う側は、外から完全に修飾した名前で書く形（名前の末尾が `_in` でないもの）と、同じ名前空間の中で修飾しない名前で書く形（`_in`）の両方にする。
-/

namespace CmVerify.Items.Cm.Call09

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Scope

/-! ## 構造体の形と値 -/

/-- 構造体の形（16バイトの `two` と、`string` を持つ32バイトの `four`） -/
inductive Shape where
  | two | four
  deriving BEq, Repr, Inhabited

namespace Shape

/-- フィールドの宣言 -/
def fields : Shape → List String
  | .two => ["int a;", "long b;"]
  | .four => ["tiny p;", "long a;", "string s;", "int b;"]

/-- 型の宣言 -/
def decl (s : Shape) (name : String) : String := s!"struct {name} \{ {" ".intercalate s.fields} }"

/-- 番号 `k` の値の、フィールドの値（名前、リテラル、出力） -/
def values (s : Shape) (k : Nat) : List (String × String × String) :=
  let num := fun (n : String) (v : Int) => (n, toString v, toString v)
  match s with
  | .two => [num "a" (-10 - (k : Int)), num "b" (5000000000 + k)]
  | .four => [num "p" (-3), num "a" (-6000000000 - (k : Int)), ("s", s!"\"text{k}\"", s!"text{k}"), num "b" (70000 + k)]

/-- 型の名前を付けない構造体リテラル -/
def bare (s : Shape) (k : Nat) : String := "{" ++ ", ".intercalate ((s.values k).map fun (n, l, _) => s!"{n}: {l}") ++ "}"

/-- 式 `v` の全てのフィールドの補間 -/
def view (s : Shape) (v : String) : String := " ".intercalate ((s.values 0).map fun (n, _, _) => hole s!"{v}.{n}")

/-- `view` の出力 -/
def shown (s : Shape) (k : Nat) : String := " ".intercalate ((s.values k).map (·.2.2))

/-- 式 `v` の最後のフィールド（`b`）を `1` 増やす文 -/
def bump (v : String) : String := s!"{v}.b = {v}.b + 1;"

/-- `bump` の後の出力 -/
def bumped (s : Shape) (k : Nat) : String :=
  " ".intercalate ((s.values k).map fun (n, _, t) => if n == "b" then ((s.values (k + 1)).find? (·.1 == "b")).elim "" (·.2.2) else t)

/-- 大きさとアライメント（最も大きいフィールドのアライメントに揃えて並べる） -/
def layout : Shape → Nat × Nat
  | .two => (16, 8)
  | .four => (32, 8)

end Shape

/-! ## 使い方 -/

/-- 使い方（`q` は型の書き方、`i` は名前の末尾、`k` は値の番号） -/
structure Use where
  name : String
  parts : (q i : String) → Shape → (k : Nat) → Parts

/-- 値を作る関数（`n` が大きいときに自分を呼ぶ枝を持つので、インライン展開されない） -/
def makeDecl (q i : String) (s : Shape) (k : Nat) : String :=
  block s!"{q} make{i}(int n)" ["if (n > 99) { return make" ++ i ++ "(n - 100); }", s!"if (n == 1) \{ return {q}{s.bare (k + 1)}; }", s!"return {q}{s.bare k};"]

/-- 前後に値を置いたフィールドを持つ構造体 -/
def holdDecl (ty i : String) : String := s!"struct Hold{i} \{ int before; {ty} x; int after; }"

def uses : List Use := [
  { name := "literal", parts := fun q _ s k => { body := [s!"{q} x = {q}{s.bare k};", say (s.view "x")], out := [s.shown k] } },
  { name := "implicit", parts := fun q _ s k => { body := [s!"{q} x = {s.bare k};", say (s.view "x")], out := [s.shown k] } },
  { name := "fields", parts := fun q _ s k => { body := [s!"{q} x;"] ++ (s.values k).map (fun (n, l, _) => s!"x.{n} = {l};") ++ [say (s.view "x")], out := [s.shown k] } },
  { name := "copy", parts := fun q _ s k => { body := [s!"{q} x = {q}{s.bare k};", s!"{q} y = x;", Shape.bump "y", say (s.view "x"), say (s.view "y")], out := [s.shown k, s.bumped k] } },
  { name := "pass", parts := fun q i s k =>
    { helpers := [makeDecl q i s k, block s!"void take{i}(int before, {q} x, int after)" [say ("{before} " ++ s.view "x" ++ " {after}"), Shape.bump "x", say (s.view "x")]]
      body := [s!"{q} v = make{i}(1);", s!"take{i}(8, v, 9);", say (s.view "v")], out := [s!"8 {s.shown (k + 1)} 9", s.bumped (k + 1), s.shown (k + 1)] } },
  { name := "field", parts := fun q i s k =>
    { helpers := [holdDecl q i]
      body := [s!"Hold{i} h = Hold{i}\{before: 8, x: {q}{s.bare k}, after: 9};", say ("{h.before} " ++ s.view "h.x" ++ " {h.after}"), s!"h.x = {q}{s.bare (k + 3)};", Shape.bump "h.x", say ("{h.before} " ++ s.view "h.x" ++ " {h.after}")]
      out := [s!"8 {s.shown k} 9", s!"8 {s.bumped (k + 3)} 9"] } },
  { name := "array", parts := fun q i s k =>
    { helpers := [holdDecl (q ++ "[3]") i]
      body := [s!"Hold{i} h = Hold{i}\{before: 8, x: [{q}{s.bare k}, {q}{s.bare (k + 1)}, {q}{s.bare (k + 2)}], after: 9};", Shape.bump "h.x[1]", say (s.view "h.x[0]"), say (s.view "h.x[1]"), say (s.view "h.x[2]" ++ " {h.after}")]
      out := [s.shown k, s.bumped (k + 1), s!"{s.shown (k + 2)} 9"] } },
  { name := "local_array", parts := fun q _ s k =>
    { body := [s!"{q}[2] xs = [{q}{s.bare k}, {q}{s.bare (k + 1)}];", Shape.bump "xs[0]", say (s.view "xs[0]"), say (s.view "xs[1]")], out := [s.bumped k, s.shown (k + 1)] } },
  { name := "slice", parts := fun q i s k =>
    { helpers := [holdDecl (q ++ "[]") i]
      body := [s!"Hold{i} h = Hold{i}\{before: 8, x: [], after: 9};", s!"h.x.push({q}{s.bare k});", s!"h.x.push({q}{s.bare (k + 1)});", Shape.bump "h.x[1]", say ("{h.x.len()} " ++ s.view "h.x[0]"), say (s.view "h.x[1]" ++ " {h.after}")]
      out := [s!"2 {s.shown k}", s!"{s.bumped (k + 1)} 9"] } },
  { name := "pointer", parts := fun q i s k =>
    { helpers := [block s!"void edit{i}({q}* p)" ["p->b = p->b + 1;"]]
      body := [s!"{q} x = {q}{s.bare k};", s!"edit{i}(&x);", say (s.view "x")], out := [s.bumped k] } },
  { name := "local_pointer", parts := fun q _ s k => { body := [s!"{q} x = {q}{s.bare k};", s!"{q}* p = &x;", "p->b = p->b + 1;", say (s.view "x")], out := [s.bumped k] } },
  { name := "option", parts := fun q _ s k =>
    { body := [s!"Option<{q}> o = Option::Some({q}{s.bare k});", block "match (o)" ["Option::Some(v) => { " ++ say (s.view "v") ++ " }", "Option::None => { println(\"none\"); }"]], out := [s.shown k] } },
  { name := "generic", parts := fun q i s k =>
    { helpers := [s!"struct Cell{i}<T> \{ int before; T v; int after; }"]
      body := [s!"Cell{i}<{q}> c = \{before: 8, v: {q}{s.bare k}, after: 9};", s!"{q} x = c.v;", say ("{c.before} " ++ s.view "x" ++ " {c.after}")], out := [s!"8 {s.shown k} 9"] } },
  { name := "sizeof", parts := fun q _ s _ => { body := [s!"int size = __sizeof__({q}) as int;", s!"int align = __alignof__({q}) as int;", say "{size} {align}"], out := [s!"{s.layout.1} {s.layout.2}"] } },
  { name := "global", parts := fun q i s k => { helpers := [s!"{q} g_x{i} = {q}{s.bare k};"], body := [say (s.view s!"g_x{i}"), Shape.bump s!"g_x{i}", say (s.view s!"g_x{i}")], out := [s.shown k, s.bumped k] } },
  { name := "for_in", parts := fun q i s k =>
    { helpers := [holdDecl (q ++ "[2]") i], body := [s!"Hold{i} h = Hold{i}\{before: 8, x: [{q}{s.bare k}, {q}{s.bare (k + 1)}], after: 9};", "for (" ++ q ++ " x in h.x) { " ++ say (s.view "x") ++ " }"], out := [s.shown k, s.shown (k + 1)] } },
  { name := "payload", parts := fun q i s k =>
    { helpers := [s!"enum Slot{i} \{ Void, Full({q}) }"], body := [s!"Slot{i} e = Slot{i}::Full({q}{s.bare k});", block "match (e)" [s!"Slot{i}::Full(v) => \{ " ++ say (s.view "v") ++ " }", s!"Slot{i}::Void => \{ println(\"void\"); }"]], out := [s.shown k] } },
  { name := "ternary", parts := fun q i s k => { helpers := [makeDecl q i s k], body := ["int n = 1;", s!"{q} x = n > 0 ? make{i}(1) : make{i}(0);", say (s.view "x")], out := [s.shown (k + 1)] } },
  { name := "inferred", parts := fun q i s k => { helpers := [makeDecl q i s k], body := [s!"auto x = make{i}(0);", Shape.bump "x", say (s.view "x")], out := [s.bumped k] } },
  { name := "lambda", parts := fun q _ s k =>
    { body := [s!"{q} x = {q}{s.bare k};", s!"long*({q}*) f = ({q}* p) => \{ return (p->b as long) * 2; };", "long r = f(&x);", say "{r}"], out := [((s.values k).find? (·.1 == "b")).elim "" fun (_, l, _) => toString (l.toInt! * 2)] } }]

/-- 名前空間の中の、別の型の中に宣言した構造体を、同じ名前空間の中から使うときに確かめる使い方 -/
def fewUses : List String := ["literal", "pass", "field", "pointer", "generic", "sizeof"]

/-- 型の名前が文の先頭か `for` の見出しに来る使い方（構文の検査なので、場所の種類ごとに1つだけ確かめる） -/
def headUses : List String := ["local_array", "local_pointer", "for_in"]

/-! ## メソッドなど -/

/-- 型に付けるものと、使い方（`rel` は `impl` を書く場所での型の名前、`q` は使う側での名前、`near` は同じ名前空間に置いた別の宣言の、使う側での名前） -/
structure Member where
  name : String
  /-- 型と同じ名前空間に置く宣言 -/
  impls : (rel i : String) → Shape → List String
  /-- 型の宣言の後ろに付けるもの（`with Eq` など） -/
  with' : String := ""
  parts : (q i : String) → (near : String → String) → Shape → (k : Nat) → Parts

/-- `string` のフィールドを使わずに、2つの整数のフィールドから作る値 -/
def total (s : Shape) (k : Nat) (n : Int) : String :=
  let get := fun (f : String) => ((s.values k).find? (·.1 == f)).elim 0 fun (_, l, _) => l.toInt!
  toString (get "a" * 3 + get "b" + n)

def members : List Member := [
  -- 書き込みの結果も出力するのは、`self` の読みが初期化していない値になっても、必ず期待と違う行になるようにするため
  { name := "method", impls := fun rel _ _ => [block s!"impl {rel}" [block "long total(int n)" ["if (n > 99) { return self.total(n - 100); }", "long r = (self.a as long) * 3 + (self.b as long) + (n as long);", "self.a = 100;", "return r;"]]]
    parts := fun q _ _ s k => { body := [s!"{q} x = {q}{s.bare k};", "long r = x.total(4);", say "{r} {x.a as int}"], out := [total s k 4 ++ " 100"] } },
  { name := "mutate", impls := fun rel _ _ => [block s!"impl {rel}" [block "void grow()" [Shape.bump "self"]]]
    parts := fun q _ _ s k => { body := [s!"{q} x = {q}{s.bare k};", "x.grow();", say (s.view "x")], out := [s.bumped k] } },
  { name := "static", impls := fun rel _ s => [block s!"impl {rel}" [block s!"static {rel} preset(int n)" ["if (n > 99) { return " ++ rel ++ "::preset(n - 100); }", s!"return {rel}{s.bare 41};"], block "static int limit()" ["return 77;"]]]
    parts := fun q _ _ s _ => { body := [s!"{q} x = {q}::preset(1);", s!"int n = {q}::limit();", say (s.view "x" ++ " {n}")], out := [s.shown 41 ++ " 77"] } },
  { name := "constructor", impls := fun rel _ s => [block s!"impl {rel}" [block "self(int n)" ((s.values 42).map (fun (n, l, _) => s!"self.{n} = {l};") ++ ["self.b = self.b + 1;", "if (n == 3) { self.b = self.b + 0; }"])]]
    parts := fun q _ _ s _ => { body := [s!"{q} x(3);", say (s.view "x")], out := [s.bumped 42] } },
  { name := "destructor", impls := fun rel i _ => [s!"void note{i}(long n) \{ println(\"drop \{n}\"); }", block s!"impl {rel}" [block "~self()" [s!"note{i}(self.b as long);"]]]
    parts := fun q _ _ s k => { body := [s!"{q} x = {q}{s.bare k};", "println(\"end\");"], out := ["end", "drop " ++ ((s.values k).find? (·.1 == "b")).elim "" (·.2.2)] } },
  { name := "operator", impls := fun rel _ s => [block s!"impl {rel}" [block s!"operator {rel} +({rel} o)" [s!"{rel} r = {rel}{s.bare 0};", "r.b = self.b + o.b;", "return r;"]]]
    parts := fun q _ _ s k => { body := [s!"{q} x = {q}{s.bare k};", s!"{q} y = {q}{s.bare (k + 1)};", s!"{q} z = x + y;", say "{z.b}"], out := [((s.values k).find? (·.1 == "b")).elim "" fun (_, l, _) => toString (l.toInt! * 2 + 1)] } },
  { name := "interface", impls := fun rel i _ => [block s!"interface Sized{i}" ["long total(int n);"], block s!"impl {rel} for Sized{i}" [block "long total(int n)" ["return (self.a as long) * 3 + (self.b as long) + (n as long);"]]]
    parts := fun q i near s k =>
      { helpers := [], body := [s!"{q} x = {q}{s.bare k};", s!"{near s!"Sized{i}"} v = x;", "long r = v.total(4);", say "{r}"], out := [total s k 4] } },
  { name := "equal", impls := fun _ _ _ => [], with' := " with Eq"
    parts := fun q _ _ s k => { body := [s!"{q} x = {q}{s.bare k};", s!"{q} y = {q}{s.bare k};", s!"{q} z = {q}{s.bare (k + 1)};", "bool same = x == y;", "bool other = x == z;", "bool differs = x != z;", say "{same} {other} {differs}"], out := ["true false true"] } },
  { name := "clone", impls := fun _ _ _ => [], with' := " with Clone"
    parts := fun q _ _ s k => { body := [s!"{q} x = {q}{s.bare k};", s!"{q} y = x.clone();", Shape.bump "y", say (s.view "x"), say (s.view "y")], out := [s.shown k, s.bumped k] } }]

/-! ## 場所との掛け合わせ -/

def siteSpace : Site := { tag := "space", spaces := 1 }
def siteSpaceIn : Site := { tag := "space_in", spaces := 1, inside := true }
def siteDeep : Site := { tag := "deep", spaces := 2 }
def siteDeepIn : Site := { tag := "deep_in", spaces := 2, inside := true }
def siteStruct : Site := { tag := "struct", shells := [.struct] }
def siteEnum : Site := { tag := "enum", shells := [.enum] }
def siteTwice : Site := { tag := "twice", shells := [.struct, .struct] }
def siteBoth : Site := { tag := "both", spaces := 1, shells := [.struct] }
def siteBothIn : Site := { tag := "both_in", spaces := 1, shells := [.struct], inside := true }

/-- 名前の末尾（種類ごとの文字と、番号） -/
def idOf (mark : String) (n : Nat) : String := "_" ++ mark ++ (if n < 10 then "0" else "") ++ toString n

/-- 構造体の検査 -/
def structCase (site : Site) (n : Nat) (u : Use) (mark : String) : ExecCase :=
  let i := idOf mark n
  let shape := if n % 2 == 0 then Shape.two else .four
  let name := s!"Item{i}"
  siteCase site s!"struct_{u.name}" i (shape.decl name) [] (u.parts (Path.text (site.written i name)) i shape (n + 1))

/-- メソッドなどの検査 -/
def memberCase (site : Site) (n : Nat) (m : Member) (mark : String) : ExecCase :=
  let i := idOf mark n
  let shape := if m.name == "clone" || n % 2 == 0 then Shape.two else .four
  let name := s!"Item{i}"
  let rel := Path.text (site.shellNames i ++ [name])
  siteCase site s!"member_{m.name}" i ((shape.decl name).replace " { " (m.with' ++ " { ")) (m.impls rel i shape) (m.parts (Path.text (site.written i name)) i (fun o => Path.text ((if site.inside then [] else site.spaceNames i) ++ [o])) shape (n + 1))

/-- 場所と、名前の末尾に使う文字 -/
def structSites : List (Site × String) := [(siteSpace, "a"), (siteSpaceIn, "b"), (siteDeep, "c"), (siteDeepIn, "d"), (siteStruct, "e"), (siteEnum, "f"), (siteTwice, "g"), (siteBoth, "h"), (siteBothIn, "i")]

def structCases : List ExecCase := structSites.flatMap fun (s, mark) => (List.range uses.length).filterMap fun (n : Nat) => (uses[n]?).bind fun u =>
  if s.inside && !s.shells.isEmpty && !fewUses.contains u.name || ["deep", "enum", "twice"].contains s.tag && headUses.contains u.name then none else some (structCase s n u mark)

def memberSites : List (Site × String) := [(siteSpace, "j"), (siteSpaceIn, "k"), (siteStruct, "l"), (siteEnum, "m"), (siteTwice, "n"), (siteBoth, "o")]

def memberCases : List ExecCase := memberSites.flatMap fun (s, mark) => (List.range members.length).filterMap fun (n : Nat) => (members[n]?).bind fun m =>
  if s.tag == "both" && !["method", "static"].contains m.name then none else some (memberCase s n m mark)

-- 使う側の名前は、どの場所でも、宣言した構造体を指す
#guard (structSites ++ memberSites).all fun (s, mark) => s.resolves (idOf mark 0) s!"Item{idOf mark 0}"

end CmVerify.Items.Cm.Call09
