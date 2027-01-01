import CmVerify.Items.Cm.Call06.Base

/-!
# CM-CALL-06 の、メソッドの表の検査

- `slots_` — メソッドの数を変えたインターフェースを、メソッドを違う順番に書いた3つの型で実装し、全てのメソッドを全ての型で呼ぶ
- `shared_names_` — 同じ名前のメソッドを違う順番で宣言する2つのインターフェースを、同じ引数で呼ぶ
- `interfaces_` — 1つの構造体に複数のインターフェースを実装し、それぞれのインターフェースの型で呼ぶ

メソッドの戻り値は、型の番号とメソッドの番号と引数で決まるので、違う型の実装や、表の違う位置の関数を呼ぶと、値が変わる。
-/

namespace CmVerify.Items.Cm.Call06

open CmVerify.Gen
open CmVerify.Spec

/-- メソッドの名前（前方一致する名前と、宣言の順と違う辞書順を含む） -/
def slotNames : List String := [
  "size", "size_all", "siz", "run", "area", "zeta", "get_value", "get", "value", "omega", "b", "a", "close_all", "close", "mid", "alpha"]

/-- 並べ替え（種から決まる、番号の並び） -/
def shuffle (n seed : Nat) : List Nat := Id.run do
  let mut rest := List.range n
  let mut out : List Nat := []
  let mut x := seed
  for _ in List.range n do
    x := lcgNext x
    let i := x / 65536 % rest.length
    out := out ++ [rest.getD i 0]
    rest := rest.eraseIdx i
  return out

#guard (shuffle 8 3).length == 8 && (dedup (shuffle 8 3)).length == 8

/-- 番号 `t` の型の、番号 `m` のメソッドの意味（`self` の `n` と引数 `k` から決まる値） -/
def slotMethod (t m : Nat) : Dispatch.Method Int Int String := Dispatch.reads fun n k => toString ((t + 1 : Nat) * 1000000 + (m : Nat) * 10000 + n * 100 + k)

/-- 型ごとの、`self` の `n` -/
def slotSelf (t : Nat) : Int := [7, 31, 58].getD t 0

/--
メソッドの表の検査の材料（`iface` を、番号 `0` から `2` の型で実装する）。

- `orders` は、型ごとの、メソッドを書く順番である
- `extra` は、インターフェースに無いメソッドを、間に書くかどうかである
-/
structure Table' where
  tag : String
  names : List String
  orders : List (List Nat)
  extra : Bool := false

namespace Table'

def ifaceName (t : Table') : String := "Iface_" ++ t.tag
def typeName (t : Table') (i : Nat) : String := s!"T{i}_{t.tag}"
def iface (t : Table') : Dispatch.Interface := { name := t.ifaceName, methods := t.names }

/-- 型の番号ごとの実装の意味 -/
def impl (t : Table') (i : Nat) : Dispatch.Impl Int Int String :=
  { table := { type := t.typeName i, iface := t.ifaceName }, methods := (t.orders.getD i []).map fun m => (t.names.getD m "", slotMethod i m) }

/-- 型の大きさを変えるための、`n` の前に置くフィールド -/
def pads : List String := ["", "tiny pad; ", "long pad1; long pad2; "]
def padValues : List String := ["", "pad: -1, ", "pad1: -1, pad2: -2, "]

def decls (t : Table') : List String :=
  [block s!"interface {t.ifaceName}" (t.names.map fun n => s!"int {n}(int k);")] ++
  (List.range 3).flatMap fun i =>
    let body := (t.orders.getD i []).flatMap fun m =>
      let name := t.names.getD m ""
      (if t.extra then [block s!"int only_{name}(int k)" ["return -1;"]] else []) ++
      [block s!"int {name}(int k)" [s!"if (k > 9999) \{ return self.{name}(k - 10000); }", s!"return {(i + 1) * 1000000 + m * 10000} + self.n * 100 + k;"]]
    [s!"struct {t.typeName i} \{ {pads.getD i ""}int n; }", block s!"impl {t.typeName i} for {t.ifaceName}" body]

/-- 型の番号から、インターフェース値を作る関数 -/
def picker (t : Table') : String :=
  block s!"{t.ifaceName} pick_{t.tag}(int k)" (
    [s!"if (k > 99) \{ return pick_{t.tag}(k - 100); }"] ++
    ((List.range 2).map fun i => s!"if (k == {i}) \{ {t.typeName i} p{i} = {t.typeName i}\{{padValues.getD i ""}n: {slotSelf i}}; return p{i}; }") ++
    [s!"{t.typeName 2} p2 = {t.typeName 2}\{{padValues.getD 2 ""}n: {slotSelf 2}};", "return p2;"])

/-- 型 `i` の値を持つ状態から、全てのメソッドを、宣言の順に、違う引数で呼んだ結果 -/
def outputs (t : Table') (i : Nat) : List String :=
  let ops := .step (.upcastValue 0 (t.impl i).table) :: (t.names.zipIdx.map fun (n, m) => Dispatch.Op.invoke 0 n (m + 1 : Nat))
  ((Dispatch.run ((List.range 3).map t.impl) { cells := [slotSelf i] } ops).map (·.1)).getD []

/-- 呼び出しを、4つずつ1行に出力する -/
def rows (call : String → Nat → String) (names : List String) (outs : List String) : List String × List String :=
  let calls := names.zipIdx.map fun (n, m) => hole (call n (m + 1))
  let split := fun (xs : List String) => (List.range ((xs.length + 3) / 4)).map fun r => " ".intercalate ((xs.drop (r * 4)).take 4)
  ((split calls).map say, split outs)

/-- 実行のときに決まる型の値で呼ぶ検査 -/
def dynamic (t : Table') : ExecCase :=
  let (code, _) := rows (fun n k => s!"v.{n}({k})") t.names []
  { name := "slots_" ++ t.tag, decls := t.decls ++ [t.picker]
    body := ["for (int i = 0; i < 3; i++) {", s!"    {t.ifaceName} v = pick_{t.tag}(i);"] ++ code.map ("    " ++ ·) ++ ["}"]
    expect := lines ((List.range 3).flatMap fun i => (rows (fun _ _ => "") t.names (t.outputs i)).2) }

/-- 型がソースから分かる値とポインタで呼ぶ検査 -/
def known (t : Table') : ExecCase :=
  { name := "slots_known_" ++ t.tag, decls := t.decls
    body := (List.range 3).flatMap fun i =>
      let ty := t.typeName i
      [s!"{ty} o{i} = {ty}\{{padValues.getD i ""}n: {slotSelf i}};"] ++
      (if i % 2 == 0 then [s!"{t.ifaceName} v{i} = o{i};"] else [s!"{t.ifaceName}* v{i} = &o{i};"]) ++
      (rows (fun n k => (if i % 2 == 0 then s!"v{i}." else s!"v{i}->") ++ s!"{n}({k})") t.names []).1
    expect := lines ((List.range 3).flatMap fun i => (rows (fun _ _ => "") t.names (t.outputs i)).2) }

end Table'

/-- メソッドの数と、書く順番の組 -/
def tables : List Table' := [
  { tag := "one", names := slotNames.take 1, orders := [[0], [0], [0]] },
  { tag := "two", names := slotNames.take 2, orders := [[0, 1], [1, 0], [0, 1]] },
  { tag := "three", names := slotNames.take 3, orders := [[0, 1, 2], [2, 1, 0], [1, 2, 0]] },
  { tag := "three_more", names := slotNames.take 3, orders := [[2, 0, 1], [0, 2, 1], [1, 0, 2]], extra := true },
  { tag := "eight", names := slotNames.take 8, orders := [List.range 8, (List.range 8).reverse, shuffle 8 11] },
  { tag := "eight_more", names := slotNames.take 8, orders := [shuffle 8 12, shuffle 8 13, shuffle 8 14], extra := true },
  { tag := "sixteen", names := slotNames, orders := [shuffle 16 21, shuffle 16 22, shuffle 16 23] }]

-- どの実装も、宣言の全てのメソッドを持ち、メソッドの表は、書く順番によらず、宣言の順に並ぶ
#guard tables.all fun t => (List.range 3).all fun i =>
  (t.impl i).conforms t.iface && ((t.impl i).slots t.iface).map (Option.map fun m => (m 0 0).1) == (List.range t.names.length).map fun m => some (slotMethod i m 0 0).1

/-! ## 同じ名前のメソッドを持つインターフェース -/

/-- 同じ名前と型のメソッドを、違う順番で宣言する2つのインターフェース -/
def sharedNames : ExecCase :=
  let names := [["open", "size", "tag"], ["tag", "open", "size"]]
  let value := fun (t : Nat) (n : String) => (t + 1) * 1000 + ((["size", "tag", "open"].idxOf n) + 1) * 100
  { name := "shared_names"
    decls := (names.zipIdx.flatMap fun (ns, t) => [
      block s!"interface Named{t}" (ns.map fun n => s!"int {n}(int k);"), s!"struct Shared{t} \{ long pad; int n; }",
      block s!"impl Shared{t} for Named{t}" (["size", "tag", "open"].map fun n => block s!"int {n}(int k)" [s!"if (k > 9999) \{ return self.{n}(k - 10000); }", s!"return {value t n} + self.n + k;"])]) ++
      [block "int both_named(Named0 x, Named1 y)" ["if (x.size(0) == 0) { return both_named(x, y); }", "return x.tag(1) * 10000 + y.tag(2);"]]
    body := ["Shared0 s0 = Shared0{pad: -1, n: 10};", "Shared1 s1 = Shared1{pad: -1, n: 20};", "Named0 v0 = s0;", "Named1 v1 = s1;",
      say "{v0.open(1)} {v0.size(2)} {v0.tag(3)}", say "{v1.open(1)} {v1.size(2)} {v1.tag(3)}", say "{both_named(v0, v1)}"]
    expect := lines [s!"{value 0 "open" + 11} {value 0 "size" + 12} {value 0 "tag" + 13}", s!"{value 1 "open" + 21} {value 1 "size" + 22} {value 1 "tag" + 23}",
      s!"{(value 0 "tag" + 11) * 10000 + value 1 "tag" + 22}"] }

/-! ## 複数のインターフェース -/

/-- 複数のインターフェースを実装する構造体の、共有する状態（`n` と `t`） -/
structure Many where
  n : Int
  t : Int

/-- 3つのインターフェースの実装の意味 -/
def manyImpls : List (Dispatch.Impl Many Int String) :=
  let at' := fun (i : String) => ({ type := "Many", iface := i } : Upcast.Table)
  [ { table := at' "Coded", methods := [("title", Dispatch.reads fun s _ => s!"many{s.n}"), ("code", Dispatch.reads fun s k => toString (s.n * 10 + k))] },
    { table := at' "Summed", methods := [("push", fun s k => ("", { s with t := s.t + k })), ("total", Dispatch.reads fun s _ => toString s.t)] },
    { table := at' "Ready", methods := [("ready", Dispatch.reads fun s k => toString (decide (s.t > k)))] }]

def manyDecls : List String := [
  block "interface Coded" ["int code(int k);", "string title();"], block "interface Summed" ["long total();", "void push(long v);"], block "interface Ready" ["bool ready(long limit);"],
  "struct Many { int n; long t; }", block "impl Many for Summed" [block "void push(long v)" ["self.t = self.t + v;"], block "long total()" ["return self.t;"]],
  block "impl Many for Coded" [block "string title()" ["return \"many{self.n}\";"], block "int code(int k)" ["return self.n * 10 + k;"]],
  block "impl Many for Ready" [block "bool ready(long limit)" ["return self.t > limit;"]]]

/-- 1つの構造体を、3つのインターフェースの型で使う検査（`pointer` のときは、同じ変数を指すポインタで使う） -/
def interfacesCase (pointer : Bool) : ExecCase :=
  let up := fun (i : String) => let t : Upcast.Table := { type := "Many", iface := i }; if pointer then .upcastPointer 0 t else .upcastValue 0 t
  let ops : List (Dispatch.Op Many Int) := [.step (up "Coded"), .step (up "Summed"), .step (up "Ready"),
    .invoke 2 "ready" 10, .invoke 1 "push" 5, .invoke 1 "total" 0, .invoke 2 "ready" 10, .invoke 0 "code" 4, .invoke 0 "title" 0]
  let r := (Dispatch.run manyImpls { cells := [{ n := 3, t := 9 }] } ops).map fun (rs, s) => (rs, (s.cells.map (·.t)).headD 0)
  let (rs, last) := r.getD ([], 0)
  let get := fun i => rs.getD i "規定しない"
  let c := fun (v m : String) => v ++ (if pointer then "->" else ".") ++ m
  let ty := fun (i : String) => i ++ (if pointer then "*" else "")
  let e := if pointer then "&m" else "m"
  { name := "interfaces_" ++ (if pointer then "pointer" else "value"), decls := manyDecls
    body := ["Many m = Many{n: 3, t: 9};", s!"{ty "Coded"} as_coded = {e};", s!"{ty "Summed"} as_summed = {e};", s!"{ty "Ready"} as_ready = {e};",
      say (hole (c "as_ready" "ready(10)")), c "as_summed" "push(5);", say (hole (c "as_summed" "total()") ++ " " ++ hole (c "as_ready" "ready(10)")),
      say (hole (c "as_coded" "code(4)") ++ " " ++ hole (c "as_coded" "title()")), say "{m.t}"]
    expect := lines [get 0, s!"{get 2} {get 3}", s!"{get 4} {get 5}", toString last] }

/-- メソッドの表の検査の全て -/
def slotCases : List ExecCase := tables.map (·.dynamic) ++ tables.map (·.known) ++ [sharedNames, interfacesCase false, interfacesCase true]

end CmVerify.Items.Cm.Call06
