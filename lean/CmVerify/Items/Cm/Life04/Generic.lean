import CmVerify.Items.Cm.Life04.Extras

/-!
# `CM-LIFE-04` の、型引数の型を変えたジェネリック構造体

ジェネリック構造体のメソッドは、型引数の型ごとに具体化される。
大きさと種類の違う型を型引数にして、同じメソッドが、それぞれの大きさのフィールドを書き換えることを確かめる。
-/

namespace CmVerify.Items.Cm.Life04

open CmVerify.Gen
open CmVerify.Spec.Receiver

/-- 型引数にする型 -/
structure Element where
  tag : String
  type : String
  decls : List String := []
  /-- `n` 番目の値（ソースと値） -/
  value : Nat → String × Value
  text : String → String := fun e => s!"\"\{{e}}\""

def elements : List Element := [
  { tag := "tiny", type := "tiny", value := fun n => (s!"(-{n + 1} as tiny)", .num (-(n + 1 : Int))) },
  { tag := "ushort", type := "ushort", value := fun n => (s!"({65000 + n} as ushort)", .num (65000 + n : Nat)) },
  { tag := "uint", type := "uint", value := fun n => (s!"({4000000000 + n} as uint)", .num (4000000000 + n : Nat)) },
  { tag := "bool", type := "bool", value := fun n => (toString (n % 3 == 0), .word (toString (n % 3 == 0))) },
  { tag := "char", type := "char", value := fun n => let c := Char.ofNat (97 + n % 26); (s!"'{c}'", .word c.toString) },
  { tag := "double", type := "double", value := fun n => (s!"{n}.25", .word s!"{n}.25") },
  { tag := "string", type := "string", value := fun n => (s!"\"t{n}\"", .word s!"t{n}") },
  { tag := "enum", type := "Hue", decls := ["enum Hue { Red, Green, Blue }"], value := fun n => (s!"Hue::{["Red", "Green", "Blue"].getD (n % 3) ""}", .num (n % 3 : Nat)), text := fun e => s!"\"\{{e} as int}\"" },
  { tag := "point", type := "Point", decls := pointOf.all, value := fun n => (pointSrc n (n + 50), point n (n + 50)), text := pointOf.text },
  { tag := "big", type := "Big", decls := big.all, value := big.make, text := big.text } ]

/-- 仮引数の値を入れるメソッド -/
def Element.store (e : Element) : Method :=
  { name := "store", params := "T v", args := fun d => (e.value (90 + d.toNat)).1, code := ["self.v = v;", "self.n++;"], body := fun d => [set [0] (e.value (90 + d.toNat)).2, upd [2] (· + 1)] }

/-- 型引数を `e` にしたジェネリック構造体 -/
def Element.subject (e : Element) : Subject :=
  { cell with
    tag := s!"cell_{e.tag}", type := s!"Cell<{e.type}>", decls := e.decls ++ cell.decls
    view := [s!"return \"(\" + {e.text "v.v"} + \" \" + {e.text "v.w"} + \" \{v.n})\";"]
    make := fun i => let (a, b) := (e.value (2 * i), e.value (2 * i + 1)); (s!"Cell<{e.type}> \{ v: {a.1}, w: {b.1}, n: {30 + i} }", .parts [a.2, b.2, .num (30 + i)])
    forms := [e.store] }

/-- 型引数を2つ持つジェネリック構造体 -/
def duo : Subject :=
  { tag := "duo", type := "Duo<tiny, long>", decls := ["struct Duo<A, B> { A first; B second; A third; }"], head := "impl<A, B> Duo<A, B>", global := false, view := ["return \"({v.first} {v.second} {v.third})\";"]
    make := fun i => (s!"Duo<tiny, long> \{ first: {i + 1}, second: {5000000000 + i}, third: {i + 40} }", nums [i + 1, 5000000000 + i, i + 40])
    go := { name := "go", code := ["A t = self.first;", "self.first = self.third;", "self.third = t;"], body := fun _ => [swap [0] [2]] }
    part := { name := "part", code := ["self.third = self.first;"], body := fun _ => [from_ [2] [0]] }
    forms := [ { name := "store", params := "A a, B b", args := fun d => s!"({d + 60} as tiny), {6000000000 + d}", code := ["self.first = a;", "self.second = b;"], body := fun d => [set [0] (.num (d + 60)), set [1] (.num (6000000000 + d))] } ] }

/-- ジェネリック構造体のレシーバの検査 -/
def cellCases : List ExecCase :=
  let places := ["local", "element_variable", "arrow", "pointer_param", "self_again"]
  let at_ (s : Subject) : List ExecCase := ((placesOf s).filter fun p => places.contains p.name).map fun p => p.case s s!"{p.name}_{s.tag}" s.script
  (elements.flatMap fun e =>
    let s := e.subject
    at_ s ++ formCases s ++ [
      scripted "generic_function" "ジェネリック関数の中の、ジェネリック構造体へのポインタを通した呼び出しの後の値" s ["<T> void push_on(Cell<T>* c, T v) { c->store(v); (*c).go(4); c->store(v); }"] (aroundVal s)
        [{ lines := around s ++ [s!"{e.type} x = {(e.value 91).1};", "push_on(&a, x);"], acts := [act [1] e.store 1, act [1] s.go 4, act [1] e.store 1], reads := aroundReads }] ])
    ++ at_ duo ++ formCases duo

end CmVerify.Items.Cm.Life04
