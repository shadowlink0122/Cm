import CmVerify.Items.Cm.Gen03.Enums

/-!
# CM-GEN-03 の、型引数の入れ子の検査

特殊化を型引数にした型（`Cell<Cell<int>>`、`Both<Cell<A>, Cell<B>>` など）の値を、葉ごとに読み書きする。
葉ごとに違う値を入れるので、大きさや位置の取り違えは、どこかの葉の値の変化に現れる。

- `write_`: 初期化子なしの宣言のゼロ値、葉への代入、複製の独立性
- `literal_`、`given_`、`anon_`: 入れ子のリテラル（型引数なし、型引数つき、無名）
- `inner_`: 値の中の構造体を変数へ取り出して変え、書き戻す
- `pass_`: 値の仮引数、ポインタの仮引数、戻り値と、1段ずつ取り出すジェネリック関数
- `method_`: 特殊化を返すメソッドの連なりと、中の構造体のメソッド
- `static_`: 型引数を付けた静的メソッドの呼び出し
- `place_`: 構造体のフィールド、固定長配列とスライスの要素、`static` の変数、ポインタの先
-/

namespace CmVerify.Items.Cm.Gen03

open CmVerify.Gen
open CmVerify.Gen.Generic
open CmVerify.Spec.Generic (Ty)
open CmVerify.Spec.GenericNest (Nest Path)
open Build

/-! ## 入れ子の型の一覧 -/

private def cell (t : Ty) : Ty := .app "Cell" t
private def both (a b : Ty) : Ty := .app2 "Both" a b

/-- 入れ子の形（2つの葉の型から作る） -/
def forms : List (String × (Ty → Ty → Ty)) := [
  ("cc", fun a _ => cell (cell a)), ("ccc", fun a _ => cell (cell (cell a))), ("bcc", fun a b => both (cell a) (cell b)), ("cb", fun a b => cell (both a b)),
  ("bbb", fun a b => both (both a b) (both b a)), ("mix", fun a b => both (cell (both a b)) (cell (cell b))) ]

/-- 葉の型の組（大きさ、境界、値の渡し方が違うもの） -/
def pairs : List (Kind × Kind) := [
  (int, text), (tiny, long), (long, short), (double, bool), (text, record "li" [long, int]), (record "li" [long, int], tiny), (array "arr_int3" int 3, int),
  (slice "ints" int, long), (tone, ulong), (shape, int), (char, float), (ref, short), (record "l3" [long, ulong, long], uint), (ushort, record "f2" [float, float]),
  (option int, short), (long, result int text) ]

/-- 1つの形と、葉の型の組から作る型 -/
def nest (form : String × (Ty → Ty → Ty)) (a b : Kind) : Nested := { tag := s!"{form.1}_{a.tag}_{b.tag}", ty := form.2 a.spec b.spec, known := [a, b] ++ scalars }

/-- 検査に使う入れ子の型（葉が1種類の形は、1つ目の型だけを使う） -/
def nests : List Nested := forms.flatMap fun f => pairs.map fun (a, b) => nest f a b

/-! ## 検査 -/

def writeCase (t : Nested) : ExecCase := check ("write_" ++ t.tag) t.decls do
  declare t "x"
  display t "x" "x"
  fill t "x" "x" 5
  bind t "y" "x" (← look "x")
  for ((p, _), i) in t.leaves.zipIdx do if i % 2 == 0 then put t "y" "y" p (20 + i) true
  display t "x" "x"
  display t "y" "y"

def literalCase (style : Style) (name : String) (t : Nested) : ExecCase := check (name ++ "_" ++ t.tag) t.decls do
  make t "x" 5 style
  make t "y" 21 style true
  display t "x" "x"
  display t "y" "y"

def innerCase (t : Nested) : ExecCase := check ("inner_" ++ t.tag) t.decls do
  make t "x" 5
  for (p, i) in t.inners.zipIdx do
    let part := (t.at? p).getD default
    load t s!"i{i}" "x" "x" p
    fill part s!"i{i}" s!"i{i}" (24 + i) true
    display t "x" "x"
    save "x" "x" p s!"i{i}"
    display part s!"i{i}" s!"i{i}"
    display t "x" "x"

/-- 1段ずつ取り出すジェネリック関数と、1段包むジェネリック関数 -/
private def openers : List String := [
  "<T> T open_cell(Cell<T> c) { return c.v; }", "<S, T> S open_left(Both<S, T> p) { return p.a; }", "<S, T> T open_right(Both<S, T> p) { return p.b; }",
  "<T> Cell<T> close_cell(long n, T v) { Cell<T> c; c.n = n; c.v = v; c.z = 77; return c; }" ]

/-- 取り出す式（`Cell` の `v`、`Both` の `a` と `b` を、外側から順に取り出す） -/
private def opened (x : String) : Path → String
  | [] => x
  | f :: p => opened (match f with | "v" => s!"open_cell({x})" | "a" => s!"open_left({x})" | _ => s!"open_right({x})") p

/-- 型パラメータの位置だけを通る道（`Cell` の `n` と `z` を除く） -/
private def through (p : Path) : Bool := p.all fun f => f == "v" || f == "a" || f == "b"

def passCase (t : Nested) : ExecCase :=
  let ty := t.text
  let helpers := [
    fn s!"{ty} give_{t.tag}({ty} s, bool other)" [s!"{ty} r = s;", s!"if (other) \{ {ty} blank; r = blank; }", "return r;"],
    fn s!"void copy_{t.tag}({t.spaced}* to, {ty} from_value)" ["*to = from_value;"] ]
  let used := ["cc", "ccc", "cb", "mix", "bcc"].any fun f => t.tag.startsWith (f ++ "_")
  check ("pass_" ++ t.tag) (t.decls ++ declsOf 8 (cell int.spec) ++ declsOf 8 (both int.spec int.spec) ++ (if used then openers else openers.take 3) ++ helpers) do
    make t "x" 5
    bind t "y" s!"give_{t.tag}(x, false)" (← look "x")
    display t "y" "y"
    bind t "w" s!"give_{t.tag}(x, true)" (blank t)
    display t "w" "w"
    emit [s!"copy_{t.tag}(&w, x);"]
    store "w" (← look "x")
    display t "w" "w"
    for (((p, k), i)) in (t.leaves.filter (through ·.1)).zipIdx do
      emit [s!"{k.ty} o{i} = {opened "x" p};", say (k.view s!"o{i}")]
      expect (shownOf k (((← look "x").leaf p).getD none))

/-- メソッドで取り出す式 -/
private def called (x : String) : Path → String
  | [] => x
  | f :: p => called (match f with | "v" => x ++ ".get()" | "a" => x ++ ".left()" | _ => x ++ ".right()") p

def methodCase (t : Nested) : ExecCase := check ("method_" ++ t.tag) t.decls do
  make t "x" 5
  -- 特殊化を返すメソッドを、続けて呼ぶ
  for (((p, k), i)) in (t.leaves.filter (through ·.1)).zipIdx do
    emit [s!"{k.ty} o{i} = {called "x" p};", say (k.view s!"o{i}")]
    expect (shownOf k (((← look "x").leaf p).getD none))
  -- 中の構造体のメソッドで、中の値を変える
  for ((p, i)) in t.inners.zipIdx do
    let part := (t.at? p).getD default
    match part.ty with
    | .app "Cell" l =>
      let k := part.kind l
      if (part.at? ["v"]).any (·.inners.isEmpty) && part.leaves.length == 3 then do
        emit [s!"{at' "x" p}.set({kept k (30 + i)});"]
        store "x" ((← look "x").write (p ++ ["v"]) [([], some (30 + i))])
        display t "x" "x"
      else pure ()
    | _ => pure ()

/-- 静的メソッドで、外側を作り直す -/
def staticCase (t : Nested) : ExecCase := check ("static_" ++ t.tag) t.decls do
  make t "x" 5
  match t.ty with
  | .app "Cell" _ => do
    load t "v" "x" "x" ["v"]
    bind t "y" s!"{t.text}::of(4000000000000000007, v)" ([(["n"], none)] ++ Nest.under ["v"] (← look "v") ++ [(["z"], none)])
    display ((t.at? ["v"]).getD default) "v" "y.v"
    emit [say "{y.n} {y.z}"]
    expect "4000000000000000007 31"
  | _ => do
    load t "a" "x" "x" ["a"]
    load t "b" "x" "x" ["b"]
    bind t "y" s!"{t.text}::of(a, b)" (← look "x")
    display t "y" "y"

/-- 値を置く場所（宣言、文の前置き、読み書きに使う式） -/
def places (t : Nested) : List (String × List String × List String × String) := [
  ("field", [s!"struct Room_{t.tag} \{ tiny before; {t.text} s; long after; }"], [s!"Room_{t.tag} h;", "h.before = (-7) as tiny;", "h.after = 4100000000000000003;"], "h.s"),
  ("array", [], [s!"{t.spaced}[3] h;"], "h[1]"),
  ("slice", [], [s!"{t.spaced}[] h = [];", s!"{t.text} zero;", "h.push(zero);", "h.push(zero);", "h.push(zero);"], "h[1]"),
  ("static", [], [s!"static {t.text} h;"], "h"),
  ("pointer", [], [s!"{t.text} room;", s!"{t.spaced}* h = &room;"], "(*h)") ]

def placeCase (t : Nested) (place : String × List String × List String × String) : ExecCase :=
  let (name, decls, before, e) := place
  check s!"place_{name}_{t.tag}" (t.decls ++ decls) do
    make t "x" 5
    emit (before ++ [s!"{e} = x;"])
    store "h" (← look "x")
    -- 置いた値を変数へ写し、写しの葉を変えて、書き戻す
    bind t "y" e (← look "h")
    display t "y" "y"
    fill t "y" "y" 22 true
    emit [s!"{e} = y;"]
    store "h" (← look "y")
    bind t "w" e (← look "h")
    display t "w" "w"
    match name with
    | "field" => do emit [say "{h.before} {h.after}"]; expect "-7 4100000000000000003"
    | "array" | "slice" => do
      emit [s!"{t.text} left = h[0];", s!"{t.text} right = h[2];"]
      store "left" (blank t)
      store "right" (blank t)
      display t "left" "left"
      display t "right" "right"
    | _ => pure ()

end CmVerify.Items.Cm.Gen03
