import CmVerify.Gen.Zero.Forms
import CmVerify.Items.Cm.Life03.Script

/-!
# `CM-LIFE-03` の、疑似乱数で作った型と操作の列

疑似乱数で作った構造体の値を、変数、フィールド、要素、ポインタの指す先の間で複製し、間に一部や全体の書き込みをはさむ。
期待する値は、同じ操作の列を `CmVerify/Spec/Copy.lean` で行って求める。
-/

namespace CmVerify.Items.Cm.Life03

open CmVerify.Gen
open CmVerify.Gen.Zero (Kind Form forms draw spaced twice fn)
open CmVerify.Spec.Copy (State Value Op)

/-- 葉の中の、スライスの要素の並び（`given` の値と、もう1つの値） -/
def sliceLeaf (k : Kind) : Option ((String × Value) × (String × Value)) :=
  let given := (k.source, Value.elems (match ofValue k.value with | .array xs => xs | _ => []))
  if k.family != .slice then none
  else if k.tag.endsWith "strings" then some (given, ("[\"p\", \"\", \"qrs\"]", .elems [txt "p", txt "", txt "qrs"]))
  else if k.tag.endsWith "bigs" then some (given, (s!"[{bigCode 1 "n" 2}, {bigCode 3 "" 4}]", .elems [bigOf 1 "n" 2, bigOf 3 "" 4]))
  else some (given, ("[8, 9, 10]", .elems [num 8, num 9, num 10]))

/-- 別名でない型の対象 -/
def rawSubject (k : Kind) : Subject := subjectOf (if k.tag.startsWith "alias_" then (k.tag.drop 6).toString else k.tag)

/-- 数値の型かどうか -/
def isNumber (k : Kind) : Bool :=
  ["tiny", "short", "int", "long", "isize", "utiny", "ushort", "uint", "ulong", "usize", "float", "double", "ufloat", "udouble"].contains (rawSubject k).kind.type

/-- 葉へ書く、2つの値（ソースと値。数値は、葉の型の値にして書くので、代入の変換に頼らない） -/
def leafValues (k : Kind) : (String × Value) × (String × Value) := match sliceLeaf k with
  | some r => r
  | none =>
    let whole := ((rawSubject k).steps.filterMap fun (_, c) => if c.path.isEmpty then some c else none).getLast?.getD default
    let typed (code : String) := if isNumber k then s!"(({code}) as {(rawSubject k).kind.type})" else code
    ((typed k.source, ofValue k.value), (typed ((whole.code.dropEnd 1).toString.drop 4 |>.toString), whole.value))

/-- 葉の場所と型（場所は、部品の番号の並びと、ソースの両方で表す） -/
partial def leavesOf (path : List Nat) (place : String) : Form → List (List Nat × String × Kind)
  | .leaf k => [(path, place, k)]
  | .record _ fs => ((List.range fs.length).zip fs).flatMap fun (i, f) => leavesOf (path ++ [i]) s!"{place}.f{i}" f
  | .many n e => (List.range n).flatMap fun i => leavesOf (path ++ [i]) s!"{place}[{i}]" e

/-- 全ての葉へ、`pick` で選んだ値を入れた値（ソースと値） -/
partial def fill (pick : Kind → String × Value) : Form → String × Value
  | .leaf k => pick k
  | .record name fs =>
    let vs := fs.map (fill pick)
    (s!"{name} \{ {", ".intercalate ((List.range fs.length).zip vs |>.map fun (i, v) => s!"f{i}: {v.1}")} }", .struct (vs.map (·.2)))
  | .many n e => let v := fill pick e; (s!"[{", ".intercalate (List.replicate n v.1)}]", .array (List.replicate n v.2))

/-- 値の全ての葉の表記を、空白で区切って並べる -/
partial def leafTexts : Form → Value → List String
  | .leaf _, v => [show_ v]
  | .record _ fs, .struct vs => (fs.zip vs).flatMap fun (f, v) => leafTexts f v
  | .many _ e, .array vs => vs.flatMap fun v => leafTexts e v
  | _, _ => ["?"]

/-- 値を置く場所（読み書きの式） -/
def slots : List String := ["a", "b", "xs[0]", "xs[2]", "o.v", "ss[0]", "ss[1]", "(*p)"]

/-- 操作を1つ選んで、文と操作を足す（`echo` は、値を返すだけの関数の名前） -/
def act (echo : String) (f : Form) (leaves : List (List Nat × String × Kind)) (d : Draft) : StateM Nat Draft := do
  let i ← draw slots.length
  let j ← draw slots.length
  let place (n : Nat) := slots.getD n "a"
  match ← draw 10 with
  | 0 | 1 | 2 | 3 => return (d.code [s!"{place i} = {place j};"]).run [.assign i j]
  | 4 | 5 | 6 =>
    let (path, tail, k) := leaves.getD (← draw leaves.length) default
    let (x, y) := leafValues k
    let (code, v) := if (← draw 2) == 0 then x else y
    return (d.code [s!"{place i}{tail} = {code};"]).run [.write i path v]
  | 7 =>
    let first ← draw 2
    let (code, v) := fill (fun k => let (x, y) := leafValues k; if first == 0 then x else y) f
    return (d.code [s!"{place i} = {code};"]).run [.write i [] v]
  | 8 => return (d.code [s!"{place i} = {echo}({place j});"]).run [.assign i j]
  | _ =>
    -- 入れ替え（番号が最後の変数を、一時変数に使う）
    let w := slots.length
    return (d.code [s!"w = {place i};", s!"{place i} = {place j};", s!"{place j} = w;"]).run [.assign w i, .assign i j, .assign j w]

/-- 1つの型の検査 -/
def randomCase (index : Nat) (f : Form) (seed : Nat) : ExecCase := Id.run do
  let name := s!"random_{index}"
  -- 同じプログラムに入る他の検査と、名前が重ならないようにする
  let (box, echo, allText) := (s!"Box_{index}", s!"echo_{index}", s!"all_text_{index}")
  let type := f.type
  let leaves := leavesOf [] "" f
  let pick (n : Nat) := fill (fun k => let (x, y) := leafValues k; if n == 0 then x else y) f
  let (x, y) := (pick 0, pick 1)
  let mut d : Draft := {}
  -- 場所は、順に、`a` から `(*p)` まで
  d := d.code [s!"{type} a = {x.1};", s!"{type} b = {y.1};", s!"{type}[3] xs = [{y.1}, {x.1}, {x.1}];", s!"{box} o = {box} \{ front: 1, v: {y.1}, back: 2 };",
    s!"{type}[] ss = [{x.1}, {y.1}];", s!"{type} home = {x.1};", s!"{type}* p = &home;", s!"{type} w = {y.1};"]
  d := d.run ([x.2, y.2, y.2, x.2, y.2, x.2, y.2, x.2, y.2].map .make)
  let mut s := seed
  let mut texts : List String := []
  for round in List.range 4 do
    for _ in List.range 5 do
      let (d', s') := (act echo f leaves d).run s
      d := d'; s := s'
    for (i, v) in (List.range slots.length).zip slots do
      -- 読む量を減らすため、反復ごとに半分の場所を読み、最後に全ての場所を読む
      if round == 3 || i % 2 == round % 2 then
        d := d.code [s!"r = r + {allText}({v}) + \" \";"]
        texts := texts ++ leafTexts f (Spec.Copy.read d.state i)
    d := d.code ["r = r + \"| \";"]
    texts := texts ++ ["|"]
  let view := fn s!"string {allText}({type} v)" [s!"return {" + \" \" + ".intercalate (leaves.map fun (_, t, k) => s!"{k.text}(v{t})")};"]
  let globals := leaves.flatMap fun (_, _, k) => (rawSubject k).kind.decls
  return twice name (dedup (globals ++ f.decls ++ [s!"struct {box} \{ tiny front; {type} v; tiny back; }", fn s!"{type} {echo}({type} v)" ["return v;"], view])) d.lines (spaced texts) "操作の列の後の値"

/-- コンパイルが遅くならない型かどうか（ユニオンとペイロード付きenumの複製は、バイトごとの命令に分かれる） -/
def light (f : Form) : Bool := ((leavesOf [] "" f).filter fun (_, _, k) => match k.value with | .variant .. => true | _ => false).length ≤ 3

/-- 疑似乱数で作った型と操作の列の検査 -/
def randomCases (level : Level) (seed : Nat) : List ExecCase :=
  let n := if level == .full then 120 else 18
  let picked := ((forms (seed * 7919 + 3) (2 * n)).filter light).take n
  ((List.range picked.length).zip picked).map fun (i, f) => randomCase i f (seed * 104729 + i * 31 + 1)

end CmVerify.Items.Cm.Life03
