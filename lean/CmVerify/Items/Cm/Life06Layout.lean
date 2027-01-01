import CmVerify.Gen.Basic
import CmVerify.Item

/-!
# CM-LIFE-06 への追加: ポインタのフィールドが指す値は、破棄されない

`docs/design/CANONICAL_SPEC.md` の10.5節は、構造体の破棄を、デストラクタの本体の実行と、フィールドの値の破棄と定めている。
ポインタのフィールドが指す値は、フィールドの値ではないので、破棄されない。
このことは、フィールドの名前、型、順序によって変わらない。

値を借りるだけの構造体の変数を破棄し、借りた値のデストラクタが実行されないことと、値の持ち主が破棄されるときに1回だけ実行されることを、回数で確かめる。

| 名前の始まり | 形 |
|---|---|
| `layout_<フィールドの並び>_<要素の数>` | 構造体のフィールドの名前、型、順序と、`size` などの値 |
| `layout_<フィールドの並び>_at_<場所>` | 変数を破棄する場所 |
| `layout_<フィールドの並び>_body_<本体>` | デストラクタの本体 |
| `layout_<フィールドの並び>_of_<要素>` | 要素の型 |
-/

namespace CmVerify.Items.Cm.Life06Layout

/--
フィールドの並び（型パラメータ、フィールドの宣言、型引数、初期化子。`p` は借りる値のアドレス、`k` は数）。
型パラメータが2つの構造体は、`<K, V>` と書く（ほかの名前では、今のコンパイラはデストラクタを実行しない）。
-/
structure Shape where
  tag : String
  params : String := "<T>"
  fields : String
  args : String → String := fun t => s!"<{t}>"
  init : String → String → String
  /-- 数のフィールドを読む式 -/
  count : Option String := none
  deriving Inhabited

def shapes : List Shape := [
  { tag := "data_size", fields := "T* data; int size;", init := fun p k => s!"data: {p}, size: {k}", count := some "size" },
  { tag := "data_size_cap", fields := "T* data; int size; int cap;", init := fun p k => s!"data: {p}, size: {k}, cap: 4", count := some "size" },
  { tag := "data_size_note", fields := "T* data; int size; string note;", init := fun p k => s!"data: {p}, size: {k}, note: \"memo\"", count := some "size" },
  { tag := "data_size_key", params := "<K, V>", fields := "K* data; int size; V key;", args := fun t => s!"<{t}, int>", init := fun p k => s!"data: {p}, size: {k}, key: 4", count := some "size" },
  { tag := "key_data_size", params := "<K, V>", fields := "V* data; int size; K key;", args := fun t => s!"<int, {t}>", init := fun p k => s!"data: {p}, size: {k}, key: 4", count := some "size" },
  { tag := "items_size", fields := "T* items; int size;", init := fun p k => s!"items: {p}, size: {k}", count := some "size" },
  { tag := "data_count", fields := "T* data; int count;", init := fun p k => s!"data: {p}, count: {k}", count := some "count" },
  { tag := "data_length", fields := "T* data; int length;", init := fun p k => s!"data: {p}, length: {k}", count := some "length" },
  { tag := "size_data", fields := "int size; T* data;", init := fun p k => s!"size: {k}, data: {p}", count := some "size" },
  { tag := "data_size_long", fields := "T* data; long size;", init := fun p k => s!"data: {p}, size: {k}", count := some "size" },
  { tag := "data_size_uint", fields := "T* data; uint size;", init := fun p k => s!"data: {p}, size: {k}", count := some "size" },
  { tag := "mark_data_size", fields := "int mark; T* data; int size;", init := fun p k => s!"mark: 4, data: {p}, size: {k}", count := some "size" },
  { tag := "data_only", fields := "T* data;", init := fun p _ => s!"data: {p}" },
  { tag := "data_data", fields := "T* data; T* last;", init := fun p _ => s!"data: {p}, last: {p}" },
  { tag := "fixed", params := "", fields := "@E* data; int size;", args := fun _ => "", init := fun p k => s!"data: {p}, size: {k}", count := some "size" } ]

/-- 要素の型（宣言、型の名前、`k` 番目の値、値を読む式、読んだ値） -/
structure Elem where
  tag : String
  decls : String → List String
  ty : String → String
  make : String → Nat → String
  read : String → String
  shown : Nat → String
  deriving Inhabited

def dropping (s : String) : List String := [s!"int drops_{s} = 0;", s!"struct Tok_{s}x \{ int id; }", s!"impl Tok_{s}x \{ ~self() \{ drops_{s} = drops_{s} + 1; } }"]

def token : Elem :=
  { tag := "token", decls := dropping, ty := fun s => s!"Tok_{s}x", make := fun s k => s!"Tok_{s}x\{id: {k}}", read := fun p => s!"{p}->id", shown := fun k => s!"{k}" }

def elems : List Elem := [
  { tag := "nested", decls := fun s => dropping s ++ [s!"struct Case_{s}x \{ int mark; Tok_{s}x tok; }"], ty := fun s => s!"Case_{s}x", make := fun s k => s!"Case_{s}x\{mark: {k}, tok: Tok_{s}x\{id: {k}}}", read := fun p => s!"{p}->mark", shown := fun k => s!"{k}" },
  { tag := "generic", decls := fun s => [s!"int drops_{s} = 0;", s!"struct Cell_{s}x<T> \{ T v; }", s!"impl<T> Cell_{s}x<T> \{ ~self() \{ drops_{s} = drops_{s} + 1; } }"], ty := fun s => s!"Cell_{s}x<int>", make := fun s k => s!"Cell_{s}x<int>\{v: {k}}", read := fun p => s!"{p}->v", shown := fun k => s!"{k}" },
  { tag := "wide", decls := fun s => [s!"int drops_{s} = 0;", s!"struct Wide_{s}x \{ long a; long b; long c; int id; }", s!"impl Wide_{s}x \{ ~self() \{ drops_{s} = drops_{s} + 1; } }"], ty := fun s => s!"Wide_{s}x", make := fun s k => s!"Wide_{s}x\{a: 1, b: 2, c: 3, id: {k}}", read := fun p => s!"{p}->id", shown := fun k => s!"{k}" } ]

/-- デストラクタの本体（`c` は、数のフィールドの名前） -/
def bodies : List (String × (String → Option String → String)) := [
  ("counts", fun s _ => s!"ends_{s} = ends_{s} + 1;"),
  ("clears", fun s c => s!"ends_{s} = ends_{s} + 1;" ++ (match c with | some f => s!" self.{f} = 0;" | none => "")),
  ("forgets", fun s _ => s!"ends_{s} = ends_{s} + 1; self.data = null as T*;"),
  ("walks", fun s c => s!"ends_{s} = ends_{s} + 1;" ++ (match c with | some f => s!" for (int i = 0; i < self.{f}; i++) \{ seen_{s} = seen_{s} + 1; }" | none => "")) ]

def viewTy (sh : Shape) (e : Elem) (s : String) : String := s!"View_{s}x{sh.args (e.ty s)}"

def viewDecls (sh : Shape) (e : Elem) (body : String × (String → Option String → String)) (s : String) : List String :=
  e.decls s ++ [s!"int ends_{s} = 0;", s!"int seen_{s} = 0;", s!"struct View_{s}x{sh.params} \{ {sh.fields.replace "@E" (e.ty s)} }",
    s!"impl{sh.params} View_{s}x{sh.params} \{ ~self() \{ {(body.2 s sh.count).replace "T*" (if sh.params == "" then e.ty s ++ "*" else "T*")} } }"]

/-- 変数を破棄する場所（`t` は型、`v` は値。文、宣言、借りた値が残っている間の、本体を実行した回数） -/
structure Place where
  tag : String
  imports : List String := []
  decls : String → String → String → List String := fun _ _ _ => []
  body : String → String → (String → String) → List String
  ends : Nat

def places : List Place := [
  { tag := "block", body := fun _ t v => ["{", s!"    {t} view = {v "&toks[0]"};", "}"], ends := 1 },
  { tag := "function", decls := fun s t _ => [s!"int look_{s}({t} view) \{ return 1; }"], body := fun s _ v => [s!"int k = look_{s}({v "&toks[0]"});"], ends := 1 },
  { tag := "loop", body := fun _ t v => ["for (int turn = 0; turn < 3; turn++) {", s!"    {t} view = {v "&toks[0]"};", "}"], ends := 3 },
  { tag := "early", decls := fun _ _ _ => [], body := fun _ t v => ["for (int turn = 0; turn < 3; turn++) {", s!"    {t} view = {v "&toks[0]"};", "    if (turn == 1) { break; }", "}"], ends := 2 },
  { tag := "moved", body := fun _ t v => ["{", s!"    {t} view = {v "&toks[0]"};", s!"    {t} next = move view;", "}"], ends := 1 },
  { tag := "overwritten", body := fun _ t v => ["{", s!"    {t} view = {v "&toks[0]"};", s!"    view = {v "&toks[1]"};", "}"], ends := 2 },
  { tag := "field", decls := fun s t (_ : String) => [s!"struct Shelf_{s}x \{ int k; {t} view; }"], body := fun s _ v => ["{", s!"    Shelf_{s}x shelf = Shelf_{s}x\{k: 1, view: {v "&toks[0]"}};", "}"], ends := 1 },
  { tag := "array", body := fun _ t v => ["{", s!"    {t}[2] views = [{v "&toks[0]"}, {v "&toks[1]"}];", "}"], ends := 2 },
  { tag := "vector", imports := ["std::collections::vector::Vector"], body := fun _ t v => ["{", s!"    Vector<{t}> views();", s!"    {t} view = {v "&toks[0]"};", "    views.push(move view);", "}"], ends := 1 },
  { tag := "returned", decls := fun s t _ => [s!"{t} pass_{s}({t} view) \{ return move view; }"], body := fun s t v => ["{", s!"    {t} first = {v "&toks[0]"};", s!"    {t} view = pass_{s}(move first);", "}"], ends := 1 } ]

def check (name : String) (sh : Shape) (e : Elem) (body : String × (String → Option String → String)) (pl : Place) (k : Nat) : ExecCase :=
  let t := viewTy sh e name
  let v := fun (p : String) => s!"{t}\{{sh.init p (toString k)}}"
  let ty := e.ty name
  let fn := "\n".intercalate ([s!"void work_{name}() \{", s!"    {ty}[3] toks = [{e.make name 1}, {e.make name 2}, {e.make name 3}];"] ++ (pl.body name t v).map ("    " ++ ·) ++
    [s!"    {ty}* first = &toks[0];", s!"    println(\"\{ends_{name}} \{drops_{name}} \{{e.read "first"}}\");", "}"])
  { name, imports := pl.imports, decls := viewDecls sh e body name ++ pl.decls name t (v "&toks[0]") ++ [fn], body := [s!"work_{name}();", s!"println(\"\{ends_{name}} \{drops_{name}}\");"]
    expect := [.exact s!"{pl.ends} 0 {e.shown 1}" "本体を実行した回数、借りた値を破棄した回数、借りた値", .exact s!"{pl.ends} 3" "本体を実行した回数と、値の持ち主が破棄された後の回数"] }

def counts : String × (String → Option String → String) := bodies.headD default
def block : Place := places.headD { tag := "", body := fun _ _ _ => [], ends := 0 }
def chosen : List Shape := shapes.filter fun sh => ["data_size", "data_size_cap", "items_size"].contains sh.tag

def cases : List ExecCase :=
  (shapes.flatMap fun sh => [0, 1, 2, 3].map fun k => check s!"layout_{sh.tag}_{k}" sh token counts block k) ++
  (chosen.flatMap fun sh => (places.drop 1).map fun pl => check s!"layout_{sh.tag}_at_{pl.tag}" sh token counts pl 2) ++
  ((chosen.filter fun sh => sh.tag != "items_size").flatMap fun sh => (bodies.drop 1).map fun b => check s!"layout_{sh.tag}_body_{b.1}" sh token b block 2) ++
  (chosen.flatMap fun sh => elems.map fun e => check s!"layout_{sh.tag}_of_{e.tag}" sh e counts block 2)

def batches (_ : Gen.Level) (_ : Nat) : List Batch := [{ name := "layout", cases }]

def item : Item := { id := "CM-LIFE-06", minCases := 102, exec := batches }

#guard item.minCases == cases.length
#guard (Gen.dedup (cases.map (·.name))).length == cases.length

end CmVerify.Items.Cm.Life06Layout
