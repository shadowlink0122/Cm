import CmVerify.Gen.Elements
import CmVerify.Item
import CmVerify.Spec.HigherOrder.Test

/-!
# CM-BUILTIN-02 の、メソッドとコールバックの書き方と要素の型の組

9個の高階メソッドを、4つの書き方のコールバックで、要素の型ごとに呼ぶ検査を作る。
コールバックは、仮引数と定数 `c` の式で書き、Cmの式と、値の番号の計算の両方を、同じ関数で作る。

- 要素の値は、`Gen/Elements.lean` の表の番号で持つ（狭い整数や、符号の違う整数として読む誤りが、比べた結果に出る値である）
- 条件は `x > c`、`map` の関数は「`x` と `c` の大きい方」である（`bool` では、どちらも `x == c` にする）
- `reduce` は、条件を満たすかどうかを、3進数の桁として先頭から順に積む（順序と回数の誤りも、値に出る）
- 定数 `c` は、キャプチャしない書き方ではリテラルで、キャプチャする書き方では外側の変数で書く
- 1つの検査で、スライスと固定長配列の両方をレシーバにして、呼び出した後のレシーバの中身も出力する
-/

namespace CmVerify.Items.Cm.Builtin02

open CmVerify.Gen
open CmVerify.Gen.Elements
open CmVerify.Spec

/-- コールバックの書き方 -/
inductive Style where
  /-- 名前つきの関数 -/
  | named
  /-- 本体が式のラムダ -/
  | expr
  /-- 本体が文の並びのラムダ -/
  | block
  /-- 外側の変数をキャプチャするラムダ -/
  | capture
  deriving Repr, BEq, Inhabited

def Style.tag : Style → String
  | .named => "named" | .expr => "expr" | .block => "block" | .capture => "capture"

def styles : List Style := [.named, .expr, .block, .capture]

/-- 式 `e` を出力する文 -/
def out (e : String) : String := "println(\"" ++ hole e ++ "\");"

/-- 完全に一致する行の並び -/
def exacts (ls : List String) : List Line := ls.map (Line.exact ·)

/-- 型 `ty` の値になるリテラル（型の書いていないリテラルが、違う型になる場合は、`as` を付ける） -/
def typed (ty lit : String) : String := if ["int", "double", "bool", "string"].contains ty then lit else s!"({lit} as {ty})"

namespace Kind

/-- 番号 `c` の値の、型の決まったリテラル -/
def lit (k : Kind) (c : Nat) : String := typed k.ty (k.val c).lit

/-- 条件の式と、番号での計算 -/
def test (k : Kind) (x c : String) : String := if k.tag == "bool" then s!"{x} == {c}" else s!"{x} > {c}"
def holds (k : Kind) (c x : Nat) : Bool := if k.tag == "bool" then k.eq x c else k.lt c x

/-- `map` に渡す関数の式と、番号での計算 -/
def pick (k : Kind) (x c : String) : String := if k.tag == "bool" then s!"{x} == {c}" else s!"({x} > {c} ? {x} : {c})"
def picked (k : Kind) (c x : Nat) : Nat := if k.tag == "bool" then (if k.eq x c then 1 else 0) else if k.lt c x then x else c

/-- 比べる関数の式（`d` は、昇順なら `1`、降順なら `-1` になる式） -/
def order (k : Kind) (a b d : String) : String :=
  if k.tag == "bool" then s!"(({a} as int) - ({b} as int)) * {d}" else s!"({a} < {b} ? -{d} : ({a} > {b} ? {d} : 0))"
def compare (k : Kind) (d : Int) (a b : Nat) : Int := if k.eq a b then 0 else if k.lt a b then -d else d

/-- `reduce` のアキュムレータの型（32ビットより狭い整数、`bool`、`char` の要素は、`int` で畳み込む） -/
def acc (k : Kind) : String := if ["int", "uint", "long", "ulong", "usize", "float", "ufloat", "double", "udouble"].contains k.ty then k.ty else "int"

/-- ラムダの中で、要素を1行に出力する文（`forEach` で使う。浮動小数は、1024倍した整数にする） -/
def tell (k : Kind) (x : String) : String :=
  if k.ty == "float" || k.ty == "double" then s!"long q = ({x} * 1024.0) as long; println(\"\{q}\");"
  else if k.ty == "char" then s!"int q = {x} as int; println(\"\{q}\");"
  else s!"println(\"\{{x}}\");"
def told (k : Kind) (n : Nat) : String := if k.ty == "float" || k.ty == "double" then toString (k.val n).key else (k.val n).out

end Kind

/-- 浮動小数の型か -/
def isFloat (ty : String) : Bool := ["float", "ufloat", "double", "udouble"].contains ty

/-- アキュムレータの型 `a` の、小さい数のリテラル -/
def small (a : String) (n : Nat) : String := typed a (if isFloat a then s!"{n}.0" else toString n)

/-- 小さい整数になる、型 `a` の値の変数 `r` を出力する文 -/
def outSmall (a r : String) : List String := if isFloat a then [s!"int i{r} = {r} as int;", out s!"i{r}"] else [out r]

/-- コールバック1つ（トップレベルの宣言、呼び出しの前の文、実引数に書く式） -/
structure Callback where
  decls : List String := []
  pre : List String := []
  text : String
  deriving Inhabited

/-- コールバックを作る（`name` は関数の名前、`params` は仮引数、`body` は定数の式から作る本体の式、`c` は定数の型とリテラル、`v` はキャプチャする変数の名前） -/
def callback (s : Style) (name ret : String) (params : List (String × String)) (c : String × String) (v : String) (body : String → String) : Callback :=
  let ps := ", ".intercalate (params.map fun (t, x) => s!"{t} {x}")
  match s with
  | .named => { decls := [s!"{ret} {name}({ps}) \{ return {body c.2}; }"], text := name }
  | .expr => { text := s!"({ps}) => {body c.2}" }
  | .block => { text := s!"({ps}) => \{ {ret} t = {body c.2}; return t; }" }
  | .capture => { pre := [s!"{c.1} {v} = {c.2};"], text := s!"({ps}) => {body v}" }

/-- 条件のコールバック -/
def predicate (k : Kind) (s : Style) (c : Nat) (v : String) : Callback :=
  callback s s!"above_{k.tag}_{c}" "bool" [(k.ty, "x")] (k.ty, Kind.lit k c) v (Kind.test k "x")
/-- `map` のコールバック -/
def mapper (k : Kind) (s : Style) (c : Nat) (v : String) : Callback :=
  callback s s!"upper_{k.tag}_{c}" k.ty [(k.ty, "x")] (k.ty, Kind.lit k c) v (Kind.pick k "x")
/-- `sortBy` のコールバック -/
def comparator (k : Kind) (s : Style) (down : Bool) (v : String) : Callback :=
  callback s (s!"order_{k.tag}" ++ if down then "_down" else "_up") "int" [(k.ty, "a"), (k.ty, "b")] ("int", if down then "(-1)" else "1") v (Kind.order k "a" "b")
/-- `reduce` のコールバック（アキュムレータの型は `a`） -/
def folder (k : Kind) (s : Style) (a : String) (c : Nat) (v : String) : Callback :=
  callback s s!"digits_{k.tag}_{a}_{c}" a [(a, "acc"), (k.ty, "x")] (k.ty, Kind.lit k c) v fun e => s!"acc * {small a 3} + ({Kind.test k "x" e} ? {small a 1} : {small a 0})"
/-- `forEach` のコールバック（キャプチャする書き方は、条件の結果も出力する） -/
def teller (k : Kind) (s : Style) : Callback :=
  match s with
  | .named => { decls := [s!"void tell_{k.tag}({k.ty} x) \{ println(show_{k.tag}(x)); }"], text := s!"tell_{k.tag}" }
  | .expr => { text := if ["char", "float", "double"].contains k.ty then s!"({k.ty} x) => \{ {Kind.tell k "x"} }" else s!"({k.ty} x) => println(\"\{x}\")" }
  | .block => { text := s!"({k.ty} x) => \{ {k.ty} t = x; {Kind.tell k "t"} }" }
  | .capture => { pre := ["int extra = 5;"], text := s!"({k.ty} x) => \{ println(\"\{extra}\"); {Kind.tell k "x"} }" }

/-- 畳み込んだ値 -/
def digits (k : Kind) (c init : Nat) (xs : List Nat) : Nat := HigherOrder.reduce (fun a x => a * 3 + if Kind.holds k c x then 1 else 0) init xs

/-! ## メソッドごとの検査 -/

inductive Method where
  | map | filter | reduce | find | findIndex | some | every | forEach | sortBy
  deriving Repr, BEq, Inhabited

def Method.name : Method → String
  | .map => "map" | .filter => "filter" | .reduce => "reduce" | .find => "find" | .findIndex => "findIndex"
  | .some => "some" | .every => "every" | .forEach => "forEach" | .sortBy => "sortBy"

def methods : List Method := [.map, .filter, .reduce, .find, .findIndex, .some, .every, .forEach, .sortBy]

/-- レシーバにする並び（スライスと固定長配列） -/
def sliceItems : List Nat := [3, 1, 5, 2, 1, 4, 0]
def arrayItems : List Nat := [1, 5, 4, 6, 5]

/-- 固定長配列の中身を1行に出力する文 -/
def rowOf (k : Kind) (y : String) (n : Nat) : List String :=
  [s!"string s_{y} = \"{n}:\";", s!"for (int i = 0; i < {n}; i++) \{ {k.ty} e = {y}[i]; s_{y} = s_{y} + \" \" + show_{k.tag}(e); }", s!"println(s_{y});"]

/-- 条件に使う定数の番号（`every` と `some` の両方の結果が出るように、中ほどの値、最大の値、小さい値を使う） -/
def bounds : List Nat := [1, 4, 3, 0]

/-- 検査の部品（宣言、文、期待する行） -/
structure Part where
  decls : List String := []
  body : List String := []
  expect : List String := []
  deriving Inhabited

def Part.cat (ps : List Part) : Part := { decls := ps.flatMap (·.decls), body := ps.flatMap (·.body), expect := ps.flatMap (·.expect) }

/-- コールバック1つを、2つのレシーバに渡して、結果を出力する（`show'` は、結果の式と変数の名前から文を作り、`value` は期待する行を作る） -/
def onBoth (cb : Callback) (m : String) (n : Nat) (more : String) (show' : String → String → List String) (value : List Nat → Option (List String)) : Part :=
  let sides := [("xs", sliceItems), ("ys", arrayItems)].filterMap fun (x, items) => (value items).map fun ls => (x, ls)
  { decls := cb.decls, body := cb.pre ++ sides.flatMap fun (x, _) => show' s!"{x}.{m}({cb.text}{more})" s!"r{n}{x}", expect := sides.flatMap (·.2) }

/-- メソッド1つの検査の部品 -/
def Method.part (k : Kind) (s : Style) : Method → Part
  | .map => Part.cat ([1, 3].map fun c =>
      onBoth (mapper k s c s!"k{c}") "map" c "" (fun e r => [s!"{k.ty}[] {r} = {e};", s!"println(line_{k.tag}({r}));"]) fun xs => .some [k.line (HigherOrder.map (Kind.picked k c) xs)])
  | .filter => Part.cat ([1, 4].map fun c =>
      onBoth (predicate k s c s!"k{c}") "filter" c "" (fun e r => [s!"{k.ty}[] {r} = {e};", s!"println(line_{k.tag}({r}));"]) fun xs => .some [k.line (HigherOrder.filter (Kind.holds k c) xs)])
  | .reduce =>
    let a := Kind.acc k
    Part.cat ([1, 3].map fun c =>
      onBoth (folder k s a c s!"k{c}") "reduce" c s!", {small a c}" (fun e r => s!"{a} {r} = {e};" :: outSmall a r) fun xs => .some [toString (digits k c c xs)])
  | .find => Part.cat (bounds.map fun c =>
      onBoth (predicate k s c s!"k{c}") "find" c "" (fun e r => [s!"{k.ty} {r} = {e};", s!"println(show_{k.tag}({r}));"]) fun xs => (HigherOrder.find (Kind.holds k c) xs).map fun n => [(k.val n).out])
  | .findIndex => Part.cat (bounds.map fun c =>
      onBoth (predicate k s c s!"k{c}") "findIndex" c "" (fun e r => [s!"int {r} = {e};", out r]) fun xs => .some [toString (HigherOrder.findIndex (Kind.holds k c) xs)])
  | .some => Part.cat (bounds.map fun c =>
      onBoth (predicate k s c s!"k{c}") "some" c "" (fun e r => [s!"bool {r} = {e};", out r]) fun xs => .some [toString (HigherOrder.any (Kind.holds k c) xs)])
  | .every => Part.cat (bounds.map fun c =>
      onBoth (predicate k s c s!"k{c}") "every" c "" (fun e r => [s!"bool {r} = {e};", out r]) fun xs => .some [toString (HigherOrder.all (Kind.holds k c) xs)])
  | .forEach =>
    let line := fun n => if s == .named then (k.val n).out else Kind.told k n
    onBoth (teller k s) "forEach" 0 "" (fun e _ => [e ++ ";"]) fun xs => .some (xs.flatMap fun n => (if s == .capture then ["5"] else []) ++ [line n])
  | .sortBy => Part.cat ([false, true].map fun down =>
      onBoth (comparator k s down (if down then "k1" else "k0")) "sortBy" (if down then 1 else 0) "" (fun e r => [s!"{k.ty}[] {r} = {e};", s!"println(line_{k.tag}({r}));"]) fun xs =>
        .some [k.line (HigherOrder.sortBy (Kind.compare k (if down then -1 else 1)) xs)])

/-- メソッド、コールバックの書き方、要素の型の、1つの組の検査 -/
def methodCase (k : Kind) (s : Style) (m : Method) : ExecCase :=
  let p := m.part k s
  { name := s!"{m.name}_{s.tag}_{k.tag}", decls := k.decls ++ dedup p.decls
    body := [s!"{k.ty}[] xs = {k.arr sliceItems};", s!"{k.ty}[{arrayItems.length}] ys = {k.arr arrayItems};"] ++ p.body ++
      [s!"println(line_{k.tag}(xs));"] ++ rowOf k "ys" arrayItems.length
    expect := exacts (p.expect ++ [k.line sliceItems, k.line arrayItems]) }

/-- 要素の型（文書が挙げる12個の数値の型と、`bool`、`char`） -/
def kinds : List Kind := scalars.filter (·.tag != "string")

/-- 今の `cm` で、コンパイルできないか、値が定まらない組（代表だけを、1つずつのプログラムで確かめる） -/
def broken (k : Kind) (s : Style) (m : Method) : Bool :=
  let wide := k.ty == "long" || k.ty == "ulong"
  (wide && s != .capture && [Method.some, .every, .findIndex, .forEach].contains m) ||
    (s == .capture && (m == .find || m == .forEach || (m == .reduce && ["tiny", "utiny", "bool", "char"].contains k.ty))) ||
    ((k.ty == "ufloat" || k.ty == "udouble") && s != .named)

/-- 要素の型ごとの検査 -/
def kindCases (k : Kind) : List ExecCase := styles.flatMap fun s => (methods.filter fun m => !broken k s m).map (methodCase k s)

end CmVerify.Items.Cm.Builtin02
