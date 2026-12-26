import CmVerify.Gen.Zero.Forms
import CmVerify.Items.Cm.Life04.Extras

/-!
# `CM-LIFE-04` の、疑似乱数で作った型とメソッド

フィールドの型と並びを疑似乱数で決めた構造体に、`self` を書き換えるメソッドを疑似乱数で作り、いろいろな置き場所の値に対して呼び出す。
期待する値は、同じ呼び出しの列を `CmVerify/Spec/Receiver.lean` で行って求める。
-/

namespace CmVerify.Items.Cm.Life04

open CmVerify.Gen
open CmVerify.Gen.Zero (draw fn twice spaced)
open CmVerify.Spec.Receiver

/-! ## 型 -/

/-- 一番内側のフィールドの型 -/
structure Leaf where
  type : String
  /-- `n` 番目の値（ソースと値） -/
  value : Nat → String × Value
  /-- 値を文字列にする式 -/
  text : String → String
  /-- 前の値から計算した値を書く文と、その効果（溢れない計算だけを使う） -/
  grow : String → String × (Value → Value)
  deriving Inhabited

/-- `bits` ビットの整数の型の値（全てのビットが変わるように、大きい奇数を掛ける） -/
def wholeLeaf (type : String) (bits : Nat) (signed : Bool) : Leaf :=
  { type, text := fun e => s!"\"\{{e}}\""
    value := fun n =>
      let raw := ((n + 1) * 11400714819323198485 / 2 ^ (64 - bits)) % 2 ^ bits
      let v : Int := if signed && raw ≥ 2 ^ (bits - 1) then (raw : Int) - 2 ^ bits else raw
      (s!"(({v}) as {type})", .num v)
    grow := fun e => (s!"{e} /= (3 as {type});", fun v => match v with | .num n => .num (n.tdiv 3) | v => v) }

/-- 浮動小数の型（値は、4倍した整数で表す） -/
def quarterLeaf (type : String) (part : Nat) : Leaf :=
  { type, value := fun n => (s!"({n * 37 + 1}.{part * 25} as {type})", .num (4 * (n * 37 + 1) + part)), text := fun e => s!"quarters({e} as double)"
    grow := fun e => (s!"{e} += (2.25 as {type});", fun v => match v with | .num n => .num (n + 9) | v => v) }

def leafTypes : List Leaf := [
  wholeLeaf "tiny" 8 true, wholeLeaf "utiny" 8 false, wholeLeaf "short" 16 true, wholeLeaf "ushort" 16 false, wholeLeaf "int" 32 true, wholeLeaf "uint" 32 false, wholeLeaf "long" 60 true,
  quarterLeaf "float" 2, quarterLeaf "double" 3,
  { type := "bool", value := fun n => (toString (n % 2 == 0), .word (toString (n % 2 == 0))), text := fun e => s!"\"\{{e}}\""
    grow := fun e => (s!"{e} = !{e};", fun v => .word (if v == .word "true" then "false" else "true")) },
  { type := "char", value := fun n => let c := Char.ofNat (97 + n % 26); (s!"'{c}'", .word c.toString), text := fun e => s!"\"\{{e}}\"", grow := fun e => (s!"{e} = 'Z';", fun _ => .word "Z") },
  { type := "string", value := fun n => (s!"\"s{n}\"", .text s!"s{n}"), text := fun e => s!"\"\{{e}.len()}:\{{e}}\"", grow := fun e => (s!"{e} += \"+\";", fun v => match v with | .text t => .text (t ++ "+") | v => v) },
  { type := "Hue", value := fun n => (s!"Hue::{(["Red", "Green", "Blue"].getD (n % 3) "")}", .num (n % 3 : Nat)), text := fun e => s!"\"\{{e} as int}\""
    grow := fun e => (s!"if ({e} == Hue::Red) \{ {e} = Hue::Blue; } else \{ {e} = Hue::Red; }", fun v => .num (if v == .num 0 then 2 else 0)) } ]

/-- 型の形 -/
inductive Shape where
  | leaf (t : Leaf)
  | record (name : String) (fields : List Shape)
  | many (n : Nat) (elem : Shape)
  deriving Inhabited

namespace Shape

def type : Shape → String
  | leaf t => t.type
  | record name _ => name
  | many n e => s!"{e.type}[{n}]"

partial def decls : Shape → List String
  | leaf _ => []
  | record name fs => fs.flatMap decls ++ [s!"struct {name} \{ {" ".intercalate (fs.mapIdx fun i f => s!"{f.type} f{i};")} }"]
  | many _ e => e.decls

/-- 一番内側のフィールドと要素（場所、`self` などの後ろに書くソース、型） -/
partial def leaves (path : Path) (tail : String) : Shape → List (Path × String × Leaf)
  | leaf t => [(path, tail, t)]
  | record _ fs => (fs.mapIdx fun i f => f.leaves (path ++ [i]) s!"{tail}.f{i}").flatten
  | many n e => (List.range n).flatMap fun i => e.leaves (path ++ [i]) s!"{tail}[{i}]"

/-- 固定長配列の場所 -/
partial def arrays (path : Path) (tail : String) : Shape → List (Path × String × Nat)
  | leaf _ => []
  | record _ fs => (fs.mapIdx fun i f => f.arrays (path ++ [i]) s!"{tail}.f{i}").flatten
  | many n e => (path, tail, n) :: (List.range n).flatMap fun i => e.arrays (path ++ [i]) s!"{tail}[{i}]"

/-- 全ての葉へ、番号の違う値を入れた値（状態は、次に使う番号） -/
partial def fill : Shape → StateM Nat (String × Value)
  | leaf t => modifyGet fun n => (t.value n, n + 1)
  | record name fs => do
    let vs ← fs.mapM fill
    return (s!"{name} \{ {", ".intercalate (vs.mapIdx fun i v => s!"f{i}: {v.1}")} }", .parts (vs.map (·.2)))
  | many n e => do
    let vs ← (List.range n).mapM fun _ => fill e
    return (s!"[{", ".intercalate (vs.map (·.1))}]", .parts (vs.map (·.2)))

end Shape

/-- 型を1つ作る（`depth` は、あと何段まで入れ子にできるか） -/
partial def shapeOf (name : String) (depth : Nat) : StateM Nat Shape := do
  let k ← draw 10
  if depth == 0 || k < 6 then
    return .leaf (leafTypes.getD (← draw leafTypes.length) default)
  if k < 8 then
    return .many ((← draw 2) + 2) (← shapeOf (name ++ "a") (depth - 1))
  let count := (← draw 3) + 1
  let mut fields := []
  for i in List.range count do
    fields := fields ++ [← shapeOf s!"{name}{i}" (depth - 1)]
  return .record name fields

/-! ## メソッド -/

/-- メソッドの本体の1つの文（ソースと、`d` ごとの効果） -/
structure Line where
  code : List String
  effect : Int → List Step

/-- 文を1つ作る（`t` は、一時の変数の番号、`before` は、前に作ったメソッドの名前と本体） -/
def lineOf (shape : Shape) (t : Nat) (before : List (String × (Int → List Step))) : StateM Nat Line := do
  let leaves := shape.leaves [] ""
  let (p, tail, leaf) := leaves.getD (← draw leaves.length) default
  let (x, y) := (leaf.value (← draw 1000), leaf.value (← draw 1000))
  let write : Line := { code := [s!"self{tail} = {x.1};"], effect := fun _ => [set p x.2] }
  let (code, next) := leaf.grow s!"self{tail}"
  let grow : Line := { code := [code], effect := fun _ => [⟨p, fun self => next ((Spec.Receiver.get self p).getD default)⟩] }
  let same := leaves.filter fun (q, _, l) => q != p && l.type == leaf.type
  let (q, other, _) := same.getD (← draw (same.length + 1)) default
  let arrays := shape.arrays [] ""
  let (a, row, n) := arrays.getD (← draw (arrays.length + 1)) default
  match ← draw 10 with
  | 0 => return write
  | 1 | 2 => return grow
  | 3 => return if q.isEmpty then grow else { code := [s!"self{tail} = self{other};"], effect := fun _ => [from_ p q] }
  | 4 | 5 => return if q.isEmpty then grow else { code := [s!"{leaf.type} t{t} = self{tail};", s!"self{tail} = self{other};", s!"self{other} = t{t};"], effect := fun _ => [swap p q] }
  | 6 => return { code := ["if (d == 1) {", s!"    self{tail} = {x.1};", "} else {", s!"    self{tail} = {y.1};", "}"], effect := fun d => [set p (if d == 1 then x.2 else y.2)] }
  | 7 | 8 =>
    -- 配列の要素（構造体と配列を含む）の全体を、`d` で選んだ要素へ写す
    return if n == 0 then grow else { code := [s!"self{row}[d - 1] = self{row}[{n - 1}];"], effect := fun d => [from_ (a ++ [(d - 1).toNat]) (a ++ [n - 1])] }
  | _ => match before[← draw (before.length + 1)]? with
    | some (name, body) => return { code := [s!"self.{name}(3 - d);"], effect := fun d => body (3 - d) }
    | none => return grow

/-- メソッドを `n` 個作る（ソースと、名前と本体） -/
def methodsOf (shape : Shape) (n : Nat) : StateM Nat (List String × List (String × (Int → List Step))) := do
  let mut out : List String := []
  let mut made : List (String × (Int → List Step)) := []
  for j in List.range n do
    let mut lines : List Line := []
    for t in List.range ((← draw 4) + 1) do
      lines := lines ++ [← lineOf shape t made]
    let body := lines
    out := out ++ [s!"void m{j}(int d) \{"] ++ (lines.flatMap (·.code)).map ("    " ++ ·) ++ ["}"]
    made := made ++ [(s!"m{j}", fun d => body.flatMap fun l => l.effect d)]
  return (out, made)

/-! ## 検査 -/

/-- レシーバの書き方、読む式、場所 -/
def slots : List (String × String × Path) :=
  [("a.", "a", [0]), ("b.", "b", [1]), ("xs[0].", "xs[0]", [2, 0]), ("xs[i].", "xs[2]", [2, 2]), ("o.v.", "o.v", [3, 1]), ("ss[0].", "ss[0]", [4, 0]), ("ss[i - 1].", "ss[1]", [4, 1]), ("p->", "home", [5]), ("(*p).", "(*p)", [5])]

def randomCase (index : Nat) (seed : Nat) : ExecCase := Id.run do
  -- 同じプログラムに入る他の検査と、名前が重ならないようにする
  let (name, box, allText) := (s!"random_{index}", s!"Crate_{index}", s!"all_text_{index}")
  let ((shape, (methods, bodies)), s0) := (do
    let count := (← draw 4) + 2
    let mut fields := []
    for i in List.range count do
      fields := fields ++ [← shapeOf s!"R{index}x{i}" 2]
    let shape := Shape.record s!"R{index}" fields
    return (shape, ← methodsOf shape 4) : StateM Nat _).run seed
  let leaves := shape.leaves [] ""
  let (v, _) := ((List.range 8).mapM fun _ => shape.fill).run (seed % 1000)
  let val (i : Nat) := (v.getD i default).2
  let src (i : Nat) := (v.getD i default).1
  let type := shape.type
  let mut m : Value := .parts [val 0, val 1, .parts [val 2, val 3, val 4], .parts [.num 1, val 5, .num 2], .parts [val 6, val 7], val 0]
  let mut lines := [s!"{type} a = {src 0};", s!"{type} b = {src 1};", s!"{type}[3] xs = [{src 2}, {src 3}, {src 4}];", s!"{box} o = {box} \{ front: 1, v: {src 5}, back: 2 };",
    s!"{type}[] ss = [{src 6}, {src 7}];", s!"{type} home = {src 0};", s!"{type}* p = &home;", "int i = 2;"]
  let mut texts : List String := []
  let mut s := s0
  let leafTexts (m : Value) (p : Path) : List String := leaves.map fun (q, _, _) => shown m (p ++ q)
  for round in List.range 4 do
    for _ in List.range 5 do
      let ((slot, method, d, twice_), s') := (do return (← draw slots.length, ← draw bodies.length, (← draw 2) + 1, ← draw 4) : StateM Nat (Nat × Nat × Nat × Nat)).run s
      s := s'
      let (receiver, _, path) := slots.getD slot default
      let (call_, body) := bodies.getD method default
      if twice_ == 0 then
        -- ループの中で、2回呼び出す
        lines := lines ++ ["for (int k = 1; k < 3; k++) {", s!"    {receiver}{call_}(k);", "}"]
        m := Spec.Receiver.call (Spec.Receiver.call m path (body 1)) path (body 2)
      else
        lines := lines ++ [s!"{receiver}{call_}({d});"]
        m := Spec.Receiver.call m path (body d)
    for (j, (_, place, path)) in (List.range slots.length).zip slots do
      -- 読む量を減らすため、反復ごとに半分の場所を読み、最後に全ての場所を読む
      if round == 3 || j % 2 == round % 2 then
        lines := lines ++ [s!"r = r + {allText}({place}) + \" \";"]
        texts := texts ++ leafTexts m path
    lines := lines ++ ["r = r + \"{o.front} {o.back} | \";"]
    texts := texts ++ ["1", "2", "|"]
  let view := fn s!"string {allText}({type} v)" [s!"return {" + \" \" + ".intercalate (leaves.map fun (_, t, l) => l.text s!"v{t}")};"]
  return twice name (dedup (["enum Hue { Red, Green, Blue }", fn "string quarters(double v)" ["long n = (v * 4.0) as long;", "return \"{n}\";"]] ++ shape.decls ++ [s!"struct {box} \{ tiny front; {type} v; tiny back; }", fn s!"impl {type}" methods, view]))
    lines (spaced texts) "呼び出しの列の後の値"

/-- 疑似乱数で作った型とメソッドの検査 -/
def randomCases (level : Level) (seed : Nat) : List ExecCase :=
  (List.range (if level == .full then 120 else 18)).map fun i => randomCase i (seed * 104729 + i * 7919 + 1)

end CmVerify.Items.Cm.Life04
