import CmVerify.Items.Cm.Life04.Places

/-!
# `CM-LIFE-04` の、置き場所の一覧に無い呼び出し

型ごとに、`static` 変数、戻り値になる変数、メソッドの連鎖、ループの中の呼び出し、指す先の変わるポインタ、インターフェース値を確かめる。
期待する文字列は、文の効果（複製と呼び出し）を `CmVerify/Spec/Receiver.lean` で順に行って求める。
-/

namespace CmVerify.Items.Cm.Life04

open CmVerify.Gen
open CmVerify.Gen.Zero (fn twice spaced)
open CmVerify.Spec.Receiver

/-- 文の効果 -/
inductive Act where
  /-- 場所の値の複製を入れた、新しい変数を足す -/
  | copy (p : Path)
  /-- 場所の値をレシーバにして、本体を実行する（場所が `[]` のときは、メモリの全体に対する文である） -/
  | call (self : Path) (body : List Step)
  /-- この時の場所の値が、`Part.lines` の中の文で、結果の文字列へ足される -/
  | see (p : Path)

/-- 文と、その効果と、続けて読む場所 -/
structure Part where
  lines : List String := []
  acts : List Act := []
  reads : List Seen := []

/-- 文の列を順に実行する検査 -/
def scripted (name what : String) (s : Subject) (decls : List String) (memory : List Value) (parts : List Part) : ExecCase := Id.run do
  let mut m : Value := .parts memory
  let mut lines : List String := []
  let mut texts : List String := []
  for p in parts do
    for a in p.acts do
      match a with
      | .copy q => m := enter m ((get m q).getD default)
      | .call q body => m := Spec.Receiver.call m q body
      | .see q => texts := texts ++ [shown m q]
    lines := lines ++ p.lines ++ p.reads.map (·.code s) ++ ["r = r + \"| \";"]
    texts := texts ++ p.reads.map (fun r => shown m r.path) ++ ["|"]
  return twice s!"{name}_{s.tag}" (dedup (s.all ++ decls)) lines (spaced texts) what

/-- `m(d)` の呼び出しの効果 -/
def act (p : Path) (m : Method) (d : Int) : Act := .call p (m.body d)

/-- 値を結果の文字列へ足す文 -/
def note (s : Subject) (e : String) : String := s!"r = r + {s.text e} + \" \";"

/-! ## 変数と戻り値 -/

/-- `static` 変数、呼び出された側の変数、戻り値になる仮引数 -/
def variableCases (s : Subject) : List ExecCase :=
  let give := fn s!"{s.type} gave_{s.tag}({s.type} v, int d)" ["v.go(d);", "return v;"]
  [ scripted "static" "`static` 変数をレシーバにした呼び出しの後の値" s
      [fn s!"string kept_{s.tag}(bool fresh, int d)" [s!"static {s.type} v = {s.src 0};", s!"if (fresh) \{ v = {s.src 0}; }", "v.go(d);", s!"return {s.text "v"};"]] [s.val 0]
      [{ lines := [s!"r = r + kept_{s.tag}(true, 1) + \" \";", s!"r = r + kept_{s.tag}(false, 2) + \" \";"], acts := [act [0] s.go 1, .see [0], act [0] s.go 2, .see [0]] }],
    scripted "build" "関数の中の変数をレシーバにした呼び出しの後の、戻り値" s [fn s!"{s.type} made_{s.tag}(int d)" [var s "v" 0, "v.go(d);", "v.part(7);", "return v;"]] [s.val 0, s.val 0]
      [{ acts := [act [0] s.go 1, act [0] s.part 7, act [1] s.go 2, act [1] s.part 7], reads := [.whole s!"made_{s.tag}(1)" [0], .whole s!"made_{s.tag}(2)" [1]] }],
    scripted "assign" "値の全体の代入と交互に行った呼び出しの後の値" s [] (aroundVal s)
      [{ lines := around s ++ ["a.go(1);", s!"a = {s.src 3};", "a.go(2);"], acts := [act [1] s.go 1, .call [1] [set [] (s.val 3)], act [1] s.go 2], reads := aroundReads },
        { lines := [s!"{s.type}* p = &a;", s!"*p = {s.src 0};", "p->go(1);", "a.part(7);"], acts := [.call [1] [set [] (s.val 0)], act [1] s.go 1, act [1] s.part 7], reads := aroundReads }] ]
    ++ (if s.copies then
      [ scripted "give" "値渡しの仮引数をレシーバにした呼び出しの後の、戻り値と、渡した変数の値" s [give] (aroundVal s)
          [{ lines := around s ++ [s!"{s.type} b = gave_{s.tag}(a, 1);"], acts := [.copy [1], act [3] s.go 1], reads := aroundReads ++ [.whole "b" [3]] },
            { lines := [s!"b = gave_{s.tag}(b, 2);"], acts := [act [3] s.go 2], reads := aroundReads ++ [.whole "b" [3]] }],
        scripted "chain" "`self` を返すメソッドをつないだ呼び出しの後の、レシーバと戻り値" s [give, fn s.head [s!"{(s.head.splitOn " ").getLastD ""} moved(int d) \{ self.go(d); return self; }"]] (aroundVal s)
          [{ lines := around s ++ [s!"{s.type} b = a.moved(1).moved(2);"], acts := [act [1] s.go 1, .copy [1], act [3] s.go 2], reads := aroundReads ++ [.whole "b" [3]] },
            { lines := ["b = b.moved(1);", s!"{s.type} c = gave_{s.tag}(a, 2).moved(1);"], acts := [act [3] s.go 1, .copy [1], act [4] s.go 2, act [4] s.go 1], reads := aroundReads ++ [.whole "b" [3], .whole "c" [4]] }],
        scripted "snapshot" "呼び出しの間に別の変数へ複製した値" s [] (aroundVal s)
          [{ lines := around s ++ ["a.go(1);", s!"{s.type} b = a;", "a.go(2);", "b.part(7);"], acts := [act [1] s.go 1, .copy [1], act [1] s.go 2, act [3] s.part 7], reads := aroundReads ++ [.whole "b" [3]] },
            { lines := ["before = a;", "a.part(7);"], acts := [.call [] [from_ [0] [1]], act [1] s.part 7], reads := aroundReads ++ [.whole "b" [3]] }] ]
    else [])

/-! ## ループとポインタ -/

/-- 反復ごとに、`go` の実引数を変える -/
def ofTurn (i : Nat) : Int := i % 2 + 1

/-- 全ての要素に対する `go` と `part` の効果 -/
def eachGo (s : Subject) : List Act := (List.range 3).map fun i => act [0, i] s.go (ofTurn i)
def eachPart (s : Subject) : List Act := [2, 1, 0].map fun i => act [0, i] s.part (i + 3)

/-- ループの中の呼び出しと、指す先の変わるポインタ -/
def loopCases (s : Subject) : List ExecCase :=
  let two := fn s!"void both_{s.tag}({s.type}* p, {s.type}* q)" ["p->go(1);", "q->go(2);", "p->part(7);"]
  [ scripted "loop_array" "ループの中で、固定長配列の全ての要素をレシーバにした呼び出しの後の値" s [] (threeVal s)
      [{ lines := [s!"{s.type}[3] xs = {three s};", "for (int i = 0; i < 3; i++) {", "    xs[i].go(i % 2 + 1);", "}"], acts := eachGo s, reads := threeReads "xs" },
        { lines := ["for (int i = 2; i >= 0; i--) {", "    xs[i].part(i + 3);", "}"], acts := eachPart s, reads := threeReads "xs" }],
    scripted "loop_slice" "ループの中で、スライスの全ての要素をレシーバにした呼び出しの後の値" s [] (threeVal s)
      [{ lines := [s!"{s.type}[] ss = {three s};", "for (int i = 0; i < ss.len(); i++) {", "    ss[i].go(i % 2 + 1);", "}"], acts := eachGo s, reads := threeReads "ss" },
        { lines := ["for (int i = 2; i >= 0; i--) {", "    ss[i].part(i + 3);", "}"], acts := eachPart s, reads := threeReads "ss" }],
    scripted "loop_pointer" "ループの中で、ポインタを進めながら行った呼び出しの後の値" s [] (threeVal s)
      [{ lines := [s!"{s.type}[3] xs = {three s};", s!"{s.type}* p = &xs[0];", "for (int i = 0; i < 3; i++) {", "    (p + i)->go(i % 2 + 1);", "}"], acts := eachGo s, reads := threeReads "xs" },
        { lines := ["for (int i = 2; i >= 0; i--) {", "    p[i].part(i + 3);", "}"], acts := eachPart s, reads := threeReads "xs" }],
    scripted "loop_same" "ループの中で、同じ変数をレシーバにした呼び出しの、反復ごとの値" s [] (aroundVal s)
      [{ lines := around s ++ ["for (int i = 0; i < 4; i++) {", "    a.go(i % 2 + 1);", "    " ++ note s "a", "}"]
         acts := (List.range 4).flatMap fun i => [act [1] s.go (ofTurn i), .see [1]], reads := aroundReads }],
    scripted "loop_arrow" "ループの中で、ポインタの仮引数の指す先をレシーバにした呼び出しの後の値" s
      [fn s!"void repeat_{s.tag}({s.type}* p, int n)" ["for (int i = 0; i < n; i++) {", "    p->go(i % 2 + 1);", "    (*p).part(i + 3);", "}"]] (aroundVal s)
      [{ lines := around s ++ [s!"repeat_{s.tag}(&a, 3);"], acts := (List.range 3).flatMap fun i => [act [1] s.go (ofTurn i), act [1] s.part (i + 3)], reads := aroundReads }],
    scripted "two" "2つのポインタの指す先を交互にレシーバにした呼び出しの後の値" s [two] (aroundVal s ++ threeVal s)
      [{ lines := around s ++ [s!"both_{s.tag}(&a, &after);"], acts := [act [1] s.go 1, act [2] s.go 2, act [1] s.part 7], reads := aroundReads },
        { lines := [s!"{s.type}[3] xs = {three s};", s!"both_{s.tag}(&xs[2], &xs[0]);"], acts := [act [3, 2] s.go 1, act [3, 0] s.go 2, act [3, 2] s.part 7]
          reads := (List.range 3).map fun i => .whole s!"xs[{i}]" [3, i] }],
    scripted "retarget" "途中で指す先を変えたポインタを通した呼び出しの後の値" s [] (aroundVal s)
      [{ lines := around s ++ [s!"{s.type}* p = &a;", "p->go(1);", "p = &after;", "p->go(2);", "p = &a;", "p->part(7);"], acts := [act [1] s.go 1, act [2] s.go 2, act [1] s.part 7], reads := aroundReads ++ [.whole "*p" [1]] }],
    scripted "branch" "条件で選んだポインタの指す先をレシーバにした呼び出しの後の値" s
      [fn s!"void pick_{s.tag}(bool c, {s.type}* p, {s.type}* q, int d)" [s!"{s.type}* to = q;", "if (c) { to = p; }", "to->go(d);", "if (c) { q->part(d); } else { p->part(d); }"]] (aroundVal s)
      [{ lines := around s ++ [s!"pick_{s.tag}(true, &a, &before, 1);"], acts := [act [1] s.go 1, act [0] s.part 1], reads := aroundReads },
        { lines := [s!"pick_{s.tag}(false, &a, &after, 2);"], acts := [act [2] s.go 2, act [1] s.part 2], reads := aroundReads }] ]

/-! ## インターフェース値 -/

/-- インターフェース値とインターフェースのポインタを通した呼び出し（10.18節） -/
def interfaceCases (s : Subject) : List ExecCase :=
  let i := s!"Step_{s.tag}"
  let decls := [s!"interface {i} \{ void step(int d); string show(); }", fn s!"impl {s.type} for {i}" ["void step(int d) { self.go(d); }", s!"string show() \{ return {s.text "self"}; }"]]
  let given := fn s!"string given_{s.tag}({i} v, int d)" ["v.step(d);", "return v.show();"]
  let show_ (v : String) := s!"r = r + {v}.show() + \" \";"
  let pointers := [
    scripted "iface_pointer" "インターフェースのポインタを通した呼び出しの後の、元の変数の値" s decls (aroundVal s)
      [{ lines := around s ++ [s!"{i}* p = &a;", "p->step(1);", "a.part(7);"], acts := [act [1] s.go 1, act [1] s.part 7], reads := aroundReads },
        { lines := ["(*p).step(2);", "r = r + p->show() + \" \";"], acts := [act [1] s.go 2, .see [1]], reads := aroundReads }],
    scripted "iface_param_pointer" "インターフェースのポインタの仮引数を通した呼び出しの後の、元の変数の値" s (decls ++ [fn s!"void through_{s.tag}({i}* p, int d)" ["p->step(d);"]]) (aroundVal s)
      [{ lines := around s ++ [s!"through_{s.tag}(&a, 1);"], acts := [act [1] s.go 1], reads := aroundReads }, { lines := [s!"through_{s.tag}(&a, 2);"], acts := [act [1] s.go 2], reads := aroundReads }] ]
  let values := [
    scripted "iface_value" "値から変換したインターフェース値を通した呼び出しの後の、インターフェース値と、元の変数の値" s decls (aroundVal s)
      [{ lines := around s ++ [s!"{i} v = a as {i};", "v.step(1);", "a.part(7);", "v.step(2);", show_ "v"], acts := [.copy [1], act [3] s.go 1, act [1] s.part 7, act [3] s.go 2, .see [3]], reads := aroundReads }],
    scripted "iface_shared" "複製したインターフェース値の、片方を通した呼び出しの後の、両方と、元の変数の値" s decls (aroundVal s)
      [{ lines := around s ++ [s!"{i} v = a as {i};", s!"{i} w = v;", "v.step(1);", show_ "w", "w.step(2);", show_ "v"], acts := [.copy [1], act [3] s.go 1, .see [3], act [3] s.go 2, .see [3]], reads := aroundReads }],
    scripted "iface_param" "インターフェースの仮引数へ渡した変数と、渡したインターフェース値の、呼び出しの後の値" s (decls ++ [given]) (aroundVal s)
      [{ lines := around s ++ [s!"r = r + given_{s.tag}(a, 1) + \" \";"], acts := [.copy [1], act [3] s.go 1, .see [3]], reads := aroundReads },
        { lines := [s!"{i} v = a as {i};", s!"r = r + given_{s.tag}(v, 2) + \" \";", s!"r = r + given_{s.tag}(v, 1) + \" \";", show_ "v"], acts := [.copy [1], act [4] s.go 2, .see [4], act [4] s.go 1, .see [4], .see [4]], reads := aroundReads }] ]
  if s.head.startsWith "impl<" then [] else pointers ++ (if s.copies then values else [])

/-- 型ごとの検査 -/
def subjectCases (s : Subject) : List ExecCase := variableCases s ++ loopCases s ++ interfaceCases s

end CmVerify.Items.Cm.Life04
