import CmVerify.Gen.Elements
import CmVerify.Item
import CmVerify.Spec.SliceOps.Test

/-!
# CM-BUILTIN-01 の、要素の型ごとの検査

検査の本体をメソッドの呼び出しの並び（`Act`）で書き、Cmの文と、期待する行の両方を、同じ並びから作る。
期待する行は、`Spec/SliceOps.lean` の `run` が返す結果から作る。

- 実引数の値は、リテラルで書く形（`lit`）と、関数で作った変数で渡す形の両方を通す
- 新しいスライスを返すメソッドは、結果と、呼び出した後の元の中身の両方を出力する
- `touch` は、返ったスライスの先頭を書き換えて末尾に足してから、元の中身を出力する（領域を共有していると、元も変わる）
-/

namespace CmVerify.Items.Cm.Builtin01

open CmVerify.Gen
open CmVerify.Gen.Elements
open CmVerify.Spec
open CmVerify.Spec.SliceOps (Call Elem Seen)

/-- 意味論に渡す、要素の比べ方（値は番号で持つ） -/
def elemOf (k : Kind) : Elem Nat := { eq := k.eq, lt := k.lt, zero := if k.zero then some 0 else none }

/-- 検査の中の1つの操作（値は番号で指す） -/
inductive Act where
  /-- メソッドを1回呼んで、結果を出力する（`name` はCmでのメソッドの名前、`lit` は実引数をリテラルで書くか） -/
  | call (name : String) (c : Call Nat) (lit : Bool := true)
  /-- 新しいスライスを返すメソッドを呼び、返ったスライスを番号 `v` の値で書き換えて、両方を出力する -/
  | touch (name : String) (c : Call Nat) (v : Nat)
  /-- 番号 `a` から `b` の手前までの値を、ループで `push` する -/
  | fill (a b : Nat)
  deriving Repr, Inhabited

namespace Act

/-- 意味論での呼び出し -/
def calls : Act → List (Call Nat)
  | .call _ c _ => [c]
  | .touch _ c _ => [c, .all]
  | .fill a b => (List.range (b - a)).map fun i => .push (a + i)

end Act

/-- 整数の並びの添字のCmの式（負の数もそのまま書く） -/
def bound (b : Option Int) : String := (b.map toString).getD ""

/-- メソッドの呼び出しの式と、その前に要る文（`x` はレシーバの式、`n` は変数の名前を分ける番号） -/
def callExpr (k : Kind) (x name : String) (n : Nat) (lit : Bool) : Call Nat → List String × String
  | .indexOf v | .includes v | .push v =>
    if lit then ([], s!"{x}.{name}({(k.val v).lit})") else ([s!"{k.ty} a{n} = gen_{k.tag}({v});"], s!"{x}.{name}(a{n})")
  | .remove i => if lit then ([], s!"{x}.{name}({i})") else ([s!"int a{n} = {i};"], s!"{x}.{name}(a{n})")
  | .part a b => ([], s!"{x}[{bound a}:{bound b}]")
  | _ => ([], s!"{x}.{name}()")

/-- 長さと全ての要素を1行に出力する文（`size` は、固定長配列のときの要素の数） -/
def contents (k : Kind) (x : String) (n : Nat) : Option Nat → List String
  | none => [s!"println(line_{k.tag}({x}));"]
  | some size => [s!"string s{n} = \"{size}:\";", s!"for (int i{n} = 0; i{n} < {size}; i{n}++) \{ {k.ty} e{n} = {x}[i{n}]; s{n} = s{n} + \" \" + show_{k.tag}(e{n}); }", s!"println(s{n});"]

/-- 操作1つのCmの文（`size` は、レシーバが固定長配列のときの要素の数） -/
def Act.code (k : Kind) (x : String) (size : Option Nat) (n : Nat) : Act → List String
  | .call name c lit =>
    let (pre, e) := callExpr k x name n lit c
    pre ++ match c with
      | .push _ | .remove _ | .clear => [e ++ ";"]
      | .all => contents k x n size
      | .size | .indexOf _ => if lit then [s!"int r{n} = {e};", "println(\"" ++ hole s!"r{n}" ++ "\");"] else ["println(\"" ++ hole e ++ "\");"]
      | .includes _ => if lit then [s!"bool r{n} = {e};", "println(\"" ++ hole s!"r{n}" ++ "\");"] else ["println(\"" ++ hole e ++ "\");"]
      | .roomy => [s!"int r{n} = {e};", s!"int m{n} = {x}.len();", "println(\"" ++ hole s!"r{n} >= m{n}" ++ "\");"]
      | .first | .last | .pop => [s!"{k.ty} r{n} = {e};", s!"println(show_{k.tag}(r{n}));"]
      | .sort | .reverse | .part _ _ => [s!"{k.ty}[] r{n} = {e};", s!"println(line_{k.tag}(r{n}));"]
  | .touch name c v =>
    let (_, e) := callExpr k x name n true c
    [s!"{k.ty}[] r{n} = {e};", s!"{k.ty} w{n} = gen_{k.tag}({v});", s!"r{n}[0] = w{n};", s!"r{n}.push(w{n});", s!"println(line_{k.tag}(r{n}));"] ++
      contents k x n size
  | .fill a b => [s!"for (int i{n} = {a}; i{n} < {b}; i{n}++) \{ {x}.push(gen_{k.tag}(i{n})); }"]

/-- 操作の並びのCmの文 -/
def codeOf (k : Kind) (x : String) (acts : List Act) (size : Option Nat := none) (start : Nat := 0) : List String :=
  acts.zipIdx.flatMap fun (a, i) => a.code k x size (start + i)

/-- 結果1つの、出力の行 -/
def seenLines (k : Kind) : Seen Nat → List String
  | .num n => [toString n]
  | .flag b => [toString b]
  | .value v => [(k.val v).out]
  | .list vs => [k.line vs]
  | .unit => []

/-- 番号の並び `xs` から始めて、操作の並びを行ったときの出力（値を定めない操作を含むときは、目印の `@` にする） -/
def linesOf (k : Kind) (xs : List Nat) : List Act → List String
  | [] => []
  | a :: rest =>
    match SliceOps.run (elemOf k) xs a.calls, a with
    | some (ys, .list (_ :: vs) :: seen), .touch _ _ v => k.line (v :: vs ++ [v]) :: seen.flatMap (seenLines k) ++ linesOf k ys rest
    | some (ys, seen), _ => seen.flatMap (seenLines k) ++ linesOf k ys rest
    | none, _ => ["@"]

/-- 完全に一致する行の並び -/
def exacts (ls : List String) : List Line := ls.map (Line.exact ·)

/-- 複数のスライスか固定長配列のそれぞれへ、操作の並びを行う検査（`fixed` は固定長配列にするか） -/
def tableCase (name : String) (k : Kind) (fixed : Bool) (runs : List (List Nat × List Act)) : ExecCase :=
  { name := s!"{name}_{k.tag}", decls := k.decls
    body := runs.zipIdx.flatMap fun ((xs, acts), i) =>
      let ty := if fixed then s!"{k.ty}[{xs.length}]" else s!"{k.ty}[]"
      s!"{ty} x{i} = {k.arr xs};" :: codeOf k s!"x{i}" acts (if fixed then some xs.length else none) (i * 50)
    expect := exacts (runs.flatMap fun (xs, acts) => linesOf k xs acts) }

/-! ## 操作の短い書き方 -/

def size : Act := .call "len" .size
def all : Act := .call "" .all
def push (v : Nat) (lit : Bool := true) : Act := .call "push" (.push v) lit
def pop : Act := .call "pop" .pop
def remove (i : Int) (lit : Bool := true) : Act := .call "remove" (.remove i) lit
def delete (i : Int) (lit : Bool := true) : Act := .call "delete" (.remove i) lit
def clear : Act := .call "clear" .clear
def sort : Act := .call "sort" .sort
def reverse : Act := .call "reverse" .reverse
def first : Act := .call "first" .first
def last : Act := .call "last" .last
def indexOf (v : Nat) (lit : Bool := true) : Act := .call "indexOf" (.indexOf v) lit
def part (a b : Option Int) : Act := .call "" (.part a b)
def roomy (name : String) : Act := .call name .roomy

/-- 3つの検索のメソッド -/
def find (v : Nat) (lit : Bool) : List Act := [indexOf v lit, .call "includes" (.includes v) lit, .call "contains" (.includes v) lit]

/-! ## 要素の型ごとの検査 -/

/-- 重複があり、番号 `6` と `7` を含まない並び -/
def mixed : List Nat := [3, 1, 5, 2, 1, 4, 0]

/-- 検索（スライスはリテラル、固定長配列は変数で渡す） -/
def findCases (k : Kind) : List ExecCase :=
  let vs := List.range (min 8 k.vals.length)
  [ tableCase "find_slice" k false [(mixed, vs.flatMap (find · true) ++ [all]), ([1, 1, 1], find 0 false ++ find 1 false)],
    tableCase "find_array" k true [(mixed, vs.flatMap (find · false) ++ [all]), ([1, 1], find 0 true ++ find 1 true)] ]

/-- 並べ替え（重複のある列、昇順の列、降順の列、全て同じ値の列、1要素、空、長い列） -/
def sortCases (k : Kind) : List ExecCase :=
  let every := SliceOps.sort (elemOf k) (List.range k.vals.length)
  let long' := (List.range 40).map fun i => (i * i * 3 + i / 3) % 11
  [ tableCase "sort_slice" k false
      [(mixed, [sort, all, .touch "sort" .sort 6]), (every, [sort]), (every.reverse, [sort, all]), ([1, 1, 1], [sort]), ([2], [sort]), ([], [sort]), (long', [sort])],
    tableCase "sort_array" k true [(mixed, [sort, all, .touch "sort" .sort 6]), (every.reverse, [sort, all]), ([2], [sort]), ([1, 0], [sort])] ]

/-- 逆順（スライスの行の置き換えは別の検証項目が扱うので、スライスのスライスでは `touch` を行わない） -/
def reverseSlice (k : Kind) : ExecCase :=
  let touches : List Act := if k.tag == "nest" then [] else [.touch "reverse" .reverse 2]
  tableCase "reverse_slice" k false [([3, 1, 5, 2, 1, 4], [reverse, all] ++ touches), ([2], [reverse]), ([1, 4], [reverse]), ([], [reverse])]
def reverseArray (k : Kind) : ExecCase := tableCase "reverse_array" k true [([3, 1, 5, 2, 1], [reverse, all, .touch "reverse" .reverse 2]), ([2], [reverse])]

/-- 先頭と末尾 -/
def endsSlice (k : Kind) : ExecCase := tableCase "ends_slice" k false [(mixed ++ [5], [first, last, push 2, last, first, all]), ([4], [first, last])]
def endsArray (k : Kind) : ExecCase := tableCase "ends_array" k true [(mixed ++ [5], [first, last, all]), ([4], [first, last])]

/-- 部分スライス（切り詰めの規則は、文書が「スライスに対する部分スライス」の規則としているので、スライスだけで確かめる） -/
def partSlice (k : Kind) : ExecCase :=
  tableCase "part_slice" k false [(mixed, [part (some 1) (some 4), part none (some 2), part (some 3) none, part none none, part (some (-2)) none,
    part (some 3) (some 99), part (some 4) (some 2), part (some 0) (some 0), all]), ([], [part none none])]
def partArray (k : Kind) : ExecCase := tableCase "part_array" k true [(mixed ++ [5], [part (some 1) (some 4), part none (some 2), part (some 3) (some 4), all])]

/-- 要素の数と次元の数（固定長配列とスライス） -/
def sizeCase (k : Kind) (inner : SliceOps.Shape := .elem) : ExecCase :=
  let sizes := fun (x : String) => ["size", "len", "length"].map fun m => "println(\"" ++ hole s!"{x}.{m}()" ++ "\");"
  let dims := fun (x : String) => [s!"int d{x} = {x}.dim();", "println(\"" ++ hole s!"d{x}" ++ "\");"]
  let runs := [("a7", some 7), ("a1", some 1), ("s7", none), ("s1", none), ("s0", none)]
  let len := fun (x : String) => (x.drop 1).toNat!
  { name := s!"size_{k.tag}", decls := k.decls
    body := runs.flatMap fun (x, n) =>
      s!"{k.ty}[{(n.map toString).getD ""}] {x} = {k.arr (mixed.take (len x))};" :: sizes x ++ dims x
    expect := exacts (runs.flatMap fun (x, n) =>
      let shape := match n with
        | some m => SliceOps.Shape.array m inner
        | none => .slice inner
      List.replicate 3 (toString (len x)) ++ [toString (SliceOps.dim shape)]) }

/-- 容量を広げる境目をまたぐ `push` -/
def pushCase (k : Kind) : ExecCase :=
  let some' := (List.range 6).flatMap fun v => [push v (v % 2 == 0)]
  tableCase "push" k false [([], [roomy "cap"] ++ some' ++ [size, all, roomy "cap", .fill 0 60, all, roomy "capacity", part (some 65) none, size]), ([2], [push 3, all])]

/-- 取り出し（足すことと交互に行い、空になるまで取り出す） -/
def popCase (k : Kind) : ExecCase :=
  tableCase "pop" k false [([3, 1, 5, 2], [pop, all, pop, size, push 4, push 0, all, pop, pop, pop, pop, size, push 2 false, all, pop, size] ++ (if k.zero then [pop, size] else []))]

/-- 位置を指定した削除（先頭、中ほど、末尾、範囲の外、負の位置）と、全ての要素の削除 -/
def removeCase (k : Kind) : ExecCase :=
  tableCase "remove" k false [(mixed ++ [5, 2, 3], [remove 0, all, delete 3 false, all, remove 7 false, all, delete 6, all, remove 6, delete (-1), remove 99 false, remove (-7), all, remove 1, delete 1, all]),
    ([2], [remove 0, size, remove 0, size, push 3, all])]
def clearCase (k : Kind) : ExecCase :=
  tableCase "clear" k false [([], [.fill 0 9, clear, size, all, roomy "cap", push 1, push 4 false, all, clear, clear, size, .fill 3 12, all])]

/-- 空のスライス -/
def emptyCase (k : Kind) : ExecCase :=
  tableCase "empty" k false [([], (if k.zero then [pop, first, last] else []) ++ find 1 true ++ [sort, reverse, part none none, part (some 1) (some 3), remove 0, delete (-1), clear, size, all])]

/-- 値を比べられる要素の型の検査（今の `cm` で誤る組は、別のまとまりに分ける） -/
def scalarCases (k : Kind) : List ExecCase :=
  [sizeCase k] ++ findCases k ++ sortCases k ++ [reverseSlice k, reverseArray k, endsSlice k] ++ (if k.tag == "string" then [] else [endsArray k]) ++ [partSlice k] ++
    (if k.tag == "ufloat" then [] else [partArray k]) ++ [pushCase k, popCase k, removeCase k, clearCase k, emptyCase k]

/-- 検索と並べ替えのほかのメソッドの検査 -/
def groupCases (k : Kind) : List ExecCase :=
  let inner : SliceOps.Shape := if k.tag == "row" then .array 3 .elem else if k.tag == "nest" then .slice .elem else .elem
  (if ["wide", "row", "nest", "ref"].contains k.tag then [sizeCase k inner] else []) ++ [pushCase k] ++ (if k.tag == "nest" then [] else [popCase k]) ++ [removeCase k, clearCase k, reverseSlice k] ++
    (if k.tag == "nest" then [] else [reverseArray k]) ++ [partSlice k] ++ (if ["pair", "ref"].contains k.tag then [partArray k] else [])

#guard linesOf int [1, 2] [size, sort, .touch "reverse" .reverse 7, pop, all] == ["2", "2: -1 5", "3: 100 5 100", "2: 5 -1", "-1", "1: 5"]
#guard linesOf text [] [pop] == ["@"]
#guard codeOf int "xs" [indexOf 1, push 5 false] == ["int r0 = xs.indexOf(5);", "println(\"{r0}\");", "int a1 = gen_int(5);", "xs.push(a1);"]

end CmVerify.Items.Cm.Builtin01
