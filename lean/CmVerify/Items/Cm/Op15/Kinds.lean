import CmVerify.Item
import CmVerify.Spec.Variant

/-!
# CM-OP-15 で使うユニオンの型と値、値をCmのソースに書く形

検査するユニオンの型（`Subject`）と、その値（`Sample`）を置く。

- ユニオンの型ごとに、幾つかの値を用意し、番号で指す
  - 意味論の値（`CmVerify/Spec/Variant.lean` の `Value`）と、Cmのソースで値を作る文の両方を持つ
- 実行時の経路では、値を、番号を受け取る関数（`mk_<型>`）で作る
  - 関数は、変種と同じ型の変数に値を入れてから、ユニオンへ変換して返す
  - 番号は、関数の中の表（固定長の配列）からループで渡す（定数の畳み込みだけで結果が決まらない経路を通す）
  - 同じ内容の値を別の作り方で作る関数（`mk_<型>_alt`）も持つ（文字列は連結、スライスは `push`、構造体はフィールドごとの代入で作る）
- 比較の結果は、同じ比較を幾つかの書き方で求めて、1行に並べて出力する

定数からユニオンへの変換を、1つの関数の中に並べて書かないようにしている。
今のnativeは、`-O1` 以上で、同じ基本ブロックの中に並んだ「値の同じ定数からユニオンへの変換」を1つにまとめ、変種の違う値を同じ値にしてしまう（`docs/design/v0.18.1/lean-items/cm-op-15.md` の「検査の作り方で避けた不具合」）。
値を作る関数は、値ごとに分岐を分けているので、この動作に巻き込まれない。
-/

namespace CmVerify.Items.Cm.Op15

open CmVerify.Gen
open CmVerify.Spec

/-- `==` か `!=` -/
inductive Rel where
  | eq
  | ne
  deriving Repr, BEq, DecidableEq, Inhabited

namespace Rel

/-- Cmのソースでの演算子 -/
def symbol : Rel → String
  | .eq => "=="
  | .ne => "!="

/-- 名前（生成する関数と、検査の名前に使う） -/
def name : Rel → String
  | .eq => "eq"
  | .ne => "ne"

/-- 両方の演算子 -/
def all : List Rel := [.eq, .ne]

/-- ユニオンの値どうしの比較の結果 -/
def eval (r : Rel) (x y : Variant.Value) : Res Bool :=
  match r with
  | .eq => Variant.eq x y
  | .ne => Variant.ne x y

/-- ユニオンの値と、番号 `tag` の変種の値（中身は `p`）の比較の結果 -/
def evalWith (r : Rel) (x : Variant.Value) (tag : Nat) (p : Variant.Payload) : Res Bool :=
  match r with
  | .eq => Variant.eqWith x tag p
  | .ne => Variant.neWith x tag p

/-- ポインタどうしと、関数ポインタどうしの比較の結果 -/
def evalRef (r : Rel) (p q : Variant.Ref) : Res Bool :=
  match r with
  | .eq => Variant.refEq p q
  | .ne => Variant.refNe p q

end Rel

/-- `bool` の値を出力したときの表記 -/
def boolText (b : Bool) : String := if b then "true" else "false"

/-- 1文字を、Cmの文字列リテラルの中に書く形にする（全ての文字列リテラルが補間のテンプレートになるので、波括弧と `$` も逃がす） -/
def litChar (c : Char) : String :=
  let n := c.toNat
  if n == 0x5C then "\\\\"
  else if n == 0x22 then "\\\""
  else if n == 0x7B then "\\{"
  else if n == 0x7D then "\\}"
  else if n == 0x24 then "\\$"
  else String.singleton c

/-- 文字列の値を、Cmの文字列リテラルにする（制御文字を含まない値だけに使う） -/
def textLit (s : String) : String := "\"" ++ String.join (s.toList.map litChar) ++ "\""

#guard textLit "" == "\"\"" && textLit "ab" == "\"ab\"" && textLit "あい" == "\"あい\""
#guard textLit "a{b}$" == "\"a\\{b\\}\\$\"" && textLit "\\\"" == "\"\\\\\\\"\""

/-- 文字列 `s` が、文字列 `part` を含むかどうか -/
def hasPart (s part : String) : Bool := (s.splitOn part).length > 1

#guard hasPart "a join(b)" "join(" && !hasPart "a joint" "join(" && hasPart "x__y" "__"

/-- 式の並びを、空白で区切って1行に出力する文 -/
def printExprs (exprs : List String) : String :=
  "println(\"" ++ " ".intercalate (exprs.map fun e => "{" ++ e ++ "}") ++ "\");"

#guard printExprs ["f(x, y)", "x == y"] == "println(\"{f(x, y)} {x == y}\");"

/-- 出力された1行が、比較の結果の並びに合うかどうか（結果を規定しない比較は、`true` でも `false` でもよい） -/
def acceptsCells (rs : List (Res Bool)) (s : String) : Bool :=
  let ws := s.splitOn " "
  ws.length == rs.length && (ws.zip rs).all fun (w, r) =>
    if r.unspec then w == "true" || w == "false" else w == boolText r.val

/-- 比較の結果の並びを出力したときの期待（結果を規定しない比較があれば、その位置だけ形を確かめる） -/
def lineOf (rs : List (Res Bool)) (what : String) : Line :=
  if rs.any (·.unspec) then
    let shape := " ".intercalate (rs.map fun r => if r.unspec then "(true か false)" else boolText r.val)
    Line.unspec shape (acceptsCells rs) what
  else Line.exact (" ".intercalate (rs.map fun r => boolText r.val)) what

/-- 同じ比較を `n` 通りの書き方で求め、結果を1行に並べて出力したときの期待 -/
def resultLine (r : Res Bool) (n : Nat) (what : String) : Line := lineOf (List.replicate n r) what

#guard (resultLine (Variant.decided true) 3 "x").text == "true true true"
#guard (resultLine (Variant.decided false) 1 "x").text == "false"
#guard (lineOf [Variant.decided true, Variant.decided false] "x").text == "true false"
#guard (resultLine Variant.undecided 2 "x").isUnspec && (resultLine Variant.undecided 2 "x").accepts "false true"
#guard !(resultLine Variant.undecided 2 "x").accepts "false" && !(resultLine Variant.undecided 2 "x").accepts "false 1"

/-- 固定長の配列の宣言（要素は、ソースに書く形の並び） -/
def table (ty name : String) (xs : List String) : String :=
  s!"{ty}[{xs.length}] {name} = [{", ".intercalate xs}];"

/-- `int` の固定長の配列の宣言 -/
def intTable (name : String) (xs : List Nat) : String := table "int" name (xs.map toString)

#guard intTable "ls" [0, 2] == "int[2] ls = [0, 2];" && table "tiny" "ts" ["5", "-1"] == "tiny[2] ts = [5, -1];"

/-- 字下げした文 -/
def indented (lines : List String) : List String := lines.map (s!"    {·}")

/-- 関数の宣言（複数の行） -/
def fnDecl (head : String) (body : List String) : String :=
  "\n".intercalate ([head ++ " {"] ++ indented body ++ ["}"])

/-- 値の集まりの全ての組（番号の組） -/
def allPairs (n : Nat) : List (Nat × Nat) :=
  (List.range n).flatMap fun i => (List.range n).map fun j => (i, j)

#guard allPairs 2 == [(0, 0), (0, 1), (1, 0), (1, 1)] && (allPairs 7).length == 49

/-- ユニオンの変種の型 -/
structure Arm where
  /-- Cmのソースでの型（`null` の変種は `null`） -/
  ty : String
  /-- 生成する関数の名前に使う名前 -/
  label : String
  /-- この型のゼロ値の中身 -/
  zero : Variant.Payload
  deriving Repr, BEq, Inhabited

/-- 整数の変種 -/
def intArm (ty : String) (width : Nat) : Arm := { ty, label := ty, zero := .int width 0 }

/-- `bool` の変種 -/
def boolArm : Arm := { ty := "bool", label := "bool", zero := .bool false }

/-- `char` の変種（符号なしの8ビット） -/
def charArm : Arm := { ty := "char", label := "char", zero := .int 8 0 }

/-- `string` の変種 -/
def textArm : Arm := { ty := "string", label := "string", zero := .text "" }

/-- `null` の変種 -/
def nullArm : Arm := { ty := "null", label := "null", zero := .none }

/-- `int` を要素とするスライスの変種 -/
def sliceArm : Arm := { ty := "int[]", label := "slice", zero := .seq [] }

/-- `int` のフィールドを2つ持ち、`Eq` を導出した構造体 -/
def ptDecl : String := "struct Pt with Eq { int x; int y; }"

/-- `Pt` の変種 -/
def ptArm : Arm := { ty := "Pt", label := "Pt", zero := .record [.int 32 0, .int 32 0] }

/-- `string` と `int` のフィールドを持ち、`Eq` を導出した構造体 -/
def namedDecl : String := "struct Named with Eq { string name; int id; }"

/-- `Named` の変種 -/
def namedArm : Arm := { ty := "Named", label := "Named", zero := .record [.text "", .int 32 0] }

/-- `long` のフィールドを3つ持ち、`Eq` を導出した構造体（他の変種より大きい） -/
def trioDecl : String := "struct Trio with Eq { long a; long b; long c; }"

/-- `Trio` の変種 -/
def trioArm : Arm := { ty := "Trio", label := "Trio", zero := .record [.int 64 0, .int 64 0, .int 64 0] }

/-- 2つの文字列を、実行時に連結する関数 -/
def joinDecl : String := "string join(string a, string b) { return a + b; }"

/-- ユニオンの1つの値と、その作り方 -/
structure Sample where
  /-- 変種の番号 -/
  tag : Nat
  /-- 中身 -/
  payload : Variant.Payload
  /-- 変種の型の変数（名前を受け取る）を作る文（`null` の変種は空にする） -/
  make : String → List String
  /-- 同じ内容の値を、別の作り方で作る文 -/
  alt : String → List String
  /-- 値の説明（期待する行の説明に使う） -/
  note : String
  deriving Inhabited

/-- 整数の値（`ty` は型の名前、`width` は型の幅） -/
def intSample (tag : Nat) (ty : String) (width : Nat) (v : Int) : Sample :=
  let stmt := fun (n : String) => [s!"{ty} {n} = {v};"]
  { tag, payload := .int width v, make := stmt, alt := stmt, note := s!"{ty} の {v}" }

/-- `char` の値（`code` は値、`lit` はCmの文字リテラル） -/
def charSample (tag : Nat) (code : Nat) (lit : String) : Sample :=
  let stmt := fun (n : String) => [s!"char {n} = {lit};"]
  { tag, payload := .int 8 code, make := stmt, alt := stmt, note := s!"char の {lit}" }

/-- `bool` の値 -/
def boolSample (tag : Nat) (b : Bool) : Sample :=
  let stmt := fun (n : String) => [s!"bool {n} = {boolText b};"]
  { tag, payload := .bool b, make := stmt, alt := stmt, note := s!"bool の {boolText b}" }

/-- `string` の値（内容は `head ++ tail`。別の作り方では、2つの部分を実行時に連結する） -/
def textSample (tag : Nat) (head tail : String) : Sample :=
  { tag, payload := .text (head ++ tail)
    make := fun n => [s!"string {n} = {textLit (head ++ tail)};"]
    alt := fun n => [s!"string {n} = join({textLit head}, {textLit tail});"]
    note := s!"string の {textLit (head ++ tail)}" }

/-- `null` -/
def nullSample (tag : Nat) : Sample :=
  { tag, payload := .none, make := fun _ => [], alt := fun _ => [], note := "null" }

/-- `Pt` の値（別の作り方では、フィールドを1つずつ代入する） -/
def ptSample (tag : Nat) (x y : Int) : Sample :=
  { tag, payload := .record [.int 32 x, .int 32 y]
    make := fun n => [s!"Pt {n} = Pt\{x: {x}, y: {y}};"]
    alt := fun n => [s!"Pt {n};", s!"{n}.x = {x};", s!"{n}.y = {y};"]
    note := s!"Pt\{x: {x}, y: {y}}" }

/-- `Named` の値（名前は `head ++ tail`。別の作り方では、名前を実行時に連結する） -/
def namedSample (tag : Nat) (head tail : String) (id : Int) : Sample :=
  { tag, payload := .record [.text (head ++ tail), .int 32 id]
    make := fun n => [s!"Named {n} = Named\{name: {textLit (head ++ tail)}, id: {id}};"]
    alt := fun n => [s!"Named {n} = Named\{name: join({textLit head}, {textLit tail}), id: {id}};"]
    note := s!"Named\{name: {textLit (head ++ tail)}, id: {id}}" }

/-- `Trio` の値（別の作り方では、フィールドを1つずつ代入する） -/
def trioSample (tag : Nat) (a b c : Int) : Sample :=
  { tag, payload := .record [.int 64 a, .int 64 b, .int 64 c]
    make := fun n => [s!"Trio {n} = Trio\{a: {a}, b: {b}, c: {c}};"]
    alt := fun n => [s!"Trio {n};", s!"{n}.a = {a};", s!"{n}.b = {b};", s!"{n}.c = {c};"]
    note := s!"Trio\{a: {a}, b: {b}, c: {c}}" }

/-- `int` を要素とするスライスの値（別の作り方では、`push` で要素を足す。空のスライスは、要素を1つ入れてから `pop` で取り除く） -/
def sliceSample (tag : Nat) (xs : List Int) : Sample :=
  let shown := ", ".intercalate (xs.map toString)
  { tag, payload := .seq (xs.map (.int 32 ·))
    make := fun n => [s!"int[] {n} = [{shown}];"]
    alt := fun n =>
      if xs.isEmpty then [s!"int[] {n} = [9];", s!"{n}.pop();"]
      else [s!"int[] {n} = [];"] ++ xs.map fun x => s!"{n}.push({x});"
    note := s!"int[] の [{shown}]" }

/-- 検査するユニオンの型と、その値 -/
structure Subject where
  /-- 型の名前（`typedef` で付ける名前。生成する関数と、検査の名前にも使う） -/
  name : String
  /-- 変種に使う構造体と、型の別名の宣言（ユニオンの宣言より前に置く） -/
  structs : List String := []
  /-- 変種の型（宣言に書く順。番号は `0` から数える） -/
  arms : List Arm
  /-- 値（どの2つも、互いに違う値にする） -/
  samples : List Sample
  deriving Inhabited

namespace Subject

/-- 型の宣言 -/
def typedefDecl (s : Subject) : String := s!"typedef {s.name} = {" | ".intercalate (s.arms.map (·.ty))};"

/-- 番号 `i` の値 -/
def sample (s : Subject) (i : Nat) : Sample := s.samples.getD i default

/-- 番号 `i` の値の、意味論での表し方 -/
def value (s : Subject) (i : Nat) : Variant.Value :=
  { tag := (s.sample i).tag, payload := (s.sample i).payload }

/-- 値の数 -/
def size (s : Subject) : Nat := s.samples.length

/-- 番号 `t` の変種 -/
def arm (s : Subject) (t : Nat) : Arm := s.arms.getD t default

/-- 番号 `t` の変種を持つ値の番号 -/
def ofArm (s : Subject) (t : Nat) : List Nat := (List.range s.size).filter fun i => (s.sample i).tag == t

/-- `null` の変種の番号 -/
def nullTag (s : Subject) : Nat := (s.arms.findIdx? (· == nullArm)).getD 0

/-- 番号から値を作る関数の名前（`alt` が真なら、別の作り方で作る関数） -/
def makeName (s : Subject) (alt : Bool) : String := if alt then s!"mk_{s.name}_alt" else s!"mk_{s.name}"

/-- 番号 `i` の値を作って返す文（変種と同じ型の変数に入れてから、ユニオンへ変換する。`null` は、そのまま変換する） -/
def branch (s : Subject) (alt : Bool) (i : Nat) : String :=
  let v := s!"v{i}"
  let stmts := if alt then (s.sample i).alt v else (s.sample i).make v
  " ".intercalate (stmts ++ [if stmts.isEmpty then s!"return null as {s.name};" else s!"return {v} as {s.name};"])

/-- 番号から値を作る関数（値ごとに、分岐を分ける） -/
def makeDecl (s : Subject) (alt : Bool) : String :=
  fnDecl s!"{s.name} {s.makeName alt}(int k)" ((List.range s.size).map fun i =>
    if i + 1 < s.size then s!"if (k == {i}) \{ {s.branch alt i} }" else s.branch alt i)

/-- 2つの値を仮引数で受け取って比べる関数の名前 -/
def cmpName (s : Subject) (rel : Rel) : String := s!"{rel.name}_{s.name}"

/-- 2つの値を仮引数で受け取って比べる関数 -/
def cmpDecl (s : Subject) (rel : Rel) : String :=
  s!"bool {s.cmpName rel}({s.name} x, {s.name} y) \{ return x {rel.symbol} y; }"

/-- 型の宣言と、値を作る関数（文字列を連結する関数は、使うときだけ足す） -/
def baseDecls (s : Subject) : List String :=
  let makers := [s.makeDecl false, s.makeDecl true]
  s.structs ++ [s.typedefDecl] ++ (if makers.any (hasPart · "join(") then [joinDecl] else []) ++ makers

/-- 型の宣言、値を作る関数、値どうしを比べる関数 -/
def decls (s : Subject) : List String := s.baseDecls ++ Rel.all.map s.cmpDecl

end Subject

/-- `int | string`（チュートリアルの「ユニオンの等値比較」の例と同じ形） -/
def isSubject : Subject :=
  { name := "IS"
    arms := [intArm "int" 32, textArm]
    samples := [
      intSample 0 "int" 32 1, intSample 0 "int" 32 2, intSample 0 "int" 32 (-1),
      textSample 1 "hel" "lo", textSample 1 "" "", textSample 1 "hel" "lp", textSample 1 "" "1",
      textSample 1 "こん" "にちは" ] }

/--
8つの整数型を全て変種に持つユニオン。

どの型にも、`1` と、全てのビットが1の値を用意する（型が違えば、ビットの並びが同じでも等しくない）。
`short` の `257` は下位の8ビットが `1` と同じで、`long` の `4294967297` は下位の32ビットが `1` と同じである（上位のビットまで比べることを確かめる）。
-/
def numSubject : Subject :=
  { name := "Num"
    arms := [
      intArm "tiny" 8, intArm "utiny" 8, intArm "short" 16, intArm "ushort" 16,
      intArm "int" 32, intArm "uint" 32, intArm "long" 64, intArm "ulong" 64 ]
    samples := [
      intSample 0 "tiny" 8 1, intSample 1 "utiny" 8 1, intSample 2 "short" 16 1, intSample 3 "ushort" 16 1,
      intSample 4 "int" 32 1, intSample 5 "uint" 32 1, intSample 6 "long" 64 1, intSample 7 "ulong" 64 1,
      intSample 0 "tiny" 8 (-1), intSample 1 "utiny" 8 255, intSample 2 "short" 16 (-1), intSample 3 "ushort" 16 65535,
      intSample 4 "int" 32 (-1), intSample 5 "uint" 32 4294967295, intSample 6 "long" 64 (-1),
      intSample 7 "ulong" 64 18446744073709551615,
      intSample 2 "short" 16 257, intSample 6 "long" 64 4294967297 ] }

/-- `bool | char | int`（`true` と `'\x01'` と `1`、`false` と `'\0'` と `0`、`'a'` と `97` は、ビットの並びが同じになる） -/
def flagSubject : Subject :=
  { name := "Flag"
    arms := [boolArm, charArm, intArm "int" 32]
    samples := [
      boolSample 0 true, charSample 1 1 "'\\x01'", intSample 2 "int" 32 1,
      boolSample 0 false, charSample 1 0 "'\\0'", intSample 2 "int" 32 0,
      charSample 1 97 "'a'", intSample 2 "int" 32 97 ] }

/-- `Eq` を導出した構造体、`int`、スライスを変種に持つユニオン -/
def figSubject : Subject :=
  { name := "Fig"
    structs := [ptDecl]
    arms := [ptArm, intArm "int" 32, sliceArm]
    samples := [
      ptSample 0 1 2, ptSample 0 1 3, ptSample 0 2 2, intSample 1 "int" 32 1,
      sliceSample 2 [1, 2], sliceSample 2 [1, 3], sliceSample 2 [], sliceSample 2 [1, 2, 3], sliceSample 2 [1] ] }

/-- `string` のフィールドを持つ構造体と、`string` を変種に持つユニオン -/
def whoSubject : Subject :=
  { name := "Who"
    structs := [namedDecl]
    arms := [namedArm, textArm]
    samples := [
      namedSample 0 "" "a" 1, namedSample 0 "a" "" 2, namedSample 0 "" "b" 1,
      textSample 1 "a" "", textSample 1 "" "" ] }

/-- 大きさの違う変種が混ざるユニオン（`tiny` は1バイト、`long` と `string` は8バイト、`Trio` は24バイト） -/
def mixSubject : Subject :=
  { name := "Mix"
    structs := [trioDecl]
    arms := [intArm "tiny" 8, intArm "long" 64, textArm, trioArm]
    samples := [
      intSample 0 "tiny" 8 5, intSample 0 "tiny" 8 (-1), intSample 1 "long" 64 5, intSample 1 "long" 64 (-1),
      textSample 2 "" "5", trioSample 3 (-1) (-1) (-1), trioSample 3 (-1) (-1) 5, trioSample 3 5 (-1) (-1) ] }

/-- `int | null` -/
def nuSubject : Subject :=
  { name := "NU"
    arms := [intArm "int" 32, nullArm]
    samples := [nullSample 1, intSample 0 "int" 32 0, intSample 0 "int" 32 3] }

/-- `string | null` -/
def mtSubject : Subject :=
  { name := "MT"
    arms := [textArm, nullArm]
    samples := [nullSample 1, textSample 0 "" "", textSample 0 "" "a"] }

/-- `null | int | string`（`null` が先頭の変種） -/
def triSubject : Subject :=
  { name := "Tri"
    arms := [nullArm, intArm "int" 32, textArm]
    samples := [nullSample 0, intSample 1 "int" 32 0, textSample 2 "" "", intSample 1 "int" 32 1, textSample 2 "" "0"] }

/-- `long | string`（`long` の `4294967301` は、下位の32ビットが `5` と同じである） -/
def lsSubject : Subject :=
  { name := "LS"
    arms := [intArm "long" 64, textArm]
    samples := [
      intSample 0 "long" 64 5, intSample 0 "long" 64 (-1), intSample 0 "long" 64 4294967295,
      intSample 0 "long" 64 4294967301, textSample 1 "" "5" ] }

/-- 検査する全てのユニオン -/
def allSubjects : List Subject :=
  [isSubject, numSubject, flagSubject, figSubject, whoSubject, mixSubject, nuSubject, mtSubject, triSubject, lsSubject]

-- どの値も、変種の番号が変種の数より小さく、変種の型の変数を作る文で始まる（`null` は文を持たない）
#guard allSubjects.all fun s => (List.range s.size).all fun i =>
  let x := s.sample i
  x.tag < s.arms.length &&
  [x.make "v", x.alt "v"].all fun stmts =>
    if s.arm x.tag == nullArm then stmts.isEmpty && x.payload == .none
    else (stmts.headD "").startsWith s!"{(s.arm x.tag).ty} v"
-- どの2つの値も、互いに違う値である（番号が同じことと、値が等しいことが一致する）
#guard allSubjects.all fun s => (allPairs s.size).all fun (i, j) =>
  let r := Variant.eq (s.value i) (s.value j)
  !r.unspec && r.val == (i == j)
-- どの変種にも、値が1つ以上ある
#guard allSubjects.all fun s => (List.range s.arms.length).all fun t => !(s.ofArm t).isEmpty
-- 変種の名前は、ユニオンの中で重ならない
#guard allSubjects.all fun s => (dedup (s.arms.map (·.label))).length == s.arms.length

-- 生成する宣言の形
#guard isSubject.typedefDecl == "typedef IS = int | string;"
#guard figSubject.typedefDecl == "typedef Fig = Pt | int | int[];"
#guard triSubject.typedefDecl == "typedef Tri = null | int | string;"
#guard nuSubject.makeDecl false ==
  "NU mk_NU(int k) {\n    if (k == 0) { return null as NU; }\n    if (k == 1) { int v1 = 0; return v1 as NU; }\n    int v2 = 3; return v2 as NU;\n}"
#guard mtSubject.makeDecl true ==
  "MT mk_MT_alt(int k) {\n    if (k == 0) { return null as MT; }\n    if (k == 1) { string v1 = join(\"\", \"\"); return v1 as MT; }\n    string v2 = join(\"\", \"a\"); return v2 as MT;\n}"
#guard figSubject.branch true 0 == "Pt v0; v0.x = 1; v0.y = 2; return v0 as Fig;"
#guard figSubject.branch true 4 == "int[] v4 = []; v4.push(1); v4.push(2); return v4 as Fig;"
#guard figSubject.branch true 6 == "int[] v6 = [9]; v6.pop(); return v6 as Fig;"
#guard whoSubject.branch false 0 == "Named v0 = Named{name: \"a\", id: 1}; return v0 as Who;"
#guard whoSubject.branch true 0 == "Named v0 = Named{name: join(\"\", \"a\"), id: 1}; return v0 as Who;"
#guard isSubject.cmpDecl .ne == "bool ne_IS(IS x, IS y) { return x != y; }"
#guard isSubject.decls.contains joinDecl && !numSubject.decls.contains joinDecl && flagSubject.decls.length == 5
#guard nuSubject.nullTag == 1 && triSubject.nullTag == 0

end CmVerify.Items.Cm.Op15
