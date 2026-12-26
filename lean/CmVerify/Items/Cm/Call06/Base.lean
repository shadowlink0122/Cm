import CmVerify.Item
import CmVerify.Spec.Dispatch.Test

/-!
# CM-CALL-06 の検査を作る部品

- 同じインターフェース `Meter` を実装する、大きさとメソッドの順番の違う3つの構造体（`Obj`）
- インターフェース値とインターフェースへのポインタの置き場所（`Place`）
- 文を1つずつ足しながら、`CmVerify/Spec/Dispatch.lean` と `CmVerify/Spec/Upcast.lean` の関数で状態を進めて、期待する行を求める仕組み（`Build`）
-/

namespace CmVerify.Items.Cm.Call06

open CmVerify.Gen
open CmVerify.Spec
open CmVerify.Spec.Upcast (State Table)

/-- 補間の中に式 `e` を書く -/
def hole (e : String) : String := "{" ++ e ++ "}"

/-- 1行を出力する文（`text` は、補間を含むCmの文字列の中身） -/
def say (text : String) : String := "println(\"" ++ text ++ "\");"

/-- 波括弧で囲んだまとまり（関数、`impl`、構造体の宣言） -/
def block (head : String) (body : List String) : String :=
  "\n".intercalate ([head ++ " {"] ++ (body.flatMap (·.splitOn "\n")).map ("    " ++ ·) ++ ["}"])

/-- 期待する行を並べる -/
def lines (ls : List String) : List Line := ls.map (Line.exact ·)

/-- `n` 個ずつのまとまりに分ける -/
partial def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch := go 1 cs
where
  go (i : Nat) (cs : List ExecCase) : List Batch := if cs.isEmpty then [] else { name := s!"{name}-{i}", cases := cs.take n } :: go (i + 1) (cs.drop n)

/-! ## 実装する型 -/

/--
`Meter` を実装する構造体の値。

- 種類 `0` は、4バイトの `Small`（`n` だけを持つ）
- 種類 `1` は、24バイトの `Wide`（`pad`、`a`、`b` を持ち、`b` が `n` に当たる）
- 種類 `2` は、`string` を持つ `Text`（`s`、`b`、`c` を持ち、`b` が `a` に、`c` が `n` に当たる）
-/
structure Obj where
  kind : Nat
  n : Int
  a : Int := 7
  deriving BEq, Repr, Inhabited

namespace Obj

/-- 構造体の名前 -/
def type (o : Obj) : String := ["Small", "Wide", "Text"].getD o.kind ""

/-- メソッドの表 -/
def table (o : Obj) : Table := { type := o.type, iface := "Meter" }

/-- 構造体リテラル -/
def lit (o : Obj) : String := match o.kind with
  | 0 => s!"Small\{n: {o.n}}"
  | 1 => s!"Wide\{pad: -3, a: {o.a}, b: {o.n}}"
  | _ => s!"Text\{s: \"text\", b: {o.a}, c: {o.n}}"

/-- 変数 `v` の、全てのフィールドを出力する補間 -/
def view (o : Obj) (v : String) : String := match o.kind with
  | 0 => hole s!"{v}.n"
  | 1 => hole s!"{v}.pad" ++ "/" ++ hole s!"{v}.a" ++ "/" ++ hole s!"{v}.b"
  | _ => hole s!"{v}.s" ++ "/" ++ hole s!"{v}.b" ++ "/" ++ hole s!"{v}.c"

/-- `view` の出力 -/
def shown (o : Obj) : String := match o.kind with
  | 0 => s!"{o.n}"
  | 1 => s!"-3/{o.a}/{o.n}"
  | _ => s!"text/{o.a}/{o.n}"

/-- `n` に当たるフィールドの名前 -/
def main (o : Obj) : String := ["n", "b", "c"].getD o.kind ""

end Obj

/-- `Small` の実装の意味 -/
def small : Dispatch.Impl Obj Int String :=
  { table := { type := "Small", iface := "Meter" }
    methods := [("label", Dispatch.reads fun o _ => s!"small{o.n}"), ("add", fun o d => ("", { o with n := o.n + d })), ("read", Dispatch.reads fun o k => toString (o.n * 10 + k))] }

/-- `Wide` の実装の意味 -/
def wide : Dispatch.Impl Obj Int String :=
  { table := { type := "Wide", iface := "Meter" }
    methods := [("add", fun o d => ("", { o with n := o.n + d })), ("read", Dispatch.reads fun o k => toString (o.a * 100000 + o.n * 10 + k)), ("label", Dispatch.reads fun _ _ => "wide-3")] }

/-- `Text` の実装の意味 -/
def text : Dispatch.Impl Obj Int String :=
  { table := { type := "Text", iface := "Meter" }
    methods := [("read", Dispatch.reads fun o k => toString (-(o.n * 1000) - o.a * 10 - k)), ("label", Dispatch.reads fun o _ => s!"text:{o.a}"),
      ("add", fun o d => ("", { o with n := o.n + d, a := o.a - 1 }))] }

/-- `Meter` の実装の全て -/
def meters : List (Dispatch.Impl Obj Int String) := [small, wide, text]

/-- `Meter` の宣言の意味 -/
def meter : Dispatch.Interface := { name := "Meter", methods := ["read", "add", "label"] }

#guard meters.all (·.conforms meter)
-- 3つの型は、メソッドを違う順番で実装する
#guard (dedup (meters.map fun m => m.methods.map (·.1))).length == 3 && meters.all fun m => m.methods.map (·.1) != meter.methods

/--
インターフェースの宣言と、3つの型の宣言と実装。
`read` は、自分を呼ぶ枝（使う実引数では通らない）を持つので、最適化でインライン展開されない。
-/
def meterDecls : List String := [
  block "interface Meter" ["long read(int k);", "void add(int d);", "string label();"],
  "struct Small { int n; }", "struct Wide { tiny pad; long a; long b; }", "struct Text { string s; int b; long c; }",
  block "impl Small for Meter" [
    block "string label()" ["return \"small{self.n}\";"], block "void add(int d)" ["self.n = self.n + d;"],
    block "long read(int k)" ["if (k > 9999) { return self.read(k - 10000); }", "return (self.n * 10 + k) as long;"]],
  block "impl Wide for Meter" [
    block "void add(int d)" ["self.b = self.b + (d as long);"],
    block "long read(int k)" ["if (k > 9999) { return self.read(k - 10000); }", "return self.a * 100000 + self.b * 10 + (k as long);"],
    block "string label()" ["return \"wide{self.pad}\";"]],
  block "impl Text for Meter" [
    block "long read(int k)" ["if (k > 9999) { return self.read(k - 10000); }", "return 0 - self.c * 1000 - (self.b as long) * 10 - (k as long);"],
    block "string label()" ["return \"text:{self.b}\";"],
    block "void add(int d)" ["self.c = self.c + (d as long);", "self.b = self.b - 1;"]]]

/--
種類と `n` から、インターフェース値を作る関数。
自分を呼ぶ枝（使う実引数では通らない）を持つので、値の型は、実行のときに決まる。
-/
def makeDecl : String :=
  block "Meter make_meter(int kind, int n)" [
    "if (kind > 99) { return make_meter(kind - 100, n); }",
    "if (kind == 0) { Small made_s = Small{n: n}; return made_s; }",
    "if (kind == 1) { Wide made_w = Wide{pad: -3, a: 7, b: n as long}; return made_w; }",
    "Text made_t = Text{s: \"text\", b: 7, c: n as long};", "return made_t;"]

/-! ## 文を足しながら、意味を求める -/

/-- 作っている検査の状態 -/
structure Draft where
  /-- 記憶域とインターフェース値 -/
  state : State Obj := {}
  /-- 具象の変数の名前と、セルの番号 -/
  cells : List (String × Nat) := []
  /-- 置き場所の名前と、インターフェース値の番号 -/
  values : List (String × Nat) := []
  code : List String := []
  out : List String := []
  /-- 意味を求められなかった文 -/
  wrong : List String := []
  deriving Inhabited

abbrev Build := StateM Draft

namespace Build

/-- 文を足す -/
def code (ls : List String) : Build Unit := modify fun d => { d with code := d.code ++ ls }

/-- 期待する行を足す -/
def expect (ls : List String) : Build Unit := modify fun d => { d with out := d.out ++ ls }

/-- 意味を求められないことを記録する -/
def wrong (what : String) : Build Unit := modify fun d => { d with wrong := d.wrong ++ [what] }

/-- 具象の変数のセルの番号 -/
def cellOf (v : String) : Build Nat := do
  match (← get).cells.lookup v with
  | some i => pure i
  | none => wrong s!"変数 {v} が無い"; pure 0

/-- 置き場所のインターフェース値の番号 -/
def valueOf (p : String) : Build Nat := do
  match (← get).values.lookup p with
  | some i => pure i
  | none => wrong s!"置き場所 {p} が無い"; pure 0

/-- 具象の変数の今の値 -/
def objOf (v : String) : Build Obj := do
  let i ← cellOf v
  match (← get).state.cells[i]? with
  | some o => pure o
  | none => wrong s!"セル {i} が無い"; pure default

/-- `CmVerify/Spec/Upcast.lean` の操作を1つ行う -/
def step (s : Upcast.Step Obj) : Build Unit := modify fun d => { d with state := Upcast.step d.state s }

/-- 具象の変数の宣言（`global` のときは、文を足さない） -/
def declare (v : String) (o : Obj) (global : Bool := false) : Build Unit := do
  if !global then code [s!"{o.type} {v} = {o.lit};"]
  modify fun d => { d with cells := (v, d.state.cells.length) :: d.cells }
  step (.declare o)

end Build

/-- インターフェース値（ポインタ）の作り方 -/
inductive Source where
  /-- 具象の変数の値からの変換 -/
  | cell (v : String)
  /-- 具象の変数のアドレスからの変換 -/
  | addr (v : String)
  /-- 別のインターフェース値（ポインタ）のコピー -/
  | value (p : String)
  /-- `make_meter` の結果 -/
  | made (o : Obj)

namespace Source

/-- 作り方を表す式 -/
def expr : Source → String
  | .cell v => v
  | .addr v => "&" ++ v
  | .value p => p
  | .made o => s!"make_meter({o.kind}, {o.n})"

/-- インターフェース値を作り、新しい番号で `values` に足す -/
def eval (s : Source) : Build Nat := do
  let next := (← get).state.values.length
  match s with
  | .cell v => Build.step (.upcastValue (← Build.cellOf v) (← Build.objOf v).table)
  | .addr v => Build.step (.upcastPointer (← Build.cellOf v) (← Build.objOf v).table)
  | .value p => Build.step (.copy (← Build.valueOf p))
  | .made o =>
    let cell := (← get).state.cells.length
    Build.step (.declare o)
    Build.step (.upcastValue cell o.table)
  pure next

/-- 作った値を、番号 `dst` の既にあるインターフェース値へ入れる -/
def store (s : Source) (dst : Nat) : Build Unit := do
  match s with
  | .cell v => Build.step (.assignValue dst (← Build.cellOf v) (← Build.objOf v).table)
  | .addr v => Build.step (.assignPointer dst (← Build.cellOf v) (← Build.objOf v).table)
  | .value p => Build.step (.assignCopy dst (← Build.valueOf p))
  | .made o =>
    let cell := (← get).state.cells.length
    Build.step (.declare o)
    Build.step (.assignValue dst cell o.table)

end Source

/-- インターフェース値やポインタの、呼び出しの書き方（`m.f(…)`、`p->f(…)`、`(*p).f(…)`） -/
abbrev Callee := String → String

namespace Build

/-- 名前 `p` の置き場所に、値を結び付ける（文は足さない） -/
def attach (p : String) (s : Source) : Build Unit := do
  let i ← s.eval
  modify fun d => { d with values := (p, i) :: d.values }

/-- 名前 `p` の置き場所の値を入れ替える（文は足さない） -/
def replace (p : String) (s : Source) : Build Unit := do s.store (← valueOf p)

/-- 名前 `q` を、置き場所 `p` と同じ場所にする（インターフェース値を指すポインタ） -/
def alias (q p : String) : Build Unit := do
  let i ← valueOf p
  modify fun d => { d with values := (q, i) :: d.values }

/-- インターフェース値の変数の宣言 -/
def var (p : String) (s : Source) : Build Unit := do
  code [s!"Meter {p} = {s.expr};"]
  attach p s

/-- 呼び出しの結果（`self` の変更も行う） -/
def result (p name : String) (arg : Int) : Build String := do
  let i ← valueOf p
  match Dispatch.invoke meters (← get).state i name arg with
  | some (r, s) => modify fun d => { d with state := s }; pure r
  | none => wrong s!"{p}.{name} を呼べない"; pure ""

/-- `add` の呼び出し -/
def add (callee : Callee) (p : String) (d : Int) : Build Unit := do
  code [callee "add" ++ s!"({d});"]
  let _ ← result p "add" d

end Build

/-- 1行に出力する値 -/
inductive Item' where
  /-- `read(k)` の結果（書き方と、置き場所の名前） -/
  | read (callee : Callee) (p : String) (k : Int)
  /-- `label()` の結果 -/
  | label (callee : Callee) (p : String)
  /-- 具象の変数の、全てのフィールド -/
  | obj (v : String)

namespace Build

/-- 値を1行に出力する（どの値も、出力の途中では変わらない） -/
def show' (items : List Item') : Build Unit := do
  let mut texts : List String := []
  let mut outs : List String := []
  for i in items do
    match i with
    | .read callee p k =>
      texts := texts ++ [hole (callee "read" ++ s!"({k})")]
      outs := outs ++ [← result p "read" k]
    | .label callee p =>
      texts := texts ++ [hole (callee "label" ++ "()")]
      outs := outs ++ [← result p "label" 0]
    | .obj v =>
      let o ← objOf v
      texts := texts ++ [o.view v]
      outs := outs ++ [o.shown]
  code [say (" ".intercalate texts)]
  expect [" ".intercalate outs]

/-- 具象の変数の、`n` に当たるフィールドへの代入 -/
def write (v : String) (n : Int) : Build Unit := do
  let o ← objOf v
  code [s!"{v}.{o.main} = {n};"]
  step (.write (← cellOf v) fun o => { o with n })

end Build

/-- 文を足さずに、意味だけを進める（ループや関数の本体のように、文を別に書いた部分に使う） -/
def Build.muted (b : Build α) : Build α := do
  let before := (← get).code
  let r ← b
  modify fun d => { d with code := before }
  pure r

/-- 名前がそのまま式になる、インターフェース値の書き方 -/
def dot (p : String) : Callee := fun m => s!"{p}.{m}"

/-- 名前がそのまま式になる、インターフェースへのポインタの書き方 -/
def arrow (p : String) : Callee := fun m => s!"{p}->{m}"

/-- 作った文と期待する行を、1つの検査にする（関数の中で動かす。意味を求められない文があれば、期待する行を空にする） -/
def Build.case (b : Build Unit) (name : String) (decls : List String := []) : ExecCase :=
  let d := (b.run {}).2
  { name, decls := meterDecls ++ [makeDecl] ++ decls, body := d.code, expect := if d.wrong.isEmpty then lines d.out else [] }

end CmVerify.Items.Cm.Call06
