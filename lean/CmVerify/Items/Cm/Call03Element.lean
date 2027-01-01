import CmVerify.Item

/-!
# CM-CALL-03 への追加: 呼び出しの結果の要素をレシーバにするメソッド

`docs/architecture/lowering/method-chains.md` は、`a.f()[0].g()` のように、戻り値の配列やスライスの要素へ、続けてメソッドを呼べると定めている。

検査の名前は `element_<入れ物の式>_<要素の型>_<メソッドの列>` である。

- 入れ物の式: 関数、インスタンスメソッド、静的メソッド、メソッドの連鎖の戻り値の、スライスと固定長配列と、その入れ子
- 要素の型: 16バイト以下の構造体、16バイトを超える構造体、文字列のフィールドを持つ構造体
- メソッドの列: 読み出し、値を返すメソッドの連鎖、`self` を変えるメソッド、文字列を返すメソッド

添字には、リテラル、変数、関数の呼び出し（1回だけ評価する）を使う。
-/

namespace CmVerify.Items.Cm.Call03Element

/-- 要素の型（名前、構造体の名前、足すフィールド、足すフィールドの初めの値） -/
structure Elem where
  name : String
  ty : String
  extra : String := ""
  init : String := ""
  /-- `self` から写すフィールド -/
  kept : String := ""
  tail : String := ""
  /-- `tail` の式の、`a` を決めた番号 `k` での値 -/
  shown : Nat → String := fun _ => ""

def elems : List Elem := [
  { name := "small", ty := "Peg" },
  { name := "big", ty := "Slab", extra := " long[4] pad;", init := ", pad: [(k as long), 2, 3, (k as long) * 4]", kept := ", pad: self.pad", tail := "/{self.pad[3]}", shown := fun k => s!"/{k * 4}" },
  { name := "text", ty := "Named", extra := " string name;", init := ", name: \"n{k}\"", kept := ", name: self.name", tail := "/{self.name}", shown := fun k => s!"/n{k}" } ]

def decls (e : Elem) : List String :=
  let t := e.ty
  let list := fun (k : String) => s!"[{t}::of({k}), {t}::of({k} + 1), {t}::of({k} + 2)]"
  [ s!"struct {t} \{ int a; int b;{e.extra} }",
    s!"impl {t} \{ static {t} of(int k) \{ return {t}\{a: k, b: k * 10{e.init}}; } int sum() \{ return self.a + self.b; } {t} moved(int d) \{ return {t}\{a: self.a + d, b: self.b{e.kept}}; } string label() \{ return \"\{self.a}/\{self.b}{e.tail}\"; } int bump(int d) \{ self.a = self.a + d; return self.a; } }",
    s!"{t}[] list{t}(int k) \{ {t}[] r = {list "k"}; return r; }",
    s!"{t}[3] three{t}(int k) \{ {t}[3] r = {list "k"}; return r; }",
    s!"{t}[][] rows{t}(int k) \{ {t}[][] r = []; r.push(list{t}(k - 3)); r.push(list{t}(k)); return r; }",
    s!"struct Road{t} \{ {t}[] list; {t}[3] fixed; }",
    s!"impl Road{t} \{ static Road{t} start(int k) \{ return Road{t}\{list: list{t}(k), fixed: three{t}(k)}; } {t}[] all() \{ return self.list; } {t}[3] three() \{ return self.fixed; } Road{t} same() \{ return self; } static {t}[] listed(int k) \{ return list{t}(k); } static {t}[3] fixed_ones(int k) \{ return three{t}(k); } }" ]

/-- 要素の番号を返して、呼ばれた回数を出力する関数 -/
def step : String := "int element_step(int i) { println(\"step {i}\"); return i; }"

/-- 入れ物の式（名前と、`@` を構造体の名前にした式。0番目の要素は `of(4)` である） -/
def boxes : List (String × String) := [
  ("call_slice", "list@(4)"), ("call_array", "three@(4)"), ("method_slice", "road.all()"), ("method_array", "road.three()"), ("static_slice", "Road@::listed(4)"), ("static_array", "Road@::fixed_ones(4)"),
  ("chain_slice", "Road@::start(4).same().all()"), ("chain_array", "Road@::start(4).same().three()"), ("nested", "rows@(4)[1]"), ("field_of_call", "road.same().list") ]

/-- 添字の書き方（名前、式、要素の番号、添字の評価で出る行） -/
def indexes : List (String × Nat × List String) := [("2", 2, []), ("at", 1, []), ("element_step(1)", 1, ["step 1"])]

/-- メソッドの列（名前、`.` から後ろの式、`a` の初めの値からの結果） -/
def calls (e : Elem) : List (String × String × (Nat → String)) := [
  ("read", ".sum()", fun k => toString (k * 11)), ("moved", ".moved(5).sum()", fun k => toString (k * 11 + 5)), ("twice", ".moved(5).moved(7).label()", fun k => s!"{k + 12}/{k * 10}{e.shown k}"),
  ("label", ".label()", fun k => s!"{k}/{k * 10}{e.shown k}"), ("bump", ".bump(3)", fun k => toString (k + 3)), ("field", ".moved(6).a", fun k => toString (k + 6)) ]

def cases (e : Elem) : List ExecCase :=
  boxes.flatMap fun (bn, box) => (calls e).zipIdx.map fun ((cn, call, value), i) =>
    let (index, at', trace) := indexes[i % indexes.length]!
    let text := i % 2 == 1 || cn == "twice"
    { name := s!"element_{bn}_{e.name}_{cn}", decls := step :: decls e
      body := [s!"Road{e.ty} road = Road{e.ty}::start(4);", "int at = 1;", s!"auto got = {box.replace "@" e.ty}[{index}]{call};", "println(\"{got}\");", s!"println(\"\{road.list[{at'}].label()} \{road.fixed[{at'}].a}\");"]
      expect := trace.map (.exact · "添字の評価") ++ [.exact (value (4 + at')) (if text then "最後のメソッドの値（文字列）" else "最後のメソッドの値"), .exact s!"{4 + at'}/{(4 + at') * 10}{e.shown (4 + at')} {4 + at'}" "元の入れ物の値（変わらない）"] }

def batches (_ : Gen.Level) (_ : Nat) : List Batch := elems.map fun e => { name := s!"element-{e.name}", cases := cases e }

def item : Item := { id := "CM-CALL-03", minCases := 180, exec := batches }

#guard item.minCases == ((batches .quick 1).map (·.cases.length)).foldl (· + ·) 0

end CmVerify.Items.Cm.Call03Element
