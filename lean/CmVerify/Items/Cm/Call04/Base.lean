import CmVerify.Item
import CmVerify.Spec.FnPtr.Test

/-!
# CM-CALL-04 の検査を作る部品

- 番号の付いた4つの関数と、その関数を指す値の書き方（`Writing`）
- 関数ポインタの置き場所（`Place`）
- `CmVerify/Spec/FnPtr.lean` の文から求めた、呼び出した関数の並びを、期待する行にする関数

どの関数も `v * 10 + 番号` を返す。
呼び出しの結果を次の呼び出しへ渡すと、呼び出した関数の番号が、10進の桁として順に残る。
-/

namespace CmVerify.Items.Cm.Call04

open CmVerify.Gen
open CmVerify.Spec.FnPtr

/-- 文の並びを1段下げる -/
def indent (ls : List String) : List String := ls.map ("    " ++ ·)

/-- 関数の定義 -/
def fn (head : String) (body : List String) : String := "\n".intercalate ([head ++ " {"] ++ indent body ++ ["}"])

/-- 補間の中に式 `e` を書く -/
def hole (e : String) : String := "{" ++ e ++ "}"

/-- 1行を出力する文（`text` は、補間を含むCmの文字列の中身） -/
def say (text : String) : String := "println(\"" ++ text ++ "\");"

/-- 波括弧で囲んだ文 -/
def braces (head : String) (body : List String) (tail : String := "") : List String := [head ++ " {"] ++ indent body ++ ["}" ++ tail]

/-! ## 番号の付いた関数 -/

/-- 関数ポインタの型の別名（`int*(int)` を直接書けない位置で使う） -/
def aliasDecl : String := "typedef Fn1 = int*(int);"

/-- 番号 `1` から `4` の関数 -/
def fnDecls : List String := [1, 2, 3, 4].map fun n => fn s!"int fn_{n}(int v)" [s!"return v * 10 + {n};"]

/-- 番号の関数を、呼び出した順に適用した値 -/
def digits (calls : List Nat) : Nat := chain (fun n x => x * 10 + n) calls 0

/-- 関数を指す値の書き方 -/
structure Writing where
  tag : String
  /-- トップレベルの宣言 -/
  decls : List String := []
  /-- 値を受け取る仮引数と、呼び出す側の実引数 -/
  params : List (String × String) := []
  /-- 番号の関数を指す値の式 -/
  expr : Nat → String
  deriving Inhabited

namespace Writing

/-- 関数の名前 -/
def name : Writing := { tag := "name", expr := fun n => s!"fn_{n}" }

/-- 関数の名前に `&` を付けた式 -/
def amp : Writing := { tag := "amp", expr := fun n => s!"&fn_{n}" }

/-- キャプチャしないラムダ -/
def lambda : Writing := { tag := "lambda", expr := fun n => s!"(int v) => v * 10 + {n}" }

/-- 仮引数で受け取った値 -/
def param : Writing := { tag := "param", params := [1, 2, 3, 4].map fun n => (s!"int*(int) given_{n}", s!"fn_{n}"), expr := fun n => s!"given_{n}" }

/-- グローバルの配列の要素 -/
def element : Writing := { tag := "element", decls := ["Fn1[4] fn_table = [fn_1, fn_2, fn_3, fn_4];"], expr := fun n => s!"fn_table[{n - 1}]" }

/-- グローバルの構造体のフィールド -/
def field : Writing :=
  { tag := "field"
    decls := ["struct FnBag { int*(int) f1; int*(int) f2; int*(int) f3; int*(int) f4; }", "FnBag fn_bag = FnBag{f1: fn_1, f2: fn_2, f3: fn_3, f4: fn_4};"]
    expr := fun n => s!"fn_bag.f{n}" }

/-- グローバル変数 -/
def global : Writing := { tag := "global", decls := [1, 2, 3, 4].map fun n => s!"Fn1 fn_global_{n} = fn_{n};", expr := fun n => s!"fn_global_{n}" }

/-- 関数ポインタを返す関数の結果 -/
def result : Writing :=
  { tag := "result", decls := [fn "Fn1 pick_fn(int n)" (([1, 2, 3].map fun n => s!"if (n == {n}) \{ return fn_{n}; }") ++ ["return fn_4;"])]
    expr := fun n => s!"pick_fn({n})" }

/-- 受け取った関数ポインタを、そのまま返す関数の結果 -/
def passed : Writing := { tag := "passed", decls := [fn "Fn1 keep_fn(int*(int) kept)" ["return kept;"]], expr := fun n => s!"keep_fn(fn_{n})" }

/-- `void*` の値を、関数ポインタの型へキャストした値 -/
def cast : Writing :=
  { tag := "cast", decls := ["const void*[4] fn_raw = [&fn_1, &fn_2, &fn_3, &fn_4];"], expr := fun n => s!"fn_raw[{n - 1}] as Fn1" }

/-- 値が、関数の名前（ラムダを含む）かどうか -/
def isName (w : Writing) : Bool := ["name", "amp", "lambda"].contains w.tag

end Writing

/-- 値の書き方の全て -/
def writings : List Writing :=
  [.name, .amp, .lambda, .param, .element, .field, .global, .result, .passed, .cast]

/-! ## 置き場所 -/

/-- 関数ポインタの置き場所 -/
structure Place where
  tag : String
  /-- トップレベルの宣言（`id` は、検査ごとに違う語） -/
  decls : (id : String) → List String := fun _ => []
  /-- 値を実引数で渡す場所（仮引数）のときの、仮引数の宣言 -/
  given : Option String := none
  /-- 場所を作って、最初の値（式 `e`）を入れる文 -/
  start : (id e : String) → List String := fun _ _ => []
  /-- 場所を表す式（代入の左辺と、値の読み出しに書く） -/
  expr : (id : String) → String
  /-- 束ねずに呼べるかどうか（配列の要素は、変数へ束ねてから呼ぶ） -/
  direct : Bool := true
  /-- 両隣の値を出力する文と、期待する行 -/
  around : (id : String) → List String × List String := fun _ => ([], [])
  deriving Inhabited

/-- 関数ポインタのフィールドを、ほかのフィールドで挟んだ構造体 -/
def holderDecl : String := "struct Holder { long before; int*(int) f; long after; }"

/-- `Holder` の値の式 -/
def holder (e : String) (k : Nat) : String := s!"Holder\{before: {k}, f: {e}, after: {k + 1}}"

/-- 両隣のフィールドを出力する文と、期待する行 -/
def holderAround (p : String) (k : Nat) : List String × List String := ([say (hole s!"{p}.before" ++ " " ++ hole s!"{p}.after")], [s!"{k} {k + 1}"])

/-- 両隣の要素（関数 `3` と `4`）を呼び出して、結果を出力する文と、期待する行 -/
def elementAround (left right : String) : List String × List String :=
  ([s!"int*(int) left = {left};", s!"int*(int) right = {right};", say "{left(7)} {right(8)}"], ["73 84"])

namespace Place

def local' : Place := { tag := "local", start := fun _ e => [s!"int*(int) f = {e};"], expr := fun _ => "f" }

def aliased : Place := { tag := "aliased", start := fun _ e => [s!"Fn1 f = {e};"], expr := fun _ => "f" }

def param : Place := { tag := "param", given := some "int*(int) f", expr := fun _ => "f" }

/-- `static` 変数（宣言の初期化子は1回しか動かないので、最初の値は代入で入れる） -/
def static : Place := { tag := "static", start := fun _ e => [s!"static Fn1 kept_f = fn_4;", s!"kept_f = {e};"], expr := fun _ => "kept_f" }

def global : Place := { tag := "global", decls := fun id => [s!"Fn1 g_{id} = fn_4;"], start := fun id e => [s!"g_{id} = {e};"], expr := fun id => s!"g_{id}" }

def field : Place :=
  { tag := "field", decls := fun _ => [holderDecl], start := fun _ e => [s!"Holder h = {holder e 71};"], expr := fun _ => "h.f", around := fun _ => holderAround "h" 71 }

def nested : Place :=
  { tag := "nested", decls := fun _ => [holderDecl, "struct Shelf { long first; Holder h; long last; }"]
    start := fun _ e => [s!"Shelf s = Shelf\{first: 61, h: {holder e 63}, last: 65};"], expr := fun _ => "s.h.f"
    around := fun _ => ([say "{s.first} {s.h.before} {s.h.after} {s.last}"], ["61 63 64 65"]) }

/-- 構造体へのポインタを通したフィールド -/
def arrow : Place :=
  { tag := "arrow", decls := fun _ => [holderDecl], start := fun _ e => [s!"Holder h = {holder e 71};", "Holder* p = &h;"], expr := fun _ => "p->f"
    around := fun _ => holderAround "h" 71 }

/-- 固定長配列の要素（定数の添字） -/
def element : Place :=
  { tag := "element", start := fun _ e => [s!"int*(int)[3] fs = [fn_3, {e}, fn_4];"], expr := fun _ => "fs[1]", direct := false, around := fun _ => elementAround "fs[0]" "fs[2]" }

/-- 固定長配列の要素（変数の添字） -/
def indexed : Place :=
  { tag := "indexed", start := fun _ e => [s!"int*(int)[3] fs = [fn_3, {e}, fn_4];", "int at_f = 1;"], expr := fun _ => "fs[at_f]", direct := false
    around := fun _ => elementAround "fs[at_f - 1]" "fs[at_f + 1]" }

/-- 構造体の配列の、要素のフィールド -/
def elementField : Place :=
  { tag := "element_field", decls := fun _ => [holderDecl], start := fun _ e => [s!"Holder[2] hs = [{holder "fn_3" 51}, {holder e 53}];"], expr := fun _ => "hs[1].f"
    around := fun _ => ([say "{hs[0].f(7)} {hs[0].before} {hs[0].after} {hs[1].before} {hs[1].after}"], ["73 51 52 53 54"]) }

/-- 構造体の配列の、変数の添字で選んだ要素のフィールド -/
def indexedField : Place :=
  { tag := "indexed_field", decls := fun _ => [holderDecl], start := fun _ e => [s!"Holder[2] hs = [{holder "fn_3" 51}, {holder e 53}];", "int at_f = 1;"], expr := fun _ => "hs[at_f].f"
    around := fun _ => ([say "{hs[at_f - 1].f(7)} {hs[0].before} {hs[0].after} {hs[1].before} {hs[1].after}"], ["73 51 52 53 54"]) }

/-- 構造体の中の、固定長配列の要素 -/
def fieldElement : Place :=
  { tag := "field_element", decls := fun _ => ["struct Rack { long before; int*(int)[2] fs; long after; }"]
    start := fun _ e => [s!"Rack r = Rack\{before: 41, fs: [fn_3, {e}], after: 42};"], expr := fun _ => "r.fs[1]", direct := false
    around := fun _ => (["int*(int) left = r.fs[0];", say "{left(7)} {r.before} {r.after}"], ["73 41 42"]) }

def globalField : Place :=
  { tag := "global_field", decls := fun id => [holderDecl, s!"Holder g_{id} = {holder "fn_4" 71};"], start := fun id e => [s!"g_{id}.f = {e};"], expr := fun id => s!"g_{id}.f"
    around := fun id => holderAround s!"g_{id}" 71 }

def globalElement : Place :=
  { tag := "global_element", decls := fun id => [s!"Fn1[3] g_{id} = [fn_3, fn_1, fn_4];"], start := fun id e => [s!"g_{id}[1] = {e};"], expr := fun id => s!"g_{id}[1]", direct := false
    around := fun id => elementAround s!"g_{id}[0]" s!"g_{id}[2]" }

/-- 名前空間の変数（外から、名前空間の名前で修飾して使う） -/
def spaced : Place :=
  { tag := "namespace", decls := fun id => ["\n".intercalate (braces s!"namespace ns_{id}" ["long before = 71;", "Fn1 f = fn_4;", "long after = 72;"])]
    start := fun id e => [s!"ns_{id}::f = {e};"], expr := fun id => s!"ns_{id}::f"
    around := fun id => ([say (hole s!"ns_{id}::before" ++ " " ++ hole s!"ns_{id}::after")], ["71 72"]) }

/-- 名前空間の変数を、ローカル変数へ束ねてから呼ぶ形 -/
def spacedBound : Place := { spaced with tag := "namespace_bound", direct := false }

/-- 関数の名前を代入しても、変数の場所がメモリに残る場所かどうか（ローカル変数と仮引数のほか） -/
def memory (p : Place) : Bool := !["local", "aliased", "param"].contains p.tag

end Place

/-- 置き場所の全て -/
def places : List Place :=
  [.local', .aliased, .param, .static, .global, .field, .nested, .arrow, .element, .indexed, .elementField, .indexedField, .fieldElement, .globalField, .globalElement, .spaced, .spacedBound]

/-- 名前で選んだ置き場所 -/
def placesOf (tags : List String) : List Place := tags.map fun t => (places.find? (·.tag == t)).getD default

/-! ## 1つの置き場所を使う検査 -/

/-- 場所へ、式 `e` の値を代入する文 -/
def Place.put (p : Place) (id e : String) : String := s!"{p.expr id} = {e};"

/-- 場所の関数を呼び出して、結果を `acc` に入れる文（`path` は、束ねる変数の名前を分ける語） -/
def Place.use (p : Place) (id path : String) : List String :=
  if p.direct then [s!"acc = {p.expr id}(acc);"] else [s!"int*(int) got_{path} = {p.expr id};", s!"acc = got_{path}(acc);"]

/-- 場所 `0` へ、番号の関数を代入する文 -/
def to (n : Nat) : Stmt := .assign 0 (.name n)

/-- 文の並び -/
def block (ss : List Stmt) : Stmt := ss.foldr .seq .skip

/--
入力の数 `k` を受け取る関数を作り、入力ごとに呼び出して、呼び出した関数の番号の並びを照合する検査。

- `first` は、最初に入れておく値の式と、その関数の番号である
- `lines` は、関数の本体の文で、`meaning` は、同じ文の意味（最初の値を入れた後から）である
- 関数は、自分を呼ぶ枝（使う実引数では通らない）を持つので、入力の数は、実行のときに決まる
-/
def runCase (name : String) (p : Place) (ws : List Writing) (first : String × Nat) (inputs : List Nat) (lines : List String) (meaning : Stmt)
    (what : String := "呼び出した関数の番号の並び") : ExecCase :=
  let extra := dedup (ws.flatMap (·.params))
  let own := match p.given with | some d => [(d, first.1)] | none => []
  let params := own ++ extra
  let inner := own.map (fun _ => "f") ++ extra.map fun (d, _) => (d.splitOn " ").getLastD ""
  let head := s!"int run_{name}({", ".intercalate (["int deep", "int k"] ++ params.map (·.1))})"
  let again := s!"if (deep > 99) \{ return run_{name}({", ".intercalate (["deep - 100", "k"] ++ inner)}); }"
  let (seen, seenLines) := p.around name
  let results := inputs.map fun k => (k, called (fun _ => some first.2) k meaning)
  { name
    decls := dedup ([aliasDecl] ++ fnDecls ++ ws.flatMap (·.decls) ++ p.decls name ++
      [fn head ([again] ++ (if p.given.isSome then [] else p.start name first.1) ++ ["int acc = 0;"] ++ lines ++ seen ++ ["return acc;"])])
    body := (inputs.zipIdx).flatMap fun (k, i) => [s!"int r{i} = run_{name}({", ".intercalate (["0", toString k] ++ params.map (·.2))});", say (s!"k={k} " ++ hole s!"r{i}")]
    expect := if results.any (·.2.isNone) then [] else
      results.flatMap fun (k, calls) => seenLines.map (.exact · "両隣の値") ++ [.exact s!"k={k} {digits (calls.getD [])}" what] }

/-- `n` 個ずつのまとまりに分ける -/
partial def grouped (name : String) (n : Nat) (cs : List ExecCase) : List Batch := go 1 cs
where
  go (i : Nat) (cs : List ExecCase) : List Batch := if cs.isEmpty then [] else { name := s!"{name}-{i}", cases := cs.take n } :: go (i + 1) (cs.drop n)

end CmVerify.Items.Cm.Call04
