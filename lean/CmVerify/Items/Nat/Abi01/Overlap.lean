import CmVerify.Items.Nat.Abi01.Forms

/-!
# 引数と、戻り値の書き込み先が、同じ場所になる呼び出し

16バイトを超える構造体は、呼び出した側が渡したアドレスへ、呼ばれた側が戻り値を書き込む。
`v = turned(v)` では、引数を読む場所と、戻り値を書く場所が同じになりうるので、フィールドを1つずつ書きながら読むと、値が壊れる。
同じ型のフィールドを1つずつずらす関数を使って、どのフィールドを先に書いても、壊れたことが値に現れるようにする。
-/

namespace CmVerify.Items.Nat.Abi01

open CmVerify.Gen.Generic

/-- 同じ型のフィールドを `n` 個並べた構造体 -/
structure Ring where
  elem : Kind
  size : Nat

namespace Ring

def tag (r : Ring) : String := s!"{r.elem.tag}{r.size}"
def name (r : Ring) : String := s!"Ring_{r.tag}"
def slots (r : Ring) : List Nat := List.range r.size

/-- フィールドに `ns` の番号の値を入れたリテラル -/
def lit (r : Ring) (ns : List Nat) : String := r.name ++ "{" ++ ", ".intercalate (ns.zipIdx.map fun (n, j) => s!"m{j}: {r.elem.lit n}") ++ "}"
def shown (r : Ring) (ns : List Nat) : String := "/".intercalate (ns.map r.elem.shown)
def view (r : Ring) (p : String) : String := "/".intercalate (r.slots.map fun j => r.elem.view s!"{p}.m{j}")

/-- `p`（`.` か `->` まで含む）のフィールドを1つずつずらした値を返す文 -/
def turned (r : Ring) (p : String) : String := "return " ++ r.name ++ "{" ++ ", ".intercalate (r.slots.map fun j => s!"m{j}: {p}m{(j + 1) % r.size}") ++ "};"

def decls (r : Ring) : List String :=
  r.elem.uses ++ [s!"struct {r.name} \{ " ++ " ".intercalate (r.slots.map fun j => s!"{r.elem.ty} m{j};") ++ " }", fn s!"{r.name} turned_{r.tag}({r.name} s)" [r.turned "s."]]

end Ring

/-- 番号の並びを1つずらす -/
def rotate : List Nat → List Nat
  | [] => []
  | n :: ns => ns ++ [n]

def ring (name : String) (r : Ring) (decls body : List String) (want : List (List Nat)) : ExecCase :=
  { name := s!"overlap_{name}_{r.tag}", decls := r.decls ++ decls, body, expect := lines (want.map r.shown) }

def overlaps (r : Ring) : List ExecCase :=
  let a := r.slots.map (· + 5)
  let b := r.slots.map (· + 5 + r.size)
  let T := r.name
  let f := s!"turned_{r.tag}"
  let show_ := fun (p : String) => say (r.view p)
  -- `x` の `j` 番目は、`s` の `j` 番目と `t` の次の番目を、交互に選ぶ
  let blend := fun (s t : List Nat) => r.slots.map fun j => if j % 2 == 0 then t.getD ((j + 1) % r.size) 0 else s.getD j 0
  let blendDecl := fn s!"{T} blend_{r.tag}({T} s, {T} t)" ["return " ++ T ++ "{" ++ ", ".intercalate (r.slots.map fun j => s!"m{j}: " ++ (if j % 2 == 0 then s!"t.m{(j + 1) % r.size}" else s!"s.m{j}")) ++ "};"]
  let global := fun (name : String) => s!"{T} {name}_{r.tag} = {r.lit a};"
  let holder := s!"struct Turner_{r.tag} \{ int level; {T} inner; }"
  [ring "variable" r [] [s!"{T} v = {r.lit a};", s!"v = {f}(v);", show_ "v", s!"v = {f}({f}(v));", show_ "v"] [rotate a, rotate (rotate (rotate a))],
   ring "blend" r [blendDecl] [s!"{T} v = {r.lit a};", s!"{T} w = {r.lit b};", s!"v = blend_{r.tag}(w, v);", show_ "v", s!"w = blend_{r.tag}(w, w);", show_ "w"] [blend b a, blend b b],
   ring "element" r [] [s!"{T}[2] cells = [{r.lit a}, {r.lit b}];", s!"for (int i = 0; i < 2; i++) \{ cells[i] = {f}(cells[i]); }", show_ "cells[0]", show_ "cells[1]"] [rotate a, rotate b],
   ring "global" r [global "ring"] [s!"ring_{r.tag} = {f}(ring_{r.tag});", show_ s!"ring_{r.tag}"] [rotate a],
   ring "global_read" r [global "wheel", fn s!"{T} next_{r.tag}(int n)" [r.turned s!"wheel_{r.tag}."]] [s!"wheel_{r.tag} = next_{r.tag}(1);", show_ s!"wheel_{r.tag}", s!"wheel_{r.tag} = next_{r.tag}(1);", show_ s!"wheel_{r.tag}"]
     [rotate a, rotate (rotate a)],
   ring "field" r [holder] [s!"Turner_{r.tag} h = Turner_{r.tag}\{level: 1, inner: {r.lit a}};", s!"h.inner = {f}(h.inner);", show_ "h.inner"] [rotate a],
   ring "pointer" r [fn s!"{T} peek_{r.tag}({T}* p)" [r.turned "p->"]] [s!"{T}[2] cells = [{r.lit a}, {r.lit b}];", s!"{T}* p = &cells[1];", s!"*p = {f}(*p);", show_ "cells[1]", s!"*p = peek_{r.tag}(p);", show_ "cells[1]", show_ "cells[0]"]
     [rotate b, rotate (rotate b), a],
   ring "self" r [holder, s!"impl Turner_{r.tag} \{\n    {T} ahead() \{ {r.turned "self.inner."} }\n    void step() \{ self.inner = self.ahead(); self.level = self.level + 1; }\n}"]
     [s!"Turner_{r.tag} h = Turner_{r.tag}\{level: 1, inner: {r.lit a}};", "h.step();", show_ "h.inner", "h.inner = h.ahead();", show_ "h.inner"] [rotate a, rotate (rotate a)]]

/-- 値で渡す大きさ（8、16バイト）と、ポインタで渡す大きさ（20、24、32、64バイト） -/
def rings : List Ring := [⟨short, 4⟩, ⟨long, 2⟩, ⟨int, 5⟩, ⟨long, 3⟩, ⟨double, 4⟩, ⟨long, 8⟩]

#guard rotate [1, 2, 3] == [2, 3, 1]
-- ずらした値は、元の値と違う
#guard rings.all fun r => r.shown (rotate (r.slots.map (· + 5))) != r.shown (r.slots.map (· + 5))

end CmVerify.Items.Nat.Abi01
