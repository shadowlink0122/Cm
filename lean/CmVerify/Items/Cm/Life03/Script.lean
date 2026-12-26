import CmVerify.Items.Cm.Life03.Subjects
import CmVerify.Str

/-!
# `CM-LIFE-03` の、複製と書き換えを繰り返す検査

複製の場所（代入、実引数など）ごとに、複製を作る文を書き、型ごとの書き換えと組み合わせて、1つの関数にする。
期待する文字列は、同じ順序の操作を `CmVerify/Spec/Copy.lean` で行って求める。
-/

namespace CmVerify.Items.Cm.Life03

open CmVerify.Gen
open CmVerify.Gen.Zero (Kind note spaced twice fn)
open CmVerify.Spec.Copy (State Value Op)

/-- 文と操作を順に足していく途中の状態 -/
structure Draft where
  lines : List String := []
  state : State := {}
  /-- 変数ごとの、読むときの式 -/
  places : List String := []
  /-- 期待する表記 -/
  texts : List String := []

namespace Draft

/-- 文だけを足す -/
def code (d : Draft) (ls : List String) : Draft := { d with lines := d.lines ++ ls }

/-- 操作を行う -/
def run (d : Draft) (ops : List Op) : Draft := { d with state := Spec.Copy.run d.state ops }

/-- 新しい変数を、変数 `src` の複製で作る（`ls` は、その文。`ps` は、できた複製を読む式） -/
def copy (d : Draft) (ls ps : List String) (src : Nat := 0) (clone : Bool := false) : Draft :=
  { d.code ls with places := d.places ++ ps, state := Spec.Copy.run d.state (ps.map fun _ => if clone then .clone src else .copy src) }

/-- 全ての変数を読む文と、期待する表記を足す -/
def look (d : Draft) (k : Kind) : Draft :=
  { d with
    lines := d.lines ++ d.places.map (fun v => note k v) ++ ["r = r + \"| \";"]
    texts := d.texts ++ (List.range d.places.length).map (fun i => show_ (Spec.Copy.read d.state i)) ++ ["|"] }

/-- 期待する1行 -/
def expect (d : Draft) : String := spaced d.texts

end Draft

/-- 複製の場所（複製を、同じ関数の中で読み書きできるもの） -/
structure Place where
  name : String
  /-- 複製が起こる所の説明 -/
  what : String
  /-- 使える型 -/
  allow : Kind → Bool := fun _ => true
  decls : Kind → List String := fun _ => []
  /-- 元の値を作る文 -/
  setup : Kind → List String := fun k => [s!"{k.type} a = {k.source};"]
  /-- 元の場所 -/
  src : Kind → String := fun _ => "a"
  /-- `i` 番目の複製を作る文と、できた複製を読み書きする式（先頭のものを書き換える） -/
  copy : Kind → Nat → List String × List String
  /-- `clone()` での複製かどうか -/
  clone : Bool := false

/-- 使う宣言（型の別名は、本文に現れるときだけ足す） -/
def declsFor (k : Kind) (decls lines : List String) : List String :=
  let uses := (decls ++ lines).any fun l => Str.hasSub l s!"T_{k.tag}"
  let at_ := k.decls.length
  dedup (if uses then decls.take at_ ++ aliasDecl k ++ decls.drop at_ else decls)

/-- 場所と型の組の検査 -/
def Place.case (p : Place) (s : Subject) : ExecCase := Id.run do
  let k := s.kind
  let mut d : Draft := { lines := p.setup k, state := Spec.Copy.run {} [.make s.first], places := [p.src k] }
  for (i, onCopy, c) in (List.range s.steps.length).zip s.steps do
    let (ls, ps) := p.copy k i
    let at_ := d.places.length
    d := d.copy ls ps (clone := p.clone)
    d := if onCopy then (d.code [c.on (ps.headD "")]).run [c.op at_] else (d.code [c.on (p.src k)]).run [c.op 0]
    d := d.look k
  return twice s!"{p.name}_{s.kind.tag}" (declsFor k (k.helpers ++ p.decls k) d.lines) d.lines d.expect p.what

/-- 複製の場所（呼び出された関数の中で、値渡しの仮引数 `v` として読み書きするもの） -/
structure Callee where
  name : String
  what : String
  allow : Kind → Bool := fun _ => true
  /-- 名前が `f` で、仮引数が `v` と、元を指すポインタ `p` で、本体が `body` の関数の宣言 -/
  decls : Kind → (f : String) → (body : List String) → List String
  /-- 呼び出しの前に置く文（関数の名前の並びを受け取る） -/
  setup : Kind → List String → List String := fun _ _ => []
  /-- 呼び出しの直前に置く、関数を作る文（ラムダ） -/
  inline : Kind → (f : String) → (body : List String) → List String := fun _ _ _ => []
  /-- 呼び出しの式 -/
  call : Kind → (f args : String) → String
  /-- 仮引数を返して、呼び出した側で読むかどうか（そうでなければ、呼び出された側で読んだ文字列を返す） -/
  value : Bool := false

/-- 場所と型の組の検査（書き換えごとに、関数を1つ作る） -/
def Callee.case (p : Callee) (s : Subject) : ExecCase := Id.run do
  let k := s.kind
  let name := s!"{p.name}_{s.kind.tag}"
  let fname (i : Nat) := s!"{name}_{i}"
  let mut decls := k.helpers
  let mut lines := [s!"{k.type} a = {k.source};"] ++ p.setup k ((List.range s.steps.length).map fname)
  let mut state := Spec.Copy.run {} [.make s.first]
  let mut texts := []
  for (i, onCopy, c) in (List.range s.steps.length).zip s.steps do
    let change := c.on (if onCopy then "v" else "(*p)")
    let v := state.vars.length
    state := Spec.Copy.run state [.copy 0, c.op (if onCopy then v else 0)]
    let see (j : Nat) := show_ (Spec.Copy.read state j)
    if p.value then
      decls := decls ++ p.decls k (fname i) [change, "return v;"]
      lines := lines ++ p.inline k (fname i) [change, "return v;"] ++ [s!"{k.type} b{i} = {p.call k (fname i) "a, &a"};", note k "a", note k s!"b{i}", "r = r + \"| \";"]
      texts := texts ++ [see 0, see v, "|"]
    else
      decls := decls ++ p.decls k (fname i) ["string r = \"\";", change, note k "(*p)", note k "v", "return r;"]
      lines := lines ++ [s!"r = r + {p.call k (fname i) "a, &a"};", note k "a", "r = r + \"| \";"]
      texts := texts ++ [see 0, see v, see 0, "|"]
  return twice name (declsFor k decls lines) lines (spaced texts) p.what

end CmVerify.Items.Cm.Life03
