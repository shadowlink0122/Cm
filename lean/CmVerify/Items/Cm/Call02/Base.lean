import CmVerify.Gen.Basic
import CmVerify.Item
import CmVerify.Spec.Overload

/-!
# `CM-CALL-02` の検査を作る部品

- 仮引数の型の表（`kinds` と `variants`）
- コンストラクタの定義の集まりを、Cmの `impl` ブロックにする関数（`impls`）
- 呼び出しの文と、`CmVerify/Spec/Overload.lean` の選択から求めた、期待する行

どのコンストラクタの本体も、自分の番号と、受け取った全ての実引数の値を、フィールドに書く。
呼び出しの後でフィールドを読むと、どの定義の本体が、どの値を受け取って動いたかが分かる。
-/

namespace CmVerify.Items.Cm.Call02

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Overload

instance : Inhabited Construct.Ty := ⟨.bool⟩

/-- 仮引数の型 -/
structure Kind where
  tag : String
  /-- 仮引数の型の書き方 -/
  type : String
  /-- 意味論での型 -/
  ty : Construct.Ty
  decls : List String := []
  /-- 実引数の変数を宣言する文（`name` は、変数の名前） -/
  setup : (name : String) → Nat → List String
  /-- 実引数の値の表記（`k` 番目の値） -/
  shown : Nat → String
  /-- 仮引数 `name` の値を、変数 `out` に入れる文 -/
  view : (name out : String) → List String
  deriving Inhabited

/-- 数値など、補間でそのまま書ける型 -/
def plain (type : String) (ty : Construct.Ty) (values : List (String × String)) : Kind :=
  { tag := type, type, ty
    setup := fun x k => [s!"{type} {x} = {(values.getD (k % values.length) default).1};"]
    shown := fun k => (values.getD (k % values.length) default).2
    view := fun x out => [s!"string {out} = \"\{{x}}\";"] }

/-- リテラルと表記が同じ値 -/
def same (vs : List String) : List (String × String) := vs.map fun v => (v, v)

/-- 仮引数の型の一覧 -/
def kinds : List Kind := [
  plain "int" (.int .int) (same ["7", "-3", "2147483647", "-41"]),
  plain "string" .string [("\"ab\"", "ab"), ("\"\"", ""), ("\"あい\"", "あい")],
  plain "double" (.float .double) (same ["2.25", "-0.5", "1000.125"]),
  plain "bool" .bool (same ["true", "false"]),
  plain "long" (.int .long) (same ["5000000000", "-6000000001", "3"]),
  plain "uint" (.int .uint) (same ["4000000000", "9"]),
  plain "tiny" (.int .tiny) (same ["-5", "127", "-128"]),
  plain "utiny" (.int .utiny) (same ["200", "255", "4"]),
  plain "short" (.int .short) (same ["-300", "32000"]),
  plain "ushort" (.int .ushort) (same ["60000", "12"]),
  plain "ulong" (.int .ulong) (same ["18446744073709551615", "10000000000"]),
  plain "isize" (.other "isize") (same ["-9000000000", "6"]),
  plain "usize" (.other "usize") (same ["9000000000", "8"]),
  plain "float" (.float .float) (same ["1.5", "-0.25"]),
  plain "char" (.int .char) [("'q'", "q"), ("'Z'", "Z")],
  { tag := "point", type := "Pt", ty := .record "Pt", decls := ["struct Pt { int x; string s; }"]
    setup := fun x k => [s!"Pt {x} = Pt\{x: {k + 30}, s: \"p{k}\"};"], shown := fun k => s!"{k + 30}p{k}", view := fun x out => [s!"string {out} = \"\{{x}.x}\{{x}.s}\";"] },
  { tag := "wide", type := "Wd", ty := .record "Wd", decls := ["struct Wd { long a; long b; long c; long d; long e; }"]
    setup := fun x k => [s!"Wd {x} = Wd\{a: {k + 1}, b: {k + 2}, c: {k + 3}, d: {k + 4}, e: {k + 5}};"], shown := fun k => s!"{k + 1}-{k + 3}-{k + 5}"
    view := fun x out => [s!"string {out} = \"\{{x}.a}-\{{x}.c}-\{{x}.e}\";"] },
  { tag := "array", type := "int[3]", ty := .other "int[3]", setup := fun x k => [s!"int[3] {x} = [{k + 1}, {k + 2}, {k + 3}];"], shown := fun k => s!"{k + 1}/{k + 2}/{k + 3}"
    view := fun x out => [s!"string {out} = \"\{{x}[0]}/\{{x}[1]}/\{{x}[2]}\";"] },
  { tag := "slice", type := "int[]", ty := .other "int[]", setup := fun x k => [s!"int[] {x} = [{k + 4}, {k + 5}];"], shown := fun k => s!"2/{k + 4}/{k + 5}"
    view := fun x out => [s!"string {out} = \"\{{x}.len()}/\{{x}[0]}/\{{x}[1]}\";"] },
  { tag := "pointer", type := "int*", ty := .other "int*", setup := fun x k => [s!"int {x}_target = {k + 60};", s!"int* {x} = &{x}_target;"], shown := fun k => s!"{k + 60}", view := fun x out => [s!"string {out} = \"\{*{x}}\";"] },
  { tag := "color", type := "Color", ty := .other "Color", decls := ["enum Color { Red, Green, Blue }"]
    setup := fun x k => [s!"Color {x} = Color::{["Green", "Blue", "Red"].getD (k % 3) ""};"], shown := fun k => s!"{[1, 2, 0].getD (k % 3) 0}", view := fun x out => [s!"int {out}_number = {x} as int;", s!"string {out} = \"\{{out}_number}\";"] },
  { tag := "slot", type := "Slot", ty := .tagged "Slot", decls := ["enum Slot { Empty, Full(int) }"]
    setup := fun x k => [if k % 2 == 0 then s!"Slot {x} = Slot::Full({k + 70});" else s!"Slot {x} = Slot::Empty;"], shown := fun k => if k % 2 == 0 then s!"full{k + 70}" else "empty"
    view := fun x out => [s!"string {out} = \"\";", s!"match ({x}) \{", s!"    Slot::Full({out}_value) => \{ {out} = \"full\{{out}_value}\"; }", s!"    Slot::Empty => \{ {out} = \"empty\"; }", "}"] },
  { tag := "union", type := "Mix", ty := .other "Mix", decls := ["typedef Mix = int | string;"]
    setup := fun x k => [if k % 2 == 0 then s!"Mix {x} = {k + 80};" else s!"Mix {x} = \"m{k}\";"], shown := fun k => if k % 2 == 0 then s!"int{k + 80}" else s!"text m{k}"
    view := fun x out => [s!"string {out} = \"\";", s!"if ({x} is int) \{", s!"    int {out}_value = {x} as int;", s!"    {out} = \"int\{{out}_value}\";", "} else {", s!"    string {out}_value2 = {x} as string;", s!"    {out} = \"text \{{out}_value2}\";", "}"] },
  { tag := "function", type := "int*(int)", ty := .other "int*(int)", decls := ["int add_one(int v) { return v + 1; }", "int add_two(int v) { return v + 2; }"]
    setup := fun x k => [s!"int*(int) {x} = {if k % 2 == 0 then "add_one" else "add_two"};"], shown := fun k => if k % 2 == 0 then "91" else "92"
    view := fun x out => [s!"int {out}_value = {x}(90);", s!"string {out} = \"\{{out}_value}\";"] }]

/-- `kinds` の型と、種類や要素の型だけが違う型 -/
def variants : List Kind := [
  { tag := "alias", type := "Num", ty := .int .int, decls := ["typedef Num = int;"], setup := fun x k => [s!"Num {x} = {k + 5};"], shown := fun k => s!"{k + 5}", view := fun x out => [s!"string {out} = \"\{{x}}\";"] },
  { tag := "point2", type := "Pu", ty := .record "Pu", decls := ["struct Pu { int x; string s; }"]
    setup := fun x k => [s!"Pu {x} = Pu\{x: {k + 1}, s: \"u{k}\"};"], shown := fun k => s!"{k + 1}u{k}", view := fun x out => [s!"string {out} = \"\{{x}.x}\{{x}.s}\";"] },
  { tag := "shape", type := "Shape", ty := .other "Shape", decls := ["enum Shape { Dot, Line, Box }"]
    setup := fun x k => [s!"Shape {x} = Shape::{["Line", "Box", "Dot"].getD (k % 3) ""};"], shown := fun k => s!"{[1, 2, 0].getD (k % 3) 0}", view := fun x out => [s!"int {out}_number = {x} as int;", s!"string {out} = \"\{{out}_number}\";"] },
  { tag := "cell", type := "Cell", ty := .tagged "Cell", decls := ["enum Cell { Vacant, Held(int) }"]
    setup := fun x k => [if k % 2 == 0 then s!"Cell {x} = Cell::Held({k + 20});" else s!"Cell {x} = Cell::Vacant;"], shown := fun k => if k % 2 == 0 then s!"held{k + 20}" else "vacant"
    view := fun x out => [s!"string {out} = \"\";", s!"match ({x}) \{", s!"    Cell::Held({out}_value) => \{ {out} = \"held\{{out}_value}\"; }", s!"    Cell::Vacant => \{ {out} = \"vacant\"; }", "}"] },
  { tag := "union2", type := "Mux", ty := .other "Mux", decls := ["typedef Mux = long | bool;"]
    setup := fun x k => [if k % 2 == 0 then s!"Mux {x} = true;" else s!"Mux {x} = {k + 5000000000};"], shown := fun k => if k % 2 == 0 then "bool true" else s!"long {k + 5000000000}"
    view := fun x out => [s!"string {out} = \"\";", s!"if ({x} is bool) \{", s!"    bool {out}_value = {x} as bool;", s!"    {out} = \"bool \{{out}_value}\";", "} else {", s!"    long {out}_value2 = {x} as long;", s!"    {out} = \"long \{{out}_value2}\";", "}"] },
  { tag := "array2", type := "int[2]", ty := .other "int[2]", setup := fun x k => [s!"int[2] {x} = [{k + 1}, {k + 2}];"], shown := fun k => s!"{k + 1}/{k + 2}", view := fun x out => [s!"string {out} = \"\{{x}[0]}/\{{x}[1]}\";"] },
  { tag := "slice2", type := "long[]", ty := .other "long[]", setup := fun x k => [s!"long[] {x} = [{k + 1}, {k + 6000000000}];"], shown := fun k => s!"{k + 1}/{k + 6000000000}", view := fun x out => [s!"string {out} = \"\{{x}[0]}/\{{x}[1]}\";"] },
  { tag := "colors", type := "Color[]", ty := .other "Color[]", decls := ["enum Color { Red, Green, Blue }"]
    setup := fun x k => [s!"Color[] {x} = [{", ".intercalate ((List.range (k % 3 + 1)).map fun i => if i % 2 == 0 then "Color::Blue" else "Color::Red")}];"], shown := fun k => s!"{k % 3 + 1}", view := fun x out => [s!"string {out} = \"\{{x}.len()}\";"] },
  { tag := "pointer2", type := "long*", ty := .other "long*", setup := fun x k => [s!"long {x}_target = {k + 7000000000};", s!"long* {x} = &{x}_target;"], shown := fun k => s!"{k + 7000000000}", view := fun x out => [s!"string {out} = \"\{*{x}}\";"] },
  { tag := "const_pointer", type := "const int*", ty := .other "const int*", setup := fun x k => [s!"int {x}_target = {k + 9};", s!"const int* {x} = &{x}_target;"], shown := fun k => s!"{k + 9}", view := fun x out => [s!"string {out} = \"\{*{x}}\";"] },
  { tag := "function2", type := "long*(long)", ty := .other "long*(long)", decls := ["long add_ten(long v) { return v + 10; }", "long add_big(long v) { return v + 8000000000; }"]
    setup := fun x k => [s!"long*(long) {x} = {if k % 2 == 0 then "add_ten" else "add_big"};"], shown := fun k => if k % 2 == 0 then "100" else "8000000090", view := fun x out => [s!"long {out}_input = 90;", s!"long {out}_value = {x}({out}_input);", s!"string {out} = \"\{{out}_value}\";"] }]

/-- 検査に使う型の全て -/
def everyKind : List Kind := kinds ++ variants

/-- 名前で選んだ型 -/
def kind (tag : String) : Kind := (everyKind.find? (·.tag == tag)).getD default

/-! ## 定義の集まり -/

/-- コンストラクタの定義と、フィールドに書く番号 -/
structure Ctor where
  marked : Bool := true
  params : List Kind
  number : Nat
  deriving Inhabited

/-- 意味論での定義 -/
def Ctor.def (c : Ctor) : Def := { marked := c.marked, params := c.params.map (·.ty) }

def indent (ls : List String) : List String := ls.map ("    " ++ ·)

/-- 並びの番号と要素の組 -/
def numbered (xs : List α) : List (Nat × α) := (List.range xs.length).zip xs

/-- コンストラクタの定義の行 -/
def Ctor.lines (c : Ctor) : List String :=
  let ps := numbered c.params
  let head := s!"{if c.marked then "overload " else ""}self({", ".intercalate (ps.map fun (i, k) => s!"{k.type} a{i}")}) \{"
  [head, s!"    self.tag = {c.number};", s!"    self.text = \"c{c.number}\";"] ++
  indent (ps.flatMap fun (i, k) => k.view s!"a{i}" s!"t{i}" ++ [s!"self.text = self.text + \":\" + t{i};"]) ++ ["    self.last = 77;", "}"]

/-- `impl` ブロック（`extra` は、コンストラクタの後に置くメソッドなど） -/
def implBlock (name : String) (cs : List Ctor) (extra : List String := []) : String :=
  s!"impl {name} \{\n{"\n".intercalate (indent (cs.flatMap Ctor.lines ++ extra))}\n}"

/-- 構造体の宣言 -/
def structDecl (name : String) : String := s!"struct {name} \{ int tag; string text; long last; }"

/-- 使っている型の宣言 -/
def kindDecls (cs : List Ctor) : List String := dedup (cs.flatMap fun c => c.params.flatMap (·.decls))

/-! ## 呼び出し -/

/-- 呼び出しの書き方 -/
inductive Form where
  /-- `R x(…);`（実引数が無ければ `R x;`） -/
  | decl
  /-- `R x = R(…);` -/
  | init
  /-- `auto x = R(…);` -/
  | auto'
  /-- `const R x(…);`（実引数が無ければ `const R x = R();`） -/
  | const'
  /-- `R x();`（実引数の無いときだけ） -/
  | paren
  deriving Repr, BEq, Inhabited

/-- 書き方の名前 -/
def Form.name : Form → String
  | .decl => "decl"
  | .init => "init"
  | .auto' => "auto"
  | .const' => "const"
  | .paren => "paren"

/-- 変数 `x` を宣言する呼び出しの文 -/
def Form.line (f : Form) (name x : String) (args : List String) : String :=
  let list := ", ".intercalate args
  match f with
  | .decl => if args.isEmpty then s!"{name} {x};" else s!"{name} {x}({list});"
  | .init => s!"{name} {x} = {name}({list});"
  | .auto' => s!"auto {x} = {name}({list});"
  | .const' => if args.isEmpty then s!"const {name} {x} = {name}();" else s!"const {name} {x}({list});"
  | .paren => s!"{name} {x}({list});"

/-- 1つの呼び出し（個数に合う定義の仮引数の型で、実引数の変数を作る） -/
structure Call where
  arity : Nat
  form : Form := .decl
  /-- 実引数の値を選ぶ番号 -/
  pick : Nat := 0
  deriving Inhabited

/-- フィールドを読む文 -/
def readLine (x : String) : String := s!"println(\"\{{x}.tag} \{{x}.text} \{{x}.last}\");"

/-- 呼び出しの文と、期待する行（個数に合う定義が無いときは、実引数の無い宣言だけを書ける） -/
def callLines (name x : String) (cs : List Ctor) (c : Call) : List String × Option String :=
  match (index (cs.map Ctor.def) c.arity).bind (cs[·]?) with
  | some d =>
    let ps := numbered d.params
    let args := ps.map fun (i, _) => s!"{x}_{i}"
    (ps.flatMap (fun (i, k) => k.setup s!"{x}_{i}" (c.pick + i)) ++ [c.form.line name x args, readLine x],
      some s!"{d.number} {":".intercalate (s!"c{d.number}" :: ps.map fun (i, k) => k.shown (c.pick + i))} 77")
  | none => ([c.form.line name x [], readLine x], if c.arity == 0 && c.form == .decl then some "0  0" else none)

/-- 定義の集まりと、呼び出しの列の検査（`blocks` は、`impl` ブロックごとの定義） -/
def selection (name : String) (blocks : List (List Ctor)) (calls : List Call) (what : String := "選ばれたコンストラクタが書いた値") : ExecCase :=
  let r := s!"R_{name}"
  let cs := blocks.flatten
  let made := (numbered calls).map fun (i, c) => callLines r s!"v{i}" cs c
  { name
    decls := kindDecls cs ++ [structDecl r] ++ blocks.map (implBlock r ·)
    body := made.flatMap (·.1)
    expect := if (faults (cs.map Ctor.def)).isEmpty then ((made.mapM fun (m : List String × Option String) => m.2).getD []).map (.exact · what) else [] }

/-- `n` 個ずつのまとまりに分ける -/
partial def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch := go 1 cs
where
  go (i : Nat) (cs : List ExecCase) : List Batch := if cs.isEmpty then [] else { name := s!"{name}-{i}", cases := cs.take n } :: go (i + 1) (cs.drop n)

end CmVerify.Items.Cm.Call02
