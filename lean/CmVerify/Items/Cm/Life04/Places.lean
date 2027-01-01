import CmVerify.Items.Cm.Life04.Subjects

/-!
# `CM-LIFE-04` の、レシーバの置き場所

メソッドを呼び出すレシーバの置き場所（変数、フィールド、要素、ポインタの先など）ごとに、宣言と、レシーバの書き方と、読む場所を並べる。
期待する文字列は、同じ順序の呼び出しを `CmVerify/Spec/Receiver.lean` で行って求める。
-/

namespace CmVerify.Items.Cm.Life04

open CmVerify.Gen
open CmVerify.Gen.Zero (fn twice spaced)
open CmVerify.Spec.Receiver

/-- 読む場所（読む式と、`CmVerify/Spec/Receiver.lean` の場所） -/
inductive Seen where
  /-- レシーバの型の値 -/
  | whole (e : String) (p : Path)
  /-- 整数の値 -/
  | num (e : String) (p : Path)

namespace Seen

def path : Seen → Path
  | whole _ p => p
  | num _ p => p

/-- 読んだ値を、結果の文字列へ足す文 -/
def code (s : Subject) : Seen → String
  | whole e _ => s!"r = r + {s.text e} + \" \";"
  | num e _ => s!"r = r + \"\{{e}} \";"

end Seen

/-- 場所の値の表記 -/
def shown (m : Value) (p : Path) : String := match get m p with
  | some v => show_ v
  | none => "?"

/-- 置き場所の1つ -/
structure Place where
  name : String
  /-- 置き場所の説明 -/
  what : String
  allow : Subject → Bool := fun _ => true
  decls : Subject → List String := fun _ => []
  /-- 変数を作る文 -/
  setup : Subject → List String
  /-- 変数の最初の値 -/
  memory : Subject → List Value
  /-- レシーバの場所 -/
  at_ : Path
  /-- メソッドを呼び出す文 -/
  call : Subject → Method → Int → String
  reads : List Seen

/-- `receiver.名前(実引数);` の形の呼び出し -/
def direct (receiver : String) (_ : Subject) (m : Method) (d : Int) : String := s!"{receiver}{m.call d};"

/-- メソッドの列を呼び出しながら、呼び出しのたびに全ての場所を読む検査 -/
def Place.case (p : Place) (s : Subject) (name : String) (script : List (Method × Int)) : ExecCase := Id.run do
  let mut m : Value := .parts (p.memory s)
  let mut lines := p.setup s
  let mut texts : List String := []
  for (method, d) in script do
    m := Spec.Receiver.call m p.at_ (method.body d)
    lines := lines ++ [p.call s method d] ++ p.reads.map (·.code s) ++ ["r = r + \"| \";"]
    texts := texts ++ p.reads.map (fun r => shown m r.path) ++ ["|"]
  return twice name (dedup (s.all ++ p.decls s)) lines (spaced texts) s!"{p.what}をレシーバにした呼び出しの後の値"

/-! ## レシーバを入れる型 -/

/-- 前後にフィールドのある構造体 -/
def boxDecl (s : Subject) : String := s!"struct In_{s.tag} \{ tiny front; {s.type} v; tiny back; }"
def boxSrc (s : Subject) (i : Nat) : String := s!"In_{s.tag} \{ front: {i + 11}, v: {s.src i}, back: {i + 21} }"
def boxVal (s : Subject) (i : Nat) : Value := .parts [.num (i + 11), s.val i, .num (i + 21)]

/-- 要素を2つ持つ配列のフィールドのある構造体 -/
def rowDecl (s : Subject) : String := s!"struct Row_{s.tag} \{ tiny front; {s.type}[2] vs; int at; }"
def rowSrc (s : Subject) (a b : Nat) : String := s!"Row_{s.tag} \{ front: {a + 11}, vs: [{s.src a}, {s.src b}], at: 1 }"
def rowVal (s : Subject) (a b : Nat) : Value := .parts [.num (a + 11), .parts [s.val a, s.val b], .num 1]

/-- スライスのフィールドのある構造体 -/
def shelfDecl (s : Subject) : String := s!"struct Shelf_{s.tag} \{ int at; {s.type}[] items; }"

/-- ポインタのフィールドのある構造体 -/
def refDecl (s : Subject) : String := s!"struct Ref_{s.tag} \{ int k; {s.type}* to; {s.type}*[2] tos; }"

/-- ポインタの型の別名（構造体へのポインタの配列とスライスとポインタのローカル変数は、別名で宣言する） -/
def aliasDecl (s : Subject) : String := s!"typedef At_{s.tag} = {s.type}*;"

/-- 2つのメソッドのそれぞれについて宣言を作る（名前は、前に付ける文字と、メソッドの名前をつなげたものにする） -/
def both (s : Subject) (f : (m : String) → String) : List String := [f s.go.name, f s.part.name]

/-- 決まった番号の値を入れたローカル変数 -/
def var (s : Subject) (name : String) (i : Nat) : String := s!"{s.type} {name} = {s.src i};"

/-- 隣の変数と並べた変数 `a`（初期値は、0番の値） -/
def around (s : Subject) : List String := [var s "before" 1, var s "a" 0, var s "after" 2]
def aroundVal (s : Subject) : List Value := [s.val 1, s.val 0, s.val 2]
def aroundReads : List Seen := [.whole "before" [0], .whole "a" [1], .whole "after" [2]]

/-- 3要素の配列かスライス（真ん中が、0番の値） -/
def three (s : Subject) : String := s!"[{s.src 1}, {s.src 0}, {s.src 2}]"
def threeVal (s : Subject) : List Value := [.parts [s.val 1, s.val 0, s.val 2]]
def threeReads (v : String) : List Seen := (List.range 3).map fun i => .whole s!"{v}[{i}]" [0, i]

/-! ## 一覧 -/

/-- 変数、フィールド、要素 -/
def storage : List Place := [
  { name := "local", what := "ローカル変数", setup := around, memory := aroundVal, at_ := [1], call := direct "a.", reads := aroundReads },
  { name := "global", what := "グローバル変数", allow := Subject.global, decls := fun s => [s!"{s.type} g_{s.tag} = {s.src 0};", s!"{s.type} g_next_{s.tag} = {s.src 1};"]
    setup := fun s => [s!"g_{s.tag} = {s.src 0};"], memory := fun s => [s.val 0, s.val 1], at_ := [0], call := fun s => direct s!"g_{s.tag}." s, reads := [] },
  { name := "field", what := "構造体のフィールド", decls := fun s => [boxDecl s], setup := fun s => [s!"In_{s.tag} o = {boxSrc s 0};"], memory := fun s => [boxVal s 0], at_ := [0, 1], call := direct "o.v."
    reads := [.num "o.front" [0, 0], .whole "o.v" [0, 1], .num "o.back" [0, 2]] },
  { name := "field_deep", what := "3段の構造体のフィールド", decls := fun s => [boxDecl s, s!"struct Mid_{s.tag} \{ int k; In_{s.tag} o; short z; }", s!"struct Top_{s.tag} \{ tiny k; Mid_{s.tag} m; int z; }"]
    setup := fun s => [s!"Top_{s.tag} t = Top_{s.tag} \{ k: 1, m: Mid_{s.tag} \{ k: 2, o: {boxSrc s 0}, z: 3 }, z: 4 };"]
    memory := fun s => [.parts [.num 1, .parts [.num 2, boxVal s 0, .num 3], .num 4]], at_ := [0, 1, 1, 1], call := direct "t.m.o.v."
    reads := [.num "t.k" [0, 0], .num "t.m.k" [0, 1, 0], .num "t.m.o.front" [0, 1, 1, 0], .whole "t.m.o.v" [0, 1, 1, 1], .num "t.m.o.back" [0, 1, 1, 2], .num "t.m.z" [0, 1, 2], .num "t.z" [0, 2]] },
  { name := "element", what := "番号が定数の、固定長配列の要素", setup := fun s => [s!"{s.type}[3] xs = {three s};"], memory := threeVal, at_ := [0, 1], call := direct "xs[1].", reads := threeReads "xs" },
  { name := "element_variable", what := "番号が変数の、固定長配列の要素", setup := fun s => [s!"{s.type}[3] xs = {three s};", "int i = 0;"], memory := threeVal, at_ := [0, 1], call := direct "xs[i + 1].", reads := threeReads "xs" },
  { name := "grid", what := "2次元の固定長配列の要素", setup := fun s => [s!"{s.type}[2][2] g = [[{s.src 1}, {s.src 2}], [{s.src 3}, {s.src 0}]];", "int i = 1;"]
    memory := fun s => [.parts [.parts [s.val 1, s.val 2], .parts [s.val 3, s.val 0]]], at_ := [0, 1, 1], call := direct "g[i][1]."
    reads := [.whole "g[0][0]" [0, 0, 0], .whole "g[0][1]" [0, 0, 1], .whole "g[1][0]" [0, 1, 0], .whole "g[1][1]" [0, 1, 1]] },
  { name := "field_element", what := "配列のフィールドの要素", decls := fun s => [rowDecl s], setup := fun s => [s!"Row_{s.tag} o = {rowSrc s 1 0};"], memory := fun s => [rowVal s 1 0], at_ := [0, 1, 1], call := direct "o.vs[o.at]."
    reads := [.num "o.front" [0, 0], .whole "o.vs[0]" [0, 1, 0], .whole "o.vs[1]" [0, 1, 1], .num "o.at" [0, 2]] },
  { name := "element_field", what := "配列の要素のフィールド", decls := fun s => [boxDecl s], setup := fun s => [s!"In_{s.tag}[2] os = [{boxSrc s 0}, {boxSrc s 1}];", "int i = 0;"], memory := fun s => [.parts [boxVal s 0, boxVal s 1]]
    at_ := [0, 0, 1], call := direct "os[i].v.", reads := [.num "os[0].front" [0, 0, 0], .whole "os[0].v" [0, 0, 1], .num "os[0].back" [0, 0, 2], .num "os[1].front" [0, 1, 0], .whole "os[1].v" [0, 1, 1]] },
  { name := "slice", what := "スライスの要素", setup := fun s => [s!"{s.type}[] ss = {three s};", "int i = 1;"], memory := threeVal, at_ := [0, 1], call := direct "ss[i].", reads := threeReads "ss" },
  { name := "slice_last", what := "スライスの最後の要素", setup := fun s => [s!"{s.type}[] ss = [];", s!"ss.push({s.src 1});", s!"ss.push({s.src 2});", s!"ss.push({s.src 0});"]
    memory := fun s => [.parts [s.val 1, s.val 2, s.val 0]], at_ := [0, 2], call := direct "ss[ss.len() - 1].", reads := threeReads "ss" },
  { name := "slice_row", what := "スライスのスライスの要素", setup := fun s => [s!"{s.type}[][] rr = [[{s.src 1}], [{s.src 2}, {s.src 0}]];", "int i = 1;"], memory := fun s => [.parts [.parts [s.val 1], .parts [s.val 2, s.val 0]]]
    at_ := [0, 1, 1], call := direct "rr[1][i].", reads := [.whole "rr[0][0]" [0, 0, 0], .whole "rr[1][0]" [0, 1, 0], .whole "rr[1][1]" [0, 1, 1]] },
  { name := "slice_field", what := "スライスのフィールドの要素", decls := fun s => [shelfDecl s], setup := fun s => [s!"Shelf_{s.tag} o = Shelf_{s.tag} \{ at: 1, items: {three s} };"]
    memory := fun s => [.parts [.num 1, .parts [s.val 1, s.val 0, s.val 2]]], at_ := [0, 1, 1], call := direct "o.items[o.at]."
    reads := [.num "o.at" [0, 0], .whole "o.items[0]" [0, 1, 0], .whole "o.items[1]" [0, 1, 1], .whole "o.items[2]" [0, 1, 2]] },
  { name := "slice_element_field", what := "スライスの要素のフィールド", decls := fun s => [boxDecl s], setup := fun s => [s!"In_{s.tag}[] os = [{boxSrc s 1}, {boxSrc s 0}];", "int i = 1;"], memory := fun s => [.parts [boxVal s 1, boxVal s 0]]
    at_ := [0, 1, 1], call := direct "os[i].v.", reads := [.whole "os[0].v" [0, 0, 1], .num "os[0].back" [0, 0, 2], .num "os[1].front" [0, 1, 0], .whole "os[1].v" [0, 1, 1], .num "os[1].back" [0, 1, 2]] } ]

/-- ポインタの指す先 -/
def pointers : List Place := [
  { name := "arrow", what := "ポインタ `p` の `p->`", setup := fun s => around s ++ [s!"{s.type}* p = &a;"], memory := aroundVal, at_ := [1], call := direct "p->", reads := aroundReads ++ [.whole "(*p)" [1]] },
  { name := "deref", what := "ポインタ `p` の `(*p).`", setup := fun s => around s ++ [s!"{s.type}* p = &a;"], memory := aroundVal, at_ := [1], call := direct "(*p).", reads := aroundReads ++ [.whole "(*p)" [1]] },
  { name := "arrow_field", what := "フィールドを指すポインタの `p->`", decls := fun s => [boxDecl s], setup := fun s => [s!"In_{s.tag} o = {boxSrc s 0};", s!"{s.type}* p = &o.v;"], memory := fun s => [boxVal s 0], at_ := [0, 1], call := direct "p->"
    reads := [.num "o.front" [0, 0], .whole "o.v" [0, 1], .num "o.back" [0, 2]] },
  { name := "arrow_element", what := "配列の要素を指すポインタの `p->`", setup := fun s => [s!"{s.type}[3] xs = {three s};", s!"{s.type}* p = &xs[1];"], memory := threeVal, at_ := [0, 1], call := direct "p->", reads := threeReads "xs" },
  { name := "arrow_slice", what := "スライスの要素を指すポインタの `p->`", setup := fun s => [s!"{s.type}[] ss = {three s};", s!"{s.type}* p = &ss[1];"], memory := threeVal, at_ := [0, 1], call := direct "p->", reads := threeReads "ss" },
  { name := "deref_element", what := "配列の要素を指すポインタの `(*p).`", setup := fun s => [s!"{s.type}[3] xs = {three s};", s!"{s.type}* p = &xs[1];"], memory := threeVal, at_ := [0, 1], call := direct "(*p).", reads := threeReads "xs" },
  { name := "pointer_index", what := "ポインタの添字 `p[1].`", setup := fun s => [s!"{s.type}[3] xs = {three s};", s!"{s.type}* p = &xs[0];"], memory := threeVal, at_ := [0, 1], call := direct "p[1].", reads := threeReads "xs" },
  { name := "pointer_sum", what := "ポインタの加算 `(p + 1)->`", setup := fun s => [s!"{s.type}[3] xs = {three s};", s!"{s.type}* p = &xs[0];"], memory := threeVal, at_ := [0, 1], call := direct "(p + 1)->", reads := threeReads "xs" },
  { name := "deref_sum", what := "ポインタの加算 `(*(p + 1)).`", setup := fun s => [s!"{s.type}[3] xs = {three s};", s!"{s.type}* p = &xs[0];"], memory := threeVal, at_ := [0, 1], call := direct "(*(p + 1)).", reads := threeReads "xs" },
  { name := "pointer_to_box", what := "構造体を指すポインタの、フィールド `p->v.`", decls := fun s => [boxDecl s], setup := fun s => [s!"In_{s.tag} o = {boxSrc s 0};", s!"In_{s.tag}* p = &o;"], memory := fun s => [boxVal s 0], at_ := [0, 1]
    call := direct "p->v.", reads := [.num "o.front" [0, 0], .whole "o.v" [0, 1], .num "o.back" [0, 2]] },
  { name := "pointer_to_row", what := "構造体を指すポインタの、配列のフィールドの要素 `(*p).vs[i].`", decls := fun s => [rowDecl s], setup := fun s => [s!"Row_{s.tag} o = {rowSrc s 1 0};", s!"Row_{s.tag}* p = &o;", "int i = 1;"]
    memory := fun s => [rowVal s 1 0], at_ := [0, 1, 1], call := direct "(*p).vs[i].", reads := [.num "o.front" [0, 0], .whole "o.vs[0]" [0, 1, 0], .whole "o.vs[1]" [0, 1, 1], .num "o.at" [0, 2]] },
  { name := "pointer_field", what := "ポインタのフィールド `h.to->`", decls := fun s => [refDecl s], setup := fun s => around s ++ [s!"Ref_{s.tag} h = Ref_{s.tag} \{ k: 1, to: &a, tos: [&before, &after] };"], memory := aroundVal, at_ := [1]
    call := direct "h.to->", reads := aroundReads },
  { name := "pointer_field_deref", what := "ポインタのフィールド `(*h.to).`", decls := fun s => [refDecl s], setup := fun s => around s ++ [s!"Ref_{s.tag} h = Ref_{s.tag} \{ k: 1, to: &a, tos: [&before, &after] };"], memory := aroundVal, at_ := [1]
    call := direct "(*h.to).", reads := aroundReads },
  { name := "pointer_field_element", what := "ポインタの配列のフィールドの要素 `h.tos[i]->`", decls := fun s => [refDecl s], setup := fun s => around s ++ [s!"Ref_{s.tag} h = Ref_{s.tag} \{ k: 1, to: &before, tos: [&after, &a] };", "int i = 1;"]
    memory := aroundVal, at_ := [1], call := direct "h.tos[i]->", reads := aroundReads },
  { name := "pointer_slice", what := "ポインタのスライスの要素 `ps[i]->`", decls := fun s => [aliasDecl s], setup := fun s => around s ++ [s!"At_{s.tag}[] ps = [&before, &a, &after];", "int i = 1;"], memory := aroundVal, at_ := [1], call := direct "ps[i]->"
    reads := aroundReads },
  { name := "pointer_pointer", what := "ポインタを指すポインタの `(*pp)->`", decls := fun s => [aliasDecl s], setup := fun s => around s ++ [s!"At_{s.tag} p = &a;", s!"At_{s.tag}* pp = &p;"], memory := aroundVal, at_ := [1], call := direct "(*pp)->"
    reads := aroundReads },
  { name := "pointer_pointer_deref", what := "ポインタを指すポインタの `(**pp).`", decls := fun s => [aliasDecl s], setup := fun s => around s ++ [s!"At_{s.tag} p = &a;", s!"At_{s.tag}* pp = &p;"], memory := aroundVal, at_ := [1], call := direct "(**pp)."
    reads := aroundReads },
  { name := "pointer_param", what := "ポインタの仮引数の `p->`", decls := fun s => both s fun m => s!"void arrow_{m}_{s.tag}({s.type}* p, int d) \{ p->{m}(d); }", setup := around, memory := aroundVal, at_ := [1]
    call := fun s m d => s!"arrow_{m.name}_{s.tag}(&a, {d});", reads := aroundReads },
  { name := "pointer_param_deref", what := "ポインタの仮引数の `(*p).`", decls := fun s => both s fun m => s!"void deref_{m}_{s.tag}({s.type}* p, int d) \{ (*p).{m}(d); }", setup := around, memory := aroundVal, at_ := [1]
    call := fun s m d => s!"deref_{m.name}_{s.tag}(&a, {d});", reads := aroundReads },
  { name := "pointer_result", what := "関数の戻り値のポインタの `->`", decls := fun s => [s!"{s.type}* same_{s.tag}({s.type}* p) \{ return p; }"], setup := around, memory := aroundVal, at_ := [1], call := fun s => direct s!"same_{s.tag}(&a)->" s
    reads := aroundReads },
  { name := "pointer_result_deref", what := "関数の戻り値のポインタの `(*f()).`", decls := fun s => [s!"{s.type}* same_{s.tag}({s.type}* p) \{ return p; }"], setup := around, memory := aroundVal, at_ := [1]
    call := fun s => direct s!"(*same_{s.tag}(&a))." s, reads := aroundReads } ]

/-- 別のメソッドの中の `self` から辿る場所 -/
def inner : List Place := [
  { name := "self_again", what := "メソッドの中の `self`", setup := around, memory := aroundVal, at_ := [1], call := fun _ m d => s!"a.again_{m.name}({d});", reads := aroundReads },
  { name := "self_field", what := "メソッドの中の `self.v`", decls := fun s => [boxDecl s, fn s!"impl In_{s.tag}" (both s fun m => s!"void inner_{m}(int d) \{ self.v.{m}(d); }")], setup := fun s => [s!"In_{s.tag} o = {boxSrc s 0};"]
    memory := fun s => [boxVal s 0], at_ := [0, 1], call := fun _ m d => s!"o.inner_{m.name}({d});", reads := [.num "o.front" [0, 0], .whole "o.v" [0, 1], .num "o.back" [0, 2]] },
  { name := "self_element", what := "メソッドの中の `self.vs[i]`", decls := fun s => [rowDecl s, fn s!"impl Row_{s.tag}" (both s fun m => s!"void inner_{m}(int d) \{ self.vs[self.at].{m}(d); }")], setup := fun s => [s!"Row_{s.tag} o = {rowSrc s 1 0};"]
    memory := fun s => [rowVal s 1 0], at_ := [0, 1, 1], call := fun _ m d => s!"o.inner_{m.name}({d});", reads := [.num "o.front" [0, 0], .whole "o.vs[0]" [0, 1, 0], .whole "o.vs[1]" [0, 1, 1], .num "o.at" [0, 2]] },
  { name := "self_slice", what := "メソッドの中の、スライスのフィールドの要素", decls := fun s => [shelfDecl s, fn s!"impl Shelf_{s.tag}" (both s fun m => s!"void inner_{m}(int d) \{ self.items[self.at].{m}(d); }")]
    setup := fun s => [s!"Shelf_{s.tag} o = Shelf_{s.tag} \{ at: 1, items: {three s} };"], memory := fun s => [.parts [.num 1, .parts [s.val 1, s.val 0, s.val 2]]], at_ := [0, 1, 1], call := fun _ m d => s!"o.inner_{m.name}({d});"
    reads := [.num "o.at" [0, 0], .whole "o.items[0]" [0, 1, 0], .whole "o.items[1]" [0, 1, 1], .whole "o.items[2]" [0, 1, 2]] },
  { name := "self_arrow", what := "メソッドの中の、ポインタのフィールドの `self.to->`", decls := fun s => [refDecl s, fn s!"impl Ref_{s.tag}" (both s fun m => s!"void inner_{m}(int d) \{ self.to->{m}(d); }" )]
    setup := fun s => around s ++ [s!"Ref_{s.tag} h = Ref_{s.tag} \{ k: 1, to: &a, tos: [&before, &after] };"], memory := aroundVal, at_ := [1], call := fun _ m d => s!"h.inner_{m.name}({d});", reads := aroundReads },
  { name := "self_loop", what := "メソッドの中の繰り返しで、1つの要素だけを選んだ `self.vs[i]`"
    decls := fun s => [rowDecl s, fn s!"impl Row_{s.tag}" (both s fun m => s!"void inner_{m}(int d) \{ self.vs[self.at].{m}(d); }"), fn s!"void walk_{s.tag}(Row_{s.tag}* p, int d)" ["for (int i = 0; i < 2; i++) { if (i == p->at) { p->vs[i].go(d); } }"]]
    setup := fun s => [s!"Row_{s.tag} o = {rowSrc s 1 0};"], memory := fun s => [rowVal s 1 0], at_ := [0, 1, 1], call := fun s m d => if m.name == "go" then s!"walk_{s.tag}(&o, {d});" else s!"o.inner_{m.name}({d});"
    reads := [.num "o.front" [0, 0], .whole "o.vs[0]" [0, 1, 0], .whole "o.vs[1]" [0, 1, 1], .num "o.at" [0, 2]] } ]

/-- 全ての置き場所（`global` は、型ごとに変数の名前が違うので、読む場所をここで決める） -/
def placesOf (s : Subject) : List Place :=
  ((storage ++ pointers ++ inner).map fun p => if p.name == "global" then { p with reads := [.whole s!"g_{s.tag}" [0], .whole s!"g_next_{s.tag}" [1]] } else p).filter fun p => p.allow s

/-- 型と置き場所の組の検査 -/
def placedCases (s : Subject) : List ExecCase := (placesOf s).map fun p => p.case s s!"{p.name}_{s.tag}" s.script

/-- 更新の書き方を変えるときに使う、代表の置き場所 -/
def mainPlaces : List String := ["local", "element_variable", "arrow", "field"]

/-- 更新の書き方と、代表の置き場所の組の検査 -/
def formCases (s : Subject) : List ExecCase :=
  s.forms.flatMap fun m => ((placesOf s).filter fun p => mainPlaces.contains p.name).map fun p => p.case s s!"form_{m.name}_{p.name}_{s.tag}" m.script

/-! ## 複製に対する呼び出し -/

/-- 値を複製した変数に対してメソッドを呼び出す形（元の値は変わらない） -/
structure Copying where
  name : String
  what : String
  decls : Subject → List String
  setup : Subject → List String
  memory : Subject → List Value
  /-- 複製する元の場所 -/
  src : Path
  /-- 実引数が `d` の `go` を呼び出した後の、複製の値の文字列になる式。値を読めないときは `none` にして、文だけを書く -/
  call : Subject → Int → String ⊕ String
  /-- 複製の値に続けて、同じ式が返す値の場所 -/
  also : List Path := []
  reads : List Seen

def Copying.case (c : Copying) (s : Subject) : ExecCase := Id.run do
  let m : Value := .parts (c.memory s)
  let n := (c.memory s).length
  let mut lines := c.setup s
  let mut texts : List String := []
  for d in [1, 2] do
    let after := Spec.Receiver.call (enter m ((get m c.src).getD default)) [n] (s.go.body d)
    match c.call s d with
    | .inl e =>
      lines := lines ++ [s!"r = r + {e} + \" \";"]
      texts := texts ++ ([n] :: c.also).map (shown after)
    | .inr l => lines := lines ++ [l]
    lines := lines ++ c.reads.map (·.code s) ++ ["r = r + \"| \";"]
    texts := texts ++ c.reads.map (fun r => shown after r.path) ++ ["|"]
  return twice s!"{c.name}_{s.tag}" (dedup (s.all ++ c.decls s)) lines (spaced texts) c.what

/-- 複製に対する呼び出しの一覧 -/
def copyings : List Copying := [
  { name := "copy_param", what := "値渡しの仮引数をレシーバにした呼び出しの後の、仮引数と、渡した変数の値", decls := fun s => [fn s!"string param_{s.tag}({s.type} v, int d)" ["v.go(d);", s!"return {s.text "v"};"]]
    setup := around, memory := aroundVal, src := [1], call := fun s d => .inl s!"param_{s.tag}(a, {d})", reads := aroundReads },
  { name := "copy_param_field", what := "値渡しの仮引数のフィールドをレシーバにした呼び出しの後の、仮引数と、渡した変数の値", decls := fun s => [boxDecl s, fn s!"string param_box_{s.tag}(In_{s.tag} o, int d)" ["o.v.go(d);", s!"return {s.text "o.v"};"]]
    setup := fun s => [s!"In_{s.tag} o = {boxSrc s 0};"], memory := fun s => [boxVal s 0], src := [0, 1], call := fun s d => .inl s!"param_box_{s.tag}(o, {d})", reads := [.num "o.front" [0, 0], .whole "o.v" [0, 1], .num "o.back" [0, 2]] },
  { name := "copy_param_element", what := "値渡しの固定長配列の仮引数の要素をレシーバにした呼び出しの後の、仮引数と、渡した変数の値"
    decls := fun s => [fn s!"string param_row_{s.tag}({s.type}[3] xs, int d)" ["xs[1].go(d);", s!"return {s.text "xs[1]"};"]]
    setup := fun s => [s!"{s.type}[3] xs = {three s};"], memory := threeVal, src := [0, 1], call := fun s d => .inl s!"param_row_{s.tag}(xs, {d})", reads := threeReads "xs" },
  { name := "copy_local", what := "別の変数で初期化した変数をレシーバにした呼び出しの後の、2つの変数の値", decls := fun s => [fn s!"string local_{s.tag}({s.type}* p, int d)" [s!"{s.type} v = *p;", "v.go(d);", s!"return {s.text "v"};"]]
    setup := around, memory := aroundVal, src := [1], call := fun s d => .inl s!"local_{s.tag}(&a, {d})", reads := aroundReads },
  { name := "copy_for_in", what := "`for-in` のループ変数をレシーバにした呼び出しの後の、ループ変数と、要素の値"
    decls := fun s => [fn s!"string walk_in_{s.tag}({s.type}[3] xs, int d)" ["string t = \"\";", "int i = 0;", s!"for ({s.type} e in xs) \{", "    e.go(d);", s!"    if (i == 1) \{ t = {s.text "e"}; }", "    i++;", "}", s!"return t + \" \" + {s.text "xs[1]"};"]]
    setup := fun s => [s!"{s.type}[3] xs = {three s};"], memory := threeVal, src := [0, 1], call := fun s d => .inl s!"walk_in_{s.tag}(xs, {d})", also := [[0, 1]], reads := threeReads "xs" },
  { name := "copy_result", what := "関数の戻り値をレシーバにした呼び出しの後の、戻り値の元の変数の値", decls := fun s => [s!"{s.type} echo_{s.tag}({s.type} v) \{ return v; }"]
    setup := around, memory := aroundVal, src := [1], call := fun s d => .inr s!"echo_{s.tag}(a).go({d});", reads := aroundReads } ]

/-- 複製に対する呼び出しの検査（スライスのフィールドは、複製と共有されるので、持たない型だけを使う） -/
def copyCases (s : Subject) : List ExecCase := if s.copies then copyings.map (·.case s) else []

end CmVerify.Items.Cm.Life04
