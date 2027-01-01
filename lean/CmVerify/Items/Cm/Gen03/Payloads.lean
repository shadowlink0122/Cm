import CmVerify.Items.Cm.Gen03.Enums

/-!
# CM-GEN-03 の、ペイロードに入れた特殊化の検査

`Option`、`Result`、利用者が定義したジェネリックなenumのペイロードに、ほかの特殊化（構造体とenum）を入れて、`match` とメソッドで取り出す。

enumの値は、値を仮引数で受けて包む関数で作る（包む式へ、リテラルや構築の式を直接書く形は、`direct_` だけで確かめる）。

- `enum_`: 構築、複製、代入、関数の受け渡しの後の、`match` による取り出し
- `open_`: `is_some`、`unwrap`、`unwrap_or` などのメソッド
- `try_`: `?` による取り出しと、早期の `return`
- `at_array_`、`at_slice_`、`at_set_`、`at_static_`、`at_pointer_`: 固定長配列、スライス、スライスの要素への代入、`static` の変数、ポインタの先
- `inline_`: 構築した関数の中で、`match` を入れ子にして取り出す
- `wrap_`: ジェネリック関数の中での、包む式と取り出す式
- `direct_`: 構築の式の入れ子と、ペイロードへ直接書いた構造体リテラル
-/

namespace CmVerify.Items.Cm.Gen03

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec.Generic (Ty)
open CmVerify.Spec.GenericNest (Nest Path)

/-- 構造体の特殊化をペイロードに入れた型 -/
def structPayloads : List Kind := [
  option (cellOf int), option (cellOf text), option (bothOf tiny long), option (cells long), option (cellOf (array "arr_int3" int 3)), option (bothOf (slice "ints" int) short),
  result (bothOf int text) text, result (cellOf short) (bothOf long double), result tiny (cells text), result int (cellOf l3),
  maybe (cellOf long), maybe (bothOf text li), choice (cellOf int) (cells double) ]

/-- enumの特殊化をペイロードに入れた型 -/
def enumPayloads : List Kind := [
  option (option int), option (option text), option (option li), option (option (option long)), result (option int) text, option (result int text), result (result int text) long,
  result (result long li) (option text), option (option (cellOf int)), result (option (bothOf int text)) (cellOf long), maybe (maybe int), maybe (option long), option (choice tiny l3), choice (maybe text) (result short double) ]

/-- 入れ子でない型（対照） -/
def flatPayloads : List Kind := [option int, option text, option l3, result int text, result li short, maybe long, choice double text]

def payloads : List Kind := flatPayloads ++ structPayloads ++ enumPayloads

/-! ## 検査 -/

private def withKeep (k : Kind) : List String := k.uses ++ [keepDecl k]

def enumCase (k : Kind) : ExecCase := written ("enum_" ++ k.tag)
  (dedup (withKeep k))
  [s!"{k.ty} a = {k.lit 5};", s!"{k.ty} b = {k.lit 7};", say (k.view "a"), say (k.view "b"),
    s!"{k.ty} c = a;", s!"a = {kept k 6};", s!"b = c;", say (k.view "a"), say (k.view "b"), say (k.view "c"),
    s!"c = {kept k 11};", say (k.view "b"), say (k.view "c")]
  [k.shown 5, k.shown 7, k.shown 6, k.shown 5, k.shown 5, k.shown 5, k.shown 11]

/-- 1つ目のバリアントのペイロードの型 -/
private def payloadOf (ks : List Kind) (k : Kind) : Kind :=
  match k.spec with
  | .app _ a | .app2 _ a _ => (ks.find? (·.spec == a)).getD default
  | _ => default

/-- ペイロードになる型の表 -/
def inside : List Kind := [
  int, text, l3, li, long, double, cellOf int, cellOf text, bothOf tiny long, cells long, cellOf (array "arr_int3" int 3), bothOf (slice "ints" int) short, bothOf int text, cellOf short, tiny,
  cellOf long, bothOf text li, option int, option text, option li, option (option long), result int text, result long li, option (cellOf int), option (bothOf int text), maybe int, maybe text, option long, choice tiny l3 ]

private def isOption (k : Kind) : Bool := k.tag.startsWith "o_"

/-- 組み込みのメソッドと `?` を持つ型（`Option` と `Result`）かどうか -/
def opens (k : Kind) : Bool := isOption k || k.tag.startsWith "r_"

def openCase (k : Kind) : ExecCase :=
  let e := payloadOf inside k
  let (good, bad) := if isOption k then ("is_some", "is_none") else ("is_ok", "is_err")
  written ("open_" ++ k.tag) (dedup (withKeep k ++ withKeep e))
    [s!"{k.ty} a = {k.lit 5};", s!"{k.ty} b = {k.lit 7};", "println(\"{a." ++ good ++ "()} {a." ++ bad ++ "()} {b." ++ good ++ "()} {b." ++ bad ++ "()}\");",
      s!"{e.ty} p = a.unwrap();", say (e.view "p"), s!"{e.ty} other = {kept e 9};", s!"{e.ty} q = a.unwrap_or(other);", say (e.view "q"),
      s!"{e.ty} r = b.unwrap_or(other);", say (e.view "r"), s!"{e.ty} s = a.expect(\"no value\");", say (e.view "s")]
    ["true false false true", e.shown 5, e.shown 5, e.shown 9, e.shown 5]

def tryCase (k : Kind) : ExecCase :=
  let e := payloadOf inside k
  let wrap := if isOption k then "Option::Some" else "Result::Ok"
  written ("try_" ++ k.tag)
    (dedup (k.uses ++ e.uses ++ [fn s!"{k.ty} step_{k.tag}({k.ty} o, bool swap, {e.ty} other)" [s!"{e.ty} p = o?;", say ("in " ++ e.view "p"), s!"if (swap) \{ p = other; }", s!"return {wrap}(p);"]]))
    [s!"{k.ty} a = step_{k.tag}({k.lit 5}, false, {e.lit 9});", say (k.view "a"), s!"{k.ty} b = step_{k.tag}({k.lit 5}, true, {e.lit 9});", say (k.view "b"),
      s!"{k.ty} c = step_{k.tag}({k.lit 7}, true, {e.lit 9});", say (k.view "c")]
    ["in " ++ e.shown 5, k.shown 5, "in " ++ e.shown 5, (k.shown 5).replace (e.shown 5) (e.shown 9), k.shown 7]

/-- 直後に `[]`、`[3]`、`*` を続けるときの、型の名前 -/
private def spacedTy (k : Kind) : String := (k.ty.replace ">>" "> >").replace ">>" "> >"

/-- 固定長配列、スライス、`static` の変数、ポインタの先に置く（`set` は、スライスの要素への代入） -/
def atCases (k : Kind) : List ExecCase :=
  let ab := [s!"{k.ty} a = {k.lit 5};", s!"{k.ty} b = {k.lit 7};"]
  let read := fun (x : String) (n : Nat) => (List.range n).map fun i => say (k.view s!"{x}[{i}]")
  let one := fun (name : String) (body : List String) (ns : List Nat) => written s!"at_{name}_{k.tag}" (dedup (withKeep k)) (ab ++ body) (ns.map k.shown)
  [one "array" ([s!"{spacedTy k}[3] xs = [a, b, a];", s!"xs[1] = {kept k 6};"] ++ read "xs" 3) [5, 6, 5],
    one "slice" ([s!"{spacedTy k}[] xs = [];", "xs.push(b);", "xs.push(a);", s!"xs.push({kept k 9});"] ++ read "xs" 3) [7, 5, 9],
    one "set" ([s!"{spacedTy k}[] xs = [];", "xs.push(b);", "xs.push(b);", "xs.push(b);", "xs[1] = a;"] ++ read "xs" 3) [7, 5, 7],
    one "static" [s!"static {k.ty} t;", "t = a;", say (k.view "t"), s!"t = {kept k 10};", say (k.view "t")] [5, 10],
    one "pointer" [s!"{spacedTy k}* p = &b;", say (k.view "*p"), "*p = a;", say (k.view "*p"), s!"*p = {kept k 11};", say (k.view "*p")] [7, 5, 11] ]

/-- `wrap_` で包む型 -/
def wrapped : List Kind := [int, text, tiny, double, li, shape, array "arr_int3" int 3, slice "ints" int, cellOf int, bothOf tiny long, option int, option (cellOf int), option (bothOf tiny long)]

/-- ジェネリック関数で、包んで取り出す -/
def wrapCase (e : Kind) : ExecCase :=
  let o := option e
  let oo := option o
  written ("wrap_" ++ e.tag) (dedup (withKeep e ++ oo.uses ++ [
      fn "<T> Option<T> wrap_once(T v)" ["return Option::Some(v);"],
      fn "<T> Option<Option<T>> wrap_twice(T v)" ["Option<T> inner = wrap_once(v);", "return Option::Some(inner);"],
      fn "<T> T open_twice(Option<Option<T>> o, T other)" [
        "match (o) {", "    Option::Some(i) => {", "        match (i) {", "            Option::Some(v) => { return v; }", "            Option::None => { return other; }", "        }", "    }",
        "    Option::None => { return other; }", "}", "return other;"] ]))
    [s!"{e.ty} v = {kept e 5};", s!"{e.ty} d = {kept e 8};", s!"{oo.ty} o = wrap_twice(v);", say (oo.view "o"), s!"{e.ty} r = open_twice(o, d);", say (e.view "r"),
      s!"{oo.ty} n = none_{oo.tag}();", s!"{e.ty} s = open_twice(n, d);", say (e.view "s")]
    [s!"some(some({e.shown 5}))", e.shown 5, e.shown 8]

/-- 構築した関数の中で、`match` を入れ子にして取り出す（名前、型、構築の式、外側と内側のアーム、残りのアーム） -/
def inlineCases : List ExecCase :=
  let one := fun (name : String) (k : Kind) (e outer inner innerRest outerRest : String) => written ("inline_" ++ name) (dedup k.uses)
    [s!"{k.ty} o = {e};", "match (o) {", s!"    {outer}(p) => \{", "        match (p) {", s!"            {inner}(q) => " ++ "{ println(\"{q}\"); }", s!"            {innerRest} => " ++ "{ println(\"empty\"); }", "        }", "    }",
      s!"    {outerRest} => " ++ "{ println(\"outside\"); }", "}"] ["1234567"]
  [one "option_option" (option (option int)) "Option::Some(Option::Some(1234567))" "Option::Some" "Option::Some" "Option::None" "Option::None",
    one "result_option" (result (option int) text) "Result::Ok(Option::Some(1234567))" "Result::Ok" "Option::Some" "Option::None" "Result::Err(e)",
    one "option_result" (option (result int text)) "Option::Some(Result::Ok(1234567))" "Option::Some" "Result::Ok" "Result::Err(e)" "Option::None",
    one "maybe_maybe" (maybe (maybe long)) "Maybe::Just(Maybe::Just(1234567 as long))" "Maybe::Just" "Maybe::Just" "Maybe::Nothing" "Maybe::Nothing"]

/-- 構築の式を入れ子に書く形と、ペイロードへ構造体リテラルを直接書く形（名前、型、式、出力する式、期待） -/
def directCases : List ExecCase :=
  let oi := option int
  let ooi := option oi
  let rot := result (option int) text
  let ot := option (option text)
  let mmi := maybe (maybe int)
  let ci := option (cellOf int)
  let cl := maybe (bothOf tiny long)
  let one := fun (name : String) (k : Kind) (e expect : String) => written ("direct_" ++ name) (dedup k.uses) [s!"{k.ty} o = {e};", say (k.view "o")] [expect]
  [one "option_option" ooi "Option::Some(Option::Some(1234567))" "some(some(1234567))", one "option_none" ooi "Option::Some(Option::None)" "some(none)",
    one "result_option" rot "Result::Ok(Option::Some(1234567))" "ok(some(1234567))", one "option_option_string" ot "Option::Some(Option::Some(\"deep\"))" "some(some([deep]))",
    one "maybe_maybe" mmi "Maybe::Just(Maybe::Just(1234567))" "just(just(1234567))", one "maybe_nothing" mmi "Maybe::Just(Maybe::Nothing)" "just(nothing)",
    one "cell_bare" ci "Option::Some(Cell{n: 7000000001, v: 8, z: 9})" "some(7000000001/8/9)", one "cell_given" ci "Option::Some(Cell<int>{n: 7000000001, v: 8, z: 9})" "some(7000000001/8/9)",
    one "both_given" cl "Maybe::Just(Both<tiny, long>{a: (5 as tiny), b: 7000000001})" "just(5/7000000001)" ]

end CmVerify.Items.Cm.Gen03
