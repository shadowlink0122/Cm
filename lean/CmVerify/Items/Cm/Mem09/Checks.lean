import CmVerify.Items.Cm.Mem09.Kinds

/-!
# CM-MEM-09 の、enumごとの検査

1つのenumから、次の検査を作る（Cmの文と期待する行の両方を、同じ番号の並びから作る）。

- 大きさと間隔（`layout_`。今の `cm` が大きさの値だけを誤るenumでは、大きさの値を `size_` に分ける）、タグとペイロードの位置のバイト（`bytes_`）
- 構築と `match`（`value_`）、リテラルでの構築（`literal_`）、同じ変数への入れ直し（`reuse_`）
- 固定長配列（`array_`）、スライス（`slice_`）、構造体のフィールド（`field_`）、グローバル変数と `static` 変数（`global_`）
- 仮引数、ポインタ越しの書き込み、メソッド（`call_`）
-/

namespace CmVerify.Items.Cm.Mem09

open CmVerify.Gen
open CmVerify.Spec

namespace Sum

/-- `value_` と `reuse_` で使う番号の数（全てのバリアントで、ペイロードの番号 `0` から `rounds - 1` を通す） -/
def span (e : Sum) : Nat := max 12 (e.rounds * e.arms.length)

/-- 値を文字列にする式 -/
def view (e : Sum) (x : String) : String := s!"show_{e.tag}({x})"

/-- 番号から値を作る式 -/
def gen (e : Sum) (k : String) : String := s!"gen_{e.tag}({k})"

/-- 式形式の `match` で値を文字列にする関数の宣言 -/
def pickDecl (e : Sum) : String :=
  func s!"string pick_{e.tag}({e.ty} v)" (["return match (v) {"] ++ e.matchArms (· ++ ",") ++ ["};"])

/-- 番号 `k` の値を、リテラルから作って `target` へ入れる文（`id` は、途中の変数の名前に使う） -/
def put (e : Sum) (target : String) (k id : Nat) : List String :=
  let (i, j) := e.pick k
  match (e.arm i).2 with
  | some q =>
    if q.direct then [s!"{target} = {e.make i (q.lit j)};"]
    else [s!"{q.ty} p{id} = {q.lit j};", s!"{target} = {e.make i s!"p{id}"};"]
  | none => [s!"{target} = {e.make i ""};"]

/-- 値の並びを、角括弧で囲んだ `gen_…` の呼び出しにする -/
def genList (e : Sum) (ks : List Nat) : String := "[" ++ ", ".intercalate (ks.map fun k => e.gen (toString k)) ++ "]"

/-- 並びの全ての値の、1行の表記 -/
def line (e : Sum) (ks : List Nat) : String := String.join (ks.map fun k => e.shown k ++ ";")

/-- 並びの全ての値を1行の文字列にする関数の宣言（`suffix` は、`[5]` か `[]`） -/
def lineDecl (e : Sum) (name suffix : String) : String :=
  func s!"string {name}_{e.tag}({e.ty}{suffix} xs)"
    ["string s = \"\";", s!"for (int i = 0; i < xs.len(); i++) \{ s = s + {e.view "xs[i]"} + \";\"; }", "return s;"]

/-- 検査を作る（宣言は、値を作って出力するのに要るものを足す） -/
def test (e : Sum) (stem : String) (decls body lines : List String) : ExecCase :=
  { name := s!"{stem}_{e.tag}", decls := e.kind.base ++ decls, body, expect := lines.map (Line.exact ·) }

/-- `__sizeof__` の値だけの検査 -/
def sizeCase (e : Sum) : ExecCase :=
  let s := (Layout.sizeOf (Layout.Enum.ty e.variants)).getD 0
  e.test "size" [] [out s!"\"{hole s!"__sizeof__({e.ty})"} {hole s!"__sizeof__({e.ty}[4])"}\""] [s!"{s} {4 * s}"]

/-- 大きさ、アライメント、配列とスライスの要素の間隔、ポインタの進む量、後ろのフィールドの位置（`withSize` が偽なら、大きさの値は `sizeCase` に任せる） -/
def layoutCase (e : Sum) (inField withSize : Bool) : ExecCase :=
  let (k, t) := (e.kind, e.tag)
  let ty := Layout.Enum.ty e.variants
  -- 大きさを規定しない型では、大きさの値そのものは出力せずに、間隔が `__sizeof__` と同じことだけを確かめる
  let size := s!"__sizeof__({k.ty})"
  let hold := if inField then [s!"struct After_{t} \{ {k.ty} e; tiny t; }"] else []
  let diff (a b : String) := s!"({a}) as long - ({b}) as long"
  let gaps := [(diff "&arr[1]" "&arr[0]", 1), (diff "&arr[3]" "&arr[0]", 3), (diff "p + 2" "p", 2), (diff "&xs[2]" "&xs[1]", 1)] ++
    if inField then [(diff "&h.t" "&h", 1)] else []
  let setup := [s!"{k.ty}[4] arr = {e.genList [0, 1, 2, 3]};", s!"{k.ty}* p = &arr[0];", s!"{k.ty}[] xs = {e.genList [0, 1, 2]};"] ++
    if inField then [s!"After_{t} h = After_{t}\{e: {e.gen "1"}, t: (1 as tiny)};"] else []
  match Layout.sizeOf ty, Layout.alignOf ty with
  | some s, some a =>
    e.test "layout" hold
      (setup ++ [out (if withSize then s!"\"{hole size} {hole s!"__alignof__({k.ty})"} {hole s!"__sizeof__({k.ty}[4])"}\"" else s!"\"{hole s!"__alignof__({k.ty})"}\"")] ++
        gaps.map fun (d, _) => out s!"\"{hole d}\"")
      ((if withSize then s!"{s} {a} {4 * s}" else toString a) :: gaps.map fun (_, n) => toString (n * s))
  | _, a =>
    e.test "layout" hold (setup ++ [out s!"\"{hole s!"__alignof__({k.ty})"}\""] ++
        gaps.map fun (d, n) => out s!"\"{hole s!"({d}) == ({size} as long) * ({n} as long)"}\"")
      (toString (a.getD 0) :: gaps.map fun _ => "true")

/-- バイトの並びを読む関数の宣言 -/
def peekDecl : String :=
  func "string peek(utiny* p, int at, int n)" ["string s = \"@{at}:\";", "for (int i = 0; i < n; i++) { utiny b = *(p + (at + i)); s = s + \" {b}\"; }", "return s;"]

/-- 値を置いた領域のうち、文書から決まるバイト（タグ、ペイロード）を読む検査（バイトの並びが文書から決まらないペイロードの値は除く） -/
def bytesCase (e : Sum) : Option ExecCase :=
  let n := e.arms.length
  let ks := (List.range (if n > 8 then n else 3 * n)).filter fun k => (e.kind.image k).isSome
  if !e.arms.any fun (_, p) => p.any fun q => (q.image 0).isSome then none else
  let rows := ks.map fun k => (k, (e.kind.image k).getD [])
  some <| e.test "bytes" [peekDecl]
    (rows.flatMap fun (k, im) => [s!"{e.ty} e{k} = {e.gen (toString k)};", s!"utiny* p{k} = (&e{k}) as utiny*;"] ++
      (Layout.Enum.runs im).map fun (at', n) => out s!"peek(p{k}, {at'}, {n})")
    (rows.flatMap fun (_, im) => (Layout.Enum.runs im).map fun (at', n) =>
      s!"@{at'}:" ++ String.join (((im.drop at').take n).map fun b => s!" {b.getD 0}"))

/-- 構築して戻り値で返し、仮引数で受けて、文と式の `match` で取り出す -/
def valueCase (e : Sum) : ExecCase :=
  e.test "value" [e.pickDecl]
    [s!"for (int k = 0; k < {e.span}; k++) \{ {e.ty} e = {e.gen "k"}; println({e.view "e"} + \" \" + pick_{e.tag}(e)); }"]
    ((List.range e.span).map fun k => s!"{e.shown k} {e.shown k}")

/-- リテラルから作った値（全てのバリアントで、ペイロードの番号 `0` と `3`） -/
def literalCase (e : Sum) : ExecCase :=
  let n := e.arms.length
  let ks := (List.range n) ++ (List.range n).map (· + 3 * n)
  e.test "literal" [] (ks.zipIdx.flatMap fun (k, i) => e.put s!"{e.ty} e{i}" k i ++ [out (e.view s!"e{i}")]) (ks.map e.shown)

/-- 大きいペイロードから順に並べたバリアントの番号と、その逆の順（ペイロードの大きさは、配置の定義から求める） -/
def bySize (e : Sum) : List Nat :=
  let size (i : Nat) := (((e.arm i).2.bind fun q => Layout.sizeOf q.lay).getD (if (e.arm i).2.isSome then 1000 else 0))
  let down := (List.range e.arms.length).mergeSort fun a b => size a ≥ size b
  down ++ down.reverse

/-- 同じ変数へ、大きさの違うバリアントを入れ直す（途中で読む形と、続けて入れる形。途中で写した値は、後の入れ直しで変わらない） -/
def reuseCase (e : Sum) : ExecCase :=
  let n := e.arms.length
  let order := e.bySize.zipIdx.map fun (i, s) => i + n * (s % 6)
  let short := (e.bySize.take n).take 4
  e.test "reuse" []
    ([s!"{e.ty} e = {e.gen "1"};", out (e.view "e")] ++ order.zipIdx.flatMap (fun (k, i) => e.put "e" k i ++ [out (e.view "e")]) ++
      [s!"{e.ty} kept = e;", s!"{e.ty} f = {e.gen "0"};"] ++ short.zipIdx.flatMap (fun (i, s) => [s!"f = {e.gen (toString (i + n))};"] ++ e.put "f" ((i + 1) % n + 2 * n) (100 + s)) ++
      [out (e.view "f"), s!"for (int k = {e.span - 1}; k > 0; k = k - 2) \{ e = {e.gen "k"}; println({e.view "e"}); }", out (e.view "kept")])
    ([e.shown 1] ++ order.map e.shown ++ [e.shown (((short.getLast?.getD 0) + 1) % n + 2 * n)] ++
      (List.range (e.span / 2)).map (fun i => e.shown (e.span - 1 - 2 * i)) ++ [e.shown (order.getLast?.getD 1)])

/-- 固定長配列の要素への書き込みが、隣の要素を変えない -/
def arrayCase (e : Sum) : ExecCase :=
  let start := [0, 1, 2, 3, 4]
  let writes := [2, 0, 4, 1, 3].map fun i => (i, 3 * i + 5)
  let states := writes.foldl (fun acc (i, k) => acc ++ [((acc.getLast?.getD start).set i k)]) [start]
  let last := states.getLast?.getD start
  e.test "array" [e.lineDecl "five" "[5]"]
    ([s!"{e.ty}[5] arr = {e.genList start};", out s!"five_{e.tag}(arr)"] ++
      [s!"for (int s = 0; s < 5; s++) \{ int i = (s * 3 + 2) % 5; arr[i] = {e.gen "3 * i + 5"}; println(five_{e.tag}(arr)); }"] ++
      e.put "arr[1]" 7 0 ++ [out s!"five_{e.tag}(arr)", s!"{e.ty}[5] copy = arr;"] ++ e.put "copy[3]" 6 1 ++
      [out s!"five_{e.tag}(copy)", s!"for ({e.ty} x in arr) \{ println({e.view "x"}); }"])
    (([2, 0, 3, 1, 4].foldl (fun acc i => acc ++ [((acc.getLast?.getD start).set i (3 * i + 5))]) [start]).map e.line ++
      [e.line (last.set 1 7), e.line ((last.set 1 7).set 3 6)] ++ (last.set 1 7).map e.shown)

/-- スライスの要素への書き込みと、途中の要素の削除が、他の要素を変えない（削除は、型引数の無いenumだけで確かめる） -/
def sliceCase (e : Sum) : ExecCase :=
  let start := [0, 1, 2]
  let grown := start ++ (List.range 7).map (· + 3)
  let after := (grown.set 4 11).set 5 7
  let rest := if e.isGeneric then after.dropLast else after.dropLast.eraseIdx 1
  e.test "slice" [e.lineDecl "all" "[]"]
    ([s!"{e.ty}[] xs = {e.genList start};", out s!"all_{e.tag}(xs)",
      s!"for (int k = 3; k < 10; k++) \{ {e.ty} v = {e.gen "k"}; xs.push(v); v = {e.gen "0"}; }", out s!"all_{e.tag}(xs)",
      "int at = 4;", s!"xs[at] = {e.gen "11"};"] ++ e.put "xs[5]" 7 0 ++
      [out s!"all_{e.tag}(xs)", s!"{e.ty} last = xs.pop();", out (e.view "last")] ++ (if e.isGeneric then [] else ["xs.remove(1);"]) ++ [s!"for ({e.ty} x in xs) \{ println({e.view "x"}); }"])
    ([e.line start, e.line grown, e.line after, e.shown 9] ++ rest.map e.shown)

/-- 前後に他のフィールドを持つ構造体のフィールドと、その構造体の配列 -/
def fieldCase (e : Sum) : ExecCase :=
  let t := e.tag
  let line (a b : Nat) (n : Nat) := s!"-{n + 5} {e.shown a} {n * 1000 + 300} {e.shown b} {-(n : Int) - 5000000001}"
  let mk (a b n : Nat) := s!"Hold_{t}\{a: (-{n + 5} as tiny), e: {e.gen (toString a)}, b: ({n * 1000 + 300} as short), f: {e.gen (toString b)}, c: -{n + 5000000001}}"
  e.test "field"
    [s!"struct Hold_{t} \{ tiny a; {e.ty} e; short b; {e.ty} f; long c; }",
     func s!"string hold_{t}(Hold_{t} h)" ["return \"{h.a} \" + " ++ e.view "h.e" ++ " + \" {h.b} \" + " ++ e.view "h.f" ++ " + \" {h.c}\";"]]
    ([s!"Hold_{t} h = {mk 0 1 0};", out s!"hold_{t}(h)",
      s!"for (int k = 2; k < 8; k++) \{ h.e = {e.gen "k"}; println(hold_{t}(h)); h.f = {e.gen "k + 3"}; println(hold_{t}(h)); }"] ++
      e.put "h.e" 6 0 ++ [out s!"hold_{t}(h)", s!"Hold_{t}[3] hs = [{mk 0 1 1}, {mk 2 3 2}, {mk 4 5 3}];",
        s!"hs[1].e = {e.gen "9"};", "int at = 1;", s!"hs[at].f = {e.gen "8"};", s!"for (int i = 0; i < 3; i++) \{ println(hold_{t}(hs[i])); }"])
    ([line 0 1 0] ++ (List.range 6).flatMap (fun i => [line (i + 2) (if i == 0 then 1 else i + 4) 0, line (i + 2) (i + 5) 0]) ++
      [line 6 10 0, line 0 1 1, line 9 8 2, line 4 5 3])

/-- グローバル変数と `static` 変数（リテラルでの初期化と、関数の中からの書き込み） -/
def globalCase (e : Sum) : ExecCase :=
  let (n, t) := (e.arms.length, e.tag)
  let init (k : Nat) := if e.kind.direct then e.kind.lit k else e.gen (toString k)
  let k0 := n + (e.bySize.head?.getD 0)
  e.test "global"
    [s!"{e.ty} one_{t} = {init k0};", s!"{e.ty}[3] trio_{t} = [{init 0}, {init 1}, {init 2}];", s!"long tail_{t} = -5000000001;",
     func s!"void set_{t}(int i, int k)" [s!"one_{t} = {e.gen "k"};", s!"trio_{t}[i] = {e.gen "k + 1"};"],
     func s!"string seen_{t}()" [s!"return {e.view s!"one_{t}"} + \" \" + {e.view s!"trio_{t}[0]"} + \" \" + {e.view s!"trio_{t}[1]"} + \" \" + {e.view s!"trio_{t}[2]"} + \" \{tail_{t}}\";"],
     func s!"string turn_{t}(int k)" [s!"static {e.ty} kept = {init (k0 + 1)};", s!"string s = {e.view "kept"};", s!"kept = {e.gen "k"};", "return s;"]]
    ([out s!"seen_{t}()", s!"for (int i = 0; i < 3; i++) \{ set_{t}(i, i * 4 + 3); println(seen_{t}()); }"] ++
      [5, 6, 7, 8].map fun k => out s!"turn_{t}({k})")
    ([(k0, [0, 1, 2]), (3, [4, 1, 2]), (7, [4, 8, 2]), (11, [4, 8, 12])].map (fun (o, ks) => " ".intercalate ((o :: ks).map e.shown) ++ " -5000000001") ++
      [k0 + 1, 5, 6, 7].map e.shown)

/-- 仮引数の書き換え、ポインタ越しの書き込み、三項演算子で選んだ値を返す関数、メソッド -/
def callCase (e : Sum) : ExecCase :=
  let t := e.tag
  let method := !e.isGeneric
  e.test "call"
    ([func s!"void fill_{t}({e.ty}* p, int k)" [s!"*p = {e.gen "k"};"],
      func s!"string change_{t}({e.ty} v, int k)" [s!"string s = {e.view "v"};", s!"v = {e.gen "k"};", s!"return s + \">\" + {e.view "v"};"],
      func s!"{e.ty} choose_{t}(tiny a, {e.ty} x, long b, {e.ty} y, bool first)" ["bool hit = first && b == 5000000001 && a == -3;", s!"{e.ty} r = hit ? x : y;", "return r;"]] ++
      if method then [s!"impl {e.ty} \{ string text_{t}() \{ return {e.view "self"}; } }"] else [])
    ([s!"{e.ty} e = {e.gen "0"};", out s!"change_{t}(e, 1)", out (e.view "e"), s!"fill_{t}(&e, 2);", out (e.view "e"),
      s!"{e.ty}[3] arr = {e.genList [3, 4, 5]};", s!"fill_{t}(&arr[1], 7);", out s!"{e.view "arr[0]"} + {e.view "arr[1]"} + {e.view "arr[2]"}",
      out (e.view s!"choose_{t}(-3 as tiny, e, 5000000001, arr[2], true)"), out (e.view s!"choose_{t}(-3 as tiny, e, 5000000001, arr[2], false)")] ++
      if method then [out s!"e.text_{t}()", out s!"arr[1].text_{t}()"] else [])
    ([s!"{e.shown 0}>{e.shown 1}", e.shown 0, e.shown 2, e.shown 3 ++ e.shown 7 ++ e.shown 5, e.shown 2, e.shown 5] ++
      if method then [e.shown 2, e.shown 7] else [])

end Sum

/-! ## enumの一覧 -/

def bits8 : Sum := { tag := "bits8", name := "Bits8", arms := [("Nil", none), ("B", some bool), ("T", some tiny), ("C", some char), ("U", some utiny)] }
def bits16 : Sum := { tag := "bits16", name := "Bits16", arms := [("S", some short), ("Nil", none), ("U", some ushort)] }
def bits32 : Sum := { tag := "bits32", name := "Bits32", arms := [("I", some int), ("U", some uint), ("F", some float), ("G", some ufloat), ("Nil", none)] }
def bits64 : Sum := { tag := "bits64", name := "Bits64", arms := [("Nil", none), ("L", some long), ("U", some ulong), ("D", some double),
  ("E", some udouble), ("S", some isize), ("Z", some usize)] }
def refs : Sum := { tag := "refs", name := "Refs", arms := [("S", some text), ("R", some ref), ("V", some anyRef), ("Nil", none)] }
def code : Sum := { tag := "code", name := "Code", arms := [("F", some fnptr), ("C", some cstr), ("Nil", none)] }
/-- 8バイトに満たない構造体（3バイト、6バイト、8バイト） -/
def small : Sum := { tag := "small", name := "Small", arms := [("R", some rgb), ("S", some (same "six" "Six" short 3)), ("Nil", none),
  ("P", some (record "duo" "Duo" [(int, "a"), (tiny, "b")]))] }
def s12 : Sum := { tag := "s12", name := "Size12", arms := [("Nil", none), ("Low", some tiny), ("Val", some trio)] }
/-- バリアントが1つだけのenum -/
def only : Sum := { tag := "only", name := "Only", arms := [("Val", some wide)] }
def s16 : Sum := { tag := "s16", name := "Size16", arms := [("Val", some pad), ("Nil", none), ("Mid", some int)] }
def s20 : Sum := { tag := "s20", name := "Size20", arms := [("Low", some short), ("Val", some (same "five" "Five" int 5))] }
/-- 大きさの違うペイロードを混ぜたenum（1バイト、24バイト、8バイト、12バイト、16バイト） -/
def mix : Sum := { tag := "mix", name := "Mix", arms := [("T", some tiny), ("Big", some triple), ("Nil", none), ("L", some long), ("M", some trio),
  ("W", some wide), ("B", some bool)] }
def s40 : Sum := { tag := "s40", name := "Size40", arms := [("Val", some mixed), ("Low", some utiny), ("Nil", none)] }
def huge : Sum := { tag := "huge", name := "Huge", arms := [("Nil", none), ("Val", some (record "block" "Block" [(array "cells" "Cells" long 16, "cells"), (int, "n")])), ("Low", some int)] }
/-- 大きさが4の倍数でない構造体（10バイトと13バイト） -/
def odd10 : Sum := { tag := "odd10", name := "Odd10", arms := [("Nil", none), ("Val", some (same "ten" "Ten" short 5)), ("Low", some tiny)] }
def odd13 : Sum := { tag := "odd13", name := "Odd13", arms := [("Val", some (record "raw" "Raw" [(array "raw13" "Raw13" tiny 13, "b")])), ("L", some long)] }
def people : Sum := { tag := "people", name := "People", arms := [("Nil", none), ("Val", some named), ("Id", some int)] }
def nest : Sum := { tag := "nest", name := "Nest", arms := [("Low", some tiny),
  ("Val", some (record "tree" "Tree" [(tiny, "head"), (wide, "body"), (named, "tail"), (rgb, "color")])), ("Nil", none)] }
def pack : Sum := { tag := "pack", name := "Pack", arms := [("Val", some bundle), ("Nil", none)] }
def arrays : Sum := { tag := "arrays", name := "Arrays", arms := [("A", some (array "int3" "Int3" int 3)), ("B", some (array "tiny5" "Tiny5" tiny 5)), ("Nil", none),
  ("C", some (array "trio2" "Trio2" trio 2)), ("E", some (array "s12pair" "S12Pair" s12.kind 2))] }
def longs : Sum := { tag := "longs", name := "Longs", arms := [("Nil", none), ("Val", some (array "long4" "Long4" long 4)), ("G", some (array "grid" "Grid" (array "short3" "Short3" short 3) 2))] }
def words : Sum := { tag := "words", name := "Words", arms := [("Val", some (array "str3" "Str3" text 3)), ("One", some text)] }
def slices : Sum := { tag := "slices", name := "Slices", arms := [("I", some (slice "ints" "Ints" int)), ("Nil", none), ("S", some (slice "strs" "Strs" text)),
  ("W", some (slice "wides" "Wides" wide)), ("E", some (slice "s12list" "S12List" s12.kind))] }
/-- 値だけのenumをペイロードに持つenum -/
def plain : Sum := { tag := "plain", name := "Plain", arms := [("Nil", none), ("Val", some tone), ("Low", some tiny)] }
/-- 入れ子のenum（内側のペイロードが8バイト以下） -/
def outer : Sum := { rounds := 15, tag := "outer", name := "Outer", arms := [("Val", some bits32.kind), ("Nil", none), ("L", some long)] }
/-- 3段の入れ子（いちばん内側に24バイトのペイロードがある） -/
def deep : Sum := { rounds := 21, tag := "deep", name := "Deep", arms := [("Nil", none), ("Low", some s12.kind),
  ("Val", some ({ tag := "middle", name := "Middle", arms := [("In", some mix.kind), ("Nil", none), ("S", some short)] } : Sum).kind)] }
/-- enumのフィールドを持つ構造体をペイロードに持つenum -/
def cell : Sum := { tag := "cell", name := "Cell", arms := [("Val", some (record "slot" "Slot" [(tiny, "a"), (s12.kind, "v"), (short, "b")])), ("Nil", none)] }
def unions : Sum := { tag := "unions", name := "Unions", arms := [("V", some (union "value" "Value" [int, text])), ("Nil", none), ("W", some (union "bulk" "Bulk" [wide, int]))] }
def voices : Sum := { tag := "voices", name := "Voices", arms := [("Nil", none), ("Val", some speak), ("L", some long)] }
/-- 型の別名 -/
def aliases : Sum := { tag := "aliases", name := "Aliases", arms := [("I", some (aliasOf long "ident" "Ident")), ("W", some (aliasOf trio "same" "Same")), ("Nil", none)] }
/-- ジェネリック構造体の具体化（構造体のフィールドに置く形は、別の検査に分ける） -/
def boxes : Sum := { tag := "boxes", name := "Boxes", arms := [("B", some (generic (record "box" "Box" [(long, "v")]) "struct Box<T> { T v; }" "Box<long>")), ("Nil", none),
  ("P", some (generic (record "pair" "Pair" [(tiny, "a"), (long, "b")]) "struct Pair<A, B> { A a; B b; }" "Pair<tiny, long>"))] }
/-- バリアントが26個あるenum（20個はペイロードが無い） -/
def many : Sum := { tag := "many", name := "Many", arms := (List.range 26).map fun i =>
  (s!"V{i}", if i % 5 == 3 then [some tiny, some triple, some int, some text, some long].getD (i / 5) none else if i == 25 then some trio else none) }

/-- 全てのenum -/
def sums : List Sum := [bits8, bits16, bits32, bits64, refs, code, small, s12, only, s16, s20, mix, s40, huge, odd10, odd13, people, nest, pack,
  arrays, longs, slices, words, plain, outer, deep, cell, unions, voices, aliases, boxes, many]

/-- 構造体のフィールドに置くとコンパイルできないenum -/
def fieldless (e : Sum) : Bool := e.tag == "boxes"

/-- `__sizeof__` の値だけを、今の `cm` が誤るenum（大きさの値の検査を分けて、間隔の検査を既知の失敗に巻き込まない） -/
def sizeApart (e : Sum) : Bool := e.tag == "pack"

/-- フィールドの多い値を何度も写す形を省くenum（`-O3` のコンパイルに20秒以上かかり、遅い機械で時間切れになる） -/
def heavy (e : Sum) : Bool := e.tag == "huge"

/-- enumの全ての検査 -/
def casesOf (e : Sum) : List ExecCase :=
  (if sizeApart e then [e.sizeCase] else []) ++ [e.layoutCase (!fieldless e) (!sizeApart e)] ++ e.bytesCase.toList ++
    [e.valueCase, e.literalCase, e.reuseCase, e.sliceCase] ++ (if fieldless e then [] else [e.fieldCase]) ++
    (if heavy e then [] else [e.arrayCase, e.globalCase, e.callCase])

#guard mix.shown 8 == "Big:(9223372036854775807,-1,72057594037927937,)"
#guard mix.kind.lit 9 == "Mix::Nil" && s12.kind.lit 1 == "Size12::Low((-128 as tiny))"
#guard (dedup (sums.map (·.tag))).length == sums.length
-- 入れ子のenumの `value_` は、内側のenumの全てのバリアントを通す
#guard mix.arms.all fun (n, _) => (deep.valueCase).expect.any fun l => l.text.startsWith s!"Val:In:{n}"
#guard bits32.arms.all fun (n, _) => (outer.valueCase).expect.any fun l => l.text.startsWith s!"Val:{n}"

end CmVerify.Items.Cm.Mem09
